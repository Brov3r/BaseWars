---@class BWShopSeller : BWCommandPlayer # Player selling owned equipment through the server profile.
---@field AddMoney fun(self: BWShopSeller, amount: number|string, reason: string, actor: Player): boolean, string? # Commits an exact credit and returns a rejection reason on failure.

local function findPurchase(shop, ent)
    for id, active in pairs(shop.State) do
        local receipt = active[ent]
        -- Old purchases recorded only a limit flag, so their original price cannot be verified.
        if type(receipt) == "table" and not receipt.selling then return id, receipt end
    end
end

--- Sells the first owned shop device in reach. Server only. Returns nothing.
---@param ply BWShopSeller # Authenticated seller. The server resolves the target, role and original price.
return function(ply)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    local text, kind = BW.Config.Text.Shop, BW.NotifyType
    local modules = BW.Loader.Modules
    local shop, protection, big = modules.shop, modules.propprotection, modules.bigint
    local refunds = modules.refunds
    --- Manual sales and automatic payouts use the same pricing and journal.
    ---@cast refunds BWRefunds, +nil
    --- The shop holds paid purchases across Lua refresh.
    ---@cast shop BWShop, +nil
    --- Only the current owner can sell, independently of grants for tools and pickup.
    ---@cast protection BWPropProtection, +nil
    --- Prices and credits can exceed Lua's safe integer range.
    ---@cast big BWBigInt, +nil
    if not shop or not refunds or not protection or not big or not ply:Alive() or ply:InVehicle()
        or ply:GetObserverMode() ~= OBS_MODE_NONE or ply:Team() == TEAM_SPECTATOR then
        ply:Notify(kind.Error, text.SellFailed)
        return
    end

    local settings, eye = BW.Config.Shop, ply:EyePos()
    local hit = util.TraceLine({
        start = eye, endpos = eye + ply:GetAimVector() * settings.Distance, filter = ply, mask = MASK_SOLID
    })
    local ent = hit and hit.Hit and not hit.StartSolid and hit.Entity
    if not ent or not IsValid(ent) or ent:IsMarkedForDeletion() or protection:IsProp(ent)
        or not protection:CanEdit(ply, ent) then
        ply:Notify(kind.Error, text.SellTarget)
        return
    end

    local id, receipt = findPurchase(shop, ent)
    local health, maximum = ent:Health(), ent:GetMaxHealth()
    if not receipt or health <= 0 or maximum <= 0 then
        ply:Notify(kind.Error, text.SellTarget)
        return
    end

    local amount = refunds:SaleValue(receipt.price, BW.RoleID(ply), health, maximum)
    if not amount then
        ply:Notify(kind.Error, text.SellFailed)
        return
    end
    local economy = BW.Config.Economy
    if amount == 0 then
        ply:Notify(kind.Error, string.Interpolate(text.SellTooLow, { currency = economy.Currency }))
        return
    end

    -- A profile hook can re-enter the command. Reserve this receipt until the credit commits.
    receipt.selling = true
    local ok, err = refunds:Sell(ply, ent, id, receipt, amount)
    if not ok then
        receipt.selling = nil
        BW.Log.warn("[Shop]", "Sale rejected for", ply, id, err)
        ply:Notify(kind.Error, text.SellFailed)
        return
    end

    -- Direct removal releases the purchase limit without triggering a destruction blast.
    if IsValid(ent) and not ent:IsMarkedForDeletion() then ent:Remove() end
    if not IsValid(ply) then return end
    ply:Notify(kind.Success, string.Interpolate(text.Sold, {
        item = text.Items[id] or id, currency = economy.Currency, amount = big.Decimal(amount)
    }))
end
