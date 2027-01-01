if SERVER then AddCSLuaFile() end

---@class BWBoosterQuiet : BWBooster # Mute footsteps. Jump and weapon sounds stay audible.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_booster_base"
ENT.PrintName = BW.Config.Text.Shop.Items.bw_booster_quiet
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.BoosterIcon = "icon16/sound_mute.png"
ENT.BoosterColor = "Teal"
ENT.BoosterDuration = 45

if CLIENT then return end

ENT.BoosterModifiers = {
    { Stat = "SilentSteps", Add = 1 }
}
