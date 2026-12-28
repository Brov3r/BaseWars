---@class BWSpawnRestrictions : BWModule # Prevents dead players from creating sandbox objects, including listen hosts.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Spawn Restrictions"
MODULE.Author = "Brov3r"

-- Returning nil for living players preserves sandbox limits and other permission checks.
local function blockDead(_, ply)
    if IsValid(ply) and ply:IsPlayer() and not ply:Alive() then return false end
end

--- Guards player requests independently of the death card and respawn delay. Shared. Returns nothing.
function MODULE:Init()
    self:Hook("CanArmDupe", blockDead)
    if CLIENT then
        self:Hook("SpawnMenuOpen", function(mod) return blockDead(mod, LocalPlayer()) end)
        return
    end

    -- Sandbox permits dead admins to run several spawn commands directly.
    self:Hook("PlayerSpawnObject", blockDead)
    self:Hook("PlayerSpawnProp", blockDead)
    self:Hook("PlayerSpawnRagdoll", blockDead)
    self:Hook("PlayerSpawnEffect", blockDead)
    self:Hook("PlayerSpawnVehicle", blockDead)
    self:Hook("PlayerSpawnNPC", blockDead)
    self:Hook("PlayerSpawnSENT", blockDead)
    self:Hook("PlayerSpawnSWEP", blockDead)
    self:Hook("PlayerGiveSWEP", blockDead)
    self:Hook("CanTool", blockDead)
end
