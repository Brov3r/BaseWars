-- An offer remembers purchase identity, not just the total. Replacing a device with an
-- equally priced one must never add that new purchase to an existing confirmation.
local offers = setmetatable({}, { __mode = "k" })
local serial = 0

local function quote(ply, ent, receipt, role, modules)
    if type(receipt) ~= "table" or receipt.selling or receipt.upgrading or receipt.storing then return end
    local protection = modules.propprotection
    if not IsValid(ent) or ent:IsMarkedForDeletion() or protection:IsProp(ent) or not protection:CanEdit(ply, ent) then return end
    if ent.BWFactoryOrder then return end
    local health, maximum = ent:Health(), ent:GetMaxHealth()
    if health <= 0 or maximum <= 0 then return end
    local amount = modules.refunds:SaleValue(modules.refunds:Investment(ent, receipt), role, health, maximum, receipt.deposit)
    if amount and amount ~= 0 then return amount, (ent.IsBWElectric or ent.IsBWStorage) and health >= maximum end
end

local function collect(ply, modules, previous)
    local role = BW.RoleID(ply)
    local batch = { count = 0, total = 0, intact = 0, cases = false }
    -- Pending dialogs must not keep removed purchases and their contents alive.
    if previous then batch.items = {} else batch.prices = setmetatable({}, { __mode = "k" }) end
    for _, active in pairs(modules.shop.State) do
        for ent, receipt in pairs(active) do
            local amount, intact = quote(ply, ent, receipt, role, modules)
            if amount then
                local cases = receipt.cases and #receipt.cases or 0
                local level = ent.GetUpgradeLevel and ent:GetUpgradeLevel() or 0
                local signature = modules.bigint.Decimal(amount) .. ":" .. cases .. ":" .. level
                if previous then
                    if previous.prices[receipt] ~= signature then return end
                    batch.items[ent] = receipt
                else
                    batch.prices[receipt] = signature
                end
                batch.total = modules.bigint.Add(batch.total, amount)
                batch.count = batch.count + 1
                if intact then batch.intact = batch.intact + 1 end
                if cases > 0 then batch.cases = true end
            end
        end
    end
    if previous and previous.count ~= batch.count then return end
    return batch
end

local function commit(ply, modules, batch, drops)
    for ent, receipt in pairs(batch.items) do
        if receipt.cases and #receipt.cases > 0 then
            local cases = modules.pickups and modules.pickups:PrepareCases(ent:WorldSpaceCenter(), receipt.cases)
            if not cases then return false, "Cannot release stored cases" end
            drops[#drops + 1] = cases
        end
    end
    return modules.refunds:SellBatch(ply, batch.items, batch.total)
end

local function sell(ply, modules, batch, text)
    -- Reserve every receipt before spawning drops or invoking profile listeners.
    for _, receipt in pairs(batch.items) do receipt.selling = true end
    local drops = {}
    local ok, sold, err = pcall(commit, ply, modules, batch, drops)
    if not ok or not sold then
        for _, cases in ipairs(drops) do modules.pickups:FinishCases(cases, true) end
        for _, receipt in pairs(batch.items) do receipt.selling = nil end
        if ok then BW.Log.warn("[SellAll]", err) else BW.Log.error("[SellAll]", tostring(sold)) end
        if IsValid(ply) then ply:Notify(BW.NotifyType.Error, text.Failed) end
        return
    end

    for ent in pairs(batch.items) do
        if IsValid(ent) and not ent:IsMarkedForDeletion() then ent:Remove() end
    end
    for _, cases in ipairs(drops) do modules.pickups:FinishCases(cases) end
    if not IsValid(ply) then return end
    if modules.achievements then
        modules.achievements:Record(ply, "sales", batch.count)
        if batch.intact > 0 then modules.achievements:Record(ply, "mint", batch.intact) end
    end
    local amount = modules.bigint.Decimal(batch.total)
    ply:Notify(BW.NotifyType.Success, string.Interpolate(text.Sold, {
        count = batch.count, currency = BW.Config.Economy.Currency,
        amount = #amount <= 24 and string.Comma(amount, BW.Config.Economy.Separator) or modules.bigint.Compact(amount, nil, ply)
    }))
end

--- Offers or confirms a single map-wide sale of the caller's eligible purchases. Server only. Returns nothing.
---@param ply BWShopSeller # Authenticated player with access to the sellall command.
---@param args string[] # Empty to request a quote. Only the console accepts the server-issued offer ID.
return function(ply, args)
    if not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() then return end
    local modules, config, text = BW.Loader.Modules, BW.Config.Shop, BW.TextFor(ply).Shop.SellAll
    if modules.raids and modules.raids:InRaid(ply) then
        offers[ply] = nil
        ply:Notify(BW.NotifyType.Error, BW.TextFor(ply).Raids.Restricted)
        return
    end
    if not modules.shop or not modules.propprotection or not modules.refunds or not modules.bigint
        or not modules.commands:CanRun(ply, "sell") or not ply:Alive() or ply:InVehicle()
        or ply:GetObserverMode() ~= OBS_MODE_NONE or ply:Team() == TEAM_SPECTATOR or BW.IsBuildBanned(ply) then
        offers[ply] = nil
        ply:Notify(BW.NotifyType.Error, text.Failed)
        return
    end

    local now, offer = RealTime(), offers[ply]
    if #args == 0 then
        if offer and now < offer.ready then return end
        local batch = collect(ply, modules)
        if not batch then return end
        serial = (serial + 1) % 4294967296
        -- Limit full scans separately so a quick click on the dialog can still confirm.
        offers[ply] = { ready = now + 1, expires = now + config.SellAllLifetime,
            id = serial, count = batch.count, prices = batch.prices }
        if batch.count == 0 then
            ply:Notify(BW.NotifyType.Info, text.Empty)
            return
        end
        net.Start(config.SellAllMessage)
        net.WriteUInt(serial, 32)
        net.WriteUInt(batch.count, 16)
        net.WriteString(modules.bigint.Decimal(batch.total))
        net.WriteBool(batch.cases)
        net.Send(ply)
        return
    end

    local batch
    if offer and offer.count > 0 and args[1] == tostring(offer.id) then
        offers[ply] = nil
        if now < offer.expires then batch = collect(ply, modules, offer) end
    end
    if not batch then
        ply:Notify(BW.NotifyType.Error, string.Interpolate(text.Changed, {
            command = BW.Config.Commands.ChatPrefix .. "sellall"
        }))
        return
    end
    sell(ply, modules, batch, text)
end
