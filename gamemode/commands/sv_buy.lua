---@class BWShopBuyer : BWCommandPlayer # Server player whose loaded profile funds a shop purchase.
---@field GetLevel fun(self: BWShopBuyer): integer? # Current level, or nil until the profile loads.
---@field HasMoney fun(self: BWShopBuyer, amount: number|string): boolean # True if the exact balance covers the price.
---@field RemoveMoney fun(self: BWShopBuyer, amount: number|string, reason: string): boolean, string? # Commits the debit or returns false and a failure reason.

local padding = Vector(1, 1, 1)

--- Resolves only products listed in a server category. Server only.
---@param id string # Product ID from the command, never a model path.
---@return BWShopItem? item # Matching product, or nil for an unknown ID.
local function lookup(id)
    for _, category in ipairs(BW.Config.Shop.Categories) do
        for _, item in ipairs(category.Items) do
            if item.ID == id then return item end
        end
    end
end

-- Recheck live product owners to account for reconnects and transfers under any provider.
local function atLimit(active, ply, limit, ownership)
    if limit == nil then return false end
    if type(limit) ~= "number" or limit < 1 or limit % 1 ~= 0 then return true end
    if not active then return false end
    local count = 0
    for ent in pairs(active) do
        if IsValid(ent) and not ent:IsMarkedForDeletion() and ownership:GetObjectOwner(ent) == ply then
            count = count + 1
            if count >= limit then return true end
        end
    end
    return false
end

local function untrack(ent, active)
    active[ent] = nil
end

local function freezePurchase(ply, ent, item)
    local freeze = item.FreezeOnPurchase
    if freeze == nil then freeze = BW.Config.Shop.FreezeOnPurchase end
    local protection = BW.Loader.Modules.propprotection
    --- Spawn restrictions load this policy before the shop accepts purchases.
    ---@cast protection BWPropProtection
    if not freeze or not protection:CanFreeze(ent) then return end

    -- Some models have independently simulated parts beyond the root body.
    for i = 0, ent:GetPhysicsObjectCount() - 1 do
        local phys = ent:GetPhysicsObjectNum(i)
        if IsValid(phys) and phys:IsMotionEnabled() then
            phys:EnableMotion(false)
            ply:AddFrozenPhysicsObject(ent, phys)
        end
    end
end

local function place(ply, ent)
    -- Sweep the center of the unrotated model, including models with an off-center origin.
    local mins, maxs = ent:GetModelBounds()
    local half = (maxs - mins) * 0.5 + padding
    local start = ply:EyePos()
    local tr = util.TraceHull({
        start = start, endpos = start + ply:GetAimVector() * BW.Config.Shop.Distance,
        mins = -half, maxs = half, filter = ply, mask = MASK_SOLID
    })
    if tr.StartSolid or tr.AllSolid or tr.HitSky then return false end
    local pos = tr.HitPos - (mins + maxs) * 0.5
    if not util.IsInWorld(pos) then return false end

    -- The sweep ignored the buyer. Include them at the destination to avoid trapping them.
    local overlap = util.TraceHull({ start = pos, endpos = pos, mins = mins, maxs = maxs, mask = MASK_SOLID })
    if overlap.StartSolid or overlap.AllSolid or overlap.Hit then return false end
    ent:SetPos(pos)
    return true
end

--- Finishes placement and ownership before committing the balance change. Server only.
---@param ply BWShopBuyer # Verified buyer with sufficient funds.
---@param item BWShopItem # Server-selected model and price.
---@param ent Entity # Provisional object removed by the caller on any failure.
---@param ownership BWOwnership # Server authority that selects and verifies the configured provider.
---@param receipt BWShopReceipt # Exact price validated before spawning the item and recorded for resale.
---@return boolean paid # True only after the profile debit succeeds.
---@return string? message # Private rejection text, or nil on success.
local function purchase(ply, item, ent, ownership, receipt)
    local text = BW.Config.Text.Shop
    ent:SetModel(item.Model)
    if not place(ply, ent) then return false, text.NoSpace end
    ent:Spawn()
    if not IsValid(ent) or ent:IsMarkedForDeletion() or not IsValid(ent:GetPhysicsObject()) then
        return false, text.Unavailable
    end
    if not ownership:SetObjectOwner(ent, ply, true) or not IsValid(ent) or ent:IsMarkedForDeletion()
        or ownership:GetObjectOwner(ent) ~= ply then
        return false, text.Unavailable
    end

    local refunds = BW.Loader.Modules.refunds
    --- The shop requires the server journal before accepting a debit.
    ---@cast refunds BWRefunds
    local paid, err = refunds:Purchase(ply, ent, item.ID, receipt)
    if not paid then
        BW.Log.warn("[Shop]", "Debit rejected for", ply, item.ID, err)
        return false, text.Unavailable
    end
    return true
end

--- Handles one rate-limited purchase from the Q menu, console or chat. Server only. Returns nothing.
---@param ply BWShopBuyer # Command sender validated by the commands module.
---@param args string[] # One catalog ID, with no price, model, position or owner supplied by the client.
return function(ply, args)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    local text, kind = BW.Config.Text.Shop, BW.NotifyType
    if BW.IsBuildBanned(ply) then return ply:ChatPrint(BW.Config.Text.Admin.BuildBlocked) end
    local shop, rules = BW.Loader.Modules.shop, BW.Loader.Modules.spawnrestrictions
    local ownership = BW.Loader.Modules.ownership
    --- The shop depends on server ownership even when CPPI is disabled.
    ---@cast ownership BWOwnership
    --- The shop must be active even for direct console purchases.
    ---@cast shop BWShop
    --- The same tab permission controls visibility and server access.
    ---@cast rules BWSpawnRestrictions
    local group = BW.RoleID(ply)
    if not shop or not rules or not rules:IsAllowed(group, "Tabs", "shop", true)
        or not ply:Alive() or ply:InVehicle() or ply:GetObserverMode() ~= OBS_MODE_NONE or ply:Team() == TEAM_SPECTATOR then
        ply:Notify(kind.Error, text.Unavailable)
        return
    end

    local item = lookup(args[1])
    local level = ply:GetLevel()
    if not item or not level then
        ply:Notify(kind.Error, text.Unavailable)
        return
    end
    local levelLocked, roleLocked = shop:GetLocks(item, level, group)
    if levelLocked or roleLocked then
        ply:Notify(kind.Error, shop:LockMessage(item, levelLocked, roleLocked))
        return
    end
    local active = shop.State[item.ID]
    if atLimit(active, ply, item.Limit, ownership) then
        ply:Notify(kind.Error, string.Interpolate(text.LimitReached, { item = text.Items[item.ID], limit = item.Limit }))
        return
    end
    local cost, amount = shop:GetPrice(item)
    if not cost then
        BW.Log.warn("[Shop]", "Invalid price for", item.ID)
        ply:Notify(kind.Error, text.Unavailable)
        return
    end
    if not ply:HasMoney(cost) then
        ply:Notify(kind.Error, BW.Config.Text.Commands.InsufficientFunds)
        return
    end
    -- Only the server catalog chooses the entity class and corresponding Sandbox limit.
    local class = item.Class or "prop_physics"
    local countType = class == "prop_physics" and "props" or "sents"
    if not ply:CheckLimit(countType) then return end
    if not util.IsValidModel(item.Model) or not util.IsValidProp(item.Model) then
        BW.Log.warn("[Shop]", "Invalid prop model for", item.ID, item.Model)
        ply:Notify(kind.Error, text.Unavailable)
        return
    end

    local ent = ents.Create(class)
    if not IsValid(ent) then
        ply:Notify(kind.Error, text.Unavailable)
        return
    end
    -- A provider may raise an error during assignment. Never leave an unpaid object behind.
    local receipt = { price = cost }
    local ok, paid, message = pcall(purchase, ply, item, ent, ownership, receipt)
    if not ok or not paid then
        if IsValid(ent) then ent:Remove() end
        if not ok then BW.Log.error("[Shop]", item.ID, tostring(paid)) end
        if IsValid(ply) then ply:Notify(kind.Error, message or text.Unavailable) end
        return
    end

    -- Keep live instances across Lua refresh, including when a limit is added to an existing product.
    active = active or {}
    shop.State[item.ID] = active
    active[ent] = receipt
    ent:CallOnRemove("BW.Shop.Untrack", untrack, active)
    local protection = BW.Loader.Modules.spawnprotection
    --- Only the confirmed purchase can end protection. Provisional assignments can still fail.
    ---@cast protection BWSpawnProtection, +nil
    if protection then protection:OnPurchase(ply) end
    ent:SetCreator(ply)
    freezePurchase(ply, ent, item)
    ply:AddCount(countType, ent)
    ply:AddCleanup(countType, ent)
    local activity = BW.Loader.Modules.activitylog
    --- Logging may be unavailable while the server reloads modules.
    ---@cast activity BWActivityLog, +nil
    if activity then activity:Purchase(ply, item, cost) end
    ply:Notify(kind.Success, string.Interpolate(text.Purchased, {
        item = text.Items[item.ID], currency = BW.Config.Economy.Currency, amount = amount
    }))
    local sound = BW.Config.Menu.SuccessSound
    if sound and sound ~= "" and not ply:IsBot() then
        local recipients = RecipientFilter()
        recipients:AddPlayer(ply)
        ply:EmitSound(sound, SNDLVL_NONE, 100, 1, CHAN_AUTO, 0, 1, recipients)
    end
end
