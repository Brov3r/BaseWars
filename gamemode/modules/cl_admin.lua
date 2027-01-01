---@class BWClientAdmin : BWModule # Role visibility, permissions and administration requests on the client.
---@field Roles table<string, table> # Replicated role definitions by ID.
---@field Hidden table<integer, boolean> # Hidden players by current user ID.
---@field Translucent table<integer, boolean> # Players shown as translucent to staff.
local MODULE = MODULE
MODULE.Name = "Administration"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "commands", "menu", "chatformat", "adminvote" }

local cfg, menu, channel, page, originals
local badges = {}

local function apply(values)
    local c = BW.Config
    if values.voice ~= nil then c.VoiceChat.Enabled = values.voice end
    if values.radius then c.VoiceChat.MaxDist = values.radius end
    if values.spatial ~= nil then c.VoiceChat.Spatial = values.spatial end
    if values.bunnyhop ~= nil then c.Movement.BunnyHop = values.bunnyhop end
    if values.maxdrop then c.Economy.MaxDropAmount = values.maxdrop end
end

--- Reads a private server-issued capability for presentation. Client only.
---@param ply Player # Only LocalPlayer has a capability snapshot.
---@param permission string # Registered permission.
---@return boolean allowed # False before synchronization or for other players.
function MODULE:Can(ply, permission)
    return ply == LocalPlayer() and self.Access[permission] == true
end

--- Sends a bounded list of strings. Client only. Returns nothing.
---@param panel? BWAdminPage # Page awaiting the response, omitted for synchronization and commands.
---@param action string # Registered request type.
---@param args? table # Ordered arguments, omitted for an empty request.
function MODULE:Send(panel, action, args)
    if not cfg.Enabled or not IsValid(LocalPlayer()) then return end
    self.State.sequence = (self.State.sequence or 0) % 65535 + 1
    if panel then
        panel.Request = self.State.sequence
        panel.Deadline = RealTime() + 6
        panel.Message = BW.Config.Text.Admin.Loading
    end
    net.Start(channel)
    net.WriteUInt(self.State.sequence, 16)
    net.WriteString(action)
    net.WriteUInt(args and #args or 0, 8)
    if args then
        for _, arg in ipairs(args) do net.WriteString(tostring(arg)) end
    end
    net.SendToServer()
end

local function visibility(ids)
    local hidden, translucent = {}, {}
    local me = LocalPlayer()
    for _, uid in ipairs(ids) do
        if MODULE.Access["vanish.see"] or IsValid(me) and me:UserID() == uid then
            translucent[uid] = true
        else hidden[uid] = true end
    end
    MODULE.Translucent = translucent
    local previous = MODULE.Hidden
    if next(previous) == nil and next(hidden) == nil then return end
    MODULE.Hidden = hidden
    if IsValid(page) and (page.Section == "admin.commands" or page.Section == "admin.roles") then
        page:Activate(page.Window, page.Section, MODULE)
    end
    local props = BW.Loader.Modules.proppermissions
    --- The client loads the sharing menu for the proppermissions ID.
    ---@cast props BWPropMenu
    if props then props:RefreshRoster() end
end

--- Rebuilds cached tooltips from the authorized command schemas. Client only. Returns nothing.
function MODULE:RefreshLabels()
    local router = BW.Loader.Modules.commands
    for _, spec in pairs(self.Commands) do
        spec.labelKey = spec.labelKey or spec.label
        spec.hintKey = spec.hintKey or spec.hint
        spec.label, spec.hint = spec.labelKey, spec.hintKey
        spec.hint = router:Hint(spec)
        spec.label = BW.Translate(spec.labelKey)
    end
    for id in pairs(self.Logs) do
        self.Logs[id] = BW.Config.Text.Admin.Categories[id] or self.Logs[id]
    end
end

local function sync(data)
    local changed = false
    for key in pairs(MODULE.Access) do if not data.access[key] then changed = true end end
    for key in pairs(data.access) do if not MODULE.Access[key] then changed = true end end
    for key in pairs(MODULE.Commands) do if not data.commands[key] then changed = true end end
    for key in pairs(data.commands) do if not MODULE.Commands[key] then changed = true end end
    for _, role in pairs(data.roles) do
        local path = role.PrefixIcon
        if path and path:match("^icon16/[a-z0-9_]+%.png$") then
            badges[path] = badges[path] or Material(path, "smooth")
            role.Badge = badges[path]
        end
        local color = role.PrefixColor
        if type(color) == "table" then role.PrefixColor = Color(color.r, color.g, color.b, color.a) end
    end
    if changed and MODULE.Roles then menu:Invalidate() end
    MODULE.Access, MODULE.Roles, MODULE.Commands, MODULE.Logs = data.access, data.roles, data.commands, data.logs
    MODULE:RefreshLabels()
    visibility(data.vanished or {})
    local votes = BW.Loader.Modules.adminvote
    if votes then votes:Display(data.ballot) end
    apply(data.settings)
    local spawn = BW.Loader.Modules.spawnmenu
    if spawn then spawn:Invalidate() end
end

local function receive()
    local id, action = net.ReadUInt(16), net.ReadString()
    local bytes = net.ReadUInt(16)
    local raw = util.Decompress(net.ReadData(bytes), 512 * 1024)
    local data = raw and util.JSONToTable(raw, false, true)
    if not data then BW.Log.error("[Admin UI]", "Invalid reply", action) return end
    if action == "sync" then return sync(data) end
    if action == "ballot" then return BW.Loader.Modules.adminvote:Display(data) end
    if action == "open" and cfg.Menu then
        MODULE.InitialFilter = data.filter
        local opened = menu:OpenSection(data.section)
        MODULE.InitialFilter = nil
        if not opened then LocalPlayer():ChatPrint(BW.Config.Text.Admin.Invalid) end
        return
    end
    if action == "visibility" then return visibility(data.ids) end
    if action == "dirty" then
        if IsValid(page) and page.Section == "admin.reports" then page.ReportsDirty = true end
        return
    end
    if action == "setting" then return apply(data) end
    if action == "notice" then
        local parts = BW.Loader.Modules.chatformat:Parse(data.line)
        if not parts then return end
        local box = BW.Loader.Modules.chatbox
        if box then box:PrintNotice(parts) else chat.AddText(unpack(parts)) end
        return
    end
    if IsValid(page) and page.Request == id then page:Result(action, data)
    elseif action == "error" then LocalPlayer():Notify(BW.NotifyType.Error, data.message) end
end

local function open(panel, window, id)
    page = panel
    panel:Activate(window, id, MODULE)
end

local function request()
    if util.NetworkStringToID(channel) ~= 0 then MODULE:Send(nil, "sync") end
end

--- Registers private role-filtered tabs and requests the initial capability list. Client only. Returns nothing.
function MODULE:Init()
    cfg, menu = BW.Config.Admin, BW.Loader.Modules.menu
    self.Hidden, self.Translucent = {}, {}
    self.Access, self.Commands, self.Logs, self.Roles = {}, {}, {}, nil
    if not cfg.Enabled then return end
    local c = BW.Config
    originals = { voice = c.VoiceChat.Enabled, radius = c.VoiceChat.MaxDist, spatial = c.VoiceChat.Spatial,
        bunnyhop = c.Movement.BunnyHop, maxdrop = c.Economy.MaxDropAmount, config = c }
    channel = cfg.Message
    local blends = {}
    self:Hook("PrePlayerDraw", function(mod, ply)
        if mod.Hidden[ply:UserID()] then return true end
        if mod.Translucent[ply:UserID()] then
            blends[ply] = render.GetBlend()
            render.SetBlend(blends[ply] * 0.4)
        end
    end)
    self:Hook("PostPlayerDraw", function(_, ply)
        if not blends[ply] then return end
        render.SetBlend(blends[ply])
        blends[ply] = nil
    end)
    self:Hook("PlayerFootstep", function(mod, ply)
        if mod.Hidden[ply:UserID()] or mod.Translucent[ply:UserID()] then return true end
    end)
    net.Receive(channel, receive)
    self:Hook("InitPostEntity", request)
    if IsValid(LocalPlayer()) then request() end
    if not cfg.Menu then return end
    local t = BW.TextKeys.Admin
    menu:RegisterCategory("admin", {
        Label = t.Title, Icon = "icon16/shield.png", Order = 250,
        Tabs = {
            { ID = "admin.commands", Label = t.Commands, Icon = "icon16/application_osx_terminal.png",
                Panel = "BWAdminPage", Open = open, Enabled = function() return next(self.Commands) ~= nil end },
            { ID = "admin.reports", Label = t.Reports.Title, Icon = "icon16/flag_red.png", Panel = "BWAdminPage", Open = open,
                Enabled = function() return self.Access["reports.read"] and self.Commands.reports ~= nil end },
            { ID = "admin.logs", Label = t.Logs, Icon = "icon16/book_open.png", Panel = "BWAdminPage", Open = open,
                Enabled = function() return next(self.Logs) ~= nil end },
            { ID = "admin.settings", Label = t.Settings, Icon = "icon16/server_edit.png", Panel = "BWAdminPage", Open = open,
                Enabled = function() return self.Access["server.edit"] end },
            { ID = "admin.roles", Label = t.Roles, Icon = "icon16/group_key.png", Panel = "BWAdminPage", Open = open,
                Enabled = function() return self.Access["roles.edit"] or self.Access["roles.assign"] end }
        }
    })
end

--- Discards stale page callbacks and local overrides. Client only. Returns nothing.
function MODULE:Shutdown()
    if menu then menu:UnregisterCategory("admin") end
    if channel and net.Receivers[channel:lower()] == receive then net.Receivers[channel:lower()] = nil end
    if originals and originals.config == BW.Config then apply(originals) end
    page, originals = nil, nil
end
