if SERVER then
    AddCSLuaFile()
end

---@class BWElectric : BWBaseEntity # Common power settings and local storage for electrical equipment.
---@field PowerUsage integer # Base wattage before upgrades. Leave at zero for generators.
---@field PowerOutput integer # Rated generator output in watts. Leave at zero for consumers.
---@field PowerRadius number # Base generator reach in Source units before upgrades. Zero disables supply.
---@field BasePrice? integer|string # Catalog price in currency units, absent on devices without upgrades.
---@field Dispenser? string # Public use action for supply stations, absent on other equipment.
---@field EnergyCapacity integer # Maximum stored joules. Storage starts empty and zero disables it.
---@field ChargeRate integer # Base joules stored per grid transfer. Zero disables charging.
---@field extraCharge? number # Spare watts allocated to faster charging on the server, zero when disconnected.
---@field chargeRemainder? number # Fraction of a joule carried between server ticks until the battery fills.
---@field GetActionCost? fun(self: BWElectric): integer # Devices that spend their own charge per action return the required joules here. Others discharge each second.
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

--- Reads the installed level, including purchases made before the first upgrade. Shared.
---@return integer level # One-based index into the configured equipment levels.
function ENT:GetUpgradeLevel()
    return math.Clamp(self:GetNWInt("bw_UpgradeLevel", 1), 1, #BW.Config.Equipment.Levels)
end

--- Quotes the next upgrade from the base price without compounding previous charges. Shared.
---@return integer|string? cost # Whole currency units, or nil at maximum level or without a valid price.
function ENT:GetUpgradeCost()
    local step = BW.Config.Equipment.Levels[self:GetUpgradeLevel() + 1]
    local big = BW.Loader.Modules.bigint
    --- The same exact price arithmetic runs on the HUD and in the purchase command.
    ---@cast big BWBigInt, +nil
    if not step or not big then return end
    local price = big.Normalize(self:GetNWString("bw_PaidPrice", "")) or big.Normalize(self.BasePrice)
    if not price or big.Compare(price, 0) <= 0 then return end
    local cost = big.Percent(price, step.Cost)
    if cost and big.Compare(cost, 0) > 0 then return cost end
end

--- Reads the demand used for grid allocation and the equipment label. Shared.
---@return integer watts # Current draw in watts, zero for generators and passive devices.
function ENT:GetPowerUsage()
    return self.PowerUsage
end

--- Applies the installed output upgrade to the generator's rated capacity. Shared.
---@return integer watts # Maximum simultaneous load in whole watts, zero for consumers.
function ENT:GetPowerOutput()
    local step = BW.Config.Equipment.Levels[self:GetUpgradeLevel()]
    return math.max(0, math.floor(self.PowerOutput * step.Output / 100 + 0.5) - self:GetNWInt("bw_Leech", 0))
end

--- Scale the original generator reach independently of output and previous upgrades. Shared.
---@return integer radius # Current supply radius in whole Source units, zero for consumers.
function ENT:GetPowerRadius()
    local step = BW.Config.Equipment.Levels[self:GetUpgradeLevel()]
    return math.floor(self.PowerRadius * step.Radius / 100 + 0.5)
end

local function disabled(ent)
    if ent:GetNWBool("bw_Offline", false) then return "Idle" end
    local now = CurTime()
    if ent:GetNWBool("bw_Failsafe", false) or ent:GetNWFloat("bw_EMP", 0) > now
        or ent:GetNWFloat("bw_BombEMP", 0) > now then return "Waiting" end
end

--- Resolves the operating state from the supply and local reserve. Shared.
---@return string state # Idle for unconfigured equipment, otherwise Generator, Powered, Battery or Waiting.
function ENT:GetPowerState()
    local stopped = disabled(self)
    if stopped then return stopped end
    if self.PowerUsage <= 0 then return self.PowerOutput > 0 and "Generator" or "Idle" end
    if self:GetExternalPower() then return "Powered" end
    if self:GetNWFloat("bw_Reserve", 0) > CurTime() then return "Battery" end
    local required = self.GetActionCost and self:GetActionCost() or self:GetPowerUsage()
    if self.EnergyCapacity >= required and self:GetStoredEnergy() >= required then return "Battery" end
    return "Waiting"
end

--- Checks whether the device has power. Metered actions still require enough charge. Shared.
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

--- Checks the consumer conditions shared by all standard generators. Server only.
---@return boolean eligible # True when this live device can accept grid power before testing distance.
function ENT:CanReceivePower()
    return self.PowerUsage > 0 and self:Health() > 0 and not self:IsMarkedForDeletion() and not disabled(self)
end

--- Checks a candidate without reserving any watts. Override to restrict access by owner. Server only.
---@param other Entity # Potential consumer, independent of use and touch permissions.
---@param radius? number # Upgraded radius in Source units cached by the grid for this pass. Defaults to the current radius.
---@return boolean eligible # True for a live consumer within this generator's upgraded radius.
function ENT:CanSupplyPower(other, radius)
    if not self:IsPowered() then return false end
    if self.PowerOutput <= 0 or self.PowerRadius <= 0 or self:Health() <= 0 or self:IsMarkedForDeletion() then return false end
    if not IsValid(other) or other == self then return false end
    --- Only electrical objects carry a power demand.
    ---@cast other BWElectric
    if not other.IsBWElectric then return false end
    -- Existing devices may still have the previous base during Auto Refresh.
    local accepts = other.CanReceivePower or ENT.CanReceivePower
    if not accepts(other) then return false end
    radius = radius or self:GetPowerRadius()
    return self:GetPos():DistToSqr(other:GetPos()) <= radius * radius
end

local function notifyChange(ent, previous)
    if not ent.OnPowerChanged then return end
    local state = ent:GetPowerState()
    if state ~= previous then ent:OnPowerChanged(state, previous) end
end

local function chargeBattery(ent)
    local energy = ent:GetStoredEnergy()
    if energy >= ent.EnergyCapacity then return end

    -- The grid already controls the transfer frequency. Keep partial bonus joules between transfers.
    local charge = ent.ChargeRate + ent.extraCharge + (ent.chargeRemainder or 0)
    local whole = math.floor(charge)
    local remaining = math.min(energy + whole, ent.EnergyCapacity)
    ent.chargeRemainder = remaining < ent.EnergyCapacity and charge - whole or 0
    if remaining == energy then return end
    ent:SetStoredEnergy(remaining)

    -- Wake a depleted turret as soon as it can afford another shot.
    if ent.GetActionCost then
        local cost = ent:GetActionCost()
        if energy < cost and remaining >= cost then ent:NextThink(CurTime()) end
    end
end

--- Applies one grid transfer. Partial supply neither runs the device nor charges it. Server only. Returns nothing.
---@param watts number # Total allocation including any extra charging watts. Pass zero on disconnection.
function ENT:SetPowerInput(watts)
    if self.PowerUsage <= 0 or self:Health() <= 0 or self:IsMarkedForDeletion() then return end
    local demand = self:GetPowerUsage()
    local supplied = watts >= demand
    local previous = supplied ~= self:GetExternalPower() and self:GetPowerState()
    self.extraCharge = math.max(0, watts - demand)
    if supplied and self.EnergyCapacity > 0 and self.ChargeRate > 0 then chargeBattery(self) end
    if not previous then return end

    self:SetExternalPower(supplied)
    local skills = BW.Loader.Modules.skillbuild
    --- The emergency reserve is optional while the skill module reloads.
    ---@cast skills BWSkillBuild, +nil
    if not supplied and skills and not self:GetNWBool("bw_Offline", false) then skills:PowerLost(self) end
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

--- Keeps work and passive discharge on the parent's one-second water check. Server only.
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
    if supplied or self.PowerUsage <= 0 or self.EnergyCapacity <= 0 then return scheduled end
    if self.GetActionCost or self:GetNWFloat("bw_Reserve", 0) > CurTime() then return scheduled end

    local energy = self:GetStoredEnergy()
    local remaining = math.max(energy - self:GetPowerUsage(), 0)
    if remaining == energy then return scheduled end

    local previous = self:GetPowerState()
    self:SetStoredEnergy(remaining)
    notifyChange(self, previous)
    return scheduled
end
