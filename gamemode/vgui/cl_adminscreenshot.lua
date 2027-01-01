---@class BWAdminScreenshotViewer : EditablePanel # Staff-only viewer for a completed screenshot request.
local PANEL = {}
local camera = Material("icon16/camera.png", "smooth")
local plus = Material("icon16/zoom_in.png", "smooth")
local minus = Material("icon16/zoom_out.png", "smooth")
local cross = Material("icon16/cross.png", "smooth")

local function toolbar(parent, x, y, size, icon, title, action)
    local ui, c = BW.MenuUI, BW.Config.Colors.Menu
    local button = ui.Button(parent)
    button:SetPos(x, y)
    button:SetSize(size, size)
    button:SetTooltip(title)
    button.Paint = function(btn, w, h)
        ui.Rect(btn:IsHovered() and c.Hover or c.Control, 0, 0, w, h)
        if icon then
            local edge = math.min(w - 6, math.Round(w * 0.5))
            ui.Icon(icon, (w - edge) / 2, h / 2, edge)
        else
            ui.Caption(title, parent.Fonts.Small, w / 2, h / 2, c.Accent, TEXT_ALIGN_CENTER)
        end
        return true
    end
    button.DoClick = function()
        ui.PlayClick()
        action()
    end
end

--- Shows one in-memory game view. Only encoded image bytes enter the local HTML image element. Client only.
---@param job table # Validated JPEG and server-supplied identity, dimensions and timestamp.
--- Returns nothing.
function PANEL:Display(job)
    local ui, c, t = BW.MenuUI, BW.Config.Colors.Menu, BW.Config.Text.Admin.Screenshot
    local w, h = math.floor(ScrW() * 0.9), math.floor(ScrH() * 0.9)
    local fonts = BW.Loader.Fonts.Menu
    local f = fonts[1]
    for _, style in ipairs(fonts) do
        if style.Scale <= math.min(w / 730, h / 420, math.max(1, ScrH() / 1080)) then f = style end
    end
    self.Fonts = f
    self:SetSize(w, h)
    self:Center()
    local s, pad = f.Scale, math.Round(14 * f.Scale)
    local header, footer = math.Round(66 * s), math.Round(36 * s)
    local size, gap = math.Round(34 * s), math.Round(6 * s)
    local right, y = w - pad - size, math.floor((header - size) / 2)
    local left = right - 3 * (size + gap) - pad
    local width, height = job.width, job.height
    local title = ui.Fit(string.Interpolate(t.Title, { player = job.name }), f.Name, left - pad * 4)
    local details = ui.Fit(string.Interpolate(t.Details, {
        steam = job.steam, time = os.date(t.Date, job.stamp), width = width, height = height
    }), f.Small, left - pad * 4)
    local area = ui.Panel(self, 1, 1, header, w - 2, h - header - footer)
    local vw, vh = area:GetWide(), area:GetTall()
    local browser = vgui.Create("DHTML", area)
    browser:SetSize(vw, vh)
    browser:SetMouseInputEnabled(false)
    browser:SetKeyboardInputEnabled(false)
    browser:SetAllowLua(false)
    local fit = math.min(vw / width, vh / height)
    local scale, x, top = fit, 0, 0
    local percent
    local function layout()
        local iw, ih = math.max(1, math.Round(width * scale)), math.max(1, math.Round(height * scale))
        x = iw <= vw and (vw - iw) / 2 or math.Clamp(x, vw - iw, 0)
        top = ih <= vh and (vh - ih) / 2 or math.Clamp(top, vh - ih, 0)
        percent = string.Interpolate(t.Zoom, { percent = math.Round(scale * 100) })
        return string.format("position:absolute;left:%dpx;top:%dpx;width:%dpx;height:%dpx", x, top, iw, ih)
    end
    browser:SetHTML([[<!doctype html><body style="margin:0;overflow:hidden"><img style="]] .. layout()
        .. [[" src="data:image/jpeg;base64,]] .. util.Base64Encode(job.image, true) .. [["></body>]])
    local function update()
        -- Fixed numeric CSS only. Keep the browser surface at viewport size even at high zoom.
        browser:QueueJavascript("document.images[0].style.cssText='" .. layout() .. "'")
    end
    local function zoom(factor, mx, my)
        local new = math.Clamp(scale * factor, fit, fit * 6)
        mx, my = mx or vw / 2, my or vh / 2
        x, top = mx - (mx - x) * new / scale, my - (my - top) * new / scale
        scale = new
        update()
    end
    area.OnMouseWheeled = function(panel, delta)
        zoom(1.25 ^ delta, panel:CursorPos())
        return true
    end
    local dx, dy
    area.OnMousePressed = function(panel, button)
        if button ~= MOUSE_LEFT then return end
        local mx, my = panel:CursorPos()
        dx, dy = mx - x, my - top
        panel:MouseCapture(true)
    end
    area.OnCursorMoved = function(_, mx, my)
        if not dx then return end
        x, top = mx - dx, my - dy
        update()
    end
    area.OnMouseReleased = function(panel)
        dx, dy = nil, nil
        panel:MouseCapture(false)
    end
    toolbar(self, left, y, size, minus, t.Out, function() zoom(0.8) end)
    toolbar(self, left + size + gap, y, size, nil, t.Fit, function() zoom(fit / scale) end)
    toolbar(self, left + 2 * (size + gap), y, size, plus, t.In, function() zoom(1.25) end)
    toolbar(self, right, y, size, cross, BW.Config.Text.Menu.Close, function() self:Remove() end)
    self.Paint = function()
        ui.Rect(c.Border, 0, 0, w, h)
        ui.Rect(c.Field, 1, 1, w - 2, h - 2)
        ui.Rect(c.Header, 1, 1, w - 2, header - 1)
        ui.Rect(c.Toolbar, 1, h - footer, w - 2, footer - 1)
        ui.Icon(camera, pad, header / 2, 20 * s)
        ui.Caption(title, f.Name, pad * 3, 21 * s, BW.Config.Palette.White)
        ui.Caption(details, f.Small, pad * 3, 45 * s, c.Muted)
        ui.Caption(t.Hint, f.Small, pad, h - footer / 2, c.Muted)
        ui.Caption(percent, f.Small, w - pad, h - footer / 2, c.Accent, TEXT_ALIGN_RIGHT)
    end
    self:MakePopup()
    self:RequestFocus()
end

function PANEL:OnKeyCodePressed(key)
    if key == KEY_ESCAPE then self:Remove() end
end

vgui.Register("BWAdminScreenshot", PANEL, "EditablePanel")
