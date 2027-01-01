---@class BWSkillVitals : BWModule # Resolves spawn bonuses, out-of-combat recovery and kill rewards.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Skill Vitals"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "effects", "skillstate", "factions" }

---@type BWEffects # Reads current bonuses without persisting health or armor.
local effects
---@type BWSkillState # Combat timestamps and active team support skills.
local runtime

local function restore(ply, health)
    if health > 0 and ply:Health() < ply:GetMaxHealth() then
        ply:SetHealth(math.min(ply:GetMaxHealth(), ply:Health() + health))
    end
end

-- Consume short-lived armor first. Ordinary armor is never counted towards a refundable grant.
local grants = { "temporary", "coreRepair", "repaired", "emergency", "execution", "armor" }

--- Credits only the armor actually gained from one skill. Server only. Returns nothing.
---@param ply Player # Recipient of the grant.
---@param source string # Grant name identifying the effect to remove on reset or expiry.
---@param amount number # Requested armor points before capacity limits.
---@param limit? number # Optional lower ceiling for passive recovery.
function MODULE:GiveArmor(ply, source, amount, limit)
    local life, before = self.State[ply], ply:Armor()
    local maximum = math.min(ply:GetMaxArmor(), limit or ply:GetMaxArmor())
    if not life or amount <= 0 or before >= maximum then return end
    ply:SetArmor(math.min(maximum, before + amount))
    local added = ply:Armor() - before
    if source == "repaired" and limit then
        local s = runtime.State[ply]
        local bonus = s and s.v.steel_core
        if bonus then
            -- Record the excess now. Later pickups above the recovery cap must survive a Bulwark reset.
            local extra = math.min(added, math.max(0, ply:Armor() - (limit - bonus)))
            life.coreRepair = (life.coreRepair or 0) + extra
            added = added - extra
        end
    end
    life[source] = (life[source] or 0) + added
end

--- Accounts for damage before low-health abilities grant new armor. Server only. Returns nothing.
---@param ply Player # Player whose engine armor reduction has completed.
---@param before number # Armor immediately before the damage event.
function MODULE:SpentArmor(ply, before)
    local life, spent = self.State[ply], before - ply:Armor()
    if not life or spent <= 0 then return end
    for _, source in ipairs(grants) do
        local amount = life[source] or 0
        local used = math.min(amount, spent)
        life[source], spent = amount - used, spent - used
        if spent == 0 then break end
    end
end

--- Removes any unspent armor from an expired grant. Server only. Returns nothing.
---@param ply Player # Player retaining the rest of their armor.
---@param source string # Grant name used by GiveArmor.
function MODULE:RevokeArmor(ply, source)
    local life = self.State[ply]
    if not life or not life[source] then return end
    if life[source] > 0 then ply:SetArmor(math.max(0, ply:Armor() - life[source])) end
    life[source] = nil
end

-- Sandbox sets class maxima before PlayerSetModel. Consume the spawn once, even if a model changes later.
local function spawnBonuses(mod, ply)
    local life = mod.State[ply]
    if not life or not life.pending or not IsValid(ply) or not ply:Alive() or not effects:IsReady(ply)
        or not runtime:Get(ply) then return end
    life.pending = nil
    local health = effects:GetValue(ply, "SpawnHealth", 0)
    local armor = effects:GetValue(ply, "SpawnArmor", 0)
    local capacity = effects:GetValue(ply, "MaxArmor", 0)
    life.baseHealth, life.baseArmor = ply:GetMaxHealth(), ply:GetMaxArmor()
    health = math.min(health, math.max(0, BW.Config.Skills.Limits.Health - life.baseHealth))
    life.health, life.capacity = health, capacity
    if health > 0 then ply:SetMaxHealth(life.baseHealth + health) end
    if capacity > 0 then ply:SetMaxArmor(life.baseArmor + capacity) end
    restore(ply, health)
    mod:GiveArmor(ply, "armor", armor)
end

--- Removes this life's spawn grants without healing or overwriting another system's limits. Server only. Returns nothing.
---@param ply Player # Living player whose build has been reset or suspended.
---@param branch? integer # Branch being removed, omitted to revoke all grants.
function MODULE:Reset(ply, branch)
    local life = self.State[ply]
    if not life or not IsValid(ply) then return end
    if not branch or branch == 1 or branch == 6 then self:RevokeArmor(ply, "coreRepair") end
    if not branch or branch == 6 then
        self:RevokeArmor(ply, "repaired")
        self:RevokeArmor(ply, "emergency")
        life.fraction = nil
    end
    if not branch or branch == 7 then self:RevokeArmor(ply, "execution") end
    if branch and branch ~= 1 then return end
    self:RevokeArmor(ply, "temporary")
    self:RevokeArmor(ply, "armor")
    if not life.baseHealth then return end
    if life.health > 0 and ply:GetMaxHealth() == life.baseHealth + life.health then
        ply:SetMaxHealth(life.baseHealth)
        if ply:Health() > life.baseHealth then ply:SetHealth(life.baseHealth) end
    end
    if life.capacity > 0 and ply:GetMaxArmor() == life.baseArmor + life.capacity then
        ply:SetMaxArmor(life.baseArmor)
    end
    if ply:Armor() > ply:GetMaxArmor() then ply:SetArmor(ply:GetMaxArmor()) end
    life.baseHealth = nil
end

-- Combat handlers record player hits even when a shield catches the entire hit.
local function rested(ply, life, now)
    local s = runtime.State[ply]
    local last = math.max(life.combat, s and s.life.lastCombat or 0)
    local settings = BW.Config.Skills
    if now - last < settings.MinRecoveryDelay then return false end
    return now - last >= settings.RecoveryDelay - effects:GetValue(ply, "RecoveryHaste", 0)
end

local function share(mod, ply, life, health, now)
    local s = runtime.State[ply]
    if not s or not s.v.field_medicine or health <= 0 or not ply:InFaction() then return end
    local closest, range = nil, 300 ^ 2
    for _, ally in player.Iterator() do
        local other = mod.State[ally]
        if other and ally ~= ply and ally:Alive() and ply:IsFactionMember(ally) and ally:Health() < ally:GetMaxHealth()
            and rested(ally, other, now) then
            local distance = ply:GetPos():DistToSqr(ally:GetPos())
            if distance <= range and ply:Visible(ally) then closest, range = ally, distance end
        end
    end
    if not closest then return end
    local target = mod.State[closest]
    if (target.shareEnd or 0) <= now then target.shareEnd, target.shared = now + 5, 0 end
    -- Do not bank unused whole heals when several medics reach the same target.
    local amount = (life.fraction or 0) + health * s.v.field_medicine
    life.fraction = amount % 100
    local heal = math.min(math.floor(amount / 100), 3 - target.shared)
    target.shared = target.shared + heal
    restore(closest, heal)
end

local function recover(mod)
    local now = CurTime()
    local settings = BW.Config.Skills
    for ply, life in pairs(mod.State) do
        if IsValid(ply) and ply:Alive() and now >= life.nextTick and rested(ply, life, now) then
            life.nextTick = now + 5
            local health = effects:GetValue(ply, "HealthRegen", 0)
            if ply:Health() < ply:GetMaxHealth() * 0.5 then
                health = health + effects:GetValue(ply, "SecondWind", 0)
            end
            restore(ply, health)
            mod:GiveArmor(ply, "repaired", effects:GetValue(ply, "ArmorRegen", 0),
                settings.ArmorRecoveryCap + effects:GetValue(ply, "ArmorReserve", 0))
            share(mod, ply, life, health, now)
        end
    end
end

--- Tracks each normal life once. Server only. Returns nothing.
function MODULE:Init()
    effects = assert(BW.Loader.Modules.effects)
    runtime = assert(BW.Loader.Modules.skillstate)
    for _, ply in ipairs(player.GetAll()) do
        self.State[ply] = self.State[ply] or { combat = CurTime(), nextTick = 0 }
    end
    self:Hook("PlayerSpawn", function(mod, ply, transition)
        mod.State[ply] = { combat = CurTime(), nextTick = 0, pending = not transition }
    end)
    self:Hook("PlayerSetModel", spawnBonuses)
    self:Hook("StartCommand", function(mod, ply)
        -- Late Steam authentication can finish after the initial model has been set.
        local life = mod.State[ply]
        if life and life.pending then spawnBonuses(mod, ply) end
    end)
    self:Hook("PlayerDisconnected", function(mod, ply) mod.State[ply] = nil end)
    self:Timer("Recovery", 1, 0, recover)
end
