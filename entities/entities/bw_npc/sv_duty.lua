---@class BWPatrolPoint # One destination with optional overrides for this leg and its stop.
---@field Position Vector # World position at foot level.
---@field Speed? number # Positive travel speed in units per second, defaulting to PatrolSpeed.
---@field Wait? number # Nonnegative active seconds at the stop, defaulting to PatrolWait.
---@field LookAt? Vector # Fixed world point to face during the stop. Omit to scan around.

---@class BWBehavior # Partial per-actor overrides for standing orders and automatic reactions.
---@field Mode? string # "idle", "guard" or "patrol". Defaults to idle.
---@field Post? Vector # World position to defend and return to. Defaults to the spawn position.
---@field GuardRadius? number # Positive acquisition radius around Post in Source units.
---@field PursuitExtra? number # Additional units allowed when pursuing an acquired enemy.
---@field LimitPatrol? boolean # Apply the guard perimeter to automatic reactions on patrol. Defaults to false.
---@field Points? (Vector|BWPatrolPoint)[] # Ordered route, required for patrol. Replaces the previous list.
---@field PatrolMode? string # "loop", "pingpong" or "once". Defaults to loop.
---@field PatrolSpeed? number # Default speed along patrol legs in units per second.
---@field PatrolWait? number # Default active seconds to spend at each waypoint.
---@field ScanInterval? number # Seconds between turns while watching a location.
---@field ReturnSpeed? number # Speed when returning to the post in units per second.
---@field RetryDelay? number # Seconds before retrying a blocked post or advancing past a blocked leg.
---@field InvestigateNoise? boolean # Whether to investigate actors known only by sound.
---@field InvestigateWait? number # Active seconds to look around a noise location.
---@field SearchDuration? number # Active seconds for lost-target pursuit and search. Zero disables it.
---@field SearchRadius? number # Maximum distance of nearby search points from the evidence in units.
---@field SearchPoints? integer # Additional locations per search. Zero checks just the last known position.
---@field SearchWait? number # Active seconds to scan each search stop.

--- Server-side standing orders for one BaseWars actor.
---@type BWNPC
local ENT = ENT

local function nonnegative(n)
    return type(n) == "number" and n >= 0 and n < math.huge
end

local function copyVector(v)
    return Vector(v.x, v.y, v.z)
end

local function copyRoute(points)
    if type(points) ~= "table" then return end
    local route, count = {}, 0
    for index, value in pairs(points) do
        if type(index) ~= "number" or index < 1 or index % 1 ~= 0 then return end
        local point = isvector(value) and { Position = value } or value
        if type(point) ~= "table" or not isvector(point.Position)
            or (point.Speed ~= nil and (not nonnegative(point.Speed) or point.Speed == 0))
            or (point.Wait ~= nil and not nonnegative(point.Wait))
            or (point.LookAt ~= nil and not isvector(point.LookAt)) then return end
        route[index] = {
            Position = copyVector(point.Position), Speed = point.Speed, Wait = point.Wait,
            LookAt = point.LookAt and copyVector(point.LookAt)
        }
        count = count + 1
    end
    for i = 1, count do if not route[i] then return end end
    return route
end

--- Applies a partial profile atomically, retaining unrelated tasks and sensory memory. Server only.
---@param changes BWBehavior # Settings to replace. Omitted values keep their current settings.
---@return boolean applied # False for invalid settings or while the queue is being cleared.
---@return string? reason # Invalid field or state on failure, nil on success.
function ENT:SetBehavior(changes)
    if self.Stopping or self.Clearing then return false, "stopping" end
    if type(changes) ~= "table" then return false, "Behavior" end
    local cfg = {}
    for key, value in pairs(self.Settings.Behavior or BW.Config.NPC.Behavior) do cfg[key] = value end
    for key, value in pairs(changes) do cfg[key] = value end

    local defaults = BW.Config.NPC.Behavior
    for key, value in pairs(cfg) do
        if key ~= "Points" and key ~= "Post" then
            if type(defaults[key]) ~= type(value) then return false, key end
            if type(value) == "number" and not nonnegative(value) then return false, key end
        end
    end
    for _, key in ipairs({ "GuardRadius", "PatrolSpeed", "ReturnSpeed", "ScanInterval", "RetryDelay" }) do
        if cfg[key] == 0 then return false, key end
    end
    if cfg.Mode ~= "idle" and cfg.Mode ~= "guard" and cfg.Mode ~= "patrol" then return false, "Mode" end
    if cfg.PatrolMode ~= "loop" and cfg.PatrolMode ~= "pingpong" and cfg.PatrolMode ~= "once" then
        return false, "PatrolMode"
    end
    if cfg.SearchPoints % 1 ~= 0 then return false, "SearchPoints" end
    if cfg.Post == nil then cfg.Post = self:GetPos() end
    if not isvector(cfg.Post) then return false, "Post" end
    cfg.Post = copyVector(cfg.Post)
    if cfg.Points ~= nil then
        cfg.Points = copyRoute(cfg.Points)
        if not cfg.Points then return false, "Points" end
    end
    if cfg.Mode == "patrol" and (not cfg.Points or not cfg.Points[1]) then return false, "Points" end

    local restart = not self.Duty or changes.Mode or changes.Points or changes.Post or changes.PatrolMode
    if restart and self.Duty then self:CancelTask(self.Duty, "reassigned") end
    if self.Response then self:CancelTask(self.Response, "reassigned") end
    self.Settings.Behavior = cfg
    if restart and cfg.Mode ~= "idle" then
        self.Duty = self:QueueTask(cfg.Mode, nil, -10)
    end
    if self.Listeners then self.NextSense = 0 end
    return true
end

--- Tests an automatic destination against the guard's perimeter. Override for custom territory shapes. Server only.
---@param position Vector # Observed location or proposed search point in the world.
---@param pursuing? boolean # True to permit the extra pursuit margin, false by default.
---@return boolean inside # False outside a guard or limited patrol's radius. Unrestricted orders return true.
function ENT:IsInTerritory(position, pursuing)
    local cfg = self.Settings.Behavior
    if cfg.Mode ~= "guard" and not (cfg.Mode == "patrol" and cfg.LimitPatrol) then return true end
    local radius = cfg.GuardRadius + (pursuing and cfg.PursuitExtra or 0)
    return cfg.Post:DistToSqr(position) <= radius * radius
end

--- Turns in steps so each direction receives a visual sweep. Server only. Returns nothing.
---@param job BWNPCTask # Running order that owns the scan timing and heading.
function ENT:ScanAround(job)
    if not job.NextTurn or job.Elapsed >= job.NextTurn then
        local forward = self:GetForward()
        job.Look = self:GetPos() + Vector(-forward.y, forward.x, 0) * 128
        job.NextTurn = job.Elapsed + self.Settings.Behavior.ScanInterval
    end
    self.loco:FaceTowards(job.Look)
end

--- Queues a single trip to the configured post without replacing the standing order. Server only.
---@param priority? number # Queue priority, default zero. Higher priorities preempt other jobs.
---@param timeout? number # Active time budget in seconds, unlimited when absent.
---@return BWNPCTask? job # Move order handle, or nil if QueueTask rejects the request.
function ENT:ReturnToPost(priority, timeout)
    local cfg = self.Settings.Behavior
    return self:QueueTask("move", { Goal = copyVector(cfg.Post), Speed = cfg.ReturnSpeed }, priority, timeout)
end

ENT.TaskTypes.guard = {
    Name = "guard",
    Step = function(bot, job)
        if job.Retry and job.Elapsed < job.Retry then return end
        local cfg = bot.Settings.Behavior
        local arrived = bot:StepMove(cfg.Post, cfg.ReturnSpeed)
        if arrived then
            bot:ScanAround(job)
        elseif arrived == false then
            job.Retry = job.Elapsed + cfg.RetryDelay
        end
    end
}

local function advance(data, cfg)
    local count = #cfg.Points
    if data.Index == count and cfg.PatrolMode == "once" then return true end
    if cfg.PatrolMode == "pingpong" and count > 1 then
        if data.Index == count then data.Direction = -1 end
        if data.Index == 1 then data.Direction = 1 end
        data.Index = data.Index + data.Direction
    else
        data.Index = data.Index % count + 1
    end
end

ENT.TaskTypes.patrol = {
    Name = "patrol",
    Start = function(_, job)
        job.Data.Index, job.Data.Direction = 1, 1
    end,
    Step = function(bot, job)
        if job.Retry and job.Elapsed < job.Retry then return end
        local cfg, data = bot.Settings.Behavior, job.Data
        local point = cfg.Points and cfg.Points[data.Index]
        if not point then return false, "invalid_route" end
        local arrived, reason = bot:StepMove(point.Position, point.Speed or cfg.PatrolSpeed)
        if arrived == nil then return end
        if arrived then
            job.Leave = job.Leave or job.Elapsed + (point.Wait or cfg.PatrolWait)
            if job.Elapsed < job.Leave then
                if point.LookAt then bot.loco:FaceTowards(point.LookAt) else bot:ScanAround(job) end
                return
            end
        else
            -- Do not spin through an entirely obstructed route in a single update.
            job.Retry = job.Elapsed + cfg.RetryDelay
        end
        job.Leave, job.NextTurn = nil, nil
        if advance(data, cfg) then return arrived, reason end
    end
}
