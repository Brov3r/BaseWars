if SERVER then AddCSLuaFile() end

---@class BWC4Charge : ENT # Placed explosive with a server-controlled fuse.
---@field GetDetonateAt fun(self: BWC4Charge): number # Server time in seconds for detonation.
---@field SetDetonateAt fun(self: BWC4Charge, value: number) # Schedules the end of the fuse in server seconds.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = BW.Config.Text.Weapons.C4.Name
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.DoNotDuplicate = true
ENT.PhysgunDisabled = true
ENT.BWInfoHeight = 11
ENT.BWInfoTrace = true

--- One server deadline lets nearby clients count down without per-second messages. Shared. Returns nothing.
function ENT:SetupDataTables()
    self:NetworkVar("Float", 0, "DetonateAt")
end

if CLIENT then
    local bomb = Material("icon16/bomb.png", "smooth")

    --- Shares the server deadline with the standard Entity Info label. Client only.
    ---@param row BWInfoRow # Per-charge cache for the displayed second and warning color.
    ---@return string? text # Remaining time, or nil before synchronization and after expiry.
    ---@return IMaterial? icon # Bomb icon while the countdown is visible.
    function ENT:GetBWInfo(row)
        local remaining = math.ceil(self:GetDetonateAt() - CurTime())
        if remaining <= 0 then return end
        if row.seconds ~= remaining or row.config ~= BW.Config then
            row.seconds, row.config = remaining, BW.Config
            row.countdown = string.Interpolate(BW.Config.Text.Weapons.C4.Countdown, row)
            row.color = remaining <= 3 and BW.Config.Palette.Red or BW.Config.Palette.White
        end
        return row.countdown, bomb
    end

    function ENT:Draw()
        self:DrawModel()
    end
    return
end

local function beep(charge, urgent)
    -- The first tone can precede the charge's arrival on nearby clients.
    sound.Play("buttons/blip1.wav", charge:GetPos(), 75, urgent and 115 or 100, 0.8)
end

--- Only the weapon supplies a valid deadline and planter. Server only. Returns nothing.
function ENT:Initialize()
    local now = CurTime()
    if not IsValid(self:GetCreator()) or self:GetDetonateAt() <= now then
        self:Remove()
        return
    end
    self:SetModel("models/weapons/w_c4_planted.mdl")
    self:SetMoveType(MOVETYPE_NONE)
    self:SetSolid(SOLID_NONE)
    self:EmitSound("weapons/c4/c4_plant.wav", 65)
    beep(self, false)
    self:NextThink(math.min(self:GetDetonateAt(), now + 1))
end

--- Schedules only the next beep or explosion, whichever comes first. Server only.
---@return boolean? scheduled # True while counting down, nil when the charge is removed.
function ENT:Think()
    local ply = self:GetCreator()
    -- Losing the planter must not turn a restricted blast into world damage.
    if not IsValid(ply) or not ply:IsPlayer() or BW.IsJailed(ply) or BW.IsBuildBanned(ply) then
        self:Remove()
        return
    end

    local now, deadline = CurTime(), self:GetDetonateAt()
    if now < deadline then
        local urgent = deadline - now <= 3
        beep(self, urgent)
        self:NextThink(math.min(deadline, now + (urgent and 0.25 or 1)))
        return true
    end

    local origin = self:GetPos() + self:GetUp() * 3
    local settings = BW.Config.C4
    -- The supporting prop can break during the blast. Keep the inflictor alive for every target.
    self:SetParent(NULL)
    local effect = EffectData()
    effect:SetOrigin(origin)
    effect:SetMagnitude(settings.Damage)
    effect:SetScale(1)
    util.Effect("Explosion", effect, true, true)
    sound.Play("weapons/c4/c4_explode1.wav", origin, 100)
    if BW.Loader.Modules.factionmanager then
        util.BlastDamage(self, ply, origin, settings.Radius, settings.Damage)
    end
    self:Remove()
end
