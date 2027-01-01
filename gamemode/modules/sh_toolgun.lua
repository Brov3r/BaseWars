---@class BWSandboxToolGun : Weapon # A live gmod_tool instance with Sandbox's mode lookup.
---@field GetMode fun(self: BWSandboxToolGun): string # Current Sandbox tool mode ID.
---@field Tool table<string, table> # Instance tools keyed by mode for live refresh.
---@field GetToolObject fun(self: BWSandboxToolGun, mode?: string): table|false # Resolves a named or current tool, returning false for unavailable modes.

---@class BWToolGun : BWModule # Restricts the tools resolved by each Sandbox Tool Gun instance.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Tool Gun"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "spawnrestrictions" }

---@type BWSpawnRestrictions # Role rules shared with CanTool and the client menu.
local rules
-- Weak keys release wrappers when their gun is removed, without retaining its owner.
local originals = setmetatable({}, { __mode = "k" })

local function guard(_, gun)
    if not IsValid(gun) or gun:GetClass() ~= "gmod_tool" then return end
    local lookup = gun.GetToolObject
    if not lookup or originals[lookup] then return end

    -- Sandbox calls Deploy and Think without consulting CanTool. Check the resolved
    -- mode on both sides, even if the owner changed gmod_toolmode directly.
    local function getTool(weapon, mode)
        local tool = lookup(weapon, mode)
        if not tool then return false end
        local ply = weapon:GetOwner()
        -- OwnerChanged and OnRemove still need access to release ghost entities.
        if not IsValid(ply) or not ply:IsPlayer() then return tool end
        if not BW.IsJailed(ply) and not BW.IsBuildBanned(ply)
            and rules:IsAllowed(BW.RoleID(ply), "Tools", tool.Mode) then return tool end

        -- Returning early from Sandbox's Think skips its normal mode switch cleanup.
        if weapon.current_mode and weapon:GetMode() == tool.Mode then
            local previous = lookup(weapon, weapon.current_mode)
            weapon.current_mode = nil
            if previous then
                previous:ReleaseGhostEntity()
                previous:Holster(true)
            end
        end
        return false
    end

    originals[getTool] = lookup
    gun.GetToolObject = getTool
end

local function guardExisting(mod)
    for _, gun in ipairs(ents.FindByClass("gmod_tool")) do guard(mod, gun) end
end

--- Guards new and already equipped weapons, including after Lua refresh. Shared. Returns nothing.
function MODULE:Init()
    local restrictions = BW.Loader.Modules.spawnrestrictions
    --- The loader resolves the shared policy before activating this module.
    ---@cast restrictions BWSpawnRestrictions
    rules = restrictions
    self:Hook(SERVER and "WeaponEquip" or "NetworkEntityCreated", guard)
    self:Hook("OnReloaded", guardExisting)
    guardExisting(self)
end

--- Restores only the lookups installed by this module. Shared. Returns nothing.
function MODULE:Shutdown()
    for _, gun in ipairs(ents.FindByClass("gmod_tool")) do
        --- The class filter excludes weapons without the Sandbox tool lookup.
        ---@cast gun BWSandboxToolGun
        local lookup = originals[gun.GetToolObject]
        if lookup then gun.GetToolObject = lookup end
    end
end
