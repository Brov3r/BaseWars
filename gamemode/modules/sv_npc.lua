---@class BWNextBots : BWModule # Server factory and sound dispatch for active BaseWars bots.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "NextBots"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "spawnprotection", "effects" }

local listeners, special, retry = 0, {}, {}
local eyeMargin = 128

--- Updates the retained listener set and its spatial query policy. Server only. Returns nothing.
---@param bot BWNPC # Initialized listener, or a departing listener during removal.
---@param active boolean # True to register or refresh its hearing profile, false to detach it.
function MODULE:SetListener(bot, active)
    if active then
        if not self.State[bot] then listeners = listeners + 1 end
        self.State[bot] = true
        local stored = scripted_ents.GetStored("bw_npc")
        local base = stored and stored.t
        -- Custom ears can hear beyond the collision bounds or implement their own attenuation.
        special[bot] = (not base or bot.Hear ~= base.Hear or bot.SightOrigin ~= base.SightOrigin
            or math.abs(bot.Settings.Senses.EyeHeight) > eyeMargin) or nil
    elseif self.State[bot] then
        self.State[bot], special[bot], retry[bot] = nil, nil, nil
        listeners = listeners - 1
    end
end

--- Queries the engine partition for a large group. Callers must still check membership and range. Server only.
---@param origin BWNPC|Vector # Observer for vision, or a world position for a sound event.
---@param radius number # Maximum distance in Source units, before exact spherical tests.
---@return Entity[]? nearby # Box candidates including unrelated entities, or nil to iterate the listener set directly.
function MODULE:NearbyListeners(origin, radius)
    -- For short lists a direct walk avoids materializing nearby props on a densely built base.
    if listeners < 16 then return end
    local sound = isvector(origin)
    local key = sound and self or origin
    if retry[key] and CurTime() < retry[key] then return end
    local center = sound and origin or origin:SightOrigin()
    local extent = Vector(radius, radius, radius + (sound and eyeMargin or 0))
    local nearby = ents.FindInBox(center - extent, center + extent)
    if #nearby < listeners then return nearby end
    -- In a crowded area retry later. The fallback always reads the live listener set.
    retry[key] = CurTime() + 1
end

--- Creates a bot from trusted server settings, including partial nested overrides. Server only.
---@param position Vector # Feet position in the world, chosen by the calling game mechanic.
---@param settings? table # Overrides for BW.Config.NPC. Omit for the class defaults.
---@param angles? Angle # Initial facing, defaulting to zero angles.
---@param class? string # A bw_npc subclass or bw_npc itself when omitted.
---@return BWNPC? bot # Spawned bot, or nil for an invalid position, class or failed spawn.
function MODULE:Spawn(position, settings, angles, class)
    if not isvector(position) or not util.IsInWorld(position) then return end
    local bot = ents.Create(class or "bw_npc")
    if not IsValid(bot) then return end
    if not bot.IsBWNPC then
        bot:Remove()
        return
    end
    bot.BWOverrides = settings
    bot:SetPos(position)
    if angles then bot:SetAngles(angles) end
    bot:Spawn()
    if not IsValid(bot) or bot:IsMarkedForDeletion() then return end
    bot:Activate()
    return bot
end

--- Reports a single audible event without emitting audio or revealing the source. Server only. Returns nothing.
---@param source Entity # Actor responsible for the sound, filtered by each listener's hostility policy.
---@param position Vector # World position when the event occurred, never a live tracking reference.
---@param radius number # Maximum unobstructed distance in Source units, positive.
---@param kind? string # Event identifier for custom listeners, defaulting to "noise".
function MODULE:EmitNoise(source, position, radius, kind)
    if not IsValid(source) or not isvector(position) or radius <= 0 then return end
    local nearby = self:NearbyListeners(position, radius)
    if nearby then
        for _, bot in ipairs(nearby) do
            if self.State[bot] and not special[bot] and bot ~= source and IsValid(bot) then
                bot:Hear(source, position, radius, kind or "noise")
            end
        end
    end
    for bot in pairs(nearby and special or self.State) do
        if bot ~= source and IsValid(bot) then bot:Hear(source, position, radius, kind or "noise") end
    end
end

--- Joins server weapon and movement events to the retained listener set. Returns nothing. Server only.
function MODULE:Init()
    local effects = assert(BW.Loader.Modules.effects)
    listeners, special, retry = 0, {}, {}
    for bot in pairs(self.State) do
        if IsValid(bot) then
            listeners = listeners + 1
            self:SetListener(bot, true)
        else
            self.State[bot] = nil
        end
    end
    self:Hook("EntityFireBullets", function(mod, shooter, bullet)
        if not next(mod.State) then return end
        local actor = IsValid(bullet.Attacker) and bullet.Attacker or shooter
        if IsValid(actor) and actor:IsWeapon() then actor = actor:GetOwner() end
        if IsValid(actor) then
            -- Navigate to the shooter's feet, not to an unreachable muzzle above the floor.
            mod:EmitNoise(actor, actor:GetPos(), BW.Config.NPC.Senses.Gunshot, "gunshot")
        end
    end)
    self:Hook("PlayerFootstep", function(mod, ply, pos, _, _, volume)
        if not next(mod.State) or effects:HasAbility(ply, "SilentSteps") then return end
        mod:EmitNoise(ply, pos, BW.Config.NPC.Senses.Footstep * volume, "footstep")
    end)
end
