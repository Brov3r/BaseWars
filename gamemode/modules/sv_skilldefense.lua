---@class BWSkillDefense : BWModule # Resolves conditional defenses and post-hit recovery.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE
MODULE.Name = "Defensive Techniques"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "skillstate", "effects", "factions", "skillcombat", "skillvitals" }

---@type BWSkillState # Confirmed ranks and player cooldowns.
local runtime
---@type BWEffects # Removes only explicitly dispellable temporary effects.
local effects
---@type BWSkillCombat # Applies on-hit rewards only once the target has actually taken damage.
local combat
---@type BWSkillVitals # Tracks the part of each armor grant still held by the player.
local vitals
local oldArmor

local function give(ply, health)
    if health > 0 and ply:Health() < ply:GetMaxHealth() then
        ply:SetHealth(math.min(ply:GetMaxHealth(), ply:Health() + health))
    end
end

local function shield(s, attacker, damage, ally)
    local l, ply = s.life, s.ply
    if not l.shield or l.shield <= 0 or l.shieldEnd <= CurTime() or not ply:Crouching() then return damage end
    local forward, pos = ply:GetAimVector(), ply:WorldSpaceCenter()
    if forward:Dot((attacker:WorldSpaceCenter() - pos):GetNormalized()) < 0.5 then return damage end
    local amount = math.min(damage, l.shield)
    if ally then
        local delta = ally:WorldSpaceCenter() - pos
        if delta:LengthSqr() > 125 ^ 2 or forward:Dot(delta:GetNormalized()) > -0.75
            or not ply:Visible(ally) then return damage end
        local recipient = runtime.State[ally].life
        if (recipient.shareEnd or 0) <= CurTime() then
            recipient.shareEnd, recipient.shareLeft = CurTime() + 4, 15
        end
        amount = math.min(amount, l.share, recipient.shareLeft)
        if amount <= 0 then return damage end
        recipient.shareLeft = recipient.shareLeft - amount
        l.share = l.share - amount
    end
    l.shield = l.shield - amount
    runtime:Clock(s, "fortress", nil, l.shield > 0 and l.shieldEnd or 0, l.shield)
    return damage - amount
end

--- Computes resistances before the common incoming PvP cap. Server only.
---@param ply Player # Recipient of the original hit.
---@param info CTakeDamageInfo # Hit including damage type and force.
---@return number factor # Multiplicative adjustment, one for ordinary damage.
function MODULE:Factor(ply, info)
    local s = runtime.State[ply]
    if not s then return 1 end
    local l, v, now = s.life, s.v, CurTime()
    l.beforeHP, l.beforeArmor = ply:Health(), ply:Armor()
    l.hitAt, l.attacker = now, info:GetAttacker()
    local factor = 1
    if v.heavyweight then info:SetDamageForce(info:GetDamageForce() * (1 - v.heavyweight / 100)) end
    if v.roll and info:IsDamageType(DMG_FALL) and now - (l.duck or -1) <= 0.3 then
        l.duck = nil
        factor = 1 - v.roll / 100
    end
    local origin = info:GetInflictor()
    --- Electrical discharges identify their device as the inflictor.
    ---@cast origin BWSkillObject
    if v.grounding and ((IsValid(origin) and origin.IsBWElectric) or info:GetDamageCustom() == 47801) then
        factor = factor * (1 - v.grounding / 100)
    end
    if v.adaptation then
        local kind = info:GetDamageType()
        if info:IsDamageType(DMG_BULLET) or info:IsDamageType(DMG_BUCKSHOT) then kind = DMG_BULLET
        elseif info:IsDamageType(DMG_CLUB) or info:IsDamageType(DMG_SLASH) then kind = DMG_CLUB
        elseif info:IsDamageType(DMG_BLAST) then kind = DMG_BLAST end
        local repeated = l.kind == kind and now < l.adaptEnd
        local step = l.adaptAt == now and l.adaptAttacker == l.attacker and 0 or 5
        l.nextKind, l.nextResist = kind, repeated and math.min(v.adaptation, l.resist + step) or 0
        factor = factor * (1 - l.nextResist / 100)
    end
    return factor
end

-- Sandbox armor normally absorbs 80% of a hit. Avoid spending a life-saving cooldown on a survivable hit.
local function lethal(ply, info, amount)
    local hp = ply:Health()
    local armor = ply:Armor()
    if armor <= 0 or bit.band(info:GetDamageType(), DMG_FALL + DMG_DROWN + DMG_POISON + DMG_RADIATION) ~= 0 then
        return amount >= hp and hp - 1 or nil
    end
    local capacity = armor * (oldArmor and oldArmor:GetBool() and 2 or 1)
    if math.max(amount * 0.2, amount - capacity) < hp then return end
    return math.min((hp - 1) * 5, hp - 1 + capacity)
end

--- Consumes flat protection and schedules deferred damage after percentage resistances. Server only.
---@param ply Player # Player being attacked.
---@param info CTakeDamageInfo # Original hit used to distinguish opponents and weapon types.
---@param amount number # Damage left after percentage changes.
---@return number remaining # Nonnegative damage to be handled by the engine.
function MODULE:Absorb(ply, info, amount)
    --- The faction module installs ally checks before defenses activate.
    ---@cast ply BWFactionPlayer
    local s, attacker = runtime.State[ply], info:GetAttacker()
    if not s or amount <= 0 or not IsValid(attacker) or not attacker:IsPlayer() then return amount end
    --- Faction checks apply only to player attackers.
    ---@cast attacker Player
    if attacker == ply or ply:IsFactionMember(attacker) then return amount end
    local l, v, now = s.life, s.v, CurTime()
    runtime:Combat(ply)
    runtime:Combat(attacker)
    if v.fortress then amount = shield(s, attacker, amount) end
    if amount > 0 and ply:InFaction() then
        for ally, other in pairs(runtime.State) do
            if ally ~= ply and other.v.fortress == 3 and IsValid(ally) and ally:Alive()
                and ply:IsFactionMember(ally) then
                amount = shield(other, attacker, amount, ply)
                if amount <= 0 then break end
            end
        end
    end
    if amount <= 0 then return 0 end
    if v.tolerance then
        local deferred = amount * v.tolerance / 100
        -- Bound rapid hits to five buckets per attacker without transferring kill credit.
        l.debt = l.debt or {}
        local debt = l.debt[attacker] or { 0, 0, 0, 0, 0 }
        l.debt[attacker], l.repay = debt, l.repay or now + 1
        l.pendingDamage = (l.pendingDamage or 0) + deferred
        debt.kind = info:GetDamageType()
        for i = 1, 5 do debt[i] = debt[i] + deferred / 5 end
        amount = amount - deferred
    end
    local total = amount + (l.pendingDamage or 0)
    if v.second_chance and total <= v.second_chance and (s.cool.second_chance or 0) <= now then
        -- The hit and deferred damage share one life-saving threshold.
        local reduced = lethal(ply, info, total)
        if reduced then
            runtime:Clock(s, "second_chance", 300)
            l.debt, l.repay, l.pendingDamage = nil, nil, nil
            l.savedAt = now
            amount = math.min(amount, reduced)
        end
    end
    return amount
end

local function after(_, ply, info, taken)
    local s = runtime.State[ply]
    if not s or not taken or not IsValid(ply) or not ply:Alive() or ply:Health() <= 0 then return end
    local now, v, l = CurTime(), s.v, s.life
    if not l.beforeHP or (ply:Health() >= l.beforeHP and ply:Armor() >= l.beforeArmor) then return end
    vitals:SpentArmor(ply, l.beforeArmor)
    l.beforeHP = nil
    if l.repaying then return end
    local attacker = info:GetAttacker()
    runtime:Combat(ply)
    runtime:Combat(attacker)
    combat:Hit(ply, info)
    if v.adaptation and l.nextKind then
        l.kind, l.resist, l.adaptEnd = l.nextKind, l.nextResist, now + 5
        l.adaptAt, l.adaptAttacker = now, attacker
    end
    local hostile = IsValid(attacker) and attacker:IsPlayer() and attacker ~= ply and not ply:IsFactionMember(attacker)
    if hostile and v.counter and (s.cool.counter or 0) <= now
        and (info:IsDamageType(DMG_CLUB) or info:IsDamageType(DMG_SLASH)) then l.counter = now + 3 end
    local health = ply:Health() / ply:GetMaxHealth()
    l.hurt = now
    if hostile and v.escape and health < 0.30 and not l.low and (s.cool.escape or 0) <= now then
        l.escape = now + 3
        runtime:Clock(s, "escape", 60, l.escape)
    end
    if v.last_reserve and health < 0.25 and not l.critical and (s.cool.last_reserve or 0) <= now then
        vitals:GiveArmor(ply, "temporary", v.last_reserve)
        l.armorEnd = now + 6
        runtime:Clock(s, "last_reserve", 90, l.armorEnd)
    end
    l.low, l.critical = health < 0.30, health < 0.25
    if (hostile or l.emergency) and v.emergency and health < 0.35 and (s.cool.emergency or 0) <= now then
        l.emergency = now + 3
    end
end

local function repay(ply, l)
    for attacker, debt in pairs(l.debt) do
        local amount = table.remove(debt, 1)
        l.pendingDamage = math.max(0, (l.pendingDamage or 0) - amount)
        debt[5] = 0
        if debt[1] == 0 then l.debt[attacker] = nil end
        local info = DamageInfo()
        info:SetAttacker(IsValid(attacker) and attacker or game.GetWorld())
        info:SetInflictor(game.GetWorld())
        info:SetDamage(amount)
        info:SetDamageType(debt.kind or DMG_GENERIC)
        l.beforeHP, l.beforeArmor = ply:Health(), ply:Armor()
        l.attacker, l.hitAt = attacker, CurTime()
        l.repaying = true
        ply:TakeDamageInfo(info)
        l.repaying = nil
        if not IsValid(ply) or not ply:Alive() then return end
    end
    l.repay = next(l.debt) and l.repay + 1 or nil
    if not l.repay then l.pendingDamage = nil end
end

local function update(ply, s, now)
    if not IsValid(ply) or not ply:Alive() or BW.IsJailed(ply) then return end
    local l, v = s.life, s.v
    if l.repay and now >= l.repay then repay(ply, l) end
    if not ply:Alive() then return end
    local hp = ply:Health() / ply:GetMaxHealth()
    if hp >= 0.3 then l.low = nil end
    if hp >= 0.25 then l.critical = nil end
    if l.armorEnd and (l.armorEnd <= now or not v.last_reserve) then
        vitals:RevokeArmor(ply, "temporary")
        l.armorEnd = nil
    end
    if v.fortress and ply:Crouching() then
        if not l.crouch then l.crouch = now end
        if now - l.crouch >= 1 and (s.cool.fortress or 0) <= now then
            l.shield, l.share, l.shieldEnd = v.fortress == 1 and 20 or 30, 15, now + 4
            runtime:Clock(s, "fortress", 20, l.shieldEnd, l.shield)
        end
    else
        l.crouch = nil
        if l.shield then
            l.shield = nil
            runtime:Clock(s, "fortress")
        end
    end
    if l.emergency and now >= l.emergency then
        l.emergency = nil
        if v.emergency and hp < 0.35 then
            give(ply, v.emergency == 1 and 15 or 30)
            if v.emergency == 3 then
                vitals:GiveArmor(ply, "emergency", 15)
                effects:Cleanse(ply)
            end
            runtime:Clock(s, "emergency", 60)
        end
    end
end

local function tick()
    local now = CurTime()
    for ply, s in pairs(runtime.State) do update(ply, s, now) end
end

--- Enables the passive triggers and per-life shield timers. Server only. Returns nothing.
function MODULE:Init()
    runtime = assert(BW.Loader.Modules.skillstate)
    effects = assert(BW.Loader.Modules.effects)
    combat = assert(BW.Loader.Modules.skillcombat)
    vitals = assert(BW.Loader.Modules.skillvitals)
    oldArmor = GetConVar("player_old_armor")
    self:Hook("PostEntityTakeDamage", after)
    self:Timer("Recovery", 0.1, 0, tick)
end
