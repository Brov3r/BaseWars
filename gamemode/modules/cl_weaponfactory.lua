--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Weapon Factory Menu"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "entityinfo", "playerdata", "bigint", "shop" }

local channel, window, info, big, shop
local cog = Material("icon16/cog.png", "smooth")
local cross = Material("icon16/cross.png", "smooth")
local money = Material("icon16/money.png", "smooth")
local case = Material("icon16/briefcase.png", "smooth")
local lightning = Material("icon16/lightning.png", "smooth")
local clock = Material("icon16/clock.png", "smooth")
local ammoBox = Material("icon16/package_green.png", "smooth")
local rowHeight = 72

local function close()
    if IsValid(window) then window:Remove() end
    window = nil
end

local function preview(row, class, scale)
    local model = BW.Config.WeaponFactory.Models[class]
    if not model then
        local weapon = weapons.Get(class)
        model = weapon and weapon.WorldModel
    end
    if type(model) ~= "string" or model == "" or not file.Exists(model, "GAME") then return end

    -- Keep native spawn and context actions off the cached thumbnail.
    local thumb = vgui.Create("SpawnIcon", row)
    BW.MenuUI.Place(thumb, scale, 6, 4, 64, 64)
    thumb:SetModel(model)
    thumb:SetTooltip(nil)
    thumb:SetMouseInputEnabled(false)
    thumb:SetKeyboardInputEnabled(false)
    return thumb
end

local function addRecipe(list, fonts, token, index, state)
    local class, digits = net.ReadString(), net.ReadString()
    local seconds, ammo = net.ReadUInt(16), net.ReadUInt(31)
    local ui, colors, text = BW.MenuUI, BW.Config.Colors.Menu, BW.Config.Text.WeaponFactory
    local s, price = fonts.Scale, big.Normalize(digits)
    local name = info:WeaponName(class)
    local title = ui.Fit(name, fonts.Body, 274 * s)
    local duration = string.Interpolate(text.Duration, { seconds = seconds })
    local reserve = string.Interpolate(text.Reserve, { ammo = ammo })
    surface.SetFont(fonts.Small)
    local ammoX = math.max(162 * s, 119 * s + surface.GetTextSize(duration))
    local rounds = ui.Fit(reserve, fonts.Small, 350 * s - ammoX)
    local amount = #digits <= 5 and string.Comma(digits, BW.Config.Economy.Separator) or big.Compact(price)
    local action = string.Interpolate(text.Craft, { currency = BW.Config.Economy.Currency, amount = amount })
    local row, tint = vgui.Create("DPanel", list), ui.Transition()
    row:Dock(TOP)
    row:SetTall(math.Round(rowHeight * s))
    row:DockMargin(0, 0, 0, math.Round(4 * s))
    local thumb = preview(row, class, s)
    local button = ui.Button(row)
    button:Dock(RIGHT)
    button:SetWide(math.Round(156 * s))
    local inset = math.Round(17 * s)
    button:DockMargin(0, inset, math.Round(12 * s), inset)
    local product = shop.products[class]
    local entry = {
        button = button, price = price, class = class, row = row,
        levelLabel = product and product.Level and string.Interpolate(BW.Config.Text.Shop.Level, { level = product.Level }),
        tooltip = string.Interpolate(text.Craft, { currency = BW.Config.Economy.Currency, amount = digits })
    }
    state.entries[index] = entry
    row.Paint = function(_, w, h)
        local hover = button:IsEnabled() and button:IsHovered()
        local active = state.active == index
        ui.Rect(tint(active and colors.Selected or hover and colors.Hover or colors.Row), 0, 0, w, h)
        if active then ui.Rect(colors.Accent, 0, 0, 3 * s, h) end
        ui.Rect(colors.Field, 6 * s, 4 * s, 64 * s, 64 * s)
        if not thumb then ui.Icon(case, 30 * s, h / 2, 16 * s) end
        ui.Caption(title, fonts.Body, 82 * s, h * 0.33, BW.Config.Palette.White)
        ui.Icon(clock, 82 * s, h * 0.68, 14 * s)
        ui.Caption(duration, fonts.Small, 102 * s, h * 0.68, colors.Muted)
        ui.Icon(ammoBox, ammoX, h * 0.68, 14 * s)
        ui.Caption(rounds, fonts.Small, ammoX + 20 * s, h * 0.68, colors.Muted)
    end
    ---@param btn DButton # Recipe action with a pressed state.
    button.Paint = function(btn, w, h)
        if state.active == index then
            local color = state.powered and colors.Active or colors.Gold
            ui.Caption(state.remaining, fonts.Small, w / 2, h * 0.3, color, TEXT_ALIGN_CENTER)
            ui.Rect(colors.Field, 0, h - 8 * s, w, 6 * s)
            ui.Rect(color, 0, h - 8 * s, w * state.fill, 6 * s)
            return true
        end
        local fill, ink, edge = colors.Control, colors.Muted, colors.Border
        if btn:IsEnabled() then
            fill, ink, edge = colors.Selected, colors.Active, BW.Config.Palette.DarkSky
            if btn:IsHovered() then fill, ink = btn:IsDown() and colors.Active or colors.Accent, colors.Header end
        elseif state.ready then
            fill, ink, edge = colors.Danger, BW.Config.Palette.LightRed, colors.DangerHover
        end
        ui.Rect(edge, 0, 0, w, h)
        ui.Rect(fill, 1, 1, w - 2, h - 2)
        local label = state.sent == index and not state.fill and text.Ordering or entry.requirement or action
        ui.Caption(label, fonts.ButtonSmall, w / 2, h / 2, ink, TEXT_ALIGN_CENTER)
        return true
    end
    button.DoClick = function()
        local ply = LocalPlayer()
        if state.sent or not state.ready or not button:IsEnabled() or not IsValid(ply) or not ply:HasMoney(price) then return end
        -- The server consumes each selection once. Wait for replicated work before showing progress.
        state.sent, state.waitUntil = index, RealTime() + 4
        ui.PlayClick()
        net.Start(channel)
        net.WriteUInt(token, 32)
        net.WriteUInt(index, 8)
        net.SendToServer()
    end
end

local function selectOrder(state, list, class)
    if class == state.class then return end
    state.class, state.active = class, nil
    if not class then return end

    -- Prefer the exact clicked recipe if multiple entries produce the same weapon.
    for i, entry in ipairs(state.entries) do
        if entry.class == class and (not state.active or i == state.sent) then state.active = i end
    end
    if state.active and #state.entries > 6 then list:ScrollToChild(state.entries[state.active].row) end
end

local function receive()
    local token, factory, count = net.ReadUInt(32), net.ReadEntity(), net.ReadUInt(8)
    if not IsValid(factory) or factory:GetClass() ~= "bw_weapon_factory" or count == 0 then return end
    --- The entity class check above verifies the networked station.
    ---@cast factory BWWeaponFactory
    close()
    local ui, colors, text = BW.MenuUI, BW.Config.Colors.Menu, BW.Config.Text.WeaponFactory
    local styles = BW.Loader.Fonts.Menu
    local fonts = styles[1]
    local scale = math.min(ScrW() / 620, ScrH() / 600, math.max(1, ScrH() / 1080))
    for _, style in ipairs(styles) do
        if style.Scale <= scale then fonts = style end
    end
    local s = fonts.Scale
    local pad, header, status = math.Round(10 * s), math.Round(48 * s), math.Round(38 * s)
    local width = math.Round(572 * s)
    local height = math.min(count, 6) * (math.Round(rowHeight * s) + math.Round(4 * s))
    local expires, level = RealTime() + 60, factory:GetUpgradeLevel()
    local title = BW.Config.Text.Shop.Items.bw_weapon_factory
    local state, balance, progress = { entries = {} }, {}, {}
    local watts = { watts = factory.PowerUsage }
    local powered = string.Interpolate(text.Powered, watts)
    local required = string.Interpolate(text.PowerRequired, watts)
    surface.SetFont(fonts.Small)
    local terms = ui.Fit(text.Terms, fonts.Detail, width - 72 * s - surface.GetTextSize(powered))

    window = vgui.Create("EditablePanel")
    window:SetSize(width, header + status + height + pad)
    window:Center()
    window.Paint = function(_, w, h)
        ui.Rect(colors.Border, 0, 0, w, h)
        ui.Rect(colors.Background, 1, 1, w - 2, h - 2)
        ui.Rect(colors.Header, 1, 1, w - 2, header)
        ui.Icon(cog, 16 * s, header / 2, 16 * s)
        ui.Caption(title, fonts.Name, 42 * s, header / 2, BW.Config.Palette.White)
        if balance.value then
            ui.Icon(money, w - header - balance.width - 34 * s, header / 2, 16 * s)
            ui.Caption(balance.value, fonts.Small, w - header - pad, header / 2, colors.Active, TEXT_ALIGN_RIGHT)
        end
        local y = header + status / 2
        ui.Icon(lightning, 16 * s, y, 16 * s)
        ui.Caption(state.powered and powered or required, fonts.Small, 42 * s, y,
            state.powered and colors.Active or colors.Gold)
        if state.fill then
            -- A paid recipe can disappear from the catalog during a config refresh.
            ui.Caption(state.active and state.name or state.remaining, fonts.Small,
                w - 16 * s, y, BW.Config.Palette.White, TEXT_ALIGN_RIGHT)
        elseif state.powered then
            ui.Caption(terms, fonts.Detail, w - 16 * s, y, colors.Muted, TEXT_ALIGN_RIGHT)
        end
    end

    local exit = ui.Button(window)
    exit:SetPos(width - header, 0)
    exit:SetSize(header, header)
    exit:SetTooltip(BW.Config.Text.Menu.Close)
    exit.Paint = function(btn, w, h)
        if btn:IsHovered() then ui.Rect(colors.Hover, 1, 1, w - 2, h - 2) end
        ui.Icon(cross, w / 2 - 7 * s, h / 2, 14 * s)
        return true
    end
    exit.DoClick = close

    local list = vgui.Create("DScrollPanel", window)
    list:SetPos(pad, header + status)
    list:SetSize(width - pad * 2, height)
    ui.StyleScroll(list, s)
    for i = 1, count do addRecipe(list, fonts, token, i, state) end

    window.OnKeyCodePressed = function(_, key)
        if key == KEY_ESCAPE then close() end
    end
    window.Think = function()
        local ply = LocalPlayer()
        if not IsValid(ply) or not ply:Alive() or not IsValid(factory) then return close() end
        local eye = ply:EyePos()
        if factory:NearestPoint(eye):DistToSqr(eye) > BW.Config.Shop.Distance ^ 2 then return close() end
        local name, _, fill = factory:GetBWInfo(progress, info)
        if not fill then
            -- Release the cursor for pickup, or let the player reopen after a rejected request.
            if state.sent and (state.fill or RealTime() >= state.waitUntil) then return close() end
            if RealTime() >= expires or factory:GetUpgradeLevel() ~= level then return close() end
        end
        selectOrder(state, list, progress.class)
        if fill and progress.value ~= state.value then
            state.value, state.remaining = progress.value, ui.Fit(progress.value, fonts.Small, 156 * s)
        end
        local current = ply:GetMoney()
        if current and current ~= state.balance then
            info:CashValue(balance, big.Decimal(current))
            surface.SetFont(fonts.Small)
            balance.width = surface.GetTextSize(balance.value)
        end
        if name ~= state.label then
            state.label, state.name = name, ui.Fit(name, fonts.Small, 280 * s)
        end
        state.powered = factory:IsPowered()
        local reason = fill and text.Busy or state.sent and text.Ordering or not state.powered and required
            or not current and BW.Config.Text.HUD.Loading
        local buyerLevel, group = ply:GetLevel(), BW.RoleID(ply)
        if state.reason ~= reason or state.balance ~= current or state.buyerLevel ~= buyerLevel or state.group ~= group then
            state.reason, state.balance, state.ready = reason, current, not reason
            state.buyerLevel, state.group = buyerLevel, group
            for _, entry in ipairs(state.entries) do
                local item, locked = shop.products[entry.class], nil
                entry.requirement = nil
                if item then
                    local levelLocked, roleLocked = shop:GetLocks(item, buyerLevel, group)
                    if levelLocked or roleLocked then locked = shop:LockMessage(item, levelLocked, roleLocked) end
                    if levelLocked then entry.requirement = entry.levelLabel end
                end
                local enabled = state.ready and not locked and big.Compare(current, entry.price) >= 0
                entry.button:SetEnabled(enabled)
                entry.button:SetCursor(enabled and "hand" or "arrow")
                entry.button:SetTooltip(reason or locked or enabled and entry.tooltip or BW.Config.Text.Commands.InsufficientFunds)
            end
        end
        -- Smooth only confirmed progress. Power loss freezes the exact server fraction.
        state.fill = fill and state.fill and state.powered and math.Approach(state.fill, fill, FrameTime() * 2) or fill
    end
    window:MakePopup()
    window:RequestFocus()
end

--- Receive the private catalog for a server-authorized use. Client only. Returns nothing.
function MODULE:Init()
    channel = BW.Config.WeaponFactory.Message
    info, big, shop = BW.Loader.Modules.entityinfo, BW.Loader.Modules.bigint, BW.Loader.Modules.shop
    net.Receive(channel, receive)
end

--- Close stale selections and release the owned receiver. Client only. Returns nothing.
function MODULE:Shutdown()
    close()
    if channel and net.Receivers[channel:lower()] == receive then net.Receivers[channel:lower()] = nil end
end
