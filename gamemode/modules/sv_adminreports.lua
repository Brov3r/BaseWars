---@class BWAdminReports : BWModule # Server handling of support tickets.
local MODULE = MODULE
MODULE.Name = "Player Reports"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "admin", "adminactions", "adminlogs" }

local admin, router, actions, t, queue
local format = string.Interpolate
local function connected(ply)
    return IsValid(ply) and ply:IsPlayer() and ply:IsConnected()
end

local function participant(ply)
    local account = admin.Accounts[ply]
    if not account then return end
    return { player = ply, name = ply:Nick(), key = account.key }
end

local function live(person)
    local ply = person.player
    if connected(ply) and admin.Accounts[ply] and admin.Accounts[ply].key == person.key then return ply end
    if #person.key == 17 then
        local online = player.GetBySteamID64(person.key)
        --- SteamID64 lookup returns false when no player is connected.
        ---@cast online Player|false
        if online and connected(online) and admin.Accounts[online] and admin.Accounts[online].key == person.key then
            person.player = online
            return online
        end
    end
end

local function changed()
    local gateway = BW.Loader.Modules.adminnet
    if gateway then gateway:ReportsChanged() end
end

local function feedback(row, key, values)
    local reporter = live(row.reporter)
    if reporter and reporter ~= row.owner then
        BW.Loader.Modules.adminnet:Chat(reporter, format(BW.TextFor(reporter).Admin.Reports[key], values))
    end
end

local function log(row, actor, line)
    admin:Log("reports", actor, row.target.key, line)
end

--- Queues a report and privately informs readers. Server only.
---@param ply Player # Authenticated sender with the report command.
---@param target Player # Resolved subject of the complaint.
---@param reason string # Validated complaint of at most 300 bytes.
---@return string|false message # Submission receipt or false on rejection.
---@return string? problem # Localized error key on rejection, omitted on success.
function MODULE.Submit(ply, target, reason)
    local sender, subject = participant(ply), participant(target)
    if not sender or not subject or target == ply or BW.IsHidden(target, ply) then return false, "NoTarget" end
    local count = 0
    for _, row in pairs(queue) do
        if row.reporter.key == sender.key and row.target.key == subject.key then return false, "ReportDuplicate" end
        count = count + 1
    end
    -- Bound both the live queue and its compressed F4 reply, even after repeated disconnects.
    if count >= 64 then return false, "ReportFull" end
    local id = (MODULE.State.serial or 0) + 1
    MODULE.State.serial = id
    queue[id] = { id = id, reporter = sender, target = subject, reason = reason, created = os.time(), origins = {} }
    local values = { id = id, player = sender.name, target = subject.name, reason = reason }
    for _, other in ipairs(player.GetHumans()) do
        if admin:Can(other, "reports.read") then
            BW.Loader.Modules.adminnet:Chat(other, format(BW.TextFor(other).Admin.Report, values))
        end
    end
    admin:Log("reports", ply, target, format(t.Created, queue[id]))
    changed()
    return format(BW.TextFor(ply).Admin.Reports.Submitted, queue[id])
end

local function release(row)
    local actor = row.owner
    row.origins[actor] = nil
    row.owner = nil
    log(row, actor, format(t.Released, row))
    return format(BW.TextFor(actor).Admin.Reports.Released, row)
end

--- Applies the same assignment and resolution checks to chat, F4 and console commands. Server only.
---@param ply Player|table # Authenticated command sender or server console.
---@param id integer # Open report number.
---@param operation string # Requested claim, release or resolve operation.
---@param reason? string # Required resolution when closing a report.
---@return string|false message # Private confirmation or false on rejection.
---@return string? problem # Text.Admin key on rejection, omitted on success.
function MODULE.Change(ply, id, operation, reason)
    local row = queue[id]
    local command = operation == "release" and "claim" or operation
    if not router:CanRun(ply, "reports") or not router:CanRun(ply, command) then return false, "Denied" end
    if not row then return false, "ReportMissing" end
    if row.owner and row.owner ~= ply then return false, "ReportTaken" end
    local line
    if operation == "claim" then
        if row.owner or live(row.target) == ply then return false, "Denied" end
        row.owner = ply
        line = format(BW.TextFor(ply).Admin.Reports.Accepted, row)
        log(row, ply, format(t.Accepted, row))
        feedback(row, "Accepted", row)
    elseif not row.owner then return false, "ReportClaim"
    elseif operation == "release" then
        if row.origins[ply] then return false, "ReportBlocked" end
        line = release(row)
    elseif operation == "resolve" then
        if not reason or #reason > 300 or not reason:find("%S") then return false, "Invalid" end
        if next(row.origins) then return false, "ReportBlocked" end
        local values = { id = id, reason = reason }
        line = format(BW.TextFor(ply).Admin.Reports.Closed, values)
        log(row, ply, format(t.Closed, values))
        feedback(row, "Closed", values)
        queue[id] = nil
    else return false, "Invalid" end
    changed()
    return line
end

local function describe(person, viewer)
    local ply = live(person)
    local visible = ply and not BW.IsHidden(ply, viewer)
    return {
        name = visible and ply:Nick() or person.name, key = person.key,
        uid = visible and ply:UserID() or nil, eligible = visible and admin:CanTarget(viewer, ply) or false
    }
end

--- Builds the bounded queue without server entities or return coordinates. Server only.
---@param ply Player|table # Authenticated reader or server console.
---@return table? page # Ordered active rows, nil for a denied reader.
function MODULE:Page(ply)
    local t = BW.TextFor(ply).Admin.Reports
    if not router:CanRun(ply, "reports") then return end
    local rows = {}
    for _, row in SortedPairs(queue) do
        local owner = row.owner
        local status = t.Open
        if owner == ply then status = t.Mine
        elseif owner then
            local name = BW.IsHidden(owner, ply) and BW.TextFor(ply).Admin.Staff or owner:Nick()
            status = format(t.Owner, { name = name })
        end
        rows[#rows + 1] = {
            id = row.id, created = row.created, reason = row.reason, status = status,
            mine = owner == ply, free = not owner, moved = table.Count(row.origins),
            reporter = describe(row.reporter, ply), target = describe(row.target, ply)
        }
    end
    return { rows = rows }
end

--- Opens the F4 queue or prints a private listing without a menu. Server only.
---@param ply Player|table # Authorized reader or server console.
---@return boolean|string result # True on delivery or a private empty-queue message.
function MODULE.Open(ply)
    local t = BW.TextFor(ply).Admin.Reports
    if BW.Config.Admin.Menu and ply ~= admin.Console then
        BW.Loader.Modules.adminnet:OpenPage(ply, "admin.reports")
        return true
    end
    local page = MODULE:Page(ply)
    if not page then return false end
    if #page.rows == 0 then return t.Empty end
    for _, row in ipairs(page.rows) do
        BW.Loader.Modules.adminnet:Chat(ply, format(t.Row, { id = row.id, player = row.reporter.name, target = row.target.name,
            status = row.status, reason = row.reason }))
    end
    return true
end

local function move(row, ply, person, command)
    local target = live(person)
    if not target or BW.IsHidden(target, ply) or not admin:CanTarget(ply, target) then return false end
    local who, destination = target, ply
    if command == "goto" then who, destination = ply, target end
    for _, other in pairs(queue) do
        if row ~= other and other.origins[who] then return false end
    end
    local origin = who:GetPos()
    if not actions.Nearby(who, destination) then return false end
    row.origins[who] = row.origins[who] or origin
    local label = command == "goto" and t.Goto or t.Bring
    admin:Log("reports", ply, target, format(t.Event, { id = row.id, action = label }))
    return true
end

local commands = { claim = "claim", release = "claim", resolve = "resolve",
    ["goto"] = "goto", bring = "bring", both = "bring", ["return"] = "return" }

--- Executes a quick action after reserving the canonical command budget. Server only.
---@param ply Player # F4 sender whose access is rechecked for each operation and target.
---@param args string[] # Report number, allowlisted action and participant key or resolution.
---@return string|false message # Completion summary, or false on rejection.
---@return string? problem # Localized failure text for F4, omitted on success.
function MODULE:Quick(ply, args)
    local labels = BW.TextFor(ply).Admin
    local id, op, value = tonumber(args[1]), args[2], args[3]
    local row, command = queue[id], commands[op]
    if not router:CanRun(ply, "reports") or not command then return false, labels.Denied end
    if not id or not row then return false, labels.ReportMissing end
    local ok, problem = router:Claim(ply, command)
    if not ok then return false, problem or labels.Invalid end
    if command == "claim" or command == "resolve" then
        local line, key = MODULE.Change(ply, id, op, value)
        local problem = key and labels[key]
        return line, type(problem) == "string" and problem or nil
    end
    if row.owner ~= ply then return false, labels.ReportClaim end
    local count, total = 0, 0
    if command == "return" then
        for who, pos in pairs(row.origins) do
            total = total + 1
            if connected(who) and (who == ply or not BW.IsHidden(who, ply) and admin:CanTarget(ply, who))
                and actions.Move(who, pos) then
                count = count + 1
                row.origins[who] = nil
                admin:Log("reports", ply, who, format(t.Event, { id = id, action = BW.Config.Text.Admin.Help["return"] }))
            end
        end
    else
        if not router:CanRun(ply, "return") then return false, labels.Denied end
        for _, key in ipairs({ "reporter", "target" }) do
            if op == "both" or key == value then
                total = total + 1
                if move(row, ply, row[key], command) then count = count + 1 end
            end
        end
    end
    if count == 0 then return false, labels.ReportMove end
    changed()
    return format(labels.Reports.Moved, { id = id, count = count, total = total })
end

--- Preserves open reports only across Lua refresh, never across map changes. Server only. Returns nothing.
function MODULE:Init()
    if not BW.Config.Admin.Enabled then self.State.queue = nil return end
    admin, router, actions = BW.Loader.Modules.admin, BW.Loader.Modules.commands, BW.Loader.Modules.adminactions
    t, queue = BW.Config.Text.Admin.Reports, self.State.queue or {}
    self.State.queue = queue
    for _, row in pairs(queue) do
        if row.owner and not IsValid(row.owner) then row.owner = nil end
    end
    local function clear(_, ply)
        local dirty = false
        for _, row in pairs(queue) do
            if row.origins[ply] then row.origins[ply], dirty = nil, true end
        end
        if dirty then changed() end
    end
    self:Hook("PlayerSpawn", clear)
    self:Hook("PlayerDeath", clear)
    self:Hook("PlayerDisconnected", function(_, ply)
        for _, row in pairs(queue) do
            row.origins[ply] = nil
            if row.owner == ply then release(row) end
        end
        if next(queue) then changed() end
    end)
    self:Hook("PlayerInitialSpawn", function()
        if next(queue) then changed() end
    end)
    self:Timer("Assignments", 1, 0, function()
        for _, row in pairs(queue) do
            local owner = row.owner
            if owner and (not router:CanRun(owner, "reports") or not router:CanRun(owner, "claim")
                or next(row.origins) and not router:CanRun(owner, "return")) then
                release(row)
                changed()
            end
        end
    end)
end
