---@class BWCommandPlayer : Player # Command sender with the shared notification method.
---@field Notify fun(self: BWCommandPlayer, id: integer, text: string) # Shows feedback only to the sender.

---@class BWCommands : BWModule # Routes chat and console input to one handler per command file.
---@field Files table<string, table> # Canonical file routes with effective options and successfully bound aliases.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Commands"
MODULE.Author = "Brov3r"
MODULE.Dependencies = SERVER and { "notify", "requeststats" } or { "notify" }

local tag = "[Commands]"
local settings, routes, registered, cooldowns
---@type BWRequestStats # Records server-side attempts after resolving aliases and form actions.
local stats
local defaults = {}

--- Formats an authorized command's help for chat, F4 or a usage error. Shared.
---@param spec table # Registered argument schema with the original label and optional native hint.
---@param ply? Player # Intended reader on the server. Defaults to English there and the local language on clients.
---@return string hint # Localized usage with optional arguments in their actual positions.
function MODULE:Hint(spec, ply)
    if spec.native then return BW.Translate(spec.hint, ply) end
    local text, labels = BW.TextFor(ply).Admin, {}
    for i, key in ipairs(spec.args) do labels[i] = "<" .. text.Args[key] .. ">" end
    if spec.optionalDuration then labels[spec.duration] = text.OptionalDuration end
    if spec.optionalReason then labels[#labels] = text.Votes.OptionalReason end
    if spec.args[2] == "view" then labels[2] = text.ViewHint end
    if spec.defaultSelf then labels[1] = text.OptionalPlayer end
    return string.Interpolate(text.CommandHint, {
        args = table.concat(labels, " "), description = BW.Translate(spec.label, ply)
    })
end

-- Use the same argument rules for chat and the original console argument string.
-- Double quotes group a whole argument, including an empty one.
local function parse(raw, limit, draftStart)
    local args, cursor = {}, draftStart or 1
    while true do
        local first = raw:find("%S", cursor)
        if not first then
            if draftStart and #args < limit then return args, #raw + 1, "" end
            return args
        end
        if #args >= limit then return end

        if raw:sub(first, first) == '"' then
            local last = raw:find('"', first + 1, true)
            if draftStart and (not last or last == #raw) then
                return args, first, raw:sub(first + 1, (last or #raw + 1) - 1)
            end
            if not last or raw:sub(last + 1, last + 1):find("%S") then return end
            args[#args + 1] = raw:sub(first + 1, last - 1)
            cursor = last + 1
        else
            local last = raw:find("%s", first) or #raw + 1
            if draftStart and last > #raw then return args, first, raw:sub(first) end
            args[#args + 1] = raw:sub(first, last - 1)
            cursor = last
        end
    end
end

if CLIENT then
    --- Keeps the final token editable, including an unfinished quoted name. Client only.
    ---@param text string # Full unsent chat draft.
    ---@param start integer # One-based byte offset of the space after the command.
    ---@return string[]? args # Completed arguments, or nil for malformed input.
    ---@return integer? first # Byte offset to replace, or nil when no more arguments are accepted.
    ---@return string? query # Current token without quotes, or nil when completion is unavailable.
    function MODULE:DraftArguments(text, start)
        return parse(text, settings.MaxArgs, start)
    end
end

local function isConsole(ply)
    local admin = SERVER and BW.Loader.Modules.admin
    return admin and ply ~= nil and ply == admin.Console
end

--- Checks visibility and execution rights without consuming the cooldown. Shared.
---@param ply Player|table # Authenticated player or the server's private console identity.
---@param name string # Canonical command name or registered alias.
---@return boolean allowed # False for absent routes, rejected permissions or restricted groups.
function MODULE:CanRun(ply, name)
    local entry = routes[name]
    if not entry then return false end
    local options = entry.options
    if isConsole(ply) then
        return entry.prefix == "sv" and options.Console == true and BW.HasAccess(ply, options.Permission, false)
    end
    if not IsValid(ply) or not ply:IsPlayer() then return false end
    if not options.WhileJailed and BW.IsJailed(ply) then return false end
    if options.Permission and not BW.HasAccess(ply, options.Permission, false) then return false end
    return not options.Roles or table.HasValue(options.Roles, BW.RoleID(ply))
end

-- Forms and text commands share a player budget without serializing form fields as commands.
local function budget(ply, name)
    local console = isConsole(ply)
    if not console and (not IsValid(ply) or not ply:IsPlayer()) then return end
    local now = RealTime()
    local key = console and "console" or ply
    local state = cooldowns[key]
    if not state then
        state = { nextAttempt = 0, nextNotice = 0, ready = {} }
        cooldowns[key] = state
    end
    if now < state.nextAttempt then
        if console then BW.Log.warn(tag, "Command rate limit reached") end
        return nil, nil, nil, "commandLimited"
    end
    state.nextAttempt = now + settings.MinInterval

    local options = routes[name].options
    local text = BW.TextFor(ply).Commands
    if not MODULE:CanRun(ply, name) then
        return nil, BW.IsJailed(ply) and BW.TextFor(ply).Admin.Jailed or text.Denied, BW.NotifyType.Error, "denied"
    end

    local remaining = (state.ready[name] or 0) - now
    if remaining > 0 then
        if console or now >= state.nextNotice then
            state.nextNotice = now + 1
            return nil, string.Interpolate(text.Cooldown, {
                command = (console and settings.ConsolePrefix or settings.ChatPrefix) .. name,
                seconds = math.ceil(remaining * 10) / 10
            }), BW.NotifyType.Warning, "commandLimited"
        end
        return nil, nil, nil, "commandLimited"
    end

    return state.ready, now + (options.Cooldown or settings.Cooldown)
end

local function checkAccess(ply, name, refresh)
    local ready, result, category, outcome = budget(ply, name)
    if SERVER and not isConsole(ply) and not (ready and refresh) then
        stats:Command(ply, outcome)
    end
    return ready, result, category, outcome
end

--- Reserves an existing server command's cooldown for a structured form submission. Server only.
---@param ply Player # Authenticated sender supplied by the network receiver.
---@param name string # Canonical server command name chosen by server code.
---@return boolean allowed # True once the command budget has been reserved.
---@return string? problem # Rejection message, absent on success or a silently throttled request.
---@return string? outcome # Network rejection category, absent after a successful reservation.
function MODULE:Claim(ply, name)
    local entry = routes[name]
    if not SERVER or not entry or entry.id ~= name or entry.prefix ~= "sv" then
        return false, BW.TextFor(ply).Commands.Denied, "denied"
    end
    local ready, result, _, outcome = checkAccess(ply, name, name == "performance")
    if not ready then return false, result, outcome end
    ready[name] = result
    return true
end

--- Applies the same permissions and limits regardless of the spelling or input method. Shared.
---@param ply BWCommandPlayer|table # Calling player, local recipient or server console identity.
---@param entry table # Active route with its canonical name, handler and effective options.
---@param raw string # Arguments only, preserving double quotes around names with spaces.
---@param fromChat? boolean # True for chat input, omitted when a player uses the console.
---@param refresh? boolean # True only for an empty Performance form sent by the F4 page.
---@return string? outcome # Rejection or service classification for a form, nil for ordinary execution.
local function dispatch(ply, entry, raw, fromChat, refresh)
    local name = entry.id
    local prefix = isConsole(ply) and settings.ConsolePrefix or settings.ChatPrefix
    local ready, result, category, outcome = checkAccess(ply, name, refresh)
    if not ready then
        if result and category then ply:Notify(category, result) end
        return outcome
    end

    local options = entry.options
    local text, kind = BW.TextFor(ply).Commands, BW.NotifyType
    local args
    if #raw <= settings.MaxBytes and not raw:find("[%z\r\n]") then
        local limit = fromChat == nil and options.ConsoleArgs or options.MaxArgs
        args = parse(raw, math.min(limit or settings.MaxArgs, settings.MaxArgs))
    end
    if not args or #args < (options.MinArgs or 0) then
        ply:Notify(kind.Error, string.Interpolate(text.Arguments, { command = prefix .. name }))
        return "invalid"
    end

    -- The server limits chat traffic. Only the executing realm starts the full cooldown
    -- so a rejected request cannot extend a timer already started in the local console.
    if SERVER and entry.prefix == "cl" then
        net.Start(settings.Message)
        net.WriteString(name)
        net.WriteString(raw)
        net.Send(ply)
        return
    end

    ready[name] = result
    local ok = xpcall(entry.handler, function(err)
        BW.Log.error(tag, entry.file, tostring(err))
    end, ply, args, fromChat == true)
    if not ok and IsValid(ply) then
        ply:Notify(kind.Error, string.Interpolate(text.Failed, { command = prefix .. name }))
    end
    if ok and refresh then return "refresh" end
end

--- Consumes only registered commands, including rejected attempts. Server only.
---@param _ BWCommands # Active registry supplied by the module loader.
---@param ply BWCommandPlayer # Player who sent a public or team chat message.
---@param text string # Original message including its possible command prefix.
---@param teamOnly boolean # Excludes team and faction messages from the public audit.
---@return string? replacement # Empty string hides a recognized command. Nil leaves other messages untouched.
local function onChat(_, ply, text, teamOnly)
    local prefix = settings.ChatPrefix
    local moderation = BW.Loader.Modules.adminmoderation
    if text:sub(1, #prefix) ~= prefix then
        if moderation and moderation:Muted(ply, "mute") then return "" end
        local logs = BW.Loader.Modules.adminlogs
        if logs and not teamOnly then logs:Record("chat", ply, nil, text) end
        return
    end
    local name, raw = text:sub(#prefix + 1):match("^(%S+)%s*(.*)$")
    local entry = name and routes[name:lower()]
    if not entry then
        if moderation and moderation:Muted(ply, "mute") then return "" end
        return
    end
    dispatch(ply, entry, raw, true)
    return ""
end

local function onConsole(ply, command, _, raw)
    local entry = registered[command:lower()]
    if not entry then return end
    -- Never infer console authority from a missing, disconnected or invalid player.
    if SERVER and ply ~= nil and ply == NULL then
        local admin = BW.Loader.Modules.admin
        if not admin or not BW.Config.Admin.Enabled or entry.options.Console ~= true then
            BW.Log.warn(tag, command, "requires a player")
            return
        end
        ply = admin.Console
    end
    dispatch(ply, entry, raw)
end

local function receive()
    local name, raw = net.ReadString(), net.ReadString()
    local entry = routes[name]
    -- Never execute a console string or forward the received name back to the server.
    if entry and entry.prefix == "cl" and entry.id == name then
        local ply = LocalPlayer()
        --- The notify dependency installs the same feedback method on both realms.
        ---@cast ply BWCommandPlayer
        dispatch(ply, entry, raw, true)
    end
end

local function register(name, entry)
    if type(name) ~= "string" or not name:match("^[a-z0-9_%-]+$") then
        BW.Log.warn(tag, "Invalid command name in", entry.file, name)
        return
    end
    if routes[name] then
        BW.Log.warn(tag, "Name already used", name, "in", entry.file, "and", routes[name].file)
        return
    end

    local console = settings.ConsolePrefix .. name
    if SERVER and entry.prefix == "cl" then
        routes[name] = entry
        return
    end
    if concommand.GetTable()[console] or ConVarExists(console) then
        BW.Log.warn(tag, "Console name already used", console, "in", entry.file)
        return
    end
    routes[name], registered[console] = entry, entry
    concommand.Add(console, onConsole)
end

--- Binds one server handler to chat and console without replacing existing commands. Server only.
---@param name string # Canonical lowercase command.
---@param options table # Permission, cooldown, argument bounds and optional aliases.
---@param handler function # Receives the player, parsed argument array and chat flag.
---@return function? remove # Cleanup callback, nil if the canonical name is occupied.
---@return table? aliases # Successfully registered aliases, absent on failure.
function MODULE:Register(name, options, handler)
    if not SERVER then return end
    local entry = { id = name, file = name, prefix = "sv", handler = handler, options = options }
    register(name, entry)
    if routes[name] ~= entry then return end
    local aliases = {}
    for _, alias in ipairs(options.Aliases or {}) do
        if not routes[alias] then
            register(alias, entry)
            if routes[alias] == entry then aliases[#aliases + 1] = alias end
        end
    end
    return function()
        for key, route in pairs(routes) do
            if route == entry then
                local console = settings.ConsolePrefix .. key
                if concommand.GetTable()[console] == onConsole then concommand.Remove(console) end
                registered[console], routes[key] = nil, nil
            end
        end
    end, aliases
end

--- Dispatches an authorized form through the same parser, realm and cooldown as chat. Server only.
---@param ply Player # Authenticated form sender.
---@param name string # Canonical command name from the server's command catalog.
---@param raw string # Arguments only, never executed as a console line.
---@return string? outcome # Rejection or service classification, nil for an ordinary command.
function MODULE:Execute(ply, name, raw)
    local entry = routes[name]
    if not SERVER or not entry or entry.id ~= name then return "denied" end
    return dispatch(ply, entry, raw, false, name == "performance" and raw == "")
end

local function fileRoute(entry)
    local admin = BW.Config.Admin
    local override = admin.Enabled and admin.Commands[entry.id] or defaults
    if override.Enabled == false or override.Provider and override.Provider ~= MODULE.ID then return end
    -- Keep loader records and shared command settings free of per-activation permissions.
    local options = table.Copy(settings.Options[entry.id] or defaults)
    local permission
    if admin.Enabled and not options.Permission then
        permission = "cmd." .. entry.id
        options.Permission = permission
    end
    options.Cooldown = override.Cooldown or options.Cooldown
    options.Aliases = override.Aliases or options.Aliases
    return {
        id = entry.id, file = entry.file, prefix = entry.prefix, handler = entry.handler,
        options = options, permission = permission, aliases = {}
    }
end

--- Binds canonical names before aliases so a shortcut cannot shadow a command. Shared. Returns nothing.
function MODULE:Init()
    settings = BW.Config.Commands
    routes, registered, self.Files = {}, {}, {}
    self.State.cooldowns = self.State.cooldowns or {}
    cooldowns = self.State.cooldowns
    assert(settings.ChatPrefix ~= "" and not settings.ChatPrefix:find("%s"), "Invalid chat prefix")
    assert(settings.ConsolePrefix:match("^[a-z][a-z0-9_]*$"), "Invalid console prefix")
    assert(settings.MinInterval > 0 and settings.Cooldown >= 0, "Invalid command intervals")
    assert(settings.MaxBytes > 0 and settings.MaxBytes <= 4096 and settings.MaxArgs > 0, "Invalid command limits")

    local files = {}
    for _, entry in pairs(BW.Loader.Files) do
        if entry.owner == self.ID and (entry.prefix == "cl" or SERVER and entry.prefix == "sv") then
            if entry.handler or SERVER and entry.prefix == "cl" then
                local route = fileRoute(entry)
                if route then files[#files + 1] = route end
            end
        end
    end
    table.sort(files, function(a, b) return a.file < b.file end)
    for _, entry in ipairs(files) do register(entry.id, entry) end
    for _, entry in ipairs(files) do
        if routes[entry.id] == entry then
            self.Files[entry.id] = entry
            for _, alias in ipairs(entry.options.Aliases or defaults) do
                if not routes[alias] then
                    register(alias, entry)
                    if routes[alias] == entry then entry.aliases[#entry.aliases + 1] = alias end
                end
            end
        end
    end

    if SERVER then
        stats = assert(BW.Loader.Modules.requeststats)
        util.AddNetworkString(settings.Message)
        self:Hook("PlayerSay", onChat)
        self:Hook("PlayerDisconnected", function(_, ply) cooldowns[ply] = nil end)
    else
        net.Receive(settings.Message, receive)
    end
end

--- Removes only bindings still owned by this registry. Shared. Returns nothing.
function MODULE:Shutdown()
    for name in pairs(registered) do
        if concommand.GetTable()[name] == onConsole then concommand.Remove(name) end
    end
    if CLIENT then
        local key = settings.Message:lower()
        if net.Receivers[key] == receive then net.Receivers[key] = nil end
    end
end
