--- One command and one cooldown cover all faction operations. Counts include the action itself.
local minimum = {
    help = 1, list = 1, info = 1, create = 2, join = 2, invite = 2, leave = 1, kick = 2,
    promote = 2, demote = 2, transfer = 2, disband = 1, rename = 2, tag = 2, color = 2,
    password = 2, open = 1, damage = 3
}
local maximum = { create = 4, join = 3, info = 2, color = 4 }

local function summary(ply, group, text)
    ply:PrintMessage(HUD_PRINTCONSOLE, string.Interpolate(text.Listing, {
        id = group.ID, name = group.Label, count = table.Count(group.Members) + group.Reserved,
        max = BW.Config.Factions.MaxMembers, access = group.Locked and text.Protected or text.Open,
        color = group.Shade
    }))
end

-- Keep long lists out of the card stack and send them only to the requesting player.
local function show(ply, action, id, text)
    local public = assert(BW.Loader.Modules.factions, "Factions is unavailable")
    --- The roster contains only data already visible to this client.
    ---@cast public BWFactions
    if action == "help" then
        for line in text.Help:gmatch("[^\n]+") do ply:PrintMessage(HUD_PRINTCONSOLE, line) end
    elseif action == "list" then
        if not next(public.Groups) then return text.NoFactions end
        for _, group in pairs(public.Groups) do summary(ply, group, text) end
    else
        local group
        if id then
            if id:match("^%d+$") then group = public.Groups[tonumber(id)] end
            if not group then return text.NotFound end
        else
            group = ply:GetFaction()
            if not group then return text.NoFaction end
        end
        summary(ply, group, text)
        ply:PrintMessage(HUD_PRINTCONSOLE, string.Interpolate(text.Damage, {
            name = group.Name, players = group.PlayerDamage and text.On or text.Off,
            objects = group.ObjectDamage and text.On or text.Off
        }))
        for uid, rank in pairs(group.Members) do
            local member = Player(uid)
            if IsValid(member) then
                ply:PrintMessage(HUD_PRINTCONSOLE, string.Interpolate(text.Member, {
                    id = uid, player = member:Nick(), rank = text.Ranks[rank]
                }))
            end
        end
        if group.Reserved > 0 then
            ply:PrintMessage(HUD_PRINTCONSOLE, string.Interpolate(text.Reserved, { count = group.Reserved }))
        end
    end
end

--- Validates faction subcommands before passing changes to the server. Server only. Returns nothing.
---@param ply BWCommandPlayer # Sender whose own faction and rights determine the permitted action.
---@param args string[] # Action followed by its arguments, with quoted names kept together.
---@param fromChat boolean # True for chat requests, which must never supply passwords.
return function(ply, args, fromChat)
    local text = BW.TextFor(ply).Factions
    local manager = BW.Loader.Modules.factionmanager
    if not manager or not BW.Config.Factions.Enabled then
        ply:Notify(BW.NotifyType.Error, text.Unavailable)
        return
    end
    --- The server-only manager owns all private records and permission checks.
    ---@cast manager BWFactionManager
    local action = args[1] and args[1]:lower() or "help"
    args[1] = action
    local min = minimum[action]
    if not min or #args < min or #args > (maximum[action] or min) then
        ply:Notify(BW.NotifyType.Error, text.Usage)
        return
    end
    if fromChat and (action == "password" or action == "create" and args[4] or action == "join" and args[3]) then
        ply:Notify(BW.NotifyType.Error, text.ConsoleOnly)
        return
    end
    if action == "help" or action == "list" or action == "info" then
        local problem = show(ply, action, args[2], text)
        ply:ChatPrint(problem or text.Console)
        return
    end
    local problem, values = manager:Execute(ply, args)
    if problem then
        problem = BW.Translate(problem, ply)
        ply:Notify(BW.NotifyType.Error, values and string.Interpolate(problem, values) or problem)
    end
end
