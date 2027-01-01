---@class BWAdminActions : BWModule # Server handlers for privileged player actions.
local MODULE = MODULE
MODULE.Name = "Admin Actions"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "admin", "adminjail", "proppermissions" }

local admin
local previous, watching, gods, flying = {}, {}, {}, {}
local function deadline(seconds)
    return seconds and seconds > 0 and RealTime() + seconds or 0
end

local function mobile(ply)
    return ply:Alive() and not ply:InVehicle() and not ply:IsFrozen()
        and ply:GetMoveType() == MOVETYPE_WALK and not BW.IsJailed(ply)
end

local function move(ply, pos)
    if not pos or not mobile(ply) or not util.IsInWorld(pos) or BW.Loader.Modules.adminjail:Blocks(pos) then return false end
    local low, high = ply:GetHull()
    local trace = util.TraceHull({ start = pos, endpos = pos, mins = low, maxs = high, mask = MASK_PLAYERSOLID, filter = ply })
    if trace.Hit or trace.StartSolid then return false end
    previous[ply] = ply:GetPos()
    ply:SetLocalVelocity(vector_origin)
    ply:SetPos(pos)
    return true
end

--- Keeps the destination search and return stack shared by all teleport commands. Server only.
---@param ply Player # Authenticated player to move.
---@param other Player # Destination player to approach.
---@return boolean moved # False if no reachable position was found.
function MODULE.Nearby(ply, other)
    if not other:Alive() or ply == other or BW.IsJailed(other) then return false end
    for i = 0, 7 do
        local angle = math.rad(other:EyeAngles().y + i * 45)
        local pos = other:GetPos() + Vector(math.cos(angle) * 64, math.sin(angle) * 64, 6)
        local trace = util.TraceLine({ start = other:WorldSpaceCenter(), endpos = pos, filter = other })
        if not trace.Hit and move(ply, pos) then return true end
    end
    return false
end

local function stopWatching(ply)
    if not watching[ply] then return false end
    watching[ply] = nil
    if IsValid(ply) then
        ply:UnSpectate()
        ply:Spawn()
    end
    return true
end

local function stopFlying(ply)
    if IsValid(ply) and ply:GetMoveType() == MOVETYPE_NOCLIP then ply:SetMoveType(MOVETYPE_WALK) end
    flying[ply] = nil
end

local function release(ply)
    if IsValid(ply) and gods[ply] then ply:GodDisable() end
    if flying[ply] then stopFlying(ply) end
    previous[ply], gods[ply] = nil, nil
end

--- Moves a player to a traced location or the previous position. Server only.
---@param target Player # Authenticated player to reposition.
---@param pos? Vector # Destination, omitted to return to the last saved position.
---@return boolean moved # False if the position is unavailable or the player cannot move.
function MODULE.Move(target, pos)
    return move(target, pos or previous[target])
end

--- Applies or releases a sentence for the current connection. Server only.
---@param target Player # Live target authorized by the router.
---@param enabled boolean # True to confine, false to release.
---@param seconds? integer # Duration in seconds, zero or absent for no timer.
---@return boolean changed # False if the transition is unavailable.
---@return string? problem # Text.Admin key for placement conflicts, absent when there is no conflict.
function MODULE.SetJailed(target, enabled, seconds)
    local jail = BW.Loader.Modules.adminjail
    if not enabled then return jail:Release(target) end
    local changed, problem = jail:Confine(target, seconds or 0)
    if not changed then return false, problem end
    flying[target] = nil
    return true
end

--- Starts or ends a monitored observer session. Server only.
---@param ply Player # Observer issuing the command.
---@param target? Player # Authorized living player to follow, omitted to end the session.
---@param seconds? integer # Maximum viewing time in seconds, zero or absent for no timer.
---@param view? string # Use eyes for the target's perspective, otherwise the chase camera.
---@return boolean changed # False if the requested transition is unavailable.
function MODULE.Spectate(ply, target, seconds, view)
    if not target then return stopWatching(ply) end
    if not watching[ply] and not mobile(ply) or not target:Alive() or BW.IsJailed(ply) then return false end
    ply:Spectate(view == "eyes" and OBS_MODE_IN_EYE or OBS_MODE_CHASE)
    ply:SpectateEntity(target)
    watching[ply] = { target = target, expires = deadline(seconds) }
    return true
end

--- Toggles free flight with automatic revocation when access changes. Server only.
---@param ply Player # Authorized player requesting a movement change.
---@param seconds? integer # Time until automatic landing, in seconds. Zero or absent toggles flight.
---@return boolean changed # False when the current player state prevents free movement.
function MODULE.ToggleNoclip(ply, seconds)
    if BW.IsJailed(ply) then return false end
    if ply:GetMoveType() == MOVETYPE_NOCLIP then
        if seconds and seconds > 0 then flying[ply] = deadline(seconds) else stopFlying(ply) end
    elseif mobile(ply) then
        ply:SetMoveType(MOVETYPE_NOCLIP)
        flying[ply] = deadline(seconds)
    else return false end
    return true
end

--- Restarts a life outside observer mode. Server only.
---@param target Player # Authorized player to respawn.
---@return boolean spawned # False while spectating or occupying a vehicle.
function MODULE.Respawn(target)
    if target:InVehicle() or watching[target] or BW.IsJailed(target) then return false end
    target:Spawn()
    return true
end

--- Changes only invulnerability granted by this module. Server only.
---@param target Player # Authorized recipient.
---@param actor? Player|table # Granting administrator or console identity, omitted to revoke the effect.
---@param seconds? integer # Time until automatic revocation, in seconds. Zero or absent for no timer.
---@return boolean changed # False if dead or already in the requested state.
function MODULE.SetGod(target, actor, seconds)
    if not target:Alive() then return false end
    if actor then
        if target:HasGodMode() and not gods[target] then return false end
        target:GodEnable()
    else
        if not gods[target] then return false end
        target:GodDisable()
    end
    gods[target] = actor and { actor = actor, expires = deadline(seconds) } or nil
    return true
end

--- Monitors active commands and releases temporary player states on respawn. Server only. Returns nothing.
function MODULE:Init()
    if not BW.Config.Admin.Enabled then return end
    admin = BW.Loader.Modules.admin
    --- Server modules resolve the permission authority for this realm.
    ---@cast admin BWServerAdmin
    self:Hook("PlayerNoClip", function(_, ply, on)
        if on and (not mobile(ply) or not admin:Can(ply, "cmd.noclip")) then return false end
    end)
    self:Hook("PlayerSpawn", function(_, ply)
        watching[ply] = nil
        release(ply)
    end)
    self:Hook("PlayerDisconnected", function(_, ply)
        watching[ply] = nil
        release(ply)
        for viewer, session in pairs(watching) do
            if session.target == ply then stopWatching(viewer) end
        end
    end)
    self:Hook("CanPlayerEnterVehicle", function(_, ply)
        if ply:IsFrozen() then return false end
    end)
    self:Timer("Watchers", 1, 0, function()
        local now = RealTime()
        for viewer, session in pairs(watching) do
            if session.expires > 0 and session.expires <= now or not admin:Can(viewer, "cmd.spectate")
                or BW.IsHidden(session.target, viewer) or not admin:CanTarget(viewer, session.target) then stopWatching(viewer) end
        end
        for ply, expires in pairs(flying) do
            if expires > 0 and expires <= now or not admin:Can(ply, "cmd.noclip") then stopFlying(ply) end
        end
        for target, grant in pairs(gods) do
            local actor = grant.actor
            if grant.expires > 0 and grant.expires <= now or not admin:Can(actor, "cmd.god")
                or actor ~= target and not admin:CanTarget(actor, target) then
                if IsValid(target) then target:GodDisable() end
                gods[target] = nil
            end
        end
    end)
end

--- Releases observer mode, noclip and invulnerability on shutdown. Server only. Returns nothing.
function MODULE:Shutdown()
    for ply in pairs(watching) do stopWatching(ply) end
    for _, ply in player.Iterator() do release(ply) end
end
