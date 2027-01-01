---@class BWSkillState : BWModule # Authoritative learned ranks, equipped techniques and persistent timers.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE
MODULE.Name = "Skill State"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "database", "ownership", "effects", "skilltree" }

---@type BWDatabase # Synchronous transaction store for loadouts and deadlines.
local db
---@type BWEffects # Owns persistent rank grants.
local effects
---@type BWOwnership # Resolves authenticated account keys.
local ownership
---@type BWSkillTree # Stable skill identifiers and unlock rules.
local tree
local channel
local schema = [[CREATE TABLE IF NOT EXISTS bw_skill_state (
    owner TEXT NOT NULL, name TEXT NOT NULL, value INTEGER NOT NULL, PRIMARY KEY (owner, name)
)]]
local write = "INSERT OR REPLACE INTO bw_skill_state(owner,name,value) VALUES(?,?,?)"
-- Only retire known v1 sources. A missing addon or a temporarily absent definition must not erase a purchase.
local retired = {
    ballistics = true, brace = true, last_stand = true, juggernaut = true,
    momentum = true, breach = true, finisher = true, blitz = true,
    low_profile = true, soft_landing = true, quiet_pace = true, climber = true,
    free_runner = true, overload = true, wrecker = true, fault_line = true,
    siege = true, first_strike = true, camouflage = true, counterfire = true,
    deadeye = true, insulation = true, deep_breath = true, impact_pads = true,
    second_wind = true, blood_rush = true, sunder = true, scrapper = true,
    berserk = true, tracker = true, tough_hide = true, big_game = true,
    pack_defense = true, weak_spot = true, antidote = true, clean_sweep = true,
    apex = true,
}

local function store(s, key, value)
    return s.bot or db:Query(write, { s.key, key, value }) ~= nil
end

local function flush(s)
    if not s.dirty then return end
    local now, wall = CurTime(), os.time()
    local ok = db:Transaction(function()
        for id in pairs(s.dirty) do
            if not store(s, "cd." .. id, wall + math.ceil(s.cool[id] - now)) then return false end
        end
        return true
    end)
    if ok then s.dirty = nil end
end

--- Records and privately publishes a changed skill deadline. Server only. Returns nothing.
---@param s table # Player session owning this timer.
---@param id string # Stable skill ID, or combat for the loadout lock.
---@param seconds? number # Cooldown duration in seconds. Omit to keep the current deadline.
---@param active? number # Optional absolute game time when the active effect ends.
---@param count? number # Optional stacks or shield points.
function MODULE:Clock(s, id, seconds, active, count)
    if seconds then
        s.cool[id] = CurTime() + seconds
        s.dirty = s.dirty or {}
        s.dirty[id] = true
    end
    if s.bot or id == "combat" or not IsValid(s.ply) then return end
    local node = tree.ByID[id]
    if not node then return end
    net.Start(channel)
    net.WriteUInt(1, 2)
    net.WriteUInt(node.Index, 8)
    net.WriteFloat(s.cool[id] or 0)
    net.WriteFloat(active or 0)
    net.WriteUInt(math.Clamp(math.ceil(count or 0), 0, 255), 8)
    net.Send(s.ply)
end

--- Extends the lock after a confirmed combat interaction. Server only. Returns nothing.
---@param ply Entity # Participant, ignored if not a connected player with a session.
function MODULE:Combat(ply)
    local s = self.State[ply]
    if not s then return end
    s.life.lastCombat = CurTime()
    self:Clock(s, "combat", BW.Config.Skills.CombatLock)
end

--- Sends a brief world effect at a fixed point to the owner and optionally their faction. Server only. Returns nothing.
---@param ply Player # Authenticated player whose current faction may receive the signal.
---@param position Vector # Last observed point, never a hidden entity reference.
---@param shared boolean # Include other members of the player's current faction when true.
function MODULE:Pulse(ply, position, shared)
    --- Only modules with faction support publish shared cues.
    ---@cast ply BWFactionPlayer
    for _, recipient in player.Iterator() do
        if not recipient:IsBot() and (recipient == ply or shared and ply:IsFactionMember(recipient)) then
            net.Start(channel)
            net.WriteUInt(2, 2)
            net.WriteVector(position)
            net.Send(recipient)
        end
    end
end

local function pack(slots)
    local result = 0
    for i = 1, #tree.Branches do result = result + (slots[i] or 0) * 4 ^ (i - 1) end
    return result
end

--- Resynchronizes predicted abilities on a loadout change, respawn or fresh menu snapshot. Server only. Returns nothing.
---@param s table # Authenticated session with confirmed movement skills.
---@param respawn? boolean # Clear previous life indicators without clearing ongoing cooldowns.
function MODULE:Sync(s, respawn)
    if s.bot or not IsValid(s.ply) then return end
    net.Start(channel)
    net.WriteUInt(0, 2)
    net.WriteUInt(s.v.double_jump or 0, 2)
    net.WriteUInt(s.v.parkour or 0, 5)
    net.WriteFloat(s.cool.double_jump or 0)
    net.WriteBool(respawn == true)
    net.Send(s.ply)
end

--- Rebuilds the hot-path values after a committed purchase, reset or slot change. Server only. Returns nothing.
---@param s table # Authenticated session with confirmed ranks and slot choices.
function MODULE:Update(s)
    local values = {}
    local level = db:GetPlayerData(s.ply, "Level") or 0
    s.paused = tree:Spent(s.ranks) > level
    for i, node in ipairs(tree.Nodes) do
        local rank = s.ranks[i]
        if rank > 0 and not s.paused then
            if node.Technique then
                local slot = s.slots[node.Branch]
                if slot > 0 and tree:Eligible(node, s.ranks) then
                    values[node.ID] = math.min(rank, slot == 2 and 3 or 2)
                end
            elseif node.Values then
                values[node.ID] = node.Values[rank]
            elseif node.ID == "steel_core" then
                -- Attribute only the extra recovery capacity to this branch when armor is restored.
                values.steel_core = node.Bonuses[2].Amount * rank
            end
        end
    end
    local life, old = s.life, s.v
    if s.paused or (old and old.stride and not values.stride) then life.run = nil end
    if not values.charge and not values.stride then life.sprinting = nil end
    if not values.charge then life.charge = nil end
    if not values.counter then life.counter = nil end
    if not values.adaptation then life.kind = nil end
    if not values.breach_signal then life.breach = nil end
    if not values.breach_signal and not values.combat_rush then life.breachTarget = nil end
    if not values.service then life.work = nil end
    if not values.fortress then
        if life.shield then self:Clock(s, "fortress") end
        life.shield, life.crouch = nil, nil
    end
    if not values.combo and life.combo then
        life.combo = nil
        self:Clock(s, "combo")
    end
    if not values.mark then
        if life.mark then self:Clock(s, "mark") end
        life.mark, life.aim = nil, nil
    end
    if not values.emergency then life.emergency = nil end
    if not values.weakness and life.weakTarget then
        life.weakTarget, life.hits = nil, nil
        self:Clock(s, "weakness")
    end
    s.v = values
    effects:Refresh(s.ply)
    if not old or old.double_jump ~= values.double_jump or old.parkour ~= values.parkour then
        self:Sync(s)
    end
end

local function migrate(s, saved, stored)
    local version = BW.Config.Skills.Revision
    if (stored.revision or 0) >= version then return true end
    local remove = {}
    for id in pairs(retired) do
        local key = tree.Prefix .. id
        if saved[key] then remove[key] = true end
    end
    s.free = next(saved) ~= nil or s.free
    local function receipt()
        return store(s, "revision", version) and store(s, "free", s.free and 1 or 0)
    end
    if next(remove) then
        return effects:ResetPaid(s.ply, tree.Prefix, 0, "Retired skills", remove, receipt)
    end
    return db:Transaction(receipt)
end

--- Loads a private session once the owner's effects are available. Server only.
---@param ply Player # Authenticated player whose tree is needed.
---@return table? session # Current selections and runtime values, nil while persistence is unavailable.
function MODULE:Get(ply)
    local state = self.State[ply]
    if state then return state end
    if not IsValid(ply) then return end
    local key = ownership:GetKey(ply)
    if not key or not db:GetPlayerData(ply, "Level") then return end
    local saved = effects:SavedSources(ply, tree.Prefix)
    if not saved then return end
    local bot = ply:IsBot()
    local rows = bot and {} or db:Query("SELECT name,value FROM bw_skill_state WHERE owner=?", { key })
    if not rows then return end
    local stored, cool = {}, {}
    for _, row in ipairs(rows) do
        local value = tonumber(row.value)
        stored[row.name] = value
        if row.name:sub(1, 3) == "cd." and value > os.time() then
            cool[row.name:sub(4)] = CurTime() + value - os.time()
        end
    end
    local s = { ply = ply, key = key, bot = bot, cool = cool, slots = {}, life = { spawned = CurTime() }, free = stored.free == 1 }
    if not bot and not migrate(s, saved, stored) then return end
    s.revision = BW.Config.Skills.Revision
    s.ranks = tree:ReadRanks(saved)
    local slots, used, mastered = stored.slots or 0, 0, 0
    for i, branch in ipairs(tree.Branches) do
        local choice = math.floor(slots / 4 ^ (i - 1)) % 4
        local rank = s.ranks[branch.Nodes[8].Index]
        if rank == 0 or used >= BW.Config.Skills.Slots then choice = 0 end
        if choice > 1 then
            choice = rank == 3 and mastered < BW.Config.Skills.Masteries and 2 or 1
        end
        if choice > 0 then used = used + 1 end
        if choice == 2 then mastered = mastered + 1 end
        s.slots[i] = choice
    end
    self.State[ply] = s
    self:Update(s)
    for id in pairs(cool) do self:Clock(s, id) end
    return s
end

--- Equips or disables one learned technique or its mastery within server limits. Server only.
---@param s table # Current authoritative session.
---@param index integer # One-based branch index validated by the request handler.
---@param mastery boolean # True to toggle only the mastery slot.
---@return boolean changed # False for unavailable ranks, full slots or a failed write.
function MODULE:Toggle(s, index, mastery)
    local old, used, mastered = s.slots[index], 0, 0
    local node = tree.Branches[index].Nodes[8]
    local rank = s.ranks[node.Index]
    if s.paused or ((old == 0 or mastery) and not tree:Eligible(node, s.ranks)) then return false end
    if rank == 0 or (mastery and (rank < 3 or old == 0)) then return false end
    for _, choice in ipairs(s.slots) do
        if choice > 0 then used = used + 1 end
        if choice == 2 then mastered = mastered + 1 end
    end
    local settings = BW.Config.Skills
    if old == 0 and used >= settings.Slots then return false end
    if mastery and old == 1 and mastered >= settings.Masteries then return false end
    local choice = old == 0 and 1 or 0
    if mastery then choice = old == 1 and 2 or 1 end
    if old == 0 and rank == 3 and mastered < settings.Masteries then choice = 2 end
    s.slots[index] = choice
    if not store(s, "slots", pack(s.slots)) then
        s.slots[index] = old
        return false
    end
    self:Update(s)
    return true
end

--- Removes ranks and equipped slots in the same transaction as the refund fee. Server only.
---@param s table # Player session receiving refunded points.
---@param branch? integer # Branch index, nil for the entire tree.
---@param price integer # Validated fee in currency units, zero for a free refund.
---@return boolean cleared # False if storage or payment failed.
function MODULE:Refund(s, branch, price)
    local selection, slots = {}, {}
    for i, group in ipairs(tree.Branches) do
        local clear = not branch or i == branch
        slots[i] = clear and 0 or s.slots[i]
        if clear then
            for _, node in ipairs(group.Nodes) do selection[node.Source] = true end
        end
    end
    local ok = effects:ResetPaid(s.ply, tree.Prefix, price, "Skill reset", selection, function()
        return store(s, "slots", pack(slots)) and (branch ~= nil or store(s, "free", 0))
    end)
    if not ok then return false end
    if not branch then s.free = false end
    s.slots = slots
    for i, node in ipairs(tree.Nodes) do
        if selection[node.Source] then s.ranks[i] = 0 end
    end
    self:Update(s)
    return true
end

--- Restores players after authentication and preserves elapsed cooldowns across disconnects. Server only. Returns nothing.
function MODULE:Init()
    db, ownership = assert(BW.Loader.Modules.database), assert(BW.Loader.Modules.ownership)
    tree, effects = assert(BW.Loader.Modules.skilltree), assert(BW.Loader.Modules.effects)
    channel = BW.Config.Skills.TechniqueMessage
    util.AddNetworkString(channel)
    assert(db:Query(schema))
    local retry = {}
    local function attach(mod, ply)
        if mod.State[ply] or (retry[ply] or 0) > CurTime() then return end
        if not mod:Get(ply) then retry[ply] = CurTime() + 1 end
    end
    for _, ply in ipairs(player.GetAll()) do
        local s = self.State[ply]
        if s and s.revision ~= BW.Config.Skills.Revision then
            -- Re-read the revision receipt on a live update while preserving the current life and cooldowns.
            flush(s)
            self.State[ply] = nil
            local refreshed = self:Get(ply)
            if refreshed then
                refreshed.life, refreshed.cool = s.life, s.cool
                refreshed.dirty, refreshed.repairCredit = s.dirty, s.repairCredit
            end
            s = refreshed
        end
        if s then self:Update(s) else attach(self, ply) end
    end
    self:Hook("StartCommand", attach)
    self:Hook("PlayerSpawn", function(mod, ply)
        local s = mod.State[ply]
        if not s then return end
        s.life = { spawned = CurTime() }
        mod:Sync(s, true)
    end)
    self:Hook("PlayerDisconnected", function(mod, ply)
        if mod.State[ply] then flush(mod.State[ply]) end
        mod.State[ply], retry[ply] = nil, nil
    end)
    self:Timer("Save", 10, 0, function(mod)
        for _, s in pairs(mod.State) do flush(s) end
    end)
end

--- Persists pending deadlines before the database closes. Server only. Returns nothing.
function MODULE:Shutdown()
    for _, s in pairs(self.State) do flush(s) end
end
