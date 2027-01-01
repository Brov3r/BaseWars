---@class BWEscapeMenu : BWModule # Owns the client pause popup and its temporary orbit camera.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Escape Menu"
MODULE.Author = "Brov3r"

---@type BWEscapePanel? # The popup that owns focus until play resumes or GameUI takes over.
local window
local openingOptions
local view, orbit = {}, {}
local ignored = {}
local hull = {
    mins = Vector(-6, -6, -6), maxs = Vector(6, 6, 6),
    mask = MASK_SOLID, filter = ignored, output = {}
}

--- Reports whether the menu owns the local view and HUD. Client only.
---@return boolean open # True while the Escape popup is alive.
function MODULE:IsOpen()
    return IsValid(window)
end

local function available(ply)
    if not BW.Config.EscapeMenu.Enabled or not IsValid(ply) or not ply:Alive() then return false end
    if ply:InVehicle() or ply:GetObserverMode() ~= OBS_MODE_NONE or ply:GetViewEntity() ~= ply then return false end
    if ply:IsDrivingEntity() or ply:IsPlayingTaunt() then return false end
    local weapon = ply:GetActiveWeapon()
    return not IsValid(weapon) or weapon:GetClass() ~= "gmod_camera"
end

local function close()
    if window and IsValid(window) then window:Remove() end
    window, ignored[1], ignored[2] = nil, nil, nil
end

-- Run the same arc backwards. A short tap only retraces the part already travelled.
local function resume()
    if not window or not IsValid(window) then return end
    local now = RealTime()
    local elapsed = math.min(now - orbit.time, BW.Config.EscapeMenu.TurnTime)
    if elapsed <= 0 or not orbit.frame then return close() end
    window.ReturnAt = now + elapsed
    window.CameraReady = false
    window.Pressed = nil
end

local function choose(action)
    if action == "Resume" then return resume() end
    close()
    if action == "Settings" then
        -- Activating GameUI can itself ask OnPauseMenuShow for permission.
        openingOptions = true
        gui.ActivateGameUI()
        openingOptions = false
        RunConsoleCommand("gamemenucommand", "OpenOptionsDialog")
    elseif action == "Exit" then
        RunConsoleCommand("disconnect")
    end
end

local function clearance(pivot, offset)
    hull.start, hull.endpos = pivot, pivot + offset
    local hit = util.TraceHull(hull) or hull.output
    if hit.StartSolid or hit.AllSolid then return 0 end
    return hit.Hit and math.max(0, hit.Fraction - 0.01) or 1
end

-- Pick a side once when facing a wall, so moving objects cannot flip the view mid-turn.
local function chooseTurn(pivot, front)
    local best, turn = clearance(pivot, front), 180
    if best >= 0.7 then return turn end
    for sign = -1, 1, 2 do
        local side = Vector(front)
        side:Rotate(Angle(0, sign * 70, 0))
        local space = clearance(pivot, side)
        if space > best then best, turn = space, -sign * 110 end
    end
    return turn
end

local function escape()
    if openingOptions then return end
    -- Death can arrive between Think and the key event. Leave Escape to GameUI in that frame too.
    local ply = LocalPlayer()
    if not available(ply) then
        if window then close() end
        return
    end
    if window and IsValid(window) then
        if window.ReturnAt then
            -- Reopening during the return keeps the current position and the chosen side.
            local now = RealTime()
            orbit.time = now - math.max(0, window.ReturnAt - now)
            window.ReturnAt = nil
        else
            resume()
        end
        return false
    end
    -- Let the F4 window, chat and other popups consume their own Escape first.
    if gui.IsGameUIVisible() or gui.IsConsoleVisible() or vgui.CursorVisible() or IsValid(vgui.GetKeyboardFocus()) then return end
    local pivot = ply:EyePos()
    local previous = BW.ThirdPerson
    orbit.start = previous and previous.Active and previous.ViewOrigin and previous.ViewOrigin - pivot or Vector()
    orbit.yaw = ply:EyeAngles().y
    orbit.back = Angle(0, orbit.yaw, 0):Forward() * -math.max(1, BW.Config.EscapeMenu.Distance)
    orbit.back.z = ply:WorldSpaceCenter().z + 8 - pivot.z
    local weapon = ply:GetActiveWeapon()
    ignored[1], ignored[2] = ply, IsValid(weapon) and weapon or nil
    orbit.turn = chooseTurn(pivot, Vector(-orbit.back.x, -orbit.back.y, orbit.back.z))
    orbit.time, orbit.clear, orbit.frame = RealTime(), 1, nil
    local panel = vgui.Create("BWEscapePanel")
    --- The loader registers the perspective panel before client modules start.
    ---@cast panel BWEscapePanel
    window = panel
    window:Open(choose)
    return false
end

local function calcView(_, ply, pivot, angles, fov, znear, zfar)
    if not window or not IsValid(window) or ply ~= LocalPlayer() or not available(ply) then return end
    local frame = FrameNumber()
    if orbit.frame == frame then return view end
    orbit.frame = frame
    local duration = BW.Config.EscapeMenu.TurnTime
    local now = RealTime()
    local elapsed = window.ReturnAt and window.ReturnAt - now or now - orbit.time
    local t = duration > 0 and math.Clamp(elapsed / duration, 0, 1) or 1
    window.CameraReady = not window.ReturnAt and t >= 1
    t = t * t * (3 - 2 * t)

    -- Rotate the displacement around the player instead of passing through their model.
    orbit.back.z = ply:WorldSpaceCenter().z + 8 - pivot.z
    local offset = LerpVector(t, orbit.start, orbit.back)
    offset:Rotate(Angle(0, orbit.turn * t, 0))
    local weapon = ply:GetActiveWeapon()
    ignored[2] = IsValid(weapon) and weapon or nil
    local safe = clearance(pivot, offset)
    orbit.clear = math.min(safe, orbit.clear + FrameTime() * 3)
    offset:Mul(orbit.clear)
    view.origin = pivot + offset
    view.drawviewer = offset:LengthSqr() > 24 * 24
    -- Aim to the player's right on screen, leaving the other half for the menu.
    local bias = math.deg(math.atan(0.225 * math.min(ScrW() / ScrH(), 2.4)))
    view.angles = Angle(Lerp(t, angles.p, 5), orbit.yaw + (orbit.turn - bias) * t, angles.r * (1 - t))
    view.fov = Lerp(t, fov, 62)
    view.znear, view.zfar = math.min(znear or 3, 3), zfar
    if BW.Graphics then BW.Graphics:ApplyView(view) end
    return view
end

--- Installs client input and camera overrides only for the lifetime of the popup. Returns nothing.
function MODULE:Init()
    self:Hook("OnPauseMenuShow", escape)
    self:Hook("CalcView", calcView)
    self:Hook("PreDrawViewModel", function(_, _, ply)
        if IsValid(window) and ply == LocalPlayer() then return true end
    end)
    self:Hook("HUDShouldDraw", function(_, name)
        if name == "CHudCrosshair" and IsValid(window) then return false end
    end)
    self:Hook("DrawOverlay", function()
        if not window or not IsValid(window) or gui.IsGameUIVisible() then return end
        if not available(LocalPlayer()) then return close() end
        window:DrawMenu()
    end)
    self:Hook("Think", function()
        if not window then return end
        if not IsValid(window) or gui.IsGameUIVisible() or not available(LocalPlayer()) then return close() end
        if window.ReturnAt and RealTime() >= window.ReturnAt then close() end
    end)
    self:Hook("OnScreenSizeChanged", function()
        if window and IsValid(window) then window:FitScreen() end
    end)
end

--- Releases input and temporary camera state before a client reload. Returns nothing.
function MODULE:Shutdown()
    close()
end
