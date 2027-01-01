---@class BWSkillMove : BWModule # Predicted air jumps and private technique status for F4.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE
MODULE.Name = "Skill Movement"
MODULE.Author = "Brov3r"
MODULE.Dependencies = SERVER and { "skillstate", "skilltree" } or { "skilltree" }

---@type BWSkillState # Server-side authority for movement abilities.
local runtime
local channel, receiver

local function move(mod, ply, mv, cmd)
    if not IsValid(ply) or not ply:Alive() then return end
    local s = mod.State
    if SERVER then
        s = runtime.State[ply]
        if not s then return end
    end
    if CLIENT and ply ~= LocalPlayer() then return end
    local life = SERVER and s.life or mod.State
    local values = SERVER and s.v or mod.State
    local step = values.parkour or 0
    if life.step ~= step then
        local base = mod.State.steps[ply]
        if not base and step > 0 then
            base = ply:GetStepSize()
            mod.State.steps[ply] = base
        end
        if base then ply:SetStepSize(base + step) end
        if step == 0 then mod.State.steps[ply] = nil end
        life.step = step
    end
    -- Both sources use the same airJump command. Expiring or refreshing a dose cannot grant a third jump.
    local rank = values.double_jump
    local boosters = BW.Loader.Modules.boosters
    --- Either realm supplies the movement prediction interface while loaded.
    ---@cast boosters BWBoosters|BWClientBoosters, +nil
    local jump, dash
    if boosters then jump, dash = boosters:Movement(ply) end
    if (not jump and not dash and (not rank or rank == 0)) or ply:GetMoveType() ~= MOVETYPE_WALK or ply:InVehicle()
        or ply:WaterLevel() >= 2 or ply:IsFrozen() or BW.IsJailed(ply) then
        life.takeoff, life.jumped = nil, nil
        return
    end
    if dash then dash.def.Dash(ply, mv, cmd:CommandNumber(), dash) end
    if not jump and (not rank or rank == 0) then return end
    if ply:OnGround() then
        life.airJump, life.jumped = nil, nil
        life.takeoff = mv:KeyPressed(IN_JUMP) or (BW.Config.Movement.BunnyHop and mv:KeyDown(IN_JUMP))
        return
    end
    -- Only the temporary booster allows a recovery jump after walking off a roof.
    if life.takeoff then
        life.takeoff, life.jumped = nil, mv:GetVelocity().z > 0
    end
    if not mv:KeyPressed(IN_JUMP) or (not jump and not life.jumped) then return end
    local velocity = mv:GetVelocity()
    if not jump and velocity.z < -300 then return end
    -- Reapply the same velocity during prediction replay without starting a second cooldown.
    local command = cmd:CommandNumber()
    local replay = CLIENT and life.airJump == command
    if not replay then
        local deadline = SERVER and (s.cool.double_jump or 0) or (life.nextJump or 0)
        if life.airJump or (not jump and deadline > CurTime()) then return end
        life.airJump = command
        if not jump then
            local delay = rank == 1 and 8 or 5
            if SERVER then runtime:Clock(s, "double_jump", delay) else life.nextJump = CurTime() + delay end
        end
    end
    if rank == 3 then
        local angle = mv:GetMoveAngles()
        local direction = angle:Forward() * mv:GetForwardSpeed() + angle:Right() * mv:GetSideSpeed()
        direction.z = 0
        if direction:Length2DSqr() > 0 then
            local limit = math.max(ply:GetRunSpeed() + 220, math.sqrt(velocity:Length2DSqr()))
            velocity = velocity + direction:GetNormalized() * 220
            local speed = math.sqrt(velocity:Length2DSqr())
            if speed > limit then
                velocity.x, velocity.y = velocity.x * limit / speed, velocity.y * limit / speed
            end
        end
    end
    local trained = rank and rank > 0 and (rank == 1 and 0.6 or 0.8) or 0
    velocity.z = ply:GetJumpPower() * math.max(jump or 0, trained)
    mv:SetVelocity(velocity)
end

--- Installs movement prediction and the server-to-owner status receiver. Shared. Returns nothing.
function MODULE:Init()
    self.State.steps = self.State.steps or {}
    self:Hook("SetupMove", move)
    if SERVER then
        runtime = assert(BW.Loader.Modules.skillstate)
        self:Hook("PlayerDisconnected", function(mod, ply) mod.State.steps[ply] = nil end)
        return
    end
    ---@type BWSkillTree # Maps private clock messages to the current node IDs.
    local tree = assert(BW.Loader.Modules.skilltree)
    local state = self.State
    state.clocks = state.clocks or {}
    channel = BW.Config.Skills.TechniqueMessage
    receiver = function()
        local kind = net.ReadUInt(2)
        if kind == 0 then
            state.double_jump, state.parkour, state.nextJump = net.ReadUInt(2), net.ReadUInt(5), net.ReadFloat()
            state.step = nil
            if net.ReadBool() then
                state.airJump, state.takeoff, state.jumped = nil, nil, nil
                for _, clock in pairs(state.clocks) do
                    clock.active, clock.stacks = 0, 0
                end
            end
        elseif kind == 1 then
            local index = net.ReadUInt(8)
            local cooldown, active, stacks = net.ReadFloat(), net.ReadFloat(), net.ReadUInt(8)
            local t = BW.Config.Text.Skills
            local node = tree.Nodes[index]
            local countText = string.Interpolate(node and node.ID == "fortress" and t.Shield or t.Stacks,
                { amount = stacks, count = stacks })
            state.clocks[index] = { cooldown = cooldown, active = active, stacks = stacks, countText = countText }
            if node and node.ID == "double_jump" then state.nextJump = cooldown end
        elseif kind == 2 then
            -- A world-space pulse is fixed at the last confirmed position. No tracking through cover.
            local effect = EffectData()
            effect:SetOrigin(net.ReadVector())
            effect:SetNormal(vector_up)
            effect:SetScale(1)
            util.Effect("cball_bounce", effect)
        end
    end
    net.Receive(channel, receiver)
end

--- Restores the original step height and removes only this receiver. Shared. Returns nothing.
function MODULE:Shutdown()
    for ply, base in pairs(self.State.steps) do
        if IsValid(ply) then ply:SetStepSize(base) end
        if SERVER and runtime.State[ply] then runtime.State[ply].life.step = nil end
    end
    self.State.steps, self.State.step = {}, nil
    if CLIENT and channel and net.Receivers[channel:lower()] == receiver then net.Receivers[channel:lower()] = nil end
end
