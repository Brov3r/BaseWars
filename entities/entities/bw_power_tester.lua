if SERVER then
    AddCSLuaFile()
end

---@class BWPowerTester : BWElectric # Temporary load for inspecting the power display without a generator.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_electric"
ENT.PrintName = BW.Config.Text.Shop.Items.tester
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.PowerUsage = 10
ENT.EnergyCapacity = 300
ENT.ChargeRate = 30

if CLIENT then return end

---@type BWElectric # Retain the usual physics, health, use permissions and water damage.
local base = baseclass.Get(ENT.Base)

--- Starts on a full battery so the charge bar moves immediately. Server only. Returns nothing.
function ENT:Initialize()
    -- Keep the exact model the shop used to check clearance.
    local model = self:GetModel()
    if model and model ~= "" then self.Model = model end
    base.Initialize(self)
    if not IsValid(self) or self:IsMarkedForDeletion() then return end
    self:SetStoredEnergy(self.EnergyCapacity)
end

--- Toggles simulated mains power for this tester only. Server only. Returns nothing.
---@param ply Player # Owner authorized by bw_base to operate the tester.
function ENT:OnUse(ply)
    self:SetPowerInput(self:GetExternalPower() and 0 or self.PowerUsage)
end
