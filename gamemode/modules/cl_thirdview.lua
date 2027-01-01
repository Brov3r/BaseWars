---@class BWThirdView : BWModule # Owns the local shoulder camera, its controls and the projected crosshair.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "ThirdView"
MODULE.Author = "Brov3r"

---@class BWThirdPerson : table # Current client camera state exposed to other BaseWars modules.
---@field Active boolean # True only while the shoulder camera supplies the view.
---@field ViewOrigin? Vector # World position of the active camera, absent when GMod controls the view.
local camera = { Active = false }

local distance, lastFrame
local ignored = {}
local hull = {
    mins = Vector(), maxs = Vector(), endpos = Vector(),
    mask = MASK_PLAYERSOLID_BRUSHONLY, filter = ignored, output = {}
}
local aim = { mask = MASK_SHOT, output = {} }
local view = {}

local function resetView()
    distance, lastFrame = nil, nil
    camera.Active, camera.ViewOrigin = false, nil
end

-- Leave special views to sandbox without changing the player's preferred perspective.
local function canUse(ply)
    if not BW.Config.ThirdPerson.Enabled or not IsValid(ply) or ply ~= LocalPlayer() then return false end
    local menu = BW.Loader.Modules.escapemenu
    --- The temporary orbit takes priority without changing the saved perspective.
    ---@cast menu BWEscapeMenu, +nil
    if menu and menu:IsOpen() then return false end
    if not ply:Alive() or ply:InVehicle() or ply:GetObserverMode() ~= OBS_MODE_NONE then return false end
    if ply:GetViewEntity() ~= ply or ply:IsDrivingEntity() or ply:IsPlayingTaunt() then return false end
    local weapon = ply:GetActiveWeapon()
    return not IsValid(weapon) or weapon:GetClass() ~= "gmod_camera"
end

--- Switches perspective for the local player through the key or a registered command. Client only. Returns nothing.
---@param ply Player # Player requesting the change. Ignore requests outside a normal player view.
function MODULE:Toggle(ply)
    if not canUse(ply) then return end
    local state, now = self.State, RealTime()
    -- A bind and the predicted key event can both arrive for the same press.
    if now < (state.nextToggle or 0) then return end
    state.nextToggle = now + 0.15
    state.selected = not state.selected
    resetView()
end

local function onButton(mod, ply, button)
    if button == KEY_NONE or button ~= BW.Config.ThirdPerson.ToggleKey then return end
    if not IsFirstTimePredicted() or gui.IsGameUIVisible() or IsValid(vgui.GetKeyboardFocus()) then return end
    mod:Toggle(ply)
end

--- Limits the camera to the unobstructed segment behind the player. Client only.
---@param ply Player # Local player whose model and weapon the hull must ignore.
---@param pivot Vector # Eye position supplied by CalcView in world coordinates.
---@param offset Vector # Full shoulder displacement relative to the pivot.
---@param length number # Length of the displacement in Source units.
---@return number safe # Maximum clear distance, or zero when starting in solid geometry.
local function clearDistance(ply, pivot, offset, length)
    local settings = BW.Config.ThirdPerson
    local radius = math.max(0, settings.CollisionRadius)
    hull.mins:SetUnpacked(-radius, -radius, -radius)
    hull.maxs:SetUnpacked(radius, radius, radius)
    hull.start = pivot
    hull.endpos:Set(pivot)
    hull.endpos:Add(offset)
    local weapon, model = ply:GetActiveWeapon(), ply:GetViewModel()
    ignored[1], ignored[2], ignored[3] = ply, nil, nil
    if IsValid(weapon) then ignored[2] = weapon end
    if IsValid(model) then ignored[#ignored + 1] = model end

    local hit = util.TraceHull(hull) or hull.output
    if hit.StartSolid or hit.AllSolid then return 0 end
    if not hit.Hit then return length end
    return math.max(0, hit.Fraction * length - math.max(0, settings.CollisionPadding))
end

--- Moves inward immediately and smooths only the return along the checked segment. Client only.
---@param mod BWThirdView # Active module retaining the player's selection across reloads.
---@param ply Player # Player whose view the engine is calculating.
---@param pivot Vector # Original eye position, including movement of the default camera.
---@param angles Angle # Current view orientation, preserved while the origin moves.
---@param fov number # Current field of view in degrees.
---@param znear number # Distance to the near clipping plane in Source units.
---@param zfar number # Distance to the far clipping plane in Source units.
---@return CamData? data # Shoulder view, or nil to let sandbox and other hooks handle the view.
local function calcView(mod, ply, pivot, angles, fov, znear, zfar)
    if not mod.State.selected or not canUse(ply) then
        resetView()
        return
    end

    local settings = BW.Config.ThirdPerson
    local offset = angles:Forward()
    offset:Mul(-math.max(0, settings.Distance))
    if settings.ShoulderOffset ~= 0 then offset:Add(angles:Right() * settings.ShoulderOffset) end
    if settings.HeightOffset ~= 0 then offset:Add(angles:Up() * settings.HeightOffset) end
    local length = offset:Length()
    if length == 0 then
        resetView()
        return
    end

    local safe = clearDistance(ply, pivot, offset, length)
    local frame = FrameNumber()
    if not distance or safe <= distance or settings.SmoothSpeed <= 0 then
        distance = safe
    elseif frame ~= lastFrame then
        local blend = 1 - math.exp(-settings.SmoothSpeed * math.min(FrameTime(), 0.1))
        distance = Lerp(blend, distance, safe)
    end
    lastFrame = frame
    if distance == 0 then
        camera.Active, camera.ViewOrigin = false, nil
        return
    end

    offset:Mul(distance / length)
    offset:Add(pivot)
    view.origin, view.angles, view.fov = offset, angles, fov
    view.znear, view.zfar = znear, zfar
    view.drawviewer = distance > settings.DrawViewerDistance
    camera.Active, camera.ViewOrigin = true, offset
    if BW.Graphics then BW.Graphics:ApplyView(view) end
    return view
end

local function usingCamera()
    return camera.Active and lastFrame == FrameNumber() and BW.Config.ThirdPerson.Enabled
end

-- GMod can query HUD visibility before CalcView. Both crosshairs must follow the
-- selected perspective even if the camera is pushed all the way back to the eyes.
local function overrideCrosshair(ply)
    return MODULE.State.selected and canUse(ply)
end

local function drawCrosshair()
    local settings = BW.Config.ThirdPerson.Crosshair
    if not settings.Enabled or gui.IsGameUIVisible() then return end
    local ply = LocalPlayer()
    if not overrideCrosshair(ply) then return end

    -- Aim from the weapon's line of fire, never from the displaced camera.
    aim.filter, aim.start = ply, ply:GetShootPos()
    aim.endpos = ply:GetAimVector()
    aim.endpos:Mul(settings.Range)
    aim.endpos:Add(aim.start)
    local hit = util.TraceLine(aim) or aim.output
    if not hit.HitPos then return end
    local point = hit.HitPos:ToScreen()
    if not point.visible or point.x < 0 or point.y < 0 or point.x > ScrW() or point.y > ScrH() then return end

    local white, size = BW.Config.Palette.White, settings.Size
    surface.SetDrawColor(white.r, white.g, white.b, settings.Alpha)
    surface.DrawLine(point.x - size, point.y, point.x + size, point.y)
    surface.DrawLine(point.x, point.y - size, point.x, point.y + size)
end

--- Installs client controls and exposes the actual view separately from the saved choice. Returns nothing.
function MODULE:Init()
    assert(BW.ThirdPerson == nil, "BW.ThirdPerson is already registered")
    if self.State.selected == nil then self.State.selected = BW.Config.ThirdPerson.DefaultActive end
    BW.ThirdPerson = camera
    self:Hook("PlayerButtonDown", onButton)
    self:Hook("CalcView", calcView)
    self:Hook("PreDrawViewModel", function(_, _, ply)
        if ply == LocalPlayer() and usingCamera() then return true end
    end)
    self:Hook("HUDShouldDraw", function(_, name)
        if name == "CHudCrosshair" and overrideCrosshair(LocalPlayer()) then return false end
    end)
    self:Hook("HUDPaint", drawCrosshair)
end

--- Releases this instance's public view state. Client only. Returns nothing.
function MODULE:Shutdown()
    resetView()
    if BW.ThirdPerson == camera then BW.ThirdPerson = nil end
end
