---@class BWAntiLag : BWModule # Server tick monitor and owner of the last five minutes of building activity.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Anti-Lag"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "commands", "notify", "propactivity", "requeststats" }

local capacity, incidentLimit, playerLimit = 300, 20, 10
local levels = { "Normal", "Warning", "High", "Critical" }
local thresholds, streak = {}, {}
local monitor, state, target
---@type BWPropActivity # Cached physics sample and per-player activity for the private report.
local activity
---@type BWRequestStats # Counters aligned with completed TPS intervals.
local traffic
local started, previous, ticks, gap, spawned, blocked

local function restart()
    started = SysTime() + monitor.Warmup
    previous, ticks, gap, spawned, blocked = nil, 0, 0, 0, 0
    for i = 2, 4 do streak[i] = 0 end
end

local function trackIncident(point)
    local entry = state.incidents[1]
    if entry.start and not entry.finish then
        if point.level == 1 then
            entry.finish = point.time
        else
            entry.level = math.max(entry.level, point.level)
            entry.low = math.min(entry.low, point.tps)
            entry.peak = math.max(entry.peak, point.active)
        end
        return
    end
    if point.level == 1 then return end

    -- Reuse the oldest slot and include the low samples that triggered the warning.
    entry = table.remove(state.incidents)
    table.insert(state.incidents, 1, entry)
    state.incidentCount = math.min(incidentLimit, state.incidentCount + 1)
    entry.start, entry.finish, entry.level = point.start, nil, point.level
    entry.low, entry.peak = point.tps, point.active
    for offset = 1, math.min(state.count, streak[2], monitor.TriggerSamples) - 1 do
        local sample = state.history[(state.head - offset - 1) % capacity + 1]
        entry.start = sample.start
        entry.low = math.min(entry.low, sample.tps)
        entry.peak = math.max(entry.peak, sample.active)
    end
    entry.stamp = os.time() - math.floor(point.time - entry.start)
end

local function classify(point, ratio)
    local level = 1
    -- Track each boundary independently so alternating High and Critical samples still trigger High.
    for i = 2, 4 do
        if ratio < thresholds[i] then
            streak[i] = math.max(0, streak[i]) + 1
        else
            streak[i] = math.min(0, streak[i]) - 1
        end
        if streak[i] >= monitor.TriggerSamples or (state.level >= i and streak[i] > -monitor.RecoverySamples) then
            level = i
        end
    end
    point.level = level
    trackIncident(point)
    if level == state.level then return end
    local log = level > state.level and BW.Log.warn or BW.Log.info
    log(string.format("[Anti-Lag] %s -> %s (%.1f / %.1f TPS, %.1f spawns/s, %.1f blocked/s)",
        levels[state.level], levels[level], point.tps, target, point.spawn, point.blocked))
    state.level = level
    if level ~= 4 then return end
    for _, ply in player.Iterator() do
        if IsValid(ply) and not ply:IsBot() and BW.HasAccess(ply, "cmd.performance", false) then
            ply:Notify(BW.NotifyType.Warning, string.Interpolate(BW.TextFor(ply).AntiLag.Overload, point))
        end
    end
end

local function tick()
    local now = SysTime()
    if not previous then
        if now < started then return end
        started, previous, spawned, blocked = now, now, 0, 0
        traffic:ResetInterval()
        return
    end
    ticks, gap, previous = ticks + 1, math.max(gap, now - previous), now
    local elapsed = now - started
    if elapsed < 1 then return end

    -- Reuse fixed slots. A stalled server must not invent samples for the missed seconds.
    state.head = state.head % capacity + 1
    state.count = math.min(capacity, state.count + 1)
    state.sequence = (state.sequence + 1) % 4294967296
    local point = state.history[state.head]
    point.start = started
    point.time, point.gap, point.active = now, math.Round(gap * 1000), activity.Active
    local tps = ticks / elapsed
    point.tps = math.Round(tps, 1)
    point.spawn, point.blocked = math.Round(spawned / elapsed, 1), math.Round(blocked / elapsed, 1)
    traffic:Sample(point, elapsed)
    started, ticks, gap, spawned, blocked = now, 0, 0, 0, 0
    classify(point, tps / target)
end

local entityTypes = { "SENT", "Ragdoll", "Effect", "Vehicle", "NPC", "SWEP" }
local function countSpawn(_, ply)
    spawned = spawned + 1
    activity:Record(ply, false)
end

local limits, rates = {}, {}

-- Remember at most one second's full-rate allowance per player and category. Consulting
-- the Nth newest timestamp also tightens a live window immediately on a load change.
local function checkRate(ply, kind)
    if not IsValid(ply) or not ply:IsPlayer() then return false end
    local now = SysTime()
    local playerState = state.players[ply]
    if not playerState then
        playerState = { nextNotice = 0, windows = {} }
        state.players[ply] = playerState
    end
    local size, limit = limits.PerSecond[kind], rates[kind][state.level]
    local recent = playerState.windows[kind]
    if not recent or recent.size ~= size then
        recent = { size = size, head = 0 }
        playerState.windows[kind] = recent
    end
    local oldest = recent[(recent.head - limit) % size + 1]
    if not oldest or now - oldest >= 1 then
        recent.head = recent.head % size + 1
        recent[recent.head] = now
        return
    end

    blocked = blocked + 1
    activity:Record(ply, true)
    if now >= playerState.nextNotice then
        playerState.nextNotice = now + limits.NoticeInterval
        local text = BW.TextFor(ply).AntiLag
        ply:Notify(BW.NotifyType.Warning, string.Interpolate(text.Limited, { action = text.Actions[kind], limit = limit }))
    end
    return false
end

local function limitEntity(_, ply)
    return checkRate(ply, "Entities")
end

local creationTools = { button = true, lamp = true, light = true, camera = true, duplicator = true }
local function limitTool(_, ply, _, mode, tool, button)
    -- Reload removes links and button 4 is a menu probe. Neither creates anything.
    if button ~= 1 and button ~= 2 then return end
    if creationTools[mode] or BW.Config.SpawnMenu.BuildTools[mode] ~= nil then return checkRate(ply, "Tools") end
    if mode ~= "weld" and mode ~= "axis" and mode ~= "nocollide" then return end
    if mode == "nocollide" and button == 2 then return checkRate(ply, "Tools") end
    -- Easy Weld uses the second click for alignment and commits only on the third click.
    local required = mode == "weld" and button == 2 and 2 or 1
    if tool and tool.NumObjects and tool:NumObjects() < required then return end
    return checkRate(ply, "Constraints")
end

local function protect(mod, settings)
    limits = settings
    if not limits.Enabled then return end
    assert(limits.HighScale <= 1 and limits.HighScale >= limits.CriticalScale and limits.CriticalScale > 0
        and limits.NoticeInterval > 0, "Invalid AntiLag.Spawn scales or notification interval")
    for _, kind in ipairs({ "Props", "Entities", "Constraints", "Tools" }) do
        local size = limits.PerSecond[kind]
        assert(size >= 1 and size % 1 == 0, "Invalid AntiLag.Spawn rate for " .. kind)
        rates[kind] = { size, size, math.max(1, math.floor(size * limits.HighScale)),
            math.max(1, math.floor(size * limits.CriticalScale)) }
    end
    state.players = state.players or {}
    mod:Hook("PlayerDisconnected", function(_, ply) state.players[ply] = nil end)
    -- gm_spawn calls PlayerSpawnObject before the type-specific check. Charge only the latter.
    mod:Hook("PlayerSpawnProp", function(_, ply) return checkRate(ply, "Props") end)
    for _, kind in ipairs(entityTypes) do
        mod:Hook("PlayerSpawn" .. kind, limitEntity)
    end
    mod:Hook("CanTool", limitTool)
end

-- These are observable counts, not an estimate of CPU time attributed to a player.
local function busier(a, b)
    if a.active ~= b.active then return a.active > b.active end
    if a.spawn ~= b.spawn then return a.spawn > b.spawn end
    if a.blocked ~= b.blocked then return a.blocked > b.blocked end
    if a.props ~= b.props then return a.props > b.props end
    return a.id < b.id
end

local function snapshot(ply, point, textOnly)
    local ping, loss, players = 0, 0, 0
    local ranking, second = {}, math.floor(SysTime())
    for _, other in player.Iterator() do
        if IsValid(other) and not BW.IsHidden(other, ply) then
            players = players + 1
            if not textOnly then
                local row = activity:Read(other, second)
                if row then ranking[#ranking + 1] = row end
            end
            if not other:IsBot() then
                ping, loss = math.max(ping, other:Ping()), math.max(loss, other:PacketLoss())
            end
        end
    end
    table.sort(ranking, busier)
    return {
        level = BW.TextFor(ply).AntiLag.Levels[point.level], target = math.Round(target, 1),
        tps = point.tps, gap = point.gap, spawn = point.spawn, blocked = point.blocked,
        ranking = ranking, players = players, entities = ents.GetCount(), active = activity.Active,
        memory = math.Round(collectgarbage("count") / 1024),
        ping = ping, loss = math.Round(loss, 1)
    }
end

--- Sends one private snapshot or returns a console summary. Server only.
---@param ply Player|table # Administrator authorized by the command router, or its server console identity.
---@param textOnly boolean # Use chat or the console for callers without an F4 menu.
---@param cursor? integer # Last sample sequence received by this client. Omit for a full history.
---@return string result # Empty after sending, otherwise a localized status or console report.
function MODULE:Report(ply, textOnly, cursor)
    local text = BW.TextFor(ply).AntiLag
    if not BW.Config.AntiLag.Enabled then return text.Unavailable end
    local point = state.history[state.head]
    if not point or SysTime() - point.time > capacity then
        if textOnly then return text.WarmingUp end
        net.Start(BW.Config.AntiLag.Message)
        net.WriteUInt(0, 9)
        net.Send(ply)
        return ""
    end
    local data = snapshot(ply, point, textOnly)
    if textOnly then
        ply:ChatPrint(string.Interpolate(text.Summary, data))
        return string.Interpolate(text.Activity, data)
    end

    local first = (state.head - state.count) % capacity + 1
    local count = state.count
    while point.time - state.history[first].time > capacity do
        first, count = first % capacity + 1, count - 1
    end
    local missing = cursor and (state.sequence - cursor) % 4294967296 or count
    local kept = math.max(0, count - missing)
    local ranked = math.min(playerLimit, #data.ranking)
    local users, events = traffic:Report(ply)
    net.Start(BW.Config.AntiLag.Message)
    net.WriteUInt(count, 9)
    net.WriteUInt(state.sequence, 32)
    net.WriteUInt(kept, 9)
    net.WriteUInt(ranked, 4)
    net.WriteUInt(state.incidentCount, 5)
    net.WriteUInt(#users, 4)
    net.WriteUInt(#events, 5)
    net.WriteFloat(data.target)
    net.WriteUInt(data.gap, 32)
    net.WriteUInt(data.players, 16)
    net.WriteUInt(data.entities, 32)
    net.WriteUInt(data.active, 16)
    net.WriteUInt(data.memory, 32)
    net.WriteUInt(math.min(data.ping, 65535), 16)
    net.WriteUInt(math.Round(data.loss * 10), 10)
    if kept > 0 and kept < count then
        -- Rounded ages advance by either floor(elapsed) or one second more. A correction
        -- bit per retained point preserves exact graph positions across uneven tick intervals.
        local anchor = state.history[(first + kept - 2) % capacity + 1].time
        local shift = math.floor(point.time - anchor)
        net.WriteUInt(shift, 9)
        for i = 0, kept - 1 do
            local stamp = state.history[(first + i - 1) % capacity + 1].time
            net.WriteBool(math.Round(point.time - stamp) > math.Round(anchor - stamp) + shift)
        end
    end
    for i = kept, count - 1 do
        local sample = state.history[(first + i - 1) % capacity + 1]
        net.WriteUInt(math.Round(point.time - sample.time), 9)
        net.WriteUInt(sample.level - 1, 2)
        net.WriteUInt(math.min(65535, math.Round(sample.tps * 10)), 16)
        net.WriteUInt(math.min(65535, math.Round(sample.spawn * 10)), 16)
        net.WriteUInt(math.min(65535, math.Round(sample.blocked * 10)), 16)
        -- Samples retained from before the physics monitor loaded have no measurement.
        net.WriteUInt(sample.active or 65535, 16)
        net.WriteUInt(sample.requests and math.min(65534, math.Round(sample.requests * 10)) or 65535, 16)
        net.WriteUInt(math.min(sample.traffic or 0, 16777215), 24)
        net.WriteUInt(math.min(65535, math.Round((sample.rejected or 0) * 10)), 16)
    end
    for i = 1, ranked do
        local row = data.ranking[i]
        net.WriteUInt(row.id, 32)
        net.WriteUInt(row.props, 16)
        net.WriteUInt(row.active, 16)
        net.WriteUInt(math.min(row.spawn, 65535), 16)
        net.WriteUInt(math.min(row.blocked, 65535), 16)
    end
    for i = 1, state.incidentCount do
        local entry = state.incidents[i]
        net.WriteUInt(entry.stamp, 32)
        net.WriteUInt(math.floor((entry.finish or point.time) - entry.start), 32)
        net.WriteUInt(entry.level - 1, 2)
        net.WriteUInt(math.min(65535, math.Round(entry.low * 10)), 16)
        net.WriteUInt(entry.peak, 16)
        net.WriteBool(entry.finish == nil)
    end
    for _, row in ipairs(users) do
        net.WriteUInt(row.id, 32)
        net.WriteUInt(math.min(65535, math.Round(row.rate * 10)), 16)
        net.WriteUInt(math.min(row.peak, 65535), 16)
        net.WriteUInt(math.min(row.bytes, 16777215), 24)
        net.WriteUInt(math.min(row.rejected, 16777215), 24)
        net.WriteUInt(row.level - 1, 2)
        for i = 1, #row.counts do
            net.WriteUInt(math.min(row.counts[i], 1048575), 20)
            net.WriteUInt(math.min(row.drops[i], 1048575), 20)
        end
    end
    local now = math.floor(SysTime())
    for _, event in ipairs(events) do
        net.WriteUInt(event.stamp, 32)
        net.WriteUInt((event.finish or now) - event.start, 32)
        net.WriteUInt(event.kind - 1, 2)
        net.WriteUInt(event.level - 1, 2)
        net.WriteUInt(event.id, 32)
        net.WriteUInt(math.min(event.peak, 16777215), 24)
        net.WriteBool(event.finish == nil)
    end
    net.Send(ply)
    return ""
end

--- Retains bounded samples across refresh but discards the incomplete measurement. Server only. Returns nothing.
function MODULE:Init()
    local cfg = BW.Config.AntiLag
    if not cfg.Enabled then return end
    activity = assert(BW.Loader.Modules.propactivity)
    traffic = assert(BW.Loader.Modules.requeststats)
    monitor, state, target = cfg.Monitor, self.State, 1 / engine.TickInterval()
    thresholds[2], thresholds[3], thresholds[4] = monitor.WarningRatio, monitor.HighRatio, monitor.CriticalRatio
    assert(1 >= thresholds[2] and thresholds[2] > thresholds[3] and thresholds[3] > thresholds[4]
        and thresholds[4] > 0 and monitor.TriggerSamples >= 1 and monitor.RecoverySamples >= 1
        and monitor.Warmup >= 0, "Invalid AntiLag.Monitor thresholds or durations")
    util.AddNetworkString(cfg.Message)
    if not state.history then
        state.history, state.head, state.count, state.level = {}, 0, 0, 1
        for i = 1, capacity do state.history[i] = {} end
    end
    state.sequence = state.sequence or state.count
    if not state.incidents then
        state.incidents, state.incidentCount = {}, 0
        for i = 1, incidentLimit do state.incidents[i] = {} end
    end
    restart()
    self:Hook("InitPostEntity", restart)
    self:Hook("PostCleanupMap", restart)
    self:Hook("OnReloaded", restart)
    self:Hook("Tick", tick)
    self:Hook("PlayerSpawnedProp", countSpawn)
    for _, kind in ipairs(entityTypes) do
        self:Hook("PlayerSpawned" .. kind, countSpawn)
    end
    protect(self, cfg.Spawn)
end
