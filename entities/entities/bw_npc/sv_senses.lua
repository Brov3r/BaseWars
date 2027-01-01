---@class BWContact # A local observation, never a link to the actor's current coordinates.
---@field Actor Entity # Observed actor, checked again before use.
---@field Position Vector # Last observed destination in world coordinates.
---@field AimPoint? Vector # Last visible center for distance checks, absent before a sighting.
---@field Expires number # Game time in seconds when this evidence becomes stale.
---@field Kind string # "sight" or the name of the latest noise or damage cue.
---@field Visible boolean # In the last visual sweep. Fire still requires a fresh trace.
---@field SeenAt? number # Last sighting time in seconds, absent before visual contact.
---@field HeardAt? number # Last sound time in seconds, absent before an audible event.
---@field RetryAt? number # Game time when pursuit may resume after a failed route. Absent for reachable targets.

--- Perception and memory methods for BaseWars NextBots.
---@type BWNPC
local ENT = ENT
local ignorePlayers = GetConVar("ai_ignoreplayers")

--- Staggers initial scans and creates a private trace buffer. Server only. Returns nothing.
function ENT:InitSenses()
    self.NextSense = CurTime() + math.Rand(0, self.Settings.Senses.Interval)
    self.SightTrace = { mask = MASK_SHOT, filter = self, output = {} }
end

local function foreignGroup(bot, actor)
    return actor.IsBWNPC == true and actor.Settings ~= nil and actor.Settings.Group ~= bot.Settings.Group
end

--- Override to implement diplomacy after the common protection checks. Server only.
---@param actor Entity # Eligible living actor other than this bot.
---@return boolean enemy # False for neutral actors and members of the same bot group.
function ENT:IsHostileTo(actor)
    if actor:IsPlayer() then return self.Settings.HostilePlayers end
    return foreignGroup(self, actor)
end

--- Applies life, stealth and BaseWars protection rules before evaluating hostility. Server only.
---@param actor Entity # Possible source or intended target.
---@return boolean allowed # False for protected, absent, dead, hidden or friendly actors.
function ENT:CanTarget(actor)
    if not IsValid(actor) or actor == self or actor:IsMarkedForDeletion() or actor:Health() <= 0
        or actor:IsFlagSet(FL_NOTARGET) or actor:GetNoDraw() then return false end
    if actor:IsPlayer() then
        local protection = BW.Loader.Modules.spawnprotection
        if not protection or protection.State[actor] or (ignorePlayers and ignorePlayers:GetBool())
            or not actor:Alive() or actor:Team() == TEAM_SPECTATOR or actor:GetObserverMode() ~= OBS_MODE_NONE
            or BW.IsHidden(actor) or BW.IsJailed(actor) or actor:HasGodMode() or actor:GetNWBool("BW_IsInvis") then
            return false
        end
    elseif not actor:IsNPC() and not actor:IsNextBot() then
        return false
    end
    return self:IsHostileTo(actor)
end

--- Supplies a stable origin for both ballistic and sensory traces. Server only.
---@return Vector origin # World position at the profile's eye height.
function ENT:SightOrigin()
    local pos = self:GetPos()
    pos.z = pos.z + self.Settings.Senses.EyeHeight
    return pos
end

local function clear(bot, origin, point, actor)
    local trace = bot.SightTrace
    trace.start, trace.endpos = origin, point
    local hit = util.TraceLine(trace) or trace.output
    return not hit.StartSolid and not hit.AllSolid and (not hit.Hit or hit.Entity == actor)
end

--- Tests range, field of view and unobstructed line of sight without changing memory. Server only.
---@param actor Entity # Candidate for a fresh observation.
---@return boolean visible # False for excluded actors, cover or a point outside the vision cone.
function ENT:CanSee(actor)
    if not IsValid(actor) or actor == self then return false end
    local cfg = self.Settings.Senses
    local origin, point = self:SightOrigin(), actor:WorldSpaceCenter()
    if origin:DistToSqr(point) > cfg.Sight ^ 2 then return false end
    local delta = point - origin
    delta:Normalize()
    if self:GetForward():Dot(delta) < math.cos(math.rad(cfg.FOV * 0.5)) then return false end
    return self:CanTarget(actor) and clear(self, origin, point, actor)
end

--- Records a fixed location for a target. Only a verified sighting may grant visual contact. Server only.
---@param actor Entity # Hostile actor associated with the observation.
---@param position Vector # Last known world position, copied on receipt.
---@param kind string # "sight" for a verified sighting, otherwise a nonvisual cue.
---@param lifetime? number # Seconds until expiry, defaulting to the profile's sight or hearing memory.
---@return BWContact? contact # Updated evidence, or nil if the actor or location is ineligible.
function ENT:Remember(actor, position, kind, lifetime)
    if not self:CanTarget(actor) or not isvector(position) then return end
    local now, cfg = CurTime(), self.Settings.Senses
    local contact = self.Contacts[actor]
    if not contact or contact.Expires <= now then
        contact = { Actor = actor, Position = Vector(), Visible = false }
        self.Contacts[actor] = contact
    end
    if kind == "sight" then
        contact.Visible, contact.SeenAt = true, now
        contact.AimPoint = actor:WorldSpaceCenter()
        lifetime = lifetime or cfg.SeenMemory
    else
        contact.HeardAt = now
        if contact.Visible and contact.Expires > now then return contact end
        contact.Visible = false
        lifetime = lifetime or cfg.HeardMemory
    end
    contact.Position:Set(position)
    contact.Kind, contact.Expires = kind, now + lifetime
    return contact
end

--- Discards one observation or all evidence. Server only. Returns nothing.
---@param actor? Entity # Actor to forget, or omit to clear memory and focus.
function ENT:Forget(actor)
    if actor == nil then
        table.Empty(self.Contacts)
        self.Focus = nil
        return
    end
    self.Contacts[actor] = nil
    if self.Focus == actor then self.Focus = nil end
end

--- Retrieves live evidence, immediately discarding stale or protected targets. Server only.
---@param actor? Entity # Observed actor, defaulting to the current focus.
---@return BWContact? contact # Last known evidence, or nil if no usable contact remains.
function ENT:GetContact(actor)
    actor = actor or self.Focus
    local contact = self.Contacts[actor]
    if not contact then return end
    if contact.Expires <= CurTime() or not self:CanTarget(actor) then
        self:Forget(actor)
        return
    end
    return contact
end

--- Attenuates an event behind cover and stores its location without granting sight. Server only.
---@param source Entity # Actor responsible for the event.
---@param position Vector # Snapshot of the sound origin in the world.
---@param radius number # Audible radius before cover, in Source units.
---@param kind string # Cue identifier such as "footstep" or "gunshot". Sight is reserved.
---@return boolean heard # False if ignored, out of range or inaudible through cover.
function ENT:Hear(source, position, radius, kind)
    if kind == "sight" or not self:AIEnabled() then return false end
    local cfg, origin = self.Settings.Senses, self:SightOrigin()
    local range = math.min(radius, cfg.Hearing)
    local distance = origin:DistToSqr(position)
    if range <= 0 or distance > range ^ 2 or not self:CanTarget(source) then return false end
    if distance > (range * cfg.Occlusion) ^ 2 and not clear(self, origin, position, source) then return false end
    self:Remember(source, position, kind)
    return true
end

--- Scores observations without reading unseen actors' transforms. Override for custom tactics. Server only.
---@param contact BWContact # Unexpired memory of an eligible actor.
---@return number score # Higher values win. Prefer visible actors and avoid rapid focus switches.
function ENT:ThreatScore(contact)
    local distance = self:GetPos():Distance(contact.Position)
    return (contact.Visible and 2 or 0) + (self.Focus == contact.Actor and 0.2 or 0) + 1 / (1 + distance / 500)
end

--- Adds one candidate to the visual sweep. Server only. Returns nothing.
---@param actor Entity # Actor to record only after passing the full sight test.
function ENT:Observe(actor)
    if self:CanSee(actor) then self:Remember(actor, actor:GetPos(), "sight") end
end

local defaultHostility, defaultTarget = ENT.IsHostileTo, ENT.CanTarget
local defaultSight, defaultObserve = ENT.CanSee, ENT.Observe

--- Override to supply other candidate sets, calling Observe once per actor. Server only. Returns nothing.
function ENT:ScanVision()
    -- Only the stock policy guarantees that a whole group can be skipped before observation.
    local standard = self.IsHostileTo == defaultHostility and self.CanTarget == defaultTarget
        and self.CanSee == defaultSight and self.Observe == defaultObserve
    if not standard or self.Settings.HostilePlayers then
        for _, ply in player.Iterator() do self:Observe(ply) end
    end
    local service = standard and BW.Loader.Modules.npc
    if service and service.State == self.Listeners then
        local nearby = service:NearbyListeners(self, self.Settings.Senses.Sight)
        if nearby then
            for _, bot in ipairs(nearby) do
                if self.Listeners[bot] and bot ~= self and IsValid(bot) and foreignGroup(self, bot) then
                    self:Observe(bot)
                end
            end
            return
        end
    end
    for bot in pairs(self.Listeners) do
        if not standard or (bot ~= self and IsValid(bot) and foreignGroup(self, bot)) then self:Observe(bot) end
    end
end

--- Runs a visual sweep and chooses a response from remembered facts. Server only. Returns nothing.
---@param now number # Current game time in seconds.
function ENT:UpdateSenses(now)
    -- Existing actors can survive a Lua refresh that first introduces standing orders.
    if not self.Settings.Behavior then self:SetBehavior({}) end
    self.NextSense = now + self.Settings.Senses.Interval
    for _, contact in pairs(self.Contacts) do contact.Visible = false end
    self:ScanVision()

    local best, score
    local inside = self:IsInTerritory(self:GetPos(), true)
    for actor in pairs(self.Contacts) do
        local contact = self:GetContact(actor)
        if inside and contact and (not contact.RetryAt or now >= contact.RetryAt) and self:ResponseTask(contact) then
            local value = self:ThreatScore(contact)
            if not score or value > score then best, score = actor, value end
        end
    end
    self.Focus = best
    self:UpdateResponse()
end

--- Reacts to a hit from outside the cone using only the incoming direction. Server only. Returns nothing.
---@param info CTakeDamageInfo # Engine damage event, never retained.
function ENT:OnInjured(info)
    local actor = info:GetAttacker()
    if not self:AIEnabled() or not self:CanTarget(actor) then return end
    if self:CanSee(actor) then
        self:Remember(actor, actor:GetPos(), "sight")
    elseif not self:GetContact(actor) then
        local force = info:GetDamageForce()
        force.z = 0
        if force:LengthSqr() > 0 then self:Remember(actor, self:GetPos() - force:GetNormalized() * 128, "hit") end
    end
    self.NextSense = 0
end

--- Prevents tracking a respawn through a previous life. Server only. Returns nothing.
---@param victim Entity # Actor reported killed by the engine.
function ENT:OnOtherKilled(victim)
    self:Forget(victim)
end
