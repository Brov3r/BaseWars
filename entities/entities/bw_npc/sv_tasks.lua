---@class BWTaskSpec # Reusable non-yielding behaviour. Keep mutable state on the job, not on this definition.
---@field Name string # Identifier for diagnostics and inspection.
---@field Start? fun(bot: BWNPC, job: BWNPCTask) # Called once when the job first runs.
---@field Step fun(bot: BWNPC, job: BWNPCTask, now: number): boolean?, string? # Game time in seconds. Return nil to keep running, true to succeed or false with a reason to fail.
---@field Pause? fun(bot: BWNPC, job: BWNPCTask) # Called after a higher priority job interrupts movement.
---@field Resume? fun(bot: BWNPC, job: BWNPCTask) # Called before the next step of an interrupted job.
---@field Finish? fun(bot: BWNPC, job: BWNPCTask) # Called once after removal from the queue, even for an unstarted cancellation.

---@class BWNPCTask # Handle retained by the caller to inspect, interrupt or cancel a single order.
---@field Spec BWTaskSpec # Shared callbacks defining the order.
---@field Data table # Caller-owned arguments and job-local scratch data.
---@field Priority number # Higher numbers run first, ties run in submission order.
---@field Timeout? number # Maximum active seconds, unlimited when absent.
---@field Elapsed number # Seconds spent running, excluding preemption.
---@field Status string # queued, running, paused, succeeded, failed or cancelled.
---@field Reason? string # Terminal detail, absent while running or on ordinary success.
---@field LastStep? number # Time of the previous active update, absent before scheduling.

--- Methods installed on the server-side NextBot definition.
---@type BWNPC
local ENT = ENT

ENT.TaskTypes = {
    wait = {
        Name = "wait",
        Step = function(_, job)
            if type(job.Data.Seconds) ~= "number" then return false, "invalid_duration" end
            if job.Elapsed >= job.Data.Seconds then return true end
        end
    },
    move = {
        Name = "move",
        Step = function(bot, job)
            local data = job.Data
            local goal = data.Goal
            if not isvector(goal) then
                if not IsValid(goal) then return false, "invalid_goal" end
                goal = goal:GetPos()
            end
            return bot:StepMove(goal, data.Speed, data.Tolerance)
        end
    }
}

--- Adds a built-in order or an independent custom specification. Server only.
---@param spec string|BWTaskSpec # Built-in name or reusable callbacks. Steps must not yield.
---@param data? table # Private arguments for this submission, defaulting to a new table.
---@param priority? number # Higher priorities preempt on the next update. Default zero.
---@param timeout? number # Positive budget in active seconds. Omit for no deadline.
---@return BWNPCTask? job # Handle, or nil during teardown or for an invalid specification or budget.
function ENT:QueueTask(spec, data, priority, timeout)
    if self.Stopping or self.Clearing then return end
    if type(spec) == "string" then spec = self.TaskTypes[spec] end
    if type(spec) ~= "table" or type(spec.Step) ~= "function" or type(spec.Name) ~= "string"
        or (data ~= nil and type(data) ~= "table") or (priority ~= nil and type(priority) ~= "number")
        or (timeout ~= nil and (type(timeout) ~= "number" or timeout <= 0)) then return end

    local job = { Spec = spec, Data = data or {}, Priority = priority or 0, Timeout = timeout,
        Status = "queued", Elapsed = 0 }
    local queue = self.Tasks
    local i = #queue + 1
    while i > 1 and queue[i - 1].Priority < job.Priority do i = i - 1 end
    table.insert(queue, i, job)
    return job
end

-- A bad extension must not kill the engine's behaviour coroutine and strand every other order.
local function invoke(bot, job, event, now)
    local callback = job.Spec[event]
    if not callback then return end
    local ok, result, reason = pcall(callback, bot, job, now)
    if ok then return result, reason end
    BW.Log.error("[NextBots]", job.Spec.Name, event, result)
    return false, "callback_error"
end

local function finish(bot, job, status, reason)
    for i, queued in ipairs(bot.Tasks) do
        if queued == job then
            table.remove(bot.Tasks, i)
            if bot.CurrentTask == job then
                bot.CurrentTask = nil
                bot:StopMoving()
            end
            if bot.Response == job then bot.Response = nil end
            if bot.Duty == job then
                bot.Duty = nil
                bot.Settings.Behavior.Mode = "idle"
            end
            job.Status, job.Reason = status, reason
            invoke(bot, job, "Finish")
            return true
        end
    end
    return false
end

--- Cancels a running, suspended or pending order. Server only.
---@param job BWNPCTask # Handle from QueueTask on this bot.
---@param reason? string # Finish detail, defaulting to "cancelled".
---@return boolean cancelled # False for a foreign or already finished order.
function ENT:CancelTask(job, reason)
    return finish(self, job, "cancelled", reason or "cancelled")
end

--- Cancels all orders. Disable Settings.AutoEngage to prevent new automatic reactions. Server only. Returns nothing.
---@param reason? string # Finish detail for each job, defaulting to "cleared".
function ENT:ClearTasks(reason)
    if self.Clearing then return end
    self.Clearing = true
    while self.Tasks[1] do self:CancelTask(self.Tasks[1], reason or "cleared") end
    self.Clearing = nil
end

--- Runs at most one job step, respecting cancellations inside callbacks. Server only. Returns nothing.
---@param now number # Current game time in seconds.
function ENT:StepTasks(now)
    local active = self.CurrentTask
    if active then
        active.Elapsed = active.Elapsed + (now - active.LastStep)
        active.LastStep = now
        if active.Timeout and active.Elapsed >= active.Timeout then
            finish(self, active, "failed", "timeout")
            return
        end
    end
    if active and active ~= self.Tasks[1] then
        self.CurrentTask = nil
        self:StopMoving()
        active.Status = "paused"
        if invoke(self, active, "Pause") == false then finish(self, active, "failed", "callback_error") end
    end

    local job = self.Tasks[1]
    if not job then return end
    if job ~= self.CurrentTask then
        local event = job.Status == "paused" and "Resume" or "Start"
        self.CurrentTask, job.Status, job.LastStep = job, "running", now
        if invoke(self, job, event) == false then
            finish(self, job, "failed", "callback_error")
            return
        end
        if self.CurrentTask ~= job or job ~= self.Tasks[1] then return end
    end

    local done, reason = invoke(self, job, "Step", now)
    if done ~= nil then finish(self, job, done and "succeeded" or "failed", reason) end
end
