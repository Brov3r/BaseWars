---@class BWSkillObject : Entity # Optional BaseWars fields on damageable game objects.
---@field IsBWBase? boolean # True for BaseWars equipment.
---@field IsBWElectric? boolean # True for devices with a power state.
---@field BWJailPanel? boolean # True for protected administrative jail geometry.
---@field BWFailsafe? number # Percentage reduction to the destruction blast during a shutdown.

---@class BWSkillBuild : BWModule # Structural attacks, reinforcement and paid field repairs.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE
MODULE.Name = "Building Techniques"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "skillstate", "ownership", "propprotection", "factions" }

---@type BWSkillState # Server skill state indexed by authenticated owner.
local runtime
---@type BWOwnership # Resolves ownership on every paid repair and structure hit.
local ownership
---@type BWPropProtection # Existing Tool Gun permission grants.
local props
local buildings, reinforced, shutdowns

local function entry(ent)
    local data = buildings[ent]
    if not data then
        data = {}
        buildings[ent] = data
    end
    return data
end

local function hostile(ply, ent)
    local owner, key = ownership:GetObjectOwner(ent)
    return key and key ~= ownership:GetKey(ply) and not (owner and ply:IsFactionMember(owner))
end

--- Shares the structural attack policy with temporary damage modifiers. Server only.
---@param ply Player # Attacker whose ownership and faction are checked.
---@param ent BWSkillObject # Valid candidate target of the attack.
---@return boolean enemy # False for non-structures, unowned, friendly or personal property.
function MODULE:IsEnemyBuilding(ply, ent)
    return (ent.IsBWBase or props:IsProp(ent)) and hostile(ply, ent) == true
end

--- Carries fractions on the structure so small multipliers preserve their advertised value. Server only.
---@param ent Entity # Valid prop or equipment receiving damage.
---@param damage number # Positive final damage after resistance and skill limits.
---@return integer applied # Whole HP to subtract before clamping to remaining health.
function MODULE:WholeDamage(ent, damage)
    local b = entry(ent)
    local total = damage + (b.fraction or 0)
    local whole = math.floor(total + 0.000001)
    b.fraction = math.max(0, total - whole)
    return whole
end

local function clearFocus(s, cooldown)
    local l = s.life
    l.weakTarget, l.hits, l.weakEnd = nil, nil, nil
    runtime:Clock(s, "weakness", cooldown)
end

local function exposed(s, ent, now)
    local l = s.life
    return l.weakTarget == ent and l.hits == 3 and (l.weakEnd or 0) > now
end

-- Charge progress belongs to the attacker. Only a mastered exposure can be shared.
local function weakness(s, ent, b, now)
    local ply, l = s.ply, s.life
    if l.weakTarget and (l.weakTarget ~= ent or (l.weakEnd or 0) <= now) then clearFocus(s) end
    local faction = ply:GetFactionID()
    if not s.v.weakness and not faction then return 1 end
    local group = faction or s.key
    if b.locks and (b.locks[group] or 0) > now then return 1 end
    local owner = s.v.weakness and exposed(s, ent, now) and s
    if not owner and faction then
        for ally, other in pairs(runtime.State) do
            if other.v.weakness == 3 and exposed(other, ent, now) and IsValid(ally) and ally:Alive()
                and ply:IsFactionMember(ally) then
                owner = other
                break
            end
        end
    end
    if owner then
        b.locks = b.locks or {}
        for id, deadline in pairs(b.locks) do
            if deadline <= now then b.locks[id] = nil end
        end
        b.locks[group] = now + 10
        clearFocus(owner, 10)
        if owner ~= s and l.weakTarget == ent then clearFocus(s, 10) end
        return owner.v.weakness == 1 and 1.25 or 1.40
    end
    if s.v.weakness then
        l.weakTarget, l.hits = ent, (l.hits or 0) + 1
        l.weakEnd = now + (l.hits == 3 and 6 or 5)
        runtime:Clock(s, "weakness", nil, l.weakEnd, l.hits)
    end
    return 1
end

--- Advances or consumes a structural weakness once per distinct shot. Server only.
---@param ply Player # Authenticated attacker damaging enemy property.
---@param ent Entity # Structure already accepted by the damage route.
---@param info CTakeDamageInfo # Hit used to distinguish secondary splash damage.
---@return number factor # One unless an exposed weakness was consumed.
function MODULE:Attack(ply, ent, info)
    local s = runtime.State[ply]
    if not s or not ply:Alive() or info:GetDamageCustom() == 47802 or not hostile(ply, ent) then return 1 end
    local b, now = entry(ent), CurTime()
    if b.shot == now and b.shooter == ply then return b.factor end
    b.shot, b.shooter, b.factor = now, ply, weakness(s, ent, b, now)
    return b.factor
end

-- Divide one damage budget among the closest visible targets, independent of entity iteration order.
local function spread(mod, ply, ent, damage)
    local point, closest = ent:WorldSpaceCenter(), {}
    for _, other in ipairs(ents.FindInSphere(point, 160)) do
        --- A nearby prop may carry an administrative protection flag.
        ---@cast other BWSkillObject
        if other ~= ent and props:IsProp(other) and not other.BWJailPanel and other:Health() > 0
            and not other:IsMarkedForDeletion() and hostile(ply, other) and ent:Visible(other) then
            local distance = point:DistToSqr(other:WorldSpaceCenter())
            for i = 1, 3 do
                local prev = closest[i]
                if not prev or distance < prev.distance
                    or (distance == prev.distance and other:EntIndex() < prev.target:EntIndex()) then
                    table.insert(closest, i, { target = other, attacker = ply, distance = distance })
                    closest[4] = nil
                    break
                end
            end
        end
    end
    local queue = mod.State.splash
    for _, hit in ipairs(closest) do
        hit.amount = damage / #closest
        queue[#queue + 1] = hit
    end
end

local function splash(mod)
    local queue = mod.State.splash
    for i = #queue, 1, -1 do
        local hit = queue[i]
        queue[i] = nil
        local ply, ent = hit.attacker, hit.target
        if IsValid(ply) and IsValid(ent) and not ent:IsMarkedForDeletion() and hostile(ply, ent) then
            local info = DamageInfo()
            info:SetAttacker(ply)
            info:SetInflictor(game.GetWorld())
            info:SetDamageType(DMG_BLAST)
            info:SetDamageCustom(47802)
            info:SetDamage(hit.amount)
            ent:TakeDamageInfo(info)
        end
    end
end

-- Do not strand a damaged machine in shutdown after a skill reset or ownership transfer.
local function failsafe(ent, defender)
    local reduction = defender and defender.v.failsafe
    if ent:Health() >= ent:GetMaxHealth() * 0.15 or (ent:Health() <= 0 and not ent.BWFailsafe) then reduction = nil end
    if ent.BWFailsafe == reduction then return end
    ent.BWFailsafe = reduction
    shutdowns[ent] = reduction
    ent:SetNWBool("bw_Failsafe", reduction ~= nil)
end

--- Records only actual property HP losses, including lethal hits before ownership disappears. Server only. Returns nothing.
---@param ent Entity # Prop or equipment with its new HP already applied.
---@param info CTakeDamageInfo # Event used to credit the attacker and identify explosions.
---@param applied integer # Whole HP removed by the hit.
function MODULE:Damaged(ent, info, applied)
    local raids = BW.Loader.Modules.raids
    if raids and applied > 0 then raids:Engage(ent, info) end
    --- Electrical devices expose additional damage state.
    ---@cast ent BWSkillObject
    local now, b = CurTime(), entry(ent)
    local ply, owner = info:GetAttacker(), ownership:GetObjectOwner(ent)
    local s, defender = runtime.State[ply], runtime.State[owner]
    b.hurt = now
    local record = reinforced[ent]
    if record then
        record.remaining = math.max(0, (record.remaining or record.max - record.base) - applied)
    end
    if ent.IsBWElectric then failsafe(ent, defender) end
    if not s or not IsValid(ply) or not ply:IsPlayer() or not hostile(ply, ent) then return end
    --- Only player damage can advance personal achievements.
    ---@cast ply Player
    local achievements = BW.Loader.Modules.achievements
    if achievements and applied > 0 then
        achievements:Record(ply, "siege", applied)
        if info:IsDamageType(DMG_BLAST) then achievements:Record(ply, "blast", applied) end
        if ent:Health() <= 0 then
            achievements:Record(ply, "breaches")
            if ent.IsBWElectric then achievements:Record(ply, "blackout") end
        end
    end
    runtime:Combat(ply)
    if owner then runtime:Combat(owner) end
    local source = info:GetInflictor()
    if info:GetDamageCustom() == 47802 or IsValid(source) and source.IsBWTurret then return end
    local v, l = s.v, s.life
    if ent.IsBWElectric and v.emp and ent:Health() > 0 and ent:Health() < ent:GetMaxHealth() * 0.30
        and ent:Health() + applied >= ent:GetMaxHealth() * 0.30 and (b.emp or 0) <= now
        and ent:GetNWFloat("bw_EMP", 0) <= now then
        b.emp = now + 45
        ent:SetNWFloat("bw_EMP", now + v.emp)
        runtime:Clock(s, "emp", 45, now + v.emp)
    end
    if v.demolition_expert and info:IsDamageType(DMG_BLAST) and (l.spread or 0) <= now then
        l.spread = now + 1
        spread(self, ply, ent, applied * v.demolition_expert / 100)
    end
    if not (v.combat_rush or v.breach_signal) or not props:IsProp(ent) or ent:GetMaxHealth() < 50 then return end
    if l.breachTarget ~= ent or now >= (l.breachUntil or 0) then l.contribution = 0 end
    l.breachTarget, l.breachUntil = ent, now + 10
    l.contribution = l.contribution + applied
    if ent:Health() > 0 or l.contribution < ent:GetMaxHealth() * 0.25 then return end
    if v.combat_rush and (s.cool.combat_rush or 0) <= now then
        l.rush = now + 3
        runtime:Clock(s, "combat_rush", 10, l.rush)
    end
    if v.breach_signal and (l.breachEnd or 0) <= now then
        l.breach, l.breachEnd, l.signal = ent:WorldSpaceCenter(), now + v.breach_signal, now
        runtime:Clock(s, "breach_signal", nil, l.breachEnd)
    end
end

--- Activates the owner's emergency reserve only on an actual external power loss. Server only. Returns nothing.
---@param ent Entity # Electrical consumer previously supplied by the grid.
function MODULE:PowerLost(ent)
    local owner = ownership:GetObjectOwner(ent)
    local s, b = runtime.State[owner], entry(ent)
    if not s or not s.v.battery or (b.battery or 0) > CurTime() then return end
    b.battery = CurTime() + 90
    ent:SetNWFloat("bw_Reserve", CurTime() + s.v.battery)
    runtime:Clock(s, "battery", 90, CurTime() + s.v.battery)
end

local function release(ent, record)
    reinforced[ent] = nil
    if not IsValid(ent) or ent:GetMaxHealth() ~= record.max then return end
    ent:SetMaxHealth(record.base)
    if ent:Health() <= 0 then return end
    local remaining = record.remaining or math.max(0, ent:Health() - record.base)
    ent:SetHealth(math.Clamp(ent:Health() - remaining, 1, record.base))
end

local function reinforcement(s)
    return s.v.reinforce or (s.v.service and 4)
end

local function reinforce(s, ent)
    local bonus = reinforcement(s)
    if not bonus or not props:IsProp(ent) or not props:CanEdit(s.ply, ent) then return end
    if reinforced[ent] or ent:Health() <= 0 or ent:GetMaxHealth() <= 0 then return end
    local count = 0
    for _, record in pairs(reinforced) do
        if record.owner == s.ply then count = count + 1 end
    end
    if count >= (s.v.reinforce and 5 or 1) then return end
    local base = ent:GetMaxHealth()
    local max = base + math.ceil(base * bonus / 100)
    reinforced[ent] = { base = base, max = max, owner = s.ply, bonus = bonus, remaining = max - base }
    ent:SetMaxHealth(max)
    ent:SetHealth(math.min(max, ent:Health() + max - base))
    local achievements = BW.Loader.Modules.achievements
    if achievements then achievements:Record(s.ply, "reinforced") end
end

local function eligible(s, ent, range, now)
    if not IsValid(ent) or not ent.IsBWBase or ent:IsMarkedForDeletion() or ent:Health() <= 0
        or ent:Health() >= ent:GetMaxHealth() then return false end
    local b = entry(ent)
    if now - (b.hurt or -10) < 10 or (b.nextRepair or 0) > now then return false end
    local ply = s.ply
    local origin = ply:GetShootPos()
    if ent:NearestPoint(origin):DistToSqr(origin) > range ^ 2 or not ply:Visible(ent) then return false end
    local owner = ownership:GetObjectOwner(ent)
    return owner == ply or ((s.v.repair or 0) >= 2 and IsValid(owner) and ply:IsFactionMember(owner)
        and props:CanTouch(ply, ent, props.Toolgun, "weld"))
end

local function repair(s, ent, rate)
    local max = ent:GetMaxHealth()
    local amount = math.min(max - ent:Health(), math.max(1, math.floor(max * rate)))
    -- Charge whole currency units and carry prepaid cents so even a short tick earns the discount.
    local cents = amount * (100 - (s.v.economy or 0)) - (s.repairCredit or 0)
    local cost = math.ceil(cents / 100)
    if cost > 0 and not s.ply:RemoveMoney(cost, "Field repair") then return false end
    s.repairCredit = cost * 100 - cents
    entry(ent).nextRepair = CurTime() + 1
    ent:SetHealth(ent:Health() + amount)
    local achievements = BW.Loader.Modules.achievements
    local payday = BW.Loader.Modules.payday
    if payday then payday:Activity(s.ply) end
    if achievements then
        achievements:Record(s.ply, "repairs", amount)
        if ownership:GetObjectOwner(ent) ~= s.ply then achievements:Record(s.ply, "support", amount) end
    end
    if ent.BWFailsafe then failsafe(ent, runtime.State[ownership:GetObjectOwner(ent)]) end
    return true
end

--- Gives a temporary kit the first repair rank without changing the saved build. Server only.
---@param ply Player # Builder holding crouch and use.
---@return integer? rank # Learned repair rank or one with a kit, nil when neither is available.
function MODULE:RepairRank(ply)
    local s = runtime.State[ply]
    if not s then return end
    if s.v.repair then return s.v.repair end
    local effects = BW.Loader.Modules.effects
    --- Skill state depends on the active effect store.
    ---@cast effects BWEffects
    if effects:HasAbility(ply, "FieldRepair") then return 1 end
end

local function work(s, now)
    local ply, v, l = s.ply, s.v, s.life
    if l.weakTarget and (not IsValid(l.weakTarget) or (l.weakEnd or 0) <= now) then clearFocus(s) end
    if l.breach and now < l.breachEnd and now >= l.signal then
        runtime:Pulse(ply, l.breach, true)
        l.signal = now + 1
    end
    if not ply:Alive() or not ply:KeyDown(IN_USE)
        or not ply:KeyDown(IN_DUCK) or BW.IsJailed(ply)
        or BW.IsBuildBanned(ply) or now - (l.hurt or -1) < 1 then
        l.work = nil
        return
    end
    local rank = MODULE:RepairRank(ply)
    if not rank and not v.service then
        l.work = nil
        return
    end
    local ent = ply:GetEyeTraceNoCursor().Entity
    local range = 120 + (v.service or 0)
    if not IsValid(ent) or ent:IsWorld() or ent:IsMarkedForDeletion()
        or ply:GetShootPos():DistToSqr(ent:NearestPoint(ply:GetShootPos())) > range ^ 2 then
        l.work = nil
        return
    end
    if l.work ~= ent then l.work, l.workAt = ent, now + 1 end
    if now < l.workAt then return end
    l.workAt = now + 1
    if props:IsProp(ent) then
        if now - (entry(ent).hurt or -10) >= 10 then reinforce(s, ent) end
        return
    end
    if not rank or not eligible(s, ent, range, now) then return end
    local rate = rank == 1 and 0.03 or 0.05
    if not repair(s, ent, rate) or rank < 3 then return end
    local extra = 0
    for _, other in ipairs(ents.FindInSphere(ent:GetPos(), 120)) do
        if other ~= ent and eligible(s, other, range, now) and repair(s, other, rate / 2) then
            extra = extra + 1
            if extra == 2 then break end
        end
    end
end

--- Installs per-object cooldowns and server-validated use interactions. Server only. Returns nothing.
function MODULE:Init()
    runtime = assert(BW.Loader.Modules.skillstate)
    props, ownership = assert(BW.Loader.Modules.propprotection), assert(BW.Loader.Modules.ownership)
    self.State.buildings = self.State.buildings or {}
    self.State.reinforced = self.State.reinforced or {}
    self.State.shutdowns = self.State.shutdowns or {}
    self.State.splash = {}
    buildings, reinforced, shutdowns = self.State.buildings, self.State.reinforced, self.State.shutdowns
    self:Hook("EntityRemoved", function(_, ent) buildings[ent], reinforced[ent], shutdowns[ent] = nil, nil, nil end)
    self:Timer("Repairs", 0.1, 0, function(mod)
        splash(mod)
        local now = CurTime()
        for ply, s in pairs(runtime.State) do
            if IsValid(ply) then work(s, now) end
        end
    end)
    self:Timer("Reinforcement", 1, 0, function()
        for ent in pairs(shutdowns) do
            if IsValid(ent) then failsafe(ent, runtime.State[ownership:GetObjectOwner(ent)]) end
        end
        for ent, record in pairs(reinforced) do
            local s = runtime.State[record.owner]
            if not IsValid(ent) or not s or reinforcement(s) ~= record.bonus
                or ownership:GetObjectOwner(ent) ~= record.owner then release(ent, record) end
        end
    end)
end
