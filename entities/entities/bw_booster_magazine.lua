if SERVER then AddCSLuaFile() end

---@class BWBoosterMagazine : BWBooster # Press reload with an empty magazine for one instant refill from your reserve.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_booster_base"
ENT.PrintName = BW.Config.Text.Shop.Items.bw_booster_magazine
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.BoosterIcon = "icon16/arrow_rotate_clockwise.png"
ENT.BoosterColor = "LightAmber"
ENT.BoosterDuration = 45

if CLIENT then return end

ENT.BoosterModifiers = {
    { Stat = "InstantReload", Add = 1 }
}

--- Fills only an empty primary magazine from the player's actual reserve. Server only.
---@param ply Player # Living consumer who pressed reload.
---@return boolean used # False for unsupported weapons or insufficient reserve.
function ENT.Trigger(ply)
    local gun = ply:GetActiveWeapon()
    if not IsValid(gun) or gun:GetOwner() ~= ply or gun:Clip1() ~= 0 then return false end
    local capacity, ammo = gun:GetMaxClip1(), gun:GetPrimaryAmmoType()
    if capacity <= 0 or ammo < 0 then return false end
    local count = math.min(capacity, ply:GetAmmoCount(ammo))
    if count <= 0 then return false end
    ply:RemoveAmmo(count, ammo)
    gun:SetClip1(count)
    return true
end
