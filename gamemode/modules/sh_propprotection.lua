---@class BWPropProtection : BWModule # Permission bits and server policy shared by Sandbox, CPPI and the Q menu.
---@field Groups table<string, integer> # Server-wide grants per ownership state. Missing rows grant nothing.
---@field Grants table<string, table<string, integer>> # Server-only outgoing permissions indexed by account keys.
---@field Personal table<number, integer> # Client-only private grants indexed by current connection ID.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Prop Protection"
MODULE.Author = "Brov3r"
MODULE.Dependencies = SERVER and { "ownership" } or {}

-- The five low bits are also the SQLite and wire representation.
MODULE.Friend, MODULE.Physgun, MODULE.Hands, MODULE.Gravgun, MODULE.Toolgun = 1, 2, 4, 8, 16
MODULE.FlagBits = 5
MODULE.Action = {
    Snapshot = 0, Personal = 1, GLOBAL = 2, WORLD = 3, DISCONNECTED = 4,
    Freeze = 5, Remove = 6, Cleanup = 7, Error = 8
}
MODULE.GroupNames = { [2] = "GLOBAL", [3] = "WORLD", [4] = "DISCONNECTED" }

---@type BWOwnership # Server authority for connection and entity keys.
local ownership

--- Checks the configured roles independently of Sandbox admin cleanup privileges. Shared.
---@param ply Player # Player requesting a server-wide permission edit.
---@return boolean allowed # False unless the exact user group is enabled in the config.
function MODULE:CanManageGroups(ply)
    return IsValid(ply) and ply:IsPlayer() and BW.HasAccess(ply, "props.manage",
        BW.Config.PropProtection.AdminGroups[ply:GetUserGroup()] == true)
end

--- Lists online friends without exposing other players' private grants to clients. Shared.
---@param ply Player # Owner whose outgoing friendship list is requested. Only LocalPlayer is available on clients.
---@return Player[] friends # Up to 64 connected friends as required by CPPI. Empty until permissions arrive.
function MODULE:GetFriends(ply)
    local friends = {}
    if CLIENT and ply ~= LocalPlayer() then return friends end
    local grants = SERVER and self.Grants[ownership:GetKey(ply)] or self.Personal
    if not grants then return friends end
    for _, other in player.Iterator() do
        local key = SERVER and ownership:GetKey(other) or other:UserID()
        if other ~= ply and bit.band(grants[key] or 0, self.Friend) ~= 0 then
            friends[#friends + 1] = other
            if #friends == 64 then break end
        end
    end
    return friends
end

if CLIENT then
    --- Keeps confirmed settings across client-side Lua refresh. Client only. Returns nothing.
    function MODULE:Init()
        self.State.personal = self.State.personal or {}
        self.State.groups = self.State.groups or {}
        self.Personal, self.Groups = self.State.personal, self.State.groups
    end
    return
end

-- Cleanup commands and damage modifiers intentionally distinguish props from equipment.
local physical = { prop_physics = true, prop_physics_multiplayer = true, prop_physics_override = true }

--- Identifies ordinary physical props for prop-only operations. Server only.
---@param ent Entity # Object to classify by its actual class, independent of model and owner.
---@return boolean prop # False for invalid entities and all non-prop classes.
function MODULE:IsProp(ent)
    return IsValid(ent) and physical[ent:GetClass()] == true
end

--- Selects objects covered by manipulation grants and Physics Gun collision protection. Server only.
---@param ent Entity # Candidate object, including equipment, vehicles and physical map props.
---@return boolean protected # False for actors, weapons, constraints and non-physical map infrastructure.
function MODULE:IsProtectedObject(ent)
    if not IsValid(ent) or ent:IsMarkedForDeletion() or ent:IsWorld() or ent:IsPlayer()
        or ent:IsNPC() or ent:IsNextBot() or ent:IsWeapon() or ent:IsConstraint() then return false end

    -- Include stationary equipment without opening map doors and brush logic to WORLD grants.
    return self:IsProp(ent) or ent:IsVehicle() or ent:IsScripted() or ent:GetMoveType() == MOVETYPE_VPHYSICS
        or (not ent:CreatedByMap() and ent:IsSolid())
end

---@class BWProtectedEntity : Entity # Sandbox entity with an optional physics gun veto.
---@field PhysgunDisabled? boolean # True for entities that explicitly reject physics gun pickup.
---@field IsBWBase? boolean # True for BaseWars equipment with separate hand and Gravity Gun restrictions.
---@field FreezeDisabled? boolean # True when BaseWars equipment must stay movable.

--- Checks the object's freeze policy independently of the holder's permissions. Server only.
---@param ent Entity # Purchased object or a member of a Physics Gun assembly.
---@return boolean allowed # False for invalid objects, vehicles and equipment that requires motion.
function MODULE:CanFreeze(ent)
    if not IsValid(ent) or ent.BWJailPanel or ent:IsVehicle() then return false end
    --- Only BaseWars equipment opts into class-specific freeze restrictions.
    ---@cast ent BWProtectedEntity
    return not (ent.IsBWBase and ent.FreezeDisabled)
end

local function pickupDisabled(ent, flag)
    --- Sandbox also honors PhysgunDisabled on entities outside BaseWars.
    ---@cast ent BWProtectedEntity
    if flag == MODULE.Physgun then return ent.PhysgunDisabled end
    if not ent.IsBWBase then return false end

    --- Only equipment derived from bw_base opts into these additional restrictions.
    ---@cast ent BWBaseEntity
    return (flag == MODULE.Hands and ent.GrabDisabled) or (flag == MODULE.Gravgun and ent.GravgunDisabled)
end

--- Tests a single manipulation permission. Sandbox can still impose its own restrictions. Server only.
---@param ply Player # Player attempting to manipulate the object.
---@param ent Entity # Target entity, possibly a physical map prop.
---@param flag integer # Physgun, Hands, Gravgun or Toolgun bit from this module.
---@param mode? string # Required for Toolgun only. Remover can never delete a world prop.
---@return boolean allowed # False for unavailable players, forbidden targets or missing grants.
function MODULE:CanTouch(ply, ent, flag, mode)
    local key = ownership:GetKey(ply)
    if not key or not ply:Alive() or not IsValid(ent) or ent:IsPlayer() or ent:IsWorld() then return false end
    if BW.IsJailed(ply) or BW.IsBuildBanned(ply) or ent.BWJailPanel or pickupDisabled(ent, flag) then return false end
    local owner, ownerKey = ownership:GetObjectOwner(ent)
    if owner == ply then return true end
    if not BW.Config.PropProtection.Enabled or not self:IsProtectedObject(ent) then return false end
    if not ownerKey then
        if flag == self.Toolgun and mode == "remover" then return false end
        return bit.band(self.Groups.WORLD or 0, flag) ~= 0
    end
    if not owner then return bit.band(self.Groups.DISCONNECTED or 0, flag) ~= 0 end
    local grants = self.Grants[ownerKey]
    return bit.band(self.Groups.GLOBAL or 0, flag) ~= 0 or bit.band(grants and grants[key] or 0, flag) ~= 0
end

--- Checks owner-only Sandbox actions that cannot be delegated through physics grants. Server only.
---@param ply Player # Player requesting a property, variable edit or drive mode.
---@param ent Entity # Object to be modified.
---@return boolean allowed # True only for a living, authenticated owner.
function MODULE:CanEdit(ply, ent)
    return ownership:GetKey(ply) ~= nil and ply:Alive() and not BW.IsJailed(ply) and not BW.IsBuildBanned(ply)
        and IsValid(ent) and not ent.BWJailPanel and ownership:GetObjectOwner(ent) == ply
end

--- Drops objects whose current holders have just lost permission. Server only. Returns nothing.
function MODULE:RecheckHolds()
    for ply, held in pairs(self.State.held) do
        if not self:CanTouch(ply, held.ent, held.flag) then
            self.State.held[ply] = nil
            if IsValid(ply) and IsValid(held.ent) then ply:DropObject(held.ent) end
        end
    end
end

local function restrict(flag)
    return function(mod, ply, ent)
        if BW.IsJailed(ply) or BW.IsBuildBanned(ply) or IsValid(ent) and ent.BWJailPanel then return false end
        if BW.Config.PropProtection.Enabled then
            if not mod:CanTouch(ply, ent, flag) then return false end
        elseif IsValid(ent) and ent.IsBWBase and pickupDisabled(ent, flag) then
            -- Disabling ownership checks must not unlock an immovable device.
            return false
        end
    end
end

local function track(flag)
    return function(mod, ply, ent)
        if IsValid(ent) and ent:IsPlayer() then return end
        if BW.Config.PropProtection.Enabled then mod.State.held[ply] = { ent = ent, flag = flag } end
    end
end

local function release(mod, ply)
    mod.State.held[ply] = nil
end

local function ownerOnly(mod, ply, ent)
    if BW.IsJailed(ply) or BW.IsBuildBanned(ply) or IsValid(ent) and ent.BWJailPanel then return false end
    if BW.Config.PropProtection.Enabled and not mod:CanEdit(ply, ent) then return false end
end

--- Vetoes unauthorized actions while letting Sandbox and entity-specific restrictions run. Server only. Returns nothing.
function MODULE:Init()
    ownership = assert(BW.Loader.Modules.ownership)
    self.State.held = self.State.held or {}
    self.State.grants = self.State.grants or {}
    self.Groups, self.Grants = {}, self.State.grants

    local physgun, gravity = restrict(self.Physgun), restrict(self.Gravgun)
    self:Hook("PhysgunPickup", function(mod, ply, ent)
        if BW.Config.Admin.Enabled and IsValid(ent) and ent:IsPlayer() then
            local control = BW.Loader.Modules.adminphysgun
            return control ~= nil and control:CanPickUp(ply, ent)
        end
        return physgun(mod, ply, ent)
    end)
    self:Hook("CanPlayerUnfreeze", physgun)
    self:Hook("OnPhysgunFreeze", function(mod, _, _, ent, ply)
        if not BW.Config.PropProtection.Enabled and not (IsValid(ent) and ent.IsBWBase) then return end
        if not mod:CanFreeze(ent) then return false end
        return physgun(mod, ply, ent)
    end)
    self:Hook("AllowPlayerPickup", restrict(self.Hands))
    self:Hook("GravGunPickupAllowed", gravity)
    self:Hook("GravGunPunt", gravity)
    self:Hook("CanDrive", ownerOnly)
    self:Hook("CanProperty", function(mod, ply, _, ent) return ownerOnly(mod, ply, ent) end)
    self:Hook("CanEditVariable", function(mod, ent, ply) return ownerOnly(mod, ply, ent) end)

    self:Hook("OnPhysgunPickup", track(self.Physgun))
    self:Hook("GravGunOnPickedUp", track(self.Gravgun))
    self:Hook("OnPlayerPhysicsPickup", track(self.Hands))
    self:Hook("PhysgunDrop", release)
    self:Hook("GravGunOnDropped", release)
    self:Hook("OnPlayerPhysicsDrop", release)
    self:Hook("PlayerDisconnected", release)
end
