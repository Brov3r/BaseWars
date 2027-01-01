---@class BWSpawnRestrictions : BWModule # Shares role permissions between the Q menu and Sandbox action checks.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Spawn Restrictions"
MODULE.Author = "Brov3r"
MODULE.Dependencies = SERVER and { "propprotection", "prophealth" } or {}

--- Checks the server switch for a built-in construction mode before role permissions. Shared.
---@param mode string # Lowercase BaseWars Tool Gun mode.
---@return boolean enabled # False for disabled or unknown modes, including for administrators.
function MODULE:BuildToolEnabled(mode)
    local enabled = BW.Config.SpawnMenu.BuildTools[mode]
    if enabled == nil then return false end
    if CLIENT then return GetGlobalBool("bw_enabled_" .. mode, enabled) end
    return enabled == true
end

--- Resolves an exact role override after global switches and before the shared allowlist. Shared.
---@param group string # Current GetUserGroup result. Unknown groups inherit the defaults.
---@param list "Tabs"|"Tools" # Creation tab permissions or Tool Gun mode permissions.
---@param id string # Stable tab ID or lowercase tool mode, independent of the displayed label.
---@param custom? boolean # True for a tab registered through the BaseWars API. Omit for Sandbox and addons.
---@return boolean allowed # Defaults to true for custom tabs and enabled built-in modes only.
function MODULE:IsAllowed(group, list, id, custom)
    local builtin = list == "Tools" and BW.Config.SpawnMenu.BuildTools[id] ~= nil
    if builtin and not self:BuildToolEnabled(id) then return false end
    local role = BW.Role(group)
    local overrides = role and role.SpawnMenu and role.SpawnMenu[list]
    if type(overrides) == "boolean" then return overrides end
    if overrides and overrides[id] ~= nil then return overrides[id] == true end
    local setting = BW.Config.SpawnMenu[list][id]
    if setting ~= nil then return setting == true end
    return builtin or list == "Tabs" and custom == true
end

local function alive(ply)
    return IsValid(ply) and ply:IsPlayer() and ply:Alive() and not BW.IsJailed(ply) and not BW.IsBuildBanned(ply)
end

---@type BWPropHealth # The same model index supplies the server allowlist and health values.
local props

local function canSpawnModel(mod, ply, model)
    if not alive(ply) or type(model) ~= "string" or model == "" then return false end
    local group = BW.RoleID(ply)
    if mod:IsAllowed(group, "Tabs", "spawnlists") then return end
    if not mod:IsAllowed(group, "Tabs", "props", true) then return false end

    if not props:Find(model) then return false end
end

-- A nil result leaves Sandbox limits and entity-specific permission checks in control.
local function requireTab(id)
    return function(mod, ply)
        if not alive(ply) or not mod:IsAllowed(BW.RoleID(ply), "Tabs", id) then return false end
    end
end

local function canArmDupe(mod, ply)
    if not alive(ply) then return false end
    local group = BW.RoleID(ply)
    if not mod:IsAllowed(group, "Tabs", "dupes") or not mod:IsAllowed(group, "Tools", "duplicator") then
        return false
    end
end

---@type BWPropProtection # Owner-only by default, with explicit grants for physical props.
local protection

local function canTool(mod, ply, trace, mode, _, button)
    if not alive(ply) or not mod:IsAllowed(BW.RoleID(ply), "Tools", mode) then return false end
    if CLIENT then return end

    local target = trace.Entity
    if not IsValid(target) or target:IsWorld() then return end
    if not protection:CanTouch(ply, target, protection.Toolgun, mode) then return false end

    -- Right-click removal affects the entire assembly, including props outside the trace.
    if mode == "remover" and button == 2 then
        for _, ent in pairs(constraint.GetAllConstrainedEntities(target)) do
            if not protection:CanTouch(ply, ent, protection.Toolgun, mode) then return false end
        end
    end
end

--- Enforces the same restrictions on direct console requests and menu actions. Shared. Returns nothing.
function MODULE:Init()
    self:Hook("CanArmDupe", canArmDupe)
    self:Hook("CanTool", canTool)
    if CLIENT then
        self:Hook("SpawnMenuOpen", function()
            if not alive(LocalPlayer()) then return false end
        end)
        return
    end

    protection = assert(BW.Loader.Modules.propprotection)
    props = assert(BW.Loader.Modules.prophealth)
    -- gm_spawn checks the spawnlist first. Duplications can reach the type-specific hooks directly.
    self:Hook("PlayerSpawnObject", canSpawnModel)
    self:Hook("PlayerSpawnProp", canSpawnModel)
    self:Hook("PlayerSpawnRagdoll", requireTab("ragdolls"))
    self:Hook("PlayerSpawnEffect", requireTab("effects"))
    self:Hook("PlayerSpawnVehicle", requireTab("vehicles"))
    self:Hook("PlayerSpawnNPC", requireTab("npcs"))
    self:Hook("PlayerSpawnSENT", requireTab("entities"))
    self:Hook("PlayerSpawnSWEP", requireTab("weapons"))
    self:Hook("PlayerGiveSWEP", requireTab("weapons"))
end
