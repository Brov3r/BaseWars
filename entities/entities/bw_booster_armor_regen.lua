if SERVER then AddCSLuaFile() end

---@class BWBoosterArmorRegen : BWBooster # Repairs armor up to the current capacity.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_booster_base"
ENT.PrintName = BW.Config.Text.Shop.Items.bw_booster_armor_regen
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.BoosterIcon = "icon16/wrench.png"
ENT.BoosterColor = "Gray200"
ENT.BoosterDuration = 60

if CLIENT then return end

ENT.BoosterModifiers = {
    { Stat = "BoosterArmor", Add = 2 }
}

ENT.BoosterInterval = 2

--- Repairs ordinary armor without adding a refundable skill grant. Server only. Returns nothing.
---@param ply Player # Living recipient of the current dose.
---@param effects BWEffects # Server authority for the amount per pulse.
function ENT.BoosterTick(ply, effects)
    local armor, maximum = ply:Armor(), ply:GetMaxArmor()
    if armor < maximum then ply:SetArmor(math.min(maximum, armor + effects:GetValue(ply, "BoosterArmor", 0))) end
end
