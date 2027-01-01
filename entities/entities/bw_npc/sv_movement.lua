--- Navigation methods for BaseWars NextBots.
---@type BWNPC
local ENT = ENT

--- Allocates a single reusable route per bot. Server only. Returns nothing.
function ENT:InitMovement()
    self.Route = Path("Follow")
    self.Route:SetMinLookAheadDistance(120)
    self:StartActivity(self.Settings.Movement.IdleActivity)
end

--- Releases the current route without changing the order that requested it. Server only. Returns nothing.
function ENT:StopMoving()
    if not self.Moving then return end
    self.Moving = false
    self.Route:Invalidate()
    self.RouteGoal = nil
    if self.Stopping then return end
    self.loco:SetDesiredSpeed(0)
    self.loco:ClearStuck()
    self:StartActivity(self.Settings.Movement.IdleActivity)
end

--- Advances a route once. A task should return both results or handle failure itself. Server only.
---@param goal Vector # Destination at foot level in world coordinates, allowed to move.
---@param speed? number # Desired Source units per second, defaulting to Movement.Speed.
---@param tolerance? number # Arrival radius in Source units, defaulting to Movement.Tolerance.
---@return boolean? done # True on arrival, false on failure, nil while travelling.
---@return string? reason # Failure code, nil while moving or after arrival.
function ENT:StepMove(goal, speed, tolerance)
    local cfg = self.Settings.Movement
    speed, tolerance = speed or cfg.Speed, tolerance or cfg.Tolerance
    if not isvector(goal) or speed <= 0 or tolerance <= 0 then
        self:StopMoving()
        return false, "invalid_goal"
    end
    local pos, now = self:GetPos(), CurTime()
    if pos:DistToSqr(goal) <= tolerance * tolerance then
        self:StopMoving()
        return true
    end

    local loco, path = self.loco, self.Route
    if not self.Moving then
        self.Moving = true
        self.NextPlan = 0
        self.MoveAnchor, self.StallAt = pos, now + cfg.StallTime
        self:StartActivity(cfg.MoveActivity)
    end
    if pos:DistToSqr(self.MoveAnchor) >= 16 * 16 then
        self.MoveAnchor, self.StallAt = pos, now + cfg.StallTime
    end
    if loco:IsStuck() or now >= self.StallAt then
        self:StopMoving()
        return false, "stuck"
    end

    loco:SetDesiredSpeed(speed)
    if not navmesh.IsLoaded() then
        -- Local steering still obeys collisions. Never warp through a wall on unmeshed maps.
        loco:FaceTowards(goal)
        loco:Approach(goal, 1)
        return
    end

    if now >= self.NextPlan and (not path:IsValid() or not self.RouteGoal
        or self.RouteGoal:DistToSqr(goal) >= cfg.GoalDelta ^ 2) then
        self.NextPlan = now + cfg.Repath
        self.RouteGoal = Vector(goal.x, goal.y, goal.z)
        path:SetGoalTolerance(tolerance)
        if not path:Compute(self, goal) or not path:IsValid() then
            self:StopMoving()
            return false, "unreachable"
        end
    end
    if path:IsValid() then path:Update(self) end
end
