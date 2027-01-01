if SERVER then
    AddCSLuaFile()
end

---@class BWElectric : BWBaseEntity # Common power settings and local storage for electrical equipment.
---@field PowerUsage integer # Watts required to run a consumer. Leave at zero for generators.
---@field PowerOutput integer # Rated generator output in watts. Leave at zero for consumers.
---@field PowerRadius number # Generator reach in Source units. Zero disables supply.
---@field EnergyCapacity integer # Maximum stored joules. Storage starts empty and zero disables it.
---@field ChargeRate integer # Joules restored each second on full external power. Zero disables charging.
---@field SparkInterval integer # Whole seconds between powered discharges in water. Zero disables discharges.
---@field SparkDamage number # Base shock damage per nearby player per discharge. Zero leaves only sound and sparks.
---@field SparkRadius number # Shock range in Source units from the spark. Zero disables player damage.
---@field nextSparkAt? number # Earliest server time in seconds for the next discharge after the first one.
---@field BlastDamage number # Base damage at the center of the destruction blast. Zero leaves only the effect.
---@field BlastRadius number # Distance in Source units where blast damage falls to zero.
---@field BWFailsafe? number # Percentage of destruction damage prevented by the owner's Failsafe.
---@field GetExternalPower fun(self: BWElectric): boolean # True while the server allocates the full demand.
---@field SetExternalPower fun(self: BWElectric, supplied: boolean) # Internal network setter. Use SetPowerInput on the server.
---@field GetStoredEnergy fun(self: BWElectric): integer # Current reserve in whole joules.
---@field SetStoredEnergy fun(self: BWElectric, joules: integer) # Internal server setter for the reserve.
---@field OnPowerChanged? fun(self: BWElectric, state: string, previous: string) # Optional server callback when the supply state changes.
---@field OnPoweredTick? fun(self: BWElectric) # Optional server callback for each powered second, including the last second on reserve.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_base"
ENT.PrintName = BW.Config.Text.Entities.Electric
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.IsBWElectric = true

ENT.PowerUsage = 0
ENT.PowerOutput = 0
ENT.PowerRadius = 0
ENT.EnergyCapacity = 0
ENT.ChargeRate = 1

--- Reserves Bool 0 and Int 0 for power. Derived classes can use the next slots. Shared. Returns nothing.
function ENT:SetupDataTables()
    self:NetworkVar("Bool", 0, "ExternalPower")
    self:NetworkVar("Int", 0, "StoredEnergy")
end

--- Resolves the operating state from the supply and local reserve. Shared.
---@return string state # Idle for unconfigured equipment, otherwise Generator, Powered, Battery or Waiting.
function ENT:GetPowerState()
    if self:GetNWBool("bw_Failsafe", false) or self:GetNWFloat("bw_EMP", 0) > CurTime() then return "Waiting" end
    if self.PowerUsage <= 0 then return self.PowerOutput > 0 and "Generator" or "Idle" end
    if self:GetExternalPower() then return "Powered" end
    if self:GetNWFloat("bw_Reserve", 0) > CurTime() then return "Battery" end
    -- One second of work costs the full rated draw, even with partial external supply.
    if self.EnergyCapacity >= self.PowerUsage and self:GetStoredEnergy() >= self.PowerUsage then return "Battery" end
    return "Waiting"
end

--- Checks whether the device can perform a full second of work. Shared.
---@return boolean powered # False for an unconfigured device or a consumer waiting for power.
function ENT:IsPowered()
    local state = self:GetPowerState()
    return state ~= "Waiting" and state ~= "Idle"
end

if CLIENT then return end

ENT.SparkInterval = 2
ENT.SparkDamage = 5
ENT.SparkRadius = 100
ENT.BlastDamage = 40
ENT.BlastRadius = 150

---@type BWBaseEntity # Bind the actual parent even when a generator or consumer inherits this Think method.
local base = baseclass.Get(ENT.Base)

--- Checks a candidate without reserving any watts. Override to restrict access by owner. Server only.
---@param other Entity # Potential consumer, independent of use and touch permissions.
---@return boolean eligible # True for a live consumer within this generator's configured radius.
function ENT:CanSupplyPower(other)
    if not self:IsPowered() then return false end
    if self.PowerOutput <= 0 or self.PowerRadius <= 0 or self:Health() <= 0 or self:IsMarkedForDeletion() then return false end
    if not IsValid(other) or other == self or other:IsMarkedForDeletion() then return false end
    --- Only electrical objects carry a power demand.
    ---@cast other BWElectric
    if not other.IsBWElectric or other.PowerUsage <= 0 or other:Health() <= 0 then return false end
    return self:GetPos():DistToSqr(other:GetPos()) <= self.PowerRadius * self.PowerRadius
end

local function notifyChange(ent, previous)
    if not ent.OnPowerChanged then return end
    local state = ent:GetPowerState()
    if state ~= previous then ent:OnPowerChanged(state, previous) end
end

--- Replaces the current allocation. Partial supply neither runs the device nor charges it. Server only. Returns nothing.
---@param watts number # Total allocated watts until the next change. Pass zero on disconnection.
function ENT:SetPowerInput(watts)
    if self.PowerUsage <= 0 or self:Health() <= 0 or self:IsMarkedForDeletion() then return end
    local supplied = watts >= self.PowerUsage
    if supplied == self:GetExternalPower() then return end

    local previous = self:GetPowerState()
    self:SetExternalPower(supplied)
    local skills = BW.Loader.Modules.skillbuild
    --- The emergency reserve is optional while the skill module reloads.
    ---@cast skills BWSkillBuild, +nil
    if not supplied and skills then skills:PowerLost(self) end
    notifyChange(self, previous)
end

local sight = { mask = MASK_SOLID, output = {} }

local function canReach(origin, target, point, ignore)
    sight.start, sight.endpos, sight.filter = origin, point, ignore
    local hit = util.TraceLine(sight) or sight.output
    return hit.Entity == target or not (hit.Hit or hit.StartSolid or hit.AllSolid)
end

local function blastTarget(ent, origin, radius, damage, attacker)
    if not IsValid(ent) or ent:IsMarkedForDeletion() then return end
    if ent:IsPlayer() then
        --- Ignore spectators even when their observer mode leaves them alive.
        ---@cast ent Player
        if not ent:Alive() or ent:GetObserverMode() ~= OBS_MODE_NONE then return end
    elseif not ent.IsBWBase then
        local protection = BW.Loader.Modules.propprotection
        --- Use the same prop classification as the administration tools.
        ---@cast protection BWPropProtection, +nil
        if not protection or not protection:IsProp(ent) then return end
    end

    -- Large props can reach into the blast even when their centers are out of range.
    local point = ent:NearestPoint(origin)
    local distance = origin:Distance(point)
    if distance >= radius or not canReach(origin, ent, point) then return end

    local info = DamageInfo()
    info:SetAttacker(IsValid(attacker) and attacker or game.GetWorld())
    info:SetInflictor(game.GetWorld())
    info:SetDamageType(DMG_BLAST)
    info:SetDamageCustom(47801)
    info:SetDamage(damage * (1 - distance / radius))
    info:SetDamagePosition(point)
    ent:TakeDamageInfo(info)
end

--- Detonates only on lethal damage, regardless of charge. Server only. Returns nothing.
---@param info CTakeDamageInfo # Lethal hit whose attacker retains credit and faction restrictions through the chain.
function ENT:OnDestroyed(info)
    local origin, attacker = self:WorldSpaceCenter(), info:GetAttacker()
    local radius, damage = self.BlastRadius, self.BlastDamage
    if self.BWFailsafe then damage = damage * (1 - self.BWFailsafe / 100) end

    -- Let the hull disappear and the shared DamageInfo finish before starting the next blast.
    timer.Create("BW.Electric.Explode." .. self:GetCreationID(), engine.TickInterval(), 1, function()
        local effect = EffectData()
        effect:SetOrigin(origin)
        effect:SetMagnitude(damage)
        effect:SetScale(1)
        effect:SetFlags(0)
        util.Effect("Explosion", effect, true, true)

        if radius <= 0 or damage <= 0 then return end
        for _, ent in ipairs(ents.FindInSphere(origin, radius)) do
            blastTarget(ent, origin, radius, damage, attacker)
        end
    end)
end

local function shock(ent, ply, origin, rangeSquared)
    if not IsValid(ply) or not ply:Alive() or ply:GetObserverMode() ~= OBS_MODE_NONE then return end
    local target = ply:WorldSpaceCenter()
    if origin:DistToSqr(target) > rangeSquared or not canReach(origin, ply, target, ent) then return end

    local info = DamageInfo()
    info:SetAttacker(game.GetWorld())
    info:SetInflictor(ent)
    info:SetDamageType(DMG_SHOCK)
    info:SetDamage(ent.SparkDamage)
    info:SetDamagePosition(target)
    ply:TakeDamageInfo(info)
end

local function spark(ent)
    -- Keep the flash above the casing even when the device has rolled over.
    local _, top = ent:WorldSpaceAABB()
    local origin = ent:WorldSpaceCenter()
    origin.z = top.z + 2
    local effect = EffectData()
    effect:SetOrigin(origin)
    effect:SetNormal(vector_up)
    effect:SetMagnitude(5)
    effect:SetScale(2)
    effect:SetRadius(6)
    util.Effect("Sparks", effect, true, true)
    util.Effect("StunstickImpact", effect, true, true)
    ent:EmitSound("ambient/energy/spark" .. math.random(1, 6) .. ".wav", 75, 100, 0.8)

    if ent.SparkDamage <= 0 or ent.SparkRadius <= 0 then return end
    local rangeSquared = ent.SparkRadius * ent.SparkRadius
    for _, ply in player.Iterator() do
        shock(ent, ply, origin, rangeSquared)
        if not IsValid(ent) or ent:IsMarkedForDeletion() then return end
    end
end

--- Shares the parent's one-second water check with charging and work. Server only.
---@return boolean scheduled # True preserves the next check scheduled by bw_base.
function ENT:Think()
    local scheduled = base.Think(self)
    if not IsValid(self) or self:IsMarkedForDeletion() or not self:IsPowered() then return scheduled end
    if self.inWater and self.SparkInterval > 0 and CurTime() >= (self.nextSparkAt or 0) then
        self.nextSparkAt = CurTime() + self.SparkInterval
        spark(self)
        if not IsValid(self) or self:IsMarkedForDeletion() then return scheduled end
    end

    -- A derived action can change the supply for the next tick. Bill this tick to its original source.
    local supplied = self:GetExternalPower()
    if self.OnPoweredTick then
        self:OnPoweredTick()
        if not IsValid(self) or self:IsMarkedForDeletion() then return scheduled end
    end
    if self.PowerUsage <= 0 or self.EnergyCapacity <= 0 then return scheduled end
    if not supplied and self:GetNWFloat("bw_Reserve", 0) > CurTime() then return scheduled end

    local energy = self:GetStoredEnergy()
    local change = supplied and self.ChargeRate or -self.PowerUsage
    local remaining = math.Clamp(energy + change, 0, self.EnergyCapacity)
    if remaining == energy then return scheduled end

    local previous = self:GetPowerState()
    self:SetStoredEnergy(remaining)
    notifyChange(self, previous)
    return scheduled
end
