if SERVER then AddCSLuaFile() end

local SWEP = SWEP

SWEP.Base = "weapon_base"
SWEP.PrintName = BW.Config.Text.Shop.Items.bw_weapon_gas_grenade
SWEP.Instructions = BW.Config.Text.Weapons.GasGrenade
SWEP.Author = "Brov3r"
SWEP.Category = BW.Config.Text.Weapons.Category
SWEP.Spawnable = false
SWEP.DisableDuplicator = true
SWEP.IconOverride = "icon16/weather_clouds.png"
SWEP.ViewModel = "models/weapons/cstrike/c_eq_smokegrenade.mdl"
SWEP.WorldModel = "models/weapons/w_eq_smokegrenade.mdl"
SWEP.UseHands = true
SWEP.Slot = 4
SWEP.SlotPos = 4
SWEP.AutoSwitchTo = false
SWEP.Primary.ClipSize = -1
SWEP.Primary.DefaultClip = -1
SWEP.Primary.Automatic = false
SWEP.Primary.Ammo = BW.Config.Gas.Ammo
SWEP.Secondary.ClipSize = -1
SWEP.Secondary.DefaultClip = -1
SWEP.Secondary.Automatic = false
SWEP.Secondary.Ammo = "none"

function SWEP:Initialize()
    self:SetHoldType("grenade")
end

function SWEP:Deploy()
    self:SendWeaponAnim(ACT_VM_DRAW)
    return true
end

function SWEP:Reload() end
function SWEP:SecondaryAttack() end

local launch = { mask = MASK_SOLID, mins = Vector(-4, -4, -4), maxs = Vector(4, 4, 4), output = {} }

--- Throws one paid charge after checking a clear path from the player's eyes. Shared. Returns nothing.
function SWEP:PrimaryAttack()
    self:SetNextPrimaryFire(CurTime() + 1)
    if CLIENT then return end
    local ply = self:GetOwner()
    if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() or ply:GetActiveWeapon() ~= self
        or ply:IsFrozen() or ply:InVehicle() or ply:GetObserverMode() ~= OBS_MODE_NONE
        or ply:Team() == TEAM_SPECTATOR or BW.IsJailed(ply) or BW.IsBuildBanned(ply)
        or self:Ammo1() <= 0 or not BW.Loader.Modules.defenses then return end
    local direction = ply:GetAimVector()
    launch.start, launch.filter = ply:GetShootPos(), ply
    launch.endpos = launch.start + direction * 18
    local hit = util.TraceHull(launch) or launch.output
    if hit.Hit or hit.StartSolid or hit.AllSolid or not util.IsInWorld(launch.endpos) then return end
    local grenade = ents.Create("bw_gas_grenade")
    if not IsValid(grenade) then return end
    grenade:SetPos(launch.endpos)
    grenade:SetCreator(ply)
    grenade:SetOwner(ply)
    grenade:Spawn()
    if not IsValid(grenade) or grenade:IsMarkedForDeletion() then return end
    local phys = grenade:GetPhysicsObject()
    if not IsValid(phys) then grenade:Remove() return end
    phys:SetVelocity(ply:GetVelocity() + direction * BW.Config.Gas.Speed + vector_up * 90)
    phys:AddAngleVelocity(Vector(220, 350, 50))
    ply:SetAnimation(PLAYER_ATTACK1)
    self:EmitSound("weapons/slam/throw.wav", 65, 110, 0.6)
    self:TakePrimaryAmmo(1)
    if self:Ammo1() <= 0 then
        ply:StripWeapon(self:GetClass())
    else
        self:SendWeaponAnim(ACT_VM_DRAW)
    end
end
