if SERVER then AddCSLuaFile() end

---@class BWBooster : BWBaseEntity # Shared physics and one-use purchase checks for the booster subclasses.
---@field BWFactoryDose? BWBoosterOrder # Server-only proof of a paid brew. Absent for jars with shop receipts.
---@field BoosterIcon string # Silk texture path used in the shop and beside the health bars.
---@field BoosterColor string # Palette key shared by the jar and countdown ring.
---@field BoosterDuration number # Positive lifetime of a single dose in game seconds.
---@field BoosterModifiers BWEffectModifier[] # Rules registered under the entity class by the server.
---@field BoosterStart? fun(ply: Player, dose: table): boolean # Creates optional server resources on first use. False rejects the dose.
---@field BoosterValid? fun(dose: table): boolean # Optionally end a dose early when its world object disappears.
---@field BoosterInterval? number # Seconds between pulses. Omit for a modifier without periodic work.
---@field BoosterTick? fun(ply: Player, effects: BWEffects, dose: table) # Server pulse on use and on each interval, without restarting on renewal.
---@field BoosterStop? fun(ply: Player, dose: table, reloading: boolean) # Server cleanup for any per-dose resources, including during Lua refresh.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_base"
ENT.PrintName = BW.Config.Text.Boosters.Base
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.IsBWBooster = true
ENT.PhysgunDisabled = true
ENT.GravgunDisabled = false
ENT.FreezeDisabled = true

if CLIENT then return end

---@type BWBaseEntity # Keep the shop's placement model and the usual equipment durability.
local base = baseclass.Get(ENT.Base)

--- Applies the jar's placement model, sale delay and color. Server only. Returns nothing.
function ENT:Initialize()
    local model = self:GetModel()
    if not self.BoosterModifiers or not model or model == "" then
        self:Remove()
        return
    end
    self.Model = model
    -- The base removes unreceipted jars at their deadline without crediting a shop refund.
    self.AutoSellTime = self.BWFactoryDose and self.BWFactoryDose.lifetime or BW.Config.Boosters.AutoSellTime
    if self.BWFactoryDose then self:SetNWBool("bw_Brewed", true) end
    base.Initialize(self)
    if not IsValid(self) or self:IsMarkedForDeletion() then return end
    self:SetColor(BW.Config.Palette[self.BoosterColor])
    if self.SellAt then self:NextThink(self.SellAt) end
end

--- Allows public use without sharing tool, pickup or resale permissions. Server only.
---@param ply Player # Living player selected by the base equipment's use handler.
---@return boolean allowed # False for spectators, restricted players, expired items or unreachable jars.
function ENT:CanUse(ply)
    if (self.SellAt and CurTime() >= self.SellAt) or BW.IsJailed(ply) or ply:IsFrozen()
        or ply:InVehicle() or ply:Team() == TEAM_SPECTATOR or ply:GetObserverMode() ~= OBS_MODE_NONE then return false end
    local eye = ply:EyePos()
    return self:NearestPoint(eye):DistToSqr(eye) <= BW.Config.Shop.Distance ^ 2 and ply:Visible(self)
end

--- Excludes manual and automatic sales while the server applies the dose. Server only. Returns nothing.
---@param ply Player # Consumer, who may be different from the buyer.
function ENT:OnUse(ply)
    local modules = BW.Loader.Modules
    local boosters = modules.boosters
    --- A temporarily inactive booster module must leave the purchase usable.
    ---@cast boosters BWBoosters, +nil
    local active = modules.shop and modules.shop.State[self:GetClass()]
    local receipt = self.BWFactoryDose or (active and active[self])
    if not receipt or receipt.selling or not boosters then return end
    receipt.selling = true
    if not boosters:Consume(ply, self:GetClass()) then
        receipt.selling = nil
        return
    end
    self:Remove()
end

--- Sleeps until expiry. A failed payment keeps the receipt for a later retry. Server only.
---@return boolean scheduled # True overrides the engine's default think interval.
function ENT:Think()
    if not self.SellAt then return base.Think(self) end
    return self:CheckAutoSale()
end
