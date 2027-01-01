---@class BWDeathReport : BWModule # Tracks damage during each player's life and sends a private death summary.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Death Report"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "factionmanager" }

---@type BWFactionManager # Server-side ownership lookup shared with the faction protection rules.
local manager
local objectHealth = setmetatable({}, { __mode = "k" })

local function objectOwner(ent)
    if not IsValid(ent) or ent:IsWorld() or ent:IsPlayer() or ent:IsWeapon() then return end
    if BW.Config.DeathScreen.ProjectileWeapons[ent:GetClass()] then return end
    if ent:IsNPC() or ent:IsNextBot() then
        -- Sandbox sets the creator even for autonomous NPCs spawned from the menu.
        local controller = ent:GetOwner()
        if IsValid(controller) and controller:IsPlayer() then return controller end
        return
    end
    return manager:GetObjectOwner(ent)
end

-- Only the first result participates in combat totals. The second supplies the owner portrait.
local function combatant(source, damage)
    if IsValid(source) and not source:IsPlayer() then
        local owner = objectOwner(source)
        if owner then return source, owner end
        if source:IsNPC() or source:IsNextBot() then return source end
        if source:IsVehicle() then
            local driver = source:GetDriver()
            if IsValid(driver) and driver:IsPlayer() then return driver end
        end
    end

    -- Some devices credit their player directly and identify themselves only as the inflictor.
    local device = damage:GetInflictor()
    if device ~= source then
        local owner = objectOwner(device)
        if owner then return device, owner end
    end
    if IsValid(source) and source:IsPlayer() then return source end
end

-- Each side has its own lifetime. Respawning must not erase the other player's totals.
local function totals(state, ply, opponent)
    local fights = state.fights
    local life = fights[ply]
    if not life then
        life = {}
        fights[ply] = life
    end
    local record = life[opponent]
    if not record then
        record = { dealt = 0, dealtHits = 0, received = 0, receivedHits = 0 }
        life[opponent] = record
        if not opponent:IsPlayer() then state.tracked[opponent] = true end
    end
    return record
end

local function recordHit(mod, victim, attacker, amount)
    if not attacker or attacker == victim or amount <= 0 then return end
    if victim:IsPlayer() and not victim:IsBot() then
        local incoming = totals(mod.State, victim, attacker)
        incoming.received = incoming.received + amount
        incoming.receivedHits = incoming.receivedHits + 1
    end
    if attacker:IsPlayer() and not attacker:IsBot() and attacker:Alive() then
        local outgoing = totals(mod.State, attacker, victim)
        outgoing.dealt = outgoing.dealt + amount
        outgoing.dealtHits = outgoing.dealtHits + 1
    end
end

local function afterDamage(mod, target, damage, taken)
    if not IsValid(target) then return end
    local source, amount = damage:GetAttacker(), damage:GetDamage()
    if target:IsPlayer() then
        -- DoPlayerDeath handles the final hit even when the remaining health is negative.
        if not taken or not target:Alive() or target:Health() <= 0 then return end
    else
        if not IsValid(source) or not source:IsPlayer() then return end
        local before = objectHealth[target]
        objectHealth[target] = nil
        if before then
            -- BaseWars props apply their own resistance without changing the engine damage info.
            amount = before - math.max(0, target:Health())
        elseif not taken then
            return
        end
        if not target:IsNPC() and not target:IsNextBot() and not objectOwner(target) then return end
    end
    recordHit(mod, target, combatant(source, damage), amount)
end

local function cause(victim, source, killer, damage)
    if killer == victim then return "suicide" end
    if not killer then
        if not IsValid(source) or source:IsWorld() then return "worldspawn" end
        return source:GetClass()
    end

    local weapon = damage:GetWeapon()
    if IsValid(weapon) and weapon:IsWeapon() then return weapon:GetClass() end
    local inflictor = damage:GetInflictor()
    if IsValid(inflictor) and inflictor ~= killer then return inflictor:GetClass() end
    weapon = killer.GetActiveWeapon and killer:GetActiveWeapon()
    return IsValid(weapon) and weapon:GetClass() or ""
end

local function writeCount(value)
    net.WriteUInt(math.Clamp(math.Round(value), 0, 65535), 16)
end

local function writeTotals(damage, hits)
    net.WriteUInt(math.Clamp(math.Round(damage), 0, 4294967295), 32)
    writeCount(hits)
end

local function onDeath(mod, victim, source, damage)
    if not IsValid(victim) then return end
    -- Count the lethal event exactly once, including damage beyond the remaining health.
    local opponent, owner = combatant(source, damage)
    recordHit(mod, victim, opponent, damage:GetDamage())
    local settings = BW.Config.DeathScreen
    local boosters = BW.Loader.Modules.boosters
    --- A normal death still has a report while booster logic reloads.
    ---@cast boosters BWBoosters, +nil
    local delay = boosters and boosters:Revival(victim)
    if not delay then
        delay = math.max(0, settings.RespawnDelay)
        local pads = BW.Loader.Modules.spawnpoint
        --- Ordinary map respawns remain available while the pad module reloads.
        ---@cast pads BWSpawnPoint, +nil
        if pads then delay = pads:Plan(victim, delay) end
    end
    local readyAt = CurTime() + delay
    mod.State.pending[victim] = readyAt
    if victim:IsBot() then return end

    local killer = owner or opponent
    local opposed = opponent ~= nil and opponent ~= victim
    net.Start(settings.Message)
    net.WriteFloat(readyAt)
    net.WriteFloat(delay)
    net.WriteString(owner and opponent:GetClass() or cause(victim, source, killer, damage))
    net.WriteBool(opposed)
    if opposed then
        local record = totals(mod.State, victim, opponent)
        net.WriteBool(killer:IsPlayer())
        if killer:IsPlayer() then
            local group = killer:GetFaction()
            net.WriteUInt(killer:UserID(), 32)
            net.WriteString(killer:Nick())
            net.WriteString(group and group.Label or "")
            writeCount(killer:Armor())
            writeCount(killer:GetMaxArmor())
            net.WriteBool(owner ~= nil)
            if owner then net.WriteEntity(opponent) end
        else
            net.WriteEntity(killer)
            net.WriteString(killer:GetClass())
        end
        writeCount(killer:Health())
        writeCount(killer:GetMaxHealth())
        writeTotals(record.dealt, record.dealtHits)
        writeTotals(record.received, record.receivedHits)
    end
    net.Send(victim)
end

local function reset(mod, ply)
    mod.State.fights[ply], mod.State.pending[ply] = nil, nil
end

local function forgetOpponent(mod, ent)
    for _, life in pairs(mod.State.fights) do life[ent] = nil end
end

--- Collects confirmed hits and retains sandbox's manual respawn controls. Server only. Returns nothing.
function MODULE:Init()
    local factions = BW.Loader.Modules.factionmanager
    --- The loader starts the ownership provider before the death report module.
    ---@cast factions BWFactionManager
    manager = factions
    util.AddNetworkString(BW.Config.DeathScreen.Message)
    self.State.fights = self.State.fights or {}
    self.State.pending = self.State.pending or {}
    self.State.tracked = self.State.tracked or {}
    self:Hook("EntityTakeDamage", function(_, target, damage)
        if not IsValid(target) or target:IsPlayer() or target:IsNPC() or target:IsNextBot() then return end
        local source = damage:GetAttacker()
        if not IsValid(source) or not source:IsPlayer() then return end
        local health = target:Health()
        objectHealth[target] = health > 0 and health or nil
    end)
    self:Hook("PostEntityTakeDamage", afterDamage)
    self:Hook("DoPlayerDeath", onDeath)
    self:Hook("PostPlayerDeath", function(mod, ply)
        -- Base sets a fixed two-second delay in PlayerDeath. Only replace it for normal deaths.
        local readyAt = mod.State.pending[ply]
        if readyAt and IsValid(ply) then ply.NextSpawnTime = readyAt end
        reset(mod, ply)
    end)
    self:Hook("PlayerSpawn", reset)
    self:Hook("PlayerDisconnected", function(mod, ply)
        reset(mod, ply)
        forgetOpponent(mod, ply)
    end)
    self:Hook("EntityRemoved", function(mod, ent)
        if not mod.State.tracked[ent] then return end
        mod.State.tracked[ent] = nil
        forgetOpponent(mod, ent)
    end)
end
