---@class BWAdminNet : BWModule # Private administration replies and notifications.
local MODULE = MODULE
MODULE.Name = "Administration Network"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "adminlogs", "admincommands", "adminsettings", "requeststats" }

local receiver

local admin, commands, logs, settings, channel, cfg
local nextRequest, nextSync, searches, queued, reportsDirty
local function send(ply, id, action, data)
    local packed = util.Compress(util.TableToJSON(data))
    if not packed or #packed > 60000 then
        BW.Log.error("[Admin Network]", "Oversized reply", action)
        return
    end
    net.Start(channel)
    net.WriteUInt(id, 16)
    net.WriteString(action)
    net.WriteUInt(#packed, 16)
    net.WriteData(packed, #packed)
    net.Send(ply)
end

local function publicSettings()
    local c = BW.Config
    return { voice = c.VoiceChat.Enabled, radius = c.VoiceChat.MaxDist, spatial = c.VoiceChat.Spatial,
        bunnyhop = c.Movement.BunnyHop, maxdrop = c.Economy.MaxDropAmount }
end

local function colorTag(key, fallback)
    local color = BW.Config.Palette[key] or fallback
    return string.format("<#%02X%02X%02X>", color.r, color.g, color.b)
end

local function actionLine(ply, name, target, fields, options, labels)
    local text = labels.Admin
    local palette, colors = BW.Config.Palette, options.Colors
    local playerColor = colorTag(colors.Player, palette.Teal)
    local actionColor = colorTag(colors.Action, palette.Gray100)
    local argumentColor = colorTag(colors.Argument, palette.Amber)
    local function paint(color, value)
        -- Only server-generated color tags may reach the chat formatter.
        return color .. value:gsub("<#", "< #") .. actionColor
    end
    local template = text.Actions[name] or (target and text.Action or text.GlobalAction)
    local values = {
        actor = paint(playerColor, options.HideActor and text.Staff or ply == admin.Console and text.ConsoleName or ply:Nick()),
        target = target and paint(playerColor, options.HideTarget and text.Anonymous
            or target == BW.TextKeys.Admin.OfflineTarget and text.OfflineTarget or target),
        command = BW.Config.Commands.ChatPrefix .. name,
        reason = "", timeLimit = ""
    }
    for key, value in pairs(fields) do
        if key == "other" then
            values.other = paint(playerColor, options.HideTarget and text.Anonymous or value)
        elseif key == "reason" then
            if not options.HideActor and not options.HideTarget then
                values.reason = string.Interpolate(text.ReasonSuffix, { reason = paint(argumentColor, value) })
            end
        else
            if key == "duration" then
                if type(value) == "number" then value = string.Interpolate(text.Minutes, { minutes = value })
                elseif value == BW.TextKeys.Admin.Forever then value = text.Forever end
            end
            values[key] = paint(argumentColor, value)
            if key == "duration" and value ~= text.Forever then
                values.timeLimit = string.Interpolate(text.TimeLimit, { duration = values[key] })
            end
        end
    end
    if fields.number and template:find("{money}", 1, true) then
        local economy = BW.Config.Economy
        values.money = paint(argumentColor, string.Interpolate(labels.HUD.Balance, {
            currency = economy.Currency, amount = string.Comma(fields.number, economy.Separator)
        }))
    end
    return string.Interpolate(template, values)
end

--- Publishes one privacy-filtered line per successful action or batch. Server only. Returns nothing.
---@param ply Player|table # Authenticated player or the server console identity.
---@param name string # Canonical command without arguments.
---@param target? string # Confirmed nickname or batch summary, absent for global actions.
---@param fields? table # Validated display arguments by kind, omitted for actions without arguments.
function MODULE:Announce(ply, name, target, fields)
    local options = cfg.Announcements
    if not options.Enabled or options.Commands[name] == false then return end
    local recipients = {}
    for _, other in ipairs(player.GetHumans()) do
        if not BW.IsHidden(ply, other) and (options.Audience == "all" or options.Audience == "actor" and other == ply
            or options.Audience == "staff" and admin:Can(other, "actions.read")) then
            local labels = BW.TextFor(other)
            local group = recipients[labels] or {}
            recipients[labels] = group
            group[#group + 1] = other
        end
    end
    for labels, group in pairs(recipients) do
        local line = actionLine(ply, name, target, fields or {}, options, labels)
        send(group, 0, "notice", { line = line:gsub("%c", " ") })
    end
end

--- Sends a single predicted setting to clients after an authorized edit. Server only. Returns nothing.
---@param id string # Registered setting ID.
---@param value number # Validated integer or numeric toggle.
function MODULE:PublishSetting(id, value)
    local current = publicSettings()[id]
    if current == nil then return end
    for _, ply in ipairs(player.GetHumans()) do
        if admin.Accounts[ply] then send(ply, 0, "setting", { [id] = current }) end
    end
end

--- Preserves long UTF-8 chat lines beyond the native usermessage limit. Server only. Returns nothing.
---@param ply Player|table # Private recipient or server console.
---@param line string # Literal status or command result with no trusted chat markup.
function MODULE:Chat(ply, line)
    if #line <= 240 or ply == admin.Console then return ply:ChatPrint(line) end
    send(ply, 0, "notice", { line = line:gsub("<#", "< #"):gsub("%c", " ") })
end

--- Delivers a private ballot, choice receipt or close event. Server only. Returns nothing.
---@param ply Player # Connected human recipient.
---@param data table # Vote snapshot with no other account's choices.
function MODULE:Ballot(ply, data)
    if channel then send(ply, 0, "ballot", data) end
end

--- Coalesces report changes without broadcasting private report contents. Server only. Returns nothing.
function MODULE:ReportsChanged()
    if reportsDirty or not channel or not cfg.Menu then return end
    reportsDirty = true
    self:Timer("Reports", 0.3, 1, function()
        reportsDirty = nil
        local readers = {}
        for _, ply in ipairs(player.GetHumans()) do
            if BW.Loader.Modules.commands:CanRun(ply, "reports") then readers[#readers + 1] = ply end
        end
        if #readers > 0 then send(readers, 0, "dirty", {}) end
    end)
end

--- Opens an authorized page from an explicit player command. Server only. Returns nothing.
---@param ply Player # Authenticated command sender.
---@param section string # Registered admin section selected by server code.
---@param filter? table # Initial log query, omitted for the report queue.
function MODULE:OpenPage(ply, section, filter)
    if cfg.Menu then send(ply, 0, "open", { section = section, filter = filter }) end
end

--- Sends a replacement visibility list on transition only. Server only. Returns nothing.
---@param ply Player # Connected human recipient.
---@param ids table # Session user IDs for roster filtering and translucent rendering.
function MODULE:Visibility(ply, ids)
    if channel and admin.Accounts[ply] then send(ply, 0, "visibility", { ids = ids }) end
end

--- Sends only public badges, own rights, allowed commands and local gameplay settings. Server only. Returns nothing.
---@param ply Player # Authenticated human recipient.
function MODULE:Sync(ply)
    if not cfg or not cfg.Enabled or not IsValid(ply) or ply:IsBot() or not admin.Accounts[ply] then return end
    local roles, access, list = {}, {}, {}
    local own = admin:RoleID(ply)
    for id, role in pairs(admin.Roles) do
        local prefix = role.Prefix
        if prefix == BW.Config.Text.Admin.Prefixes[id] then prefix = BW.TextKeys.Admin.Prefixes[id] end
        roles[id] = {
            Inherits = role.Inherits, Prefix = prefix, PrefixIcon = role.PrefixIcon, PrefixColor = role.PrefixColor,
            SpawnMenu = id == own and role.SpawnMenu or nil
        }
    end
    for key in pairs(admin.Permissions) do
        if admin:Can(ply, key) then access[key] = true end
    end
    local router = BW.Loader.Modules.commands
    local jailed = BW.IsJailed(ply)
    if jailed then
        access["roles.edit"], access["roles.assign"], access["server.edit"] = nil, nil, nil
    end
    for name, spec in pairs(commands.List) do
        local reader = name ~= "claim" and name ~= "resolve" or router:CanRun(ply, "reports")
        if reader and access[spec.permission] and (not jailed and not spec.native or router:CanRun(ply, name))
            and (cfg.Menu or (spec.native or cfg.Autocomplete) and spec.suggest) then list[name] = spec end
    end
    send(ply, 0, "sync", { access = access, roles = roles, commands = list,
        logs = cfg.Menu and logs:Visible(ply) or {}, settings = publicSettings(),
        vanished = BW.Loader.Modules.adminvanish:ForViewer(ply), ballot = BW.Loader.Modules.adminvotes:Snapshot(ply) })
end

--- Coalesces registration changes from a hot-loaded extension. Server only. Returns nothing.
function MODULE:QueueSync()
    if queued or not channel or not cfg.Enabled then return end
    queued = true
    self:Timer("Registry", 0, 1, function(mod)
        --- Timer callbacks receive the module that registered them.
        ---@cast mod BWAdminNet
        queued = false
        for _, ply in ipairs(player.GetHumans()) do mod:Sync(ply) end
    end)
end

local function encodeFlags(value)
    if type(value) == "boolean" then return value and "*" or "-" end
    local flags = {}
    for key, enabled in pairs(value or {}) do flags[#flags + 1] = (enabled and "+" or "-") .. key end
    table.sort(flags)
    return table.concat(flags, " ")
end

local function roleForm(ply, id)
    if not admin:Can(ply, "roles.edit") then return end
    local role = admin.Definitions[id]
    if id ~= "" and not role then return end
    role = role or { Inherits = "user" }
    local drops, pay, menu = role.DeathDrops or {}, role.Payday or {}, role.SpawnMenu or {}
    local color = role.PrefixColor
    if type(color) == "table" then color = string.format("#%02X%02X%02X", color.r, color.g, color.b) end
    local fields = {
        parent = role.Inherits, immunity = role.Immunity, prefix = role.Prefix, icon = role.PrefixIcon,
        color = color or "",
        Money = pay.Money, Karma = pay.Karma, Exp = pay.Exp, percent = drops.MoneyPercent,
        Tools = encodeFlags(menu.Tools), Tabs = encodeFlags(menu.Tabs)
    }
    for _, key in ipairs({ "Weapons", "Money" }) do
        if drops[key] ~= nil then fields["drop" .. key] = drops[key] and "1" or "0" end
    end
    if role.ExtraWeapons then fields.weapons = #role.ExtraWeapons == 0 and "-" or table.concat(role.ExtraWeapons, " ") end
    local permissions, overrides = {}, {}
    local text = BW.TextFor(ply).Admin
    for key, entry in pairs(admin.Permissions) do
        local category = text.Categories[key:match("^logs%.(.+)$")]
        local label = category and string.Interpolate(text.LogPermission, { category = category })
            or BW.Translate(entry.label, ply)
        permissions[key] = { label = label, granted = admin:RoleCan(id == "" and "user" or id, key) }
        if role.Permissions then overrides[key] = role.Permissions[key] end
    end
    return { id = id, fields = fields, permissions = permissions, overrides = overrides }
end

local function sendLogPage(ply, state)
    local id, args = state.id, state.args
    state.id, state.args, state.ready = nil, nil, RealTime() + 0.4
    local data = logs:Page(ply, args)
    if data then send(ply, id, "logs", data)
    else send(ply, id, "error", { message = BW.TextFor(ply).Admin.Invalid }) end
end

-- Keep at most one waiting request per reader. A newer filter supersedes the pending page.
local function requestLogPage(ply, id, args)
    local state = searches[ply]
    if not state then
        state = { ready = 0 }
        searches[ply] = state
    end
    local waiting = state.args ~= nil
    state.id, state.args = id, args
    if waiting then return end
    local delay = state.ready - RealTime()
    if delay <= 0 then return sendLogPage(ply, state) end
    MODULE:Timer("LogPage." .. ply:EntIndex(), delay, 1, function()
        if searches[ply] ~= state then return end
        if not cfg.Enabled or not cfg.Menu or not IsValid(ply) or not ply:IsConnected() or not admin.Accounts[ply] then
            searches[ply] = nil
            return
        end
        sendLogPage(ply, state)
    end)
end

local function dispatch(ply, id, action, args)
    local text = BW.TextFor(ply).Admin
    -- Participation is independent of permission to launch polls or open the F4 staff menu.
    if action == "ballot" then
        if #args == 2 and #args[1] <= 10 and args[1]:match("^[1-9]%d*$") and args[2]:match("^[1-6]$") then
            local vote, choice = tonumber(args[1]), tonumber(args[2])
            if not vote or not choice then return "invalid" end
            BW.Loader.Modules.adminvotes:Cast(ply, vote, choice)
            return
        end
        return "invalid"
    end
    if action == "sync" and #args == 0 then
        if RealTime() >= (nextSync[ply] or 0) then
            nextSync[ply] = RealTime() + 2
            MODULE:Sync(ply)
            return
        end
        return "limited"
    end
    if not cfg.Menu then return "denied" end
    if BW.IsJailed(ply) and action ~= "run" and action ~= "logs" then
        send(ply, id, "error", { message = text.Jailed })
        return "denied"
    end
    local data, problem
    if action == "samples" and #args == 1 then
        local spec, monitor = commands.List.performance, BW.Loader.Modules.antilag
        if not spec or not monitor or not BW.Config.AntiLag.Enabled or not admin:Can(ply, spec.permission) then
            return "denied"
        end
        if #args[1] > 10 or not args[1]:match("^%d+$") then return "invalid" end
        local cursor = tonumber(args[1])
        if cursor > 4294967295 then return "invalid" end
        -- Use the same command cooldown and permission budget as a full report.
        local allowed, reason, outcome = BW.Loader.Modules.commands:Claim(ply, "performance")
        if not allowed then
            if reason then send(ply, id, "error", { message = reason }) end
            return outcome or "denied"
        end
        monitor:Report(ply, false, cursor)
        return "refresh"
    elseif action == "run" and #args == 2 then
        local spec = commands.List[args[1]]
        if spec and admin:Can(ply, spec.permission) and #args[2] <= BW.Config.Commands.MaxBytes then
            ---@type BWCommands # The shared router applies command limits to F4 requests.
            local router = assert(BW.Loader.Modules.commands)
            return router:Execute(ply, args[1], args[2])
        end
    elseif action == "reports" and (#args == 0 or #args == 3 and args[1]:match("^[1-9]%d*$")
        and #args[1] <= 10 and #args[2] <= 10 and #args[3] <= 300) then
        local reports = BW.Loader.Modules.adminreports
        local message
        if #args == 3 then message, problem = reports:Quick(ply, args) end
        data = reports:Page(ply)
        if data then data.message, data.problem = message or nil, problem end
    elseif action == "role" and #args == 1 then
        data = roleForm(ply, args[1])
    elseif action == "save" and #args == 1 + table.Count(text.Fields) and admin:Can(ply, "roles.edit") then
        local fields, index = {}, 2
        for key in SortedPairs(text.Fields) do
            fields[key] = args[index]
            index = index + 1
        end
        if admin:SaveRole(ply, args[1], fields) then
            data = roleForm(ply, args[1])
            if data then data.saved = true end
        else problem = text.InvalidRole end
    elseif action == "settings" and #args == 0 then
        data = settings:List(ply)
    elseif action == "change" and #args == 2 then
        if settings:Change(ply, args[1], args[2]) then data = settings:List(ply) end
    elseif action == "logs" and #args == 5 then
        return requestLogPage(ply, id, args)
    end
    if data then return send(ply, id, action, data) end
    send(ply, id, "error", { message = problem or text.Invalid })
    if not problem then return "denied" end
end

-- Actions are remote administrative operations. World targets are traced or resolved again by the command handler.
local function receive(bits, ply)
    if not cfg.Enabled or not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() or not ply:IsConnected()
        or not admin.Accounts[ply] then return "denied" end
    if bits < 40 or bits > 8192 * 8 or bits % 8 ~= 0 then return "invalid" end
    local now = RealTime()
    -- Permit a short burst when switching tabs, then enforce ten requests per second.
    local nextSlot = math.max(now, nextRequest[ply] or 0)
    if nextSlot - now > 0.21 then return "limited" end
    nextRequest[ply] = nextSlot + 0.1
    local id, action, count = net.ReadUInt(16), net.ReadString(), net.ReadUInt(8)
    local bytes = #action + 4
    if id == 0 or count > 24 or #action > 10 or bytes + count > bits / 8 then return "invalid" end
    local args = {}
    for i = 1, count do
        local value = net.ReadString()
        bytes = bytes + #value + 1
        if bytes > bits / 8 or #value > 4096 or value:find("%c") or not utf8.len(value) then return "invalid" end
        args[i] = value
    end
    if bytes ~= bits / 8 then return "invalid" end
    return dispatch(ply, id, action, args)
end

--- Registers the private request channel after all built-in features. Server only. Returns nothing.
function MODULE:Init()
    cfg = BW.Config.Admin
    if not cfg.Enabled then return end
    admin, commands = BW.Loader.Modules.admin, BW.Loader.Modules.admincommands
    logs, settings = BW.Loader.Modules.adminlogs, BW.Loader.Modules.adminsettings
    channel, nextRequest, nextSync, searches = cfg.Message, {}, {}, {}
    util.AddNetworkString(channel)
    ---@type BWRequestStats # Separates successful performance refreshes from admin actions.
    local stats = assert(BW.Loader.Modules.requeststats)
    receiver = stats:Watch(channel, receive)
    net.Receive(channel, receiver)
    self:Hook("PlayerDisconnected", function(_, ply)
        nextRequest[ply], nextSync[ply], searches[ply] = nil, nil, nil
    end)
    for _, ply in ipairs(player.GetHumans()) do self:Sync(ply) end
end

--- Releases only the current receiver on refresh. Server only. Returns nothing.
function MODULE:Shutdown()
    if channel and net.Receivers[channel:lower()] == receiver then net.Receivers[channel:lower()] = nil end
    channel, queued, reportsDirty = nil, false, nil
end
