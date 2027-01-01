if SERVER then
    AddCSLuaFile()
end

---@class BWMoneyPickup : ENT # Single-use cash pickup with an exact decimal value.
---@field GetAmountDigits fun(self: BWMoneyPickup): string # Reads the networked digits, initially empty.
---@field SetAmountDigits fun(self: BWMoneyPickup, digits: string) # Writes validated decimal digits to the network field.
---@field collecting? boolean # Blocks nested uses while the credit is pending or removal is queued.
---@field BWStorageExit? number # Server time in seconds until a bank withdrawal is free to interact again.
---@field BWPrinterOwner? string # Owner key at print time. Absent for withdrawals, player drops and recycled cash.
---@field BWDropper? string # SteamID64 of the original human victim, absent for untracked cash.
---@field BWDeathDrops? table<string, integer> # Death drops per SteamID64 in the entire merged stack.
---@field BWPrintXP? integer # Sum of XP from individual printer cycles before this stack was combined.
---@field BWXPAmounts? table<string, number|string> # Server-only cash totals by victim SteamID64 or printer, excluding withdrawals and voluntary drops.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "base_entity"
ENT.PrintName = BW.Config.Text.Entities.Money
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.PhysgunDisabled = true
ENT.IsBWWorldPickup = true
ENT.DisableDuplicator = true
ENT.DoNotDuplicate = true

local heightScale = 5.5
local maxDigits = 511 -- String NetworkVars cannot carry more ASCII digits.

--- Resolves the current module after a hot reload. Shared.
---@return BWBigInt? big # Exact arithmetic helpers, or nil while the module is unavailable.
local function getBigInt()
    local big = BW.Loader.Modules.bigint
    if not big then return end
    --- The loader registers sh_bigint.lua under its filename ID.
    ---@cast big BWBigInt
    return big
end

--- Keeps exact amounts beyond the signed 32-bit Int limit. Shared. Returns nothing.
function ENT:SetupDataTables()
    self:NetworkVar("String", 0, "AmountDigits")
end

--- Reads the exact value without rounding large amounts through a Lua number. Shared.
---@return number|string amount # Safe integer or decimal digits, zero when unset or invalid.
function ENT:GetAmount()
    -- Auto Refresh leaves existing pickups with their original data table until removed.
    if not self.GetAmountDigits then return self:GetDTInt(0) end
    local big = getBigInt()
    if not big then return 0 end
    return big.Normalize(self:GetAmountDigits()) or 0
end

--- Scales the visible stack and its server collision box equally. Shared. Returns nothing.
function ENT:Initialize()
    if CLIENT then
        local matrix = Matrix()
        matrix:Scale(Vector(1, 1, heightScale))
        self:EnableMatrix("RenderMultiply", matrix)
        return
    end

    self:SetModel("models/props/cs_assault/money.mdl")
    self:SetColor(BW.Config.Colors.Success)
    local mins, maxs = self:OBBMins(), self:OBBMaxs()
    mins.z, maxs.z = mins.z * heightScale, maxs.z * heightScale
    self:PhysicsInitBox(mins, maxs)
    self:SetSolid(SOLID_VPHYSICS)
    self:SetUseType(SIMPLE_USE)
    self:SetCollisionGroup(COLLISION_GROUP_WEAPON)
    self:PhysWake()

    local merge = BW.Loader.Modules.cashmerge
    --- A server reload can temporarily leave the pickup without a tracker.
    ---@cast merge BWCashMerge, +nil
    if merge then merge:Track(self) end
end

if CLIENT then
    local money = Material("icon16/money.png", "smooth")

    --- Shows the contents of this stack once the amount has arrived. Client only.
    ---@param row BWInfoRow # Display cache for the stack under the crosshair.
    ---@param info BWEntityInfo # Renderer sharing the bank's currency formatting.
    ---@return string? label # Money label, nil for an uninitialized pickup.
    ---@return IMaterial? icon # Money icon when a value is available, otherwise nil.
    function ENT:GetBWInfo(row, info)
        local digits = self.GetAmountDigits and self:GetAmountDigits() or tostring(self:GetDTInt(0))
        if digits == "" or digits == "0" then return end
        info:CashValue(row, digits)
        return BW.Config.Text.Entities.Money, money
    end

    --- Uses the entity tint without changing global render state. Client only. Returns nothing.
    function ENT:Draw()
        self:DrawModel()
    end
    return
end

--- Sets a whole currency amount without truncating the networked value. Server only.
---@param amount number|string # Safe integer, exact decimal string or value constructed with BW.BigInt.
---@return boolean accepted # True when the value fits. A rejected update preserves the previous amount.
---@return string? err # Reason for rejecting the amount, absent on success.
function ENT:SetAmount(amount)
    local big = getBigInt()
    if not big then return false, "BigInt unavailable" end
    local value = big.Normalize(amount)
    if not value or big.Compare(value, 0) < 0 then return false, "Invalid money amount" end

    if not self.SetAmountDigits then
        if type(value) ~= "number" or value > 2147483647 then return false, "Legacy pickup requires a 32-bit amount" end
        self:SetDTInt(0, value)
        return true
    end

    local digits = big.Decimal(value)
    if #digits > maxDigits then return false, "Money amount exceeds the network field limit" end
    self:SetAmountDigits(digits)
    return true
end

--- Counts original death drops so merging cannot change loot credit. Server only.
---@return table<string, integer>? drops # Counts by victim SteamID64, or nil for cash without death drops.
function ENT:GetDeathDrops()
    if self.BWDeathDrops then return self.BWDeathDrops end
    if self.BWDropper then return { [self.BWDropper] = 1 } end
end

---@class BWMoneyCollector : Player # Player with the server profile and notification methods.
---@field AddMoney fun(self: BWMoneyCollector, amount: number|string, reason: string, actor: Player): boolean, string? # Credits an exact amount and returns a failure reason on rejection.
---@field Notify fun(self: BWMoneyCollector, id: integer, text: string) # Sends the player a private notification with the default duration.

--- Consumes the stack only after the profile accepts the credit. Server only. Returns nothing.
---@param activator Entity # Living player attempting to collect the money.
function ENT:Use(activator)
    if self.collecting or self:IsMarkedForDeletion() then return end
    if not IsValid(activator) or not activator:IsPlayer() then return end
    --- The player metatable receives these methods when the server modules start.
    ---@cast activator BWMoneyCollector
    if not activator:Alive() or not activator.AddMoney then return end

    local big = getBigInt()
    if not big then return end
    local amount = self:GetAmount()
    if big.Compare(amount, 0) <= 0 then return end

    -- Passing the collector as actor forces the database to commit this pickup immediately.
    self.collecting = true
    local ok, err = activator:AddMoney(amount, "Money pickup", activator)
    if not ok then
        self.collecting = nil
        BW.Log.warn("[Money]", "Pickup rejected for", activator, err)
        return
    end

    -- A UI failure must never leave a credited stack available for another pickup.
    local drops = self:GetDeathDrops()
    local sources, printed = self.BWXPAmounts, self.BWPrintXP
    self:Remove()
    local xp = BW.Loader.Modules.actionxp
    if xp and sources then
        local payday = BW.Loader.Modules.payday
        if payday then payday:Activity(activator) end
        xp:Pickup(activator, sources, printed)
    end
    local achievements = BW.Loader.Modules.achievements
    if achievements and drops then
        local collector, count = activator:SteamID64(), 0
        for victim, total in pairs(drops) do
            if victim ~= collector then count = count + total end
        end
        if count > 0 then achievements:Record(activator, "cashloot", count) end
    end
    if not BW.NotifyType or not activator.Notify then return end

    local economy = BW.Config.Economy
    local digits = big.Decimal(amount)
    local first = (#digits - 1) % 3 + 1
    local groups = digits:sub(first + 1):gsub("(%d%d%d)", economy.Separator .. "%1")
    local message = string.Interpolate(BW.TextFor(activator).Entities.MoneyPickup, {
        currency = economy.Currency, amount = digits:sub(1, first) .. groups
    })
    activator:Notify(BW.NotifyType.Success, message)
end
