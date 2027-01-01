local MODULE = MODULE
MODULE.Name = "Building Tools"
MODULE.Author = "Brov3r"
MODULE.Dependencies = SERVER and { "toolgun", "adminsettings", "buildprops", "buildpanels", "fadingdoors" }
    or { "toolgun", "spawnmenu" }

local white = BW.Config.Palette.White
local modes = {
    bw_fadingdoor = { service = "fadingdoors", vars = {
        key = "37", autoclose = "1", seconds = "5", material = "0", alpha = "35", opensound = "0", closesound = "0"
    } },
    bw_keypad = { service = "buildpanels", vars = { key = "37", hold = "0", hideinput = "1", friendaccess = "1" } },
    bw_stacker = { service = "buildprops", vars = { copies = "3", gap = "0", direction = "0" } },
    bw_precision = { service = "buildprops", vars = {
        action = "0", distance = "1", rotation = "15", axes = "1", offset = "0", freeze = "1"
    } },
    bw_nocollideworld = { service = "buildprops", vars = {} },
    bw_3d2dtext = { service = "buildpanels", vars = {} }
}
local lineDefaults = { text = "", size = "8", r = tostring(white.r), g = tostring(white.g), b = tostring(white.b) }
for i = 1, 8 do
    local suffix = i == 1 and "" or tostring(i)
    for key, value in pairs(lineDefaults) do modes.bw_3d2dtext.vars[key .. suffix] = value end
end
local settings = {}
local switches

local function releaseSettings()
    for mode, remove in pairs(settings) do
        remove()
        settings[mode] = nil
    end
    switches = nil
end

local function registerSwitch(mode, values)
    local text = BW.Config.Text.BuildTools
    local key = "bw_enabled_" .. mode
    if BW.Config.Admin.Enabled then
        settings[mode] = BW.Loader.Modules.adminsettings:Register(mode, {
            Label = string.Interpolate(text.Setting, text.Modes[mode]), Min = 0, Max = 1,
            Get = function() return values[mode] and 1 or 0 end,
            Set = function(n)
                values[mode] = n == 1
                SetGlobalBool(key, values[mode])
            end
        })
    end
    SetGlobalBool(key, values[mode] == true)
end

-- A Tool.ClientConVar would archive the PIN and include it in player userinfo.
local function savePin()
    local state = MODULE.State
    if not state.pinChanged then return end
    state.pinChanged = nil
    local pin = state.pinInput
    local valid = #pin >= 4 and #pin <= 8 and pin:match("^%d+$") ~= nil
    -- Clearing or shortening the field must not leave the previous code active for new panels.
    if valid or state.hasPin then RunConsoleCommand("bw_keypad_pin", valid and pin or "clear") end
    state.hasPin = valid
end

local function pinControls(panel, t)
    panel:Help(t.Hint)
    local entry = vgui.Create("DTextEntry", panel)
    entry:SetNumeric(true)
    entry.AllowInput = function(_, char) return not char:match("^%d+$") end
    entry:SetMaximumCharCount(8)
    entry:SetTall(28)
    entry:SetText(MODULE.State.pinInput or "")
    entry.OnChange = function(box)
        local pin = box:GetText()
        if pin == MODULE.State.pinInput then return end
        MODULE.State.pinInput, MODULE.State.pinChanged = pin, true
        MODULE:Timer("SavePin", 0.35, 1, savePin)
    end
    entry.OnEnter = savePin
    panel:AddItem(entry)
    panel:NumSlider(t.Hold, "bw_keypad_hold", 0, 15, 0)
    panel:CheckBox(t.FriendAccess, "bw_keypad_friendaccess")
    panel:Help(t.FriendHint)
    panel:CheckBox(t.HideInput, "bw_keypad_hideinput")
    panel:Help(t.InputHint)
end

local function doorControls(panel, t, prefix)
    local function choice(label, key, names)
        local combo = panel:ComboBox(label, prefix .. key)
        combo:SetSortItems(false)
        for i = 0, #names do combo:AddChoice(names[i], i) end
    end
    panel:CheckBox(t.AutoClose, prefix .. "autoclose")
    panel:NumSlider(t.Seconds, prefix .. "seconds", 1, 15, 0)
    choice(t.OpenMaterial, "material", t.DoorMaterials)
    panel:NumSlider(t.OpenAlpha, prefix .. "alpha", 0, 255, 0)
    choice(t.OpenSound, "opensound", t.DoorSounds)
    choice(t.CloseSound, "closesound", t.DoorSounds)
end

local function controls(panel, mode)
    local t, prefix = BW.Config.Text.BuildTools, mode .. "_"
    local labels = t.Modes[mode]
    panel:Help(labels.desc)
    if mode == "bw_fadingdoor" or mode == "bw_keypad" then
        panel:KeyBinder(t.Key, prefix .. "key")
        if mode == "bw_fadingdoor" then doorControls(panel, t, prefix) end
        if mode == "bw_keypad" then pinControls(panel, t.Panel) end
    elseif mode == "bw_stacker" then
        local combo = panel:ComboBox(t.Direction, prefix .. "direction")
        combo:SetSortItems(false)
        combo:AddChoice(t.Face, 0)
        for i, name in ipairs(t.Directions) do combo:AddChoice(name, i) end
        panel:NumSlider(t.Copies, prefix .. "copies", 1, 5, 0)
        panel:NumSlider(t.Gap, prefix .. "gap", -64, 64, 1)
    elseif mode == "bw_precision" then
        local combo = panel:ComboBox(t.Action, prefix .. "action")
        combo:SetSortItems(false)
        for i = 0, #t.Actions do combo:AddChoice(t.Actions[i], i) end
        panel:CheckBox(t.Local, prefix .. "axes")
        panel:CheckBox(t.Freeze, prefix .. "freeze")
        panel:NumberWang(t.Distance, prefix .. "distance", 0.1, 32, 2)
        panel:NumberWang(t.Rotation, prefix .. "rotation", 0.1, 180, 2)
        panel:NumberWang(t.Offset, prefix .. "offset", 0, 64, 2)
    elseif mode == "bw_3d2dtext" then
        for i = 1, 8 do
            local suffix = i == 1 and "" or tostring(i)
            local line = vgui.Create("ControlPanel", panel)
            line:SetLabel(string.Interpolate(t.Line, { number = i }))
            line:TextEntry(t.Text, prefix .. "text" .. suffix):SetMaximumCharCount(96)
            line:NumSlider(t.Size, prefix .. "size" .. suffix, 2, 32, 0)
            line:ColorPicker(t.Color, prefix .. "r" .. suffix, prefix .. "g" .. suffix, prefix .. "b" .. suffix)
            line:SetExpanded(i == 1)
            panel:AddItem(line)
        end
    end
    if labels.help then panel:Help(labels.help) end
end

--- Reads a numeric option for server-side tool actions. Shared.
---@param tool table # Active Sandbox tool providing userinfo values.
---@param key string # Declared client option without the mode prefix.
---@param low number # Minimum permitted value, inclusive.
---@param high number # Maximum permitted value, inclusive.
---@return number value # Bounded number, or the declared default for missing or invalid input.
local function number(tool, key, low, high)
    local n = tonumber(tool:GetClientInfo(key))
    if not n or n ~= n then n = tonumber(modes[tool.Mode].vars[key]) or low end
    return math.Clamp(n, low, high)
end

--- Chooses a signed model axis, snapping to the aimed face for direction zero. Shared.
---@param ent Entity # Source prop supplying its oriented bounds.
---@param normal Vector # World-space surface normal from the tool trace.
---@param direction integer # Zero for the nearest face or the Q menu axis from 1 to 6.
---@return Vector axis # World-space direction along which to move.
---@return number width # Full prop extent on that axis, in world units.
local function axis(ent, normal, direction)
    local x, y, z = ent:GetForward(), -ent:GetRight(), ent:GetUp()
    if direction == 0 then
        local dx, dy, dz = x:Dot(normal), y:Dot(normal), z:Dot(normal)
        if math.abs(dx) >= math.abs(dy) and math.abs(dx) >= math.abs(dz) then
            direction = dx > 0 and 1 or 2
        elseif math.abs(dy) >= math.abs(dz) then
            direction = dy > 0 and 3 or 4
        else
            direction = dz > 0 and 5 or 6
        end
    end
    local size = ent:OBBMaxs() - ent:OBBMins()
    if direction <= 2 then return direction == 1 and x or -x, size.x end
    if direction <= 4 then return direction == 3 and y or -y, size.y end
    return direction == 5 and z or -z, size.z
end

--- Calculates the same origin spacing for the local preview and server creation. Shared.
---@param tool table # Stacker with its per-player options.
---@param ent Entity # Unscaled source prop.
---@param normal Vector # Aimed face normal in world space.
---@return Vector step # Offset between adjacent copies, with a nonzero minimum spacing.
---@return integer count # Requested number of copies for a primary click.
local function stackLayout(tool, ent, normal)
    local dir, width = axis(ent, normal, math.floor(tool:ReadNumber("direction", 0, 6)))
    local gap = tool:ReadNumber("gap", -64, 64)
    return dir * math.max(0.1, width + gap), math.Round(tool:ReadNumber("copies", 1, 5))
end

local preview
local function releasePreview()
    if IsValid(preview) then preview:Remove() end
    preview = nil
end

local function drawStack(_, depth, skybox)
    if depth or skybox then return end
    local ply = LocalPlayer()
    local gun = IsValid(ply) and ply:Alive() and ply:GetActiveWeapon()
    --- Only a live gmod_tool passes the class check before mode lookup.
    ---@cast gun -Weapon, +BWSandboxToolGun
    if not gun or not IsValid(gun) or gun:GetClass() ~= "gmod_tool" or gun:GetMode() ~= "bw_stacker" then
        if preview then releasePreview() end
        return
    end
    local tool = gun:GetToolObject()
    if not tool or not tool.StackLayout then return end
    local trace = ply:GetEyeTrace()
    local ent = trace.Entity
    if not ent or not IsValid(ent) or ent:GetModelScale() ~= 1 or trace.StartSolid
        or ply:GetShootPos():DistToSqr(trace.HitPos) > 512 * 512 then return end
    local class = ent:GetClass()
    if class ~= "prop_physics" and class ~= "prop_physics_multiplayer" and class ~= "prop_physics_override" then return end
    local model = ent:GetModel()
    if not model or model:sub(1, 1) == "*" then return end
    if not preview or not IsValid(preview) or preview:GetModel() ~= model then
        releasePreview()
        preview = ClientsideModel(model, RENDERGROUP_TRANSLUCENT)
        if not preview or not IsValid(preview) then return end
        preview:SetNoDraw(true)
    end
    local step, count = tool:StackLayout(ent, trace.HitNormal)
    local pos, angles = ent:GetPos(), ent:GetAngles()
    local lo, hi = ent:OBBMins(), ent:OBBMaxs()
    preview:SetSkin(ent:GetSkin())
    preview:SetAngles(angles)
    local blend = render.GetBlend()
    for i = 1, count do
        local dest = pos + step * i
        preview:SetPos(dest)
        preview:SetupBones()
        render.SetBlend(0.32)
        preview:DrawModel()
        render.SetBlend(blend)
        render.DrawWireframeBox(dest, angles, lo, hi, BW.Config.Colors.Accent, false)
    end
end

local function click(tool, trace, secondary)
    local ply = tool:GetOwner()
    if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() or not trace.Hit or trace.HitSky
        or trace.StartSolid or ply:GetShootPos():DistToSqr(trace.HitPos) > 512 * 512 then return false end
    if CLIENT then return true end
    -- Sandbox has already run CanTool on this server trace, including ownership and rate checks.
    local service = BW.Loader.Modules[modes[tool.Mode].service]
    return service and service:Apply(tool, trace, secondary)
end

local function rightClick(tool, trace)
    return click(tool, trace, true)
end

local function registerLabels(mode)
    local labels = BW.Config.Text.BuildTools.Modes[mode]
    for _, field in ipairs({ "name", "desc", "left", "right" }) do
        language.Add("tool." .. mode .. "." .. field, labels[field])
    end
end

--- Refreshes Sandbox's tool help after the client changes languages. Client only. Returns nothing.
function MODULE:RefreshLabels()
    for mode in pairs(modes) do registerLabels(mode) end
end

local function create(base, mode, spec)
    local tool = base:Create()
    tool.Mode, tool.Category = mode, "Construction"
    tool.Name = "#tool." .. mode .. ".name"
    tool.ClientConVar = spec.vars
    tool.LeftClick, tool.RightClick, tool.ReadNumber = click, rightClick, number
    if mode == "bw_stacker" then tool.StackLayout = stackLayout end
    if mode == "bw_precision" then
        tool.BuildAxis = axis
        tool.Holster = function(self)
            self.BWAnchor = nil
            self:ReleaseGhostEntity()
        end
    end
    if mode == "bw_nocollideworld" or mode == "bw_fadingdoor" then tool.Reload = rightClick end
    tool.Information = { { name = "left" }, { name = "right" } }
    if CLIENT then
        registerLabels(mode)
        tool.BuildCPanel = function(panel) controls(panel, mode) end
    end
    tool:CreateConVars()
    return tool
end

-- Sandbox clears the global ToolObj after loading its stools. Its metatable remains
-- shared by stock modes, and the menu keeps a reference to the original Tool table.
local function register(gun)
    if not gun or not gun.Tool then return false end
    local base = getmetatable(gun.Tool.weld)
    if not base or not base.Create then
        BW.Log.error("[Building Tools]", "Sandbox tool metatable unavailable")
        return false
    end
    for mode, spec in pairs(modes) do gun.Tool[mode] = create(base, mode, spec) end
    return true
end

local function refresh()
    if SERVER and switches ~= BW.Config.SpawnMenu.BuildTools then
        releaseSettings()
        switches = BW.Config.SpawnMenu.BuildTools
        for mode in pairs(modes) do registerSwitch(mode, switches) end
    end
    local stored = weapons.GetStored("gmod_tool")
    if not register(stored) then return end
    for _, gun in ipairs(ents.FindByClass("gmod_tool")) do
        --- FindByClass restricts this refresh to Sandbox Tool Guns.
        ---@cast gun BWSandboxToolGun
        if gun.Tool and gun.Tool ~= stored.Tool then
            for mode in pairs(modes) do
                local tool = table.Copy(stored.Tool[mode])
                tool.SWEP, tool.Weapon, tool.Owner = gun, gun, gun:GetOwner()
                gun.Tool[mode] = tool
                tool:Init()
            end
        end
    end
    if CLIENT then BW.Loader.Modules.spawnmenu:Invalidate() end
end

--- Registers built-in modes before Sandbox copies them into each weapon. Shared. Returns nothing.
function MODULE:Init()
    self:Hook("PreRegisterSWEP", function(_, gun, class)
        if class == "gmod_tool" then register(gun) end
    end)
    self:Hook("OnReloaded", refresh)
    if CLIENT then
        self:Hook("PostDrawTranslucentRenderables", drawStack)
        self:Hook("SpawnMenuClosed", savePin)
    end
    refresh()
end

local function unregister(gun)
    if not gun or not gun.Tool then return end
    for mode in pairs(modes) do
        local tool = gun.Tool[mode]
        if tool and tool.LeftClick == click then gun.Tool[mode] = nil end
    end
end

--- Leaves unrelated modes and their current selections intact on reload. Shared. Returns nothing.
function MODULE:Shutdown()
    if CLIENT then releasePreview() end
    releaseSettings()
    unregister(weapons.GetStored("gmod_tool"))
    for _, gun in ipairs(ents.FindByClass("gmod_tool")) do unregister(gun) end
    if CLIENT then BW.Loader.Modules.spawnmenu:Invalidate() end
end
