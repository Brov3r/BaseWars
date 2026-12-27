---@class BWCommandPlayer : Player # Command sender with the shared notification method.
---@field Notify fun(self: BWCommandPlayer, id: integer, text: string) # Shows feedback only to the sender.

---@class BWCommands : BWModule # Routes chat and console input to one handler per command file.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Commands"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "notify" }

local tag = "[Commands]"
local settings, routes, registered, cooldowns
local defaults = {}

-- Use the same argument rules for chat and the original console argument string.
-- Double quotes group a whole argument, including an empty one.
local function parse(raw, limit)
    local args, cursor = {}, 1
    while true do
        local first = raw:find("%S", cursor)
        if not first then return args end
        if #args >= limit then return end

        if raw:sub(first, first) == '"' then
            local last = raw:find('"', first + 1, true)
            if not last or raw:sub(last + 1, last + 1):find("%S") then return end
            args[#args + 1] = raw:sub(first + 1, last - 1)
            cursor = last + 1
        else
            local last = raw:find("%s", first) or #raw + 1
            args[#args + 1] = raw:sub(first, last - 1)
            cursor = last
        end
    end
end

-- Forms and text commands share a player budget without serializing form fields as commands.
local function checkAccess(ply, name)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    local now = RealTime()
    local state = cooldowns[ply]
    if not state then
        state = { nextAttempt = 0, nextNotice = 0, ready = {} }
        cooldowns[ply] = state
    end
    if now < state.nextAttempt then return end
    state.nextAttempt = now + settings.MinInterval

    local options = settings.Options[name] or defaults
    local text = BW.Config.Text.Commands
    if options.Roles and not table.HasValue(options.Roles, ply:GetUserGroup()) then
        return nil, text.Denied, BW.NotifyType.Error
    end

    local remaining = (state.ready[name] or 0) - now
    if remaining > 0 then
        if now >= state.nextNotice then
            state.nextNotice = now + 1
            return nil, string.Interpolate(text.Cooldown, {
                command = settings.ChatPrefix .. name, seconds = math.ceil(remaining * 10) / 10
            }), BW.NotifyType.Warning
        end
        return
    end

    return state.ready, now + (options.Cooldown or settings.Cooldown)
end

--- Reserves an existing server command's cooldown for a structured form submission. Server only.
---@param ply Player # Authenticated sender supplied by the network receiver.
---@param name string # Canonical server command name chosen by server code.
---@return boolean allowed # True once the command budget has been reserved.
---@return string? problem # Rejection message, absent on success or a silently throttled request.
function MODULE:Claim(ply, name)
    local entry = routes[name]
    if not SERVER or not entry or entry.id ~= name or entry.prefix ~= "sv" then
        return false, BW.Config.Text.Commands.Denied
    end
    local ready, result = checkAccess(ply, name)
    if not ready then return false, result end
    ready[name] = result
    return true
end

--- Applies the same permissions and limits regardless of the spelling or input method. Shared. Returns nothing.
---@param ply BWCommandPlayer # Calling player or the local recipient of a client command.
---@param entry BWLoaderFile # Registered handler file, identified by its canonical filename.
---@param raw string # Arguments only, preserving double quotes around names with spaces.
---@param fromChat? boolean # True for chat input, omitted when a player uses the console.
local function dispatch(ply, entry, raw, fromChat)
    local name = entry.id
    local ready, result, category = checkAccess(ply, name)
    if not ready then
        if result and category then ply:Notify(category, result) end
        return
    end

    local options = settings.Options[name] or defaults
    local text, kind = BW.Config.Text.Commands, BW.NotifyType
    local args
    if #raw <= settings.MaxBytes and not raw:find("[%z\r\n]") then
        args = parse(raw, math.min(options.MaxArgs or settings.MaxArgs, settings.MaxArgs))
    end
    if not args or #args < (options.MinArgs or 0) then
        ply:Notify(kind.Error, string.Interpolate(text.Arguments, { command = settings.ChatPrefix .. name }))
        return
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
        ply:Notify(kind.Error, string.Interpolate(text.Failed, { command = settings.ChatPrefix .. name }))
    end
end

--- Consumes only registered commands, including rejected attempts. Server only.
---@param _ BWCommands # Active registry supplied by the module loader.
---@param ply BWCommandPlayer # Player who sent a public or team chat message.
---@param text string # Original message including its possible command prefix.
---@return string? replacement # Empty string hides a recognized command. Nil leaves other messages untouched.
local function onChat(_, ply, text)
    local prefix = settings.ChatPrefix
    if text:sub(1, #prefix) ~= prefix then return end
    local name, raw = text:sub(#prefix + 1):match("^(%S+)%s*(.*)$")
    local entry = name and routes[name:lower()]
    if not entry then return end
    dispatch(ply, entry, raw, true)
    return ""
end

local function onConsole(ply, command, _, raw)
    local entry = registered[command:lower()]
    if entry then dispatch(ply, entry, raw) end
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

--- Binds canonical names before aliases so a shortcut cannot shadow a command. Shared. Returns nothing.
function MODULE:Init()
    settings = BW.Config.Commands
    routes, registered = {}, {}
    self.State.cooldowns = self.State.cooldowns or {}
    cooldowns = self.State.cooldowns
    assert(settings.ChatPrefix ~= "" and not settings.ChatPrefix:find("%s"), "Invalid chat prefix")
    assert(settings.ConsolePrefix:match("^[a-z][a-z0-9_]*$"), "Invalid console prefix")
    assert(settings.MinInterval > 0 and settings.Cooldown >= 0, "Invalid command intervals")
    assert(settings.MaxBytes > 0 and settings.MaxBytes <= 4096 and settings.MaxArgs > 0, "Invalid command limits")

    local files = {}
    for _, entry in pairs(BW.Loader.Files) do
        if entry.owner == self.ID and (entry.prefix == "cl" or SERVER and entry.prefix == "sv") then
            if entry.handler or SERVER and entry.prefix == "cl" then files[#files + 1] = entry end
        end
    end
    table.sort(files, function(a, b) return a.file < b.file end)
    for _, entry in ipairs(files) do register(entry.id, entry) end
    for _, entry in ipairs(files) do
        local options = settings.Options[entry.id]
        if routes[entry.id] == entry and options and options.Aliases then
            for _, alias in ipairs(options.Aliases) do register(alias, entry) end
        end
    end

    if SERVER then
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
