if SERVER then AddCSLuaFile() end

---@class BWBoosterInvis : BWBooster # Manages temporary player and weapon transparency.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_booster_base"
ENT.PrintName = BW.Config.Text.Shop.Items.bw_booster_invis
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.BoosterIcon = "icon16/eye.png"
ENT.BoosterColor = "LightIndigo"
ENT.BoosterDuration = 15

if CLIENT then return end

ENT.BoosterModifiers = {
    { Stat = "Invisibility", Add = 1 }
}

local function fade(ent)
    local saved = { ent = ent, color = ent:GetColor(), mode = ent:GetRenderMode(), shadow = not ent:IsEffectActive(EF_NOSHADOW) }
    ent:SetRenderMode(RENDERMODE_TRANSCOLOR)
    ent:SetColor(ColorAlpha(saved.color, math.min(25, saved.color.a)))
    if saved.shadow then ent:AddEffects(EF_NOSHADOW) end
    return saved
end

local function restore(saved)
    if not saved or not IsValid(saved.ent) then return end
    local ent = saved.ent
    ent:SetColor(saved.color)
    ent:SetRenderMode(saved.mode)
    if saved.shadow then ent:RemoveEffects(EF_NOSHADOW) end
end

ENT.BoosterInterval = 0.2

--- Follow weapon changes without changing the first-person view model. Server only. Returns nothing.
---@param ply Player # Invisible player holding the weapon.
---@param effects BWEffects # Server authority for the active ability.
---@param dose table # Appearance saved for this dose, retained across renewals.
function ENT.BoosterTick(ply, effects, dose)
    local active = effects:HasAbility(ply, "Invisibility")
    if active and not dose.body then
        dose.body = fade(ply)
        ply:SetNWBool("BW_IsInvis", true)
    elseif not active and dose.body then
        ENT.BoosterStop(ply, dose)
    end
    if not active then return end
    local weapon = ply:GetActiveWeapon()
    if dose.weapon and dose.weapon.ent == weapon then return end
    restore(dose.weapon)
    dose.weapon = IsValid(weapon) and fade(weapon) or nil
end

--- Releases appearance overrides on expiry, death, disconnect or reload. Server only. Returns nothing.
---@param ply Player # Consumer, possibly already disconnected.
---@param dose table # Original appearance of the player and last weapon.
function ENT.BoosterStop(ply, dose)
    restore(dose.weapon)
    restore(dose.body)
    dose.body, dose.weapon = nil, nil
    if IsValid(ply) then ply:SetNWBool("BW_IsInvis", false) end
end
