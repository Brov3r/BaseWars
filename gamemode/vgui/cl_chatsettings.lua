---@class BWChatSettingsDialog : EditablePanel # Popup editing a private draft until Apply is pressed.
---@field Owner BWChatBox # Chat window to refocus on cancellation.
local PANEL = {}
local ui = BW.MenuUI
local minus = Material("icon16/delete.png", "smooth")
local plus = Material("icon16/add.png", "smooth")
local close = Material("icon16/cross.png", "smooth")
local gear = Material("icon16/cog.png", "smooth")

--- Derma controls support per-instance painting and input callbacks.
---@diagnostic disable: inject-field
local function control(card, style, x, y, width, image, label, action)
    local btn = ui.Button(card)
    local scale = style.Scale
    ui.Place(btn, scale, x, y, width, 28)
    btn.Paint = function(button, w, h)
        local c = BW.Config.Colors
        draw.RoundedBox(4 * scale, 0, 0, w, h, button:IsHovered() and c.SurfaceHover or c.ChatBox.Input)
        if image then
            ui.Icon(image, (w - 16 * scale) / 2, h / 2, 16 * scale)
        else
            ui.Caption(label, style.Detail, w / 2, h / 2, c.Text, TEXT_ALIGN_CENTER)
        end
        return true
    end
    btn.DoClick = action
end

local function setting(card, style, settings, values, field, y)
    local s, text, key = style.Scale, BW.Config.Text.ChatBox.Settings, field.key
    local row = ui.Button(card)
    ui.Place(row, s, 12, y, 336, 30)
    local label = ui.Fit(text[key], style.Detail, 192 * s)
    local display
    local function change(direction)
        if not field.step then
            values[key] = 1 - values[key]
            return
        end
        if direction ~= 0 then
            values[key] = math.Clamp(values[key] + direction * field.step, field.min, field.max)
        end
        local value = values[key]
        if key == "Font" then value = settings:Fonts(value, style).Size end
        display = field.unit and string.Interpolate(text[field.unit], { value = value }) or tostring(value)
    end
    row.Paint = function(btn, w, h)
        local c = BW.Config.Colors
        ui.Caption(label, style.Detail, 4 * s, h / 2, btn:IsHovered() and c.Text or c.Menu.Muted)
        if field.step then
            ui.Caption(display, style.Detail, w - 66 * s, h / 2, c.Text, TEXT_ALIGN_CENTER)
        else
            local on = values[key] == 1
            draw.RoundedBox(10 * s, w - 42 * s, 5 * s, 42 * s, 20 * s, on and c.Menu.Accent or c.Menu.Control)
            draw.RoundedBox(7 * s, w - (on and 17 or 39) * s, 8 * s, 14 * s, 14 * s, c.Text)
        end
        return true
    end
    if not field.step then
        row.DoClick = function() change(1) end
        return
    end
    change(0)
    row:SetMouseInputEnabled(false)
    control(card, style, 216, y + 1, 28, minus, nil, function() change(-1) end)
    control(card, style, 320, y + 1, 28, plus, nil, function() change(1) end)
    return function() change(0) end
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
    local height = 98 + 34 * #settings.Fields
    local w, h = math.Round(360 * s), math.Round(height * s)
    local x = owner:GetX() + owner:GetWide() + math.Round(10 * s)
    if x + w > ScrW() then x = (ScrW() - w) / 2 end
    card:SetSize(w, h)
    card:SetPos(math.Round(x), math.Clamp(owner:GetY() + owner:GetTall() - h, 0, ScrH() - h))
    card.Paint = function(_, wide, tall)
        local c = BW.Config.Colors
        draw.RoundedBox(8 * s, 0, 0, wide, tall, c.Surface)
        ui.Icon(gear, 16 * s, 22 * s, 16 * s)
        ui.Caption(text.Title, style.Name, 42 * s, 22 * s, c.Text)
        return true
    end
    local values, refresh = settings:Read(), {}
    for i, field in ipairs(settings.Fields) do
        refresh[#refresh + 1] = setting(card, style, settings, values, field, 44 + (i - 1) * 34)
    end
    control(card, style, 320, 8, 28, close, nil, function() self:Dismiss() end)
    control(card, style, 12, height - 40, 100, nil, text.Reset, function()
        for key, value in pairs(settings:Read(true)) do values[key] = value end
        for _, update in ipairs(refresh) do update() end
    end)
    control(card, style, 228, height - 40, 120, nil, text.Apply, function()
        if not IsValid(owner) then return end
        settings:Save(values)
        self:Dismiss()
        apply()
    end)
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
