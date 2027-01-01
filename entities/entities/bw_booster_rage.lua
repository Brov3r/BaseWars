if SERVER then AddCSLuaFile() end

---@class BWBoosterRage : BWBooster # Raises outgoing attack damage for the duration of a dose.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_booster_base"
ENT.PrintName = BW.Config.Text.Shop.Items.bw_booster_rage
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.BoosterIcon = "icon16/bomb.png"
ENT.BoosterColor = "Red"
ENT.BoosterDuration = 45

if CLIENT then return end

ENT.BoosterModifiers = {
    { Stat = "DamageDealt", Multiply = 1.12, Targets = { Player = true } }
}
