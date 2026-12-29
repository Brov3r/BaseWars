---@class BWPropModel # An allowed Props tab model and its optional durability overrides.
---@field Model string # Lowercase model path relative to the game directory.
---@field Health? integer # Starting and maximum HP, falling back to PropPhysics.DefaultHealth.
---@field Destructible? boolean # Per-model damage switch. Omit to follow PropPhysics.Destructible.

---@class BWPropHealth : BWModule # Shares model settings between spawn restrictions, previews and server damage.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Prop Health"
MODULE.Author = "Brov3r"

local modelList, ordered, byPath

--- Indexes valid entries once per configuration revision, preserving the Q menu order. Shared.
---@return BWPropModel[] models # Ordered models, including legacy paths with default health.
function MODULE:Models()
    local models = BW.Config.SpawnMenu.PropModels
    if ordered and models == modelList then return ordered end
    modelList, ordered, byPath = models, {}, {}
    for _, entry in ipairs(models or {}) do
        if type(entry) == "string" then entry = { Model = entry } end
        if type(entry) == "table" and type(entry.Model) == "string" and entry.Model ~= "" then
            ordered[#ordered + 1] = entry
            byPath[entry.Model:lower()] = entry
        else
            BW.Log.warn("[Prop Health]", "Ignoring an invalid Props tab entry")
        end
    end
    return ordered
end

--- Looks up a Props tab entry without granting access to unlisted models. Shared.
---@param model string # Model path from a spawn request or an existing entity.
---@return BWPropModel? entry # Matching configuration, or nil for an unlisted path.
function MODULE:Find(model)
    self:Models()
    return byPath[model] or byPath[model:lower():gsub("\\", "/")]
end

--- Resolves the values used by both the tooltip and newly spawned copies. Shared.
---@param model? string # Actual model path. Missing or unlisted models use the default prop settings.
---@return integer health # Positive whole starting HP from the model or the global default.
---@return boolean destructible # False if the model override or inherited setting disables damage.
function MODULE:Settings(model)
    local entry = model and self:Find(model)
    local defaults = BW.Config.PropPhysics
    local health = entry and entry.Health
    if type(health) ~= "number" or health < 1 or health % 1 ~= 0 then health = defaults.DefaultHealth end
    local destructible = defaults.Destructible
    if entry and entry.Destructible ~= nil then destructible = entry.Destructible end
    return math.max(1, math.floor(health)), destructible == true
end

if CLIENT then return end

--- Initializes one prop without sharing its current HP with other copies. Server only. Returns nothing.
---@param ent Entity # Spawned prop with a final server-selected model.
function MODULE:Setup(ent)
    local health = self:Settings(ent:GetModel())
    ent:SetMaxHealth(health)
    ent:SetHealth(health)
    ent:PrecacheGibs()
end

--- Tracks only native Sandbox spawns. Scripted props handle damage through their own entity callbacks. Server only. Returns nothing.
function MODULE:Init()
    self:Hook("PlayerSpawnedProp", function(mod, _, _model, ent)
        if not IsValid(ent) or ent:IsScripted() or ent:CreatedByMap() or ent:GetClass() ~= "prop_physics" then return end
        mod:Setup(ent)
        mod.State[ent] = true
    end)
    self:Hook("EntityRemoved", function(mod, ent) mod.State[ent] = nil end)
end
