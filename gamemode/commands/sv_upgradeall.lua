local offers = setmetatable({}, { __mode = "k" })
local serial = 0

local function collect(ply, modules, previous)
    local origin = ply:GetPos()
    local batch = { count = 0, total = 0 }
    -- Keep only weak receipt keys while the dialog is open. Rebuild the orders on confirmation.
    if previous then batch.orders = {} else batch.prices = setmetatable({}, { __mode = "k" }) end
    for _, active in pairs(modules.shop.State) do
        for ent in pairs(active) do
            local order = modules.upgrades:Quote(ply, ent, origin)
            if order then
                local signature = order.level .. ":" .. modules.bigint.Decimal(order.cost)
                if previous then
                    if previous.prices[order.receipt] ~= signature then return end
                    batch.orders[#batch.orders + 1] = order
                else
                    batch.prices[order.receipt] = signature
                end
                batch.total = modules.bigint.Add(batch.total, order.cost)
                batch.count = batch.count + 1
            end
        end
    end
    if previous and batch.count ~= previous.count then return end
    return batch
end

local function offer(ply, modules, now)
    local config = BW.Config.Shop
    local batch = collect(ply, modules)
    if not batch then return end
    serial = (serial + 1) % 4294967296
    batch.id, batch.ready, batch.expires = serial, now + 1, now + config.UpgradeAllLifetime
    offers[ply] = batch
    if batch.count == 0 then
        ply:Notify(BW.NotifyType.Info, string.Interpolate(BW.TextFor(ply).Equipment.UpgradeAll.Empty, {
            radius = config.UpgradeAllRadius
        }))
        return
    end
    net.Start(config.UpgradeAllMessage)
    net.WriteUInt(serial, 32)
    net.WriteUInt(batch.count, 16)
    net.WriteString(modules.bigint.Decimal(batch.total))
    net.Send(ply)
end

--- Offers one level per nearby device or executes a previously confirmed batch. Server only. Returns nothing.
---@param ply BWShopBuyer # Rate-limited owner of the selected purchases.
---@param args string[] # Empty for a preview. The confirmation sends only the server-issued offer ID.
return function(ply, args)
    if not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() then return end
    local modules, kind = BW.Loader.Modules, BW.NotifyType
    local text = BW.TextFor(ply).Equipment.UpgradeAll
    if not modules.upgrades or not modules.upgrades:CanBuy(ply) or not modules.commands:CanRun(ply, "upgrade") then
        offers[ply] = nil
        ply:Notify(kind.Error, text.Failed)
        return
    end
    local now, previous = RealTime(), offers[ply]
    if #args == 0 then
        if not previous or now >= previous.ready then offer(ply, modules, now) end
        return
    end

    local batch
    if previous and previous.count > 0 and args[1] == tostring(previous.id) then
        offers[ply] = nil
        if now < previous.expires then batch = collect(ply, modules, previous) end
    end
    if not batch then
        ply:Notify(kind.Error, string.Interpolate(text.Changed, { command = BW.Config.Commands.ChatPrefix .. "upgradeall" }))
        return
    end
    if not ply:HasMoney(batch.total) then
        ply:Notify(kind.Error, BW.TextFor(ply).Commands.InsufficientFunds)
        return
    end
    if not modules.upgrades:Buy(ply, batch.orders, batch.total, true) then
        if IsValid(ply) then ply:Notify(kind.Error, text.Failed) end
        return
    end
    if not IsValid(ply) then return end
    local amount = modules.bigint.Decimal(batch.total)
    ply:Notify(kind.Success, string.Interpolate(text.Done, {
        count = batch.count, currency = BW.Config.Economy.Currency,
        amount = #amount <= 24 and string.Comma(amount, BW.Config.Economy.Separator) or modules.bigint.Compact(amount, nil, ply)
    }))
end
