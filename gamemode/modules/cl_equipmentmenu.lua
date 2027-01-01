--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Equipment Context Menu"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "cppi", "bigint" }

---@type table<string, BWShopItem> # Sale and upgrade options only apply to catalog equipment.
local products = {}
local confirmation, sellAllChannel, upgradeAllChannel
---@type BWBigInt # Shares the upgrade quote format with the equipment label.
local big
---@type BWCPPI # Selects the same ownership provider as the equipment label.
local cppi

local function owned(ply, ent)
    if not cppi.Installed and BW.Config.CPPI.UseExternal and ent.CPPIGetOwner then
        return ent:CPPIGetOwner() == ply
    end
    return ent:GetNWString("bw_PropOwner", "") == ply:SteamID64()
end

local function saleValue(ent, ply, item)
    if item.Machine and not item.PowerUsage and ent:GetNWFloat("bw_DeviceUntil", 0) > 0 then return end
    if item.ID == "bw_weapon_factory" and ent:GetCraftClass() ~= "" then return end
    if item.ID == "bw_booster_factory" and ent:GetBrewDuration() > 0 then return end
    local health, maximum = ent:Health(), ent:GetMaxHealth()
    local price = big.Normalize(ent:GetNWString("bw_PaidPrice", "")) or big.Normalize(item.Price)
    if not price or health <= 0 or maximum <= 0 then return end
    if ent.GetUpgradeLevel then price = BW.Loader.Modules.shop:Investment(price, ent:GetUpgradeLevel()) end
    local rates = BW.Config.Shop.SellPercent
    local amount = big.ProratedPercent(price, rates[BW.RoleID(ply)] or rates.user, health, maximum)
    if not amount then return end
    -- Only cash is returned to the seller. A weapon bin spills its cases into the world.
    if item.Storage == "cash" then
        local deposit = big.Normalize(ent:GetNWString("bw_Storage", "0"))
        if not deposit then return end
        amount = big.Add(amount, deposit)
    end
    if amount ~= 0 then return amount end
end

local function filter(self, ent, ply)
    if not IsValid(ent) or not IsValid(ply) or not ply:Alive() or ply:InVehicle()
        or ply:GetObserverMode() ~= OBS_MODE_NONE or ply:Team() == TEAM_SPECTATOR then return false end
    local item = products[ent:GetClass()]
    if not item or ent:Health() <= 0 or BW.IsJailed(ply) or BW.IsBuildBanned(ply) or not owned(ply, ent)
        or not BW.HasAccess(ply, "cmd." .. self.command, true) then return false end
    local eye = ply:EyePos()
    if ent:NearestPoint(eye):DistToSqr(eye) > BW.Config.Shop.Distance ^ 2
        or not gamemode.Call("CanProperty", ply, self.InternalName, ent) then return false end

    local text = BW.Config.Text
    if self.command == "upgrade" then
        if ply:IsFrozen() or not ent.BasePrice or not ent.GetUpgradeCost then return false end
        local cost = ent:GetUpgradeCost()
        if not cost then return false end
        local required = BW.Loader.Modules.shop:RequiredLevel(ent, ent:GetUpgradeLevel() + 1)
        if (ply:GetLevel() or 0) < required then
            self.MenuLabel = string.Interpolate(text.Equipment.Required, { level = required })
            return true
        end
        self.MenuLabel = string.Interpolate(text.EntityInfo.Electric.Upgrade, {
            currency = BW.Config.Economy.Currency, cost = big.Compact(cost)
        })
    else
        local amount = saleValue(ent, ply, item)
        if not amount then return false end
        local digits, economy = big.Decimal(amount), BW.Config.Economy
        self.MenuLabel = string.Interpolate(text.Equipment.Sell, {
            item = text.Shop.Items[item.ID], currency = economy.Currency,
            amount = #digits <= 9 and string.Comma(digits, economy.Separator) or big.Compact(amount)
        })
    end
    return true
end

local function exactAmount(digits)
    -- Derma_Query sizes its window to the widest line. Keep even very large deposits readable.
    local separator = BW.Config.Economy.Separator
    if #digits <= 24 then return string.Comma(digits, separator) end
    local lines = {}
    for last = #digits, 1, -24 do
        table.insert(lines, 1, string.Comma(digits:sub(math.max(1, last - 23), last), separator))
    end
    return table.concat(lines, separator .. "\n")
end

local function confirmAction(text, prompt, accept)
    if IsValid(confirmation) then confirmation:Remove() end
    local dialog
    dialog = Derma_Query(prompt, text.Title, BW.Config.Text.Equipment.Sale.Cancel, function()
        if confirmation == dialog then confirmation = nil end
    end, text.Confirm, function()
        if confirmation ~= dialog then return end
        confirmation = nil
        accept()
    end)
    confirmation = dialog
end

local function offerAll()
    local id, count = net.ReadUInt(32), net.ReadUInt(16)
    local digits, cases = net.ReadString(), net.ReadBool()
    local text = BW.Config.Text.Shop.SellAll
    local prompt = string.Interpolate(text.Prompt, {
        count = count, currency = BW.Config.Economy.Currency, amount = exactAmount(digits)
    })
    if cases then prompt = string.Interpolate(text.WithCases, { prompt = prompt }) end
    confirmAction(text, prompt, function()
        RunConsoleCommand(BW.Config.Commands.ConsolePrefix .. "sellall", tostring(id))
    end)
end

local function offerUpgrades()
    local id, count = net.ReadUInt(32), net.ReadUInt(16)
    local amount = exactAmount(net.ReadString())
    local text = BW.Config.Text.Equipment.UpgradeAll
    local prompt = string.Interpolate(text.Prompt, {
        count = count, radius = BW.Config.Shop.UpgradeAllRadius, currency = BW.Config.Economy.Currency, amount = amount
    })
    confirmAction(text, prompt, function()
        RunConsoleCommand(BW.Config.Commands.ConsolePrefix .. "upgradeall", tostring(id))
    end)
end

local function action(self, ent, trace)
    if not IsValid(ent) or not trace or trace.Entity ~= ent or not trace.HitPos then return end
    -- Preserve the clicked surface even when the mouse moves to a menu option.
    local pos = trace.HitPos
    local command = BW.Config.Commands.ConsolePrefix .. self.command
    local index, x, y, z = tostring(ent:EntIndex()), tostring(pos.x), tostring(pos.y), tostring(pos.z)
    if self.command ~= "sell" then
        RunConsoleCommand(command, index, x, y, z)
        return
    end

    local ply, item = LocalPlayer(), products[ent:GetClass()]
    if IsValid(confirmation) or not item or not IsValid(ply) or not owned(ply, ent) then return end
    local amount = saleValue(ent, ply, item)
    if not amount then return end
    local text, digits = BW.Config.Text.Equipment.Sale, big.Decimal(amount)
    local prompt = string.Interpolate(text.Prompt, {
        item = BW.Config.Text.Shop.Items[item.ID], currency = BW.Config.Economy.Currency, amount = exactAmount(digits)
    })
    local quote = util.CRC(item.ID .. ":" .. digits)
    confirmAction(text, prompt, function()
        if IsValid(ent) and IsValid(ply) and owned(ply, ent) then
            RunConsoleCommand(command, index, x, y, z, quote)
        end
    end)
end

local actions = {
    bw_upgrade = { command = "upgrade", Order = 10, MenuIcon = "icon16/arrow_up.png", Filter = filter, Action = action },
    bw_sell = { command = "sell", Order = 11, MenuIcon = "icon16/money.png", Filter = filter, Action = action }
}

--- Adds owner actions to Sandbox's existing right-click menu. Client only. Returns nothing.
function MODULE:Init()
    cppi = assert(BW.Loader.Modules.cppi)
    big = assert(BW.Loader.Modules.bigint)
    sellAllChannel = BW.Config.Shop.SellAllMessage
    net.Receive(sellAllChannel, offerAll)
    upgradeAllChannel = BW.Config.Shop.UpgradeAllMessage
    net.Receive(upgradeAllChannel, offerUpgrades)
    for _, category in ipairs(BW.Config.Shop.Categories) do
        for _, item in ipairs(category.Items) do
            if item.Class and item.Class ~= "prop_physics" then products[item.Class] = item end
        end
    end
    for name, option in pairs(actions) do properties.Add(name, option) end
end

--- Removes only this module's registrations on reload. Client only. Returns nothing.
function MODULE:Shutdown()
    if sellAllChannel and net.Receivers[sellAllChannel:lower()] == offerAll then
        net.Receivers[sellAllChannel:lower()] = nil
    end
    if upgradeAllChannel and net.Receivers[upgradeAllChannel:lower()] == offerUpgrades then
        net.Receivers[upgradeAllChannel:lower()] = nil
    end
    if IsValid(confirmation) then confirmation:Remove() end
    confirmation = nil
    for name, option in pairs(actions) do
        if properties.List[name] == option then properties.Remove(name) end
    end
    table.Empty(products)
end
