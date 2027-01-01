if SERVER then AddCSLuaFile() end

local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_machine_base"
ENT.PrintName = BW.Config.Text.Entities.Electric
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true

if CLIENT then return end

local base = baseclass.Get(ENT.Base)

local function trigger(ent, owner, defenses, now)
    local cfg, class, radius = ent.Machine, ent:GetClass(), ent:GetMachineRange()
    local gas = class == "bw_gas_trap"
    if gas then radius = math.min(radius, BW.Config.Gas.Radius) end
    local activated = false
    for _, ply in player.Iterator() do
        if ply:Alive() and defenses:Reach(ent, ply, radius) and defenses:Hostile(owner, ply) then
            if gas then
                if defenses:ReleaseGas(owner, ent) then ent.readyAt = now + cfg.Cooldown end
                return
            end
            if class == "bw_disarm_trap" then
                local effects = BW.Loader.Modules.trapeffects
                if effects and effects:Disarm(ply, cfg) then activated = true end
            elseif cfg.Pull then
                -- Damp horizontal momentum instead of accumulating an unlimited launch velocity.
                local direction = ent:WorldSpaceCenter() - ply:WorldSpaceCenter()
                direction.z = 0
                local speed = ply:GetVelocity()
                speed.z = 0
                ply:SetVelocity(direction:GetNormalized() * math.min(direction:Length() * 3, cfg.Pull) - speed * 0.4)
                activated = true
            elseif now >= (ply.BWFlashReady or 0) then
                ply.BWFlashReady = now + cfg.Cooldown
                ply:ScreenFade(SCREENFADE.IN, BW.Config.Palette.White, cfg.Duration * 0.75, cfg.Duration * 0.25)
                activated = true
            end
        end
    end
    if not activated then return end
    ent.readyAt = now + cfg.Cooldown
    if class == "bw_disarm_trap" then ent:SetNWFloat("bw_TrapReady", ent.readyAt) end
    if not cfg.Pull then ent:EmitSound("buttons/blip2.wav", 65, 130, 0.5) end
end

--- Sample moving targets between power checks, sleeping through trap cooldowns. Server only.
---@return boolean scheduled # True retains the earlier of the next power or activation check.
function ENT:Think()
    local now = CurTime()
    if now >= (self.nextPowerAt or 0) then
        base.Think(self)
        if not IsValid(self) or self:IsMarkedForDeletion() then return true end
        self.nextPowerAt = now + 1
    end
    local wake = self.nextPowerAt
    if self:IsPowered() and not self:IsPlayerHolding() and now >= (self.readyAt or 0) then
        local defenses = BW.Loader.Modules.defenses
        local owner = self:MachineOwner()
        if owner and defenses then trigger(self, owner, defenses, now) end
        wake = math.min(wake, math.max(now + 0.25, self.readyAt or 0))
    elseif self.readyAt and self.readyAt > now then
        wake = math.min(wake, self.readyAt)
    end
    self:NextThink(wake)
    return true
end
