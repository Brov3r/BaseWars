if SERVER then AddCSLuaFile() end

---@class BWBoosterRegeneration : BWBooster # Keeps healing the consumer even in combat.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_booster_base"
ENT.PrintName = BW.Config.Text.Shop.Items.bw_booster_regeneration
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.BoosterIcon = "icon16/heart.png"
ENT.BoosterColor = "Pink"
ENT.BoosterDuration = 60

if CLIENT then return end

ENT.BoosterModifiers = {
    { Stat = "BoosterHealth", Add = 2 }
}

ENT.BoosterInterval = 2

--- Restores health during combat independently of passive recovery. Server only. Returns nothing.
---@param ply Player # Living recipient of the current dose.
---@param effects BWEffects # Server authority for the amount per pulse.
function ENT.BoosterTick(ply, effects)
    local hp, maximum = ply:Health(), ply:GetMaxHealth()
    if hp < maximum then ply:SetHealth(math.min(maximum, hp + effects:GetValue(ply, "BoosterHealth", 0))) end
end
