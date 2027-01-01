if SERVER then AddCSLuaFile() end

---@class BWBoosterOrder # Private result reserved at payment and passed to the jar only on delivery.
---@field class string # Registered booster class chosen by the server.
---@field model string # Shop jar model at the time of the roll.
---@field lifetime integer # Seconds the jar can be used after ejection.
---@field firstSecond? number # Earliest time to count a powered second, absent during payment.
---@field selling? boolean # Same one-use guard as a shop receipt, set during delivery and consumption.

---@class BWBoosterFactory : BWDispenser # Public brewing station subject to the dispenser's access and range checks.
---@field BWFactoryOrder? BWBoosterOrder # Blocks sales and other orders until the jar leaves the machine.
---@field GetBrewDuration fun(self: BWBoosterFactory): integer # Original powered seconds, zero only while idle.
---@field SetBrewDuration fun(self: BWBoosterFactory, seconds: integer) # Publishes the duration or clears the busy state.
---@field GetBrewRemaining fun(self: BWBoosterFactory): integer # Powered seconds left, zero when awaiting delivery.
---@field SetBrewRemaining fun(self: BWBoosterFactory, seconds: integer) # Publishes a change in remaining work.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_dispenser_base"
ENT.PrintName = BW.Config.Text.Shop.Items.bw_booster_factory
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true

---@type BWElectric # The electrical base reserves the first integer for stored power.
local electric = baseclass.Get("bw_electric")

--- Replicate progress without disclosing the result before delivery. Shared. Returns nothing.
function ENT:SetupDataTables()
    electric.SetupDataTables(self)
    self:NetworkVar("Int", 1, "BrewDuration")
    self:NetworkVar("Int", 2, "BrewRemaining")
end

local function brewTime(level)
    local config = BW.Config.BoosterFactory
    if type(config.Seconds) ~= "number" or config.Seconds % 1 ~= 0 or config.Seconds < 1 or config.Seconds > 65535
        or type(config.TimeReductionPerUpgrade) ~= "number" or not (config.TimeReductionPerUpgrade >= 0
            and config.TimeReductionPerUpgrade <= 100) then return end
    local reduction = (level - 1) * config.TimeReductionPerUpgrade
    return math.max(1, math.ceil(config.Seconds * (100 - reduction) / 100))
end

if CLIENT then
    local drink = Material("icon16/drink.png", "smooth")

    --- Show the order price and the level-based selection rule before payment, then powered progress. Client only.
    ---@param row BWInfoRow # Per-machine label cache, reused between samples.
    ---@return string label # Use prompt when idle or the current activity.
    ---@return IMaterial icon # Brew icon used beside the label.
    ---@return number? fill # Fraction completed, nil before an order is placed.
    function ENT:GetBWInfo(row)
        local config, text = BW.Config.BoosterFactory, BW.Config.Text.BoosterFactory
        local duration, powered = self:GetBrewDuration(), self:IsPowered()
        local seconds = self:GetBrewRemaining()
        if duration == 0 then
            local estimate = brewTime(self:GetUpgradeLevel())
            if not estimate then
                row.value, row.config = nil, nil
                return text.Unavailable, drink
            end
            seconds = estimate
        end
        if row.duration ~= duration or row.seconds ~= seconds
            or row.powered ~= powered or row.config ~= BW.Config then
            row.duration, row.seconds, row.powered, row.config = duration, seconds, powered, BW.Config
            if duration == 0 then
                row.currency = BW.Config.Economy.Currency
                row.amount = string.Comma(config.Price, BW.Config.Economy.Separator)
                row.name = string.Interpolate(text.Ready, row)
                row.value = string.Interpolate(text.Odds, row)
            else
                local status = BW.Config.Text.WeaponFactory
                row.name = text.Brewing
                row.value = powered and seconds == 0 and status.Blocked
                    or string.Interpolate(powered and status.Working or status.Paused, row)
            end
        end
        if duration == 0 then return row.name, drink end
        return row.name, drink, 1 - seconds / duration
    end
    return
end

local nextUse = setmetatable({}, { __mode = "k" })

--- Reserve a single random result before the balance change can trigger other actions. Server only. Returns nothing.
---@param ply BWShopBuyer # Living player who passed the dispenser's access checks and pays for this brew.
function ENT:OnUse(ply)
    local now = RealTime()
    if not ply:IsConnected() or BW.IsBuildBanned(ply) or (nextUse[ply] or 0) > now then return end
    nextUse[ply] = now + 0.35
    local modules = BW.Loader.Modules
    local active = modules.shop and modules.shop.State.bw_booster_factory
    local receipt = active and active[self]
    if type(receipt) ~= "table" or receipt.selling or receipt.upgrading or receipt.rewarded then return end
    local text, kind = BW.TextFor(ply), BW.NotifyType
    if self.BWFactoryOrder then return ply:Notify(kind.Info, text.WeaponFactory.Busy) end
    if not self:IsPowered() then return ply:Notify(kind.Error, text.WeaponFactory.NoPower) end

    local config, big, boosters = BW.Config.BoosterFactory, modules.bigint, modules.boosters
    --- Currency arithmetic can be unavailable during a module reload.
    ---@cast big BWBigInt, +nil
    --- Roll only from the registered effect catalog.
    ---@cast boosters BWBoosters, +nil
    local price = big and big.Normalize(config.Price)
    local seconds = brewTime(self:GetUpgradeLevel())
    if not big or not price or big.Compare(price, 0) <= 0 or not boosters or not seconds
        or type(config.JarLifetime) ~= "number" or config.JarLifetime % 1 ~= 0 or config.JarLifetime < 1 then
        return ply:Notify(kind.Error, text.BoosterFactory.Unavailable)
    end
    if not ply:HasMoney(price) then return ply:Notify(kind.Error, text.Commands.InsufficientFunds) end
    local item = boosters:RollBooster(ply)
    if not item then return ply:Notify(kind.Error, text.BoosterFactory.Unavailable) end
    local order = { class = item.Class, model = item.Model, lifetime = config.JarLifetime, selling = true }
    self.BWFactoryOrder = order
    local ok, paid, err = pcall(ply.RemoveMoney, ply, price, "Booster factory")
    if not ok or not paid then
        if IsValid(self) then self.BWFactoryOrder = nil end
        if ok then
            BW.Log.warn("[Booster Factory]", "Debit rejected", ply, tostring(err))
        else
            BW.Log.error("[Booster Factory]", "Debit failed", ply, tostring(paid))
        end
        if IsValid(ply) then ply:Notify(kind.Error, text.Shop.Unavailable) end
        return
    end
    if not IsValid(self) or self:IsMarkedForDeletion() or self:Health() <= 0 then return end
    order.firstSecond = CurTime() + 1
    self:SetBrewDuration(seconds)
    self:SetBrewRemaining(seconds)
    if IsValid(ply) then
        ply:Notify(kind.Success, string.Interpolate(text.BoosterFactory.Started, {
            currency = BW.Config.Economy.Currency, amount = big.Decimal(price)
        }))
    end
end

-- The slot faces local +X. A sideways jar fits its 15 by 10 opening, just beyond the solid front panel.
local outlet, sideways = Vector(26, -4.4, -25.5), Angle(0, 0, 90)
local clearance = { mask = MASK_SOLID, mins = Vector(-7, -7, -7), maxs = Vector(7, 7, 7), output = {} }

local function eject(ent, order)
    local origin, forward = ent:LocalToWorld(outlet), ent:GetForward()
    clearance.filter, clearance.start, clearance.endpos = ent, origin - forward * 26, origin + forward * 10
    local hit = util.TraceHull(clearance) or clearance.output
    if hit.Hit or hit.StartSolid or hit.AllSolid or not util.IsInWorld(clearance.endpos) then return end

    local jar = ents.Create(order.class)
    if not IsValid(jar) then return end
    --- Only registered boosters unlocked at order time enter the draw.
    ---@cast jar BWBooster
    jar.BWFactoryDose = order
    jar:SetModel(order.model)
    jar:SetPos(origin)
    jar:SetAngles(ent:LocalToWorldAngles(sideways))
    jar:Spawn()
    if not IsValid(jar) or jar:IsMarkedForDeletion() then return end
    local physics = jar:GetPhysicsObject()
    if not IsValid(physics) or not IsValid(ent) or ent:IsMarkedForDeletion() or ent:Health() <= 0
        or ent.BWFactoryOrder ~= order then
        jar:Remove()
        return
    end
    physics:SetVelocity(forward * 75 + ent:GetUp() * 12)
    ent.BWFactoryOrder, order.selling = nil, nil
    ent:SetBrewDuration(0)
end

--- Count powered seconds and retry a blocked delivery with the original result. Server only. Returns nothing.
function ENT:OnPoweredTick()
    local order = self.BWFactoryOrder
    if not order or not order.firstSecond or CurTime() < order.firstSecond then return end
    local seconds = self:GetBrewRemaining()
    if seconds > 0 then
        seconds = seconds - 1
        self:SetBrewRemaining(seconds)
    end
    if seconds == 0 then eject(self, order) end
end
