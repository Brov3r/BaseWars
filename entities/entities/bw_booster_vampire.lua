if SERVER then AddCSLuaFile() end

---@class BWBoosterVampire : BWBooster # Converts confirmed enemy health loss to personal recovery.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_booster_base"
ENT.PrintName = BW.Config.Text.Shop.Items.bw_booster_vampire
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.BoosterIcon = "icon16/star.png"
ENT.BoosterColor = "DarkRed"
ENT.BoosterDuration = 45

if CLIENT then return end

ENT.BoosterModifiers = {
    { Stat = "LifeSteal", Add = 0.10 }
}
