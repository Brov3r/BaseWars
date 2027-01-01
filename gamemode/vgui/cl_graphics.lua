---@class BWGraphicsButton : DButton # Flat F4 button with a preset, choice or draggable value.
---@field Paint fun(self: BWGraphicsButton, w: number, h: number): boolean # Draw the control at its current pixel size.
---@field DoClick fun(self: BWGraphicsButton) # Apply the selected option immediately.
---@field OnMousePressed fun(self: BWGraphicsButton, code: number) # Begin a drag on a left click.
---@field OnCursorMoved fun(self: BWGraphicsButton, x: number, y: number) # Update a captured slider in local pixels.
---@field OnMouseReleased fun(self: BWGraphicsButton, code: number) # Release mouse capture at the end of a drag.
---@field OnMouseWheeled fun(self: BWGraphicsButton, delta: number): boolean # Consume wheel input on adjustable sliders.

---@class BWGraphicsSettings : Panel # Personal F4 graphics page bound to the current screen scale.
---@field InterfacePage? boolean # True for the 3D label controls, absent on the main graphics page.
local PANEL = {}
local ui = BW.MenuUI
local world = Material("icon16/world.png", "smooth")
local details = Material("icon16/monitor.png", "smooth")
local reset = Material("icon16/arrow_undo.png", "smooth")
local decals = Material("icon16/paintbrush.png", "smooth")
local sounds = Material("icon16/sound_mute.png", "smooth")
local tick = Material("icon16/tick.png", "smooth")
local left = { "Mode", "Distance", "Start", "Shadows" }
local right = { "Cosmetics", "Blur", "Halo", "Effects" }
local visibility = { "NameRange", "InfoRange", "EntityHalo", "Extras", "Density" }
local appearance = { "Outline", "Icons", "Motion", "Rate" }
local tags = Material("icon16/group.png", "smooth")
local textIcon = Material("icon16/textfield.png", "smooth")

local function control(parent)
    local button = ui.Button(parent)
    --- The page supplies the drawing and mouse handlers for this flat menu control.
    ---@cast button BWGraphicsButton
    return button
end

local function action(p, x, y, width, material, label, run)
    local s, f, c = p.Scale, p.Fonts, p.Colors
    local button = control(p)
    ui.Place(button, s, x, y, width, 32)
    local title = ui.Fit(label, f.Small, (width - 40) * s)
    button.Paint = function(btn, w, h)
        ui.Rect(btn:IsHovered() and c.Hover or c.Control, 0, 0, w, h)
        ui.Icon(material, 10 * s, h / 2, 16 * s)
        ui.Caption(title, f.Small, 32 * s, h / 2, BW.Config.Palette.White)
        return true
    end
    button.DoClick = function()
        ui.PlayClick()
        run()
    end
    return button
end

local function preset(p, index, x, width)
    local s, f, c = p.Scale, p.Fonts, p.Colors
    local button = control(p)
    ui.Place(button, s, x, 54, width, p.Tile)
    local title = ui.Fit(p.PageText.Profiles[index], f.Label, (width - 41) * s)
    local hint = ui.Fit(p.PageText.Summaries[index], f.Detail, (width - 24) * s)
    button.Paint = function(btn, w, h)
        local on = p.Settings[p.ProfileKey] == index
        ui.Rect(on and c.Selected or btn:IsHovered() and c.Hover or c.Toolbar, 0, 0, w, h)
        ui.Caption(title, f.Label, 12 * s, h / 2 - 9 * s, on and c.Accent or BW.Config.Palette.White)
        ui.Caption(hint, f.Detail, 12 * s, h / 2 + 11 * s, c.Muted)
        if on then
            ui.Icon(tick, w - 24 * s, h / 2 - 9 * s, 16 * s)
            ui.Rect(c.Accent, 0, h - 2 * s, w, 2 * s)
        end
        return true
    end
    button.DoClick = function()
        ui.PlayClick()
        p.Settings:ApplyProfile(index, p.InterfacePage)
    end
end

local function available(p, key)
    if key == "Mode" then return p.Settings.AllowFog end
    if key == "EntityHalo" then return BW.Config.EntityHalo.Enabled and BW.Config.EntityHalo.MaxDist > 0 end
    if key == "Start" or key == "Distance" then return p.Settings.Values.Mode ~= 0 end
    return true
end

local function choice(p, key, index, x, y, width, height, help)
    local s, f, c = p.Scale, p.Fonts, p.Colors
    local button = control(p)
    local label = ui.Fit(p.Text.Choices[key][index], f.Small, (width - 6) * s)
    ui.Place(button, s, x, y, width, height)
    button:SetTooltip(help)
    button.Paint = function(btn, w, h)
        local enabled, on = available(p, key), p.Settings.Values[key] == index - 1
        local color = on and c.Selected or enabled and btn:IsHovered() and c.Hover or c.Control
        ui.Rect(color, 0, 0, w, h)
        ui.Caption(label, f.Small, w / 2, h / 2, not enabled and c.Muted or on and c.Accent or BW.Config.Palette.White, TEXT_ALIGN_CENTER)
        return true
    end
    button.DoClick = function()
        if not available(p, key) then return end
        ui.PlayClick()
        p.Settings:SetOption(key, index - 1)
    end
end

local function bounds(p, key)
    local cfg = BW.Config.Graphics
    if key == "NameRange" then return 0, math.max(0, BW.Config.NameTag.MaxDist) end
    if key == "InfoRange" then return 0, math.max(0, BW.Config.EntityInfo.MaxDist) end
    if key == "Distance" then return p.Settings.Minimum, cfg.MaxDistance end
    if key == "Start" then return 0, p.Settings.Values.Distance - cfg.FogMargin - 100 end
    return 0, math.max(0, BW.Config.Cosmetics.MaxDist)
end

local function slider(p, key, x, y, width, height, help)
    local s, c = p.Scale, p.Colors
    local button = control(p)
    ui.Place(button, s, x, y, width, height)
    button:SetTooltip(help)
    button:SetCursor("sizewe")
    local dragging = false
    local step = p.InterfacePage and 10 or key == "Cosmetics" and 50 or 100
    local function move(btn, mx)
        local low, high = bounds(p, key)
        local fraction = math.Clamp((mx - 6 * s) / (btn:GetWide() - 12 * s), 0, 1)
        local value = low + math.Round(fraction * (high - low) / step) * step
        if fraction == 1 then value = high end
        p.Settings:SetOption(key, math.Clamp(value, low, high))
    end
    button.OnMousePressed = function(btn, code)
        if code ~= MOUSE_LEFT or not available(p, key) then return end
        dragging = true
        btn:MouseCapture(true)
        move(btn, btn:CursorPos())
    end
    button.OnCursorMoved = function(btn, mx)
        if dragging then move(btn, mx) end
    end
    button.OnMouseReleased = function(btn, code)
        if code ~= MOUSE_LEFT then return end
        dragging = false
        btn:MouseCapture(false)
    end
    button.OnMouseWheeled = function(_, delta)
        if not available(p, key) then return false end
        local low, high = bounds(p, key)
        p.Settings:SetOption(key, math.Clamp(p.Settings.Values[key] + delta * step, low, high))
        return true
    end
    button.Paint = function(btn, w, h)
        local low, high = bounds(p, key)
        local enabled = available(p, key) and high > low
        local fraction = enabled and (p.Settings.Values[key] - low) / (high - low) or 0
        local length = math.Round(fraction * (w - 12 * s))
        local color = (dragging or btn:IsHovered()) and c.Active or c.Accent
        ui.Rect(c.Border, 6 * s, h / 2 - 2 * s, w - 12 * s, 4 * s)
        if enabled then ui.Rect(color, 6 * s, h / 2 - 2 * s, length, 4 * s) end
        ui.Rect(enabled and color or c.Muted, s + length, h / 2 - 7 * s, 10 * s, 14 * s)
        return true
    end
end

local function controls(p, keys, x)
    local cfg, width = BW.Config.Graphics, p.Column - 28
    local rowHeight = p.RowsHeight / #keys
    local height = math.min(37, rowHeight * 0.46)
    for i, key in ipairs(keys) do
        local y = p.Top + 35 + (i - 0.5) * rowHeight + math.min(12, rowHeight * 0.21) - height / 2
        local choices, help = p.Text.Choices[key], p.Text.Help[key]
        if key == "Halo" then help = string.Interpolate(help, { near = cfg.NearHalo }) end
        if key == "EntityHalo" then help = string.Interpolate(help, { range = BW.Config.EntityHalo.MaxDist }) end
        if key == "Shadows" then help = string.Interpolate(help, { medium = cfg.MediumShadows, near = cfg.NearShadows }) end
        if choices then
            local span = (width + 3) / #choices
            for index = 1, #choices do
                choice(p, key, index, x + 14 + (index - 1) * span, y, span - 3, height, help)
            end
        else
            slider(p, key, x + 14, y, width, height, help)
        end
    end
end

--- Creates controls after the menu has chosen a size and font set. Client only. Returns nothing.
---@param window BWMenu # Active F4 window providing the shared theme and scale.
function PANEL:Activate(window)
    if self.Settings then return end
    self.Settings = assert(BW.Graphics)
    self.Scale, self.Fonts = window.Scale, window.Fonts
    self.Colors, self.Text = BW.Config.Colors.Menu, BW.Config.Text.Graphics
    local t, s = self.Text, self.Scale
    self.PageText = self.InterfacePage and t.Interface or t
    self.ProfileKey = self.InterfacePage and "InterfaceProfile" or "Profile"
    local width, height = self:GetWide() / s, self:GetTall() / s
    self.Tile = math.Clamp(height * 0.11, 54, 80)
    self.Column, self.Top = (width - 48) / 2, 66 + self.Tile
    self.RowsHeight = height - self.Top - 100
    self.Readouts, self.Units = {}, {}
    local span = (width - 28) / #self.PageText.Profiles
    for i = 1, #self.PageText.Profiles do preset(self, i, 18 + (i - 1) * span, span - 8) end
    controls(self, self.InterfacePage and visibility or left, 18)
    controls(self, self.InterfacePage and appearance or right, 30 + self.Column)
    action(self, width - 190, 11, 172, reset, t.Reset, function() self.Settings:ApplyProfile(1, self.InterfacePage) end)
    if self.InterfacePage then
        self.ViewNote = ui.Fit(t.Interface.Note, self.Fonts.Small, (width - 220) * s)
        if self.Settings.Profile > 0 then
            action(self, width - 190, height - 48, 172, details, t.Interface.Match, function()
                self.Settings:ApplyProfile(self.Settings.Profile, true)
            end)
        end
        return
    end
    action(self, width - 310, height - 48, 142, decals, t.Decals, function() RunConsoleCommand("r_cleardecals") end)
    local sound = action(self, width - 160, height - 48, 142, sounds, t.Sounds, function() RunConsoleCommand("stopsound") end)
    sound:SetTooltip(t.SoundHint)
end

local function column(p, keys, x, material, label)
    local s, f, c, t = p.Scale, p.Fonts, p.Colors, p.Text
    local width, top = p.Column * s, p.Top * s
    local rowHeight = p.RowsHeight / #keys
    ui.Rect(c.Toolbar, x, top, width, (35 + p.RowsHeight) * s)
    ui.Rect(c.Header, x, top, width, 35 * s)
    ui.Icon(material, x + 14 * s, top + 18 * s, 16 * s)
    ui.Caption(label, f.ButtonSmall, x + 38 * s, top + 18 * s, c.Accent)
    for i, key in ipairs(keys) do
        local y = top + (35 + (i - 1) * rowHeight) * s
        local cy = y + (rowHeight / 2 - math.min(37, rowHeight * 0.46) / 2 - 2) * s
        if i > 1 then ui.Rect(c.RowBorder, x + 14 * s, y, width - 28 * s, 1) end
        local enabled = available(p, key)
        ui.Caption(t.Fields[key], f.Small, x + 14 * s, cy, enabled and BW.Config.Palette.White or c.Muted)
        if not t.Choices[key] and enabled then
            local value = p.Settings.Values[key]
            if p.Readouts[key] ~= value then
                p.Readouts[key] = value
                p.Units[key] = key ~= "Start" and value == 0 and t.Off
                    or string.Interpolate(t.Units, { value = value })
            end
            ui.Caption(p.Units[key], f.Small, x + width - 14 * s, cy, c.Accent, TEXT_ALIGN_RIGHT)
        end
    end
end

function PANEL:Paint(w, h)
    if not self.Settings then return end
    local s, f, c, t = self.Scale, self.Fonts, self.Colors, self.Text
    local values = self.Settings.Values
    ui.Caption(self.PageText.Title, f.Title, 18 * s, 27 * s, BW.Config.Palette.White)
    ui.Caption(self.PageText.Profiles[self.Settings[self.ProfileKey]] or t.Custom, f.Small, 198 * s, 27 * s, c.Accent)
    ui.Caption(t.Local, f.Detail, w - 206 * s, 27 * s, c.Muted, TEXT_ALIGN_RIGHT)
    if self.InterfacePage then
        column(self, visibility, 18 * s, tags, t.Interface.Range)
        column(self, appearance, (30 + self.Column) * s, textIcon, t.Interface.Details)
    else
        column(self, left, 18 * s, world, t.World)
        column(self, right, (30 + self.Column) * s, details, t.Details)
    end
    if not self.InterfacePage and (self.LastMode ~= values.Mode or self.LastDistance ~= values.Distance) then
        self.LastMode, self.LastDistance = values.Mode, values.Distance
        local note = self.Settings.AllowFog and t.MapView or t.Locked
        if values.Mode ~= 0 then
            note = string.Interpolate(values.Mode == 1 and t.FogOnly or t.Limited, {
                finish = values.Distance - BW.Config.Graphics.FogMargin, distance = values.Distance
            })
        end
        self.ViewNote = ui.Fit(note, f.Small, w - 340 * s)
    end
    ui.Caption(self.ViewNote, f.Small, 18 * s, h - 41 * s, BW.Config.Palette.White)
    ui.Caption(t.Drag, f.Detail, 18 * s, h - 22 * s, c.Muted)
end

vgui.Register("BWGraphicsSettings", PANEL, "Panel")
vgui.Register("BWInterfaceSettings", { InterfacePage = true }, "BWGraphicsSettings")
