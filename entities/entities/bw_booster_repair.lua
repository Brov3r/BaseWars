if SERVER then AddCSLuaFile() end

---@class BWBoosterRepair : BWBooster # Crouch and hold use to repair your equipment for $1 per HP after 10 s without damage.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_booster_base"
ENT.PrintName = BW.Config.Text.Shop.Items.bw_booster_repair
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.BoosterIcon = "icon16/wrench_orange.png"
ENT.BoosterColor = "Lime"
ENT.BoosterDuration = 60

if CLIENT then return end

ENT.BoosterModifiers = {
    { Stat = "FieldRepair", Add = 1 }
}
