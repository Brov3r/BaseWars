---@class BWAchievements : BWModule # Server-owned counters, daily assignments and automatic reward settlement.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE
MODULE.Name = "Achievements"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "achievementcatalog", "progression", "notify", "factions", "ownership", "prophealth" }

local db, catalog, defs, sessions, pending, cooldowns
local seconds = 86400

local function clock(now)
    local cfg = catalog.Settings
    local stamp = now + (cfg.Offset - cfg.ResetHour) * 3600
    return math.floor(stamp / seconds), seconds - stamp % seconds
end

-- Older saves contain the draw IDs but no frozen goals. Prefer any existing snapshot over a later edit.
local function bindTask(s, id, now)
    local data = s.data
    local row = data.assigned[id] or catalog.Index[id]
    local pair = row and row.kind == "Daily" and row.active and BW.Config.Achievements.Missions[row.action]
    if not pair then return end
    local today = data.today
    if not data.assigned[id] or not today[pair.First] or not today[pair.Second] then
        data.assigned[id] = data.assigned[id] or table.Copy(row)
        today[pair.First] = today[pair.First] or 0
        today[pair.Second] = today[pair.Second] or 0
        s.dirty, s.saveAt = true, now
    end
    return row.action
end

local function restoreDaily(s, now)
    local data = s.data
    data.assigned, data.today, data.done = data.assigned or {}, data.today or {}, data.done or {}
    if not data.draw or data.day < clock(now) then return end

    local used, missing = {}, {}
    for i, id in ipairs(data.draw) do
        local action = bindTask(s, id, now)
        if action then
            used[action] = true
        elseif not data.done[id] then
            missing[#missing + 1] = i
        end
    end
    -- Retired tasks have no current definition. A paid slot must never grant a second reward.
    if #missing == 0 then return end
    for _, id in ipairs(catalog:Draw(s.ply)) do
        local action = catalog.Index[id].action
        if not used[action] and not data.done[id] then
            data.draw[table.remove(missing, 1)] = id
            bindTask(s, id, now)
            used[action] = true
            if #missing == 0 then break end
        end
    end
end

local function load(ply, now)
    if not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() or not ply:IsFullyAuthenticated()
        or not db:GetPlayerData(ply, "PlayTime") then return end
    local id = ply:SteamID64()
    local s = pending[id]
    if not s then
        local rows = db:Query("SELECT version,data FROM bw_achievement_players WHERE account=?", { id })
        if not rows then return end
        local data = { total = {}, claimed = {}, day = 0, login = 0, streak = 0 }
        if rows[1] then
            local saved = util.JSONToTable(rows[1].data, false, true)
            if not saved or not saved.total or not saved.claimed or not saved.day or not saved.login then
                BW.Log.error("[Achievements]", "Invalid saved profile", id)
                return
            end
            data = saved
        end
        s = { id = id, data = data, version = rows[1] and rows[1].version or 0, changed = {} }
    end
    pending[id], sessions[ply] = nil, s
    s.ply, s.time, s.saveAt, s.full = ply, now, now + 15, true
    restoreDaily(s, now)
    return s
end

-- Compare the revision even for ordinary checkpoints. A stale session must never overwrite a paid claim.
local function write(s)
    local json = util.TableToJSON(s.data)
    if not json then return false, "Cannot encode achievement progress" end
    local rows, err
    if s.version == 0 then
        rows, err = db:Query("INSERT OR IGNORE INTO bw_achievement_players(account,version,data) VALUES(?,1,?)",
            { s.id, json })
    else
        rows, err = db:Query("UPDATE bw_achievement_players SET version=version+1,data=? WHERE account=? AND version=?",
            { json, s.id, s.version })
    end
    if not rows then return false, err end
    if db:QueryValue("SELECT changes()") ~= 1 then return false, "Stale achievement profile" end
    return true
end

local function checkpoint(s)
    if not s.dirty then return true end
    local ok, err = write(s)
    if not ok then
        BW.Log.error("[Achievements]", "Checkpoint failed", s.id, err)
        return false
    end
    s.version, s.dirty = s.version + 1, false
    return true
end

local function progress(counters, key)
    local value = counters[key] or 0
    return key == "minutes" and math.floor(value / 60) or value
end

local function increment(s, key, amount, current)
    if not catalog.Settings.Lifetime then return end
    local data = s.data
    local previous = data.total[key] or 0
    if current then
        -- Rebuying refunded skill points must not beat a personal record.
        if current <= previous then return end
        data.total[key] = current
    else
        data.total[key] = previous + amount
    end
    s.changed[key], s.dirty = true, true
end

local function objective(s, key)
    local counters = s.data.today
    if not counters or not counters[key] or counters[key] >= BW.Config.Achievements.Objectives[key].Max then return end
    counters[key] = counters[key] + 1
    s.changed[key], s.dirty = true, true
end

local function announce(s, row)
    if not catalog.Settings.Notify or not IsValid(s.ply) then return end
    local text = BW.TextFor(s.ply).Achievements
    local name, goal, rewards = defs:Describe(row, false, s.ply)
    local title = name
    if row.kind == "Login" then title = string.Interpolate(text.Bonus, { day = row.target }) end
    if row.kind == "Lifetime" then title = string.Interpolate(text.Award, { name = name, goal = goal }) end
    s.ply:Notify(BW.NotifyType.Success, string.Interpolate(text.Unlocked, { title = title, rewards = rewards }))
end

-- The draft is visible to level-up callbacks only after the database commits. Their counters stay dirty
-- for the next pass, so an XP award never starts a nested transaction or recursively pays another tier.
local function grant(s, awards, draft)
    local credits, shop = {}, BW.Config.Cosmetics
    for _, row in ipairs(awards) do
        if row.money > 0 then credits.Money = (credits.Money or 0) + row.money end
        if row.exp > 0 then credits.Exp = (credits.Exp or 0) + row.exp end
        if row.coins > 0 and shop.Enabled and shop.Shop.Enabled then credits.Coins = (credits.Coins or 0) + row.coins end
    end
    local original = s.data
    s.data, s.busy, s.dirty = draft, true, false
    local ok, err = db:GrantRewards({ [s.id] = credits }, "Achievements " .. awards[1].id, function() return write(s) end)
    s.busy = nil
    if not ok then
        s.data, s.dirty, s.full = original, true, true
        BW.Log.error("[Achievements]", "Reward transaction failed", s.id, err)
        return false
    end
    s.version = s.version + 1
    for _, row in ipairs(awards) do announce(s, row) end
    return true
end

local function settle(s)
    if s.busy or not s.full and not next(s.changed) then return true end
    local data, cfg = s.data, catalog.Settings
    local draft, awards
    local function award(row)
        if not draft then draft, awards = table.Copy(data), {} end
        awards[#awards + 1] = row
        return draft
    end
    local function milestone(key)
        if not cfg.Lifetime then return end
        draft.total[key] = (draft.total[key] or 0) + 1
        s.changed[key] = true
    end
    if cfg.Login and data.login < data.day then
        local restart = cfg.ResetOnMiss and data.login < data.day - 1
        local streak = restart and 1 or data.streak + 1
        local index = (streak - 1) % cfg.Cycle + 1
        local row = catalog.Days[index]
        if row then
            award(row)
            draft.login, draft.streak = data.day, streak
            if index == cfg.Cycle then milestone("cycles") end
        end
    end
    if cfg.Daily and data.draw then
        local complete, earned = #data.draw > 0, false
        for _, id in ipairs(data.draw) do
            local row = data.assigned[id]
            local pair = row and BW.Config.Achievements.Missions[row.action]
            if pair and row.active and not data.done[id] and (data.today[pair.First] or 0) >= row.target
                and (data.today[pair.Second] or 0) >= row.extra then
                award(row).done[id] = true
                earned = true
                local payday = BW.Loader.Modules.payday
                if payday then payday:Activity(s.ply) end
                milestone("tasks")
            elseif not data.done[id] then
                complete = false
            end
        end
        if complete and earned then milestone("sets") end
    end
    if cfg.Lifetime then
        for key in pairs(s.full and catalog.Goals or s.changed) do
            local list = catalog.Goals[key]
            if list then
                local value = progress((draft or data).total, key)
                for _, row in ipairs(list) do
                    if not data.claimed[row.id] and value >= row.target then award(row).claimed[row.id] = true end
                end
            end
        end
    end
    s.full = false
    for key in pairs(s.changed) do s.changed[key] = nil end
    if draft then return grant(s, awards, draft) end
    return true
end

local function elapsed(s, untilTime)
    if untilTime <= s.time then return end
    if catalog.Settings.Lifetime then
        increment(s, "minutes", untilTime - s.time)
    end
    s.time = untilTime
end

local function advance(s, now)
    if s.busy then return true end
    local day, left = clock(now)
    local data, cfg = s.data, catalog.Settings
    if day > data.day then
        -- Settle the outgoing day first, including its share of a minute spanning midnight.
        if data.day > 0 and s.catalog then
            elapsed(s, now + left - seconds)
            if not settle(s) then return false end
            data = s.data
        end
        data.day, data.draw, data.today, data.done, data.assigned = day, nil, {}, {}, {}
        data.models, s.held, s.origin, s.freezeCandidate = nil, nil, nil, nil
        s.full, s.dirty, s.saveAt = true, true, now
    end
    if s.catalog ~= catalog.Version then s.full, s.catalog = true, catalog.Version end
    if cfg.Lifetime and data.visit ~= data.day then
        data.visit = data.day
        increment(s, "visits", 1)
    end
    if cfg.Daily and not data.draw then
        data.draw = catalog:Draw(s.ply)
        for _, id in ipairs(data.draw) do bindTask(s, id, now) end
        s.full, s.dirty, s.saveAt = true, true, now
    end
    elapsed(s, now)
    return true
end

local function active()
    local cfg = catalog and catalog.Settings
    return cfg and BW.Config.Achievements.Enabled and cfg.Enabled and (cfg.Lifetime or cfg.Daily or cfg.Login)
end

-- One server sample per second. Moving against a wall, flying and sitting in a vehicle earn nothing.
local function movement(s)
    local ply = s.ply
    if not IsValid(ply) or not ply:Alive() or not ply:OnGround() or ply:InVehicle()
        or ply:GetMoveType() ~= MOVETYPE_WALK or BW.IsJailed(ply) or BW.IsHidden(ply)
        or ply:GetVelocity():Length2DSqr() < 15 ^ 2 then return end
    local back = ply:KeyDown(IN_BACK)
    local side = ply:KeyDown(IN_MOVELEFT) or ply:KeyDown(IN_MOVERIGHT)
    if not (side or back or ply:KeyDown(IN_FORWARD)) then return end
    if back then objective(s, "back") end
    if side then objective(s, "side") end
    if ply:Crouching() then
        objective(s, "crouch")
    else
        objective(s, ply:KeyDown(IN_SPEED) and "dash" or "walk")
    end
end

local function update(s, now, force, sample)
    if not active() then
        s.time = now
        return checkpoint(s)
    end
    if not advance(s, now) then return false end
    if sample and catalog.Settings.Daily then movement(s) end
    if not settle(s) then return false end
    if force or now >= s.saveAt then
        s.saveAt = now + 15
        return checkpoint(s)
    end
    return true
end

--- Settles the first authenticated command even on visits shorter than one timer interval. Server only. Returns nothing.
---@param ply Player # Human player whose private channel is ready.
function MODULE:Join(ply)
    if not active() then return end
    local now = os.time()
    local s = sessions[ply] or load(ply, now)
    if s then update(s, now) end
end

--- Records only confirmed server actions. Server only. Returns nothing.
---@param ply Player # Authenticated human who performed the action.
---@param key string # Internal counter key from the configured activity tracks.
---@param amount? number # Positive whole units to add. Omit for a single action.
function MODULE:Record(ply, key, amount)
    if not active() or not catalog.Settings.Lifetime or not IsValid(ply) or not BW.Config.Achievements.Tracks[key] then return end
    amount = amount or 1
    if type(amount) ~= "number" or amount <= 0 or amount % 1 ~= 0 then return end
    local now = os.time()
    local s = sessions[ply] or load(ply, now)
    if not s or not advance(s, now) then return end
    increment(s, key, math.min(amount, 1000000000))
end

--- Updates personal bests using only ranks learned while tracking was enabled. Server only. Returns nothing.
---@param ply Player # Authenticated player whose purchase succeeded.
---@param node BWSkillNode # Newly upgraded skill in the current tree.
---@param ranks integer[] # Equipped build ranks after the successful purchase.
---@param nodes BWSkillNode[] # Skill definitions in the same order as the build.
function MODULE:RecordSkill(ply, node, ranks, nodes)
    if not active() or not catalog.Settings.Lifetime or not IsValid(ply) then return end
    local now = os.time()
    local s = sessions[ply] or load(ply, now)
    if not s or not advance(s, now) then return end
    local earned = s.data.learned or {}
    earned[node.ID .. "_" .. ranks[node.Index]] = true
    s.data.learned, s.dirty = earned, true

    -- Older profiles may start with a partial tree. Never backfill those ranks or sum refunded builds.
    local learned, mastered, spent = 0, 0, 0
    for i, current in ipairs(ranks) do
        local skill = nodes[i]
        for rank = 1, current do
            if earned[skill.ID .. "_" .. rank] then
                learned, spent = learned + 1, spent + skill.Costs[rank]
                if rank == #skill.Costs then mastered = mastered + 1 end
            end
        end
    end
    increment(s, "skills", 1, learned)
    increment(s, "points", 1, spent)
    increment(s, "mastered", 1, mastered)
end

--- Builds a private, read-only view with the current effective goals. Server only.
---@param ply Player # Authenticated recipient whose progress may be read.
---@return table? view # Enabled rows, counters, receipts and server reset interval, nil while disabled or unavailable.
function MODULE:View(ply)
    if not active() then return end
    local now, cfg = os.time(), catalog.Settings
    local s = sessions[ply] or load(ply, now)
    if not s or not update(s, now) then return end
    local d, rows = s.data, {}
    local function include(row, value, done)
        if not row or not row.active then return end
        rows[#rows + 1] = { id = row.id, kind = row.kind, action = row.action, title = row.title,
            target = row.target, money = row.money, exp = row.exp, coins = row.coins,
            value = done and row.target or math.min(value, row.target), done = done == true }
    end
    if cfg.Lifetime then
        for _, row in ipairs(catalog.Rows) do
            if row.kind == "Lifetime" then include(row, progress(d.total, row.action), d.claimed[row.id]) end
        end
    end
    if cfg.Daily then
        for _, id in ipairs(d.draw) do
            local row = d.assigned[id]
            local pair = row and BW.Config.Achievements.Missions[row.action]
            if pair and row.active then
                include(row, d.today[pair.First] or 0, d.done[id])
                local item = rows[#rows]
                item.extra = row.extra
                item.other = item.done and row.extra or math.min(d.today[pair.Second] or 0, row.extra)
            end
        end
    end
    local slot = (d.streak - 1) % cfg.Cycle + 1
    if d.login ~= d.day then slot = 0 end
    if cfg.Login then
        for i = 1, cfg.Cycle do include(catalog.Days[i], 0, i <= slot) end
    end
    local _, left = clock(now)
    return { rows = rows, remaining = left, streak = d.streak, slot = slot, cycle = cfg.Cycle, reset = cfg.ResetOnMiss }
end

local function kill(mod, victim, ply, info)
    if not active() or not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() or not IsValid(victim)
        or victim == ply or victim:IsBot() or ply:IsFactionMember(victim) or BW.IsJailed(ply)
        or BW.IsJailed(victim) or BW.IsHidden(ply) or BW.IsHidden(victim) then return end
    local key, now = ply:SteamID64() .. "/" .. victim:SteamID64(), CurTime()
    if (cooldowns[key] or 0) > now then return end
    cooldowns[key] = now + catalog.Settings.KillCooldown
    mod:Record(ply, "kills")
    local attacker, target = sessions[ply], sessions[victim]
    if target then target.killer = ply:SteamID64() end
    if not attacker then return end
    if attacker.killer == victim:SteamID64() then
        attacker.killer = nil
        mod:Record(ply, "revenge")
    end
    if info:IsDamageType(DMG_BULLET) or info:IsDamageType(DMG_BUCKSHOT) then
        mod:Record(ply, "ballistic")
        if target and target.head == ply and target.hit == now then mod:Record(ply, "headshots") end
    end
    if info:IsDamageType(DMG_BLAST) then mod:Record(ply, "explosive") end
    if ply:Alive() and ply:Health() > 0 and ply:Health() * 4 <= ply:GetMaxHealth() then mod:Record(ply, "clutch") end
    if info:IsDamageType(DMG_CLUB) or info:IsDamageType(DMG_SLASH) then mod:Record(ply, "melee") end
    if ply:GetPos():DistToSqr(victim:GetPos()) >= 900 ^ 2 then mod:Record(ply, "range") end
end

local function detach(_, ply)
    local s = sessions[ply]
    if not s then return end
    if not update(s, os.time(), true) then pending[s.id] = s end
    sessions[ply], s.ply = nil, nil
end

local function daily(ply)
    if not active() or not catalog.Settings.Daily or not IsValid(ply) or BW.IsJailed(ply) then return end
    local now = os.time()
    local s = sessions[ply] or load(ply, now)
    if s and advance(s, now) then return s end
end

local function built(mod, ply, _, ent)
    if not IsValid(ent) then return end
    mod:Record(ply, "props")
    local s = daily(ply)
    if not s then return end
    local model = ent:GetModel()
    if not model then return end
    local hp = BW.Loader.Modules.prophealth:Settings(model)
    if hp < 100 then objective(s, "light") end
    if hp >= 150 then objective(s, "heavy") end
    local count = s.data.today.models
    if not count or count >= BW.Config.Achievements.Objectives.models.Max then return end
    s.data.models = s.data.models or {}
    if s.data.models[model] then return end
    s.data.models[model] = true
    objective(s, "models")
end

local function ownProp(ply, ent)
    return IsValid(ent) and ent:GetClass() == "prop_physics"
        and BW.Loader.Modules.ownership:GetObjectOwner(ent) == ply
end

local function placed(_, ply, ent)
    local s = sessions[ply]
    if not s or s.held ~= ent or not s.origin then return end
    local origin = s.origin
    s.held, s.origin = nil, nil
    if not ownProp(ply, ent) or not daily(ply) then return end
    local position = ent:GetPos()
    if position:DistToSqr(origin) >= 48 ^ 2 then objective(s, "move") end
    if position.z - origin.z >= 24 then objective(s, "raise") end
end

--- Starts lightweight event tracking and batches progress writes. Server only. Returns nothing.
function MODULE:Init()
    if not BW.Config.Achievements.Enabled then return end
    db, catalog, defs = BW.Loader.Modules.database, BW.Loader.Modules.achievementcatalog, BW.Loader.Modules.achievementdefs
    self.State.pending, self.State.cooldowns = self.State.pending or {}, self.State.cooldowns or {}
    pending, cooldowns, sessions = self.State.pending, self.State.cooldowns, {}
    assert(db:Query([[CREATE TABLE IF NOT EXISTS bw_achievement_players(
        account TEXT PRIMARY KEY, version INTEGER NOT NULL, data TEXT NOT NULL)]]))
    self:Hook("PlayerSpawnedProp", built)
    self:Hook("OnPhysgunPickup", function(_, ply, ent)
        local s = daily(ply)
        if s and ownProp(ply, ent) then s.held, s.origin, s.freezeCandidate = ent, ent:GetPos(), ent end
    end)
    self:Hook("PhysgunDrop", placed)
    self:Hook("PlayerFrozeObject", function(mod, ply, ent)
        local s = daily(ply)
        -- Shop placement and ghost restoration also call AddFrozenPhysicsObject.
        if not s or s.freezeCandidate ~= ent or not ownProp(ply, ent) then return end
        s.freezeCandidate = nil
        placed(mod, ply, ent)
        objective(s, "freeze")
    end)
    self:Hook("DoPlayerDeath", kill)
    self:Hook("ScalePlayerDamage", function(_, victim, group, info)
        local s = sessions[victim]
        if s then s.head, s.hit = group == HITGROUP_HEAD and info:GetAttacker() or nil, CurTime() end
    end)
    self:Hook("PlayerFootstep", function(mod, ply)
        if not active() or not IsValid(ply) or not ply:Alive() or ply:GetMoveType() ~= MOVETYPE_WALK
            or ply:InVehicle() or BW.IsJailed(ply) or BW.IsHidden(ply) then return end
        mod:Record(ply, "steps")
        if ply:KeyDown(IN_SPEED) and ply:GetVelocity():Length2DSqr() > 100 ^ 2 then mod:Record(ply, "sprint") end
    end)
    self:Hook("OnPlayerHitGround", function(mod, ply, water, floating, speed)
        if water or floating or not IsValid(ply) or not ply:Alive() or BW.IsJailed(ply)
            or ply:InVehicle() or ply:GetMoveType() ~= MOVETYPE_WALK then return end
        if speed >= 150 then mod:Record(ply, "landings") end
        local s = daily(ply)
        if s then objective(s, "jump") end
    end)
    self:Hook("BW.ProfileChanged", function(mod, ply, key, previous, current, source)
        if key == "Level" and source == "Exp" and current > previous and type(ply) ~= "string" then
            mod:Record(ply, "levels", current - previous)
        end
    end)
    self:Hook("BW.ProfileDetaching", detach)
    self:Timer("Advance", 1, 0, function()
        local now = os.time()
        if active() then
            for _, ply in player.Iterator() do
                if not sessions[ply] and not ply:IsBot() then load(ply, now) end
            end
        end
        for _, s in pairs(sessions) do update(s, now, false, true) end
        for key, expiry in pairs(cooldowns) do
            if expiry <= CurTime() then cooldowns[key] = nil end
        end
    end)
end

--- Saves the final partial minute on map shutdown or reload. Server only. Returns nothing.
function MODULE:Shutdown()
    if not sessions then return end
    for ply in pairs(sessions) do detach(self, ply) end
end
