---@class BWSkillCombat : BWModule # Player attacks, movement triggers and short-lived offensive effects.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE
MODULE.Name = "Combat Techniques"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "skillstate", "effects", "factions", "movement", "skillvitals" }

---@type BWSkillState # Owner sessions, event deadlines and private cues.
local runtime
---@type BWEffects # Provides the existing indexed modifiers alongside speed triggers.
local effects
---@type BWMovement # Reapplies speeds without rebuilding every persistent grant during a sprint.
local movement
---@type BWSkillVitals # Tracks unspent armor from melee executions.
local vitals

local function enemy(ply, other)
    return IsValid(other) and other:IsPlayer() and ply ~= other and not ply:IsFactionMember(other)
        and not BW.IsHidden(other) and not BW.IsJailed(other)
end

local function reload(ply, info, fraction)
    local gun = ply:GetActiveWeapon()
    if not IsValid(gun) then return end
    local weapon = info:GetWeapon()
    if IsValid(weapon) and weapon ~= gun then return end
    if not IsValid(weapon) and info:GetInflictor() ~= gun and info:GetInflictor() ~= ply then return end
    local max, clip, ammo = gun:GetMaxClip1(), gun:Clip1(), gun:GetPrimaryAmmoType()
    if max <= 0 or (not fraction and max < 5) or clip < 0 or clip >= max or ammo < 0 then return end
    local count = math.min(max - clip, ply:GetAmmoCount(ammo), fraction and math.ceil(max * fraction) or 1)
    if count <= 0 then return end
    ply:RemoveAmmo(count, ammo)
    gun:SetClip1(clip + count)
    return true
end

local function speed(s, now)
    local l, v = s.life, s.v
    local factor = 1
    if v.overdrive and (l.drive or 0) > now then factor = factor * 1.15 end
    if v.escape and (l.escape or 0) > now then factor = factor * (1 + v.escape / 100) end
    if v.combat_rush and (l.rush or 0) > now then factor = factor * (1 + v.combat_rush / 100) end
    if v.relocation and (l.relocation or 0) > now then factor = factor * 1.10 end
    if v.stride and l.sprinting then
        local gain = math.min(1, math.floor((now - l.sprinting) * 2) / 8)
        factor = factor * (1 + v.stride / 100 * gain)
    end
    if factor ~= (l.run or 1) then
        l.run = factor
        movement:ApplyMovement(s.ply, effects)
    end
end

local function aim(s, now)
    local ply, l, rank = s.ply, s.life, s.v.mark
    if l.mark and now < l.markEnd then
        if not enemy(ply, l.mark) or not l.mark:Alive() then
            l.mark = nil
            runtime:Clock(s, "mark")
        elseif now >= l.pulse then
            l.pulse = now + 1
            if ply:Visible(l.mark) then l.point = l.mark:WorldSpaceCenter() end
            runtime:Pulse(ply, l.point, rank == 3)
        end
        return
    end
    l.mark = nil
    local target = ply:GetEyeTraceNoCursor().Entity
    if not enemy(ply, target) or not target:Alive() then
        l.aim = nil
    elseif l.aim ~= target then
        l.aim, l.since = target, now
    elseif now - l.since >= (rank == 1 and 1.5 or 0.75) then
        l.mark, l.markEnd, l.point = target, now + 6, target:WorldSpaceCenter()
        l.aim, l.pulse = nil, now + 1
        runtime:Pulse(ply, l.point, rank == 3)
        runtime:Clock(s, "mark", nil, l.markEnd)
    end
end

local function tick()
    local now = CurTime()
    for ply, s in pairs(runtime.State) do
        if IsValid(ply) and ply:Alive() and not BW.IsJailed(ply) then
            local l, v = s.life, s.v
            if v.charge or v.stride then
                local running = ply:OnGround() and ply:KeyDown(IN_SPEED) and ply:GetVelocity():Length2DSqr() > 100 ^ 2
                l.sprinting = running and (l.sprinting or now) or nil
                if v.charge and l.sprinting and now - l.sprinting >= 2 then l.charge = now + 1 end
            end
            if v.mark then aim(s, now) end
            speed(s, now)
        end
    end
end

local function markFactor(ply, target, now)
    local own = runtime.State[ply]
    if own and own.v.mark and own.v.mark >= 2 and own.life.mark == target and own.life.markEnd > now then
        return 1.08
    end
    if ply:InFaction() then
        for ally, s in pairs(runtime.State) do
            if s.v.mark == 3 and s.life.mark == target and s.life.markEnd > now
                and IsValid(ally) and ally:Alive() and ply:IsFactionMember(ally) then return 1.04 end
        end
    end
    return 1
end

local function melee(info)
    return info:IsDamageType(DMG_CLUB) or info:IsDamageType(DMG_SLASH)
end

local function bullet(info)
    return info:IsDamageType(DMG_BULLET) or info:IsDamageType(DMG_BUCKSHOT)
end

--- Computes damage only. A blocked attack cannot heal, refill a magazine or award a stack. Server only.
---@param ply Player # Player credited with the hit.
---@param target Player # Player hit by the attack.
---@param info CTakeDamageInfo # Original event with melee and bullet flags.
---@return number factor # One for unaffected damage.
function MODULE:Attack(ply, target, info)
    local s = runtime.State[ply]
    if not s or not ply:Alive() or not enemy(ply, target) then return 1 end
    local now, l, v = CurTime(), s.life, s.v
    local factor = markFactor(ply, target, now)
    if v.charge and (l.charge or 0) > now and ply:GetPos():DistToSqr(target:GetPos()) <= 300 ^ 2 then
        l.charge, l.sprinting, l.chargedAt, l.chargedTarget = nil, nil, now, target
    end
    if v.charge and l.chargedAt == now and l.chargedTarget == target then factor = factor * (1 + v.charge / 100) end
    if melee(info) then
        if v.counter and (l.counter or 0) > now then factor = factor * (1 + v.counter / 100) end
        if v.combo and l.combo == target and l.comboEnd > now then factor = factor * (1 + 0.05 * l.stacks) end
    elseif bullet(info) then
        if v.first_blood and l.firstShot == now then factor = factor * (1 + v.first_blood / 100) end
        if v.last_mag and l.lowShot == now then factor = factor * (1 + v.last_mag / 100) end
    end
    return factor
end

local function confirmed(s, target, info, lethal)
    local v, l, now, ply = s.v, s.life, CurTime(), s.ply
    if bullet(info) and v.head_refill and l.headTarget == target and l.headTime == now
        and l.shot == now and l.shotGun == ply:GetActiveWeapon() and l.lowShot ~= now
        and (s.cool.head_refill or 0) <= now and reload(ply, info) then
        runtime:Clock(s, "head_refill", v.head_refill)
    end
    if not melee(info) then return 0 end
    if v.counter and (l.counter or 0) > now then
        l.counter = nil
        runtime:Clock(s, "counter", 3)
    end
    if not v.combo then return 0 end
    if l.combo ~= target or l.comboEnd <= now then l.stacks = 0 end
    l.combo, l.comboEnd = target, now + 2
    l.stacks = math.min(v.combo == 1 and 3 or 5, l.stacks + 1)
    local finish = v.combo == 3 and l.stacks == 5
    if finish then
        l.stacks = 0
        if not lethal then
            local defender = runtime.State[target]
            local scale = 1 - (defender and defender.v.heavyweight or 0) / 100
            target:SetVelocity(((target:GetPos() - ply:GetPos()):GetNormalized() * 280 + vector_up * 90) * scale)
        end
    end
    runtime:Clock(s, "combo", nil, l.comboEnd, l.stacks)
    return finish and 15 or 0
end

local function heal(ply, amount)
    if amount > 0 and ply:Health() < ply:GetMaxHealth() then
        ply:SetHealth(math.min(ply:GetMaxHealth(), ply:Health() + math.min(25, amount)))
    end
end

--- Resolves rewards for a surviving target after the engine confirms HP or armor loss. Server only. Returns nothing.
---@param target Player # Living player damaged by the original hit.
---@param info CTakeDamageInfo # Confirmed attack, excluding deferred repayments.
function MODULE:Hit(target, info)
    local source = info:GetInflictor()
    if IsValid(source) and source.IsBWTurret then return end
    local ply = info:GetAttacker()
    local s = runtime.State[ply]
    if not s or not IsValid(ply) or not ply:Alive() or not enemy(ply, target) then return end
    --- A combat session belongs only to a player.
    ---@cast ply Player
    heal(ply, confirmed(s, target, info, false))
end

local function onKill(mod, victim, ply, info)
    local source = info:GetInflictor()
    if IsValid(source) and source.IsBWTurret then return end
    local s, target = runtime.State[ply], runtime.State[victim]
    if not s or not target or not IsValid(ply) or not ply:Alive() or not enemy(ply, victim) then return end
    local now, v, l = CurTime(), s.v, s.life
    -- Stable keys prevent reconnecting or respawning from farming the same player.
    local pair = s.key .. "/" .. target.key
    if (mod.State[pair] or 0) > now then return end
    mod.State[pair] = now + 60
    local hit = target.life
    local health = effects:GetValue(ply, "KillHealth", 0)
    if not hit.repaying and hit.beforeHP and hit.hitAt == now and hit.attacker == ply then
        health = health + confirmed(s, victim, info, true)
    end
    if melee(info) then
        health = health + effects:GetValue(ply, "MeleeKillHealth", 0)
        local armor = effects:GetValue(ply, "MeleeKillArmor", 0)
        if v.executioner and hit.beforeHP and hit.hitAt == now and hit.attacker == ply
            and hit.beforeHP < victim:GetMaxHealth() * 0.15 then armor = armor + v.executioner end
        vitals:GiveArmor(ply, "execution", armor)
    end
    heal(ply, health)
    if v.overdrive then
        if (s.cool.overdrive or 0) <= now then
            l.drive, l.driveMax = now + 4, now + 10
            if v.overdrive >= 2 and not hit.repaying then reload(ply, info, 0.30) end
            runtime:Clock(s, "overdrive", 19, l.drive)
        elseif v.overdrive == 3 and (l.drive or 0) > now then
            l.drive = math.min(l.driveMax, l.drive + 2)
            runtime:Clock(s, "overdrive", l.drive - now + 15, l.drive)
        end
    end
    if v.relocation and ply:GetPos():DistToSqr(victim:GetPos()) >= 900 ^ 2 then
        l.relocation = now + v.relocation
        runtime:Clock(s, "relocation", nil, l.relocation)
    end
    speed(s, now)
end

-- Cache the shot once, before damage callbacks. Each pellet shares this state.
local function shot(_, ent)
    local ply = ent:IsWeapon() and ent:GetOwner() or ent
    local s = runtime.State[ply]
    if not s then return end
    local l, now = s.life, CurTime()
    if s.v.first_blood and now - math.max(l.lastCombat or 0, l.shot or 0, l.spawned or 0) >= 10 then
        l.firstShot = now
    end
    l.shot = now
    local gun = ply:GetActiveWeapon()
    l.shotGun = gun
    if not (s.v.last_mag or s.v.head_refill) or not IsValid(gun) then return end
    local max, clip = gun:GetMaxClip1(), gun:Clip1()
    if max >= 5 and clip >= 0 and clip <= math.floor(max * 0.2) then l.lowShot = now end
end

local function press(_, ply, key)
    local s = runtime.State[ply]
    if not s or not ply:Alive() or BW.IsJailed(ply) then return end
    if key == IN_DUCK then s.life.duck = CurTime() end
    if not s.v.lunge or (key ~= IN_ATTACK and key ~= IN_ATTACK2) or (s.cool.lunge or 0) > CurTime() then return end
    local weapon = ply:GetActiveWeapon()
    if not IsValid(weapon) or ply:IsFrozen() or not ply:OnGround() or ply:GetMoveType() ~= MOVETYPE_WALK then return end
    local class = weapon:GetClass()
    if class ~= "weapon_fists" and class ~= "weapon_crowbar" and class ~= "weapon_stunstick" then return end
    if key == IN_ATTACK2 and class ~= "weapon_fists" then return end
    local ready = key == IN_ATTACK and weapon:GetNextPrimaryFire() or weapon:GetNextSecondaryFire()
    if ready > CurTime() then return end
    local target = ply:GetEyeTraceNoCursor().Entity
    if not enemy(ply, target) or not target:Alive() then return end
    local delta = target:GetPos() - ply:GetPos()
    if delta:LengthSqr() > 220 ^ 2 then return end
    ply:SetVelocity(delta:GetNormalized() * s.v.lunge)
    runtime:Clock(s, "lunge", 12)
end

--- Tracks each firing event and each valid key press without drawing an overlay. Server only. Returns nothing.
function MODULE:Init()
    runtime = assert(BW.Loader.Modules.skillstate)
    effects = assert(BW.Loader.Modules.effects)
    movement = assert(BW.Loader.Modules.movement)
    vitals = assert(BW.Loader.Modules.skillvitals)
    self:Hook("KeyPress", press)
    self:Hook("EntityFireBullets", shot)
    self:Hook("ScalePlayerDamage", function(_, target, hit, info)
        local s = runtime.State[info:GetAttacker()]
        if s and hit == HITGROUP_HEAD then s.life.headTarget, s.life.headTime = target, CurTime() end
    end)
    self:Hook("DoPlayerDeath", onKill)
    self:Timer("Rewards", 60, 0, function(mod)
        local now = CurTime()
        for pair, deadline in pairs(mod.State) do
            if deadline <= now then mod.State[pair] = nil end
        end
    end)
    self:Timer("Movement", 0.1, 0, tick)
end
