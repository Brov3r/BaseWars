if SERVER then AddCSLuaFile() end

---@class BWLaserAlarm : BWMachine # Powered beam detector that warns its owner of crossings.
---@field nextAlarm? number # Earliest server time in seconds for a fresh crossing notification.
---@field sirenUntil? number # End of the current one-shot cue in game seconds, zero for a silent crossing.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_machine_base"
ENT.PrintName = BW.Config.Text.Entities.Electric
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true

local base = baseclass.Get(ENT.Base)
local trace = { mask = MASK_SOLID, output = {} }

local function beam(ent)
    trace.start = ent:WorldSpaceCenter()
    trace.endpos = trace.start + ent:GetForward() * ent:GetMachineRange()
    trace.filter = ent
    return util.TraceLine(trace) or trace.output
end

if CLIENT then
    local laser = Material("effects/laser1")

    --- Extend the model bounds along the local beam so it stays visible across a doorway. Client only. Returns nothing.
    function ENT:Initialize()
        if not self.Machine then return end
        local low, high = self:GetModelBounds()
        local levels = BW.Config.Equipment.Levels
        high.x = high.x + self.Machine.Radius * levels[#levels].Radius / 100
        self:SetRenderBounds(low, high)
    end

    --- Draw a local beam up to the first solid obstacle. Client only. Returns nothing.
    ---@param flags number # Studio flags passed to the emitter model.
    function ENT:Draw(flags)
        base.Draw(self, flags)
        if not self.Machine or not self:IsPowered() then return end
        local hit = beam(self)
        if hit.StartSolid or hit.AllSolid then return end
        render.SetMaterial(laser)
        render.DrawBeam(trace.start, hit.HitPos, 1.5, 0, 1, BW.Config.Palette.Red)
    end
    return
end

-- Adjacent beams can trip on the same step. Share only the sound, keeping each owner's warning.
local function soundAlarm(ent, now, alarms)
    local origin, range = ent:GetPos(), ent.Machine.Radius
    for other in pairs(alarms) do
        if IsValid(other) and (other.sirenUntil or 0) > now and origin:DistToSqr(other:GetPos()) <= range * range then
            return 0
        end
    end
    ent:EmitSound("ambient/alarms/klaxon1.wav", 65, 100, 0.35, CHAN_ITEM)
    return now + 1.1
end

local function crossed(ent, ply, now)
    if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() or ply:GetObserverMode() ~= OBS_MODE_NONE
        or BW.IsHidden(ply) or BW.IsJailed(ply) then return end
    local owner, key = ent:MachineOwner()
    local modules = BW.Loader.Modules
    local rules = modules.propprotection
    if not owner or not rules or not modules.factions or owner == ply or owner:IsFactionMember(ply) then return end
    local visitor, grants = modules.ownership:GetKey(ply), rules.Grants[key]
    if not visitor or BW.Config.PropProtection.Enabled and not grants
        or grants and bit.band(grants[visitor] or 0, rules.Friend) ~= 0 then return end

    ent.nextAlarm = now + ent.Machine.Cooldown
    ent.sirenUntil = soundAlarm(ent, now, modules.shop.State.bw_laser_alarm)
    local messages = BW.TextFor(owner).Machines
    owner:Notify(BW.NotifyType.Warning, messages.Alarm)
    local group = owner:GetFaction()
    if not group then return end
    local values = { owner = owner:Nick() }
    for _, member in ipairs(group:GetOnlineMembers()) do
        if member ~= owner then
            member:Notify(BW.NotifyType.Warning, string.Interpolate(BW.TextFor(member).Machines.FactionAlarm, values))
        end
    end
end

--- Sample crossings independently of the slower power and fire checks. Server only.
---@return boolean scheduled # True keeps the next beam sample or one-second standby check.
function ENT:Think()
    local now = CurTime()
    if now >= (self.nextPowerAt or 0) then
        -- Stop a looping sample left on a previously triggered detector across Lua refresh.
        if self.nextAlarm and not self.sirenUntil then
            self:StopSound("ambient/alarms/scanner_alert_pass1.wav")
            self.sirenUntil = 0
        end
        base.Think(self)
        if not IsValid(self) or self:IsMarkedForDeletion() then return true end
        self.nextPowerAt = now + 1
    end
    if not self:IsPowered() or self:IsPlayerHolding() then
        self.lastCrossing = nil
        self:NextThink(self.nextPowerAt)
        return true
    end
    local hit = beam(self)
    local visitor = IsValid(hit.Entity) and hit.Entity:IsPlayer() and hit.Entity or nil
    if visitor and visitor ~= self.lastCrossing and now >= (self.nextAlarm or 0) then
        crossed(self, visitor, now)
    end
    self.lastCrossing = visitor
    self:NextThink(math.min(self.nextPowerAt, now + 0.05))
    return true
end
