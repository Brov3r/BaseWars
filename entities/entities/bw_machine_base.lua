if SERVER then AddCSLuaFile() end

---@class BWMachine : BWElectric # Powered automation shared by the shop's stationary machines.
---@field Machine table # Per-model operating settings from the shop catalog.
---@field DefenseRange? boolean # Use the slower defensive range curve instead of utility scaling.
---@field RunMachine? fun(self: BWMachine, owner: Player, key: string, modules: table) # Server work for one powered second with a verified owner.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_electric"
ENT.PrintName = BW.Config.Text.Entities.Electric
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true

--- Applies utility or defensive range scaling to this machine. Shared.
---@return integer radius # Effective reach in Source units, zero for contact-only machines.
function ENT:GetMachineRange()
    local level = BW.Config.Equipment.Levels[self:GetUpgradeLevel()]
    local percent = self.DefenseRange and level.DefenseRadius or level.Radius
    return math.floor((self.Machine.Radius or 0) * percent / 100 + 0.5)
end

--- Reads the speed bonus of an installed printer cooler. Shared.
---@return integer bonus # Additional print speed in percent, zero for machines without cooling.
function ENT:GetCoolingBonus()
    if not self.Machine.Bonus then return 0 end
    return self.Machine.Bonus + (self:GetUpgradeLevel() - 1) * self.Machine.Step
end

if CLIENT then
    local icon = Material("icon16/cog.png", "smooth")

    --- Shows the effective reach and any consumables or operating problems. Client only.
    ---@param row BWInfoRow # Cached machine-specific readout above the equipment.
    ---@return string label # Localized device name.
    ---@return IMaterial symbol # Automation icon for the readout.
    function ENT:GetBWInfo(row)
        local text = BW.Config.Text.Machines
        local radius, bonus = self:GetMachineRange(), self:GetCoolingBonus()
        local capacity = self.Machine.Charges and self.Machine.Charges + self:GetUpgradeLevel() - 1
        local count = capacity and self:GetNWInt("bw_Water", self.Machine.Charges)
        local seconds = self:GetClass() == "bw_disarm_trap" and math.max(0, math.ceil(self:GetNWFloat("bw_TrapReady", 0) - CurTime()))
        local blocked = self:IsPowered() and self:GetNWBool("bw_Blocked", false)
        if row.config ~= BW.Config or row.radius ~= radius or row.count ~= count or row.capacity ~= capacity or row.seconds ~= seconds
            or row.bonus ~= bonus or row.blocked ~= blocked then
            row.seconds = seconds
            row.config, row.radius, row.count, row.capacity = BW.Config, radius, count, capacity
            row.bonus, row.blocked = bonus, blocked
            if seconds and seconds > 0 then
                row.value = string.Interpolate(text.Cooldown, row)
            elseif blocked then
                row.value = self:GetClass() == "bw_money_collector" and text.NoBank or text.NoFunds
            elseif radius > 0 then
                row.value = string.Interpolate(count and text.Water or bonus > 0 and text.Cool or text.Range, row)
            end
        end
        return self.PrintName, icon
    end
    return
end

--- Resolves an authenticated owner for paid automation, including after a transfer. Server only.
---@return Player? owner # Online owner, nil when the purchase or owner cannot be verified.
---@return string? key # Account key for matching property, nil without a live owner.
function ENT:MachineOwner()
    local modules = BW.Loader.Modules
    if not self.Machine or not modules.shop or not modules.ownership or not modules.shop:ActiveReceipt(self) then return end
    local owner, key = modules.ownership:GetObjectOwner(self)
    if IsValid(owner) and key then return owner, key end
end

--- Finds the nearest eligible piece of property for one maintenance pulse. Server only.
---@param owner Player # Verified current owner of the station.
---@param check fun(target: Entity, machine: BWMachine): boolean|number|nil # Returns true or the HP to restore for a matching target.
---@return Entity? target # Nearest owned prop or device, nil when nothing needs maintenance.
---@return boolean|number? result # Selected predicate result, nil when no target matched.
function ENT:MaintenanceTarget(owner, check)
    local modules = BW.Loader.Modules
    if not modules.propprotection then return end
    local origin, radius = self:WorldSpaceCenter(), self:GetMachineRange()
    local nearest = radius * radius
    local selected, result
    for _, ent in ipairs(ents.FindInSphere(origin, radius)) do
        if ent ~= self and IsValid(ent) and not ent:IsMarkedForDeletion() and not ent.BWJailPanel
            and (ent.IsBWElectric or ent.IsBWStorage or modules.propprotection:IsProp(ent)) and ent:Health() > 0 then
            local match = check(ent, self)
            if match then
                local distance = origin:DistToSqr(ent:NearestPoint(origin))
                if distance <= nearest and modules.ownership:GetObjectOwner(ent) == owner then
                    nearest, selected, result = distance, ent, match
                end
            end
        end
    end
    return selected, result
end

--- Runs automatic work only for purchased equipment. Passive coolers are queried by printers. Server only. Returns nothing.
function ENT:OnPoweredTick()
    if not self.RunMachine then return end
    local owner, key = self:MachineOwner()
    if owner and key then self:RunMachine(owner, key, BW.Loader.Modules) end
end
