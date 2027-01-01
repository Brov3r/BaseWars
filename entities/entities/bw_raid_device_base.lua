if SERVER then AddCSLuaFile() end

---@class BWRaidDevice : BWBaseEntity # Timed tool used to jam defenses or damage a raid target.
---@field Machine table # Catalog settings for effect radius, duration and optional drill damage.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_base"
ENT.PrintName = BW.Config.Text.Entities.Base
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true

local base = baseclass.Get(ENT.Base)

if CLIENT then
    local icon = Material("icon16/clock.png", "smooth")

    --- Display the single-use control and its remaining operating time. Client only.
    ---@param row BWInfoRow # Per-device display cache.
    ---@return string label # Localized device name.
    ---@return IMaterial symbol # Countdown icon shown with the device.
    function ENT:GetBWInfo(row)
        local deadline = self:GetNWFloat("bw_DeviceUntil", 0)
        local seconds = math.max(0, math.ceil(deadline - CurTime()))
        if row.seconds ~= seconds or row.config ~= BW.Config then
            local text = BW.Config.Text.Machines
            row.seconds, row.config = seconds, BW.Config
            row.value = deadline > 0 and string.Interpolate(self.Machine.Fuse and text.Pulse or text.Active, row) or text.Ready
        end
        return self.PrintName, icon
    end
    return
end

local function hostile(owner, target, raid, modules)
    local other, key = modules.ownership:GetObjectOwner(target)
    if not key or owner == other or key == modules.ownership:GetKey(owner) then return false end
    local group = owner:GetFaction()
    if group and (modules.factionmanager:OwnerFaction(key) == group or owner:IsFactionMember(other)) then return false end
    if raid then return raid.defense.members[key] ~= nil and modules.raids:Opponents(owner, key) end
    return modules.raids:Active(key) == nil
end

-- Never let a device continue after a transfer or across a change of raid.
local function operator(ent, modules)
    local owner = ent.operator
    if not IsValid(owner) or BW.IsJailed(owner) or BW.IsBuildBanned(owner) or ent:IsPlayerHolding()
        or not modules.ownership or not modules.raids or not modules.factionmanager or not modules.factions then return end
    local current, key = modules.ownership:GetObjectOwner(ent)
    if current ~= owner or not key then return end
    local raid = modules.raids:Active(key)
    if ent.raidID ~= (raid and raid.id) or raid and not raid.attack.members[key] then return end
    return owner, raid
end

--- Check a turret immediately before acquisition, including changes of owner or raid. Server only.
---@param turret BWTurret # Live turret requesting a targeting decision.
---@param now number # Current game time in seconds.
---@return boolean jammed # True while an active nearby jammer may suppress this turret.
function ENT:CanJam(turret, now)
    if not self.deadline or now >= self.deadline or self:Health() <= 0 or self:IsMarkedForDeletion()
        or self:GetPos():DistToSqr(turret:GetPos()) > self.Machine.Radius ^ 2 then return false end
    local modules = BW.Loader.Modules
    local owner, raid = operator(self, modules)
    return owner ~= nil and hostile(owner, turret, raid, modules)
end

local ray = { mask = MASK_SOLID, output = {} }

local function drillTarget(ent, owner, raid, modules)
    if not raid or not modules.propprotection or not modules.prophealth then return end
    ray.start, ray.filter = ent:WorldSpaceCenter(), ent
    ray.endpos = ray.start + ent:GetForward() * ent.Machine.Radius
    local hit = util.TraceLine(ray) or ray.output
    local target = hit.Entity
    if hit.StartSolid or hit.AllSolid or not target or not modules.propprotection:IsProp(target)
        or target.BWJailPanel or target:CreatedByMap() or target:IsMarkedForDeletion() or target:Health() <= 0
        or not hostile(owner, target, raid, modules) or not modules.factionmanager:CanDamage(owner, target) then return end
    local _, destructible = modules.prophealth:Settings(target:GetModel())
    if destructible then return target, hit.HitPos end
end

local function reachable(ent, target, owner, raid, modules)
    return raid and IsValid(target) and target.IsBWElectric and target.PowerOutput > 0
        and not target:IsMarkedForDeletion() and target:Health() > 0
        and ent:GetPos():DistToSqr(target:GetPos()) <= ent.Machine.Radius ^ 2
        and hostile(owner, target, raid, modules) and ent:Visible(target)
end

local function generator(ent, owner, raid, modules)
    if not raid then return end
    local pos, nearest, distance = ent:GetPos()
    for _, target in ipairs(ents.FindInSphere(pos, ent.Machine.Radius)) do
        if reachable(ent, target, owner, raid, modules) then
            local d = pos:DistToSqr(target:GetPos())
            if not distance or d < distance then nearest, distance = target, d end
        end
    end
    return nearest
end

--- Revalidates the original defender and generator before each allocation. Server only.
---@param now number # Current game time in seconds.
---@return boolean active # True while the leech can reduce its target's capacity.
function ENT:Draining(now)
    if not self.deadline or now >= self.deadline or self:IsMarkedForDeletion() or self:Health() <= 0 then return false end
    local modules = BW.Loader.Modules
    local owner, raid = operator(self, modules)
    return owner ~= nil and raid ~= nil and reachable(self, self.target, owner, raid, modules)
end

local function shieldInRange(ent, shield, owner, raid, modules)
    return raid and IsValid(shield) and modules.shop:ActiveReceipt(shield)
        and ent:GetPos():DistToSqr(shield:GetPos()) <= ent.Machine.Radius ^ 2
        and hostile(owner, shield, raid, modules)
end

local function nearestShield(ent, owner, raid, modules)
    local shields = modules.shop.State.bw_shield_generator
    if not shields then return end
    local best, range
    for shield in pairs(shields) do
        if shieldInRange(ent, shield, owner, raid, modules) then
            local distance = ent:GetPos():DistToSqr(shield:GetPos())
            if not range or distance < range then best, range = shield, distance end
        end
    end
    return best
end

local function drill(ent, owner, point)
    local info = DamageInfo()
    info:SetAttacker(owner)
    info:SetInflictor(ent)
    info:SetDamageType(DMG_CRUSH)
    info:SetDamagePosition(point)
    info:SetDamage(ent.Machine.Damage)
    ent:EmitSound("ambient/machines/pneumatic_drill_1.wav", 75)
    ent.target:TakeDamageInfo(info)
end

--- Commit the charge only after checking placement, ownership and any required defender target. Server only. Returns nothing.
---@param ply Player # Living player admitted by the base owner-only interaction.
function ENT:OnUse(ply)
    local now = CurTime()
    if self.deadline or not self.Machine or now < (self.nextUse or 0) or self:IsPlayerHolding()
        or BW.IsJailed(ply) or BW.IsBuildBanned(ply) or ply:IsFrozen() or ply:InVehicle()
        or ply:Team() == TEAM_SPECTATOR or ply:GetObserverMode() ~= OBS_MODE_NONE
        or self:NearestPoint(ply:EyePos()):DistToSqr(ply:EyePos()) > BW.Config.Shop.Distance ^ 2
        or not ply:Visible(self) then return end
    self.nextUse = now + 0.5
    local modules, text = BW.Loader.Modules, BW.TextFor(ply).Machines
    if not modules.raids or not modules.shop or not modules.ownership or not modules.refunds
        or not modules.factions or not modules.factionmanager then return end
    local owner, key = modules.ownership:GetObjectOwner(self)
    local receipt, phys = modules.shop:ActiveReceipt(self), self:GetPhysicsObject()
    if not receipt or not IsValid(phys) or owner ~= ply or not key then return end
    local raid = modules.raids:Active(key)
    if self.Machine.RaidOnly and not raid or raid and not raid.attack.members[key] then
        return ply:Notify(BW.NotifyType.Error, text.AttackOnly)
    end
    local target, point
    local scan = self:GetClass() == "bw_raid_scanner"
    if (scan or self.Machine.Fuse) and not modules.raidpulse then return ply:Notify(BW.NotifyType.Error, text.Failed) end
    if self.Machine.Disrupt then
        target = nearestShield(self, owner, raid, modules)
        if not target then return ply:Notify(BW.NotifyType.Error, text.InvalidShield) end
    elseif self.Machine.Drain then
        target = generator(self, owner, raid, modules)
        if not target then return ply:Notify(BW.NotifyType.Error, text.InvalidLeech) end
    elseif self.Machine.Damage then
        target, point = drillTarget(self, owner, raid, modules)
        if not target then return ply:Notify(BW.NotifyType.Error, text.InvalidDrill) end
    end
    if not modules.refunds:Consume(self, receipt) then return ply:Notify(BW.NotifyType.Error, text.Failed) end

    self.operator, self.raidID, self.target = owner, raid and raid.id, target
    self.deadline = now + (self.Machine.Fuse or self.Machine.Duration)
    if scan then
        modules.raidpulse:Fire(self, owner, raid)
        self:Remove()
        return
    end
    if self.Machine.Fuse then self:EmitSound("buttons/blip1.wav", 65, 110, 0.5) end
    if self.Machine.Disrupt then self.nextDrain = now + 1 end
    self:SetNWFloat("bw_DeviceUntil", self.deadline)
    self.PhysgunDisabled = true
    phys:EnableMotion(false)
    self:NextThink(now + 1)
    if point then drill(self, owner, point) end
end

--- Recheck the original target once per second and stop at the first lost lock. Server only.
---@return boolean scheduled # True retains the next water, damage or expiry check.
function ENT:Think()
    local scheduled = base.Think(self)
    if not IsValid(self) or self:IsMarkedForDeletion() or not self.deadline then return scheduled end
    local now, modules = CurTime(), BW.Loader.Modules
    local owner, raid = operator(self, modules)
    if not owner or self.Machine.RaidOnly and not raid or self.Machine.Drain and not self:Draining(now) then
        self:Remove()
        return true
    end
    if self.Machine.Disrupt then
        if not shieldInRange(self, self.target, owner, raid, modules) then
            self:Remove()
            return true
        end
        -- Bill only completed seconds, including the final one even on a delayed server tick.
        local ticks = math.floor(math.min(now, self.deadline) - self.nextDrain) + 1
        if ticks > 0 then
            self.target:Intercept(self.Machine.Disrupt * ticks, false)
            self.nextDrain = self.nextDrain + ticks
            self:EmitSound("ambient/energy/zap3.wav", 58, 95, 0.3)
        end
    end
    if now >= self.deadline then
        if self.Machine.Fuse and modules.raidpulse then modules.raidpulse:Fire(self, owner, raid) end
        self:Remove()
        return true
    end
    if self.Machine.Fuse then self:EmitSound("buttons/blip1.wav", 65, 125, 0.5) end
    self:NextThink(math.min(self.nextDrain or now + 1, self.deadline))
    if self.Machine.Damage then
        local target, point = drillTarget(self, owner, raid, modules)
        if not target or target ~= self.target then
            self:Remove()
            return true
        end
        drill(self, owner, point)
    end
    return true
end
