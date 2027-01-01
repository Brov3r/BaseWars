if SERVER then AddCSLuaFile() end

local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_machine_base"
ENT.PrintName = BW.Config.Text.Entities.Electric
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true

ENT.RenderGroup = RENDERGROUP_BOTH

local function capacity(ent)
    return ent.Machine.Capacity + (ent:GetUpgradeLevel() - 1) * ent.Machine.Step
end

if CLIENT then
    local icon = Material("icon16/shield.png", "smooth")

    --- Extend bounds to the largest upgrade so a dome is visible from its edge. Client only. Returns nothing.
    function ENT:Initialize()
        if not self.Machine then return end
        local levels = BW.Config.Equipment.Levels
        local size = self.Machine.Radius * levels[#levels].DefenseRadius / 100 + 64
        local box = Vector(size, size, size)
        self:SetRenderBounds(-box, box)
    end

    --- Draw a translucent boundary from either side. Client only. Returns nothing.
    function ENT:DrawTranslucent()
        if not self.Machine or not self:IsPowered() or self:GetNWFloat("bw_Shield", self.Machine.Capacity) <= 0 then return end
        local center, radius = self:WorldSpaceCenter(), self:GetMachineRange()
        if EyePos():DistToSqr(center) < radius * radius then radius = -radius end
        render.SetColorMaterial()
        render.DrawSphere(center, radius, 36, 24, BW.Config.Palette.Dome)
    end

    --- Exposes remaining shield HP independently from the generator's casing. Client only.
    ---@param row BWInfoRow # Per-generator text cache.
    ---@return string label # Generator name.
    ---@return IMaterial symbol # Shield icon.
    ---@return number fraction # Remaining shield charge from zero to one.
    function ENT:GetBWInfo(row)
        local cfg, radius, maximum = self.Machine, self:GetMachineRange(), capacity(self)
        local charge = math.ceil(self:GetNWFloat("bw_Shield", cfg.Capacity))
        if row.charge ~= charge or row.capacity ~= maximum or row.radius ~= radius or row.config ~= BW.Config then
            row.charge, row.capacity, row.radius, row.config = charge, maximum, radius, BW.Config
            row.value = string.Interpolate(BW.Config.Text.Machines.Shield, row)
        end
        return self.PrintName, icon, charge / maximum
    end
    return
end

--- Spends charge on an incoming external hit. Server only.
---@param damage number # HP remaining after the target's own defenses.
---@param person boolean # True limits coverage to the player protection percentage.
---@return number remaining # Damage that penetrated the dome.
function ENT:Intercept(damage, person)
    local cfg = self.Machine
    self.rechargeAt = CurTime() + cfg.Delay
    local charge = self:GetNWFloat("bw_Shield", cfg.Capacity)
    local amount = math.min(charge, person and damage * cfg.Protection / 100 or damage)
    if amount > 0 then self:SetNWFloat("bw_Shield", charge - amount) end
    return damage - amount
end

--- Restores charge only after a quiet interval with power available. Server only. Returns nothing.
function ENT:RunMachine()
    if CurTime() < (self.rechargeAt or 0) then return end
    local cfg = self.Machine
    local charge = self:GetNWFloat("bw_Shield", cfg.Capacity)
    local maximum = capacity(self)
    if charge < maximum then self:SetNWFloat("bw_Shield", math.min(maximum, charge + cfg.Recharge)) end
end
