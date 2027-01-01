--- Buys one level on the caller's targeted equipment. Server only. Returns nothing.
---@param ply BWShopBuyer # Rate-limited command sender. The server resolves the item, level and price.
---@param args string[] # Empty for aim, or the target and hit position selected via the context menu.
return function(ply, args)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    local text, kind = BW.TextFor(ply).Equipment, BW.NotifyType
    local modules = BW.Loader.Modules
    local shop, upgrades = modules.shop, modules.upgrades
    --- Individual and batch purchases use the same receipt, pricing and durability rules.
    ---@cast upgrades BWUpgrades, +nil
    if not shop or not upgrades or not upgrades:CanBuy(ply) then
        ply:Notify(kind.Error, text.Failed)
        return
    end

    local ent = shop:EquipmentTarget(ply, args, "bw_upgrade")
    local order, reason = upgrades:Quote(ply, ent)
    if not order then
        ply:Notify(reason == text.Maximum and kind.Info or kind.Error, reason or text.Failed)
        return
    end
    if not ply:HasMoney(order.cost) then
        ply:Notify(kind.Error, BW.TextFor(ply).Commands.InsufficientFunds)
        return
    end
    if not upgrades:Buy(ply, { order }, order.cost) then
        if IsValid(ply) then ply:Notify(kind.Error, text.Failed) end
        return
    end
    if not IsValid(ply) then return end
    ply:Notify(kind.Success, string.Interpolate(text.Upgraded, {
        item = BW.TextFor(ply).Shop.Items[order.ent:GetClass()] or order.ent.PrintName, level = order.level + 1,
        currency = BW.Config.Economy.Currency, cost = modules.bigint.Decimal(order.cost)
    }))
end
