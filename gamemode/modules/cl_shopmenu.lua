---@class BWShopPlayer : Player # Local player with the synchronized shop profile fields.
---@field GetMoney fun(self: BWShopPlayer): number|string|nil # Exact balance or nil before synchronization.
---@field GetLevel fun(self: BWShopPlayer): integer? # Current level or nil before synchronization.

---@class BWShopIcon : SpawnIcon # Standard prop button with room reserved for two captions.
---@field Icon Panel # Native model image created by SpawnIcon.
---@field PerformLayout fun(self: BWShopIcon) # Keeps the preview between the name and price.
---@field DoClick fun(self: BWShopIcon) # Sends the configured product ID when the purchase is available.
---@field Paint fun(self: BWShopIcon, w: number, h: number) # Draws the rounded gray card behind the preview.
---@field PaintOver fun(self: BWShopIcon, w: number, h: number) # Draws the lock and labels inside the button.

---@class BWShopList : DCategoryList # Scrollable catalog with one collapsible grid per category.
---@field Paint fun(self: BWShopList, w: number, h: number) # Refreshes the visible catalog from synchronized values.

---@class BWShopTree : DTree # Native Q menu navigation with one entry per shop group.
---@field OnNodeSelected fun(self: BWShopTree, node: DTree_Node) # Filters the catalog when a tree entry is selected.

---@class BWShopSearch : DTextEntry # Name and ID filter above the product list.
---@field OnValueChange fun(self: BWShopSearch, value: string) # Applies the query while typing or after clearing the field.

---@class BWShopClear : DImageButton # Search icon that clears a nonempty query.
---@field DoClick fun(self: BWShopClear) # Restores all items in the current selection.

--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Shop Menu"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "spawnmenu", "shop", "bigint", "notify" }

---@type BWSpawnMenu? # Registry that owns this creation tab until shutdown.
local menu
---@type BWShop # Shared minimum level and role checks.
local shop
---@type BWBigInt # Compares exact balances even beyond the safe Lua integer range.
local big
---@type BWNotify # Local rejections use the same error sound and card as server rejections.
local notices
local nextNotice = 0
local lock = Material("icon16/lock.png", "smooth")
local magnifier = Material("icon16/magnifier.png", "smooth")
local cross = Material("icon16/cross.png", "smooth")
local nameFont, smallNameFont
local labelFont, smallLabelFont
local priceFont, smallPriceFont
local size = 80
local shadowSize = 2

local function fits(text, font)
    surface.SetFont(font)
    return surface.GetTextSize(text) <= size - 6
end

local function center(text, font, y, color)
    draw.SimpleText(text, font, size / 2, y, color, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
end

local function tooltip(item, digits)
    local text, economy = BW.Config.Text.Shop, BW.Config.Economy
    -- Keep every digit and wrap unusually large prices between groups of thousands.
    local first = (#digits - 1) % 3 + 1
    local groups = digits:sub(first + 1):gsub("()(%d%d%d)", function(pos, group)
        local separator = (pos + 2) % 36 == 0 and "\n" or economy.Separator
        return separator .. group
    end)
    local price = string.Interpolate(text.TooltipPrice, {
        currency = economy.Currency, amount = digits:sub(1, first) .. groups
    })
    return string.Interpolate(text.Tooltip, {
        item = text.Items[item.ID], price = price, level = item.Level or BW.Config.Database.Tables.Profile.Fields.Level.Min,
        role = item.Role and string.Interpolate(text.TooltipRole, { role = text.Roles[item.Role] or item.Role }) or "",
        limit = item.Limit and string.Interpolate(text.TooltipLimit, { limit = item.Limit }) or ""
    })
end

local function shadowed(text, font, y)
    local palette = BW.Config.Palette
    -- Fill the gap between the letters and the outer edge of the shadow.
    for offset = shadowSize, 1, -1 do
        draw.SimpleText(text, font, size / 2 + offset, y + offset, palette.Black, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    end
    center(text, font, y, palette.White)
end

-- Native spawn thumbnails are shared by model path and cannot show different printer finishes.
local function printerPreview(card, item)
    local view = vgui.Create("DModelPanel", card)
    view:SetMouseInputEnabled(false)
    view:SetKeyboardInputEnabled(false)
    view:SetPos(16, 14)
    view:SetSize(size - 32, size - 32)
    view:SetFOV(40)
    view:SetCamPos(Vector(36, -32, 34))
    view:SetLookAt(Vector(0, 0, 4))
    view:SetAmbientLight(BW.Config.Palette.Gray400)
    view:SetColor(BW.Config.Palette[item.Printer.Color])
    view:SetModel(item.Model)
    view.LayoutEntity = function() end
    local model = view:GetEntity()
    if IsValid(model) then model:SetMaterial(item.Printer.Material) end
    return view
end

-- Sort once before DIconLayout receives its children. The shared catalog stays in config order.
local function pricedItems(items)
    local entries = {}
    for index, item in ipairs(items) do
        local cost, amount = shop:GetPrice(item)
        if cost then
            entries[#entries + 1] = { item = item, index = index, cost = cost, amount = amount }
        else
            BW.Log.warn("[Shop]", "Invalid price for", item.ID)
        end
    end
    table.sort(entries, function(a, b)
        local order = big.Compare(a.cost, b.cost)
        if order == 0 then return a.index < b.index end
        return order < 0
    end)
    return entries
end

local function addCard(grid, entry, prices)
    local item, cost, amount = entry.item, entry.cost, entry.amount
    local text, economy, colors = BW.Config.Text.Shop, BW.Config.Economy, BW.Config.Colors
    local style = colors.Shop
    local digits = big.Decimal(cost)
    local tenfold = assert(big.Normalize(digits .. "0"))
    local name = text.Items[item.ID]
    local titleFont = nameFont
    if not fits(name, titleFont) then
        titleFont = smallNameFont
        name = BW.MenuUI.Fit(name, titleFont, size - 4)
    end
    local price = string.Interpolate(text.Price, { currency = economy.Currency, amount = amount })
    local amountFont = fits(price, priceFont) and priceFont or smallPriceFont
    local level = item.Level and string.Interpolate(text.Level, { level = item.Level })
    local role = item.Role and string.Interpolate(text.Role, { role = text.CardRoles[item.Role] or text.Roles[item.Role] or item.Role })
    local requirementFont = labelFont
    if (level and not fits(level, labelFont)) or (role and not fits(role, labelFont)) then
        requirementFont = smallLabelFont
    end
    local labelHeight = draw.GetFontHeight(requirementFont)
    local both
    if level and role then
        local label = string.Interpolate(text.Requirements, { level = level, role = role })
        if fits(label, requirementFont) then both = label end
    end
    local tint, needLevel, needRole, canBuy = prices.pending, false, false, false
    local reason = text.Unavailable

    -- Create the native icon directly so it never inherits the gm_spawn action or context menu.
    local card = vgui.Create("SpawnIcon", grid)
    --- SpawnIcon supplies the image child before the first layout pass.
    ---@cast card BWShopIcon
    local details, badge = tooltip(item, digits), nil
    local weapon = item.Class == "spawned_weapon" and weapons.GetStored(item.ID)
    local weaponModel = item.Class == "spawned_weapon" and BW.Config.WeaponFactory.Models[item.ID]
    if weapon or weaponModel then
        local instructions = weaponModel and string.Interpolate(text.WeaponReserve, { ammo = item.Ammo })
            or weapon.Instructions
        details = string.Interpolate(text.WeaponTooltip, { details = details, instructions = instructions })
    elseif item.PowerOutput then
        local levels = BW.Config.Equipment.Levels
        local last = levels[#levels]
        details = string.Interpolate(text.GeneratorTooltip, {
            details = details, watts = item.PowerOutput, maxWatts = math.floor(item.PowerOutput * last.Output / 100 + 0.5),
            radius = item.PowerRadius, health = item.InitialHealth,
            rangeBonus = last.Radius - 100, chargeBonus = last.ChargeBonus
        })
    elseif item.Printer then
        local levels = item.Printer.Levels
        local first, last = levels[1], levels[#levels]
        local bonus = (#levels - 1) * BW.Config.Equipment.DurabilityPerUpgrade
        details = string.Interpolate(text.PrinterTooltip, {
            details = details, currency = economy.Currency,
            rate = string.Comma(math.Round(first.Amount * 60 / first.Seconds), economy.Separator), over = last.Watts * 2,
            paper = BW.Config.Printing.Capacity, heat = BW.Config.Printing.Heat, chance = BW.Config.Printing.FireChance,
            amount = string.Comma(first.Amount, economy.Separator), maxAmount = string.Comma(last.Amount, economy.Separator),
            seconds = first.Seconds, minSeconds = last.Seconds, watts = first.Watts, minWatts = last.Watts,
            health = item.InitialHealth, maxHealth = math.floor(item.InitialHealth * (100 + bonus) / 100 + 0.5)
        })
        if item.Printer.Lucky then details = string.Interpolate(text.LuckyTooltip, { details = details }) end
    elseif item.Machine then
        local settings = table.Copy(item.Machine)
        settings.currency = economy.Currency
        details = string.Interpolate(item.PowerUsage and text.ConsumerTooltip or text.DeviceTooltip, {
            details = details, health = item.InitialHealth, watts = item.PowerUsage,
            hint = string.Interpolate(text.MachineHints[item.ID], settings)
        })
    elseif item.PowerUsage then
        local levels = item.Turret and item.Turret.Levels or BW.Config.Equipment.Levels
        local first, last = levels[1], levels[#levels]
        local hint = string.Interpolate(item.Turret and text.TurretHint or text.ConsumerHints[item.ID], item.Turret and {
            weapon = text.ConsumerHints[item.ID],
            capacity = item.Turret.Capacity, range = first.Range, maxRange = last.Range,
            damage = first.Damage, maxDamage = last.Damage, lock = first.LockTime, minLock = last.LockTime,
            interval = first.Interval, minInterval = last.Interval, cost = first.Cost, minCost = last.Cost
        } or item.ID == "bw_booster_factory" and {
            currency = economy.Currency, amount = string.Comma(BW.Config.BoosterFactory.Price, economy.Separator),
            seconds = BW.Config.BoosterFactory.Seconds,
            lifetime = BW.Config.BoosterFactory.JarLifetime
        } or {
            max = #levels, seconds = last.RespawnReduction, health = first.Health, maxHealth = last.Health,
            armor = last.Armor, minCooldown = last.AmmoCooldown,
            cooldown = item.Dispenser == "health" and BW.Config.Equipment.MedicalCooldown or first.AmmoCooldown
        })
        details = string.Interpolate(text.ConsumerTooltip, {
            details = details, watts = item.PowerUsage, health = item.InitialHealth, hint = hint
        })
    elseif text.StandaloneHints[item.ID] then
        local equipment = BW.Config.Equipment
        local bonus = equipment.DurabilityPerUpgrade
        details = string.Interpolate(text.DeviceTooltip, {
            details = details, health = item.InitialHealth,
            hint = string.Interpolate(text.StandaloneHints[item.ID], {
                prefix = BW.Config.Commands.ChatPrefix, bonus = bonus,
                maxHealth = math.floor(item.InitialHealth * (100 + (#equipment.Levels - 1) * bonus) / 100 + 0.5)
            })
        })
    elseif item.Storage then
        local levels = BW.Config.Equipment.Levels
        details = string.Interpolate(text.StorageHints[item.Storage], {
            details = details, health = item.InitialHealth, first = levels[1].Cases, last = levels[#levels].Cases
        })
    elseif item.Supply then
        local settings = BW.Config.Supplies
        details = string.Interpolate(BW.Config.Text.Supplies.Hints[item.Supply], {
            details = details, health = settings.Health, armor = settings.Armor,
            hits = settings.HelmetHits, percent = settings.HelmetReduction,
            wait = settings.RepairDelay, repair = settings.RepairHealth, delay = settings.AntiScanDelay
        })
        details = string.Interpolate(BW.Config.Text.Supplies.Tooltip, {
            details = details, seconds = settings.AutoSellTime
        })
    end
    local upgrade, saleRate
    if item.PowerOutput or item.PowerUsage or item.Storage then
        local cfg = BW.Config.Equipment
        local ranks = item.Printer and cfg.PrinterLevels or cfg.DeviceLevels
        local floor = item.Level or 1
        upgrade = {
            two = math.max(floor, ranks[2]), three = math.max(floor, ranks[3]),
            four = math.max(floor, ranks[4]), five = math.max(floor, ranks[5]),
            currency = economy.Currency
        }
    end
    local boosters = BW.Loader.Modules.boosters
    --- The regular thumbnail remains available while booster materials reload.
    ---@cast boosters BWClientBoosters, +nil
    if boosters then
        local hint, paint = boosters:ShopCard(item.ID, details)
        if hint then details, badge = hint, paint end
    end
    if badge or item.Printer then
        card.Icon:SetVisible(false)
    else
        card:SetModel(weaponModel or weapon and weapon.WorldModel or item.Turret and item.Turret.Model or item.Model)
    end
    card:SetSize(size, size)
    card:SetTooltip(details)
    card.PerformLayout = function(self)
        self.Icon:StretchToParent(16, 14, 16, 18)
    end
    card.DoClick = function()
        if canBuy then
            RunConsoleCommand(BW.Config.Commands.ConsolePrefix .. "buy", item.ID)
            return
        end
        local now = RealTime()
        if now < nextNotice then return end
        nextNotice = now + BW.Config.Commands.Options.buy.Cooldown
        local message = (needLevel or needRole) and shop:LockMessage(item, needLevel, needRole) or reason
        notices:AddNotification(BW.NotifyType.Error, message)
    end
    card.Paint = function(self, w, h)
        local hovered = self:IsHovered()
        draw.RoundedBox(6, 0, 0, w, h, hovered and colors.Accent or style.Outline)
        draw.RoundedBox(5, 1, 1, w - 2, h - 2, style.Card)
        if tint.body and not needLevel and not needRole then
            draw.RoundedBoxEx(5, 1, 1, w - 2, h - 19, tint.body, true, true, false, false)
        end
        if hovered then draw.RoundedBox(5, 1, 1, w - 2, h - 2, style.Hover) end
    end
    card.PaintOver = function(self, w, h)
        if needLevel or needRole then
            draw.RoundedBox(5, 1, 1, w - 2, h - 2, prices.locked)
            -- Center the lock and all visible requirement lines as a single block.
            local combined = needLevel and needRole
            local split = combined and not both
            local gap = split and 1 or 3
            local height = labelHeight * (split and 2 or 1)
            local top = math.floor((h - 16 - gap - height - shadowSize) / 2)
            local textY = top + 16 + gap + labelHeight / 2
            local left = w / 2 - 8
            surface.SetMaterial(lock)
            surface.SetDrawColor(BW.Config.Palette.Black)
            for offset = shadowSize, 1, -1 do
                surface.DrawTexturedRect(left + offset, top + offset, 16, 16)
            end
            surface.SetDrawColor(BW.Config.Palette.White)
            surface.DrawTexturedRect(left, top, 16, 16)
            local caption = combined and both or needLevel and level or role
            shadowed(caption, requirementFont, textY)
            if split then shadowed(role, requirementFont, textY + labelHeight) end
            return
        end

        if badge then badge(w / 2, h / 2) end
        -- Leave a one-pixel divider above the darker price strip.
        draw.RoundedBoxEx(5, 1, h - 18, w - 2, 17, colors.Background, false, false, true, true)
        draw.RoundedBoxEx(5, 1, h - 17, w - 2, 16, tint.strip, false, false, true, true)
        shadowed(name, titleFont, 10)
        shadowed(price, amountFont, h - 9 - shadowSize / 2)
    end

    local preview
    return card, function(balance, currentLevel, group)
        -- Sandbox can build the tab before LocalPlayer exists. Use the validated role from the panel.
        if upgrade then
            local rates = BW.Config.Shop.SellPercent
            local rate = rates[group] or rates.user
            if saleRate ~= rate then
                saleRate = rate
                upgrade.sale = big.Compact(big.Percent(cost, rate))
                card:SetTooltip(details .. string.Interpolate(text.UpgradeTooltip, upgrade))
            end
        end
        needLevel, needRole = shop:GetLocks(item, currentLevel, group)
        if item.Printer then
            -- Locked cards only show their requirements. Create a model on the first unlock.
            local unlocked = not needLevel and not needRole
            if unlocked and not preview then preview = printerPreview(card, item) end
            if preview then preview:SetVisible(unlocked) end
        end
        local affordable = big.Compare(balance, cost) >= 0
        canBuy = affordable and not needLevel and not needRole
        reason = BW.Config.Text.Commands.InsufficientFunds
        if not affordable then
            tint = prices.low
        elseif big.Compare(balance, tenfold) >= 0 then
            tint = prices.high
        else
            tint = prices.enough
        end
        card:SetCursor(canBuy and "hand" or "arrow")
    end
end

local function searchBar(parent, text)
    local entry = vgui.Create("DTextEntry", parent)
    --- Use the native input so Sandbox can manage keyboard focus while Q is open.
    ---@cast entry BWShopSearch
    entry:Dock(TOP)
    entry:DockMargin(0, 0, 0, 3)
    entry:SetPlaceholderText(text.Search)
    entry:SetMaximumCharCount(64)
    entry:SetUpdateOnType(true)

    local clear = vgui.Create("DImageButton", entry)
    --- Match the icon position of the Sandbox creation tab search field.
    ---@cast clear BWShopClear
    clear:Dock(RIGHT)
    clear:DockMargin(4, 2, 4, 2)
    clear:SetSize(16, 16)
    clear:SetMaterial(magnifier)
    clear:SetMouseInputEnabled(false)
    clear:SetTooltip(text.ClearSearch)
    clear.DoClick = function()
        -- SetValue ignores changes while the field has keyboard focus.
        entry:SetText("")
        entry:OnValueChange("")
    end
    return entry, clear
end

local function createShop()
    local text, colors = BW.Config.Text.Shop, BW.Config.Colors
    local root = vgui.Create("DHorizontalDivider")
    root:SetLeftWidth(192)
    root:SetLeftMin(100)
    root:SetRightMin(120)
    root:SetDividerWidth(6)
    local tree = vgui.Create("DTree", root)
    --- Derma manages selection and forwards the selected node to the catalog filter.
    ---@cast tree BWShopTree
    root:SetLeft(tree)
    local all = tree:AddNode(text.AllItems, "icon16/cart.png")
    tree:SetSelectedItem(all)

    local content = vgui.Create("Panel", root)
    root:SetRight(content)
    local search, clear = searchBar(content, text)
    local empty = vgui.Create("DLabel", content)
    empty:Dock(TOP)
    empty:SetContentAlignment(5)
    empty:SetText(text.NoResults)
    empty:SetVisible(false)

    local panel = vgui.Create("DCategoryList", content)
    --- Keep native headers and scrolling while leaving the outer background transparent.
    ---@cast panel BWShopList
    panel:Dock(FILL)
    local nodes, sections, updates = {}, {}, {}
    local query = ""
    local function filter()
        local active, found = tree:GetSelectedItem(), false
        for _, section in ipairs(sections) do
            local matches = false
            if active == all or active == section.node then
                for _, item in ipairs(section.items) do
                    local visible = query == "" or item.name:find(query, 1, true) ~= nil
                        or item.id:find(query, 1, true) ~= nil
                    item.card:SetVisible(visible)
                    if visible then matches = true end
                end
            end
            section.header:SetVisible(matches)
            if matches then
                found = true
                if active ~= all or query ~= "" then section.header:SetExpanded(true) end
                -- DIconLayout caches its dimensions even when individual cards disappear.
                section.grid:Layout()
                section.header:InvalidateLayout()
            end
        end
        empty:SetVisible(not found)
        panel:GetCanvas():InvalidateLayout()
        panel:GetVBar():SetScroll(0)
    end
    tree.OnNodeSelected = filter
    search.OnValueChange = function(_, value)
        local filled = value ~= ""
        clear:SetMaterial(filled and cross or magnifier)
        clear:SetMouseInputEnabled(filled)
        local nextQuery = BW.FoldSearch(string.Trim(value))
        if nextQuery == query then return end
        query = nextQuery
        filter()
    end

    local style = colors.Shop
    local function tint(color)
        return { body = ColorAlpha(color, style.TintAlpha), strip = ColorAlpha(color, style.PriceAlpha) }
    end
    local prices = {
        pending = { strip = ColorAlpha(colors.TextDisabled, style.PriceAlpha) },
        locked = ColorAlpha(style.Card, style.LockedAlpha),
        low = tint(colors.Error),
        enough = tint(colors.Success),
        high = tint(colors.Info)
    }
    for _, category in ipairs(BW.Config.Shop.Categories) do
        local group = category.Group
        local node = nodes[group]
        if not node then
            node = tree:AddNode(text.Groups[group], "icon16/" .. BW.Config.Shop.GroupIcons[group] .. ".png")
            node:SetTooltip(text.Groups[group])
            nodes[group] = node
        end
        local header = panel:Add(text.Categories[category.ID])
        --- DCategoryList creates a native expandable category for each entry.
        ---@cast header DCollapsibleCategory
        local grid = vgui.Create("DIconLayout")
        grid:SetBorder(4)
        grid:SetSpaceX(4)
        grid:SetSpaceY(4)
        local section = { node = node, header = header, grid = grid, items = {} }
        for _, entry in ipairs(pricedItems(category.Items)) do
            local card, update = addCard(grid, entry, prices)
            local id = entry.item.ID
            updates[#updates + 1] = update
            section.items[#section.items + 1] = {
                card = card, name = BW.FoldSearch(text.Items[id]), id = id:lower()
            }
        end
        header:SetContents(grid)
        sections[#sections + 1] = section
    end

    -- Read the private profile once per visible frame, then update cards only on changes.
    local balance, level, group
    panel.Paint = function()
        local ply = LocalPlayer()
        --- The shop dependency installs these readers through playerdata.
        ---@cast ply BWShopPlayer
        if not IsValid(ply) or not ply.GetMoney or not ply.GetLevel then return end
        local money, currentLevel, currentGroup = ply:GetMoney(), ply:GetLevel(), BW.RoleID(ply)
        if not money or not currentLevel then return end
        if balance == money and level == currentLevel and group == currentGroup then return end
        balance, level, group = money, currentLevel, currentGroup
        for _, update in ipairs(updates) do update(balance, level, group) end
    end
    return root
end

--- Adds the shop immediately after the curated props tab. Client only. Returns nothing.
function MODULE:Init()
    menu = assert(BW.Loader.Modules.spawnmenu)
    shop = assert(BW.Loader.Modules.shop)
    big = assert(BW.Loader.Modules.bigint)
    notices = assert(BW.Loader.Modules.notify)
    local font = BW.Config.Fonts.Menu
    nameFont = BW.Loader.RegisterFont(font, 800, 18)
    smallNameFont = BW.Loader.RegisterFont(font, 800, 16)
    labelFont = BW.Loader.RegisterFont(font, 700, 18)
    smallLabelFont = BW.Loader.RegisterFont(font, 700, 16)
    priceFont = BW.Loader.RegisterFont(font, 750, 16)
    smallPriceFont = BW.Loader.RegisterFont(font, 600, 13)
    menu:RegisterTab("shop", {
        Label = BW.TextKeys.SpawnMenu.Shop,
        Icon = "icon16/cart.png",
        Order = -100,
        Create = createShop
    })
end

--- Releases the creation tab before a module reload. Client only. Returns nothing.
function MODULE:Shutdown()
    if menu then menu:UnregisterTab("shop") end
    menu = nil
end
