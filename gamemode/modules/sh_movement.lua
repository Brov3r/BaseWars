---@class BWMovement : BWModule # Handles predicted jumps, server movement settings and landing damage.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Movement"
MODULE.Author = "Brov3r"

local withoutJump = bit.bnot(IN_JUMP)

--- Lets the engine handle a held jump as a fresh press on the ground. Shared. Returns nothing.
---@param _ BWMovement # Module instance supplied by the hook wrapper.
---@param ply Player # Player whose movement is being simulated.
---@param move CMoveData # Movement input for the current simulation tick.
local function repeatJump(_, ply, move)
    if BW.Config.Movement.BunnyHop ~= true or not move:KeyDown(IN_JUMP) then return end
    if not IsValid(ply) or not ply:OnGround() or ply:GetMoveType() ~= MOVETYPE_WALK then return end
    if not ply:Alive() or ply:IsFrozen() or ply:InVehicle() or ply:WaterLevel() >= 2 then return end

    local previous = move:GetOldButtons()
    if bit.band(previous, IN_JUMP) == 0 then return end
    move:SetOldButtons(bit.band(previous, withoutJump))
end

if SERVER then
    local movement

    local function adjusted(effects, ply, stat, base, minimum)
        if not effects then return base end
        local factor
        if stat == "RunSpeed" then
            local runtime = BW.Loader.Modules.skillstate
            local s = runtime and runtime.State[ply]
            factor = s and s.life.run
        end
        local value = effects:GetValue(ply, stat, base, nil, nil, factor)
        if stat == "RunSpeed" then value = math.min(value, base * 1.50) end
        if value == base then return base end
        return math.max(minimum, value)
    end

    --- Recalculates from config so repeated grants and respawns never compound. Server only. Returns nothing.
    ---@param ply Player # Player spawning or receiving an updated set of movement modifiers.
    ---@param effects? BWEffects # Active server modifiers. Omit to restore unmodified speeds during shutdown.
    function MODULE:ApplyMovement(ply, effects)
        if not IsValid(ply) then return end

        local speeds, crouch = movement.Speeds, movement.Crouch
        ply:SetSlowWalkSpeed(adjusted(effects, ply, "SlowWalkSpeed", speeds.SlowWalk, 7))
        ply:SetWalkSpeed(adjusted(effects, ply, "WalkSpeed", speeds.Walk, 7))
        ply:SetRunSpeed(adjusted(effects, ply, "RunSpeed", speeds.Run, 7))
        ply:SetLadderClimbSpeed(adjusted(effects, ply, "LadderClimbSpeed", speeds.Ladder, 1))
        local multiplier = adjusted(effects, ply, "CrouchedWalkSpeed", crouch.SpeedMultiplier, 0.01)
        ply:SetCrouchedWalkSpeed(math.min(1, multiplier))
        ply:SetDuckSpeed(crouch.DuckTime)
        ply:SetUnDuckSpeed(crouch.StandTime)
        ply:SetJumpPower(adjusted(effects, ply, "JumpPower", movement.JumpPower, 1))
    end

    local function applyMovement(ply)
        -- Movement also runs before the optional effect store has started.
        local effects = BW.Loader.Modules.effects
        --- The server may apply base movement without a loaded database.
        ---@cast effects BWEffects, +nil
        MODULE:ApplyMovement(ply, effects)
    end

    --- Reapplies movement only when the shared configuration is replaced. Returns nothing.
    local function configure()
        local settings = BW.Config.Movement
        if settings == movement then return end

        local speeds, crouch, fall = settings.Speeds, settings.Crouch, settings.FallDamage
        assert(speeds.SlowWalk >= 7 and speeds.Walk >= 7 and speeds.Run >= 7 and speeds.Ladder > 0,
            "Walk and run speeds must be at least 7 and ladder speed must be positive")
        assert(crouch.SpeedMultiplier > 0 and crouch.SpeedMultiplier <= 1, "Invalid crouch multiplier")
        assert(crouch.DuckTime > 0 and crouch.DuckTime < 1 and crouch.StandTime > 0 and crouch.StandTime < 1,
            "Crouch transition times must be between zero and one second")
        assert(settings.JumpPower > 0, "JumpPower must be positive")
        assert(type(fall.Enabled) == "boolean", "FallDamage.Enabled must be true or false")
        assert(fall.SafeSpeed >= 0 and fall.ReferenceSpeed > fall.SafeSpeed, "Invalid fall speed thresholds")
        assert(fall.ReferenceDamage >= 0 and fall.FloaterScale >= 0, "Invalid fall damage settings")

        movement = settings
        for _, ply in ipairs(player.GetAll()) do applyMovement(ply) end
    end

    --- Applies one server-side impact while leaving normal landing effects intact. Returns nothing.
    ---@param _ BWMovement # Module instance supplied by the hook wrapper.
    ---@param ply Player # Player whose downward motion stopped.
    ---@param inWater boolean # True when the landing occurs in water.
    ---@param onFloater boolean # True when a floating object cushions the landing.
    ---@param speed number # Impact speed in Source units per second.
    local function onLanding(_, ply, inWater, onFloater, speed)
        local fall = movement.FallDamage
        if not fall.Enabled or speed <= fall.SafeSpeed then return end
        if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() then return end
        if ply:InVehicle() or ply:GetMoveType() ~= MOVETYPE_WALK then return end
        if inWater and ply:WaterLevel() >= 2 then return end

        -- Kinetic energy scales with speed squared. Ignore the part absorbed by a safe landing.
        local safe = fall.SafeSpeed * fall.SafeSpeed
        local fraction = (speed * speed - safe) / (fall.ReferenceSpeed * fall.ReferenceSpeed - safe)
        local damage = fraction * fall.ReferenceDamage
        if onFloater then damage = damage * fall.FloaterScale end
        damage = math.floor(damage + 0.5)
        if damage == 0 then return end

        local world = game.GetWorld()
        local impact = DamageInfo()
        impact:SetDamageType(DMG_FALL)
        impact:SetDamage(damage)
        impact:SetAttacker(world)
        impact:SetInflictor(world)
        impact:SetDamagePosition(ply:GetPos())
        ply:TakeDamageInfo(impact)
    end

    --- Installs movement and fall damage rules. Server only. Returns nothing.
    function MODULE:InitServer()
        configure()
        self:Hook("OnReloaded", function()
            -- Keep the previous settings if an edit fails validation during Auto Refresh.
            local ok, err = pcall(configure)
            if not ok then BW.Log.error("[Movement]", err) end
        end)

        -- PlayerSpawn hooks run before sandbox resets speeds. PlayerSetModel runs after that reset,
        -- even when a map transition skips PlayerLoadout.
        self:Hook("PlayerSetModel", function(_, ply) applyMovement(ply) end)

        -- GetFallDamage misses lower impacts. Handle all landings in one place and suppress
        -- the engine's additional damage regardless of mp_falldamage.
        self:Hook("GetFallDamage", function() return 0 end)
        self:Hook("OnPlayerHitGround", onLanding)
    end
end

--- Registers predicted jumps on both sides and applies movement rules on the server. Shared. Returns nothing.
function MODULE:Init()
    -- Sandbox checks for its jump boost in SetupMove. Re-arm jump afterwards so
    -- holding the key does not trigger that boost on every landing.
    self:Hook("Move", repeatJump)

    if SERVER then self:InitServer() end
end
