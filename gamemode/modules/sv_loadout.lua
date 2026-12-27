---@class BWLoadout : BWModule # Grants the shared spawn weapons and the player's group additions.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Loadout"
MODULE.Author = "Brov3r"

--- Keeps the first available weapon as a fallback until the preferred class is found. Server only.
---@param ply Player # Recipient of the configured weapons.
---@param classes string[] # Weapon class names in grant order.
---@param granted table<string, boolean> # Classes actually supplied for this life, including group extras.
---@param selected? string # Current selection from the shared list, if any.
---@return string? selected # Preferred class or first available weapon, nil if none could be given.
local function grant(ply, classes, granted, selected)
    local active = BW.Config.Loadout.Active
    for _, class in ipairs(classes) do
        if type(class) ~= "string" or not class:find("%S") then
            BW.Log.warn("[Loadout]", "Invalid weapon class", class)
        elseif ply:HasWeapon(class) or IsValid(ply:Give(class)) then
            granted[class] = true
            if not selected or class == active then selected = class end
        else
            BW.Log.warn("[Loadout]", "Could not give", class, "to", ply)
        end
    end
    return selected
end

--- Replaces sandbox's default weapons and ammunition on normal spawns. Server only.
---@param mod BWLoadout # Active module that remembers this life across reloads.
---@param ply Player # Spawning player whose current server group determines extra weapons.
---@return boolean handled # True prevents sandbox from adding its loadout and changing the selection.
local function equip(mod, ply)
    if not IsValid(ply) then return true end

    local role = BW.Config.Roles[ply:GetUserGroup()]
    local granted = {}
    mod.State[ply] = granted
    local selected = grant(ply, BW.Config.Loadout.Weapons, granted)
    if role and role.ExtraWeapons then selected = grant(ply, role.ExtraWeapons, granted, selected) end

    -- Giving another weapon may switch to it, so select only after both lists are complete.
    if selected then ply:SelectWeapon(selected) end
    return true
end

--- Checks the loadout used at spawn even if the group or config has changed. Server only.
---@param ply Player # Player whose current life supplied the weapon.
---@param class string # Weapon class from the player's inventory.
---@return boolean granted # True for shared or group weapons supplied on spawn.
function MODULE:IsSpawnWeapon(ply, class)
    local granted = self.State[ply]
    if granted then return granted[class] == true end

    -- Players already alive when this module first loads have no recorded loadout.
    local role = BW.Config.Roles[ply:GetUserGroup()]
    if role and role.ExtraWeapons and table.HasValue(role.ExtraWeapons, class) then return true end
    return table.HasValue(BW.Config.Loadout.Weapons, class)
end

--- Applies config and group changes on the next spawn. Server only. Returns nothing.
function MODULE:Init()
    self:Hook("PlayerLoadout", equip)
    self:Hook("PlayerDisconnected", function(mod, ply) mod.State[ply] = nil end)
end
