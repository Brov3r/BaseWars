---@class BWUpgrade # One server-priced level tied to a particular live purchase.
---@field ent BWElectric # Powered device or storage container receiving the level.
---@field receipt BWShopReceipt # Original payment record, also used to reserve the equipment.
---@field level integer # Level before this upgrade, starting at one.
---@field cost number|string # Exact whole currency units for the next level.
---@field previous? number|string # Investment before the batch, nil if no running total was recorded.

---@class BWUpgrades : BWModule # Common pricing and payment for targeted and nearby upgrades.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Equipment Upgrades"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "shop", "propprotection", "refunds", "bigint" }

local shop, protection, refunds

--- Binds the purchase records and registers the private quote channel. Server only. Returns nothing.
function MODULE:Init()
    shop = assert(BW.Loader.Modules.shop)
    protection = assert(BW.Loader.Modules.propprotection)
    refunds = assert(BW.Loader.Modules.refunds)
    util.AddNetworkString(BW.Config.Shop.UpgradeAllMessage)
end

--- Checks the buyer state shared by both upgrade commands. Server only.
---@param ply Player # Authenticated player attempting to pay for equipment.
---@return boolean allowed # False while dead, spectating, frozen, in a vehicle or barred from building.
function MODULE:CanBuy(ply)
    return IsValid(ply) and ply:IsPlayer() and ply:Alive() and not ply:InVehicle() and not ply:IsFrozen()
        and ply:GetObserverMode() == OBS_MODE_NONE and ply:Team() ~= TEAM_SPECTATOR
        and not BW.IsJailed(ply) and not BW.IsBuildBanned(ply)
end

local function purchase(ply, ent, origin)
    if not IsValid(ent) or ent:IsMarkedForDeletion() or not (ent.IsBWElectric or ent.IsBWStorage)
        or not ent.BasePrice or ent:Health() <= 0 or ent:GetMaxHealth() <= 0 then return end
    if origin and ent:NearestPoint(origin):DistToSqr(origin) > BW.Config.Shop.UpgradeAllRadius ^ 2 then return end
    local active = shop.State[ent:GetClass()]
    local receipt = active and active[ent]
    if type(receipt) ~= "table" or receipt.selling or receipt.storing or receipt.rewarded then return end
    if protection:CanEdit(ply, ent) then return receipt end
end

--- Quotes one level for a paid device owned by the caller. Server only.
---@param ply Player # Buyer already checked by CanBuy.
---@param ent Entity? # Candidate from the shop or aim trace, absent when there was no valid hit.
---@param origin? Vector # Player position for a nearby batch. Omit for a traced single purchase.
---@return BWUpgrade? order # Exact quote, or nil if no level can be bought.
---@return string? reason # Player-facing error for an individual upgrade, nil on success.
function MODULE:Quote(ply, ent, origin)
    local text = BW.TextFor(ply).Equipment
    local receipt = purchase(ply, ent, origin)
    if not receipt or receipt.upgrading then return nil, text.Target end
    --- purchase requires a live electrical device or storage unit with a shop receipt.
    ---@cast ent BWElectric
    local level = ent:GetUpgradeLevel()
    if level >= #BW.Config.Equipment.Levels then return nil, text.Maximum end
    local required = shop:RequiredLevel(ent, level + 1)
    if (ply:GetLevel() or 0) < required then
        return nil, string.Interpolate(text.Required, { level = required })
    end
    local cost = ent:GetUpgradeCost()
    if not cost then return nil, text.Failed end
    return { ent = ent, receipt = receipt, level = level, cost = cost }
end

local function record(ply, orders, nearby)
    -- Payment listeners can move, destroy or transfer equipment before the debit returns.
    if not MODULE:CanBuy(ply) then return false end
    local origin = nearby and ply:GetPos() or nil
    for _, order in ipairs(orders) do
        local ent = order.ent
        if purchase(ply, ent, origin) ~= order.receipt or ent:GetUpgradeLevel() ~= order.level
            or (ply:GetLevel() or 0) < shop:RequiredLevel(ent, order.level + 1)
            or ent:GetUpgradeCost() ~= order.cost or not refunds:AdjustInvestment(ent, order.cost) then return false end
    end
    return true
end

local function apply(order)
    -- Scale from catalog HP, preserving any damage taken during payment.
    local ent, level = order.ent, order.level
    local maximum = math.floor(ent.InitialHealth * (100 + level * BW.Config.Equipment.DurabilityPerUpgrade) / 100 + 0.5)
    local health = math.floor(ent:Health() * maximum / ent:GetMaxHealth() + 0.5)
    ent:SetMaxHealth(maximum)
    ent:SetHealth(math.Clamp(health, 1, maximum))
    ent:SetNWInt("bw_UpgradeLevel", level + 1)
end

--- Reserves all targets, charges once and installs one level per order. Server only.
---@param ply BWShopBuyer # Owner of every selected purchase.
---@param orders BWUpgrade[] # Nonempty list freshly priced on the server, each device appearing once.
---@param total number|string # Exact sum computed by the server for these orders.
---@param nearby? boolean # True to enforce the batch radius after payment. Omit for a single traced upgrade.
---@return boolean bought # False if payment failed or the equipment could no longer be upgraded together.
function MODULE:Buy(ply, orders, total, nearby)
    local reason = nearby and "Equipment upgrade all" or "Equipment upgrade " .. orders[1].ent:GetClass()
    for _, order in ipairs(orders) do
        order.previous = order.receipt.invested
        order.receipt.upgrading = true
    end
    local ok, paid, err = pcall(ply.RemoveMoney, ply, total, reason)
    local recorded, ready
    if ok and paid then recorded, ready = pcall(record, ply, orders, nearby) end
    for _, order in ipairs(orders) do
        if recorded and ready then apply(order) else order.receipt.invested = order.previous end
        order.receipt.upgrading = nil
    end
    if not ok or not paid then
        BW.Log.warn("[Upgrades]", reason, tostring(ok and err or paid))
        return false
    end
    if recorded and ready then
        local xp = BW.Loader.Modules.actionxp
        if xp then xp:Upgrade(ply, #orders) end
        return true
    end
    if IsValid(ply) then
        local refunded, failure = ply:AddMoney(total, "Cancelled equipment upgrade", ply)
        if not refunded then BW.Log.error("[Upgrades]", "Refund failed", ply, failure) end
    end
    if not recorded then BW.Log.error("[Upgrades]", tostring(ready)) end
    return false
end
