---@class BWAdminCommands : BWModule # Command definitions and argument validation.
---@field List table<string, table> # Effective command definitions by name.
---@field Bindings table<string, table> # Removal callbacks owned by registered commands.
local MODULE = MODULE
MODULE.Name = "Admin Commands"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "admin", "adminactions", "adminmoderation", "adminphysgun", "adminvanish", "adminreports", "adminvotes" }

local admin, router, t
---@param ply Player|table # Requesting player or server console.
---@param token string # Player selector, name, user ID or SteamID64.
---@return Player? target # A unique connected player, absent on ambiguous or invalid input.
local function playerMatch(ply, token)
    if ply == admin.Console and (token == "^" or token == "@") then return end
    if token == "^" then return ply end
    if token == "@" then
        local ent = ply:GetEyeTrace().Entity
        if ent and IsValid(ent) and ent:IsPlayer() then
            --- The aim selector accepts only live player entities.
            ---@cast ent Player
            return ent
        end
        return
    end
    if token:match("^#%d+$") then
        local id = tonumber(token:sub(2))
        if not id or id > 2147483647 then return end
        local other = Player(id)
        if IsValid(other) and other:UserID() == id then return other end
        return
    end
    if #token == 17 and token:match("^%d+$") then
        local other = player.GetBySteamID64(token)
        --- SteamID64 lookup returns false when no player is connected.
        ---@cast other Player|false
        if other and IsValid(other) then return other end
        return
    end
    local match, exact, count, hits = nil, nil, 0, 0
    token = token:lower()
    for _, other in player.Iterator() do
        local name = other:Nick():lower()
        if name == token then exact, hits = other, hits + 1 end
        if name:find(token, 1, true) then match, count = other, count + 1 end
    end
    if hits == 1 then return exact end
    if count == 1 then return match end
end

local units = { y = 31536000, w = 604800, d = 86400, h = 3600, m = 60, s = 1 }

--- Parses a complete duration with optional whitespace between units. Server only.
---@param value string # Unsuffixed minutes or a sequence such as 1w2d 3h.
---@return integer? seconds # Zero for an explicit permanent duration, nil for malformed or excessive input.
function MODULE:ParseDuration(value)
    if type(value) ~= "string" or #value > 80 then return end
    local limit = BW.Config.Admin.MaxDuration
    if value:match("^%d+$") then
        local n = tonumber(value) * 60
        if n <= limit then return n end
        return
    end
    local total, cursor = 0, 1
    value = value:lower()
    while cursor <= #value do
        local start, last, amount, unit = value:find("(%d+)([ywdhms])%s*", cursor)
        if start ~= cursor then return end
        total, cursor = total + tonumber(amount) * units[unit], last + 1
        if total > limit then return end
    end
    if total > 0 then return total end
end

local function argument(ply, kind, value)
    local t = BW.TextFor(ply).Admin
    if value == "" or value:find("%c") or not utf8.len(value) then return end
    if kind == "text" or kind == "reason" or kind == "poll" then
        if #value <= 300 and value:find("%S") then return value end
    elseif kind == "duration" then
        return MODULE:ParseDuration(value), t.InvalidTime
    elseif kind == "view" then
        if value == "eyes" or value == "chase" then return value end
    elseif kind == "ticket" then
        if value:match("^#?[1-9]%d*$") and #value <= 10 then return tonumber(value:match("%d+")) end
    elseif kind == "number" or kind == "warning" then
        if not value:match("^%-?%d+$") then return end
        local n = tonumber(value)
        if n and math.abs(n) <= 9007199254740991 then return n end
    elseif kind == "weapon" then
        if table.HasValue(BW.Config.Admin.Weapons, value) then return value end
    elseif kind == "role" then
        if admin.Roles[value] then return value end
    elseif kind == "map" then
        if value:match("^[%w_%-]+$") and file.Exists("maps/" .. value .. ".bsp", "GAME") then return value end
    elseif kind == "steam" or kind == "account" and #value == 17 and value:match("^%d+$") then
        if admin:CanTarget(ply, value) then return value end
        return nil, t.Denied
    else
        if value == "*" then return nil, t.Invalid end
        local other = playerMatch(ply, value)
        if not other or not IsValid(other) or BW.IsHidden(other, ply) then return nil, t.NoTarget end
        if kind == "any" or kind == "self" and other == ply or admin:CanTarget(ply, other) then return other end
        return nil, t.Denied
    end
end

local function single(ply, name, spec, handler, args)
    local t = BW.TextFor(ply).Admin
    local parsed = {}
    for i, kind in ipairs(spec.args) do
        local value = args[i]
        if kind == "text" or kind == "reason" or kind == "poll" then value = table.concat(args, " ", i) end
        local item, err = argument(ply, kind, value)
        if item == nil then
            return nil, err or string.Interpolate(t.Usage, {
                usage = (ply == admin.Console and BW.Config.Commands.ConsolePrefix or BW.Config.Commands.ChatPrefix)
                    .. name .. " " .. router:Hint(spec, ply)
            })
        end
        parsed[i] = item
    end
    local target, display = parsed[1], nil
    if isentity(target) then
        display = target:Nick()
        target = admin.Accounts[target] and admin.Accounts[target].key
    elseif spec.args[1] == "steam" or spec.args[1] == "account" then
        local online = player.GetBySteamID64(target)
        --- SteamID64 lookup returns false when no player is connected.
        ---@cast online Player|false
        display = online and IsValid(online) and online:Nick() or BW.TextKeys.Admin.OfflineTarget
    else target = nil end
    local result, problem = handler(ply, unpack(parsed))
    -- Some handlers forward internal database errors. Only localized message keys are safe to display.
    if not result then return nil, type(t[problem]) == "string" and t[problem] or t.Invalid end
    if spec.audit then
        local detail = name
        for i, arg in ipairs(args) do
            if i > 1 or not target then detail = detail .. " " .. arg end
        end
        admin:Log("admin", ply, target, detail)
    end
    return result, nil, display, parsed
end

local function announce(ply, name, spec, target, parsed, args)
    local gateway = BW.Loader.Modules.adminnet
    if not gateway or not spec.announce or ply ~= admin.Console and not IsValid(ply) then return end
    -- Never publish raw target selectors, account IDs or the contents of chat commands.
    local fields = {}
    for i, kind in ipairs(spec.args) do
        local value = parsed[i]
        if kind == "other" then
            fields.other = value:Nick()
        elseif kind == "duration" then
            if value == 0 then fields.duration = BW.TextKeys.Admin.Forever
            elseif args[i]:match("^%d+$") then fields.duration = value / 60
            else fields.duration = args[i] end
        elseif kind == "number" or kind == "warning" then
            fields[kind] = string.format("%.0f", value)
        elseif kind == "role" or kind == "weapon" or kind == "map" or kind == "reason" then
            fields[kind] = value
        end
    end
    gateway:Announce(ply, name, target, fields)
end

local function execute(ply, name, spec, handler, args)
    local t = BW.TextFor(ply).Admin
    -- Preserve the existing target + duration form when the camera is omitted.
    if spec.args[2] == "view" and (not args[2] or args[2]:match("^%d")) then table.insert(args, 2, "chase") end
    -- Only an omitted argument defaults to the caller. Never retry a failed lookup on the caller.
    if spec.defaultSelf then
        local omitted = #args == #spec.args - 1
        if spec.optionalDuration then
            -- /god, /god 1h 30m and /god <player> [duration] share one form.
            omitted = #args == 0 or ply ~= admin.Console and MODULE:ParseDuration(table.concat(args, " ")) ~= nil
        end
        if omitted then
            if ply == admin.Console then return ply:Notify(BW.NotifyType.Error, t.NoTarget) end
            table.insert(args, 1, "^")
        end
    end
    local index = spec.duration
    if spec.optionalDuration then
        if index == #spec.args then
            if not args[index] then args[index] = "0" end
        elseif not args[index] or not args[index]:match("^[%d%+%-%.]") then
            -- A reason may follow the target directly. Reject malformed numeric durations instead of banning forever.
            table.insert(args, index, spec.defaultTime or "0")
        end
    end
    if index and (#args > #spec.args or spec.optionalReason and #args == #spec.args) then
        while args[index + 1] and args[index + 1]:lower():match("^%d+[ywdhms]") do
            args[index] = args[index] .. " " .. table.remove(args, index + 1)
        end
        if #args < #spec.args and not spec.optionalReason or index == #spec.args and #args > index then
            return ply:Notify(BW.NotifyType.Error, t.InvalidTime)
        end
    end
    if spec.optionalReason and not args[#spec.args] then args[#spec.args] = spec.optionalReason end
    if spec.multi and (args[1] == "*" or args[1]:sub(1, 1) == "#" and args[1]:find(",", 1, true)) then
        local ids, seen = {}, {}
        if args[1] == "*" then
            for _, other in player.Iterator() do ids[#ids + 1] = "#" .. other:UserID() end
        else
            -- Validate the complete selection before any side effects.
            for token in (args[1] .. ","):gmatch("(.-),") do
                if not token:match("^#[1-9]%d*$") or #token > 11 or seen[token] or #ids >= spec.multi then
                    return ply:Notify(BW.NotifyType.Error, t.Invalid)
                end
                seen[token], ids[#ids + 1] = true, token
            end
        end
        local done, names, parsed = 0, {}, nil
        for _, token in ipairs(ids) do
            if not admin:Can(ply, spec.permission) then break end
            args[1] = token
            local ok, _, display, values = single(ply, name, spec, handler, args)
            if ok then
                parsed = parsed or values
                done = done + 1
                if done <= 2 then names[done] = display end
            end
        end
        if ply == admin.Console or IsValid(ply) then
            if done > 0 then
                local summary = table.concat(names, ", ")
                if done > 2 then summary = string.Interpolate(t.MoreTargets, { names = summary, count = done - 2 }) end
                announce(ply, name, spec, summary, parsed, args)
            end
            if done < #ids or ply == admin.Console then
                local message = string.Interpolate(t.Batch, { command = name, done = done, total = #ids, skipped = #ids - done })
                if ply == admin.Console then ply:ChatPrint(message) else ply:Notify(BW.NotifyType.Warning, message) end
            end
        end
        return
    end
    local result, err, display, parsed = single(ply, name, spec, handler, args)
    if ply ~= admin.Console and not IsValid(ply) then return end
    if err then return ply:Notify(BW.NotifyType.Error, err) end
    announce(ply, name, spec, display, parsed, args)
    if type(result) == "string" then
        if result ~= "" then BW.Loader.Modules.adminnet:Chat(ply, result) end
    elseif ply == admin.Console then
        BW.Log.success(BW.Config.Commands.ConsolePrefix .. name, display or "")
    end
end

---@class BWAdminCommand # Server definition returned by commands/admin/sv_<name>.lua after dependencies start.
---@field Role string # Default role for the generated permission. Admin.DefaultGrants can include other staff.
---@field Args? string # Space-separated argument keys. Leading self defaults to the caller with fixed trailing fields.
---@field Run function # Receives actor and validated arguments. Return true, private chat text or false with an optional Text.Admin key.
---@field Console? boolean # Opt into server console and RCON. Run must also accept modules.admin.Console in place of a player.
---@field WhileJailed? boolean # Allow this informational or communication command during confinement.
---@field Label? string # Description from BW.Config.Text. Defaults to Text.Admin.Help[name].
---@field Permission? string # Existing permission to reuse instead of generating cmd.<name>.
---@field Provider? string # Provider ID for a file backed by a specific module. Defaults to the registry owner.
---@field Aliases? string[] # Chat and console shortcuts sharing the canonical cooldown.
---@field Cooldown? number # Seconds between executions, default 0.75.
---@field Multi? boolean # Accept several first targets or * and run once for each authorized target.
---@field OptionalDuration? boolean # Allow omission at the end or before a reason. The handler receives zero for no expiry.
---@field DefaultTime? string # Duration token substituted before an omitted trailing reason.
---@field OptionalReason? string # Localized fallback when a trailing reason is omitted.
---@field Column? string # Text.Admin.Columns key for extra player information in F4.
---@field Audit? boolean # Set false to skip staff audit entries. User commands never create them.
---@field Announce? boolean # Set false to skip public action messages. User commands are always silent.
---@field Suggest? boolean # Set false to omit this command from chat completion.

--- Registers a typed action for chat, console and F4. Call Unregister in the owner's Shutdown. Server only.
--- Files use the filename as the command name and receive BW.Loader.Modules in their factory.
--- For example, see commands/admin/sv_heal.lua. Extensions can also use Register(self, name, definition).
--- Use target for protected actions, self to also allow the caller, or any for unrestricted lookups.
--- Use account for a player or SteamID64 and steam for SteamID64 only. Put text or reason last.
---@param owner table # Module owning the handler for refresh cleanup.
---@param name string # Unique lowercase command key.
---@param role BWAdminCommand|string # Command definition or the default role in the positional API.
---@param schema? string # Positional argument schema. Omit or pass nil for a command without arguments.
---@param handler? function # Handler when using the positional API.
---@param options? table # Additional command options when using the positional API.
---@return boolean registered # False for a disabled command, name conflict or inactive module.
function MODULE:Register(owner, name, role, schema, handler, options)
    local override = BW.Config.Admin.Commands[name] or {}
    if not BW.Config.Admin.Enabled or override.Enabled == false or self.List[name] then return false end
    if type(role) == "table" then
        options = role
        role, schema, handler = options.Role, options.Args, options.Run
    end
    schema = schema or ""
    options = options or {}
    if override.Provider and override.Provider ~= (options.Provider or owner.ID) then return false end
    assert(type(role) == "string" and admin.Roles[role], "Missing default role for " .. name)
    local label = options.Label or t.Help[name]
    local permission = options.Permission or ("cmd." .. name)
    assert(type(handler) == "function" and type(label) == "string", "Missing command handler or label for " .. name)
    assert(options.Permission or not admin.Permissions[permission], "Permission already registered for " .. name)
    local args = {}
    local rest, duration = false, nil
    for key in schema:gmatch("%S+") do
        assert(not rest and t.Args[key] and key ~= "arguments" and key ~= "product", "Invalid arguments for " .. name)
        args[#args + 1] = key
        rest = key == "reason" or key == "text" or key == "poll"
        if key == "duration" then duration = #args end
    end
    local multi = override.Multi
    if multi == nil then multi = options.Multi end
    local playerFirst = args[1] == "target" or args[1] == "self" or args[1] == "account"
    local optional = options.OptionalDuration == true
    assert(not optional or duration and (duration == #args or args[duration + 1] == "reason"),
        "Expected an optional duration at the end or before a reason for " .. name)
    local defaultSelf = args[1] == "self" and not rest and (not duration or optional and duration == 2)
        or args[1] == "any" and #args == 1
    local spec = {
        permission = permission, args = args, label = label, defaultSelf = defaultSelf or nil,
        duration = duration, optionalDuration = optional or nil, announce = role ~= "user" and options.Announce ~= false,
        optionalReason = options.OptionalReason, defaultTime = options.DefaultTime,
        multi = multi and playerFirst and math.Clamp(BW.Config.Admin.MaxTargets, 1, 32) or nil,
        column = override.Column or options.Column,
        audit = options.Audit ~= false and role ~= "user",
        suggest = options.Suggest ~= false and override.Suggest ~= false
    }
    local optionsForRoute = {
        Permission = permission, Console = options.Console == true, WhileJailed = options.WhileJailed == true,
        MinArgs = #args - (defaultSelf and 1 or 0) - (optional and 1 or 0) - (args[2] == "view" and 1 or 0)
            - (options.OptionalReason and 1 or 0),
        MaxArgs = not rest and not duration and #args or nil,
        Cooldown = override.Cooldown or options.Cooldown or 0.75, Aliases = override.Aliases or options.Aliases
    }
    local remove, aliases = router:Register(name, optionsForRoute, function(ply, values)
        execute(ply, name, spec, handler, values)
    end)
    if not remove then return false end
    local revoke
    if not options.Permission then revoke = admin:RegisterPermission(permission, label, role) end
    spec.aliases = aliases
    self.List[name] = spec
    self.Bindings[name] = { owner = owner, remove = remove, revoke = revoke }
    if not revoke and BW.Loader.Modules.adminnet then BW.Loader.Modules.adminnet:QueueSync() end
    return true
end

--- Frees routes, aliases and generated permissions owned by a module. Server only. Returns nothing.
---@param owner table # Same module passed to Register.
function MODULE:Unregister(owner)
    for name, binding in pairs(self.Bindings) do
        if binding.owner == owner then
            if binding.remove then binding.remove() end
            if binding.revoke then binding.revoke() end
            self.Bindings[name], self.List[name] = nil, nil
            if not binding.revoke and BW.Loader.Modules.adminnet then BW.Loader.Modules.adminnet:QueueSync() end
        end
    end
end

local function registerFile(entry)
    local override = BW.Config.Admin.Commands[entry.id]
    if override and override.Enabled == false then return end
    local definition = entry.handler(BW.Loader.Modules)
    assert(type(definition) == "table", "Expected an admin command definition")
    MODULE:Register(MODULE, entry.id, definition)
end

-- Existing gameplay commands already own their handlers, argument checks and feedback.
local function includeRoute(name, route)
    local options = route.options
    local override = BW.Config.Admin.Commands[name] or {}
    local hint = BW.TextKeys.ChatBox.Commands[name]
    local label = t.Help[name] or hint or name
    local args = {}
    if options.MaxArgs ~= 0 then args[1] = options.Argument or "arguments" end
    if route.permission then
        local revoke = admin:RegisterPermission(route.permission, label, "user")
        MODULE.Bindings[name] = { owner = router, revoke = revoke }
    end
    MODULE.List[name] = {
        permission = options.Permission, args = args, label = label, hint = hint or label, aliases = route.aliases,
        native = true, suggest = options.Suggest ~= false and override.Suggest ~= false
    }
end

--- Binds each discovered command independently so one broken extension cannot disable moderation. Server only. Returns nothing.
function MODULE:Init()
    admin, router, t = BW.Loader.Modules.admin, BW.Loader.Modules.commands, BW.TextKeys.Admin
    self.List, self.Bindings = {}, {}
    if not BW.Config.Admin.Enabled then return end
    for name, route in pairs(router.Files) do includeRoute(name, route) end
    for _, entry in SortedPairs(BW.Loader.Files) do
        if entry.owner == self.ID and entry.prefix == "sv" and entry.handler then
            local ok, err = pcall(registerFile, entry)
            if not ok then BW.Log.error("[Admin Commands]", entry.file, tostring(err)) end
        end
    end
end

--- Clears any remaining callbacks if an extension failed during startup. Server only. Returns nothing.
function MODULE:Shutdown()
    for _, binding in pairs(self.Bindings) do
        if binding.remove then binding.remove() end
        if binding.revoke then binding.revoke() end
    end
end
