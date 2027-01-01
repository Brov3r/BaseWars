if SERVER then AddCSLuaFile() end

local ENT = ENT

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = BW.Config.Text.Shop.Items.bw_weapon_gas_grenade
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.DoNotDuplicate = true
ENT.PhysgunDisabled = true
ENT.GravgunDisabled = true
ENT.GrabDisabled = true

if CLIENT then return end

--- Start a physics projectile with a server-owned deadline. Server only. Returns nothing.
function ENT:Initialize()
    self:SetModel("models/weapons/w_eq_smokegrenade_thrown.mdl")
    if not self:PhysicsInit(SOLID_VPHYSICS) then self:Remove() return end
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetCollisionGroup(COLLISION_GROUP_PROJECTILE)
    self:PhysWake()
    self.detonateAt = CurTime() + BW.Config.Gas.Fuse
    self:NextThink(self.detonateAt)
end

--- Release once at the final position, including when the projectile has settled. Server only.
---@return boolean scheduled # True retains the fuse deadline until removal.
function ENT:Think()
    if CurTime() < self.detonateAt then
        self:NextThink(self.detonateAt)
        return true
    end
    local defenses = BW.Loader.Modules.defenses
    if defenses then defenses:ReleaseGas(self:GetCreator(), self) end
    self:Remove()
    return true
end
