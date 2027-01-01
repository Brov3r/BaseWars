if SERVER then AddCSLuaFile() end

---@class BWBoosterDoubleJump : BWBooster # Supplies the stronger shared air jump without spending a skill cooldown.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_booster_base"
ENT.PrintName = BW.Config.Text.Shop.Items.bw_booster_double_jump
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.BoosterIcon = "icon16/arrow_up.png"
ENT.BoosterColor = "Green"
ENT.BoosterDuration = 60
ENT.JumpMultiplier = 0.70

if CLIENT then return end

ENT.BoosterModifiers = {
    { Stat = "BoosterJump", Add = ENT.JumpMultiplier }
}
