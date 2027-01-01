if SERVER then AddCSLuaFile() end

---@class BWRecycler : BWMachine # Converts weapon cases and eligible supplies into physical cash.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_machine_base"
ENT.PrintName = BW.Config.Text.Entities.Electric
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true

if CLIENT then return end

local mins, maxs = Vector(-5, -3, -2), Vector(5, 3, 7)
local margin = Vector(2, 2, 2)
local outlet = { mask = MASK_SOLID, output = {}, filter = {} }

local function casePrice(class)
    for _, recipe in ipairs(BW.Config.WeaponFactory.Recipes) do
        if recipe.Class == class then return recipe.Price end
    end
    -- Direct shop purchases pack the product ID as the weapon class without a factory recipe.
    for _, category in ipairs(BW.Config.Shop.Categories) do
        if category.ID == "weapons" then
            for _, item in ipairs(category.Items) do
                if item.Class == "spawned_weapon" and item.ID == class then return item.Price end
            end
        end
    end
end

--- Accept public weapon cases and only the owner's unexpired supplies. Server only.
---@param other Entity # Physical pickup in contact with the intake.
---@return boolean allowed # False for busy or recently ejected items and unpowered machines.
function ENT:CanInteract(other)
    if other.collecting or (other.BWStorageExit or 0) > CurTime() or not self:IsPowered() then return false end
    if other:GetClass() == "spawned_weapon" then
        --- The case stores the weapon class used by both catalogs.
        ---@cast other BWWeaponCase
        return casePrice(other:GetWeaponClass()) ~= nil
    end
    if not other.Supply or (other.SellAt and CurTime() >= other.SellAt) then return false end
    local owner = self:MachineOwner()
    return IsValid(owner) and BW.Loader.Modules.ownership:GetObjectOwner(other) == owner
end

--- Reserve the input until both the output hull and any paid receipt have been verified. Server only. Returns nothing.
---@param other Entity # Compatible weapon case or shop supply.
function ENT:OnInteract(other)
    local modules = BW.Loader.Modules
    local owner = self:MachineOwner()
    if not owner or not modules.pickups or not modules.refunds or not modules.bigint then return end
    local receipt = other.Supply and modules.shop:ActiveReceipt(other)
    if other.Supply and not receipt then return end
    local price
    if receipt then
        price = receipt.price
    elseif other:GetClass() == "spawned_weapon" then
        --- Only weapon cases can be recycled without an active purchase receipt.
        ---@cast other BWWeaponCase
        price = casePrice(other:GetWeaponClass())
    end
    if not price then return end
    if other.BWCasePrice and modules.bigint.Compare(price, other.BWCasePrice) > 0 then price = other.BWCasePrice end
    local level = self:GetUpgradeLevel()
    local percent = self.Machine.Percent + (level - 1) * 2 + (level == 5 and 2 or 0)
    local amount = modules.bigint.Percent(price, percent)
    if not amount or amount == 0 then return end

    local top = self:OBBCenter()
    top.z = self:OBBMaxs().z + 11
    outlet.start, outlet.endpos = self:WorldSpaceCenter(), self:LocalToWorld(top)
    outlet.filter[1], outlet.filter[2] = self, other
    outlet.mins, outlet.maxs = self:GetRotatedAABB(mins, maxs)
    local hit = util.TraceHull(outlet) or outlet.output
    outlet.filter[1], outlet.filter[2] = nil, nil
    if hit.Hit or hit.StartSolid or hit.AllSolid or not util.IsInWorld(outlet.endpos) then return end
    other.collecting = true
    local cash = modules.pickups:PrepareDrop(outlet.endpos, amount)
    if not cash or not IsValid(self) or self:MachineOwner() ~= owner or not self:IsPowered()
        or not IsValid(other) or other:IsMarkedForDeletion() or receipt and
            (modules.ownership:GetObjectOwner(other) ~= owner or not modules.refunds:Consume(other, receipt)) then
        if cash and IsValid(cash) then cash:Remove() end
        if IsValid(other) then other.collecting = nil end
        return
    end
    other:Remove()
    cash.collecting = nil
end

--- Retry resting inputs after a power outage or a blocked outlet. Server only. Returns nothing.
function ENT:RunMachine()
    local low, high = self:WorldSpaceAABB()
    local bottom, top = self:GetCollisionBounds()
    for _, other in ipairs(ents.FindInBox(low - margin, high + margin)) do
        if IsValid(other) and not other:IsMarkedForDeletion() and (other.Supply or other:GetClass() == "spawned_weapon")
            and self:CanInteract(other) then
            local a, b = other:GetCollisionBounds()
            if util.IsOBBIntersectingOBB(self:GetPos(), self:GetAngles(), bottom - margin, top + margin,
                other:GetPos(), other:GetAngles(), a, b, 0) then
                self:OnInteract(other)
                return
            end
        end
    end
end
