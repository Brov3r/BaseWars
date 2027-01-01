if SERVER then AddCSLuaFile() end

---@class BWC4Weapon : SWEP # Charge placement and fuse selection.
---@field GetTimerIndex fun(self: BWC4Weapon): integer # Zero-based index of the selected fuse duration.
---@field SetTimerIndex fun(self: BWC4Weapon, value: integer) # Selects the fuse duration by its zero-based index.
local SWEP = SWEP

SWEP.Base = "weapon_base"
SWEP.PrintName = BW.Config.Text.Weapons.C4.Name
SWEP.Instructions = BW.Config.Text.Weapons.C4.Instructions
SWEP.Author = "Brov3r"
SWEP.Category = BW.Config.Text.Weapons.Category
SWEP.Spawnable = true
SWEP.DisableDuplicator = true
SWEP.IconOverride = "icon16/bomb.png"
SWEP.ViewModel = "models/weapons/cstrike/c_c4.mdl"
SWEP.WorldModel = "models/weapons/w_c4.mdl"
SWEP.UseHands = true
SWEP.Slot = 5
SWEP.SlotPos = 3
SWEP.AutoSwitchTo = false
SWEP.DrawAmmo = false

-- A loose weapon contributes one reserve round, including when the player already has C4.
SWEP.Primary.ClipSize = -1
SWEP.Primary.DefaultClip = 1
SWEP.Primary.Automatic = false
SWEP.Primary.Ammo = BW.Config.C4.Ammo

SWEP.Secondary.ClipSize = -1
SWEP.Secondary.DefaultClip = -1
SWEP.Secondary.Automatic = false
SWEP.Secondary.Ammo = "none"

--- The zero-based selection starts on the first configured timer. Shared. Returns nothing.
function SWEP:SetupDataTables()
    self:NetworkVar("Int", 0, "TimerIndex")
end

function SWEP:Initialize()
    self:SetHoldType("slam")
end

function SWEP:Deploy()
    self:SendWeaponAnim(ACT_VM_DRAW)
    return true
end

function SWEP:Reload() end

local function seconds(weapon)
    local timers = BW.Config.C4.Timers
    return timers[weapon:GetTimerIndex() + 1] or timers[1]
end

local function operator(weapon)
    local ply = weapon:GetOwner()
    if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() or ply:GetActiveWeapon() ~= weapon
        or ply:IsFrozen() or ply:InVehicle() or ply:GetObserverMode() ~= OBS_MODE_NONE
        or ply:Team() == TEAM_SPECTATOR or BW.IsJailed(ply) or BW.IsBuildBanned(ply) then return end
    return ply
end

--- Cycles the preset on this weapon only. Shared. Returns nothing.
function SWEP:SecondaryAttack()
    self:SetNextSecondaryFire(CurTime() + 0.25)
    if not operator(self) then return end
    self:SetTimerIndex((self:GetTimerIndex() + 1) % #BW.Config.C4.Timers)
    self:SendWeaponAnim(ACT_VM_PRIMARYATTACK)
    if SERVER then self:EmitSound("weapons/c4/c4_click.wav", 55) end
end

local function validSurface(ply, trace)
    if not trace.Hit or trace.StartSolid or trace.HitSky
        or ply:GetShootPos():DistToSqr(trace.HitPos) > BW.Config.C4.Range ^ 2 then return false end
    if trace.HitWorld then return true end

    local ent, modules = trace.Entity, BW.Loader.Modules
    if not IsValid(ent) or ent:IsMarkedForDeletion() or ent.BWJailPanel or ent:CreatedByMap() then return false end
    if not ent.IsBWBase and not (modules.propprotection and modules.propprotection:IsProp(ent)) then return false end
    if not modules.ownership or not modules.factionmanager then return false end
    local _, ownerKey = modules.ownership:GetObjectOwner(ent)
    return ownerKey ~= nil and modules.factionmanager:CanDamage(ply, ent)
end

--- Spends one charge only after the server has placed it successfully. Shared. Returns nothing.
function SWEP:PrimaryAttack()
    self:SetNextPrimaryFire(CurTime() + 0.5)
    if CLIENT then return end
    local ply = operator(self)
    if not ply or self:Ammo1() <= 0 then return end
    local trace = ply:GetEyeTraceNoCursor()
    if not validSurface(ply, trace) then
        ply:Notify(BW.NotifyType.Hint, BW.TextFor(ply).Weapons.C4.InvalidSurface, 2)
        return
    end

    local normal = trace.HitNormal
    local pos = trace.HitPos + normal * 0.5
    if not util.IsInWorld(pos) then return end
    local charge = ents.Create("bw_c4")
    if not IsValid(charge) then return end
    --- The bw_c4 entity provides a networked fuse deadline.
    ---@cast charge BWC4Charge
    ---@type Angle # Surface orientation used to align the charge with its support.
    local facing = normal:Angle()
    if math.abs(normal.z) > 0.999 then facing.y = ply:EyeAngles().y + 180 end
    charge:SetPos(pos)
    charge:SetAngles((-facing:Right()):AngleEx(normal))
    charge:SetCreator(ply)
    charge:SetDetonateAt(CurTime() + seconds(self))
    charge:Spawn()
    if not IsValid(charge) or charge:IsMarkedForDeletion() then return end
    if not trace.HitWorld then charge:SetParent(trace.Entity) end
    ply:AddCleanup("sents", charge)
    ply:SetAnimation(PLAYER_ATTACK1)
    self:TakePrimaryAmmo(1)
    if self:Ammo1() <= 0 then
        ply:StripWeapon(self:GetClass())
    else
        self:SendWeaponAnim(ACT_VM_DRAW)
    end
end

if CLIENT then
    local parts = {}

    --- Keeps the selected delay visible before the charge is committed. Client only. Returns nothing.
    function SWEP:DrawHUD()
        local delay, count = seconds(self), self:Ammo1()
        if parts.seconds ~= delay or parts.count ~= count or parts.config ~= BW.Config then
            parts.seconds, parts.count, parts.config = delay, count, BW.Config
            parts.label = string.Interpolate(BW.Config.Text.Weapons.C4.Controls, parts)
        end
        local palette = BW.Config.Palette
        draw.SimpleTextOutlined(parts.label, BW.Loader.Fonts.HUD[2].Stats, ScrW() / 2, ScrH() * 0.62,
            palette.White, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER, 1, palette.Black)
    end
end
