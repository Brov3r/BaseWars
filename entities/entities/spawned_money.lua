if SERVER then
    AddCSLuaFile()
end

---@class BWMoneyPickup : ENT # Single-use cash pickup with an exact decimal value.
---@field GetAmountDigits fun(self: BWMoneyPickup): string # Reads the networked digits, initially empty.
---@field SetAmountDigits fun(self: BWMoneyPickup, digits: string) # Writes validated decimal digits to the network field.
---@field collecting? boolean # Blocks nested uses while the credit is pending or removal is queued.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "base_entity"
ENT.PrintName = BW.Config.Text.Entities.Money
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.PhysgunDisabled = true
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
end

if CLIENT then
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
    self:Remove()
    if not BW.NotifyType or not activator.Notify then return end

    local economy = BW.Config.Economy
    local digits = big.Decimal(amount)
    local first = (#digits - 1) % 3 + 1
    local groups = digits:sub(first + 1):gsub("(%d%d%d)", economy.Separator .. "%1")
    local message = string.Interpolate(BW.Config.Text.Entities.MoneyPickup, {
        currency = economy.Currency, amount = digits:sub(1, first) .. groups
    })
    activator:Notify(BW.NotifyType.Success, message)
end
