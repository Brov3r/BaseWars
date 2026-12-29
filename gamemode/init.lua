AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
AddCSLuaFile("sh_config.lua")
AddCSLuaFile("sh_log.lua")
AddCSLuaFile("sh_loader.lua")

include("shared.lua")
include("sh_config.lua")
include("sh_log.lua")
include("sh_loader.lua")

--- The active gamemode inherits Sandbox's damage handler.
---@type GM # BaseWars server instance.
local GM = GM

--- Handles native Q-menu props after faction and addon vetoes have run. Server only.
---@param target Entity # Entity receiving the hit, including untracked map objects.
---@param info CTakeDamageInfo # Damage event after all preceding hooks.
---@return boolean? blocked # True prevents a second engine hit. Otherwise preserves the base result, normally nil.
function GM:EntityTakeDamage(target, info)
    local blocked = self.BaseClass.EntityTakeDamage(self, target, info)
    local props = BW.Loader.Modules.prophealth
    if blocked or not props or not props.State[target] or not IsValid(target) then return blocked end

    -- Native props have no scripted callbacks. Resolve the current definition across Lua refresh.
    local definition = scripted_ents.GetStored("prop_physics")
    if not definition or not definition.t.OnTakeDamage then return blocked end
    definition.t.OnTakeDamage(target, info)
    return true
end
