---@class BWChatSlider : DSlider # Native horizontal slider with a custom-painted handle.
---@field Knob DButton # Handle created by Derma to capture mouse drags.

---@class BWChatSettingsDialog : EditablePanel # Popup editing a private draft until Apply is pressed.
---@field Owner BWChatBox # Chat window to refocus on cancellation.
local PANEL = {}
local ui, round = BW.MenuUI, math.Round
local tick = Material("icon16/tick.png", "smooth")
local close = Material("icon16/cross.png", "smooth")
local gear = Material("icon16/cog.png", "smooth")
local WIDTH, ROW = 388, 32

--- Derma controls support per-instance painting and input callbacks.
---@diagnostic disable: inject-field
local function control(card, style, x, y, width, label, action, primary)
    local btn = ui.Button(card)
    local s = style.Scale
    ui.Place(btn, s, x, y, width, ROW)
    btn.Paint = function(button, w, h)
        local c = BW.Config.Colors
        local hover = button:IsHovered()
        if not label then
            if hover then draw.RoundedBox(round(5 * s), 0, 0, w, h, c.ChatBox.Hover) end
            ui.Icon(close, (w - 16 * s) / 2, h / 2, 16 * s)
            return true
        end
        local fill = hover and c.ChatBox.Hover or c.ChatBox.Input
        if primary then fill = hover and BW.Config.Palette.LightSky or c.Accent end
        draw.RoundedBox(round(5 * s), 0, 0, w, h, fill)
        ui.Caption(label, style.Detail, w / 2, h / 2, primary and c.Background or c.Text, TEXT_ALIGN_CENTER)
        return true
    end
    btn.DoClick = action
end

local function checkbox(card, style, values, key, x, y)
    local s, width = style.Scale, (WIDTH - 28) / 2
    local btn = ui.Button(card)
    ui.Place(btn, s, x, y, width, ROW)
    local label = ui.Fit(BW.Config.Text.ChatBox.Settings[key], style.Detail, (width - 34) * s)
    local size, edge = round(18 * s), math.max(1, round(s))
    btn.Paint = function(button, w, h)
        local c, on = BW.Config.Colors, values[key] == 1
        local left, top = round(4 * s), round((h - size) / 2)
        if button:IsHovered() then draw.RoundedBox(round(5 * s), 0, 0, w, h, c.ChatBox.Hover) end
        draw.RoundedBox(round(4 * s), left, top, size, size, on and c.Accent or c.TextDisabled)
        draw.RoundedBox(round(3 * s), left + edge, top + edge, size - 2 * edge, size - 2 * edge, c.ChatBox.Input)
        if on then ui.Icon(tick, left + edge, h / 2, size - 2 * edge) end
        ui.Caption(label, style.Detail, 30 * s, h / 2, c.Text)
        return true
    end
    btn.DoClick = function() values[key] = 1 - values[key] end
end

local function sliderRow(card, style, values, field, limits, y)
    local s, text, key = style.Scale, BW.Config.Text.ChatBox.Settings, field.key
    local row = vgui.Create("DPanel", card)
    ui.Place(row, s, 12, y, WIDTH - 24, ROW)
    local slider = vgui.Create("DSlider", row)
    --- Derma creates the handle before returning the slider.
    ---@cast slider BWChatSlider
    slider:SetPos(round(150 * s), 0)
    slider:SetSize(round((WIDTH - 250) * s), row:GetTall())
    slider:SetTrapInside(true)
    local knob = round(14 * s)
    slider.Knob:SetSize(knob, knob)
    local label = ui.Fit(text[key], style.Detail, 144 * s)
    local range = math.max(1, limits.max - limits.min)
    local display
    local function change(value)
        value = math.Clamp(value, limits.min, limits.max)
        values[key] = value
        display = field.unit and string.Interpolate(text[field.unit], { value = value }) or tostring(value)
        return (value - limits.min) / range
    end
    slider.TranslateValues = function(_, x, vertical)
        return change(limits.min + round(x * range / field.step) * field.step), vertical
    end
    -- The wheel can reach individual pixels even when the range is wider than the track.
    local function wheel(_, delta)
        slider:SetSlideX(change(values[key] + delta * field.step))
        return true
    end
    row.OnMouseWheeled, slider.OnMouseWheeled, slider.Knob.OnMouseWheeled = wheel, wheel, wheel
    row.Paint = function(_, w, h)
        local c = BW.Config.Colors
        ui.Caption(label, style.Detail, 0, h / 2, c.Text)
        draw.RoundedBox(round(5 * s), w - round(68 * s), round(3 * s), round(68 * s), h - round(6 * s), c.ChatBox.Input)
        ui.Caption(display, style.Detail, w - 34 * s, h / 2, c.Text, TEXT_ALIGN_CENTER)
        return true
    end
    ---@param bar DSlider # Slider holding the normalized volume.
    slider.Paint = function(bar, w, h)
        local c = BW.Config.Colors
        local thickness = round(4 * s)
        local top, left = round((h - thickness) / 2), round(knob / 2)
        surface.SetDrawColor(c.TextDisabled)
        surface.DrawRect(left, top, w - knob, thickness)
        surface.SetDrawColor(c.Accent)
        surface.DrawRect(left, top, round((w - knob) * bar:GetSlideX()), thickness)
        return true
    end
    slider.Knob.Paint = function(button, w, h)
        local c = BW.Config.Colors
        local active = button:IsHovered() or slider:GetDragging()
        draw.RoundedBox(round(4 * s), 0, 0, w, h, active and c.Accent or c.Text)
        return true
    end
    local function refresh() slider:SetSlideX(change(values[key])) end
    refresh()
    return refresh
end

--- Places settings beside the chat, or in the center on narrow screens. Client only. Returns nothing.
---@param owner BWChatBox # Open chat containing the draft and channel to preserve.
---@param settings BWChatSettings # Active local preference store.
---@param apply function # Rebuilds the chat after saving the draft settings.
function PANEL:Setup(owner, settings, apply)
    self.Owner = owner
    self:SetSize(ScrW(), ScrH())
    local style, text = owner.Style, BW.Config.Text.ChatBox.Settings
    local s = style.Scale
    local card = vgui.Create("DPanel", self)
    local values, refresh = {}, {}
    local y = 38
    for _, field in ipairs(settings.Fields) do
        values[field.key] = owner.Options[field.key]
        if field.step then
            refresh[#refresh + 1] = sliderRow(card, style, values, field, owner.Limits[field.key] or field, y)
            y = y + ROW
        end
    end
    local divider = round((y + 6) * s)
    y = y + 13
    local checks = 0
    for _, field in ipairs(settings.Fields) do
        if not field.step then
            local x = 12 + checks % 2 * (WIDTH - 20) / 2
            checkbox(card, style, values, field.key, x, y + math.floor(checks / 2) * ROW)
            checks = checks + 1
        end
    end
    local height = y + math.ceil(checks / 2) * ROW + 56
    local w, h = round(WIDTH * s), round(height * s)
    local x = owner:GetX() + owner:GetWide() + round(10 * s)
    local background = owner.Background
    -- Keep controls legible over the message history or a nearly transparent chat.
    if x + w > ScrW() or background.a < 160 then background = BW.Config.Colors.ChatBox.Panel end
    if x + w > ScrW() then x = (ScrW() - w) / 2 end
    card:SetSize(w, h)
    card:SetPos(round(x), math.Clamp(owner:GetY() + owner:GetTall() - h, 0, ScrH() - h))
    card.Paint = function(_, wide, tall)
        local c = BW.Config.Colors
        draw.RoundedBox(round(8 * s), 0, 0, wide, tall, background)
        ui.Icon(gear, 12 * s, 18 * s, 16 * s)
        ui.Caption(text.Title, style.Heading, 36 * s, 18 * s, c.Accent)
        surface.SetDrawColor(c.ChatBox.Hover)
        surface.DrawRect(round(12 * s), divider, wide - round(24 * s), math.max(1, round(s)))
        return true
    end
    control(card, style, WIDTH - 36, 2, 32, nil, function() self:Dismiss() end)
    local resetPosition = false
    control(card, style, 12, height - 44, 100, text.Reset, function()
        resetPosition = true
        for key in pairs(values) do values[key] = owner.Defaults[key] end
        for _, update in ipairs(refresh) do update() end
    end)
    control(card, style, WIDTH - 132, height - 44, 120, text.Apply, function()
        if not IsValid(owner) then return end
        settings:Save(values, owner.Defaults)
        if resetPosition then settings:SavePosition() end
        self:Dismiss()
        apply()
    end, true)
    self:MakePopup()
end
---@diagnostic enable: inject-field

--- Cancels unapplied changes and returns keyboard input to the draft. Client only. Returns nothing.
function PANEL:Dismiss()
    local owner = self.Owner
    self:Remove()
    if not IsValid(owner) then return end
    owner.Dialog = nil
    owner.Entry:RequestFocus()
end

--- Dismisses the popup when clicking outside the card. Client only. Returns nothing.
function PANEL:OnMousePressed()
    self:Dismiss()
end

vgui.Register("BWChatSettingsDialog", PANEL, "EditablePanel")
