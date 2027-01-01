if SERVER then AddCSLuaFile() end

---@class BWBoosterGasMask : BWBooster # Prevents gas damage while leaving the upper height limit hazardous.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_booster_base"
ENT.PrintName = BW.Config.Text.Shop.Items.bw_booster_gasmask
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.BoosterIcon = "icon16/shield_add.png"
ENT.BoosterColor = "LightLime"
ENT.BoosterDuration = 60

if CLIENT then return end

ENT.BoosterModifiers = {
    {
        Stat = "DamageTaken", Multiply = 0,
        When = function(_, _, info) return info ~= nil and info:IsDamageType(DMG_NERVEGAS) end
    }
}
