if SERVER then AddCSLuaFile() end

local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_machine_base"
ENT.PrintName = BW.Config.Text.Entities.Electric
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true

ENT.IsBWStep = true

local base = baseclass.Get(ENT.Base)

if CLIENT then
    local launch = Material("icon16/arrow_up.png", "smooth")
    local trap = Material("icon16/lock.png", "smooth")

    --- Show the next available catch or the public launch action. Client only.
    ---@param row BWInfoRow # Per-device display cache.
    ---@return string label # Name of this contact device.
    ---@return IMaterial icon # Arrow for a pad, lock for a trap.
    function ENT:GetBWInfo(row)
        local pad, powered = self.Machine.Forward, self:IsPowered()
        local remaining = math.max(0, math.ceil(self:GetNWFloat("bw_TrapReady", 0) - CurTime()))
        if row.seconds ~= remaining or row.powered ~= powered or row.config ~= BW.Config then
            local text = BW.Config.Text.Machines
            row.seconds, row.powered, row.config = remaining, powered, BW.Config
            row.value = powered and (pad and text.Launch or remaining > 0 and string.Interpolate(text.Cooldown, row)
                or text.Armed) or nil
        end
        return self.PrintName, pad and launch or trap
    end

    --- Point down the launch axis so rotations are visible before power is supplied. Client only. Returns nothing.
    ---@param flags number # Studio flags passed to the casing.
    function ENT:Draw(flags)
        base.Draw(self, flags)
        if not self.Machine or not self.Machine.Forward then return end
        local center = self:WorldSpaceCenter() + self:GetUp() * 2.5
        local forward, right = self:GetForward(), self:GetRight()
        local tip, shoulder = center + forward * 16, center + forward * 3
        local color = self:IsPowered() and BW.Config.Palette.LightTeal or BW.Config.Palette.Gray500
        render.SetColorMaterial()
        render.DrawBeam(center - forward * 15, tip, 4, 0, 1, color)
        render.DrawBeam(shoulder - right * 12, tip, 4, 0, 1, color)
        render.DrawBeam(shoulder + right * 12, tip, 4, 0, 1, color)
    end
    return
end

--- React to confirmed ground contact, independently of the slower grid tick. Server only. Returns nothing.
---@param ply Player # Living pedestrian standing on the upper side of this device.
---@param mv CMoveData # Current server movement command receiving the launch velocity.
function ENT:StepOn(ply, mv)
    local now, cfg = CurTime(), self.Machine
    if not cfg or now < (self.readyAt or 0) or self:IsPlayerHolding() or not self:IsPowered()
        or self:GetUp().z < 0.9 or BW.IsJailed(ply) or ply:GetObserverMode() ~= OBS_MODE_NONE
        or ply:Team() == TEAM_SPECTATOR then return end
    local owner = self:MachineOwner()
    if not owner then return end
    if cfg.Forward then
        if now < (ply.BWLaunchReady or 0) then return end
        local forward = self:GetForward()
        forward.z = 0
        ply.BWLaunchReady = now + cfg.Cooldown
        ply:SetGroundEntity(NULL)
        mv:SetVelocity(forward:GetNormalized() * cfg.Forward + vector_up * cfg.Lift)
        self:EmitSound("ambient/machines/catapult_throw.wav", 65, 110, 0.4)
        return
    end
    local modules = BW.Loader.Modules
    if not modules.defenses or not modules.defenses:Hostile(owner, ply) then return end
    local cooldown = cfg.Cooldown - (self:GetUpgradeLevel() - 1)
    if not modules.trapeffects:Catch(ply, cfg, cooldown) then return end
    self.readyAt = now + cooldown
    self:SetNWFloat("bw_TrapReady", self.readyAt)
    self:EmitSound("physics/metal/metal_box_impact_hard1.wav", 65, 115, 0.6)
end
