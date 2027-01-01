---@class BWMenuScrollBar : DVScrollBar # Compact track shared by navigation and content panels.
---@field btnGrip DScrollBarGrip # Native draggable grip installed by Derma.

---@class BWMenuSurface : DPanel # Borderless menu container painted by its owning page.
---@field Paint? fun(self: BWMenuSurface, w: number, h: number) # Draws the control inside its current pixel bounds.

---@class BWMenuPage : Panel # Content area supplied by a registered menu section.
---@field OnMenuBack? fun(self: BWMenuPage): boolean # Consume Escape when a nested dialog was dismissed.
---@field CanSwitchSection? fun(self: BWMenuPage): boolean # Block navigation while a page is busy. Omit for unrestricted navigation.

---@class BWMenu : EditablePanel # Common client window with an ordered sidebar and one active page.
---@field Sections table<string, BWMenuPageInfo> # Registered entries owned by the active menu module.
---@field Order BWMenuGroup[] # Visible categories in sidebar order for this session.
---@field Groups table<string, BWMenuGroup> # Visible category for each accessible tab ID.
---@field Buttons table<BWMenuGroup, DButton> # Sidebar controls used to reveal programmatic selections.
---@field Navigation DScrollPanel # Category list below the fixed player profile.
---@field Tabs? DHorizontalScroller # Tab strip for the active category, absent for a single page.
---@field TabButtons table<string, DButton> # Current tab controls indexed by section ID.
---@field Active? string # Current selection, absent before the first page opens.
---@field Selection table # Client menu state retaining only the active page ID across window instances.
---@field Page? BWMenuPage # Mounted content panel or nil while rebuilding the window.
---@field Card DPanel # Draggable window fitted to the viewport.
---@field Sidebar number # Sidebar width in unscaled layout units.
---@field Scale number # Selected scale for layout coordinates and fonts.
---@field Fonts table # Shared menu font names for the current scale.
---@field DragX? number # Horizontal cursor offset while dragging the title.
---@field DragY? number # Vertical cursor offset while dragging the title.
local PANEL = {}
local HEADER, PROFILE, TABS, MIN_WIDTH = 36, 88, 42, 980
local close = Material("icon16/cross.png", "smooth")
local blur = Material("pp/blurscreen")

local function playSound(path)
    if path and path ~= "" then surface.PlaySound(path) end
end

--- Plays the configured click for a user action in the F4 menu. Client only. Returns nothing.
local function playClick()
    playSound(BW.Config.Menu.ClickSound)
end

--- Plays the outcome once when a menu action finishes. Client only. Returns nothing.
---@param success boolean # True for a confirmed action, false for rejected input, server errors or timeouts.
local function playResult(success)
    playSound(BW.Config.Menu[success and "SuccessSound" or "ErrorSound"])
end

local function icon(material, x, y, size)
    surface.SetMaterial(material)
    surface.SetDrawColor(BW.Config.Palette.White)
    surface.DrawTexturedRect(math.Round(x), math.Round(y - size / 2), size, size)
end

local function caption(value, font, x, y, color, align)
    draw.SimpleText(value, font, x, y, color, align or TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
end

--- Paints a flat menu surface in local pixel coordinates. Client only. Returns nothing.
---@param color Color # Read-only surface tint including opacity.
---@param x number # Left edge in pixels.
---@param y number # Top edge in pixels.
---@param w number # Width in pixels.
---@param h number # Height in pixels.
local function rect(color, x, y, w, h)
    surface.SetDrawColor(color)
    surface.DrawRect(x, y, w, h)
end

--- Blurs the scene before drawing a full-screen overlay at the screen origin. Client only. Returns nothing.
---@param w number # Viewport width in pixels.
---@param h number # Viewport height in pixels.
local function backdrop(w, h)
    -- Derma's blur helper adds a second tint on top of the configured one.
    surface.SetMaterial(blur)
    surface.SetDrawColor(BW.Config.Palette.White)
    local passes = BW.Graphics and BW.Graphics.Values.Blur or 2
    for pass = 1, passes do
        blur:SetFloat("$blur", pass * 2.5)
        blur:Recompute()
        render.UpdateScreenEffectTexture()
        surface.DrawTexturedRect(0, 0, w, h)
    end
    rect(BW.Config.Colors.Scoreboard.Backdrop, 0, 0, w, h)
end

local function fit(value, font, width)
    surface.SetFont(font)
    if surface.GetTextSize(value) <= width then return value end
    local suffix = BW.Config.Text.Notify.Ellipsis
    local length = utf8.len(value) or 0
    repeat
        length = length - 1
        local short = utf8.sub(value, 1, length) .. suffix
        if surface.GetTextSize(short) <= width then return short end
    until length <= 0
    return suffix
end

local function place(panel, scale, x, y, w, h)
    -- Round shared edges, since rounding position and width separately can clip the last pixel.
    local left, top = math.Round(scale * x), math.Round(scale * y)
    panel:SetPos(left, top)
    panel:SetSize(math.Round(scale * (x + w)) - left, math.Round(scale * (y + h)) - top)
end

--- Creates a borderless button whose owning page paints the label and background. Client only.
---@param parent Panel # Menu container that owns the button.
---@return DButton button # Ready for a custom Paint and DoClick handler.
local function flatButton(parent)
    local btn = vgui.Create("DButton", parent)
    btn:SetText("")
    btn:SetDrawBorder(false)
    btn:SetPaintBorderEnabled(false)
    return btn
end

--- Gives one control an independent color transition without modifying theme colors. Client only.
---@return fun(target: Color): Color transition # Samples the transition toward the current target during Paint.
local function transition()
    local current, target, started
    local r, g, b, a
    -- Reuse a single intermediate color even when the pointer rapidly crosses a control.
    local base = BW.Config.Colors.Menu.Background
    local mixed = Color(base.r, base.g, base.b)
    return function(nextColor)
        if not current then
            current, target = nextColor, nextColor
        elseif target ~= nextColor then
            target, started = nextColor, RealTime()
            r, g, b, a = current.r, current.g, current.b, current.a
        end
        if not started then return target end
        local fraction = (RealTime() - started) / 0.12
        if fraction >= 1 then
            current, started = target, nil
        else
            mixed.r = math.Round(Lerp(fraction, r, target.r))
            mixed.g = math.Round(Lerp(fraction, g, target.g))
            mixed.b = math.Round(Lerp(fraction, b, target.b))
            mixed.a = math.Round(Lerp(fraction, a, target.a))
            current = mixed
        end
        return current
    end
end

local function styles(w, h)
    local list = BW.Loader.Fonts.Menu
    -- Keep both columns usable when the window shrinks on narrower screens.
    local scale = math.min(w / MIN_WIDTH, h / 540, math.max(1, ScrH() / 1080))
    for i = #list, 2, -1 do
        if list[i].Scale <= scale then return list[i] end
    end
    return list[1]
end

local function avatar(parent, ply, s, x, y, size)
    if not IsValid(ply) then return end
    local portrait = vgui.Create("BWRoundAvatar", parent)
    --- The reusable avatar adds Steam binding to the base VGUI panel.
    ---@cast portrait BWRoundAvatar
    place(portrait, s, x, y, size, size)
    portrait:SetPlayer(ply, size * s > 64 and 184 or 64)
end

local showTabs

--- Selects a visible tab, reusing a matching panel inside its category. Client only.
---@param id string # Stable page ID registered by the owner.
---@return boolean selected # False for unavailable pages or navigation blocked by the current page.
function PANEL:Select(id)
    local group, section = self.Groups[id], self.Sections[id]
    if not group or (group.Enabled and not group.Enabled()) or (section.Enabled and not section.Enabled()) then
        return false
    end
    if self.Active == id then return true end
    local page = self.Page
    if page and IsValid(page) and page.CanSwitchSection and not page:CanSwitchSection() then return false end

    local previous = self.Active and self.Sections[self.Active]
    local changed = self.Groups[self.Active] ~= group
    self:RequestFocus()
    if changed then
        showTabs(self, group)
        local btn, nav = self.Buttons[group], self.Navigation
        local bar = nav:GetVBar()
        bar:SetScroll(math.Clamp(bar:GetScroll(), btn:GetY() + btn:GetTall() - nav:GetTall(), btn:GetY()))
    end
    if self.Tabs then self.Tabs:ScrollToChild(self.TabButtons[id]) end
    if not page or not IsValid(page) or changed or not previous or previous.Panel ~= section.Panel then
        if page and IsValid(page) then page:Remove() end
        local content = vgui.Create(section.Panel, self.Card)
        --- Registered sections may implement the optional navigation callbacks.
        ---@cast content BWMenuPage
        local top = HEADER + (self.Tabs and TABS or 0)
        place(content, self.Scale, self.Sidebar, top, self.Card:GetWide() / self.Scale - self.Sidebar,
            self.Card:GetTall() / self.Scale - top)
        page = content
        self.Page = content
    end
    --- The current page was either reused or created from the registered panel class above.
    ---@cast page -nil
    self.Active, group.Selected = id, id
    if previous then
        page:Stop()
        page:SetAlpha(0)
        page:AlphaTo(255, 0.14)
    end
    if section.Open then section.Open(page, self, id) end
    self.Selection.active = self.Active
    return true
end

--- Gives the active section the first chance to close a nested dialog. Client only.
---@return boolean handled # True when the current page consumed Escape and the menu should stay open.
function PANEL:Back()
    local page = self.Page
    if page and IsValid(page) and page.OnMenuBack then return page:OnMenuBack() end
    return false
end

--- Derma controls use per-instance Paint and input overrides omitted by the generated stubs.
---@diagnostic disable: inject-field
local function panel(parent, s, x, y, w, h)
    local view = vgui.Create("DPanel", parent)
    --- Menu containers accept a page-specific Paint callback.
    ---@cast view BWMenuSurface
    place(view, s, x, y, w, h)
    view:SetPaintBackground(false)
    return view
end

--- Applies a compact scrollbar to a menu list. Client only. Returns nothing.
---@param list DScrollPanel # Scroll panel whose native track and grip should match the roster.
---@param scale number # Current menu scale relative to the reference layout.
local function styleScroll(list, scale)
    local bar, colors = list:GetVBar(), BW.Config.Colors.Menu
    --- DVScrollBar creates its grip before returning the control.
    ---@cast bar BWMenuScrollBar
    bar:SetWide(math.Round(6 * scale))
    bar:SetHideButtons(true)
    bar.Paint = function(_, w, h) rect(colors.Field, 0, 0, w, h) end
    bar.btnGrip.Paint = function(btn, w, h)
        rect(btn:IsHovered() and colors.Accent or colors.Grip, 0, 0, w, h)
    end
end

-- Registered sections use these same drawing and scaling helpers without reimplementing the shell.
BW.MenuUI = {
    Icon = icon, Caption = caption, Fit = fit, Place = place, Avatar = avatar, Panel = panel,
    Button = flatButton, Transition = transition, Rect = rect, Backdrop = backdrop, StyleScroll = styleScroll,
    PlayClick = playClick, PlayResult = playResult
}

local function navigationButton(self, parent, item, width, tabID)
    local s, f, c = self.Scale, self.Fonts, BW.Config.Colors.Menu
    local btn = flatButton(parent)
    local label = fit(item.Label, f.Label, (width - 56) * s)
    if label ~= item.Label then btn:SetTooltip(item.Label) end
    -- Center the icon and the fitted caption together in tabs. Sidebar rows share a fixed left edge.
    local offset, contentWidth = math.Round(26 * s)
    if tabID then
        surface.SetFont(f.Label)
        contentWidth = offset + surface.GetTextSize(label)
    end
    local function selected() return tabID or item.Selected end
    btn.Paint = function(ctrl, w, h)
        local active = selected() == self.Active
        if active then
            if not tabID then
                rect(c.Selected, 0, 0, w, h)
                rect(c.Accent, 0, 0, 3 * s, h)
            else
                rect(c.Hover, 0, 0, w, h)
                rect(c.Accent, 0, h - 2 * s, w, 2 * s)
            end
        elseif ctrl:IsHovered() then
            rect(tabID and c.Hover or c.RowBorder, 0, 0, w, h)
        end
        local left = tabID and math.Round((w - contentWidth) / 2) or 15 * s
        icon(item.Icon, left, h / 2, 16 * s)
        local ink = active and c.Accent or (ctrl:IsHovered() and BW.Config.Palette.White or c.Muted)
        caption(label, f.Label, tabID and left + offset or 41 * s, h / 2, ink)
        return true
    end
    btn.DoClick = function()
        local id = selected()
        if self.Active ~= id and self:Select(id) then playClick() end
    end
    return btn
end

showTabs = function(self, group)
    if IsValid(self.Tabs) then self.Tabs:Remove() end
    self.Tabs, self.TabButtons = nil, {}
    if #group.IDs < 2 then return end
    local s = self.Scale
    local tabs = vgui.Create("DHorizontalScroller", self.Card)
    self.Tabs = tabs
    place(tabs, s, self.Sidebar, HEADER, self.Card:GetWide() / s - self.Sidebar, TABS)
    tabs.Paint = function(_, w, h)
        local c = BW.Config.Colors.Menu
        rect(c.Toolbar, 0, 0, w, h)
        rect(c.RowBorder, 0, h - 1, w, 1)
    end
    for _, id in ipairs(group.IDs) do
        local section = self.Sections[id]
        surface.SetFont(self.Fonts.Label)
        local width = math.Clamp(math.ceil(surface.GetTextSize(section.Label) / s) + 60, 128, 280)
        local btn = navigationButton(self, tabs:GetCanvas(), section, width, id)
        btn:SetWide(math.Round(width * s))
        self.TabButtons[id] = btn
        tabs:AddPanel(btn)
    end
end

local function profile(self, card)
    local ply, s, f, c = LocalPlayer(), self.Scale, self.Fonts, BW.Config.Colors.Menu
    --- Player data may still be loading when the menu first opens.
    ---@cast ply BWHUDPlayer
    local view = panel(card, s, 0, HEADER, self.Sidebar, PROFILE)
    avatar(view, ply, s, 14, 18, 52)
    local width = (self.Sidebar - 92) * s
    local name, teamName, balance, nick, teamLabel, amount
    local economy, text = BW.Config.Economy, BW.Config.Text.HUD
    local parts = { currency = economy.Currency }
    view.Paint = function(_, w, h)
        if not IsValid(ply) then return end
        local current, teamTitle = ply:Nick(), team.GetName(ply:Team()) or ""
        if name ~= current then name, nick = current, fit(current, f.Body, width) end
        if teamName ~= teamTitle then teamName, teamLabel = teamTitle, fit(teamTitle, f.Detail, width) end
        local money = ply.GetMoney and ply:GetMoney()
        if money ~= balance or not amount then
            balance, amount = money, text.Loading
            if money ~= nil then
                -- Large balances arrive as exact decimal strings, including values beyond Lua's integer precision.
                local digits = type(money) == "string" and money or string.format("%.0f", money)
                if #digits <= 16 then
                    local groupDigits = string.Comma
                    --- GMod also accepts decimal strings, keeping 16-digit balances exact.
                    ---@cast groupDigits fun(value: string, separator: string): string
                    parts.amount = groupDigits(digits, economy.Separator)
                    amount = string.Interpolate(text.Balance, parts)
                end
                surface.SetFont(f.Small)
                if #digits > 16 or surface.GetTextSize(amount) > width then
                    parts.first, parts.fraction, parts.exponent = digits:sub(1, 1), digits:sub(2, 4), #digits - 1
                    parts.amount = string.Interpolate(text.CompactAmount, parts)
                    amount = fit(string.Interpolate(text.Balance, parts), f.Small, width)
                end
            end
        end
        caption(nick, f.Body, 78 * s, 23 * s, BW.Config.Palette.White)
        caption(amount, f.Small, 78 * s, 45 * s, c.Accent)
        caption(teamLabel, f.Detail, 78 * s, 65 * s, c.Muted)
        rect(c.Border, 0, h - 1, w, 1)
    end
end

local function shell(self)
    if IsValid(self.Card) then self.Card:Remove() end
    local previous = self.Active or self.Selection.active
    self.Active, self.Page, self.Tabs = nil, nil, nil
    self:SetSize(ScrW(), ScrH())
    local h = math.Round(ScrH() * 0.82)
    -- Keep a usable minimum at 640x480 and limit the reach between controls on ultrawide screens.
    local minimum = MIN_WIDTH * BW.Loader.Fonts.Menu[1].Scale
    local w = math.Round(math.min(ScrW(), math.max(minimum, math.min(ScrW() * 0.80, h * 2.1))))
    self.Fonts = styles(w, h)
    local t, s, f, c = BW.Config.Text.Menu, self.Fonts.Scale, self.Fonts, BW.Config.Colors.Menu
    self.Scale = s
    self.DragX, self.DragY = nil, nil
    local width, height = w / s, h / s
    local side = math.Clamp(math.Round(width * 0.18), 200, 248)
    self.Sidebar = side
    local card = panel(self, s, 0, 0, width, height)
    card:Center()
    self.Card = card
    card.Paint = function(_, wide, tall)
        local x, y = math.Round(side * s), math.Round(HEADER * s)
        rect(c.Background, x, y, wide - x, tall - y)
        rect(c.Sidebar, 0, y, x, tall - y)
        rect(c.Border, x - 1, y, 1, tall - y)
    end
    local header = panel(card, s, 0, 0, width, HEADER)
    header:SetCursor("sizeall")
    local heading = fit(t.Heading, f.Name, w - 80 * s)
    header.Paint = function(_, wide, tall)
        rect(c.Header, 0, 0, wide, tall)
        caption(heading, f.Name, 16 * s, tall / 2, BW.Config.Palette.White)
    end
    header.OnMousePressed = function(ctrl, key)
        if key ~= MOUSE_LEFT then return end
        local x, y = card:GetPos()
        local mx, my = input.GetCursorPos()
        self.DragX, self.DragY = mx - x, my - y
        ctrl:MouseCapture(true)
    end
    header.OnMouseReleased = function(ctrl, key)
        if key ~= MOUSE_LEFT then return end
        self.DragX, self.DragY = nil, nil
        ctrl:MouseCapture(false)
    end
    local cross = flatButton(card)
    place(cross, s, width - 46, 0, 46, HEADER)
    cross:SetZPos(5)
    cross:SetTooltip(t.Close)
    cross.Paint = function(btn, wide, tall)
        if btn:IsHovered() then rect(c.Danger, 0, 0, wide, tall) end
        icon(close, (wide - 16 * s) / 2, tall / 2, 16 * s)
        return true
    end
    cross.DoClick = function()
        playClick()
        self:Remove()
    end

    profile(self, card)
    local nav = vgui.Create("DScrollPanel", card)
    local top = HEADER + PROFILE + 8
    place(nav, s, 0, top, side, height - top - 8)
    styleScroll(nav, s)
    self.Navigation, self.Buttons, self.Groups = nav, {}, {}
    for i, group in ipairs(self.Order) do
        local btn = navigationButton(self, nav:GetCanvas(), group, side - 16)
        place(btn, s, 6, (i - 1) * 46, side - 16, 42)
        self.Buttons[group] = btn
        for _, id in ipairs(group.IDs) do self.Groups[id] = group end
    end
    nav:InvalidateLayout(true)
    -- Access checks and module reloads can make a previously selected tab unavailable.
    if not previous or not self:Select(previous) then self:Select(self.Order[1].Selected) end
end
--- Derma overrides end here. The remaining methods belong to the registered panel.
---@diagnostic enable: inject-field

--- Opens a menu with a stable category order for this session. Client only. Returns nothing.
---@param sections table<string, BWMenuPageInfo> # Registered pages kept by the owning module.
---@param order BWMenuGroup[] # Nonempty categories with visible tabs in display order.
---@param selection? table # Session state with the last active tab ID. Omit for a fresh selection.
function PANEL:Open(sections, order, selection)
    self.Sections, self.Order = sections, order
    self.Selection = selection or {}
    self:SetPaintBackgroundEnabled(false)
    self:SetAlpha(0)
    self:AlphaTo(255, 0.16)
    self:SetFocusTopLevel(true)
    shell(self)
end

--- Keeps the scene behind the draggable window in screen space. Client only.
---@param w number # Screen width in pixels.
---@param h number # Screen height in pixels.
---@return boolean handled # Always true to suppress Derma's default background.
function PANEL:Paint(w, h)
    backdrop(w, h)
    return true
end

--- Keeps the window on screen when dragged or resized. Client only. Returns nothing.
function PANEL:Think()
    if not IsValid(LocalPlayer()) then
        self:Remove()
        return
    end
    if self.DragX and self.DragY then
        local x, y = input.GetCursorPos()
        self.Card:SetPos(math.Clamp(x - self.DragX, 0, ScrW() - self.Card:GetWide()),
            math.Clamp(y - self.DragY, 0, ScrH() - self.Card:GetTall()))
    end
    if self:GetWide() ~= ScrW() or self:GetTall() ~= ScrH() then shell(self) end
end

vgui.Register("BWMenu", PANEL, "EditablePanel")
