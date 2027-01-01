---@class BWShopSeller : BWCommandPlayer # Player selling owned equipment through the server profile.
---@field AddMoney fun(self: BWShopSeller, amount: number|string, reason: string, actor: Player): boolean, string? # Commits an exact credit and returns a rejection reason on failure.

local function findPurchase(shop, ent)
    for id, active in pairs(shop.State) do
        local receipt = active[ent]
        -- Old purchases recorded only a limit flag, so their original price cannot be verified.
        if type(receipt) == "table" and not receipt.selling and not receipt.upgrading and not receipt.storing then
            return id, receipt
        end
    end
end

--- Sells the first owned shop device in reach. Server only. Returns nothing.
---@param ply BWShopSeller # Authenticated seller. The server resolves the target, role and original price.
---@param args string[] # Empty for aim, or the target, hit position and confirmed quote checksum from the C menu.
return function(ply, args)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    local text, kind = BW.TextFor(ply).Shop, BW.NotifyType
    local modules = BW.Loader.Modules
    if modules.raids and modules.raids:InRaid(ply) then
        ply:Notify(kind.Error, BW.TextFor(ply).Raids.Restricted)
        return
    end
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

    local ent = shop:EquipmentTarget(ply, args, "bw_sell")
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

    if ent.BWFactoryOrder then
        ply:Notify(kind.Info, BW.TextFor(ply).WeaponFactory.Busy)
        return
    end
    local amount = refunds:SaleValue(refunds:Investment(ent, receipt), BW.RoleID(ply), health, maximum, receipt.deposit)
    if not amount then
        ply:Notify(kind.Error, text.SellFailed)
        return
    end
    -- The checksum only detects a stale dialog. The receipt always determines the actual credit.
    if #args > 0 and args[5] ~= util.CRC(id .. ":" .. big.Decimal(amount)) then
        ply:Notify(kind.Error, text.SellChanged)
        return
    end
    local economy = BW.Config.Economy
    if amount == 0 then
        ply:Notify(kind.Error, string.Interpolate(text.SellTooLow, { currency = economy.Currency }))
        return
    end

    -- A profile hook can re-enter the command. Reserve this receipt until the credit commits.
    local equipment = ent.IsBWElectric or ent.IsBWStorage
    receipt.selling = true
    local drops
    if receipt.cases and #receipt.cases > 0 then
        drops = modules.pickups and modules.pickups:PrepareCases(ent:WorldSpaceCenter(), receipt.cases)
        if not drops then
            receipt.selling = nil
            ply:Notify(kind.Error, text.SellFailed)
            return
        end
    end
    local ok, err = refunds:Sell(ply, ent, id, receipt, amount)
    if not ok then
        if drops then modules.pickups:FinishCases(drops, true) end
        receipt.selling = nil
        BW.Log.warn("[Shop]", "Sale rejected for", ply, id, err)
        ply:Notify(kind.Error, text.SellFailed)
        return
    end

    -- Direct removal releases the purchase limit without triggering a destruction blast.
    if IsValid(ent) and not ent:IsMarkedForDeletion() then ent:Remove() end
    if drops then modules.pickups:FinishCases(drops) end
    if not IsValid(ply) then return end
    if modules.achievements then
        modules.achievements:Record(ply, "sales")
        if equipment and maximum > 0 and health >= maximum then modules.achievements:Record(ply, "mint") end
    end
    ply:Notify(kind.Success, string.Interpolate(text.Sold, {
        item = text.Items[id] or id, currency = economy.Currency, amount = big.Decimal(amount)
    }))
end
