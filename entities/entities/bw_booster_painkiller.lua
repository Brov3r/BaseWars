if SERVER then AddCSLuaFile() end

---@class BWBoosterPainkiller : BWBooster # Reduces damage before armor and shield absorption.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_booster_base"
ENT.PrintName = BW.Config.Text.Shop.Items.bw_booster_painkiller
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.BoosterIcon = "icon16/shield.png"
ENT.BoosterColor = "Blue"
ENT.BoosterDuration = 45

if CLIENT then return end

ENT.BoosterModifiers = {
    { Stat = "DamageTaken", Multiply = 0.88 }
}
