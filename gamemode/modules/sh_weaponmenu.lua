--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Sandbox Weapons"
MODULE.Author = "Brov3r"

local directory = engine.ActiveGamemode() .. "/entities/weapons/"

local function register(_, definition, class)
    if type(class) ~= "string" or not class:match("^bw_weapon_") then return end
    if class == "bw_weapon_gas_grenade" then return end
    -- Leave add-on weapons with a similar prefix under their own registration rules.
    local path = directory .. class
    if not file.Exists(path .. ".lua", "LUA") and not file.Exists(path .. "/shared.lua", "LUA") then return end
    definition.Spawnable = true
    definition.Category = BW.Config.Text.Weapons.Category
end

--- Updates the labels copied by Sandbox at registration. Client only. Returns nothing.
function MODULE:RefreshLabels()
    local text = BW.Config.Text
    local items, names = text.Shop.Items, text.Weapons
    language.Add(BW.Config.C4.Ammo .. "_ammo", names.C4.Name)
    language.Add(BW.Config.Gas.Ammo .. "_ammo", items.bw_weapon_gas_grenade)
    local entries = list.GetForEdit("Weapon")
    local function update(class, name, instructions)
        local def = weapons.GetStored(class)
        if not def or def.Author ~= MODULE.Author then return end
        language.Add(class, name)
        def.PrintName = name
        if instructions then def.Category, def.Instructions = names.Category, instructions end
        local entry = entries[class]
        if entry then entry.PrintName, entry.Category = name, def.Category end
    end
    update("hands", names.Hands)
    update("bw_weapon_c4", names.C4.Name, names.C4.Instructions)
    update("bw_weapon_gas_grenade", items.bw_weapon_gas_grenade, names.GasGrenade)
    update("bw_weapon_blowtorch", items.bw_weapon_blowtorch, string.Interpolate(names.Blowtorch, {
        currency = BW.Config.Economy.Currency, cost = BW.Config.Blowtorch.RepairCost
    }))
end

--- Groups BaseWars weapons in the stock list without changing role permissions. Shared. Returns nothing.
function MODULE:Init()
    -- Register the same reserve on both realms before any weapon is given to a player.
    self:Hook("Initialize", function()
        local ammo = BW.Config.C4.Ammo
        if game.GetAmmoID(ammo) < 0 then game.AddAmmoType({ name = ammo, dmgtype = DMG_BLAST }) end
        local gas = BW.Config.Gas.Ammo
        if game.GetAmmoID(gas) < 0 then game.AddAmmoType({ name = gas, dmgtype = DMG_NERVEGAS }) end
        if CLIENT then self:RefreshLabels() end
    end)
    self:Hook("PreRegisterSWEP", register)
    -- Sandbox copies these fields at registration, before a later module refresh.
    for class, entry in pairs(list.GetForEdit("Weapon")) do
        register(self, entry, class)
    end
end
