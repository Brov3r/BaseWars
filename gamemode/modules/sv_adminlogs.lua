---@class BWAdminLogs : BWModule # Server audit records and log categories.
local MODULE = MODULE
MODULE.Name = "Administration Audit"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "admin" }

local db, admin, settings, t, pending, hits
local counts = {}
local dropped = 0
local pageSize = 25
local insert = "INSERT INTO bw_admin_log(created,category,actor,target,detail) VALUES(?,?,?,?,?)"
local order = { newest = "id DESC", oldest = "id ASC", actor = "actor COLLATE NOCASE,id DESC", category = "category,id DESC" }

local function compact(value, limit)
    local s = tostring(value):gsub("%c", " ")
    if #s > limit then s = utf8.force(s:sub(1, limit - 3)) end
    return s
end

local function identity(ent)
    if ent == admin.Console then return t.ConsoleName end
    if type(ent) == "string" then return compact(ent, 110) end
    if not IsValid(ent) then return "" end
    if not ent:IsPlayer() then return ent:IsWorld() and t.World or ent:GetClass() end
    local id = not ent:IsBot() and ent:SteamID64() or "#" .. ent:UserID()
    return compact(ent:Nick(), 80) .. " [" .. id .. "]"
end

local function prune()
    table.Empty(counts)
    local cutoff = os.time() - math.min(7, settings.RetentionDays) * 86400
    db:Query([[DELETE FROM bw_admin_log WHERE id IN (SELECT id FROM bw_admin_log
        WHERE created < ? ORDER BY created LIMIT 2000)]], { cutoff })
    db:Query([[DELETE FROM bw_admin_log WHERE id IN (SELECT id FROM bw_admin_log
        WHERE id <= (SELECT MAX(id) FROM bw_admin_log) - ? LIMIT 2000)]], { settings.MaxRows })
end

local function flush()
    if not pending or #pending == 0 then return end
    local ok, err = db:Transaction(function(store)
        for _, row in ipairs(pending) do
            if row.hits then
                row[5] = string.Interpolate(t.Events.Damage, {
                    weapon = row.weapon, damage = math.Round(row.damage, 1), hits = row.hits
                })
            end
            if not store:Query(insert, row) then return false end
        end
    end)
    if not ok then
        BW.Log.error("[Admin Logs]", err, "queued", #pending, "oldest age (s)", os.time() - pending[1][1],
            "dropped", dropped)
        return
    end
    table.Empty(counts)
    if dropped > 0 then
        BW.Log.warn("[Admin Logs]", "Write queue recovered. Dropped records:", dropped)
        dropped = 0
    end
    pending, hits = {}, {}
end

--- Adds a separately permissioned category. Server only.
---@param id string # Unique stable lowercase key stored with each entry.
---@param label string # Localized title from BW.Config.Text.
---@param role string # First role granted read access by default.
---@return function remove # Unregisters the category without deleting history.
function MODULE:RegisterCategory(id, label, role)
    assert(id:match("^[a-z][a-z0-9_]*$") and not self.Categories[id], "Invalid log category")
    local revoke = admin:RegisterPermission("logs." .. id, string.Interpolate(t.LogPermission, { category = label }), role)
    self.Categories[id] = label
    self.Revoke[id] = revoke
    return function()
        if self.Revoke[id] ~= revoke then return end
        revoke()
        self.Categories[id], self.Revoke[id] = nil, nil
    end
end

--- Buffers one bounded audit row. Server only.
---@param category string # Registered log category.
---@param actor Player|string|table # Initiator, stable account ID or the server console identity.
---@param target? Player|string # Affected player or account ID, omitted for global events.
---@param detail? string # Single event summary, omitted for an empty detail.
---@return table? entry # Queued row, nil for disabled categories or a full retry buffer.
function MODULE:Record(category, actor, target, detail)
    if not pending or not self.Categories[category] then return end
    if #pending == settings.BatchSize then flush() end
    if #pending >= settings.BatchSize * 2 then
        dropped = dropped + 1
        if dropped == 1 then
            BW.Log.warn("[Admin Logs]", "Write queue full. Dropping new records until storage recovers.")
        end
        return
    end
    local row = { os.time(), category, identity(actor), identity(target), compact(detail or "", 512) }
    pending[#pending + 1] = row
    return row
end

--- Lists only categories readable by the requester. Server only.
---@param ply Player # Authenticated requesting player.
---@return table categories # Allowed category IDs mapped to titles, empty for an unprivileged user.
function MODULE:Visible(ply)
    local result, labels = {}, BW.TextFor(ply).Admin.Categories
    for id, label in pairs(self.Categories) do
        if admin:Can(ply, "logs." .. id) then result[id] = labels[id] or label end
    end
    return result
end

--- Queries one page after applying category permissions and bounded search on the server. Server only.
---@param ply Player # Authenticated reader.
---@param args table # Category, search, sort key, page and lookback in hours or seconds with an s suffix.
---@return table? page # Rows, confirmed page, page count, matching row count and next-page flag. Nil on rejection or failure.
function MODULE:Page(ply, args)
    local category, search, sort = args[1], args[2], order[args[3]]
    local page, hours = tonumber(args[4]), tonumber(args[5])
    local seconds = hours and hours * 3600 or tonumber(tostring(args[5]):match("^(%d+)s$") or "")
    if not sort or #search > 64 or not page or page % 1 ~= 0 or page < 1 or page > 10000
        or hours and hours % 1 ~= 0 or not seconds or seconds < 1 or seconds > 604800 then return end
    local params, placeholders = {}, {}
    for id in pairs(self:Visible(ply)) do
        if category == "" or id == category then
            params[#params + 1], placeholders[#placeholders + 1] = id, "?"
        end
    end
    if #params == 0 then return end
    -- Permission sets are unordered and can change between pages, even in an open menu.
    table.sort(params)
    local scope = table.concat(params, ",")
    -- Both queries must count exactly the same visible categories, time range and search results.
    local filter = " WHERE category IN (" .. table.concat(placeholders, ",") .. ") AND created>=?"
    local cutoff = os.time() - math.min(seconds, settings.RetentionDays * 86400)
    params[#params + 1] = cutoff
    -- Match a subject by account, never by an ID another player pasted into chat.
    local bot = search:match("^bot:(%d+)$")
    if bot or #search == 17 and search:match("^%d+$") then
        local suffix = "%[" .. (bot and "#" .. bot or search) .. "]"
        filter = filter .. " AND (actor=? OR target=? OR actor LIKE ? OR target LIKE ?)"
        params[#params + 1], params[#params + 2] = search, search
        params[#params + 1], params[#params + 2] = suffix, suffix
    elseif search ~= "" then
        filter = filter .. " AND instr(lower(actor || ' ' || target || ' ' || detail),lower(?))>0"
        params[#params + 1] = search
    end
    -- Keep only the last count per reader. A sliding cutoff is exact until the first
    -- matching row expires. A wider window, a write or retention requires a recount.
    local cached = counts[ply]
    if not cached or cached.scope ~= scope or cached.search ~= search or cutoff < cached.cutoff
        or (cached.total > 0 and cutoff > cached.oldest) then
        -- For broad views, visit the time window once instead of looking up rows by
        -- category across the entire history. Keep the page query free to use its sort index.
        local broad = #placeholders > 1 and #placeholders * 2 >= table.Count(self.Categories)
        local index = broad and " INDEXED BY bw_admin_log_time" or ""
        local result = db:Query("SELECT COUNT(*) AS total, MIN(created) AS oldest FROM bw_admin_log"
            .. index .. filter, params)
        if not result or not result[1] then return end
        cached = result[1]
        cached.scope, cached.search, cached.cutoff = scope, search, cutoff
        counts[ply] = cached
    end
    local total = cached.total
    if total == 0 then return { rows = {}, page = 0, pages = 0, total = 0, more = false } end

    -- Retention may have removed the last page since the previous request.
    local pages = math.ceil(total / pageSize)
    page = math.min(page, pages)
    params[#params + 1] = pageSize
    params[#params + 1] = (page - 1) * pageSize
    local rows = db:Query("SELECT * FROM bw_admin_log" .. filter .. " ORDER BY " .. sort .. " LIMIT ? OFFSET ?", params)
    if not rows then return end
    return { rows = rows, page = page, pages = pages, total = total, more = page < pages }
end

local function weapon(attacker, inflictor)
    if IsValid(attacker) and attacker:IsPlayer() and attacker == inflictor then inflictor = attacker:GetActiveWeapon() end
    return IsValid(inflictor) and inflictor:GetClass() or t.World
end

local function damage(mod, victim, info, taken)
    if not taken or not IsValid(victim) or not victim:IsPlayer() or info:GetDamage() <= 0 then return end
    local actor = info:GetAttacker()
    local class = weapon(actor, info:GetInflictor())
    local id = (IsValid(actor) and actor:EntIndex() or -1) .. "/" .. victim:UserID() .. "/" .. class
    local row = hits[id]
    if not row then
        row = mod:Record("damage", actor, victim)
        if not row then return end
        row.damage, row.hits, row.weapon = 0, 0, class
        hits[id] = row
    end
    row.hits, row.damage = row.hits + 1, row.damage + info:GetDamage()
end

--- Enables bounded storage and records only confirmed gameplay events. Server only. Returns nothing.
function MODULE:Init()
    self.Categories, self.Revoke = {}, {}
    if not BW.Config.Admin.Enabled then return end
    db, admin, settings, t = BW.Loader.Modules.database, BW.Loader.Modules.admin, BW.Config.Admin.Logs, BW.Config.Text.Admin
    assert(settings.RetentionDays > 0 and settings.BatchSize > 0 and settings.FlushSeconds > 0 and settings.MaxRows > 0)
    assert(db:Query([[CREATE TABLE IF NOT EXISTS bw_admin_log(id INTEGER PRIMARY KEY, created INTEGER NOT NULL,
        category TEXT NOT NULL, actor TEXT, target TEXT, detail TEXT)]]))
    assert(db:Query("CREATE INDEX IF NOT EXISTS bw_admin_log_time ON bw_admin_log(created)"))
    assert(db:Query("CREATE INDEX IF NOT EXISTS bw_admin_log_type ON bw_admin_log(category,id)"))
    pending, hits = {}, {}
    for id, enabled in pairs(settings.Categories) do
        if enabled then
            local sensitive = id == "admin" or id == "money"
            self:RegisterCategory(id, t.Categories[id], sensitive and "admin" or "moderator")
        end
    end
    prune()
    self:Timer("Write", settings.FlushSeconds, 0, flush)
    self:Timer("Retention", 15, 0, prune)
    self:Hook("ShutDown", flush)
    self:Hook("PlayerInitialSpawn", function(mod, ply) mod:Record("connections", ply, nil, t.Events.Join) end)
    self:Hook("PlayerDisconnected", function(mod, ply)
        counts[ply] = nil
        mod:Record("connections", ply, nil, t.Events.Leave)
    end)
    self:Hook("PlayerDeath", function(mod, victim, inflictor, attacker)
        mod:Record("kills", attacker, victim, weapon(attacker, inflictor))
    end)
    if self.Categories.damage then self:Hook("PostEntityTakeDamage", damage) end
    if self.Categories.props then
        self:Hook("PlayerSpawnedProp", function(mod, ply, _, ent)
            if not IsValid(ent) or ent:CreatedByMap() then return end
            mod:Record("props", ply, nil, string.Interpolate(t.Events.Prop, {
                model = ent:GetModel(), position = tostring(ent:GetPos())
            }))
        end)
    end
    if self.Categories.money then
        local big = BW.Loader.Modules.bigint
        self:Hook("BW.ProfileChanged", function(mod, playerOrID, field, before, after)
            if field == "Money" then
                mod:Record("money", playerOrID, nil, string.Interpolate(t.Events.Balance, {
                    before = big.Decimal(before), after = big.Decimal(after)
                }))
            end
        end)
    end
end

--- Flushes the last batch and releases category permissions. Server only. Returns nothing.
function MODULE:Shutdown()
    flush()
    if pending and #pending > 0 then
        BW.Log.warn("[Admin Logs]", "Stopping with unsaved records:", #pending, "already dropped:", dropped)
    end
    table.Empty(counts)
    dropped = 0
    pending, hits = nil, nil
    for _, revoke in pairs(self.Revoke) do revoke() end
end
