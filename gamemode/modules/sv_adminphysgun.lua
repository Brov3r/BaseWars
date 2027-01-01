---@class BWAdminPhysgun : BWModule # Staff pickup permissions and player freezes.
local MODULE = MODULE
MODULE.Name = "Player Physics Gun"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "admin", "propprotection" }

local admin, cfg
local held, locked, holder = {}, {}, {}

local function valid(ply)
    return IsValid(ply) and ply:IsPlayer() and ply:Alive() and not ply:InVehicle() and not BW.IsJailed(ply)
end

local function canUse(ply, target, permission)
    if not cfg or not cfg.Enabled or not valid(ply) or not valid(target) or ply:IsFrozen() or BW.IsBuildBanned(ply) then return false end
    local gun = ply:GetActiveWeapon()
    return IsValid(gun) and gun:GetClass() == "weapon_physgun"
        and ply:GetShootPos():DistToSqr(target:GetPos()) <= cfg.Range ^ 2
        and admin:Can(ply, permission) and admin:CanTarget(ply, target)
end

--- Allows staff to move walking players and players frozen by this module. Server only.
---@param ply Player # Physics gun operator.
---@param target Player # Player being picked up.
---@return boolean allowed # False for unauthorized pickups, occupied targets or incompatible movement states.
function MODULE:CanPickUp(ply, target)
    if not canUse(ply, target, "physgun.move") or holder[target] or held[ply] then return false end
    if locked[target] then return target:GetMoveType() == MOVETYPE_NONE end
    return not target:IsFrozen() and target:GetMoveType() == MOVETYPE_WALK
end

local function restore(target, movement)
    if not IsValid(target) then return end
    target:SetLocalVelocity(vector_origin)
    if target:GetMoveType() == MOVETYPE_NONE then target:SetMoveType(movement) end
end

--- Releases a movement lock created by this module. Server only.
---@param target Player # Player being released, possibly disconnecting.
---@return boolean changed # False when the player was not locked.
function MODULE.Unfreeze(target)
    local lock = locked[target]
    if not lock then return false end
    locked[target] = nil
    if IsValid(target) then
        target:Freeze(false)
        -- A timed freeze can expire while the gun still controls movement.
        if not holder[target] then restore(target, lock.movement) end
    end
    return true
end

--- Locks a living player in place, including in midair. Server only.
---@param target Player # Player authorized by the command or Physics Gun checks.
---@param seconds? integer # Seconds before release, omitted or zero for a manual release.
---@return boolean changed # False when the target cannot be frozen.
function MODULE.Freeze(target, seconds)
    if locked[target] and valid(target) then
        locked[target].expires = seconds and seconds > 0 and RealTime() + seconds
        return true
    end
    if not valid(target) or target:IsFrozen() or holder[target] or target:GetMoveType() ~= MOVETYPE_WALK then return false end
    locked[target] = { movement = target:GetMoveType(), expires = seconds and seconds > 0 and RealTime() + seconds }
    target:SetLocalVelocity(vector_origin)
    target:SetMoveType(MOVETYPE_NONE)
    target:Freeze(true)
    return true
end

local function reportLock(ply, target, lockedNow)
    local text = BW.Config.Text.Admin
    admin:Log("admin", ply, target, lockedNow and text.Locked or text.Released)
    local gateway = BW.Loader.Modules.adminnet
    if gateway then gateway:Announce(ply, lockedNow and "freeze" or "unfreeze", target:Nick()) end
end

local function drop(ply, target, lock)
    if not target or held[ply] ~= target then return end
    held[ply], holder[target] = nil, nil
    -- Right-click must also preserve the original freeze deadline.
    if locked[target] then return end
    restore(target, MOVETYPE_WALK)
    if lock and cfg.Freeze and canUse(ply, target, "physgun.freeze") and MODULE.Freeze(target) then
        reportLock(ply, target, true)
    end
end

local function release(ply, lock)
    local target = held[ply]
    if not target then return end
    drop(ply, target, lock)
    if IsValid(ply) and IsValid(target) then ply:DropObject(target) end
end

local function clear(_, ply)
    release(ply)
    if holder[ply] then release(holder[ply]) end
    MODULE.Unfreeze(ply)
end

--- Keeps command freezing available independently of Physics Gun pickup. Server only. Returns nothing.
function MODULE:Init()
    cfg = nil
    if not BW.Config.Admin.Enabled then return end
    cfg, admin = BW.Config.Admin.Physgun, BW.Loader.Modules.admin
    --- Server modules resolve the permission authority for this realm.
    ---@cast admin BWServerAdmin
    self:Hook("PlayerDeath", clear)
    self:Hook("PlayerSpawn", clear)
    self:Hook("PlayerDisconnected", clear)
    self:Hook("CanPlayerSuicide", function(_, ply)
        if locked[ply] or holder[ply] then return false end
    end)
    self:Timer("Locks", 0.25, 0, function()
        local now = RealTime()
        for target, lock in pairs(locked) do
            if lock.expires and lock.expires <= now then MODULE.Unfreeze(target) end
        end
    end)
    if not cfg.Enabled then return end
    self:Hook("OnPhysgunPickup", function(mod, ply, target)
        if not IsValid(target) or not target:IsPlayer() then return end
        if not mod:CanPickUp(ply, target) then ply:DropObject(target) return end
        held[ply], holder[target] = target, ply
        target:SetMoveType(MOVETYPE_NONE)
        admin:Log("admin", ply, target, BW.Config.Text.Admin.Pickup)
    end)
    self:Hook("PhysgunDrop", function(_, ply, target)
        if held[ply] then drop(ply, target, IsValid(ply) and ply:KeyDown(IN_ATTACK2)) end
    end)
    self:Hook("KeyPress", function(_, ply, button)
        if button == IN_ATTACK2 and held[ply] and cfg.Freeze then release(ply, true) end
    end)
    self:Hook("OnPhysgunReload", function(_, _, ply)
        if not cfg.Freeze or not valid(ply) then return end
        local target = ply:GetEyeTrace().Entity
        if not locked[target] then return end
        if canUse(ply, target, "physgun.freeze") and MODULE.Unfreeze(target) then
            reportLock(ply, target, false)
        end
        return false
    end)
    self:Timer("Holds", 0.2, 0, function()
        for ply, target in pairs(held) do
            if not canUse(ply, target, "physgun.move") then release(ply) end
        end
    end)
end

--- Releases only movement locks created by this module. Server only. Returns nothing.
function MODULE:Shutdown()
    for ply in pairs(held) do release(ply) end
    for target in pairs(locked) do MODULE.Unfreeze(target) end
end
