--- Investigation and search orders use evidence snapshots exclusively.
---@type BWNPC
local ENT = ENT

--- Chooses a candidate around the last clue. Override to check doors or other known hiding places. Server only.
---@param center Vector # World position of the clue at foot level.
---@param index integer # One-based candidate number, up to Behavior.SearchPoints.
---@return Vector? point # A nearby position, or nil to skip an unusable candidate.
function ENT:GetSearchPoint(center, index)
    local cfg = self.Settings.Behavior
    local angle = (index - 1) * 2 * math.pi / cfg.SearchPoints
    local point = center + Vector(math.cos(angle), math.sin(angle), 0) * cfg.SearchRadius
    if navmesh.IsLoaded() then
        local area = navmesh.GetNearestNavArea(point, false, cfg.SearchRadius, false, false)
        if not area or not area:IsValid() then return end
        point = area:GetClosestPointOnArea(point)
    end
    if not util.IsInWorld(point) then return end
    local distance = center:DistToSqr(point)
    if distance > (cfg.SearchRadius + 0.01) ^ 2 or distance <= self.Settings.Movement.Tolerance ^ 2 then return end
    return point
end

local function finishSearch(bot, job)
    if job.Data.Target then bot:Forget(job.Data.Target) end
    return true, "searched"
end

local function inspect(bot, job, now)
    local cfg, data = bot.Settings.Behavior, job.Data
    local searching = job.Spec.Name == "search"
    local evidence, center = nil, data.Goal
    if data.Target then
        evidence = bot:GetContact(data.Target)
        if not evidence or evidence.Visible then return true, "contact_changed" end
        center = evidence.Position
        if not bot:IsInTerritory(center, true) then return true, "outside_territory" end
    end
    if not isvector(center) then return false, "invalid_goal" end
    if searching and job.Elapsed >= cfg.SearchDuration then return finishSearch(bot, job) end

    -- A new clue may redirect the search. Repeated footsteps in place must not restart the wait.
    if not job.Center or job.Center:DistToSqr(center) >= bot.Settings.Movement.GoalDelta ^ 2 then
        bot:StopMoving()
        job.Center = Vector(center.x, center.y, center.z)
        job.Goal, job.Index, job.Leave, job.NextTurn = job.Center, 0, nil, nil
    end

    if not job.Goal then
        if job.Index >= cfg.SearchPoints or cfg.SearchRadius == 0 then return finishSearch(bot, job) end
        job.Index = job.Index + 1
        local point = bot:GetSearchPoint(job.Center, job.Index)
        if not point or not bot:IsInTerritory(point, true) then return end
        job.Goal = point
    end

    if not job.Leave then bot.loco:FaceTowards(job.Goal) end
    local arrived, reason = bot:StepMove(job.Goal)
    if arrived == nil then return end
    if arrived then
        job.Leave = job.Leave or job.Elapsed + (searching and cfg.SearchWait or cfg.InvestigateWait)
        if job.Elapsed < job.Leave then
            bot:ScanAround(job)
            return
        end
        if not searching then return finishSearch(bot, job) end
    elseif not searching then
        if evidence then evidence.RetryAt = now + cfg.RetryDelay end
        return false, reason
    end
    -- A blocked center can still have a reachable approach. Try at most one candidate per step.
    job.Goal, job.Leave, job.NextTurn = nil, nil, nil
end

ENT.TaskTypes.investigate = { Name = "investigate", Step = inspect }
ENT.TaskTypes.search = { Name = "search", Step = inspect }
