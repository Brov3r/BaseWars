---@class BWDeathScreen : BWModule # Shows the victim's report and follows the last visible killer position.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Death Screen"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "hud", "killfeed" }

local channel, hud
---@type BWKillFeed # Client source of localized weapon and projectile names.
local feed
---@type BWDeathCard? # Manually painted panel owned only while a report is pending or visible.
local card
local drawHUD = GetConVar("cl_drawhud")
local ignored, outlined = {}, {}
local sight = { mask = bit.bor(MASK_SHOT, CONTENTS_GRATE), filter = ignored, output = {} }
local hull = {
    mins = Vector(-5, -5, -5), maxs = Vector(5, 5, 5),
    mask = MASK_SOLID, filter = ignored, output = {}
}
local tint = {
    ["$pp_colour_addr"] = 0, ["$pp_colour_addg"] = 0, ["$pp_colour_addb"] = 0,
    ["$pp_colour_brightness"] = 0, ["$pp_colour_contrast"] = 1, ["$pp_colour_colour"] = 1,
    ["$pp_colour_mulr"] = 0, ["$pp_colour_mulg"] = 0, ["$pp_colour_mulb"] = 0, ["$pp_colour_inv"] = 0
}

local function release()
    if card and IsValid(card) then card:Remove() end
    card, ignored[1], ignored[2], outlined[1] = nil, nil, nil, nil
end

local function bind(data)
    release()
    local panel = vgui.Create("BWDeathCard")
    --- The loader registers the combat summary panel before this module starts.
    ---@cast panel BWDeathCard
    card = panel
    panel:Bind(data)
end

local function readTotals()
    return { damage = net.ReadUInt(32), hits = net.ReadUInt(16) }
end

local function receive()
    local data = { arrived = RealTime(), view = {} }
    local text = BW.Config.Text.DeathScreen
    data.readyAt = net.ReadFloat()
    data.delay = net.ReadFloat()
    local class = net.ReadString()
    data.cause = feed:CauseName(class, text)
    if net.ReadBool() then
        if net.ReadBool() then
            data.userID = net.ReadUInt(32)
            data.killer = Player(data.userID)
            data.name = string.Trim(utf8.force((net.ReadString():gsub("%c+", " "))))
            if data.name == "" then data.name = text.Unknown end
            data.faction = net.ReadString()
            if data.faction == "" then data.faction = BW.Config.Text.Factions.Citizen end
            data.armor, data.maxArmor = net.ReadUInt(16), net.ReadUInt(16)
            if net.ReadBool() then
                -- A missing or removed device must never redirect the camera to its owner.
                data.objectClass = class
                data.owner = data.killer
                data.killer = net.ReadEntity()
            end
        else
            data.killer = net.ReadEntity()
            data.npcClass = net.ReadString()
            data.name = feed:CauseName(data.npcClass)
            if class == "" or class == data.npcClass then data.cause = nil end
        end
        data.health, data.maxHealth = net.ReadUInt(16), net.ReadUInt(16)
        data.dealt, data.received = readTotals(), readTotals()
    end
    MODULE.State.report = data
    bind(data)
end

local function current(mod, ply)
    local data = mod.State.report
    if not data or not IsValid(ply) then return end
    if ply:Alive() then
        -- The reliable message can arrive before the first dead player snapshot.
        if data.started or RealTime() - data.arrived > 1 then
            mod.State.report = nil
            release()
        end
        return
    end
    data.started = data.started or RealTime()
    if BW.Config.HUD.Enabled then return data end
end

local function clearLine(origin, point, killer)
    sight.start, sight.endpos = origin, point
    local hit = util.TraceLine(sight) or sight.output
    return not hit.StartSolid and not hit.AllSolid and (not hit.Hit or hit.Entity == killer)
end

-- Check both viewpoints so the short push-in cannot reveal movement around a corner.
local function visiblePoint(data)
    local killer = data.killer
    if data.finished or not IsValid(killer) or killer:IsDormant() then return end
    if data.objectClass then
        if killer:GetClass() ~= data.objectClass then return end
    elseif data.userID then
        if not killer:IsPlayer() or killer:UserID() ~= data.userID or not killer:Alive() then
            data.finished = true
            return
        end
    elseif killer:GetClass() ~= data.npcClass then
        return
    end
    if BW.IsHidden(killer) or killer:GetNoDraw() or killer:GetNWBool("BW_IsInvis") then return end
    local anchor, origin = data.anchor, data.view.origin
    local point = killer:WorldSpaceCenter()
    if clearLine(anchor, point, killer) and clearLine(origin, point, killer) then return point end
    point = data.objectClass and killer:NearestPoint(anchor) or killer:EyePos()
    if clearLine(anchor, point, killer) and clearLine(origin, point, killer) then return point end
end

local function follow(data)
    local view, anchor, focus = data.view, data.anchor, data.lastSeen
    local step = 1 - math.exp(-8 * math.min(FrameTime(), 0.1))
    local direction = focus - anchor
    local distance = direction:Length()
    if distance < 1 then return end
    -- Stay near the death site. Use the lens for long shots instead of flying across the map.
    local travel = math.Clamp((distance - 140) * 0.4, 0, 64)
    local goal = anchor + direction * (travel / distance)
    hull.start, hull.endpos = anchor, LerpVector(step, view.origin, goal)
    local hit = util.TraceHull(hull) or hull.output
    if hit.StartSolid or hit.AllSolid then
        view.origin = anchor
    elseif hit.Hit then
        view.origin = LerpVector(math.max(0, hit.Fraction - 0.02), anchor, hull.endpos)
    else
        view.origin = hull.endpos
    end
    local aim = focus - view.origin
    view.angles = LerpAngle(step, view.angles, aim:Angle())
    local zoom = math.deg(2 * math.atan(155 / math.max(1, aim:Length())))
    view.fov = Lerp(step, view.fov, math.min(data.baseFov, math.max(30, zoom)))
end

local function calcView(mod, ply, origin, angles, fov, znear, zfar)
    if not mod.State.report or ply ~= LocalPlayer() then return end
    local data = current(mod, ply)
    if not data or not data.name or ply:GetViewEntity() ~= ply then return end
    local view, frame = data.view, FrameNumber()
    if data.frame == frame then return view end
    if not data.anchor then
        data.anchor, data.baseFov = Vector(origin), fov
        view.origin, view.angles, view.fov = data.anchor, Angle(angles), fov
    end
    data.frame = frame
    view.znear, view.zfar = znear, zfar
    local body = ply:GetRagdollEntity()
    ignored[1], ignored[2] = ply, IsValid(body) and body or nil
    local point = visiblePoint(data)
    data.visible = point ~= nil
    if point then data.lastSeen = point end
    if data.lastSeen then follow(data) end
    if BW.Graphics then BW.Graphics:ApplyView(view) end
    return view
end

local function highlight(mod)
    local data = mod.State.report
    if not data or not data.visible or data.frame ~= FrameNumber() or not IsValid(data.killer) then return end
    outlined[1] = data.killer
    halo.Add(outlined, BW.Config.Colors.Error, 2, 2, 1, true, false)
end

local function fade(data)
    local duration = BW.Config.HUD.AnimTime
    if duration <= 0 then return 1 end
    local t = math.Clamp((RealTime() - data.started) / duration, 0, 1)
    return t * t * (3 - 2 * t)
end

local function desaturate(mod)
    if not mod.State.report then return end
    if BW.Graphics and BW.Graphics.Values.Effects < 2 then return end
    local data = current(mod, LocalPlayer())
    if not data then return end
    local amount = fade(data)
    tint["$pp_colour_colour"] = 1 - amount
    tint["$pp_colour_brightness"] = -0.07 * amount
    DrawColorModify(tint)
end

local function paint(mod)
    if not mod.State.report then return end
    local data = current(mod, LocalPlayer())
    if not data or not card or not IsValid(card) or not drawHUD:GetBool() then return end
    local style = hud.style or BW.Loader.Fonts.HUD[1]
    if card.Style ~= style or card.ScreenWidth ~= ScrW() then
        card.ScreenWidth = ScrW()
        card:ApplyStyle(style)
    end
    local alpha = fade(data)
    local margin = math.Round((BW.Config.HUD.Margin - 14 * (1 - alpha)) * style.Scale)
    card:SetPos(math.floor((ScrW() - card:GetWide()) / 2), ScrH() - margin - card:GetTall())
    card:SetAlpha(math.Round(255 * alpha))
    card:PaintManual()
end

--- Restores the current report after refresh and binds the private server message. Client only. Returns nothing.
function MODULE:Init()
    local killfeed = BW.Loader.Modules.killfeed
    --- The required kill feed module supplies the localized cause names.
    ---@cast killfeed BWKillFeed
    hud, feed = BW.Loader.Modules.hud, killfeed
    channel = BW.Config.DeathScreen.Message
    net.Receive(channel, receive)
    if self.State.report then bind(self.State.report) end
    self:Hook("CalcView", calcView)
    self:Hook("RenderScreenspaceEffects", desaturate)
    self:Hook("PreDrawHalos", highlight)
    self:Hook("HUDPaint", paint)
end

--- Releases the portrait and this instance's receiver on refresh. Client only. Returns nothing.
function MODULE:Shutdown()
    release()
    if channel and net.Receivers[channel:lower()] == receive then net.Receivers[channel:lower()] = nil end
end
