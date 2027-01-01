if SERVER then AddCSLuaFile() end

local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_base"
ENT.PrintName = BW.Config.Text.Entities.Base
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true

local base = baseclass.Get(ENT.Base)

if CLIENT then
    ENT.IsBWWorldPickup = true
    local money = Material("icon16/money.png", "smooth")

    --- Match the apparent stack height of a cash pickup. Client only. Returns nothing.
    function ENT:Initialize()
        local matrix = Matrix()
        matrix:Scale(Vector(1, 1, 5.5))
        self:EnableMatrix("RenderMultiply", matrix)
    end

    --- Display a decoy value without exposing any currency pickup methods. Client only.
    ---@param row BWInfoRow # Readout cache for this decoy.
    ---@param info BWEntityInfo # Formatter shared with real cash stacks.
    ---@return string label # Cash pickup title.
    ---@return IMaterial icon # Standard cash icon.
    function ENT:GetBWInfo(row, info)
        info:CashValue(row, tostring(self.Machine.Amount))
        return BW.Config.Text.Entities.Money, money
    end
    return
end

--- Keep ownership and durability separate from real money entities. Server only. Returns nothing.
function ENT:Initialize()
    base.Initialize(self)
    if not IsValid(self) or self:IsMarkedForDeletion() then return end
    self:SetColor(BW.Config.Colors.Success)
    self:SetCollisionGroup(COLLISION_GROUP_WEAPON)
end

--- Validate a real pickup attempt within reach. Server only.
---@param ply Player # Living visitor pressing use.
---@return boolean allowed # False for a remote attempt, blocked view or held decoy.
function ENT:CanUse(ply)
    return not self:IsPlayerHolding() and not ply:InVehicle() and not ply:IsFrozen()
        and self:NearestPoint(ply:EyePos()):DistToSqr(ply:EyePos()) <= BW.Config.Shop.Distance ^ 2 and ply:Visible(self)
end

--- Detonate once after retiring the purchase and verifying the visitor. Server only. Returns nothing.
---@param ply Player # Visitor trying to take the apparent cash.
function ENT:OnUse(ply)
    local modules = BW.Loader.Modules
    local defenses = modules.defenses
    if not defenses or not modules.refunds then return end
    local owner = modules.ownership:GetObjectOwner(self)
    if not defenses:Hostile(owner, ply) or not modules.refunds:Consume(self, modules.shop:ActiveReceipt(self)) then return end
    local effect = EffectData()
    effect:SetOrigin(self:WorldSpaceCenter())
    util.Effect("Explosion", effect, true, true)
    local radius = self.Machine.Radius
    for _, target in player.Iterator() do
        if not IsValid(self) or self:IsMarkedForDeletion() then return end
        local distance = defenses:Reach(self, target, radius)
        if distance and defenses:Hostile(owner, target) then
            defenses:Damage(owner, self, target, self.Machine.Damage * (1 - distance / radius), DMG_BLAST)
        end
    end
    self:Remove()
end
