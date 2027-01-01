if SERVER then AddCSLuaFile() end

---@class BWStorage : BWElectric # Public container using equipment pricing and durability without a power connection.
---@field Storage string # Catalog discriminator, cash for banks and cases for bins.
---@field RecordDonation? fun(self: BWStorage, drop: BWMoneyPickup, amount: number|string) # Donation boxes rank contributors only after a successful deposit.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_electric"
ENT.PrintName = BW.Config.Text.Entities.Base
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.IsBWStorage = true
ENT.IsBWElectric = false

--- Reads the bin capacity at its installed level. Shared.
---@return integer capacity # Maximum simultaneous weapon cases.
function ENT:GetCaseCapacity()
    return BW.Config.Equipment.Levels[self:GetUpgradeLevel()].Cases
end

if CLIENT then
    local bank = Material("icon16/money.png", "smooth")
    local bin = Material("icon16/briefcase.png", "smooth")

    --- Supplies the public balance or occupied slots below the owner's name. Client only.
    ---@param row BWInfoRow # Private display cache for this container, reused between samples.
    ---@param info BWEntityInfo # Client label renderer supplying cash formatting and transitions.
    ---@return string label # Caption paired with the right-aligned amount or case count.
    ---@return IMaterial icon # Silk icon for the type of contents.
    ---@return number? fill # Occupied fraction for weapon bins, nil for unbounded banks.
    function ENT:GetBWInfo(row, info)
        local modules, text = BW.Loader.Modules, BW.Config.Text.Storage
        if modules.electricinfo then modules.electricinfo:ReadUpgrade(self, row) end
        local digits = self:GetNWString("bw_Storage", "0")
        if self.Storage == "cash" then
            info:CashValue(row, digits)
            return text.Cash, bank
        end
        local capacity = self:GetCaseCapacity()
        if row.config ~= BW.Config or row.digits ~= digits or row.capacity ~= capacity then
            row.config, row.digits, row.capacity = BW.Config, digits, capacity
            row.count = tonumber(digits) or 0
            row.value = string.Interpolate(text.Capacity, row)
        end
        return text.Cases, bin, info:DisplayValue(self, "storage.fill", row.count / capacity)
    end
    return
end

local function purchase(ent)
    local shop = BW.Loader.Modules.shop
    local active = shop and shop.State[ent:GetClass()]
    local receipt = active and active[ent]
    if type(receipt) == "table" and not receipt.selling and not receipt.upgrading and not receipt.storing then
        return receipt
    end
end

--- Rechecks the lock on each withdrawal, including selections from an already open menu. Server only.
---@param ply Player # Player pressing use or confirming a case selection.
---@return boolean allowed # False outside reach, behind cover or while restricted.
function ENT:CanUse(ply)
    if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() or BW.IsJailed(ply)
        or ply:IsFrozen() or ply:InVehicle() or ply:Team() == TEAM_SPECTATOR
        or ply:GetObserverMode() ~= OBS_MODE_NONE or self:Health() <= 0 or self:IsMarkedForDeletion() then return false end
    if not self:CheckAccessLock(ply) then return false end
    local eye = ply:EyePos()
    return self:NearestPoint(eye):DistToSqr(eye) <= BW.Config.Shop.Distance ^ 2 and ply:Visible(self)
end

--- Accepts compatible loose pickups regardless of the depositor's ownership. Server only.
---@param other Entity # Live non-player object touching the container.
---@return boolean allowed # False for a locked pickup, recent ejection or wrong pickup class.
function ENT:CanInteract(other)
    if other.collecting or (other.BWStorageExit or 0) > CurTime() then return false end
    local class = other:GetClass()
    return self.Storage == "cash" and class == "spawned_money"
        or self.Storage == "cases" and class == "spawned_weapon"
end

--- Consumes a pickup only after its full contents are secured. Server only. Returns nothing.
---@param other BWMoneyPickup|BWWeaponCase # Validated physical drop admitted by CanInteract.
function ENT:OnInteract(other)
    local receipt = purchase(self)
    if not receipt then return end
    if self.Storage == "cash" then
        local modules = BW.Loader.Modules
        --- CanInteract admits only cash to this container.
        ---@cast other BWMoneyPickup
        local amount = other:GetAmount()
        if not modules.refunds or not modules.bigint or modules.bigint.Compare(amount, 0) <= 0 then return end
        other.collecting = true
        local total = modules.bigint.Add(receipt.deposit or 0, amount)
        if not modules.refunds:SetDeposit(self, receipt, total) then
            other.collecting = nil
            return
        end
        if self.RecordDonation then self:RecordDonation(other, amount) end
        if self:GetClass() == "bw_bank" and other.BWPrinterOwner and other.BWXPAmounts
            and modules.payday and modules.actionxp then
            local owner, id = modules.ownership:GetObjectOwner(self)
            if id == other.BWPrinterOwner and IsValid(owner) and modules.payday:IsActive(owner) then
                local sources, printed = other.BWXPAmounts, other.BWPrintXP
                other:Remove()
                modules.actionxp:Pickup(owner, sources, printed)
                return
            end
        end
    else
        --- CanInteract admits only weapon cases to this container.
        ---@cast other BWWeaponCase
        local class, ammo = other:GetWeaponClass(), other:GetAmmoCount()
        if class == "" or ammo < 0 or not (weapons.GetStored(class) or list.HasEntry("Weapon", class)) then return end
        local cases = receipt.cases or {}
        if #cases >= self:GetCaseCapacity() then return end
        other.collecting = true
        cases[#cases + 1] = { class = class, ammo = ammo, dropper = other.BWDropper, price = other.BWCasePrice }
        receipt.cases = cases
        self:SetNWString("bw_Storage", tostring(#cases))
    end
    other:Remove()
end

-- Sweep from the player so even a point-blank withdrawal stays on their side of the hull.
local mins, maxs = Vector(-16, -16, -10), Vector(16, 16, 10)
local function eject(ent, ply, receipt, contents, index)
    local modules = BW.Loader.Modules
    if not modules.pickups or not modules.refunds then return false end
    local start, target = ply:WorldSpaceCenter(), ent:WorldSpaceCenter()
    local trace = util.TraceHull({ start = start, endpos = target, mins = mins, maxs = maxs, filter = ply, mask = MASK_SOLID })
    local position = start + (target - start) * (trace.StartSolid and 0 or trace.Fraction * 0.8)
    if not util.IsInWorld(position) then return false end

    -- Spawn callbacks must not sell or withdraw the same contents.
    receipt.storing = true
    local drop = modules.pickups:PrepareDrop(position, contents)
    receipt.storing = nil
    if not drop then return false end
    if not IsValid(ent) or purchase(ent) ~= receipt or not ent:CanUse(ply) then
        drop:Remove()
        return false
    end
    if index then
        table.remove(receipt.cases, index)
        ent:SetNWString("bw_Storage", tostring(#receipt.cases))
    elseif not modules.refunds:SetDeposit(ent, receipt, 0) then
        drop:Remove()
        return false
    end
    drop.collecting = nil
    drop:GetPhysicsObject():SetVelocity((start - target):GetNormalized() * 65 + vector_up * 45)
    return true
end

--- Ejects the original selection even if other players have since shifted the list. Server only. Returns nothing.
---@param ply BWPickupPlayer # Player whose open menu and reach were verified by the server.
---@param selected BWStoredCase # Original server-side entry, never reconstructed from client values.
function ENT:TakeCase(ply, selected)
    local receipt = purchase(self)
    local text = BW.TextFor(ply).Storage
    if receipt and receipt.cases then
        for i, entry in ipairs(receipt.cases) do
            if entry == selected then
                if not eject(self, ply, receipt, entry, i) then ply:Notify(BW.NotifyType.Error, text.Failed) end
                return
            end
        end
    end
    ply:Notify(BW.NotifyType.Info, text.Changed)
end

--- Opens the case list or dispenses all banked cash as one public stack. Server only. Returns nothing.
---@param ply BWPickupPlayer # Living player authorized by CanUse.
function ENT:OnUse(ply)
    local receipt = purchase(self)
    if not receipt or (ply.BWStorageReady or 0) > CurTime() then return end
    ply.BWStorageReady = CurTime() + 0.35
    local modules, text, kind = BW.Loader.Modules, BW.TextFor(ply).Storage, BW.NotifyType
    if receipt.cases and #receipt.cases > 0 then
        if modules.weaponbin then modules.weaponbin:Open(ply, self, receipt.cases) end
        return
    end
    local amount = receipt.deposit or 0
    if amount == 0 then
        ply:Notify(kind.Info, text.Empty)
    elseif eject(self, ply, receipt, amount) then
        ply:Notify(kind.Success, string.Interpolate(text.Withdrawn, {
            currency = BW.Config.Economy.Currency, amount = modules.bigint.Decimal(amount)
        }))
    else
        ply:Notify(kind.Error, text.Failed)
    end
end

--- Spills loot in place of the electrical destruction blast. Server only. Returns nothing.
function ENT:OnDestroyed()
    local shop = BW.Loader.Modules.shop
    local active = shop and shop.State[self:GetClass()]
    local receipt = active and active[self]
    if not receipt or receipt.selling then return end
    local modules, origin = BW.Loader.Modules, self:WorldSpaceCenter()
    if receipt.cases then
        local drops = modules.pickups:PrepareCases(origin, receipt.cases, true)
        if drops then modules.pickups:FinishCases(drops) end
    elseif receipt.deposit and receipt.deposit ~= 0 then
        local cash = modules.pickups:PrepareDrop(origin, receipt.deposit)
        if not cash then return end
        if not modules.refunds:SetDeposit(self, receipt, 0) then
            cash:Remove()
            return
        end
        cash.collecting = nil
        cash:GetPhysicsObject():SetVelocity(vector_up * 85)
    end
end
