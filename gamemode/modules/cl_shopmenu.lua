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

local function addCard(grid, item, prices)
    local text, economy, colors = BW.Config.Text.Shop, BW.Config.Economy, BW.Config.Colors
    local style = colors.Shop
    local cost, amount = shop:GetPrice(item)
    if not cost then
        BW.Log.warn("[Shop]", "Invalid price for", item.ID)
        return
    end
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
    -- Request the same cached thumbnail as Props before enlarging the button.
    card:SetModel(item.Model)
    card:SetSize(size, size)
    card:SetTooltip(tooltip(item, digits))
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
        draw.RoundedBox(6, 0, 0, w, h, style.Outline)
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

        -- Leave a one-pixel divider above the darker price strip.
        draw.RoundedBoxEx(5, 1, h - 18, w - 2, 17, colors.Background, false, false, true, true)
        draw.RoundedBoxEx(5, 1, h - 17, w - 2, 16, tint.strip, false, false, true, true)
        shadowed(name, titleFont, 10)
        shadowed(price, amountFont, h - 9 - shadowSize / 2)
    end

    return function(balance, currentLevel, group)
        needLevel, needRole = shop:GetLocks(item, currentLevel, group)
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

local function createShop()
    local panel = vgui.Create("DCategoryList")
    --- Keep native headers and scrolling while leaving the outer background transparent.
    ---@cast panel BWShopList
    local updates = {}
    local colors = BW.Config.Colors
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
        local section = panel:Add(BW.Config.Text.Shop.Categories[category.ID])
        --- DCategoryList creates a native expandable category for each entry.
        ---@cast section DCollapsibleCategory
        local grid = vgui.Create("DIconLayout")
        grid:SetBorder(4)
        grid:SetSpaceX(4)
        grid:SetSpaceY(4)
        for _, item in ipairs(category.Items) do
            updates[#updates + 1] = addCard(grid, item, prices)
        end
        section:SetContents(grid)
    end

    -- Read the private profile once per visible frame, then update cards only on changes.
    local balance, level, group
    panel.Paint = function()
        local ply = LocalPlayer()
        --- The shop dependency installs these readers through playerdata.
        ---@cast ply BWShopPlayer
        if not IsValid(ply) or not ply.GetMoney then return end
        local money, currentLevel, currentGroup = ply:GetMoney(), ply:GetLevel(), BW.RoleID(ply)
        if not money or not currentLevel then return end
        if balance == money and level == currentLevel and group == currentGroup then return end
        balance, level, group = money, currentLevel, currentGroup
        for _, update in ipairs(updates) do update(balance, level, group) end
    end
    return panel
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
        Label = BW.Config.Text.SpawnMenu.Shop,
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
