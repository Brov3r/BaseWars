---@class BWRequestStats : BWModule # Bounded server-side counters for incoming BaseWars traffic.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Request Statistics"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "notify" }

local cfg, enabled, histories, channels
local requests, payload, rejected = 0, 0, 0
local seconds, window = 60, 5

-- Only server-selected channel indices are stored. No payload, command arguments or client keys survive.
local function current(ply)
    local history = histories[ply]
    if not history then
        history = { events = {}, notice = 0, level = 1 }
        histories[ply] = history
    end
    local second = math.floor(SysTime())
    -- Keep the current partial second separate from the last 60 complete ones.
    local slot = second % (seconds + 1) + 1
    history.last = second
    local row = history[slot]
    if not row then
        row = { counts = {}, drops = {} }
        history[slot] = row
    end
    if row.second ~= second then
        row.second, row.requests, row.bits, row.rejected = second, 0, 0, 0
        row.invalid, row.limited, row.commands, row.service = 0, 0, 0, 0
        for i = 1, channels do row.counts[i], row.drops[i] = 0, 0 end
    end
    return row
end

--- Instruments just one BaseWars receiver, leaving the global net library untouched. Server only.
---@param channel string # Configured channel registered by the calling module.
---@param handler function # Existing receiver returning an optional rejection or service classification.
---@return function receiver # Callback owned and unregistered by the original module.
function MODULE:Watch(channel, handler)
    if not enabled then return handler end
    local index
    for i, name in ipairs(cfg.Channels) do
        if name == channel then index = i break end
    end
    assert(index, "Unknown BaseWars request channel " .. channel)
    return function(bits, ply)
        local outcome = handler(bits, ply)
        if not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() then return end
        local row = current(ply)
        requests, payload = requests + 1, payload + bits
        row.requests, row.bits = row.requests + 1, row.bits + bits
        local key = outcome == "refresh" and channels - 1 or index
        row.counts[key] = row.counts[key] + 1
        if outcome == "service" or outcome == "refresh" then
            row.service = row.service + 1
        elseif outcome == "invalid" or outcome == "limited" or outcome == "denied" or outcome == "commandLimited" then
            row.drops[key] = row.drops[key] + 1
            row.rejected, rejected = row.rejected + 1, rejected + 1
            if outcome == "invalid" then row.invalid = row.invalid + 1 end
            -- The command router has already counted a shared cooldown rejection.
            if outcome == "limited" then row.limited = row.limited + 1 end
        end
    end
end

--- Counts registered chat, console and form commands independently of their transport. Server only. Returns nothing.
---@param ply Player # Authenticated player, excluding the server console.
---@param outcome string? # Shared access check rejection, or nil if accepted.
function MODULE:Command(ply, outcome)
    if not enabled or not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() then return end
    local row = current(ply)
    row.commands = row.commands + 1
    row.counts[channels] = row.commands
    if outcome then row.drops[channels] = row.drops[channels] + 1 end
    if outcome == "commandLimited" then row.limited = row.limited + 1 end
end

--- Starts a fresh graph interval at the end of the TPS warmup. Server only. Returns nothing.
function MODULE:ResetInterval()
    requests, payload, rejected = 0, 0, 0
end

--- Adds the actual receive rates to one completed TPS interval. Server only. Returns nothing.
---@param point table # Reused history slot, with nil rates when monitoring is disabled.
---@param elapsed number # Positive interval length in real seconds.
function MODULE:Sample(point, elapsed)
    if enabled then
        point.requests = math.Round(requests / elapsed, 1)
        point.traffic = math.Round(payload / (8 * elapsed))
        point.rejected = math.Round(rejected / elapsed, 1)
    else
        point.requests, point.traffic, point.rejected = nil, nil, nil
    end
    self:ResetInterval()
end

local function bucket(history, second)
    local row = history[second % (seconds + 1) + 1]
    if row and row.second == second then return row end
end

-- A burst in one second may trip a validation limit, but does not constitute a sustained flood.
local function evaluate(history, now)
    local flood, invalid, commands, limited = math.huge, 0, 0, 0
    for age = 1, window do
        local row = bucket(history, now - age)
        if age <= 3 then flood = math.min(flood, row and row.requests - row.service or 0) end
        if row then
            invalid, commands, limited = invalid + row.invalid, commands + row.commands, limited + row.limited
        end
    end
    return flood, invalid, commands, limited
end

local function notice(ply, event)
    for _, viewer in player.Iterator() do
        if IsValid(viewer) and not viewer:IsBot() and BW.HasAccess(viewer, "cmd.performance", false)
            and not BW.IsHidden(ply, viewer) then
            local t = BW.TextFor(viewer).AntiLag.Traffic
            local message = string.Interpolate(t.Alert, {
                player = ply:Nick(), kind = t.Types[event.kind], level = BW.TextFor(viewer).AntiLag.Levels[event.level],
                value = event.peak, unit = t.Units[event.kind]
            })
            viewer:Notify(BW.NotifyType.Warning, message)
        end
    end
end

local function track(ply, history, now, kind, value, threshold)
    local event = history.events[kind]
    if value < threshold then
        if event then
            event.finish = now
            history.events[kind] = nil
        end
        return
    end
    local level = value >= threshold * cfg.CriticalMultiplier and 4 or 2
    if not event then
        event = {
            kind = kind, id = ply:UserID(), start = now, stamp = os.time(), peak = value, level = level,
            private = BW.IsHidden(ply, nil)
        }
        local list = MODULE.State.incidents
        table.insert(list, 1, event)
        if #list > 20 then table.remove(list) end
        history.events[kind] = event
    end
    event.peak, event.level = math.max(value, event.peak), math.max(level, event.level)
    if level > history.level then history.level, history.alert = level, event end
end

local function inspect()
    local now = math.floor(SysTime())
    for ply, history in pairs(histories) do
        if not IsValid(ply) or (now - history.last > seconds and now >= history.notice) then
            for _, event in pairs(history.events) do event.finish = now end
            histories[ply] = nil
        else
            history.level, history.alert = 1, nil
            local flood, invalid, commands, limited = evaluate(history, now)
            track(ply, history, now, 1, flood, cfg.FloodPerSecond)
            track(ply, history, now, 2, invalid, cfg.Invalid)
            track(ply, history, now, 3, commands, cfg.Commands)
            track(ply, history, now, 4, limited, cfg.Limited)
            if history.alert and now >= history.notice then
                notice(ply, history.alert)
                history.notice = now + cfg.NoticeInterval
            end
        end
    end
end

local function read(ply, history, now)
    local count, peak, bits, drops, total = 0, 0, 0, 0, 0
    for age = 1, seconds do
        local row = bucket(history, now - age)
        if row then
            if age <= window then count, bits = count + row.requests, bits + row.bits end
            total, drops = total + row.requests + row.commands, drops + row.rejected
            peak = math.max(peak, row.requests)
        end
    end
    if total == 0 then return end
    return {
        id = ply:UserID(), level = history.level, rate = count / window, peak = peak,
        bytes = math.Round(bits / (8 * window)), rejected = drops, history = history
    }
end

local function busier(a, b)
    if a.level ~= b.level then return a.level > b.level end
    if a.rate ~= b.rate then return a.rate > b.rate end
    if a.rejected ~= b.rejected then return a.rejected > b.rejected end
    if a.peak ~= b.peak then return a.peak > b.peak end
    return a.id < b.id
end

--- Collects visible rows and incident history for one authorized snapshot. Server only.
---@param viewer Player # Administrator who passed the performance command checks.
---@return table ranking # Online players sorted by warning level and recent rate, capped at ten.
---@return table incidents # Up to twenty visible observations, newest first.
function MODULE:Report(viewer)
    local ranking, incidents = {}, {}
    if not enabled then return ranking, incidents end
    local now = math.floor(SysTime())
    for ply, history in pairs(histories) do
        if IsValid(ply) and not BW.IsHidden(ply, viewer) then
            local row = read(ply, history, now)
            if row then ranking[#ranking + 1] = row end
        end
    end
    table.sort(ranking, busier)
    for i = #ranking, 11, -1 do ranking[i] = nil end
    -- Only aggregate channel detail for rows that will actually be sent.
    for _, row in ipairs(ranking) do
        local counts, drops = {}, {}
        for i = 1, channels do counts[i], drops[i] = 0, 0 end
        for age = 1, seconds do
            local sample = bucket(row.history, now - age)
            if sample then
                for i = 1, channels do
                    counts[i], drops[i] = counts[i] + sample.counts[i], drops[i] + sample.drops[i]
                end
            end
        end
        row.history, row.counts, row.drops = nil, counts, drops
    end
    for _, event in ipairs(self.State.incidents) do
        local ply = Player(event.id)
        if not BW.IsHidden(ply, viewer) and (not event.private or ply == viewer or BW.HasAccess(viewer, "vanish.see", false)) then
            incidents[#incidents + 1] = event
        end
    end
    return ranking, incidents
end

--- Shares the current map's counters across Lua refreshes. Server only. Returns nothing.
function MODULE:Init()
    cfg = BW.Config.AntiLag.Network
    enabled = BW.Config.AntiLag.Enabled and cfg.Enabled
    if not enabled then return end
    assert(cfg.FloodPerSecond > 0 and cfg.Invalid > 0 and cfg.Commands > 0 and cfg.Limited > 0
        and cfg.CriticalMultiplier > 1 and cfg.NoticeInterval > 0, "Invalid AntiLag.Network thresholds")
    channels = #cfg.Channels + 2
    self.State.histories = self.State.histories or {}
    self.State.incidents = self.State.incidents or {}
    histories = self.State.histories
    self:Hook("PlayerDisconnected", function(_, ply)
        local history = histories[ply]
        if not history then return end
        for _, event in pairs(history.events) do event.finish = math.floor(SysTime()) end
        histories[ply] = nil
    end)
    self:Timer("Inspect", 1, 0, inspect)
end
