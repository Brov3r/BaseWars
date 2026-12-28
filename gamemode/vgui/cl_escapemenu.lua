---@class BWEscapePanel : EditablePanel # Full-screen input surface for a perspective menu on the right of the player.
---@field CameraReady boolean # True once the gameplay camera is in position and the panel can fade in.
---@field ReturnAt? number # RealTime deadline for returning camera and input to the player, absent while opening or open.
local PANEL = {}
local WIDTH, HEADER, STEP, GAP = 700, 112, 92, 6
local MAIN = HEADER + STEP * 3
local LINK = 70
-- The overlay must not inherit the last world, viewmodel or VGUI camera.
local scene = {
    type = "3D", origin = Vector(), angles = Angle(), fov = 90,
    x = 0, y = 0, znear = 1, zfar = 256
}
local tilt = Angle(0, -93, 90)
local across, down, normal = tilt:Forward(), tilt:Right(), tilt:Up()
local play = Material("icon16/control_play_blue.png", "smooth")
local gear = Material("icon16/cog.png", "smooth")
local door = Material("icon16/door_out.png", "smooth")
local shortcut = Material("icon16/link.png", "smooth")
local icons = {}

local function linkIcon(path)
    if type(path) ~= "string" or not path:match("^icon16/[%w_]+%.png$") then return shortcut end
    if not icons[path] then
        local image = Material(path, "smooth")
        icons[path] = image:IsError() and shortcut or image
    end
    return icons[path]
end

local function links()
    local buttons = {}
    local names = BW.Config.Text.EscapeMenu.Links
    for _, link in ipairs(BW.Config.EscapeMenu.Links) do
        local label = names[link.Label]
        if link.Enabled ~= false and label then
            local url = type(link.URL) == "string" and string.Trim(link.URL) or ""
            local valid = url:match("^https?://[^/?#%s]+") and not url:find("[%s%c]")
            buttons[#buttons + 1] = { label = label, icon = linkIcon(link.Icon), url = valid and url or nil }
        end
    end
    return buttons
end

--- Matches the popup and perspective canvas to the current viewport. Client only. Returns nothing.
function PANEL:FitScreen()
    local w, h = ScrW(), ScrH()
    self:SetSize(w, h)
    scene.w, scene.h, scene.aspect = w, h, w / h
    -- At 90 degrees horizontal FOV the visible width is twice the distance to the plane.
    local depth = 32
    local pixel = 2 * depth / w
    self.Scale = pixel * math.min(w * 0.40 / WIDTH, h * 0.62 / self.Height)
    -- Keep the right edge at the reference depth so the side facing the player recedes.
    local leftDepth = depth - across.x * WIDTH * self.Scale
    self.Origin = Vector(leftDepth, -pixel * w * 0.03, self.Scale * self.Height / 2)
end

--- Binds the action handler and builds the hit areas once in canvas coordinates. Client only. Returns nothing.
---@param choose fun(action: string) # Receives Resume, Settings or Exit after a complete left click.
function PANEL:Open(choose)
    local text, fonts = BW.Config.Text.EscapeMenu, BW.Loader.Fonts
    local hud, menu = fonts.HUD[#fonts.HUD], fonts.Menu[#fonts.Menu]
    self.ActionFont, self.CaptionFont, self.LinkFont = hud.AmmoReserve, menu.Body, hud.VoiceDetail
    self.Choose, self.Fade, self.CameraReady = choose, 0, false
    local heading = string.Interpolate(text.Heading, { server = GetHostName() })
    for i = #fonts.HUD, 1, -1 do
        self.TitleFont = fonts.HUD[i].Ammo
        surface.SetFont(self.TitleFont)
        if surface.GetTextSize(heading) <= WIDTH - 72 then break end
    end
    self.Heading = BW.MenuUI.Fit(heading, self.TitleFont, WIDTH - 72)
    self.Actions = {
        { key = "Resume", icon = play },
        { key = "Settings", icon = gear },
        { key = "Exit", icon = door }
    }
    for i, button in ipairs(self.Actions) do
        button.label = BW.MenuUI.Fit(text[button.key], self.ActionFont, WIDTH - 220)
        button.x, button.y, button.w, button.h = 0, HEADER + GAP + (i - 1) * STEP, WIDTH, STEP - GAP
    end
    self.Links = links()
    local columns = math.min(3, #self.Links)
    self.Height = MAIN
    if columns > 0 then
        self.Height = MAIN + math.ceil(#self.Links / columns) * LINK
        local cell = (WIDTH + GAP) / columns
        for i, button in ipairs(self.Links) do
            button.x, button.y = (i - 1) % columns * cell, MAIN + GAP + math.floor((i - 1) / columns) * LINK
            button.w, button.h = cell - GAP, LINK - GAP
            button.label = BW.MenuUI.Fit(button.label, self.LinkFont, button.w - 74)
            surface.SetFont(self.LinkFont)
            button.iconX = button.x + (button.w - 34 - surface.GetTextSize(button.label)) / 2
        end
    end
    self:FitScreen()
    self:MakePopup()
    self:SetCursor("blank")
    self:RequestFocus()
end

local function inside(button, x, y)
    return x >= button.x and x < button.x + button.w and y >= button.y and y < button.y + button.h
end

-- Cast from the overlay camera, even if a mouse event arrives between world frames.
local function target(self)
    if not self.CameraReady or self.Fade == 0 or not self.Origin then return end
    local mx, my = input.GetCursorPos()
    local ray = Vector(scene.w / 2, scene.w / 2 - mx, scene.h / 2 - my)
    local hit = util.IntersectRayWithPlane(scene.origin, ray, self.Origin, normal)
    if not hit then return end
    local delta = hit - self.Origin
    local x, y = delta:Dot(across) / self.Scale, delta:Dot(down) / self.Scale
    for _, button in ipairs(self.Actions) do
        if inside(button, x, y) then return button end
    end
    for _, button in ipairs(self.Links) do
        if button.url and inside(button, x, y) then return button end
    end
end

function PANEL:OnMousePressed(code)
    if code == MOUSE_LEFT then self.Pressed = target(self) end
end

function PANEL:OnMouseReleased(code)
    if code ~= MOUSE_LEFT then return end
    local button = self.Pressed
    self.Pressed = nil
    if not button or button ~= target(self) then return end
    BW.MenuUI.PlayClick()
    if button.url then
        gui.OpenURL(button.url)
    else
        self.Choose(button.key)
    end
end

local function rect(color, x, y, w, h)
    surface.SetDrawColor(color)
    surface.DrawRect(x, y, w, h)
end

local function paintMenu(self, hovered)
    local colors, text, ui = BW.Config.Colors, BW.Config.Text.EscapeMenu, BW.MenuUI
    local theme = colors.EscapeMenu
    rect(theme.Header, 0, 0, WIDTH, HEADER)
    rect(colors.Accent, 0, 0, 7, HEADER)
    ui.Caption(self.Heading, self.TitleFont, WIDTH / 2, HEADER / 2, colors.Text, TEXT_ALIGN_CENTER)
    for _, button in ipairs(self.Actions) do
        local hot = hovered == button
        local accent = button.key == "Exit" and colors.Error or colors.Accent
        local mid = button.y + button.h / 2
        rect(hot and theme.Hover or theme.Row, 0, button.y, WIDTH, button.h)
        if hot then rect(accent, 0, button.y, 7, button.h) end
        ui.Icon(button.icon, 36, mid, 26)
        ui.Caption(button.label, self.ActionFont, 88, mid, hot and accent or colors.Text)
        if button.key == "Resume" then
            ui.Caption(text.Shortcut, self.CaptionFont, WIDTH - 34, mid, colors.TextMuted, TEXT_ALIGN_RIGHT)
        end
    end
    for _, button in ipairs(self.Links) do
        local hot = hovered == button
        local mid = button.y + button.h / 2
        rect(hot and theme.Hover or theme.Row, button.x, button.y, button.w, button.h)
        local alpha = surface.GetAlphaMultiplier()
        if not button.url then surface.SetAlphaMultiplier(alpha * 0.60) end
        ui.Icon(button.icon, button.iconX, mid, 22)
        ui.Caption(button.label, self.LinkFont, button.iconX + 34, mid, hot and colors.Accent or colors.Text)
        surface.SetAlphaMultiplier(alpha)
    end
end

--- Draws the menu from DrawOverlay, outside VGUI's panel clipping and transforms. Client only. Returns nothing.
function PANEL:DrawMenu()
    -- Keep input captured during the return so a click cannot fire a weapon mid-turn.
    self.Fade = math.Approach(self.Fade, self.CameraReady and 1 or 0, RealFrameTime() * 5)
    local hovered = target(self)
    local cursor = not self.CameraReady and "blank" or hovered and "hand" or "arrow"
    if self.MenuCursor ~= cursor then
        self.MenuCursor = cursor
        self:SetCursor(cursor)
    end
    if self.Fade == 0 then return end
    local alpha = surface.GetAlphaMultiplier()
    surface.SetAlphaMultiplier(alpha * self.Fade)
    rect(BW.Config.Colors.EscapeMenu.Backdrop, 0, 0, scene.w, scene.h)
    -- Only the interface ignores depth. Nearby props still block the orbit camera.
    cam.Start(scene)
    cam.IgnoreZ(true)
    cam.Start3D2D(self.Origin, tilt, self.Scale)
        paintMenu(self, hovered)
    cam.End3D2D()
    cam.IgnoreZ(false)
    cam.End3D()
    surface.SetAlphaMultiplier(alpha)
end

vgui.Register("BWEscapePanel", PANEL, "EditablePanel")
