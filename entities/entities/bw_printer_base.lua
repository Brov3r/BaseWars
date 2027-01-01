if SERVER then AddCSLuaFile() end

---@class BWPrinterLevel # Production and power ratings at one installed equipment level.
---@field Amount integer # Positive whole currency units in each physical stack.
---@field Seconds integer # Powered seconds required to complete one cycle, at least one.
---@field Watts integer # Continuous demand in watts, at least one.

---@class BWPrinterSettings # Shared appearance and production settings for one shop model.
---@field Color string # Palette key used on the casing and in its shop preview.
---@field Material string # Mounted model material path without the file extension.
---@field Levels BWPrinterLevel[] # Production ratings indexed by the installed equipment level.
---@field Lucky boolean # Rolls a payout multiplier once per completed cycle.

---@class BWPrinter : BWElectric # Powered equipment that releases public cash above its casing.
---@field lastSheet? number # Time in seconds of the most recent paper delivery, absent before the first one.
---@field Printer BWPrinterSettings # Rates and finish supplied by the registered shop class.
---@field GetPrintProgress fun(self: BWPrinter): integer # Powered seconds completed in the current cycle.
---@field SetPrintProgress fun(self: BWPrinter, seconds: integer) # Publishes completed work in whole seconds.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_electric"
ENT.PrintName = BW.Config.Text.Entities.Electric
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true

-- baseclass.Get also sets ENT.Base during registration. Keep the electrical parent on both realms.
---@type BWElectric # Provides the power slots and inherits the physical initializer from bw_base.
local electric = baseclass.Get(ENT.Base)

--- Replicates work completed so a power cut freezes the displayed progress too. Shared. Returns nothing.
function ENT:SetupDataTables()
    electric.SetupDataTables(self)
    self:NetworkVar("Int", 1, "PrintProgress")
end

--- Applies the installed efficiency improvement to the actual grid demand. Shared.
---@return integer watts # Watts needed for the next powered second.
function ENT:GetPowerUsage()
    return self.Printer.Levels[self:GetUpgradeLevel()].Watts * (self:GetNWInt("bw_Overclock", 0) > 0 and 2 or 1)
end

--- Combines one cooler and one overclock station. Shared.
---@return integer percent # Additional work completed per powered second as a percentage of base speed.
function ENT:GetPrintBonus()
    return math.min(40, self:GetNWInt("bw_CoolingBonus", 0) + self:GetNWInt("bw_Overclock", 0))
end

--- Reads the sheet count, including printers placed before the paper system loaded. Shared.
---@return integer sheets # Remaining payouts before a refill is required.
function ENT:GetPaper()
    return self:GetNWInt("bw_Paper", BW.Config.Printing.Capacity)
end

if CLIENT then
    local icon = Material("icon16/printer.png", "smooth")

    --- Shows the next payout and time left, including stalled cycles. Client only.
    ---@param row BWInfoRow # Cached readout for this printer.
    ---@param info BWEntityInfo # Renderer sampling the entity's progress.
    ---@return string label # Shop name of the printer.
    ---@return IMaterial symbol # Printer icon shown when icons are enabled.
    ---@return number fraction # Completed fraction of the current cycle from zero to one.
    function ENT:GetBWInfo(row, info)
        local level = self.Printer.Levels[self:GetUpgradeLevel()]
        local remaining = math.max(0, level.Seconds - self:GetPrintProgress())
        local seconds = math.ceil(remaining * 100 / (100 + self:GetPrintBonus()))
        local roll = self:GetNWInt("bw_LastRoll", -1)
        local powered, burning, empty = self:IsPowered(), self:IsOnFire(), self:GetPaper() <= 0
        if row.rate ~= level or row.seconds ~= seconds or row.powered ~= powered or row.config ~= BW.Config
            or row.burning ~= burning or row.empty ~= empty or row.roll ~= roll then
            row.roll = roll
            row.rate, row.seconds, row.powered, row.config = level, seconds, powered, BW.Config
            row.burning, row.empty = burning, empty
            local text, economy = BW.Config.Text.Printer, BW.Config.Economy
            row.currency, row.amount = economy.Currency, string.Comma(level.Amount, economy.Separator)
            row.value = burning and text.Burning or empty and text.Empty or powered and seconds == 0 and text.Blocked
                or string.Interpolate(powered and text.Working or text.Paused, row)
            if roll >= 0 then row.value = string.Interpolate(text.Lucky, row) end
        end
        return self.PrintName, icon, 1 - remaining / level.Seconds
    end
    return
end

--- Applies the catalog finish after initializing the shared collision mesh. Server only. Returns nothing.
function ENT:Initialize()
    if not self.Printer then
        self:Remove()
        return
    end
    electric.Initialize(self)
    if not IsValid(self) or self:IsMarkedForDeletion() then return end
    self:SetColor(BW.Config.Palette[self.Printer.Color])
    self:SetMaterial(self.Printer.Material)
    self:SetNWInt("bw_Paper", BW.Config.Printing.Capacity)
end

-- Only paid shop instances may mint currency, including after a Lua refresh.
local function purchase(ent)
    local shop = BW.Loader.Modules.shop
    return shop and shop:ActiveReceipt(ent)
end

-- Start inside the casing so a printer placed against a thin ceiling cannot pay out above it.
-- Ignore the previous stack, which combines with the new one through the normal pickup rules.
local printing
local stackMins, stackMaxs = Vector(-5, -3, -2), Vector(5, 3, 7)
local clearance = {
    mask = MASK_SOLID, output = {},
    filter = function(other) return other ~= printing and other:GetClass() ~= "spawned_money" end
}

local function multiplier()
    local roll, upper, result = math.random(100), 101, 0
    for bound, factor in pairs(BW.Config.Printing.Lucky) do
        if roll <= bound and bound < upper then upper, result = bound, factor end
    end
    return result
end

local function printCash(ent, receipt, amount)
    local pickups = BW.Loader.Modules.pickups
    if not pickups then return end
    --- Reuse the locked pickup path without charging any player's wallet.
    ---@cast pickups BWPickups
    -- Keep the outlet on the lid even when the printer is mounted sideways or upside down.
    local outlet = ent:OBBCenter()
    outlet.z = ent:OBBMaxs().z + 11
    clearance.start, clearance.endpos = ent:WorldSpaceCenter(), ent:LocalToWorld(outlet)
    -- TraceHull needs world-axis bounds for the stack in its final orientation.
    clearance.mins, clearance.maxs = ent:GetRotatedAABB(stackMins, stackMaxs)
    printing = ent
    local hit = util.TraceHull(clearance) or clearance.output
    printing = nil
    if hit.Hit or hit.StartSolid or hit.AllSolid or not util.IsInWorld(clearance.endpos) then return end

    if ent.Printer.Lucky then
        -- A failed spawn must not allow a reroll of a completed cycle.
        ent.pendingRoll = ent.pendingRoll or multiplier()
        amount = amount * ent.pendingRoll
    end
    if amount > 0 then
        local drop = pickups:PrepareDrop(clearance.endpos, amount)
        if not drop then return end
        --- The printer passes a cash amount to PrepareDrop.
        ---@cast drop BWMoneyPickup
        -- Spawn callbacks can destroy the printer before the payout is released.
        if purchase(ent) ~= receipt or ent:IsOnFire() or ent:GetPaper() <= 0 then
            drop:Remove()
            return
        end
        drop:SetAngles(ent:GetAngles())
        local ownership = BW.Loader.Modules.ownership
        if ownership then drop.BWPrinterOwner = select(2, ownership:GetObjectOwner(ent)) end
        drop.BWXPAmounts = { printer = amount }
        local xp = BW.Loader.Modules.actionxp
        if xp then drop.BWPrintXP = xp:PrintXP(amount) end
        drop.BWStorageExit, drop.collecting = nil, nil
    end
    if ent.pendingRoll then
        ent:SetNWInt("bw_LastRoll", ent.pendingRoll)
        ent.pendingRoll = nil
    end
    ent:SetPrintProgress(0)
    ent:SetNWInt("bw_Paper", ent:GetPaper() - 1)

    -- A blocked outlet must never burn paper or roll another ignition attempt.
    local cfg = BW.Config.Printing
    local previous = ent:GetNWInt("bw_Heat", 0)
    local heat = math.min(100, previous + cfg.Heat * (ent:GetNWInt("bw_Overclock", 0) > 0 and 2 or 1))
    if heat ~= previous then ent:SetNWInt("bw_Heat", heat) end
    if heat >= 100 and math.random(100) <= cfg.FireChance then ent:StartBurning() end
end

local function cooling(ent)
    local modules = BW.Loader.Modules
    local coolers = modules.shop and modules.shop.State.bw_printer_cooler
    if not coolers or not next(coolers) or not modules.ownership then return 0, 0 end
    local owner = modules.ownership:GetObjectOwner(ent)
    if not IsValid(owner) then return 0, 0 end
    local pos, bonus, rate = ent:GetPos(), 0, 0
    for cooler in pairs(coolers) do
        if IsValid(cooler) and cooler:IsPowered() and cooler:GetCoolingBonus() > bonus
            and pos:DistToSqr(cooler:GetPos()) <= cooler:GetMachineRange() ^ 2 and cooler:MachineOwner() == owner then
            bonus, rate = cooler:GetCoolingBonus(), cooler.Machine.Cooling
        end
    end
    return bonus, rate
end

--- Cool idle printers even without grid power. A working cooler replaces passive cooling. Server only.
---@return boolean scheduled # True preserves the electrical base's one-second schedule.
function ENT:Think()
    local bonus, rate = cooling(self)
    if self:GetNWInt("bw_CoolingBonus", 0) ~= bonus then self:SetNWInt("bw_CoolingBonus", bonus) end
    local heat = self:GetNWInt("bw_Heat", 0)
    if heat > 0 and not self:IsOnFire() then
        if rate == 0 and (not self:IsPowered() or self:GetPaper() <= 0
            or self:GetPrintProgress() >= self.Printer.Levels[self:GetUpgradeLevel()].Seconds) then
            rate = BW.Config.Printing.IdleCooling
        end
        if rate > 0 then self:SetNWInt("bw_Heat", math.max(0, heat - rate)) end
    end
    return electric.Think(self)
end

--- Counts only powered seconds and retries one completed stack until it fits. Server only. Returns nothing.
function ENT:OnPoweredTick()
    if self:IsOnFire() or self:GetPaper() <= 0 then return end
    local receipt = purchase(self)
    if not receipt then return end
    local level = self.Printer.Levels[self:GetUpgradeLevel()]
    local progress = self:GetPrintProgress()
    if progress < level.Seconds then
        -- Carry fractional work across payouts without changing the existing integer network slot.
        local work = (self.bonusWork or 0) + 100 + self:GetPrintBonus()
        local increment = math.min(level.Seconds - progress, math.floor(work / 100))
        self.bonusWork = work - increment * 100
        progress = progress + increment
        self:SetPrintProgress(progress)
    end
    if progress >= level.Seconds then printCash(self, receipt, level.Amount) end
end
