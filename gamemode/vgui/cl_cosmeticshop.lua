---@class BWCosmeticPage : EditablePanel # Shared F4 catalog, personal inventory and local outfit preview.
---@field Balance? integer # Coin balance, absent while the profile loads.
---@field Empty boolean # Whether the current catalog filter returned no items.
---@field PlayerModel string # Model path currently mounted in the wardrobe preview.
---@field Rotation Angle # Current preview orientation, changed by dragging.
---@field Send fun(self: BWCosmeticPage, action: string, id?: string) # Requests a listing or a change to a single item.
---@field Cosmetics BWCosmetics # Active client renderer and catalog validator.
---@field Models BWWorkshopModels # Validates Workshop links and loads selected models locally.
---@field ModelPack? string[] # Verified inventory keys for the current purchase, absent when browsing.
---@field PreviewPath? string # Compatible model loaded for the mannequin, nil to show the current player.
---@field Request? integer # Sequence number while waiting for an answer.
---@field Deadline number # Real time in seconds when the current request expires.
---@field Action? string # Current request type or nil while idle.
---@field Target? string # Item ID for a purchase or outfit change, absent for inventory requests.
---@field Incoming? table<string, string> # Private inventory pages accumulated until the last reply.
---@field Owned? table<string, string> # Owned item IDs mapped to their packed selections for try-on.
---@field OutfitDirty? boolean # Refresh after the engine finishes applying a slot update.
---@field Fit? integer[] # Local transforms, optional RGB and trail percentages, sent only on Save.
---@field ColorEditor? DPanel # RGB picker shown in place of the transform controls.
---@field Tint? Color # Read-only swatch for the item being edited, including its default color.
---@field TransferPopup? Panel # Recipient menu, amount entry or confirmation belonging to this page.
---@field BalanceButton DButton # Opens coin transfers from the current balance in either tab.
---@field Worn table<string, string> # Active layer key for each equipped item ID.
---@field Outfit table<string, string> # Live IDs and preview selections by layer.
local PANEL = {}
---@class BWCosmeticFilter : DButton # Category selector in the cosmetics catalog.
---@field Caption string # Display label for the selected category.

local ui = BW.MenuUI
local caption, place, rect = ui.Caption, ui.Place, ui.Rect
local coin = Material("icon16/coins.png", "smooth")
local reset = Material("icon16/arrow_undo.png", "smooth")
local rotate = Material("icon16/arrow_rotate_clockwise.png", "smooth")
local check = Material("icon16/tick.png", "smooth")
local ascending = Material("icon16/arrow_up.png", "smooth")
local descending = Material("icon16/arrow_down.png", "smooth")
local gradient = Material("vgui/gradient-u")
local mystery = Material("icon16/help.png", "smooth")
local playerIcon = Material("icon16/user_suit.png", "smooth")
local previousModel = Material("icon16/arrow_left.png", "smooth")
local nextModel = Material("icon16/arrow_right.png", "smooth")
local offer = "model:"

local function modelKey(id)
    return id and id:sub(1, #offer) == offer
end

local function itemName(self, id)
    if id == offer then return self.Text.Workshop.Card end
    if not modelKey(id) then return self.Text.Items[id] end
    local name = id:match("/([^/]+)%.mdl$") or id
    return (name:gsub("_", " "):gsub("^%l", string.upper))
end

local function tint(color, alpha, w, h)
    surface.SetMaterial(gradient)
    surface.SetDrawColor(color.r, color.g, color.b, alpha)
    surface.DrawTexturedRect(1, 1, w - 2, h - 2)
end

local function actionLabel(self)
    local t, id = self.Text, self.Selected
    self.Command = nil
    if self.Action == "inspect" then return t.Workshop.Checking end
    if self.Request then return self.Action == "list" and t.Loading or t.Pending end
    if not self.Owned then
        self.Command = "list"
        return t.Retry
    end
    if self.Fit then
        self.Command = "fit"
        return t.Fit.Save
    end
    if not id then
        if self.Inventory and self.Empty then
            self.Command = "browse"
            return t.Browse
        end
        return t.TryOn
    end
    local custom = modelKey(id)
    if custom and id ~= offer then
        if self.Owned[id] and self.Worn[id] then
            self.Command = "modeloff"
            return t.Unequip
        end
        if self.Previewing then return t.Workshop.Preview end
        if not self.PreviewPath then
            self.Command = "preview"
            return t.Workshop.Retry
        end
    end
    local item = self.Cosmetics:GetShopItem(id)
    if not custom and not item then return t.Changed end
    if self.Owned[id] then
        local wearing = self.Worn[id]
        if not wearing and self.Full then return t.Full end
        self.Command = custom and "modelequip" or wearing and "unequip" or "equip"
        return wearing and t.Unequip or t.Equip
    end
    if not self.Balance then return t.Loading end
    local price = custom and BW.Config.Cosmetics.Shop.ModelPrice or item.Price
    if self.Balance < price then
        return string.Interpolate(t.Missing, { coins = self.Cosmetics:FormatCoins(price - self.Balance) })
    end
    if id == offer then
        self.Command = "link"
        return t.Workshop.Link
    end
    self.Command = custom and "modelbuy" or "buy"
    return string.Interpolate(t.Buy, { coins = self.Cosmetics:FormatCoins(price) })
end

local function refreshAction(self)
    local label = actionLabel(self)
    self.LayoutAction(self.Command == "unequip")
    local multiple = self.ModelPack ~= nil and #self.ModelPack > 1
    self.PreviousModel:SetVisible(multiple)
    self.NextModel:SetVisible(multiple)
    self.Label = ui.Fit(label, self.Fonts.ButtonSmall, self.ActionButton:GetWide() - 12 * self.Scale)
    self.ActionButton:SetCursor(self.Command and "hand" or "arrow")
end

local function closeColor(self)
    if not self.ColorEditor then return end
    self.ColorEditor:Remove()
    self.ColorEditor = nil
    self.Editor:SetVisible(true)
end

local function closeEditor(self)
    if not self.Fit then return end
    closeColor(self)
    self.Editor:Remove()
    self.Fit, self.Editor, self.Tint = nil, nil, nil
    self.List:SetVisible(true)
    self.Sort:SetVisible(true)
    for _, filter in pairs(self.Filters) do filter:SetVisible(true) end
end

local function refreshOutfit(self)
    local ply, ent = LocalPlayer(), self.Portrait:GetEntity()
    if not IsValid(ply) then return end
    self.OutfitDirty, self.Full = false, false
    table.Empty(self.Worn)
    table.Empty(self.Outfit)
    local source, path = self.Models:Get(ply)
    if source then self.Worn[self.Models:InventoryKey(source, path)] = "model" end
    for _, layers in pairs(self.Cosmetics.Layers) do
        for _, key in ipairs(layers) do
            local id = self.Cosmetics:GetEquipped(ply, key)
            if id then self.Worn[id], self.Outfit[key] = key, id end
        end
    end
    local selected = self.Selected and self.Cosmetics:GetShopItem(self.Selected)
    if not self.Owned or not self.Worn[self.Selected] then closeEditor(self) end
    if selected and not self.Worn[self.Selected] then
        local key = self.Cosmetics:GetLayer(ply, self.Selected)
        local layers = self.Cosmetics.Layers[selected.Slot]
        self.Full = not key
        -- A full slot can still be tried on. The server never replaces a worn item implicitly.
        self.Outfit[key or layers[#layers]] = self.Owned and self.Owned[self.Selected] or self.Selected
    end
    self.Cosmetics:SetPreview(ent, self.Outfit, self.Selected, self.Fit)
    refreshAction(self)
end

local function clearPreview(self)
    self.ModelPack, self.ModelNumber, self.PreviewPath, self.Previewing = nil, nil, nil, nil
end

local function previewModel(self, id)
    self.Selected, self.PreviewPath, self.Previewing = id, nil, true
    self.ItemName = ui.Fit(itemName(self, id), self.Fonts.Name, self.Portrait:GetWide() - 24 * self.Scale)
    refreshOutfit(self)
    self.Models:Preview(id, function(path, reason)
        if not IsValid(self) or self.Selected ~= id then return end
        self.Previewing, self.PreviewPath = nil, path
        if not path then
            LocalPlayer():Notify(BW.NotifyType.Error, BW.Config.Text.WorkshopModels[reason] or self.Text.Unavailable)
        end
        refreshAction(self)
    end)
end

local function cycleModel(self, step)
    if not self.ModelPack or self.Request then return end
    self.ModelIndex = (self.ModelIndex - 1 + step) % #self.ModelPack + 1
    self.ModelNumber = string.Interpolate(self.Text.Workshop.Number, { index = self.ModelIndex, count = #self.ModelPack })
    previewModel(self, self.ModelPack[self.ModelIndex])
end

local function selectItem(self, id)
    if self.Fit or self.Request and self.Action ~= "list" then return end
    ui.PlayClick()
    if self.Selected == id and id ~= offer then id = nil end
    clearPreview(self)
    self.Selected = id
    self.ItemName = id and ui.Fit(itemName(self, id), self.Fonts.Name, self.Portrait:GetWide() - 24 * self.Scale)
    local item = id and BW.Config.Cosmetics.Items[id]
    self.Rotation.y = item and item.Trail and -31 or item and item.Slot == "back" and 155 or -22
    if modelKey(id) and id ~= offer then return previewModel(self, id) end
    refreshOutfit(self)
end

local function dressModel(self, ply)
    local view = self.Portrait
    self.PlayerModel = self.PreviewPath or ply:GetModel()
    view:SetModel(self.PlayerModel)
    local ent = view:GetEntity()
    if not IsValid(ent) then return end
    if self.PlayerModel == ply:GetModel() then
        ent:SetSkin(ply:GetSkin())
        for i = 0, ply:GetNumBodyGroups() - 1 do ent:SetBodygroup(i, ply:GetBodygroup(i)) end
    end
    ent.GetPlayerColor = function()
        return IsValid(ply) and ply:GetPlayerColor() or vector_origin
    end
    local sequence = ent:LookupSequence("idle_all_01")
    if sequence < 0 then sequence = ent:LookupSequence("idle") end
    if sequence >= 0 then ent:ResetSequence(sequence) end
    self.OutfitDirty = true
end

local function camera(view, rotation)
    local zoom, pan, height = 1, 0, 42
    local drag, startX, startY, yaw, startPan, startHeight
    -- DModelPanel uses a horizontal FOV. Leave room above the head for tall accessories.
    local half = math.max(27, 47 * view:GetWide() / view:GetTall())
    local function frame(y, z)
        pan, height = math.Clamp(y, -64, 64), math.Clamp(z, -40, 125)
        view:SetLookAt(Vector(0, pan, height))
        view:SetCamPos(Vector(110, pan, height))
        view:SetFOV(math.deg(2 * math.atan(half / (110 * zoom))))
    end
    local function resetView()
        zoom, rotation.y = 1, -22
        frame(0, 42)
    end
    resetView()
    view.OnMousePressed = function(panel, key)
        if key ~= MOUSE_LEFT and key ~= MOUSE_RIGHT then return end
        drag, startX, startY = key, gui.MouseX(), gui.MouseY()
        yaw, startPan, startHeight = rotation.y, pan, height
        panel:MouseCapture(true)
    end
    view.OnCursorMoved = function(panel)
        if not drag then return end
        local dx, dy = gui.MouseX() - startX, gui.MouseY() - startY
        if drag == MOUSE_LEFT then
            rotation.y = yaw + dx * 220 / panel:GetWide()
        else
            local units = 2 * half / (zoom * panel:GetWide())
            frame(startPan - dx * units, startHeight + dy * units)
        end
    end
    view.OnMouseReleased = function(panel)
        drag = nil
        panel:MouseCapture(false)
    end
    view.OnMouseWheeled = function(panel, delta)
        local before = zoom
        zoom = math.Clamp(zoom * 1.18 ^ delta, 0.8, 5)
        -- Keep the point under the cursor in place while zooming in on a small accessory.
        local units = 2 * half * (1 / before - 1 / zoom) / panel:GetWide()
        local x, y = panel:CursorPos()
        frame(pan + (x - panel:GetWide() / 2) * units, height - (y - panel:GetTall() / 2) * units)
        return true
    end
    view.LayoutEntity = function(panel, ent)
        ent:SetAngles(rotation)
        if not BW.Graphics or BW.Graphics.Values.Effects > 0 then panel:RunAnimation() end
    end
    return resetView
end

local function fitButton(self, parent, x, y, w, h, label, click)
    local s, f, c = self.Scale, self.Fonts, BW.Config.Colors.Menu
    local btn = ui.Button(parent)
    place(btn, s, x, y, w, h)
    local text = label and ui.Fit(label, f.ButtonSmall, (w - 6) * s)
    btn.Paint = function(button, wide, tall)
        local hover = button:IsHovered() and not self.Request
        draw.RoundedBox(6 * s, 0, 0, wide, tall, hover and c.Hover or c.Control)
        if text then
            caption(text, f.ButtonSmall, wide / 2, tall / 2, hover and c.Active or BW.Config.Palette.White, TEXT_ALIGN_CENTER)
        else
            ui.Icon(reset, wide / 2 - 8 * s, tall / 2, 16 * s)
        end
    end
    btn.DoClick = function()
        if self.Request then return end
        ui.PlayClick()
        click()
    end
    return btn
end

local function fitRow(self, axis, y, w, h, trail)
    local s, f, t, c = self.Scale, self.Fonts, self.Text.Fit, BW.Config.Colors.Menu
    local low, high = self.Cosmetics:FitBounds(axis)
    local default = axis >= 7 and 100 or 0
    local span = math.max(1, high - low)
    local origin = (default - low) / span
    local template = axis == 10 and t.LifetimeValue or axis >= 7 and t.Percent or axis <= 3 and t.Distance or t.Angle
    local row = ui.Panel(self.Editor, s, 14, y, w - 28, h)
    local size = math.min(h - 4, 30)
    local right = w - 28 - size - 6
    local left = trail and 76 or 58
    local more = right - (trail and 116 or 96) - size
    local title = trail and axis == 7 and t.Width or t.Axes[axis]
    local hint = axis == 9 and t.LengthHint or axis == 10 and t.LifetimeHint
    if hint then row:SetTooltip(hint) end
    local label, fraction
    local function update(value)
        if not self.Fit or self.Request then return end
        value = math.Clamp(math.Round(value), low, high)
        local changed = self.Fit[axis] ~= value
        if not changed and label then return end
        label = string.Interpolate(template, {
            value = axis <= 3 and value / 4 or value,
            seconds = axis == 10 and string.format("%.2f", (trail.Lifetime or 0.5) * value / 100) or nil
        })
        fraction = (value - low) / span
        if not changed then return end
        self.Fit[axis] = value
        self.Cosmetics:SetPreview(self.Portrait:GetEntity(), self.Outfit, self.Selected, self.Fit)
    end
    update(self.Fit[axis])
    row.Paint = function(_, wide, tall)
        caption(title, f.Label, 0, tall / 2, c.Muted)
        caption(label, f.Small, right * s, tall / 2, c.Active, TEXT_ALIGN_RIGHT)
    end
    fitButton(self, row, left, (h - size) / 2, size, size, t.Less, function() update(self.Fit[axis] - 1) end)
    fitButton(self, row, more, (h - size) / 2, size, size, t.More, function() update(self.Fit[axis] + 1) end)
    local bar = ui.Button(row)
    place(bar, s, left + size + 4, 0, more - left - size - 8, h)
    if hint then bar:SetTooltip(hint) end
    bar:SetCursor("sizewe")
    local dragging = false
    bar.Paint = function(btn, wide, tall)
        local x = 6 * s + fraction * (wide - 12 * s)
        local center = 6 * s + origin * (wide - 12 * s)
        rect(c.Control, 6 * s, tall / 2 - 2 * s, wide - 12 * s, 4 * s)
        rect(c.Accent, math.min(x, center), tall / 2 - 2 * s, math.abs(x - center), 4 * s)
        draw.RoundedBox(4 * s, x - 5 * s, tall / 2 - 9 * s, 10 * s, 18 * s,
            (dragging or btn:IsHovered()) and BW.Config.Palette.White or c.Active)
    end
    bar.OnCursorMoved = function(btn)
        if not dragging then return end
        local x = btn:CursorPos()
        update(low + (high - low) * (x - 6 * s) / math.max(1, btn:GetWide() - 12 * s))
    end
    bar.OnMousePressed = function(btn, key)
        if key ~= MOUSE_LEFT or self.Request then return end
        dragging = true
        btn:MouseCapture(true)
        btn:OnCursorMoved(btn:CursorPos())
    end
    bar.OnMouseReleased = function(btn)
        dragging = false
        btn:MouseCapture(false)
    end
    local function resetRow() update(default) end
    local undo = fitButton(self, row, right + 6, (h - size) / 2, size, size, nil, resetRow)
    undo:SetTooltip(string.Interpolate(t.ResetParameter, { parameter = title }))
    return resetRow
end

local function swatch(s, x, color)
    draw.RoundedBox(5 * s, x, 11 * s, 24 * s, 24 * s, BW.Config.Colors.Menu.Grip)
    draw.RoundedBox(4 * s, x + 2 * s, 13 * s, 20 * s, 20 * s, color)
end

local function setTint(self, rgb)
    self.Tint = self.Cosmetics:GetTint(self.Selected, rgb)
    if self.Fit[8] == rgb then return end
    self.Fit[8] = rgb
    self.Cosmetics:SetPreview(self.Portrait:GetEntity(), self.Outfit, self.Selected, self.Fit)
end

local function openColor(self, w, h)
    local s, f, t, c = self.Scale, self.Fonts, self.Text.Fit, BW.Config.Colors.Menu
    local panel = ui.Panel(self, s, 16, 66, w, h)
    self.ColorEditor = panel
    self.Editor:SetVisible(false)
    local mixer = vgui.Create("DColorMixer", panel)
    place(mixer, s, 16, 50, w - 32, h - 130)
    mixer:SetPalette(false)
    mixer:SetAlphaBar(false)
    mixer:SetWangs(true)

    local syncing, code
    local function update(rgb, syncPicker)
        setTint(self, rgb)
        local color = self.Tint
        code = string.Interpolate(rgb == nil and t.DefaultHex or t.Hex, {
            hex = string.format("%02X%02X%02X", color.r, color.g, color.b)
        })
        if syncPicker then
            -- The mixer edits its input and fires ValueChanged even on a programmatic reset.
            syncing = true
            mixer:SetColor(Color(color.r, color.g, color.b))
            syncing = false
        end
    end
    mixer.ValueChanged = function(_, color)
        if syncing or self.Request or self.ColorEditor ~= panel then return end
        local r = math.Clamp(math.Round(color.r), 0, 255)
        local g = math.Clamp(math.Round(color.g), 0, 255)
        local b = math.Clamp(math.Round(color.b), 0, 255)
        update(r * 65536 + g * 256 + b, false)
    end
    update(self.Fit[8], true)
    panel.Paint = function(_, wide, tall)
        draw.RoundedBox(9 * s, 0, 0, wide, tall, c.Sidebar)
        caption(t.Color, f.Name, 14 * s, 23 * s, BW.Config.Palette.White)
        caption(code, f.Label, wide - 50 * s, 23 * s, c.Muted, TEXT_ALIGN_RIGHT)
        swatch(s, wide - 38 * s, self.Tint)
        rect(c.RowBorder, 0, tall - 64 * s, wide, 1)
    end
    fitButton(self, panel, 12, h - 52, w / 2 - 16, 40, t.ResetColor, function() update(nil, true) end)
    fitButton(self, panel, w / 2 + 4, h - 52, w / 2 - 16, 40, t.Back, function() closeColor(self) end)
end

local function closeTransfer(self)
    if not IsValid(self.TransferPopup) then return false end
    self.TransferPopup:Remove()
    self.TransferPopup = nil
    return true
end

--- Dismisses a transfer dialog or unsaved edits before Escape closes F4. Client only.
---@return boolean handled # True while a dialog or the fitting controls consume the back action.
function PANEL:OnMenuBack()
    if closeTransfer(self) then return true end
    if not self.Fit then return false end
    if not self.Request then
        if self.ColorEditor then
            closeColor(self)
            return true
        end
        closeEditor(self)
        refreshOutfit(self)
    end
    return true
end

local function openEditor(self)
    local key = self.Worn[self.Selected]
    if not key or self.Fit then return end
    self.Fit = self.Cosmetics:GetFit(key)
    self.Tint = self.Cosmetics:GetTint(self.Selected, self.Fit[8])
    self.List:SetVisible(false)
    self.Sort:SetVisible(false)
    for _, filter in pairs(self.Filters) do filter:SetVisible(false) end
    local s, f, t, c = self.Scale, self.Fonts, self.Text.Fit, BW.Config.Colors.Menu
    local w, h = self.List:GetWide() / s, self:GetTall() / s - 82
    local editor = ui.Panel(self, s, 16, 66, w, h)
    self.Editor = editor
    local item = self.Cosmetics:GetShopItem(self.Selected)
    local trail = item.Trail and item
    local axes = trail and { 1, 2, 3, 7, 9, 10 } or { 1, 2, 3, 7, 4, 5, 6 }
    local split = trail and 3 or 4
    local step = math.min(63, (h - 148) / #axes)
    editor.Paint = function(_, wide, tall)
        draw.RoundedBox(9 * s, 0, 0, wide, tall, c.Sidebar)
        caption(trail and t.TrailPosition or t.Position, f.Name, 14 * s, 23 * s, BW.Config.Palette.White)
        swatch(s, wide - 178 * s, self.Tint)
        caption(trail and t.Trail or t.Rotation, f.Name, 14 * s, (65 + split * step) * s, BW.Config.Palette.White)
        rect(c.RowBorder, 0, tall - 64 * s, wide, 1)
    end
    local rows = {}
    for i, axis in ipairs(axes) do
        local y = (i <= split and 42 or 84) + (i - 1) * step
        rows[i] = fitRow(self, axis, y, w, step, trail)
    end
    fitButton(self, editor, 12, h - 52, w / 2 - 16, 40, t.Reset, function()
        for _, resetRow in ipairs(rows) do resetRow() end
    end)
    fitButton(self, editor, w / 2 + 4, h - 52, w / 2 - 16, 40, t.Cancel, function() self:OnMenuBack() end)
    fitButton(self, editor, w - 144, 7, 94, 32, t.Color, function() openColor(self, w, h) end)
    local undo = fitButton(self, editor, w - 44, 8, 30, 30, nil, function() setTint(self, nil) end)
    undo:SetTooltip(t.ResetColor)
    refreshAction(self)
end

local function requestLink(self)
    if self.Request or self.Command ~= "link" then return end
    closeTransfer(self)
    local t = self.Text.Workshop
    local price = self.Cosmetics:FormatCoins(BW.Config.Cosmetics.Shop.ModelPrice)
    local dialog
    dialog = Derma_StringRequest(t.Link, string.Interpolate(t.Prompt, { coins = price }), "", function(raw)
        if not IsValid(self) or self.TransferPopup ~= dialog or self.Command ~= "link" then return end
        self.TransferPopup = nil
        local id = self.Models:ParseID(raw)
        if not id then
            LocalPlayer():Notify(BW.NotifyType.Error, BW.Config.Text.WorkshopModels.invalid)
            return
        end
        self:Send("inspect", id)
        refreshAction(self)
    end, nil, t.Check, t.Cancel)
    self.TransferPopup = dialog
end

local function confirmModel(self)
    local t, key = self.Text.Workshop, self.Selected
    local id, path = self.Models:ParseKey(key)
    if not id or self.PreviewPath ~= path then return end
    local price = BW.Config.Cosmetics.Shop.ModelPrice
    local prompt = string.Interpolate(t.Confirm, { id = id, path = path, coins = self.Cosmetics:FormatCoins(price) })
    closeTransfer(self)
    local dialog
    dialog = Derma_Query(prompt, t.Title, t.Buy, function()
        if not IsValid(self) or self.TransferPopup ~= dialog or self.Selected ~= key then return end
        self.TransferPopup = nil
        if self.Command ~= "modelbuy" or price ~= BW.Config.Cosmetics.Shop.ModelPrice then return end
        self:Send("modelbuy", key)
        refreshAction(self)
    end, t.Cancel)
    self.TransferPopup = dialog
end

local function fittingRoom(self, x, w, h)
    local s, f, t = self.Scale, self.Fonts, self.Text
    local c, palette = BW.Config.Colors.Menu, BW.Config.Palette
    local room = ui.Panel(self, s, x, 66, w, h)
    local hint = ui.Fit(t.Rotate, f.Detail, (w - 44) * s)
    room.Paint = function(_, wide, tall)
        draw.RoundedBox(9 * s, 0, 0, wide, tall, c.Sidebar)
        tint(c.Accent, 34, wide, tall - 94 * s)
        caption(self.Selected and t.Preview or t.Current, f.Name, 16 * s, 22 * s, palette.White)
        if self.ModelPack and #self.ModelPack > 1 then
            caption(self.ModelNumber, f.Detail, wide - 111 * s, 22 * s, c.Active, TEXT_ALIGN_CENTER)
        end
        ui.Icon(rotate, 16 * s, tall - 113 * s, 16 * s)
        caption(hint, f.Detail, 38 * s, tall - 113 * s, c.Muted)
        rect(c.RowBorder, 0, tall - 94 * s, wide, 1)
        caption(self.ItemName or t.Current, f.Name, wide / 2, tall - 71 * s, palette.White, TEXT_ALIGN_CENTER)
    end

    local view = vgui.Create("DModelPanel", room)
    self.Portrait, self.Rotation = view, Angle(0, -22, 0)
    place(view, s, 0, 42, w, h - 172)
    view:SetCursor("sizeall")
    local resetView = camera(view, self.Rotation)
    view:SetAmbientLight(palette.Gray500)
    view:SetDirectionalLight(BOX_TOP, palette.Gray200)
    view:SetDirectionalLight(BOX_FRONT, palette.Gray100)
    view:SetDirectionalLight(BOX_RIGHT, palette.DarkSky)
    view.PostDrawModel = function(_, ent) self.Cosmetics:DrawPreview(ent) end
    dressModel(self, LocalPlayer())

    local function arrow(left, icon, tooltip, step)
        local btn = ui.Button(room)
        place(btn, s, left, 7, 28, 30)
        btn:SetTooltip(tooltip)
        btn.Paint = function(button, wide, tall)
            if button:IsHovered() then draw.RoundedBox(6 * s, 0, 0, wide, tall, c.Hover) end
            ui.Icon(icon, wide / 2 - 8 * s, tall / 2, 16 * s)
        end
        btn.DoClick = function() cycleModel(self, step) end
        return btn
    end
    self.PreviousModel = arrow(w - 169, previousModel, t.Workshop.Previous, -1)
    self.NextModel = arrow(w - 81, nextModel, t.Workshop.Next, 1)

    local undo = ui.Button(room)
    place(undo, s, w - 43, 7, 34, 30)
    undo:SetTooltip(t.Reset)
    undo.Paint = function(btn, wide, tall)
        if btn:IsHovered() then draw.RoundedBox(6 * s, 0, 0, wide, tall, c.Hover) end
        ui.Icon(reset, wide / 2 - 8 * s, tall / 2, 16 * s)
    end
    undo.DoClick = function()
        resetView()
        selectItem(self, nil)
    end

    local button = ui.Button(room)
    self.ActionButton = button
    local adjust = fitButton(self, room, 12, h - 54, w / 2 - 16, 42, t.Adjust, function() openEditor(self) end)
    self.LayoutAction = function(split)
        adjust:SetVisible(split)
        place(button, s, split and w / 2 + 4 or 12, h - 54, split and w / 2 - 16 or w - 24, 42)
    end
    local transition = ui.Transition()
    button.Paint = function(btn, wide, tall)
        local color = c.Control
        if self.Command then
            local buying = self.Command == "buy" or self.Command == "modelbuy"
            color = buying and c.Gold or c.Accent
            if btn:IsHovered() then color = buying and palette.LightAmber or c.Active end
        end
        draw.RoundedBox(7 * s, 0, 0, wide, tall, transition(color))
        caption(self.Label, f.ButtonSmall, wide / 2, tall / 2, self.Command and c.Header or c.Muted, TEXT_ALIGN_CENTER)
    end
    button.DoClick = function()
        if self.Request or not self.Command then return end
        ui.PlayClick()
        if self.Command == "browse" then self.Window:Select("cosmetics.shop") return end
        if self.Command == "link" then return requestLink(self) end
        if self.Command == "preview" then return previewModel(self, self.Selected) end
        if self.Command == "modelbuy" then return confirmModel(self) end
        self:Send(self.Command, self.Command ~= "list" and self.Selected or nil)
        refreshAction(self)
    end
end

local function canTransfer(self, id)
    return IsValid(self) and not self.Request and not self.Fit and self.Owned and self.Owned[id]
end

local function addSale(self, menu, id)
    local amount = self.Cosmetics:GetSellPrice(LocalPlayer(), id)
    if not amount then return end
    local t = self.Text.Sale
    local values = { item = self.Text.Items[id], coins = self.Cosmetics:FormatCoins(amount) }
    menu:AddOption(string.Interpolate(t.Offer, values), function()
        if not canTransfer(self, id) or self.TransferPopup ~= menu or self.Worn[id] then return end
        local dialog
        dialog = Derma_Query(string.Interpolate(t.Prompt, values), t.Title, t.Confirm, function()
            if not canTransfer(self, id) or self.TransferPopup ~= dialog then return end
            self.TransferPopup = nil
            if self.Worn[id] or self.Cosmetics:GetSellPrice(LocalPlayer(), id) ~= amount then
                BW.Loader.Modules.notify:AddNotification(BW.NotifyType.Error, self.Text.Changed)
                return
            end
            self:Send("sell", id)
            refreshAction(self)
        end, t.Cancel)
        self.TransferPopup = dialog
    end):SetIcon("icon16/coins.png")
end

local function recipientReady(self, ply, uid)
    if not IsValid(self) or not IsValid(LocalPlayer()) then return false end
    if IsValid(ply) and ply:UserID() == uid and not BW.IsHidden(ply) then return true end
    BW.Loader.Modules.notify:AddNotification(BW.NotifyType.Error, self.Text.Gift.Gone)
    return false
end

local function addRecipients(self, menu, onSelect)
    local t = self.Text.Gift
    local me, recipients = LocalPlayer(), {}
    for _, ply in ipairs(player.GetHumans()) do
        if IsValid(ply) and ply ~= me and not BW.IsHidden(ply) then
            recipients[#recipients + 1] = ply
        end
    end
    table.sort(recipients, function(a, b) return a:Nick():lower() < b:Nick():lower() end)
    if #recipients == 0 then menu:AddOption(t.Empty):SetEnabled(false) end
    for _, ply in ipairs(recipients) do
        -- Keep the connection ID shown in the confirmation even if a nickname changes.
        local uid = ply:UserID()
        local label = string.Interpolate(t.Player, { name = ply:Nick(), id = uid })
        menu:AddOption(label, function()
            if recipientReady(self, ply, uid) then onSelect(ply, uid, label) end
        end):SetIcon("icon16/user.png")
    end
end

local function chooseRecipient(self, title, onSelect, saleID)
    closeTransfer(self)
    local menu = DermaMenu()
    self.TransferPopup = menu
    if saleID then addSale(self, menu, saleID) end
    menu:AddOption(title):SetEnabled(false)
    if onSelect then addRecipients(self, menu, onSelect) end
    menu:Open()
end

-- Keep the chosen action fixed even if the player's inventory changes while the dialog is open.
local function giftConfirmation(self, id, price)
    return function(ply, uid, label)
        if not price and (not canTransfer(self, id) or self.Worn[id]) then return end
        local t = self.Text.Gift
        local prompt = string.Interpolate(price and t.BuyPrompt or t.Prompt, {
            item = self.Text.Items[id], player = label, coins = price and self.Cosmetics:FormatCoins(price)
        })
        local dialog
        dialog = Derma_Query(prompt, price and t.BuyTitle or t.Title, price and t.BuySend or t.Send, function()
            if not IsValid(self) or self.TransferPopup ~= dialog or not recipientReady(self, ply, uid) then return end
            self.TransferPopup = nil
            local command = BW.Config.Commands.ConsolePrefix .. "giftitem"
            if price then
                local item = self.Cosmetics:GetShopItem(id)
                if not item or item.Price ~= price then
                    BW.Loader.Modules.notify:AddNotification(BW.NotifyType.Error, self.Text.Changed)
                    return
                end
                if (LocalPlayer():GetCoins() or 0) < price then
                    BW.Loader.Modules.notify:AddNotification(BW.NotifyType.Error, self.Text.Funds)
                    return
                end
                RunConsoleCommand(command, "#" .. uid, id, "buy")
            elseif canTransfer(self, id) and not self.Worn[id] then
                RunConsoleCommand(command, "#" .. uid, id)
            end
        end, t.Cancel)
        self.TransferPopup = dialog
    end
end

local function itemMenu(self, id)
    if self.Request or self.Fit then return end
    local t = self.Text.Gift
    if self.Inventory then
        if not canTransfer(self, id) then return end
        if self.Worn[id] then return chooseRecipient(self, self.Text.RemoveFirst) end
        local title = string.Interpolate(t.Choose, { item = self.Text.Items[id] })
        return chooseRecipient(self, title, giftConfirmation(self, id), id)
    end

    local item = self.Cosmetics:GetShopItem(id)
    if not item or not self.Balance then return end
    local price = item.Price
    local buy = string.Interpolate(t.Buy, { coins = self.Cosmetics:FormatCoins(price) })
    local afford = self.Balance >= price
    if not afford then
        buy = string.Interpolate(self.Text.Missing, { coins = self.Cosmetics:FormatCoins(price - self.Balance) })
    end
    if not canTransfer(self, id) or self.Worn[id] then
        return chooseRecipient(self, buy, afford and giftConfirmation(self, id, price))
    end

    closeTransfer(self)
    local menu = DermaMenu()
    self.TransferPopup = menu
    if afford then
        addRecipients(self, menu:AddSubMenu(buy), giftConfirmation(self, id, price))
    else
        menu:AddOption(buy):SetEnabled(false)
    end
    addRecipients(self, menu:AddSubMenu(t.Own), giftConfirmation(self, id))
    menu:Open()
end

local function card(self, parent, id, x, y, w, h)
    local s, f, t = self.Scale, self.Fonts, self.Text
    local c, palette = BW.Config.Colors.Menu, BW.Config.Palette
    local item = self.Cosmetics:GetShopItem(id)
    local custom, source, path = modelKey(id), self.Models:ParseKey(id)
    local name = itemName(self, id)
    local button = ui.Button(parent)
    place(button, s, x, y, w, h)
    local category
    if custom then
        category = source and string.Interpolate(t.Workshop.Label, { id = source }) or t.Workshop.Source
        button:SetTooltip(source and string.Interpolate(t.Workshop.Details, { id = source, path = path }) or t.Workshop.Hint)
    else
        category = t.Slots[item.Slot]
        button:SetTooltip(string.Interpolate(t.ItemHint, { item = name, id = id }))
        button.DoRightClick = function() itemMenu(self, id) end
    end
    button.DoClick = function()
        selectItem(self, id)
        if id == offer then requestLink(self) end
    end
    local title = ui.Fit(name, f.ButtonSmall, (w - 16) * s)
    local slot = ui.Fit(category or "", f.Detail, (w - 40) * s)
    local giftHint = ui.Fit(t.Gift.BuyHint, f.Detail, (w - 40) * s)
    local inventoryHint = not custom and self.Inventory and self.Cosmetics:GetSellPrice(LocalPlayer(), id) and t.Sale.Hint or t.Gift.Hint
    local amount = custom and BW.Config.Cosmetics.Shop.ModelPrice or item.Price
    local price = ui.Fit(self.Cosmetics:FormatCoins(amount), f.Small, (w - 16) * s)
    local trail = item and item.Trail and self.Cosmetics:GetTrailMaterial(item.Trail)
    local color = custom and c.Gold or trail and palette[item.Color or "White"] or c.Accent
    local transition = ui.Transition()
    local thumbnail = item and item.Model or source and self.Models:IsLoaded(source, path) and path
    if thumbnail then
        -- Use one cached thumbnail, not a live 3D scene on every grid tile.
        local thumb = vgui.Create("SpawnIcon", button)
        local size = math.min(h - 74, w - 24)
        place(thumb, s, (w - size) / 2, 22, size, size)
        thumb:SetModel(thumbnail)
        thumb:SetTooltip(nil)
        thumb:SetMouseInputEnabled(false)
        thumb:SetKeyboardInputEnabled(false)
    end
    button.Paint = function(btn, wide, tall)
        local selected, wearing = self.Selected == id or id == offer and self.ModelPack ~= nil, self.Worn[id]
        local owned = self.Owned and self.Owned[id]
        local edge = selected and c.Accent or (btn:IsHovered() and c.Grip or c.RowBorder)
        local pad = selected and math.max(2, math.Round(2 * s)) or 1
        draw.RoundedBox(8 * s, 0, 0, wide, tall, edge)
        draw.RoundedBox(7 * s, pad, pad, wide - 2 * pad, tall - 2 * pad,
            transition(selected and c.Selected or btn:IsHovered() and c.Hover or c.Row))
        tint(color, selected and 48 or 24, wide, tall - 48 * s)
        local gift = not custom and not self.Inventory and btn:IsHovered()
        caption(gift and giftHint or slot, f.Detail, 10 * s, 14 * s, gift and c.Gold or c.Muted)
        if wearing then ui.Icon(check, wide - 24 * s, 15 * s, 16 * s) end
        if custom and not thumbnail then
            ui.Icon(source and playerIcon or mystery, wide / 2 - 20 * s, tall / 2 - 12 * s, 40 * s)
        elseif trail then
            surface.SetMaterial(trail)
            surface.SetDrawColor(color)
            surface.DrawTexturedRectRotated(wide / 2, tall / 2 - 14 * s, 30 * s, math.min(wide * 0.78, tall * 0.71), 67)
        end
        caption(title, f.ButtonSmall, wide / 2, tall - 36 * s, palette.White, TEXT_ALIGN_CENTER)
        local status = wearing and t.Equipped or owned and (not custom and self.Inventory and btn:IsHovered() and inventoryHint or t.Owned) or price
        caption(status, f.Small, wide / 2, tall - 15 * s, wearing and c.Active or owned and c.Muted or c.Gold, TEXT_ALIGN_CENTER)
    end
end

local function grid(self)
    local ids, cfg = {}, BW.Config.Cosmetics
    local counts = { all = 0, hats = 0, accessories = 0, trails = 0, models = 0 }
    for id in pairs(cfg.Items) do
        local item = self.Cosmetics:GetShopItem(id)
        if item and (not self.Inventory or self.Owned and self.Owned[id]) then
            local key = item.Trail and "trails" or item.Slot == "head" and "hats" or "accessories"
            counts.all, counts[key] = counts.all + 1, counts[key] + 1
            if self.Filter == "all" or self.Filter == key then ids[#ids + 1] = id end
        end
    end
    if BW.Config.WorkshopModels.Enabled then
        local show = self.Filter == "all" or self.Filter == "models"
        if self.Inventory then
            for id in pairs(self.Owned or {}) do
                if modelKey(id) then
                    counts.models = counts.models + 1
                    if show then ids[#ids + 1] = id end
                end
            end
        else
            counts.models = 1
            if show then ids[#ids + 1] = offer end
        end
        counts.all = counts.all + counts.models
    end
    for key, btn in pairs(self.Filters) do
        local label = string.Interpolate(self.Text.Filter, { name = self.Text.Categories[key], count = counts[key] })
        btn.Caption = ui.Fit(label, self.Fonts.Small, btn:GetWide() - 6 * self.Scale)
        btn:SetTooltip(label)
    end
    table.sort(ids, function(a, b)
        -- Keep the reusable link card discoverable even in a large collection.
        if a == offer or b == offer then return b ~= offer end
        local price = modelKey(a) and cfg.Shop.ModelPrice or cfg.Items[a].Price
        local other = modelKey(b) and cfg.Shop.ModelPrice or cfg.Items[b].Price
        if price == other then
            local left, right = itemName(self, a), itemName(self, b)
            if left == right then return a < b end
            return left < right
        end
        if self.Descending then return price > other end
        return price < other
    end)
    local list = self.List
    list:Clear()
    self.Empty = #ids == 0
    local space = list:GetWide() / self.Scale - 12
    local columns = math.max(2, math.floor((space + 10) / 150))
    local w = (space + 10) / columns - 10
    local h = math.Clamp((list:GetTall() / self.Scale - 30) / 4, 150, 184)
    for i, id in ipairs(ids) do
        local x = (i - 1) % columns * (w + 10)
        local y = math.floor((i - 1) / columns) * (h + 10)
        card(self, list:GetCanvas(), id, x, y, w, h)
    end
    list:InvalidateLayout(true)
    list:GetVBar():SetScroll(0)
end

local function filters(self, width)
    local s, f, t, c = self.Scale, self.Fonts, self.Text, BW.Config.Colors.Menu
    local x, space = 16, width - 104
    self.Filters = {}
    local weights = { all = 0.15, hats = 0.17, accessories = 0.28, trails = 0.18, models = 0.22 }
    for _, key in ipairs({ "all", "hats", "accessories", "trails", "models" }) do
        local btn, w = ui.Button(self), space * weights[key]
        self.Filters[key] = btn
        place(btn, s, x, 66, w, 34)
        x = x + w + 5
        local transition = ui.Transition()
        ---@param button BWCosmeticFilter # Filter button with its localized caption.
        btn.Paint = function(button, wide, tall)
            local active = self.Filter == key
            local color = active and c.Selected or button:IsHovered() and c.Hover or c.Row
            draw.RoundedBox(6 * s, 0, 0, wide, tall, transition(color))
            caption(button.Caption, f.Small, wide / 2, tall / 2, active and c.Accent or c.Muted, TEXT_ALIGN_CENTER)
        end
        btn.DoClick = function()
            if self.Filter == key or self.Request then return end
            self.Filter = key
            grid(self)
            selectItem(self, nil)
        end
    end
    local sort = ui.Button(self)
    self.Sort = sort
    place(sort, s, x, 66, 84, 34)
    sort:SetTooltip(t.LowFirst)
    sort.Paint = function(btn, wide, tall)
        draw.RoundedBox(6 * s, 0, 0, wide, tall, btn:IsHovered() and c.Hover or c.Row)
        caption(t.Price, f.Small, 10 * s, tall / 2, c.Gold)
        ui.Icon(self.Descending and descending or ascending, wide - 25 * s, tall / 2, 16 * s)
    end
    sort.DoClick = function()
        ui.PlayClick()
        self.Descending = not self.Descending
        sort:SetTooltip(self.Descending and t.HighFirst or t.LowFirst)
        grid(self)
    end
end

local function requestAmount(self, ply, uid, label, problem)
    local t = self.Text.Transfer
    local balance = LocalPlayer():GetCoins()
    if not balance or balance < 1 then
        BW.Loader.Modules.notify:AddNotification(BW.NotifyType.Error, balance and self.Text.Funds or self.Text.Unavailable)
        return
    end
    local prompt = string.Interpolate(t.Amount, { player = label, balance = self.Cosmetics:FormatCoins(balance) })
    if problem then prompt = string.Interpolate(t.Retry, { error = problem, prompt = prompt }) end

    local function review(raw)
        if not recipientReady(self, ply, uid) then return end
        local digits = raw:match("^%s*(%d+)%s*$")
        local amount = digits and tonumber(digits)
        if not amount or amount < 1 or amount > 9007199254740991 then
            return requestAmount(self, ply, uid, label, self.Text.Amount)
        end
        local current = LocalPlayer():GetCoins() or 0
        if amount > current then return requestAmount(self, ply, uid, label, self.Text.Funds) end
        local question = string.Interpolate(t.Confirm, {
            coins = self.Cosmetics:FormatCoins(amount), player = label,
            balance = self.Cosmetics:FormatCoins(current - amount)
        })
        local dialog
        dialog = Derma_Query(question, t.Title, t.Send, function()
            if not IsValid(self) or self.TransferPopup ~= dialog or not recipientReady(self, ply, uid) then return end
            self.TransferPopup = nil
            -- A payday or another transfer can change the displayed remainder during confirmation.
            if LocalPlayer():GetCoins() ~= current then return review(raw) end
            RunConsoleCommand(BW.Config.Commands.ConsolePrefix .. "givecoins", "#" .. uid, string.format("%.0f", amount))
        end, t.Cancel)
        self.TransferPopup = dialog
    end
    self.TransferPopup = Derma_StringRequest(t.Title, prompt, "", review, nil, t.Next, t.Cancel)
end

local function balanceButton(self)
    local s, c, t = self.Scale, BW.Config.Colors.Menu, self.Text.Transfer
    local button = ui.Button(self)
    self.BalanceButton = button
    button:SetTooltip(t.Title)
    local transition = ui.Transition()
    button.Paint = function(btn, wide, tall)
        draw.RoundedBox(8 * s, 0, 0, wide, tall, transition(btn:IsHovered() and c.Hover or c.Header))
        ui.Icon(coin, 12 * s, tall / 2, 16 * s)
        caption(self.BalanceText, self.Fonts.Label, 36 * s, tall / 2, c.Gold)
    end
    button.DoClick = function()
        if not self.Balance then return end
        ui.PlayClick()
        chooseRecipient(self, t.Choose, function(ply, uid, label) requestAmount(self, ply, uid, label) end)
    end
end

local function updateBalance(self, value)
    self.Balance = value
    self.BalanceText = value and self.Cosmetics:FormatCoins(value) or BW.Config.Text.Notify.Ellipsis
    surface.SetFont(self.Fonts.Label)
    local s = self.Scale
    local width = surface.GetTextSize(self.BalanceText) / s + 52
    place(self.BalanceButton, s, self:GetWide() / s - width - 16, 9, width, 34)
    self.BalanceButton:SetCursor(value and "hand" or "arrow")
    refreshAction(self)
end

--- Opens either tab without discarding the other tab's pending response. Client only. Returns nothing.
---@param window BWMenu # F4 shell supplying the active scale, fonts and navigation.
---@param id string # Shop or inventory section selected by the player.
---@param cosmetics BWCosmetics # Source of active items and per-slot preview rendering.
function PANEL:Activate(window, id, cosmetics)
    closeTransfer(self)
    closeEditor(self)
    clearPreview(self)
    self.Inventory = id == "cosmetics.inventory"
    self.Filter = "all"
    self.Selected, self.ItemName = nil, nil
    if not self.List then
        self.Window, self.Cosmetics = window, cosmetics
        self.Text, self.Scale, self.Fonts = BW.Config.Text.Cosmetics, window.Scale, window.Fonts
        self.Worn, self.Outfit = {}, {}
        local s = self.Scale
        local width, height = self:GetWide() / s, self:GetTall() / s
        local room = math.Clamp(width * 0.34, 278, 410)
        self.List = vgui.Create("DScrollPanel", self)
        place(self.List, s, 16, 112, width - room - 44, height - 128)
        ui.StyleScroll(self.List, s)
        filters(self, width - room - 56)
        fittingRoom(self, width - room - 16, room, height - 82)
        balanceButton(self)
        local ply = LocalPlayer()
        updateBalance(self, ply.GetCoins and ply:GetCoins())
    end
    self.Rotation.y = -22
    grid(self)
    refreshOutfit(self)
end

--- Updates a visible inventory after a private gift notification. Client only. Returns nothing.
---@param selection string # Gift ID with the recipient's own fit, never the sender's settings.
---@param gained boolean # True for the recipient and false for the sender.
function PANEL:OwnershipChanged(selection, gained)
    local id = selection:match("^[^|]+")
    if self.Incoming then self.Incoming[id] = gained and selection or nil end
    if not self.Owned then return end
    self.Owned[id] = gained and selection or nil
    if not gained and self.Selected == id then self.Selected, self.ItemName = nil, nil end
    if self.Inventory then grid(self) end
    refreshOutfit(self)
end

--- Applies the server response once and keeps purchases separate from equipping. Client only. Returns nothing.
---@param ok boolean # True for a successful inventory lookup, purchase or outfit change.
---@param message string # Localized feedback, empty for silent success.
---@param selection? string # Updated inventory entry or the paths of an inspected Workshop pack.
function PANEL:Result(ok, message, selection)
    local action = self.Action
    self.Request, self.Action = nil, nil
    if ok and action == "list" then
        self.Owned = self.Incoming
        if self.Inventory then grid(self) end
    elseif ok and action == "inspect" and selection then
        if self.Selected == offer and not self.Inventory then
            self.ModelPack, self.ModelIndex = {}, 1
            for path in selection:gmatch("[^|]+") do
                self.ModelPack[#self.ModelPack + 1] = self.Models:InventoryKey(self.Target, path)
            end
            if #self.ModelPack > 0 then cycleModel(self, 0) end
        end
    elseif ok and action == "sell" then
        self.Owned[self.Target] = nil
        if self.Selected == self.Target then self.Selected, self.ItemName = nil, nil end
        if self.Inventory then grid(self) end
    elseif ok and selection then
        self.Owned[self.Target] = selection
        if action == "fit" then closeEditor(self) end
        if (action == "buy" or action == "modelbuy") and self.Inventory then grid(self) end
    elseif ok and (action == "unequip" or action == "modeloff") then
        clearPreview(self)
        self.Selected, self.ItemName = nil, nil
    end
    self.Incoming, self.Target = nil, nil
    if action ~= "list" then ui.PlayResult(ok) end
    self.Message = ui.Fit(message, self.Fonts.Small, self.BalanceButton:GetX() - 216 * self.Scale)
    self.MessageColor = ok and BW.Config.Colors.Menu.Active or BW.Config.Colors.Menu.Red
    self.MessageUntil = RealTime() + 4
    refreshOutfit(self)
end

function PANEL:OnRemove()
    closeTransfer(self)
end

function PANEL:Think()
    if not self.List then return end
    if self.Request and RealTime() > self.Deadline then
        -- A lost reply can still mean a committed purchase. Resync before allowing another debit.
        if self.Action ~= "inspect" then self.Owned = nil end
        self:Result(false, self.Text.Timeout)
    end
    local ply = LocalPlayer()
    if not IsValid(ply) then return end
    local balance = ply.GetCoins and ply:GetCoins()
    if balance ~= self.Balance then updateBalance(self, balance) end
    if self.PlayerModel ~= (self.PreviewPath or ply:GetModel()) then dressModel(self, ply) end
    if self.OutfitDirty then refreshOutfit(self) end
end

function PANEL:Paint(w, h)
    if not self.List then return end
    local s, f, t, c = self.Scale, self.Fonts, self.Text, BW.Config.Colors.Menu
    rect(c.Toolbar, 0, 0, w, 52 * s)
    rect(c.RowBorder, 0, 52 * s - 1, w, 1)
    caption(self.Inventory and t.Inventory or t.Catalog, f.Name, 18 * s, 26 * s, BW.Config.Palette.White)
    local left = self.BalanceButton:GetX()
    if self.Message and self.Message ~= "" and RealTime() < self.MessageUntil then
        caption(self.Message, f.Small, left - 14 * s, 26 * s, self.MessageColor, TEXT_ALIGN_RIGHT)
    end
    if self.Empty then
        local label = self.Inventory and self.Filter == "all" and t.Empty or t.NoItems
        if not self.Owned then label = self.Request and t.Loading or t.Unavailable end
        caption(label, f.Body, self.List:GetX() + self.List:GetWide() / 2, h / 2, c.Muted, TEXT_ALIGN_CENTER)
    end
end

vgui.Register("BWCosmeticPage", PANEL, "EditablePanel")
