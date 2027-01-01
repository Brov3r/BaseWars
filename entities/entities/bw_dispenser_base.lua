if SERVER then AddCSLuaFile() end

---@class BWDispenser : BWElectric # Powered public station that shares one cooldown across all users.
---@field ReadyAt? number # Server time in seconds when another successful use is allowed. Nil before first use.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_electric"
ENT.PrintName = BW.Config.Text.Entities.Electric
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.IsBWDispenser = true

if CLIENT then return end

--- Allows public use unless the owner has installed an Access Lock. Server only.
---@param ply Player # Living player checked by the base equipment or CPPI.
---@return boolean allowed # False for restricted players and stations out of reach or behind cover.
function ENT:CanUse(ply)
    if BW.IsJailed(ply) or ply:IsFrozen() or ply:InVehicle() or ply:Team() == TEAM_SPECTATOR
        or ply:GetObserverMode() ~= OBS_MODE_NONE or self:Health() <= 0 or self:IsMarkedForDeletion() then return false end
    if not self:CheckAccessLock(ply) then return false end
    local eye = ply:EyePos()
    return self:NearestPoint(eye):DistToSqr(eye) <= BW.Config.Shop.Distance ^ 2 and ply:Visible(self)
end

--- Applies the same health and armor caps to stations and portable supplies. Server only.
---@param ply Player # Living player using the item.
---@param health integer # Maximum HP to restore, zero for armor only.
---@param protection integer # Maximum armor points to add, zero for health only.
---@return boolean changed # False when neither resource can increase.
function ENT.Restore(ply, health, protection)
    local hp, armor = ply:Health(), ply:Armor()
    local healthGain = math.Clamp(ply:GetMaxHealth() - hp, 0, health)
    local armorGain = math.Clamp(ply:GetMaxArmor() - armor, 0, protection)
    if healthGain == 0 and armorGain == 0 then return false end
    if healthGain > 0 then ply:SetHealth(hp + healthGain) end
    if armorGain > 0 then ply:SetArmor(armor + armorGain) end
    return true
end

--- Adds one spare magazine without changing the loaded clip. Server only.
---@param ply Player # Living player holding the weapon to supply.
---@return boolean supplied # False for an incompatible weapon, a full reserve or a rejected grant.
function ENT.GiveMagazine(ply)
    local weapon = ply:GetActiveWeapon()
    if not IsValid(weapon) or weapon:GetOwner() ~= ply then return false end
    local ammo, size = weapon:GetPrimaryAmmoType(), weapon:GetMaxClip1()
    if ammo < 0 or size <= 0 then return false end
    local maximum = game.GetAmmoMax(ammo)
    if maximum <= 0 then return false end
    local amount = math.min(size, maximum - ply:GetAmmoCount(ammo))
    return amount > 0 and ply:GiveAmmo(amount, ammo, true) > 0
end

local function heal(ply, step)
    if ENT.Restore(ply, step.Health, step.Armor) then return BW.Config.Equipment.MedicalCooldown end
end

local function supply(ply, step)
    if ENT.GiveMagazine(ply) then return step.AmmoCooldown end
end

local actions = { health = heal, ammo = supply }

--- Dispenses one dose or magazine. Failed uses leave the station available. Server only. Returns nothing.
---@param ply Player # Living player authorized by CanUse and the base use handler.
function ENT:OnUse(ply)
    local now = CurTime()
    if (self.ReadyAt or 0) > now or not self:IsPowered() then return end
    local action = actions[self.Dispenser]
    if not action then return end
    local cooldown = action(ply, BW.Config.Equipment.Levels[self:GetUpgradeLevel()])
    if cooldown then self.ReadyAt = now + cooldown end
end
