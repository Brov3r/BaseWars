---@class BWCPPI : BWModule # Adapts the BaseWars owner and permission checks to CPPI 1.3.
---@field Installed boolean # True while this module owns the global CPPI interface.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "CPPI"
MODULE.Author = "Brov3r"
MODULE.Dependencies = SERVER and { "ownership", "propprotection", "spawnrestrictions", "factionmanager" }
    or { "propprotection" }

---@type BWPropProtection # Access rules and private friend lists for the current realm.
local rules
---@type BWOwnership # Authoritative server ownership records.
local ownership
---@type BWSpawnRestrictions # Server rules for Sandbox tool modes.
local tools
---@type BWFactionManager # Server faction damage policy.
local factions
local entities, players
local api = { CPPI_DEFER = -1, CPPI_NOTIMPLEMENTED = -2 }
local methods = {}

--- Identifies this protection provider. Shared.
---@return string name # Name displayed by CPPI-aware addons.
function api.GetName() return "BaseWars Prop Protection" end

--- Announces the implementation version. Shared.
---@return string version # Version of the BaseWars adapter.
function api.GetVersion() return "1.0" end

--- Announces the CPPI revision. Shared.
---@return number revision # Numeric CPPI interface version.
function api.GetInterfaceVersion() return 1.3 end

-- Legacy IDs are only used at the CPPI boundary. Never guess between colliding IDs.
local function byUID(uid)
    if type(uid) ~= "string" and type(uid) ~= "number" then return end
    local id, match = tostring(uid), nil
    for _, ply in player.Iterator() do
        if tostring(ply:UniqueID()) == id then
            if match then return end
            match = ply
        end
    end
    return match
end

--- Resolves an online player's legacy UID with either CPPI calling convention. Shared.
---@param first string|number|table # UID for a direct call, or the CPPI table for a method call.
---@param uid? string|number # UID supplied after the implicit receiver in a method call.
---@return string? name # Online name, or nil for an unknown or ambiguous UID.
function api.GetNameFromUID(first, uid)
    local ply = byUID(first == api and uid or first)
    if ply then return ply:Nick() end
end

--- Returns connected friends of the player receiving this method. Shared.
---@param ply Player # Player whose outgoing grants are requested.
---@return Player[]|integer friends # Private list, or CPPI_NOTIMPLEMENTED for another player on a client.
local function getFriends(ply)
    if CLIENT and ply ~= LocalPlayer() then return api.CPPI_NOTIMPLEMENTED end
    if not BW.Config.PropProtection.Enabled then return {} end
    return rules:GetFriends(ply)
end

--- Gets the online owner and CPPI UID without exposing permission records. Shared.
---@return Player? owner # Online player, or nil for world property and disconnected owners.
---@return string|integer|nil uid # Legacy UID, nil for world property, or CPPI_NOTIMPLEMENTED for offline clients.
function methods:CPPIGetOwner()
    if not IsValid(self) or self.IsBWWorldPickup then return nil, nil end
    if SERVER then
        local owner, _, uid = ownership:GetObjectOwner(self)
        return owner, uid
    end
    local key = self:GetNWString("bw_PropOwner", "")
    if key == "" then return nil, nil end
    local botID = tonumber(key:match("^bot:(%d+)$") or "")
    local owner = botID and Player(botID) or player.GetBySteamID64(key)
    if IsValid(owner) then
        --- A successful SteamID64 lookup yields a player rather than the offline sentinel.
        ---@cast owner Player
        --- CPPI requires the legacy identifier as the second return value.
        ---@diagnostic disable-next-line: deprecated
        return owner, tostring(owner:UniqueID())
    end
    return nil, api.CPPI_NOTIMPLEMENTED
end

if SERVER then
    --- Transfers or clears ownership. Server only.
    ---@param ply? Player # Verified new owner, or nil to clear the current record.
    ---@return boolean assigned # False for an invalid target, player or vetoed transfer.
    function methods:CPPISetOwner(ply)
        return ownership:SetObjectOwner(self, ply)
    end

    --- Transfers ownership using a legacy UID. Server only.
    ---@param uid? string|number # UniqueID of one connected player. Nil clears ownership.
    ---@return boolean assigned # False for unknown, ambiguous or rejected owners.
    function methods:CPPISetOwnerUID(uid)
        local ply = byUID(uid)
        if uid ~= nil and not ply then return false end
        return ownership:SetObjectOwner(self, ply)
    end

    --- Checks both the role allowlist and object ownership. Server only.
    ---@param ply Player # Player wielding the Tool Gun.
    ---@param mode string # Lowercase Sandbox tool ID.
    ---@return boolean allowed # False for unavailable tools or missing object permissions.
    function methods:CPPICanTool(ply, mode)
        return type(mode) == "string" and rules:CanTouch(ply, self, rules.Toolgun, mode)
            and tools:IsAllowed(BW.RoleID(ply), "Tools", mode)
    end

    --- Checks physics gun access. Server only.
    ---@param ply Player # Player attempting to move or freeze the entity.
    ---@return boolean allowed # True if the physics gun permission is present.
    function methods:CPPICanPhysgun(ply)
        return rules:CanTouch(ply, self, rules.Physgun)
    end

    --- Checks gravity gun pickup access. Server only.
    ---@param ply Player # Player wielding the gravity gun.
    ---@return boolean allowed # True if the gravity gun permission is present.
    function methods:CPPICanPickup(ply)
        return rules:CanTouch(ply, self, rules.Gravgun)
    end

    --- Disallows gravity gun launches independently of pickup grants. Server only.
    ---@param ply Player # Player attempting to punt an object.
    ---@return boolean allowed # Always false, including for the owner and administrators.
    function methods:CPPICanPunt(ply)
        return false
    end

    --- Checks use-key lifting while leaving ordinary door and pickup interactions available. Server only.
    ---@param ply Player # Player pressing the use key.
    ---@return boolean allowed # False for invalid actors or protected objects without hand access.
    function methods:CPPICanUse(ply)
        if not IsValid(self) or not isentity(ply) or not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() then return false end
        local class = self:GetClass()
        if class == "spawned_money" or class == "spawned_weapon" then return true end
        if class == "bw_keypad" then return self:CanUse(ply) end
        if self.IsBWBooster or self.IsBWDispenser or self.IsBWPublicSupply or self.IsBWStorage or self.IsBWTurret
            or self.IsBWBase and self.Media then
            return self:CanUse(ply)
        end
        return not rules:IsProtectedObject(self) or rules:CanTouch(ply, self, rules.Hands)
    end

    --- Checks the faction damage veto without inflicting damage. Server only.
    ---@param ply Player # Player responsible for the damage.
    ---@return boolean allowed # False for invalid actors or protected allies.
    function methods:CPPICanDamage(ply)
        return IsValid(self) and isentity(ply) and IsValid(ply) and ply:IsPlayer() and factions:CanDamage(ply, self)
    end

    --- Checks access to Sandbox drive mode. Server only.
    ---@param ply Player # Player requesting control.
    ---@return boolean allowed # False unless the player owns this entity.
    function methods:CPPIDrive(ply)
        return not self.IsBWSpawnPoint and rules:CanEdit(ply, self)
    end

    --- Checks access to a context menu property. Server only.
    ---@param ply Player # Player opening the property.
    ---@param property string # Sandbox property identifier.
    ---@return boolean allowed # False for non-owners or invalid property names.
    function methods:CPPICanProperty(ply, property)
        return type(property) == "string" and rules:CanEdit(ply, self)
            and (not self.IsBWSpawnPoint or property == "bw_sell" or property == "bw_upgrade")
    end

    --- Checks access to an editable variable. Server only.
    ---@param ply Player # Player requesting the edit.
    ---@param key string # Entity variable name.
    ---@param value string # Proposed serialized value.
    ---@param editor table # Sandbox editor description, including any admin restriction.
    ---@return boolean allowed # False for invalid arguments, non-owners and restricted edits.
    function methods:CPPICanEditVariable(ply, key, value, editor)
        return type(key) == "string" and type(value) == "string" and type(editor) == "table"
            and not self.IsBWSpawnPoint and rules:CanEdit(ply, self) and (not editor.AdminOnly or ply:IsAdmin())
    end
end

--- Removes only this adapter's methods on shutdown or disable. Shared. Returns nothing.
function MODULE:Shutdown()
    if not self.Installed then return end
    if _G.CPPI == api then _G.CPPI = nil end
    for name, fn in pairs(methods) do
        if entities[name] == fn then entities[name] = nil end
    end
    if players.CPPIGetFriends == getFriends then players.CPPIGetFriends = nil end
    self.Installed = false
end

local function updateAdapter(mod)
    if not BW.Config.CPPI.Enabled then mod:Shutdown() return end
    if mod.Installed then return end
    if _G.CPPI or players.CPPIGetFriends then
        BW.Log.warn("[CPPI]", "Another provider is already installed. Skipping the BaseWars adapter.")
        return
    end
    for name in pairs(methods) do
        if entities[name] then
            BW.Log.warn("[CPPI]", "Skipping the BaseWars adapter. Entity method already registered:", name)
            return
        end
    end
    -- CPPI requires a global discovery table even when the loader uses private environments.
    _G.CPPI = api
    for name, fn in pairs(methods) do entities[name] = fn end
    players.CPPIGetFriends = getFriends
    mod.Installed = true
end

local function configure(mod)
    updateAdapter(mod)
    -- A conflicting provider can prevent installation even when the adapter is enabled.
    if SERVER then ownership:Publish(mod.Installed == true) end
end

--- Exposes CPPI independently of the Sandbox protection hooks. Shared. Returns nothing.
function MODULE:Init()
    rules = assert(BW.Loader.Modules.propprotection)
    if SERVER then
        ownership = assert(BW.Loader.Modules.ownership)
        factions = assert(BW.Loader.Modules.factionmanager)
        tools = assert(BW.Loader.Modules.spawnrestrictions)
    end
    entities, players = FindMetaTable("Entity"), FindMetaTable("Player")
    self:Hook("OnReloaded", configure)
    configure(self)
end
