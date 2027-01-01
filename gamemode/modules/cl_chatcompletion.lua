---@class BWChatCompletion : BWModule # Resolves arguments for commands already visible to the local player.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Chat Argument Completion"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "commands", "chatmentions", "factions" }

---@type BWCommands # The same tokenizer handles submitted commands and unfinished chat drafts.
local commands
---@type BWChatMentions # Shares case-insensitive nickname matching with ordinary mentions.
local matcher
---@type BWFactions # Only public faction IDs and names are used in suggestions.
local factions
local maps

--- Binds the active client registries after a reload. Client only. Returns nothing.
function MODULE:Init()
    commands = assert(BW.Loader.Modules.commands)
    matcher = assert(BW.Loader.Modules.chatmentions)
    factions = assert(BW.Loader.Modules.factions)
end

-- Chat never accepts faction passwords. Those arguments belong to the console only.
local actions = {
    help = {}, list = {}, info = { "factionID" }, create = { "factionName", "tag" },
    join = { "factionID" }, leave = {}, invite = { "target" }, kick = { "target" },
    promote = { "target" }, demote = { "target" }, transfer = { "target" },
    disband = {}, rename = { "factionName" }, tag = { "tag" }, open = {},
    color = { "shade", "green", "blue" }, damage = { "damageGroup", "toggle" }
}

local function available(action, ply)
    if action == "help" or action == "list" or action == "info" then return true end
    if action == "join" or action == "create" then return not ply:GetFaction() end
    if action == "leave" then return ply:GetFaction() ~= nil end
    if action == "invite" then return ply:HasFactionPermission("Invite") end
    if action == "kick" then return ply:HasFactionPermission("Kick") end
    return ply:GetFactionRank() == "leader"
end

local function factionTarget(action, me, ply)
    if action == "invite" then return not ply:GetFaction() end
    if not me:IsFactionMember(ply) then return false end
    local rank = ply:GetFactionRank()
    if action == "promote" then return rank == "member" end
    if action == "demote" then return rank == "officer" end
    if action == "kick" then return rank ~= "leader" and (me:GetFactionRank() == "leader" or rank == "member") end
    return true
end

local playerKinds = { target = true, any = true, self = true, other = true, account = true, steam = true, recipient = true }

local function players(add, kind, action, preceding)
    local me, counts = LocalPlayer(), {}
    --- Faction methods are installed before chat completion starts.
    ---@cast me BWFactionPlayer
    -- Count all names before filtering. The server resolves duplicates before checking permissions.
    for _, ply in player.Iterator() do
        if IsValid(ply) then
            local key = matcher:SearchKey(ply:Nick())
            counts[key] = (counts[key] or 0) + 1
        end
    end

    for _, ply in player.Iterator() do
        --- Only active players with client-side membership data can be selected.
        ---@cast ply BWFactionPlayer
        if IsValid(ply) and not BW.IsHidden(ply) and (ply ~= me or kind == "self" or kind == "any")
            and (not action or factionTarget(action, me, ply)) then
            local raw, id = ply:Nick(), tostring(ply:UserID())
            local name, code = string.Trim(utf8.force(raw)), "#" .. id
            ---@type string? # Nil skips a bot without a SteamID64 or a duplicate in a multi-target list.
            local token = name
            if kind == "recipient" then
                -- Bind a permanent gift to this connection even if the recipient changes names.
                token = not ply:IsBot() and code or nil
            elseif kind == "steam" then
                token = not ply:IsBot() and ply:SteamID64() or nil
                if token and #token ~= 17 then token = nil end
            elseif preceding then
                token = not ("," .. preceding):find("," .. code .. ",", 1, true) and code or nil
            elseif name ~= raw or counts[matcher:SearchKey(raw)] > 1 or name:find('["%c]')
                or name:match("^%d+$") or name:match("^[#@^*]") then
                -- Faction commands use bare UserIDs, while admin commands require the # prefix.
                token = action and id or code
            elseif name:find("%s") then
                token = '"' .. name .. '"'
            end
            if token and name ~= "" then
                local detail = action and id or kind == "steam" and token or code
                add(token, name, detail, ply)
            end
        end
    end
end

local function values(add, kind, action, preceding)
    if playerKinds[kind] then
        players(add, kind, action, preceding)
    elseif kind == "cosmetic" then
        local cosmetics = BW.Loader.Modules.cosmetics
        if not cosmetics then return end
        for id in pairs(BW.Config.Cosmetics.Items) do
            if cosmetics:GetShopItem(id) then add(id, id, BW.Config.Text.Cosmetics.Items[id]) end
        end
    elseif kind == "product" then
        for _, category in ipairs(BW.Config.Shop.Categories) do
            for _, item in ipairs(category.Items) do add(item.ID, item.ID, BW.Config.Text.Shop.Items[item.ID]) end
        end
    elseif kind == "role" then
        local admin = BW.Loader.Modules.admin
        --- Only the public role list is synchronized with the client.
        ---@cast admin { Roles?: table<string, table> }, +nil
        for id in pairs(admin and admin.Roles or BW.Config.Roles) do add(id) end
    elseif kind == "weapon" then
        for _, weapon in ipairs(BW.Config.Admin.Weapons) do add(weapon) end
    elseif kind == "view" then
        add("eyes", "eyes", BW.Config.Text.Admin.Eyes)
        add("chase", "chase", BW.Config.Text.Admin.Chase)
    elseif kind == "duration" then
        for _, duration in ipairs(BW.Config.Commands.DurationSuggestions) do add(duration) end
    elseif kind == "map" then
        -- A client can suggest mounted maps only. The server verifies its own files.
        if not maps then maps = file.Find("maps/*.bsp", "GAME") end
        for _, path in ipairs(maps) do
            local name = path:match("^([%w_%-]+)%.bsp$")
            if name then add(name) end
        end
    elseif kind == "action" then
        for name in pairs(actions) do
            if available(name, LocalPlayer()) then add(name) end
        end
    elseif kind == "factionID" then
        for id, group in pairs(factions.Groups) do add(tostring(id), group.Label, tostring(id)) end
    elseif kind == "damageGroup" then
        add("players")
        add("objects")
    elseif kind == "toggle" then
        add("on")
        add("off")
    elseif kind == "shade" then
        for name, color in pairs(BW.Config.Palette) do
            if color.a == 255 then add(name) end
        end
    end
end

local function argument(name, spec, args, query)
    local index = #args + 1
    if name == "givecoins" or name == "giftitem" then
        if index == 1 then return "recipient" end
        if index == 2 then return name == "givecoins" and "number" or "cosmetic" end
        return
    end
    if name == "faction" then
        if not BW.Config.Factions.Enabled then return end
        if index == 1 then return "action" end
        local action = args[1]:lower()
        if not actions[action] or not available(action, LocalPlayer()) then return end
        if action == "color" and index > 2 and not args[2]:match("^%d+$") then return end
        return actions[action][index - 1], action
    end
    if not spec.args then
        if index <= (spec.MaxArgs or BW.Config.Commands.MaxArgs) then return spec.Argument or "arguments" end
        return
    end

    local kind = spec.args[index]
    if kind == "view" and query:match("^%d") then return "duration" end
    if kind == "duration" and spec.optionalDuration and spec.args[index + 1] == "reason"
        and query ~= "" and not query:match("^[%d%+%-%.]") then return "reason" end
    -- Commands like /hp 50 and /give weapon_pistol accept an omitted self target.
    if spec.defaultSelf and spec.args[2] then
        local second, first = spec.args[2], args[1] or query
        if second == "number" and first:match("^%-?%d+$")
            or second == "weapon" and (first:lower():match("^weapon_") or table.HasValue(BW.Config.Admin.Weapons, first))
            or second == "duration" and first:lower():match("^%d+[ywdhms]?$") then
            kind = spec.args[index + 1]
        end
    end
    local last = spec.args[#spec.args]
    if not kind and (last == "text" or last == "reason" or last == "arguments") then return last end
    return kind
end

local function byName(a, b)
    if a.priority ~= b.priority then return a.priority < b.priority end
    if a.key ~= b.key then return a.key < b.key end
    return a.value < b.value
end

--- Completes the final argument without sending a command or exposing private server data. Client only.
---@param text string # Full chat draft including the command prefix and any alias.
---@param start integer # First whitespace byte after the command name.
---@param name string # Canonical name from the permitted command catalog.
---@param spec table # Synchronized command description or shared file command options.
---@return table[]? matches # Draft replacements, possibly empty for free input. Nil outside an argument.
---@return string? hint # Localized label of the active argument, or nil after the last argument.
function MODULE:Arguments(text, start, name, spec)
    local args, first, query = commands:DraftArguments(text, start)
    if not args or not first or not query then return end
    local kind, action = argument(name, spec, args, query)
    if not kind then return end

    local chat, admin = BW.Config.Text.ChatBox, BW.Config.Text.Admin
    local label = chat.ArgumentNames[kind] or admin.Args[kind]
    if not label then return end
    if kind == "duration" then label = spec.optionalDuration and admin.OptionalDuration or admin.Timed end
    if spec.defaultSelf and #args == 0 and playerKinds[kind] then label = admin.OptionalPlayer end
    local hint = string.Interpolate(chat.ArgumentHint, { command = text:sub(1, start - 1), argument = label })
    if kind == "text" or kind == "reason" then return matcher:Suggestions(text) or {}, hint end

    local preceding
    if playerKinds[kind] then
        if spec.multi and #args == 0 and query:match("^#%d+,") then
            preceding, query = query:match("^(.*,)([^,]*)$")
            local _, total = preceding:gsub(",", "")
            if total >= spec.multi then return {}, hint end
        end
        query = query:gsub("^@", "")
    end
    local head = text:sub(1, first - 1) .. (preceding or "")
    local matches, key = {}, matcher:SearchKey(query)
    local function add(token, display, detail, ply)
        local title = display or token
        local folded = matcher:SearchKey(title)
        local at = folded:find(key, 1, true)
        if not at and not (detail and matcher:SearchKey(detail):find(key, 1, true)) then return end
        matches[#matches + 1] = {
            name = title, detail = detail, player = ply, value = head .. token .. " ",
            key = folded, priority = folded == key and 0 or at == 1 and 1 or 2
        }
    end
    values(add, kind, action, preceding)
    if kind ~= "duration" then table.sort(matches, byName) end
    return matches, hint
end
