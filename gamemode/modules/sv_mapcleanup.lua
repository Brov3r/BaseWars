---@class BWMapCleanup : BWModule # Filters map-created entities using class rules and per-map exceptions.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Map Cleanup"
MODULE.Author = "Brov3r"

local function shouldRemove(ent, defaults, map)
    if not IsValid(ent) or ent:IsWorld() or ent:IsPlayer() or ent:IsMarkedForDeletion() then return false end
    if not ent:CreatedByMap() then return false end

    -- An explicit false protects the entity even when a broader rule matches.
    if map.MapCreationIDs then
        local id = ent:MapCreationID()
        if id >= 0 and map.MapCreationIDs[id] ~= nil then return map.MapCreationIDs[id] == true end
    end

    local class = ent:GetClass()
    if map.Classes and map.Classes[class] ~= nil then return map.Classes[class] == true end
    return defaults[class] == true
end

local function cleanup()
    local cfg = BW.Config.MapCleanup
    if not cfg.Enabled then return end
    local name = game.GetMap():lower()
    local map = cfg.Maps[name] or {}
    if map.Enabled == false then return end

    local count = 0
    for _, ent in ents.Iterator() do
        if shouldRemove(ent, cfg.Classes, map) then
            ent:Remove()
            count = count + 1
        end
    end
    BW.Log.info("[MapCleanup]", name, "queued", count, "map entities for removal")
end

--- Runs only when the engine populates the map, so Lua refresh leaves live entities alone. Server only. Returns nothing.
function MODULE:Init()
    self:Hook("InitPostEntity", cleanup)
    self:Hook("PostCleanupMap", cleanup)
end
