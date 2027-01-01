---@class BWAdminVotes : BWModule # Server voting and ballot eligibility.
local MODULE = MODULE
MODULE.Name = "Server Votes"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "adminmoderation" }

local admin, router, t, active, switching
local format = string.Interpolate

local function account(ply)
    if not IsValid(ply) or ply:IsBot() or not ply:IsConnected() then return end
    local row = admin.Accounts[ply]
    return row and row.key
end

local function authorized(vote)
    if not router:CanRun(vote.actor, vote.name) then return false end
    if vote.target then
        if not IsValid(vote.target) or not vote.target:IsConnected() or not admin:CanTarget(vote.actor, vote.target)
            or BW.IsHidden(vote.target, vote.actor) then return false end
    end
    if vote.map and not file.Exists("maps/" .. vote.map .. ".bsp", "GAME") then return false end
    return true
end

local function wording(vote, text)
    local labels = text.Votes
    local choices = vote.standard and { labels.Yes, labels.No } or vote.choices
    if vote.question then return vote.question, choices end
    if vote.map then return format(labels.Map, vote), choices end
    local duration = vote.seconds > 0 and format(text.Times, vote) or text.Forever
    return format(labels[vote.title], { player = vote.player, duration = duration }), choices
end

--- Supplies one recipient's ballot without anyone else's choices. Server only.
---@param ply Player # Authenticated human receiving a sync or ballot.
---@return table? ballot # Remaining time, prompt and local vote state. Nil outside a vote.
function MODULE:Snapshot(ply)
    if not active then return end
    local choice = active.voters[account(ply)]
    local text = BW.TextFor(ply).Admin
    local question, choices = wording(active, text)
    return { id = active.id, seconds = math.max(0, active.deadline - RealTime()),
        question = question, reason = active.reason == t.Reason and text.Votes.Reason or active.reason, choices = choices,
        required = active.required, choice = choice or -1 }
end

local function enforce(vote)
    local target, name = vote.target, vote.name
    if name == "votemap" then
        -- Allow the result to reach chat before changelevel disconnects clients.
        switching = true
        MODULE:Timer("Map", 3, 1, function()
            switching = false
            if authorized(vote) then RunConsoleCommand("changelevel", vote.map) end
        end)
        return true
    end
    local reason = vote.reason == t.Reason and BW.TextFor(target).Admin.Votes.Reason or vote.reason
    if name == "votekick" then target:Kick(reason) return true end
    local moderation = BW.Loader.Modules.adminmoderation
    if name == "voteban" then return moderation.Ban(vote.actor, target, vote.seconds, reason) end
    local restrict = moderation.Restriction(name == "votemute" and "mute" or "gag", false)
    return restrict(vote.actor, target, vote.seconds)
end

local function finish(cancel)
    local vote = active
    if not vote then return end
    active = nil
    local outcome = "Cancelled"
    local best, leader, tie = 0, nil, false
    for i in ipairs(vote.choices) do
        local n = vote.counts[i]
        if n > best then best, leader, tie = n, i, false
        elseif n == best then tie = true end
    end
    if not cancel and authorized(vote) then
        if vote.cast == 0 then outcome = "Empty"
        elseif not vote.required then outcome = tie and "Tie" or "Winner"
        elseif vote.counts[1] < vote.required then outcome = "Failed"
        else outcome = enforce(vote) and "Passed" or "Unavailable" end
    end
    -- Enforcement must run once, even when the ballot has several display languages.
    local function results(text)
        local labels, counts = text.Votes, {}
        local question, choices = wording(vote, text)
        for i, choice in ipairs(choices) do
            counts[i] = format(labels.Count, { choice = choice, count = vote.counts[i] })
        end
        local status = labels[outcome]
        if outcome == "Winner" then status = format(status, { choice = choices[leader] }) end
        return format(labels.Summary, { question = question, cast = vote.cast, total = vote.total }),
            format(labels.Result, { outcome = status, counts = table.concat(counts, ", ") })
    end
    local summary, result = results(BW.Config.Text.Admin)
    admin:Log("admin", vote.actor, vote.subject, summary .. " " .. result)
    local gateway = BW.Loader.Modules.adminnet
    for _, ply in ipairs(player.GetHumans()) do
        if gateway then
            gateway:Ballot(ply, { id = vote.id, done = true })
            local summary, result = results(BW.TextFor(ply).Admin)
            gateway:Chat(ply, summary)
            gateway:Chat(ply, result)
        else ply:ChatPrint(BW.TextFor(ply).Admin.Votes.Cancelled) end
    end
    if vote.actor == admin.Console then vote.actor:ChatPrint(summary) vote.actor:ChatPrint(result) end
end

local function start(vote)
    if active or switching then return false, "VoteBusy" end
    if not authorized(vote) then return false, "Denied" end
    local voters, total = {}, 0
    for _, ply in ipairs(player.GetHumans()) do
        local key = account(ply)
        if key and not voters[key] then voters[key], total = 0, total + 1 end
    end
    if total < 1 then return false, "VoteEmpty" end
    vote.standard = not vote.choices or #vote.choices == 0
    if not vote.choices then
        vote.required = math.floor(total / 2) + 1
    end
    if vote.standard then vote.choices = { t.Yes, t.No } end
    MODULE.State.serial = (MODULE.State.serial or 0) % 2147483647 + 1
    vote.id, vote.voters, vote.total, vote.cast = MODULE.State.serial, voters, total, 0
    vote.deadline = RealTime() + math.Clamp(math.floor(BW.Config.Admin.Votes.Seconds), 1, 300)
    vote.counts = {}
    for i = 1, #vote.choices do vote.counts[i] = 0 end
    active = vote
    for _, ply in ipairs(player.GetHumans()) do
        local ballot = MODULE:Snapshot(ply)
        if ballot then BW.Loader.Modules.adminnet:Ballot(ply, ballot) end
    end
    local text = BW.TextFor(vote.actor).Admin
    return format(text.Votes.Started, { question = wording(vote, text) })
end

--- Starts a non-binding plurality poll. Server only.
---@param ply Player|table # Authorized staff member or console.
---@param question string # Question optionally followed by pipe-separated answers up to the configured limit.
---@return string|false message # Start confirmation or false on rejection.
---@return string? problem # Error key when rejected, omitted on success.
function MODULE.Poll(ply, question)
    local parts, seen, limit = {}, {}, BW.VoteOptionLimit()
    for token in (question .. "|"):gmatch("(.-)|") do
        -- The first part is the question, so the next answer's index equals the current part count.
        if #parts > limit then return false, "VoteLimit" end
        local text = string.Trim(token)
        if text == "" or #text > (#parts == 0 and 140 or 40) then return false, "VoteInvalid" end
        if #parts > 0 then
            if seen[text:lower()] then return false, "VoteInvalid" end
            seen[text:lower()] = true
        end
        parts[#parts + 1] = text
    end
    local prompt = table.remove(parts, 1)
    if #parts == 1 then return false, "VoteInvalid" end
    return start({ name = "vote", actor = ply, question = prompt, choices = parts })
end

--- Proposes one server-validated map. Server only.
---@param ply Player|table # Authorized staff member or console.
---@param map string # Installed map name from the command parser.
---@return string|false message # Start confirmation or false on rejection.
---@return string? problem # Error key when rejected, omitted on success.
function MODULE.Map(ply, map)
    return start({ name = "votemap", actor = ply, map = map })
end

--- Opens a binding vote on a single authorized target. Server only.
---@param name string # Registered moderation vote command.
---@param ply Player|table # Authorized staff member or console.
---@param target Player # Resolved target rechecked before enforcing the result.
---@param seconds integer # Penalty length in seconds, zero for no expiry.
---@param reason string # Validated reason shown to voters and the affected player.
---@return string|false message # Start confirmation or false on rejection.
---@return string? problem # Error key when rejected, omitted on success.
function MODULE.Penalty(name, ply, target, seconds, reason)
    if name == "voteban" and target:IsBot() then return false, "NoTarget" end
    local title = ({ votekick = "Kick", voteban = "Ban", votemute = "Mute", votegag = "Gag" })[name]
    if not title or #reason > 140 then return false, "Invalid" end
    return start({ name = name, actor = ply, target = target, subject = admin.Accounts[target].key,
        seconds = seconds, reason = reason, title = title, player = target:Nick() })
end

--- Counts at most one vote per account in the original electorate. Server only. Returns nothing.
---@param ply Player # Authenticated sender from the rate-limited admin receiver.
---@param id integer # Server-issued ballot serial.
---@param choice integer # One-based option index.
function MODULE:Cast(ply, id, choice)
    if not active or active.id ~= id or not choice or not active.choices[choice] then return end
    if RealTime() >= active.deadline then return finish() end
    local key = account(ply)
    if not key or active.voters[key] == nil then return end
    if active.voters[key] == 0 then
        active.voters[key] = choice
        active.counts[choice] = active.counts[choice] + 1
        active.cast = active.cast + 1
    end
    if active.cast == active.total then return finish() end
    local ballot = self:Snapshot(ply)
    if ballot then BW.Loader.Modules.adminnet:Ballot(ply, ballot) end
end

--- Ends votes at the deadline or on loss of the actor or target. Server only. Returns nothing.
function MODULE:Init()
    if not BW.Config.Admin.Enabled then return end
    admin, router, t = BW.Loader.Modules.admin, BW.Loader.Modules.commands, BW.Config.Text.Admin.Votes
    self:Hook("PlayerDisconnected", function(_, ply)
        if active and (active.actor == ply or active.target == ply) then finish(true) end
    end)
    self:Timer("Deadline", 0.25, 0, function()
        if active and (RealTime() >= active.deadline or not authorized(active)) then finish() end
    end)
end

--- Cancels a pending ballot instead of enforcing a stale decision after refresh. Server only. Returns nothing.
function MODULE:Shutdown()
    finish(true)
    switching = nil
end
