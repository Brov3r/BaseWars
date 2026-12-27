---@class BWMenuPage : Panel # Content area supplied by a registered menu section.
---@field OnMenuBack? fun(self: BWMenuPage): boolean # Consume Escape when a nested dialog was dismissed.
---@field CanSwitchSection? fun(self: BWMenuPage): boolean # Block navigation while a page is busy. Omit for unrestricted navigation.

---@class BWMenu : EditablePanel # Common client window with an ordered sidebar and one active page.
---@field Sections table<string, BWMenuSection> # Registered entries owned by the active menu module.
---@field Order string[] # Visible section IDs sorted when the window opens.
---@field Active? string # Current selection, absent before the first page opens.
---@field Page? BWMenuPage # Mounted content panel or nil while rebuilding the window.
---@field Card DPanel # Draggable fixed-size window containing both columns.
---@field Scale number # Selected scale for layout coordinates and fonts.
---@field Fonts table # Shared menu font names for the current scale.
---@field TeamName string # Cached display name of the player's native team.
---@field TeamLabel string # Team label fitted to the sidebar width.
---@field DragX? number # Horizontal cursor offset while dragging the title.
---@field DragY? number # Vertical cursor offset while dragging the title.
local PANEL = {}
local WIDTH, HEIGHT, SIDEBAR = 970, 540, 214
local close = Material("icon16/cross.png", "smooth")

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
    local r, g, b
    -- Reuse a single intermediate color even when the pointer rapidly crosses a control.
    local base = BW.Config.Colors.Menu.Background
    local mixed = Color(base.r, base.g, base.b)
    return function(nextColor)
        if not current then
            current, target = nextColor, nextColor
        elseif target ~= nextColor then
            target, started = nextColor, RealTime()
            r, g, b = current.r, current.g, current.b
        end
        if not started then return target end
        local fraction = (RealTime() - started) / 0.12
        if fraction >= 1 then
            current, started = target, nil
        else
            mixed.r = math.Round(Lerp(fraction, r, target.r))
            mixed.g = math.Round(Lerp(fraction, g, target.g))
            mixed.b = math.Round(Lerp(fraction, b, target.b))
            current = mixed
        end
        return current
    end
end

local function styles(w, h)
    local list = BW.Loader.Fonts.Menu
    -- Use one size for all pages. Shrink only when the screen cannot fit the window.
    local scale = math.min((w - 24) / WIDTH, (h - 24) / HEIGHT)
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

--- Selects a visible page. Matching panel classes can share local state between tabs. Client only.
---@param id string # Registered sidebar ID to activate.
---@return boolean selected # False for unavailable sections or navigation blocked by the current page.
function PANEL:Select(id)
    local section = self.Sections[id]
    if not section or (section.Enabled and not section.Enabled()) then return false end
    if self.Active == id then return true end
    local page = self.Page
    if page and IsValid(page) and page.CanSwitchSection and not page:CanSwitchSection() then return false end
    local previous = self.Active and self.Sections[self.Active]
    self:RequestFocus()
    if not page or not IsValid(page) or not previous or previous.Panel ~= section.Panel then
        if page and IsValid(page) then page:Remove() end
        local content = vgui.Create(section.Panel, self.Card)
        --- Registered sections may implement the optional navigation callbacks.
        ---@cast content BWMenuPage
        place(content, self.Scale, SIDEBAR, 0, WIDTH - SIDEBAR, HEIGHT)
        page = content
        self.Page = content
    end
    self.Active = id
    if previous then
        page:Stop()
        page:SetAlpha(0)
        page:AlphaTo(255, 0.14)
    end
    if section.Open then section.Open(page, self, id) end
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
    place(view, s, x, y, w, h)
    view:SetPaintBackground(false)
    return view
end

-- Registered sections use these same drawing and scaling helpers without reimplementing the shell.
BW.MenuUI = {
    Icon = icon, Caption = caption, Fit = fit, Place = place, Avatar = avatar, Panel = panel,
    Button = flatButton, Transition = transition,
    PlayClick = playClick, PlayResult = playResult
}

local function shell(self)
    if IsValid(self.Card) then self.Card:Remove() end
    local previous = self.Active
    self.Active, self.Page = nil, nil
    self:SetSize(ScrW(), ScrH())
    self.Fonts = styles(ScrW(), ScrH())
    local t, s, f, c = BW.Config.Text.Menu, self.Fonts.Scale, self.Fonts, BW.Config.Colors.Menu
    self.Scale = s
    self.DragX, self.DragY = nil, nil
    local card = panel(self, s, 0, 0, WIDTH, HEIGHT)
    card:Center()
    self.Card = card
    local ply = LocalPlayer()
    local name = fit(ply:Nick(), f.Body, 119 * s)
    self.TeamName = team.GetName(ply:Team()) or ""
    self.TeamLabel = fit(self.TeamName, f.Detail, 123 * s)
    avatar(card, ply, s, 20, HEIGHT - 62, 44)
    card.Paint = function(_, w, h)
        draw.RoundedBox(12 * s, 0, 0, w, h, c.Background)
        draw.RoundedBoxEx(12 * s, 0, 0, SIDEBAR * s, h, c.Sidebar, true, false, true, false)
        surface.SetDrawColor(c.RowBorder)
        surface.DrawRect(18 * s, h - 81 * s, 178 * s, 1)
        caption(name, f.Body, 74 * s, h - 52 * s, BW.Config.Palette.White)
        caption(self.TeamLabel, f.Detail, 74 * s, h - 30 * s, c.Muted)
    end
    local header = panel(card, s, 0, 0, SIDEBAR, 72)
    header:SetCursor("sizeall")
    header.Paint = function()
        caption(t.Heading, f.Title, 20 * s, 33 * s, BW.Config.Palette.White)
        draw.RoundedBox(1, 21 * s, 54 * s, 35 * s, 2 * s, c.Accent)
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
    local crossFill = transition()
    place(cross, s, 916, 18, 36, 36)
    cross:SetZPos(5)
    cross:SetTooltip(t.Close)
    cross.Paint = function(btn, w, h)
        local fill = crossFill(btn:IsHovered() and c.Hover or c.Background)
        if fill ~= c.Background then draw.RoundedBox(6 * s, 0, 0, w, h, fill) end
        icon(close, (w - 16 * s) / 2, h / 2, 16 * s)
        return true
    end
    cross.DoClick = function()
        playClick()
        self:Remove()
    end

    local nav = vgui.Create("DScrollPanel", card)
    place(nav, s, 0, 78, SIDEBAR, HEIGHT - 168)
    local bar = nav:GetVBar()
    bar:SetWide(math.Round(6 * s))
    bar:SetHideButtons(true)
    local function tab(id, y)
        local section = self.Sections[id]
        local btn = flatButton(nav:GetCanvas())
        place(btn, s, 12, y, 190, 48)
        local background, foreground = transition(), transition()
        local label = fit(section.Label, f.Label, 140 * s)
        if label ~= section.Label then btn:SetTooltip(section.Label) end
        btn.Paint = function(ctrl, w, h)
            local active = id == self.Active
            local fill = background(active and c.Selected or (ctrl:IsHovered() and c.Hover or c.Sidebar))
            if fill ~= c.Sidebar then draw.RoundedBox(7 * s, 0, 0, w, h, fill) end
            icon(section.Icon, 14 * s, h / 2, 16 * s)
            caption(label, f.Label, 43 * s, h / 2, foreground(active and c.Accent or BW.Config.Palette.White))
            return true
        end
        btn.DoClick = function()
            if self.Active ~= id and self:Select(id) then playClick() end
        end
    end
    local first = self.Sections[self.Order[1]].Category
    local headings = false
    for _, id in ipairs(self.Order) do
        if self.Sections[id].Category ~= first then headings = true break end
    end
    local previousCategory, y = nil, 4
    for _, id in ipairs(self.Order) do
        local category = self.Sections[id].Category
        if headings and category and category ~= previousCategory then
            local heading = panel(nav:GetCanvas(), s, 20, y, 174, 28)
            local title = fit(category, f.Detail, 174 * s)
            heading.Paint = function(_, _, h) caption(title, f.Detail, 0, h / 2, c.Muted) end
            y = y + 28
        end
        tab(id, y)
        previousCategory, y = category, y + 56
    end
    self:Select(previous or self.Order[1])
end
--- Derma overrides end here. The remaining methods belong to the registered panel.
---@diagnostic enable: inject-field

--- Opens a menu with a stable section order for this session. Client only. Returns nothing.
---@param sections table<string, BWMenuSection> # Registered pages kept by the owning module.
---@param order string[] # Visible IDs, starting with the default selection.
function PANEL:Open(sections, order)
    self.Sections, self.Order = sections, order
    self:SetPaintBackgroundEnabled(false)
    self:SetAlpha(0)
    self:AlphaTo(255, 0.16)
    self:SetFocusTopLevel(true)
    shell(self)
end

--- Keeps the window on screen and the sidebar up to date. Client only. Returns nothing.
function PANEL:Think()
    local ply = LocalPlayer()
    if not IsValid(ply) then
        self:Remove()
        return
    end
    if self.DragX and self.DragY then
        local x, y = input.GetCursorPos()
        self.Card:SetPos(math.Clamp(x - self.DragX, 0, ScrW() - self.Card:GetWide()),
            math.Clamp(y - self.DragY, 0, ScrH() - self.Card:GetTall()))
    end
    if self:GetWide() ~= ScrW() or self:GetTall() ~= ScrH() then shell(self) end
    local name = team.GetName(ply:Team()) or ""
    if name ~= self.TeamName then
        self.TeamName = name
        self.TeamLabel = fit(name, self.Fonts.Detail, 123 * self.Scale)
    end
end

vgui.Register("BWMenu", PANEL, "EditablePanel")
