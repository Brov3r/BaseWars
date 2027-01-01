---@class BWTrapEffects : BWModule # Predicts short weapon and movement restrictions for the affected player.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Trap Effects"
MODULE.Author = "Brov3r"
MODULE.Dependencies = SERVER and { "defenses", "notify" } or {}

local function restricted(ply, key)
    return ply:GetNW2Float(key, 0) > CurTime() and ply:Alive() and not BW.IsJailed(ply)
end

local function command(_, ply, cmd)
    if restricted(ply, "bw_DisarmedUntil") then
        cmd:RemoveKey(IN_ATTACK)
        cmd:RemoveKey(IN_ATTACK2)
        cmd:RemoveKey(IN_RELOAD)
        local hands = ply:GetWeapon("hands")
        if IsValid(hands) and ply:GetActiveWeapon() ~= hands then cmd:SelectWeapon(hands) end
    elseif SERVER and ply.BWStowedWeapon then
        local previous = ply.BWStowedWeapon
        ply.BWStowedWeapon = nil
        if ply:Alive() and not BW.IsJailed(ply) and not ply:IsFrozen() and IsValid(previous)
            and previous:GetOwner() == ply and ply:GetActiveWeapon() == ply:GetWeapon("hands") then
            cmd:SelectWeapon(previous)
        end
    end
    if restricted(ply, "bw_CaughtUntil") then
        cmd:ClearMovement()
        cmd:RemoveKey(IN_JUMP)
        cmd:RemoveKey(IN_USE)
    end
end

local function stopRunning(_, ply, mv)
    if not restricted(ply, "bw_CaughtUntil") then return end
    local velocity = mv:GetVelocity()
    velocity.x, velocity.y, velocity.z = 0, 0, math.min(0, velocity.z)
    mv:SetVelocity(velocity)
end

local function movement(mod, ply, mv)
    if not ply:Alive() or ply:InVehicle() or ply:IsFrozen() or ply:GetMoveType() ~= MOVETYPE_WALK then return end
    if SERVER and not restricted(ply, "bw_CaughtUntil") then
        -- The engine's ground contact excludes side touches, jumps over pads and floors behind walls.
        local floor = ply:GetGroundEntity()
        if IsValid(floor) and floor.IsBWStep then floor:StepOn(ply, mv) end
    end
    if not restricted(ply, "bw_CaughtUntil") then return end
    -- The first contact occurs after StartCommand, while a jump can still be queued.
    mv:SetButtons(bit.band(mv:GetButtons(), bit.bnot(IN_JUMP)))
    mv:SetForwardSpeed(0)
    mv:SetSideSpeed(0)
    mv:SetUpSpeed(0)
    stopRunning(mod, ply, mv)
end

if SERVER then
    local function clear(_, ply)
        ply.BWStowedWeapon, ply.BWDisarmReady, ply.BWBearReady, ply.BWLaunchReady = nil, nil, nil, nil
        if ply:GetNW2Float("bw_DisarmedUntil", 0) > 0 then ply:SetNW2Float("bw_DisarmedUntil", 0) end
        if ply:GetNW2Float("bw_CaughtUntil", 0) > 0 then ply:SetNW2Float("bw_CaughtUntil", 0) end
    end

    --- Temporarily holsters a visitor's weapon without changing inventory or ammo. Server only.
    ---@param ply Player # Enemy already checked for range and visibility by the trap.
    ---@param cfg table # Trap duration and rearm delay in seconds.
    ---@return boolean applied # False when protected from a repeated hit or unable to switch weapons.
    function MODULE:Disarm(ply, cfg)
        local now = CurTime()
        if now < (ply.BWDisarmReady or 0) or ply:IsFrozen() or ply:InVehicle() then return false end
        local weapon = ply:GetActiveWeapon()
        if not ply:HasWeapon("hands") then return false end
        -- Walking through with empty hands must not bypass the switch lock.
        ply.BWDisarmReady = now + cfg.Cooldown
        ply:SetNW2Float("bw_DisarmedUntil", now + cfg.Duration)
        if IsValid(weapon) and weapon:GetClass() ~= "hands" then
            ply.BWStowedWeapon = weapon
            ply:SelectWeapon("hands")
        end
        ply:Notify(BW.NotifyType.Warning, string.Interpolate(BW.TextFor(ply).Machines.Disarmed, { seconds = cfg.Duration }))
        return true
    end

    --- Holds a hostile visitor without using the administrative freeze flag. Server only.
    ---@param ply Player # Enemy standing directly on a powered bear trap.
    ---@param cfg table # Hold and shared immunity durations in seconds.
    ---@param cooldown? number # Rearm and immunity duration for the installed rank, defaulting to the base cooldown.
    ---@return boolean applied # True only for a new catch outside the previous immunity window.
    function MODULE:Catch(ply, cfg, cooldown)
        local now = CurTime()
        if now < (ply.BWBearReady or 0) then return false end
        ply.BWBearReady = now + (cooldown or cfg.Cooldown)
        ply:SetNW2Float("bw_CaughtUntil", now + cfg.Duration)
        ply:Notify(BW.NotifyType.Warning, string.Interpolate(BW.TextFor(ply).Machines.Caught, { seconds = cfg.Duration }))
        return true
    end

    --- Remove temporary effects on death and between lives. Server only. Returns nothing.
    function MODULE:BindLife()
        self:Hook("PostPlayerDeath", clear)
        self:Hook("PlayerSpawn", clear)
    end
end

--- Apply the same restrictions to predicted and authoritative commands. Shared. Returns nothing.
function MODULE:Init()
    if SERVER then self:BindLife() end
    self:Hook("StartCommand", command)
    self:Hook("SetupMove", movement)
    self:Hook("FinishMove", stopRunning)
    self:Hook("PlayerSwitchWeapon", function(_, ply, _, weapon)
        if restricted(ply, "bw_DisarmedUntil") and IsValid(weapon) and weapon:GetClass() ~= "hands" then return true end
    end)
end
