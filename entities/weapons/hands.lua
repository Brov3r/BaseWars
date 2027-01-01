if SERVER then
    AddCSLuaFile()
end

---@class BWHands : SWEP # Empty hands equipped when no tool is in use.
local SWEP = SWEP

SWEP.Base = "weapon_base"
SWEP.PrintName = BW.Config.Text.Weapons.Hands
SWEP.Author = "Brov3r"
SWEP.HoldType = "normal"

SWEP.Slot = 1
SWEP.SlotPos = 0
SWEP.Weight = 1
SWEP.AutoSwitchTo = false
SWEP.AutoSwitchFrom = true
SWEP.DrawCrosshair = false
SWEP.DrawAmmo = false

SWEP.Primary.ClipSize = -1
SWEP.Primary.DefaultClip = -1
SWEP.Primary.Automatic = false
SWEP.Primary.Ammo = "none"

SWEP.Secondary.ClipSize = -1
SWEP.Secondary.DefaultClip = -1
SWEP.Secondary.Automatic = false
SWEP.Secondary.Ammo = "none"

local doorClasses = {
    func_door = true,
    func_door_rotating = true,
    prop_door_rotating = true
}

local reachSquared = 65 * 65
local useDelay = 1

--- Uses the same unarmed stance for spawn selection and manual switches. Shared.
---@return boolean deployed # True allows the engine to finish switching to hands.
function SWEP:Deploy()
    self:SetHoldType(self.HoldType)
    return true
end

-- Hands do not use weapon_base's ammunition or reload animations.
function SWEP:CanPrimaryAttack() return false end
function SWEP:CanSecondaryAttack() return false end
function SWEP:Reload() return false end

--- Predicts the shared cooldown while leaving door inputs and sounds to the server. Shared. Returns nothing.
---@param weapon Weapon # Hands weapon responsible for both attack cooldowns.
---@param action string # Door input selected by the attack button.
local function useDoor(weapon, action)
    local owner = weapon:GetOwner()
    if not IsValid(owner) or not owner:IsPlayer() then return end
    --- Only player owners have an eye trace.
    ---@cast owner Player
    if not owner:Alive() then return end

    local trace = owner:GetEyeTrace()
    local door = trace.Entity
    if not trace.Hit or not door or not IsValid(door) then return end
    if not doorClasses[door:GetClass()] then return end
    -- A brush door's origin can be far from the surface the player is touching.
    if owner:EyePos():DistToSqr(trace.HitPos) >= reachSquared then return end

    local nextUse = CurTime() + useDelay
    weapon:SetNextPrimaryFire(nextUse)
    weapon:SetNextSecondaryFire(nextUse)
    if CLIENT then return end

    door:Fire(action, "", 0, owner, weapon)
    owner:EmitSound("npc/metropolice/gear" .. math.random(1, 7) .. ".wav")
end

--- Locks a door within reach. Shared. Returns nothing.
function SWEP:PrimaryAttack()
    useDoor(self, "Lock")
end

--- Unlocks a door within reach. Shared. Returns nothing.
function SWEP:SecondaryAttack()
    useDoor(self, "Unlock")
end

if CLIENT then
    -- Hide both gun models inherited from weapon_base.
    function SWEP:PreDrawViewModel() return true end
    function SWEP:DrawWorldModel() end

    --- Centers the hands glyph and follows the selector's fade. Client only. Returns nothing.
    ---@param x number # Left edge of the selection panel in pixels.
    ---@param y number # Top edge of the selection panel in pixels.
    ---@param width number # Width of the selection panel in pixels.
    ---@param height number # Height of the selection panel in pixels.
    ---@param alpha number # Selector opacity from 0 to 255.
    function SWEP:DrawWeaponSelection(x, y, width, height, alpha)
        local previous = surface.GetAlphaMultiplier()
        surface.SetAlphaMultiplier(previous * alpha / 255)
        draw.SimpleText(BW.Config.Text.Weapons.HandsGlyph, "creditslogo", x + width / 2, y + height / 2,
            BW.Config.Palette.Yellow, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        surface.SetAlphaMultiplier(previous)
    end
end
