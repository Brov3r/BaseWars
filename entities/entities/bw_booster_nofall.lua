if SERVER then AddCSLuaFile() end

---@class BWBoosterNofall : BWBooster # Suppresses only incoming hits marked as fall damage.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_booster_base"
ENT.PrintName = BW.Config.Text.Shop.Items.bw_booster_nofall
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.BoosterIcon = "icon16/user_suit.png"
ENT.BoosterColor = "Sky"
ENT.BoosterDuration = 90

if CLIENT then return end

ENT.BoosterModifiers = {
    {
        Stat = "DamageTaken", Multiply = 0,
        When = function(_, _, info) return info ~= nil and info:IsDamageType(DMG_FALL) end
    }
}
