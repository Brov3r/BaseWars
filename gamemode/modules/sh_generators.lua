--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Electrical Equipment"
MODULE.Author = "Brov3r"

local catalog

-- Register the same class on both realms so the shop preview, physics and power display agree.
local function register()
    if catalog == BW.Config.Shop.Categories then return end
    for _, category in ipairs(BW.Config.Shop.Categories) do
        for _, item in ipairs(category.Items) do
            if item.PowerOutput or item.PowerUsage or item.Storage or item.Machine or item.Media then
                local device = item.Machine and not item.PowerUsage
                scripted_ents.Register({
                    Type = "anim",
                    Base = item.Media and "bw_media_base"
                        or item.ID == "bw_donation_box" and "bw_donation_box_base"
                        or item.Turret and "bw_turret_base" or item.Storage and "bw_storage_base"
                        or item.Printer and "bw_printer_base"
                        or item.Machine and item.Machine.Base
                        or device and "bw_raid_device_base"
                        or item.ID == "bw_printer_cooler" and "bw_machine_base"
                        or item.Machine and item.ID .. "_base"
                        or item.ID == "bw_weapon_factory" and "bw_weapon_factory_base"
                        or item.ID == "bw_booster_factory" and "bw_booster_factory_base"
                        or item.ID == "bw_radar" and "bw_radar_base"
                        or item.Dispenser and "bw_dispenser_base" or "bw_electric",
                    Author = MODULE.Author,
                    PrintName = BW.Config.Text.Shop.Items[item.ID],
                    Spawnable = false,
                    DisableDuplicator = true,
                    PhysgunDisabled = item.ID == "bw_spawnpoint",
                    IsBWSpawnPoint = item.ID == "bw_spawnpoint",
                    Model = item.Model,
                    InitialHealth = item.InitialHealth,
                    BasePrice = item.Price,
                    Machine = item.Machine,
                    DefenseRange = category.ID == "defenses",
                    Dispenser = item.Dispenser,
                    Storage = item.Storage,
                    Media = item.Media,
                    BWInfoHeight = item.BWInfoHeight,
                    Printer = item.Printer,
                    Turret = item.Turret,
                    EnergyCapacity = item.Turret and item.Turret.Capacity,
                    ChargeRate = item.Turret and item.PowerUsage,
                    PowerUsage = item.PowerUsage,
                    PowerOutput = item.PowerOutput,
                    PowerRadius = item.PowerRadius
                }, item.Class)
            end
        end
    end
    catalog = BW.Config.Shop.Categories
end

--- Binds electrical shop classes at startup and after config changes. Shared. Returns nothing.
function MODULE:Init()
    register()
    self:Hook("OnReloaded", register)
end
