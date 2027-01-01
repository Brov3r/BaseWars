if SERVER then AddCSLuaFile() end

---@class BWBoosterSpeed : BWBooster # Scales walking and sprinting independently of base speeds.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_booster_base"
ENT.PrintName = BW.Config.Text.Shop.Items.bw_booster_speed
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.BoosterIcon = "icon16/lightning.png"
ENT.BoosterColor = "Yellow"
ENT.BoosterDuration = 45

if CLIENT then return end

ENT.BoosterModifiers = {
    { Stat = "WalkSpeed", Multiply = 1.15 },
    { Stat = "RunSpeed", Multiply = 1.15 }
}
