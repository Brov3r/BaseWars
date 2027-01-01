if SERVER then AddCSLuaFile() end

---@class BWSprinkler : BWMachine # Water reservoir and automatic firefighting for nearby property.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_machine_base"
ENT.PrintName = BW.Config.Text.Entities.Electric
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true

if CLIENT then return end

--- Uses a paid extinguisher only if the tank has room. Server only.
---@return boolean filled # True when all charges were restored, false when already full.
function ENT:RefillSprinkler()
    local capacity = self.Machine.Charges + self:GetUpgradeLevel() - 1
    if self:GetNWInt("bw_Water", self.Machine.Charges) >= capacity then return false end
    self:SetNWInt("bw_Water", capacity)
    return true
end

local function burning(ent)
    return ent:IsOnFire()
end

--- Stops at most one fire per powered second and spends a charge only on success. Server only. Returns nothing.
---@param owner Player # Online player whose equipment and props the sprinkler protects.
function ENT:RunMachine(owner)
    local water = self:GetNWInt("bw_Water", self.Machine.Charges)
    if water <= 0 then return end
    local target = self:MaintenanceTarget(owner, burning)
    if not target then return end
    if target.IsBWBase then
        --- Equipment tracks ignition separately from the engine fire effect.
        ---@cast target BWBaseEntity
        if not target:StopBurning() then return end
    else
        target:Extinguish()
        if target:IsOnFire() then return end
    end
    self:SetNWInt("bw_Water", water - 1)
    self:EmitSound("ambient/water/water_spray1.wav", 65)
end
