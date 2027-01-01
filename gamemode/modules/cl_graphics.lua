---@class BWGraphics : BWModule # Personal graphics settings for BaseWars cameras, menus and optional effects.
---@field Values table<string, integer> # Effective preferences after applying map restrictions.
---@field Minimum integer # Minimum manually selectable view distance in Source units.
---@field AllowFog boolean # Whether this map allows custom fog and a shorter clipping distance.
---@field Profile integer # Index of the matching configured profile, or zero for custom settings.
---@field InterfaceProfile integer # Matching 3D interface preset, or zero for manual settings.
---@field Revision integer # Increments when preferences change to invalidate cached label layouts.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Client Graphics"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "propshadows" }

local cfg, map, applying
---@type BWPropShadows # Owns the client-only shadow flags and their cleanup.
local shadows
local vars, values, presets, interfaces = {}, {}, {}, {}
local callback = "BW.Graphics.Preference"
local frame, fogStart, fogEnd, distance, start
local changeTime, fromDistance, fromStart

local function normalize(row)
    row.Distance = math.Clamp(row.Distance, MODULE.Minimum, cfg.MaxDistance)
    row.Start = math.Clamp(row.Start, 0, row.Distance - cfg.FogMargin - 100)
    row.Cosmetics = math.Clamp(row.Cosmetics, 0, math.max(0, BW.Config.Cosmetics.MaxDist))
    if not MODULE.AllowFog then row.Mode = 0 end
end

local function normalizeInterface(row)
    row.NameRange = math.Clamp(row.NameRange, 0, math.max(0, BW.Config.NameTag.MaxDist))
    row.InfoRange = math.Clamp(row.InfoRange, 0, math.max(0, BW.Config.EntityInfo.MaxDist))
    -- Preset defaults bypass the convar limits and directly control the number of halo passes.
    row.EntityHalo = math.Clamp(row.EntityHalo, 0, 2)
end

local function matches(preset)
    for key, value in pairs(preset) do
        if values[key] ~= value then return false end
    end
    return true
end

local function read()
    if applying then return end
    local oldMode, oldDistance, oldStart = values.Mode, values.Distance, values.Start
    for key, var in pairs(vars) do
        local value = var:GetInt()
        values[key] = value < 0 and (presets[1][key] or interfaces[1][key]) or value
    end
    normalize(values)
    normalizeInterface(values)
    MODULE.Revision = (MODULE.Revision or 0) + 1
    MODULE.Profile, MODULE.InterfaceProfile = 0, 0
    for i, preset in ipairs(presets) do
        if matches(preset) then MODULE.Profile = i break end
    end
    for i, preset in ipairs(interfaces) do
        if matches(preset) then MODULE.InterfaceProfile = i break end
    end
    if oldMode ~= values.Mode or oldDistance ~= values.Distance or oldStart ~= values.Start then
        frame = nil
        -- Never blend a custom view from a stale location after returning to map settings.
        if oldMode == 0 or values.Mode == 0 or not distance then
            distance, start, changeTime = values.Distance, values.Start, nil
        else
            changeTime, fromDistance, fromStart = RealTime(), distance, start
        end
    end
    shadows:SetMode(values.Shadows)
end

--- Applies a named preset as one change, with the original profile clearing all overrides. Client only. Returns nothing.
---@param index integer # One-based profile index from the graphics menu.
---@param interfaceOnly? boolean # True to change only 3D labels and entity outlines, preserving world settings.
function MODULE:ApplyProfile(index, interfaceOnly)
    local preset = cfg.Profiles[index]
    local labels = cfg.Interface.Profiles[index]
    if not preset or not labels then return end
    applying = true
    if not interfaceOnly then
        for key, value in pairs(preset) do vars[key]:SetInt(index == 1 and -1 or value) end
    end
    for key, value in pairs(labels) do
        vars[key]:SetInt(index == 1 and not interfaceOnly and -1 or value)
    end
    applying = false
    read()
end

--- Archives a single numeric preference without touching global engine settings. Client only. Returns nothing.
---@param key string # Field declared in the first profile.
---@param value number # Desired option index or distance, clamped to the supported range.
function MODULE:SetOption(key, value)
    if not vars[key] then return end
    if key == "Distance" then value = math.Clamp(value, self.Minimum, cfg.MaxDistance) end
    if key == "Start" then value = math.Clamp(value, 0, values.Distance - cfg.FogMargin - 100) end
    vars[key]:SetInt(math.max(0, math.Round(value)))
    read()
end

--- Limits only the active view and keeps any shorter engine clipping plane. Client only. Returns nothing.
---@param view CamData # Existing camera result after weapon, vehicle or third-person adjustments.
function MODULE:ApplyView(view)
    if not view or values.Mode == 0 then return end
    local ply = LocalPlayer()
    if not IsValid(ply) or ply:WaterLevel() >= 3 then
        frame = nil
        return
    end
    if changeTime then
        local t = cfg.Transition > 0 and math.Clamp((RealTime() - changeTime) / cfg.Transition, 0, 1) or 1
        distance = Lerp(t, fromDistance, values.Distance)
        start = Lerp(t, fromStart, values.Start)
        if t >= 1 then changeTime = nil end
    end
    local far = view.zfar
    local limit = far and far > 0 and math.min(far, distance) or distance
    if limit <= cfg.FogMargin + 100 then
        frame = nil
        return
    end
    if values.Mode == 2 then view.zfar = limit end
    frame = FrameNumber()
    fogEnd = limit - cfg.FogMargin
    fogStart = math.min(start, fogEnd - 100)
end

---@class BWPaintedSky : ENT # Base env_skypaint entity with a networked horizon color.
---@field GetBottomColor fun(self: BWPaintedSky): Vector # Normalized RGB at the bottom of the painted sky.

local function fog(_, scale)
    -- Avoid applying a world camera's fog to unrelated views when another addon owns CalcView.
    if not frame or frame ~= FrameNumber() then return end
    scale = scale or 1
    render.FogMode(MATERIAL_FOG_LINEAR)
    render.FogStart(fogStart * scale)
    render.FogEnd(fogEnd * scale)
    render.FogMaxDensity(1)
    local sky = g_SkyPaint
    --- The base gamemode adds the accessor on env_skypaint rather than on every entity.
    ---@cast sky BWPaintedSky, +nil
    if not map.FogColor and sky and IsValid(sky) and sky.GetBottomColor then
        local horizon = sky:GetBottomColor()
        render.FogColor(horizon.x * 255, horizon.y * 255, horizon.z * 255)
    else
        local color = map.FogColor or cfg.FogColor
        render.FogColor(color.r, color.g, color.b)
    end
    return true
end

--- Loads archived local preferences and the current map's visibility policy. Client only. Returns nothing.
function MODULE:Init()
    cfg = BW.Config.Graphics
    map = cfg.Maps[game.GetMap():lower()] or {}
    shadows = assert(BW.Loader.Modules.propshadows)
    self.Values, self.AllowFog = values, map.AllowFog ~= false
    self.Minimum = math.Clamp(map.MinDistance or cfg.MinDistance, cfg.FogMargin + 100, cfg.MaxDistance)
    local text = BW.Config.Text.Graphics
    for i, preset in ipairs(cfg.Profiles) do
        local row, labels = {}, {}
        for key, value in pairs(preset) do row[key] = value end
        for key, value in pairs(cfg.Interface.Profiles[i]) do labels[key] = value end
        if i == 1 then row.Cosmetics = BW.Config.Cosmetics.MaxDist end
        normalize(row)
        normalizeInterface(labels)
        presets[i], interfaces[i] = row, labels
    end
    local untouched = true
    for _, defaults in ipairs({ presets[1], interfaces[1] }) do
        for key in pairs(defaults) do
            local name = "bw_graphics_" .. key:lower()
            local options = text.Choices[key]
            local max = options and #options - 1 or 65536
            vars[key] = CreateClientConVar(name, "-1", true, false, text.Fields[key], -1, max)
            cvars.AddChangeCallback(name, read, callback)
            if defaults == interfaces[1] and vars[key]:GetInt() >= 0 then untouched = false end
        end
    end
    read()
    -- Players who chose a graphics preset before label settings existed inherit it once.
    if untouched and self.Profile > 1 then self:ApplyProfile(self.Profile, true) end
    BW.Graphics = self
    self:Hook("SetupWorldFog", fog)
    self:Hook("SetupSkyboxFog", fog)
end

--- Unbinds this client instance while preserving archived preferences. Returns nothing.
function MODULE:Shutdown()
    for _, var in pairs(vars) do cvars.RemoveChangeCallback(var:GetName(), callback) end
    if shadows then shadows:SetMode(0) end
    if BW.Graphics == self then BW.Graphics = nil end
    frame = nil
end
