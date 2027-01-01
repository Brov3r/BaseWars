---@class BWDatabase : BWModule # Server owner of player profiles, SQLite transactions and their audit records.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Database"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "bigint" }

local log, tag = BW.Log, "[Database]"
local config, big, meta, profiles
local profileTable, keyColumn, statements
local fields, installed, sessions, waiting, outgoing = {}, {}, {}, {}, {}
local snapshots, layout, width
local types = { INTEGER = "INTEGER", REAL = "REAL", TEXT = "TEXT", BOOLEAN = "INTEGER", BigInt = "TEXT" }
local inTransaction, transactionError

-- Only validated identifiers and escaped schema defaults are embedded in SQL.
-- Runtime values stay separate from the statement, including very large decimal strings.
local function query(statement, ...)
    local start = SysTime()
    local rows = sql.QueryTyped(statement, ...)
    local elapsed = (SysTime() - start) * 1000
    local err = rows == false and sql.LastError() or nil
    if elapsed >= config.SlowQueryThreshold then
        log.warn(tag, string.format("Slow %s query (%.3f ms)", statement:match("^%s*(%a+)") or "SQL", elapsed))
    end
    if rows == false then
        if inTransaction then transactionError = err end
        log.error(tag, err)
        return nil, err
    end
    return rows
end

--- Runs one parameterized SQLite statement synchronously. Server only.
---@param statement string # Trusted SQL with one question mark per bound value.
---@param params? table # Ordered parameter values. Omit for a statement without placeholders.
---@param callback? function # Optional synchronous callback receiving rows and an error string or nil.
---@return table? rows # Typed rows, an empty table for no results or nil on failure.
---@return string? err # SQLite error message on failure, otherwise nil.
function MODULE:Query(statement, params, callback)
    local rows, err = query(statement, unpack(params or {}))
    if callback then callback(rows, err) end
    return rows, err
end

--- Reads a single-column scalar result. Server only.
---@param statement string # Trusted SQL that selects exactly one column.
---@param params? table # Ordered parameter values. Omit for a statement without placeholders.
---@return any value # First selected value or nil for an empty result, SQL NULL or failure.
---@return string? err # SQLite error message on failure, otherwise nil.
function MODULE:QueryValue(statement, params)
    local rows, err = self:Query(statement, params)
    if not rows or not rows[1] then return nil, err end
    local _, value = next(rows[1])
    return value
end

--- Commits a group of synchronous SQL operations together. Server only.
---@param callback function # Receives this module. Returning false, raising or failing a query aborts the transaction.
---@return boolean committed # True only after SQLite acknowledges COMMIT.
---@return string? err # Reason for failure or nil after a successful commit.
function MODULE:Transaction(callback)
    if inTransaction then return false, "Nested transaction" end
    local begun, err = query("BEGIN IMMEDIATE")
    if not begun then return false, err end
    inTransaction, transactionError = true, nil
    local ok, result, reason = pcall(callback, self)
    if not ok then
        err = tostring(result)
        if not transactionError then log.error(tag, err) end
    elseif result == false or transactionError then
        err = transactionError or reason or "Transaction cancelled"
    end
    inTransaction, transactionError = false, nil
    if not err then
        local committed
        committed, err = query("COMMIT")
        if committed then return true end
    end
    query("ROLLBACK")
    return false, err
end

local function normalize(field, value)
    local kind = field.Type
    if kind == "BigInt" then
        local n = big.Normalize(value)
        if field.Sync and type(n) == "string" and #n > config.Sync.MaxValueBytes then return nil end
        return n
    elseif kind == "BOOLEAN" then
        if type(value) == "boolean" then return value end
    elseif kind == "TEXT" then
        if type(value) == "string" and not value:find("%z") and (not field.Sync or #value <= config.Sync.MaxValueBytes) then
            return value
        end
    elseif type(value) == "number" and value == value and math.abs(value) < math.huge then
        if kind == "REAL" or (value % 1 == 0 and math.abs(value) <= 9007199254740991) then return value end
    end
end

local function compare(field, a, b)
    if field.Type == "BigInt" then return big.Compare(a, b) end
    if a == b then return 0 end
    return a < b and -1 or 1
end

local function allowed(field, value)
    if value == nil then return false end
    return (field.Min == nil or compare(field, value, field.Min) >= 0)
        and (field.Max == nil or compare(field, value, field.Max) <= 0)
end

local function encode(field, value)
    if field.Type == "BOOLEAN" then return value and "1" or "0" end
    if field.Type == "REAL" then return string.format("%.17g", value) end
    if field.Type == "TEXT" then return value end
    return big.Decimal(value)
end

local function bind(field, value)
    if field.Type == "BigInt" then return big.Decimal(value) end
    return value
end

local function defineFields()
    local names = { [config.Tables.Profile.Key.Column:lower()] = true }
    local methodNames = {}
    local methods = {
        Get = true, Set = true, Reset = true, Toggle = true,
        Add = true, Remove = true, Has = true, Transfer = true
    }
    for key, spec in pairs(config.Tables.Profile.Fields) do
        assert(key:match("^[A-Za-z][A-Za-z0-9_]*$") and #key <= 64 and not names[key:lower()], "Invalid field " .. key)
        names[key:lower()] = true
        assert(types[spec.Type], "Unknown type for " .. key)
        assert(not spec.Sync or spec.Sync == "private" or spec.Sync == "public", "Invalid Sync for " .. key)
        assert(not spec.History or spec.History == "full" or spec.History == "aggregated", "Invalid History for " .. key)
        local field = {
            key = key, column = '"' .. key:lower() .. '"', Type = spec.Type,
            Sync = spec.Sync, History = spec.History, methods = {}
        }
        local numeric = spec.Type ~= "BOOLEAN" and spec.Type ~= "TEXT"
        for _, bound in ipairs({ "Min", "Max" }) do
            if spec[bound] ~= nil then
                assert(numeric, "Numeric bounds required for " .. key)
                field[bound] = assert(normalize(field, spec[bound]), "Invalid " .. bound .. " for " .. key)
            end
        end
        field.Default = normalize(field, spec.Default)
        assert(allowed(field, field.Default), "Invalid default for " .. key)
        if spec.Timestamp ~= nil then
            assert(spec.Timestamp == "first" or spec.Timestamp == "last", "Invalid Timestamp for " .. key)
            assert(spec.Type == "INTEGER" and field.Default == 0, "Timestamp requires an INTEGER default of zero for " .. key)
            field.Timestamp = spec.Timestamp
        end
        local suffix = spec.MethodSuffix or key
        assert(type(suffix) == "string" and suffix:match("^[A-Za-z][A-Za-z0-9_]*$"), "Invalid MethodSuffix for " .. key)
        for _, method in ipairs(spec.Methods or config.DefaultMethods) do
            assert(methods[method] and not field.methods[method], "Invalid or duplicate method on " .. key)
            if method == "Has" or method == "Add" or method == "Remove" then
                assert(numeric, method .. " requires a numeric field")
            elseif method == "Transfer" then
                assert(spec.Type == "INTEGER" or spec.Type == "BigInt", "Transfer requires an exact integer field")
            elseif method == "Toggle" then
                assert(spec.Type == "BOOLEAN", "Toggle requires a boolean field")
            end
            local name = method .. suffix
            assert(meta[name] == nil and not methodNames[name], "Player method already exists: " .. name)
            methodNames[name] = true
            field.methods[method] = name
        end
        fields[key] = field
    end
end

local function columns(tableName)
    local result = {}
    for _, column in ipairs(assert(query("PRAGMA table_info(" .. tableName .. ")"))) do
        result[column.name:lower()] = column
    end
    return result
end

local function identifier(name)
    assert(type(name) == "string" and name:match("^[A-Za-z_][A-Za-z0-9_]*$"), "Invalid SQL identifier")
    return '"' .. name:lower() .. '"'
end

local function prepareSchema()
    local profile, history = config.Tables.Profile, config.Tables.History
    profileTable, keyColumn = identifier(profile.Name), identifier(profile.Key.Column)
    assert(profile.Name:lower() ~= history.Name:lower(), "Profile and history tables must be distinct")
    assert(type(meta[profile.Key.Method]) == "function", "Missing profile key method")
    local h = { Journal = identifier(history.Name) }
    for role, name in pairs(history.Columns) do h[role] = identifier(name) end
    local function expand(template)
        return (template:gsub("{(%a+)}", function(role)
            return assert(h[role], "Missing audit column " .. role)
        end))
    end

    statements = {
        createHistory = expand([[CREATE TABLE IF NOT EXISTS {Journal} (
            {ID} INTEGER PRIMARY KEY, {Operation} INTEGER, {Owner} TEXT NOT NULL, {Field} TEXT NOT NULL,
            {Before} TEXT NOT NULL, {After} TEXT NOT NULL, {Reason} TEXT NOT NULL, {Actor} TEXT,
            {Time} INTEGER NOT NULL, {Count} INTEGER NOT NULL
        )]]),
        append = expand([[INSERT INTO {Journal}
            ({Owner}, {Field}, {Before}, {After}, {Reason}, {Actor}, {Time}, {Count}, {Operation})
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)]]),
        nextOperation = expand("SELECT COALESCE(MAX({ID}), 0) + 1 FROM {Journal}"),
        prune = expand([[DELETE FROM {Journal} WHERE {ID} IN (
            SELECT {ID} FROM {Journal} WHERE {Time} < ? ORDER BY {Time} LIMIT ?
        )]]),
        byOwner = "CREATE INDEX IF NOT EXISTS " .. identifier(history.Name .. "_player") ..
            expand(" ON {Journal}({Owner}, {Time})"),
        byTime = "CREATE INDEX IF NOT EXISTS " .. identifier(history.Name .. "_time") ..
            expand(" ON {Journal}({Time})"),
        select = "SELECT * FROM " .. profileTable .. " WHERE " .. keyColumn .. " = ?"
    }
end

-- Additive migrations only. SQLite rolls back the entire schema change on a conflict.
local function migrate()
    assert(query("CREATE TABLE IF NOT EXISTS " .. profileTable .. " (" .. keyColumn .. " TEXT PRIMARY KEY NOT NULL)"))
    local existing = columns(profileTable)
    local keyName = config.Tables.Profile.Key.Column:lower()
    local id = existing[keyName]
    assert(id and id.pk == 1 and id.type:upper() == "TEXT", "Incompatible profile key " .. keyName)
    for name, column in pairs(existing) do
        assert(name == keyName or column.pk == 0, "Incompatible composite profile key")
    end
    for key, field in pairs(fields) do
        local column = existing[key:lower()]
        local kind = types[field.Type]
        if column then
            assert(column.type:upper() == kind, "Incompatible column " .. key)
        else
            local literal = encode(field, field.Default)
            if kind == "TEXT" then literal = sql.SQLStr(literal) end
            assert(query("ALTER TABLE " .. profileTable .. " ADD COLUMN " .. field.column .. " " ..
                kind .. " NOT NULL DEFAULT " .. literal))
        end
    end

    assert(query(statements.createHistory))
    local history = config.Tables.History
    local layout = columns(identifier(history.Name))
    for role, name in pairs(history.Columns) do
        local column = layout[name:lower()]
        local numeric = role == "ID" or role == "Operation" or role == "Time" or role == "Count"
        assert(column and column.type:upper() == (numeric and "INTEGER" or "TEXT"), "Incompatible audit column " .. name)
        assert(column.pk == (role == "ID" and 1 or 0), "Incompatible audit key " .. name)
    end
    assert(query(statements.byOwner))
    assert(query(statements.byTime))
end

local function validID(id)
    local key = config.Tables.Profile.Key
    return type(id) == "string" and #id == key.Length and id:match(key.Pattern) ~= nil
end

local function identity(ply)
    return ply[config.Tables.Profile.Key.Method](ply)
end

local function loadProfile(id, joinedAt, bot)
    if profiles[id] then return profiles[id] end
    local record
    if not bot then
        local rows, err = query(statements.select, id)
        if not rows then return nil, err end
        record = rows[1]
        if not record and not joinedAt then return nil, "Unknown player" end
    end

    local profile = { id = id, values = {}, dirty = {}, history = {}, bot = bot }
    for key, field in pairs(fields) do
        local value = field.Default
        if record then
            value = record[key:lower()]
            if field.Type == "BOOLEAN" and (value == 0 or value == 1) then value = value == 1 end
            value = normalize(field, value)
            if not allowed(field, value) then return nil, "Invalid stored " .. key .. " for " .. id end
        elseif field.Timestamp then
            -- Save both timestamps in the initial INSERT without a second write.
            value = joinedAt
        end
        profile.values[key] = value
    end
    if not record and not bot then
        -- Explicit defaults use today's configuration even when a column was added long ago.
        local names, marks, params = { keyColumn }, { "?" }, { id }
        for key, field in pairs(fields) do
            names[#names + 1] = field.column
            marks[#marks + 1] = "?"
            params[#params + 1] = bind(field, profile.values[key])
        end
        local ok, err = query("INSERT INTO " .. profileTable .. " (" .. table.concat(names, ",") ..
            ") VALUES (" .. table.concat(marks, ",") .. ")", unpack(params))
        if not ok then return nil, err end
    end
    return profile
end

local function resolve(target)
    if type(target) == "string" then
        if not validID(target) then return nil, "Expected a profile ID string" end
        return loadProfile(target, nil, false)
    end
    if not IsValid(target) or not sessions[target] then return nil, "Player data unavailable" end
    return sessions[target]
end

-- Unready clients will receive all current values on their first real command.
local function recipients()
    local list = {}
    for ply, profile in pairs(sessions) do
        if not profile.bot and not snapshots[ply] and IsValid(ply) then list[#list + 1] = ply end
    end
    return list
end

local function sendBatch(batch)
    if not batch.bytes then return end
    net.WriteUInt(0, width)
    net.Send(batch.to)
    batch.bytes, batch.profile = nil, nil
end

-- Only one batch may be open at a time. Reserve the closing index before writing a value.
local function append(batch, profile, field)
    local ply = profile.ply
    if not field.Sync or not IsValid(ply) then return end
    if field.Sync == "private" and (profile.bot or batch.to ~= ply) then return end
    local raw = encode(field, profile.values[field.key])
    local size = width / 8 + #raw + 1
    local header = 2 + width / 8
    if batch.bytes and batch.bytes + size + (batch.profile == profile and 0 or header) > 65500 then
        sendBatch(batch)
    end
    if not batch.bytes then
        net.Start(config.Sync.Message)
        net.WriteUInt(layout, 32)
        batch.bytes = 4
    end
    if batch.profile ~= profile then
        if batch.profile then net.WriteUInt(0, width) end
        net.WriteUInt(ply:UserID(), 16)
        batch.bytes, batch.profile = batch.bytes + header, profile
    end
    net.WriteUInt(field.index, width)
    net.WriteString(raw)
    batch.bytes = batch.bytes + size
end

local function publish(profile, field, value)
    profile.values[field.key] = value
    if field.Sync and profile.ply then
        local updates = outgoing[profile] or {}
        outgoing[profile] = updates
        updates[field] = true
    end
end

--- Reports a completed change once all related values are visible. Server only. Returns nothing.
---@param profile table # Updated profile with its connected player or offline identifier.
---@param key string # Field whose value changed.
---@param previous any # Value before the operation.
---@param value any # Accepted value in the profile, including any linked adjustments.
---@param sourceKey string # Field the caller modified, which can differ from a linked field.
local function profileChanged(profile, key, previous, value, sourceKey)
    if previous == value then return end
    hook.Run("BW.ProfileChanged", profile.ply or profile.id, key, previous, value, sourceKey)
end

-- Publish only the latest value when several updates occur in one tick.
local function syncChanges()
    if not next(outgoing) then return end
    local public
    for profile, updates in pairs(outgoing) do
        for field in pairs(updates) do
            if field.Sync == "public" then
                public = public or { to = recipients() }
                if #public.to > 0 then append(public, profile, field) end
            end
        end
    end
    if public then sendBatch(public) end
    for profile, updates in pairs(outgoing) do
        local ply = profile.ply
        if not profile.bot and IsValid(ply) and not snapshots[ply] then
            local private
            for field in pairs(updates) do
                if field.Sync == "private" then
                    private = private or { to = ply }
                    append(private, profile, field)
                end
            end
            if private then sendBatch(private) end
        end
        outgoing[profile] = nil
    end
end

local function audit(profile, field, value, reason, actor, aggregate)
    if not field.History or profile.bot then return end
    local history = profile.history
    local last = history[#history]
    if aggregate and field.History == "aggregated" and last and last.aggregate
        and last.key == field.key and last.reason == reason and last.actor == actor then
        last.value, last.count, last.time = value, last.count + 1, os.time()
        return
    end
    history[#history + 1] = {
        key = field.key, old = profile.values[field.key], value = value, reason = reason,
        actor = actor, count = 1, time = os.time(), aggregate = aggregate
    }
end

local function persist(profile, operation)
    local keys, params = {}, {}
    for key in pairs(profile.dirty) do
        local field = assert(fields[key], "Unsaved field no longer configured: " .. key)
        keys[#keys + 1] = field.column .. " = ?"
        params[#params + 1] = bind(field, profile.values[key])
    end
    params[#params + 1] = profile.id
    assert(query("UPDATE " .. profileTable .. " SET " .. table.concat(keys, ",") ..
        " WHERE " .. keyColumn .. " = ?", unpack(params)))
    assert(MODULE:QueryValue("SELECT changes()") == 1, "Missing player row " .. profile.id)

    for i, item in ipairs(profile.history) do
        local field = fields[item.key]
        local group = i == #profile.history and operation or nil
        assert(query(statements.append, profile.id, item.key, encode(field, item.old), encode(field, item.value),
            item.reason, item.actor, item.time, item.count, group))
    end
end

-- Only clear dirty flags after both the profile and its history have committed.
local function flush(batch, transfer, claim)
    if #batch == 0 then return true end
    local ok, err = MODULE:Transaction(function()
        if claim then
            local accepted, failure = claim(MODULE)
            if not accepted then return false, failure end
        end
        local operation
        if transfer then
            operation = assert(MODULE:QueryValue(statements.nextOperation))
        end
        for _, profile in ipairs(batch) do persist(profile, operation) end
    end)
    if not ok then return false, err end
    for _, profile in ipairs(batch) do
        profile.dirty, profile.history, profile.blocked = {}, {}, nil
        if not profile.ply then profiles[profile.id] = nil end
    end
    return true
end

--- Flushes a loaded profile, preserving pending changes on error. Server only.
---@param target Player|string # Connected player or profile ID string with a cached profile.
---@return boolean saved # True for a clean profile or a successful commit.
---@return string? err # Failure reason or nil when no retry is needed.
function MODULE:Save(target)
    local profile = profiles[target] or sessions[target]
    if not profile then return false, "Profile is not loaded" end
    if not next(profile.dirty) then return true end
    local ok, err = flush({ profile })
    if not ok then profile.blocked = true end
    return ok, err
end

--- Writes pending profiles in one transaction. Server only.
---@return boolean saved # True after committing every changed profile or when nothing changed.
---@return string? err # Database error or nil after success.
function MODULE:SaveAll()
    local batch = {}
    for _, profile in pairs(profiles) do
        if next(profile.dirty) then batch[#batch + 1] = profile end
    end
    local ok, err = flush(batch)
    if not ok then
        for _, profile in ipairs(batch) do profile.blocked = true end
    end
    return ok, err
end

local function canAfford(field, current, amount)
    local n = normalize(field, amount)
    return n ~= nil and compare(field, n, 0) >= 0 and compare(field, current, n) >= 0
end

local function calculate(field, current, method, value)
    if method == "Reset" then return field.Default end
    if method == "Toggle" then return not current end
    local n = normalize(field, value)
    if n == nil then return nil, "Invalid " .. field.Type end
    if method ~= "Set" then
        if compare(field, n, 0) < 0 then return nil, "Negative amount" end
        local subtract = method == "Remove"
        if field.Type == "BigInt" then
            n = big.Add(current, n, subtract)
        else
            n = subtract and current - n or current + n
        end
        n = normalize(field, n)
    end
    if not allowed(field, n) then return nil, "Outside configured bounds" end
    return n
end

-- Stage critical changes separately so a failed COMMIT cannot leak into the live cache.
local function stage(profile, field, value, reason, actor)
    local draft = {
        id = profile.id, ply = profile.ply, dirty = {}, history = {},
        values = setmetatable({}, { __index = profile.values })
    }
    for key in pairs(profile.dirty) do draft.dirty[key] = true end
    for i, item in ipairs(profile.history) do draft.history[i] = item end
    audit(draft, field, value, reason, actor, false)
    draft.dirty[field.key] = true
    draft.values[field.key] = value
    return draft
end

local function accept(profile, field, value)
    profile.dirty, profile.history = {}, {}
    publish(profile, field, value)
end

-- A linked change must pass every field's constraints before any value becomes
-- visible. Commit it as one snapshot so a failed save cannot split the change.
local function commitLinked(profile, key, changes, reason, actor, claim)
    if type(changes) ~= "table" or changes[key] == nil then return false, "Invalid profile change set" end
    for name, input in pairs(changes) do
        local field = fields[name]
        if not field or (name ~= key and not field.methods.Set) then return false, "Unavailable linked field" end
        local value = normalize(field, input)
        if not allowed(field, value) then return false, "Invalid linked value for " .. name end
        changes[name] = value
    end

    if not profile.bot then
        local draft = stage(profile, fields[key], changes[key], reason, actor)
        for name, value in pairs(changes) do
            if name ~= key then
                audit(draft, fields[name], value, reason, actor, false)
                draft.dirty[name], draft.values[name] = true, value
            end
        end
        local ok, err = flush({ draft }, nil, claim)
        if not ok then return false, err end
        profile.dirty, profile.history = {}, {}
    end
    -- Listeners must see the complete update regardless of the order of the fields.
    local previous = {}
    for name, value in pairs(changes) do
        previous[name] = profile.values[name]
        publish(profile, fields[name], value)
    end
    for name, value in pairs(changes) do
        profileChanged(profile, name, previous[name], value, key)
    end
    return true
end

local function change(target, key, method, input, reason, actor, claim)
    if inTransaction then return false, "Cannot change cached profiles in a raw SQL transaction" end
    local field = fields[key]
    if not field or not field.methods[method] then return false, "Unavailable field operation" end
    local profile, err = resolve(target)
    if not profile then return false, err end
    if profile.blocked then return false, "Unsaved profile awaiting retry" end

    local current = profile.values[key]
    local value, failure = calculate(field, current, method, input)
    if value == nil then return false, failure end
    if value == current then
        if claim then return false, "Empty transaction" end
        return true
    end
    if reason == nil or reason == "" then reason = field.methods[method] end
    if type(reason) ~= "string" or #reason > config.History.ReasonBytes or reason:find("%z") then return false, "Invalid reason" end
    if actor ~= nil and type(actor) ~= "string" then
        if not IsValid(actor) or not actor:IsPlayer() then return false, "Invalid actor" end
        actor = identity(actor)
    end
    if actor ~= nil and not validID(actor) then return false, "Invalid actor ID" end

    -- Server hook for individual field operations. Return nil for a normal write,
    -- false and a reason to reject it, or a replacement set including the original key.
    local changes, problem = hook.Run("BW.ProfileChanging", profile.ply or profile.id, key, current, value)
    if changes == false then return false, problem or "Profile change rejected" end
    if changes ~= nil then return commitLinked(profile, key, changes, reason, actor, claim) end

    if profile.bot then
        publish(profile, field, value)
    elseif not profile.ply or method == "Remove" or actor or claim then
        local ok, problem = flush({ stage(profile, field, value, reason, actor) }, nil, claim)
        if not ok then return false, problem end
        accept(profile, field, value)
    else
        audit(profile, field, value, reason, actor, method == "Add")
        profile.dirty[key] = true
        publish(profile, field, value)
    end
    profileChanged(profile, key, current, value, key)
    return true
end

--- Commits a money change and its receipt in the same SQLite transaction. Server only.
---@param ply Player # Authenticated player with a persistent profile.
---@param method "Add"|"Remove" # Credit a sale or debit a purchase.
---@param amount number|string # Positive whole units, optionally supplied as exact decimal digits.
---@param reason string # Audit label identifying the transaction.
---@param claim fun(db: BWDatabase): boolean, string? # Write the receipt or return false to cancel the change.
---@return boolean committed # True only after both writes commit.
---@return string? err # Failure reason or nil on success.
function MODULE:CommitMoney(ply, method, amount, reason, claim)
    if not sessions[ply] or sessions[ply].bot or type(claim) ~= "function"
        or (method ~= "Add" and method ~= "Remove") then return false, "Invalid money transaction" end
    return change(ply, "Money", method, amount, reason, method == "Add" and ply or nil, claim)
end

--- Debits cosmetic coins only if the inventory entry commits in the same transaction. Server only.
---@param ply Player # Authenticated buyer with a persistent profile.
---@param price integer # Positive whole coins from the validated catalog.
---@param claim fun(db: BWDatabase): boolean, string? # Insert ownership or reject the purchase before publishing the debit.
---@return boolean committed # False if funds, ownership or storage prevent the purchase.
---@return string? err # Internal failure reason or nil after both writes commit.
function MODULE:CommitCoinPurchase(ply, price, claim)
    if not sessions[ply] or sessions[ply].bot or type(claim) ~= "function"
        or type(price) ~= "number" or price <= 0 or price % 1 ~= 0 then return false, "Invalid coin purchase" end
    return change(ply, "Coins", "Remove", price, "Cosmetic purchase", nil, claim)
end

--- Reads a live value or an existing offline profile. Server only.
---@param target Player|string # Connected player or profile ID string.
---@param key string # Configured field with Get enabled.
---@return any value # Current value, including false, or nil when unavailable.
---@return string? err # Failure reason or nil when the read succeeds.
function MODULE:GetPlayerData(target, key)
    if not fields[key] or not fields[key].methods.Get then return nil, "Unavailable field" end
    local profile, err = resolve(target)
    if not profile then return nil, err end
    return profile.values[key]
end

--- Sets a field for an online or offline player. Server only.
---@param target Player|string # Connected player or profile ID string.
---@param key string # Field with Set enabled.
---@param value any # New value within the configured bounds.
---@param reason? string # Audit label. Defaults to the generated setter name.
---@param actor? Player|string # Optional initiating player or profile ID. Omit for system changes.
---@return boolean accepted # True when the update was accepted or the value already matched.
---@return string? err # Failure reason or nil on success.
function MODULE:SetPlayerData(target, key, value, reason, actor)
    return change(target, key, "Set", value, reason, actor)
end

--- Credits a numeric field for an online or offline player. Server only.
---@param target Player|string # Connected player or profile ID string.
---@param key string # Field with Add enabled.
---@param amount number|string # Nonnegative number or exact decimal BigInt value.
---@param reason? string # Audit label. Defaults to the generated credit method name.
---@param actor? Player|string # Optional initiating player or profile ID. Omit for system changes.
---@return boolean accepted # True when the credit was accepted.
---@return string? err # Failure reason or nil on success.
function MODULE:AddPlayerData(target, key, amount, reason, actor)
    return change(target, key, "Add", amount, reason, actor)
end

-- Keep level-ups in the same draft as the XP credit, including any unsaved gameplay changes.
local function stageRewards(profile, amounts, reason, updates)
    local draft, seen = nil, {}
    for key, amount in pairs(amounts) do
        local field = fields[key]
        if not field or not field.methods.Add then return nil, "Unavailable reward field" end
        local current = profile.values[key]
        local value, err = calculate(field, current, "Add", amount)
        if value == nil or value == current then return nil, err or "Empty reward" end
        local changes, problem = hook.Run("BW.ProfileChanging", profile.ply or profile.id, key, current, value)
        if changes == false then return nil, problem or "Reward rejected" end
        if changes == nil then changes = { [key] = value } end
        if type(changes) ~= "table" or changes[key] == nil then return nil, "Invalid reward change set" end
        for name, input in pairs(changes) do
            local linked = fields[name]
            if seen[name] or not linked or (name ~= key and not linked.methods.Set) then
                return nil, "Conflicting reward fields"
            end
            local result = normalize(linked, input)
            if not allowed(linked, result) then return nil, "Invalid reward value" end
            seen[name] = true
            draft = stage(draft or profile, linked, result, reason)
            updates[#updates + 1] = {
                profile = profile, field = linked, before = profile.values[name], value = result, source = key
            }
        end
    end
    if not draft then return nil, "Missing reward" end
    return draft
end

--- Commits a unique claim and all its credits before publishing any balance or level. Server only.
---@param grants table<string, table<string, number|string>> # Positive credits by profile ID and field name.
---@param reason string # Audit label identifying the source of the rewards.
---@param claim fun(db: BWDatabase): boolean, string? # Reserve the claim in SQLite, returning true only for a new claim.
---@return boolean committed # True after the claim and every recipient's profile are durable.
---@return string? err # Rejection or storage error, absent after a successful commit.
function MODULE:GrantRewards(grants, reason, claim)
    if not next(grants) or type(reason) ~= "string" or #reason > config.History.ReasonBytes then
        return false, "Invalid reward request"
    end
    local updates = {}
    local ok, err = self:Transaction(function(db)
        local claimed, problem = claim(db)
        if not claimed then return false, problem end
        for id, amounts in pairs(grants) do
            if not validID(id) then return false, "Invalid reward profile ID" end
            local profile, failure = resolve(id)
            if not profile or profile.blocked then return false, failure or "Unsaved reward profile" end
            local draft, issue = stageRewards(profile, amounts, reason, updates)
            if not draft then return false, issue end
            persist(draft)
        end
    end)
    if not ok then return false, err end
    for _, item in ipairs(updates) do
        accept(item.profile, item.field, item.value)
    end
    for _, item in ipairs(updates) do
        profileChanged(item.profile, item.field.key, item.before, item.value, item.source)
    end
    return true
end

--- Commits a debit immediately, including any earlier pending changes. Server only.
---@param target Player|string # Connected player or profile ID string.
---@param key string # Field with Remove enabled.
---@param amount number|string # Nonnegative number or exact decimal BigInt value.
---@param reason? string # Audit label. Defaults to the generated debit method name.
---@param actor? Player|string # Optional initiating player or profile ID. Omit for system changes.
---@return boolean accepted # False if the bounds or the transaction prevent the debit.
---@return string? err # Failure reason or nil on success.
function MODULE:RemovePlayerData(target, key, amount, reason, actor)
    return change(target, key, "Remove", amount, reason, actor)
end

--- Transfers units of one enabled field and commits both changes atomically. Server only.
---@param sender Player|string # Sending player or existing profile ID string.
---@param recipient Player|string # Receiving player or existing profile ID string.
---@param key string # Exact integer field with Transfer enabled.
---@param amount number|string # Positive whole amount, including exact BigInt values.
---@param reason? string # Shared audit label. Defaults to the generated transfer method name.
---@return boolean committed # True only after both profiles have been saved.
---@return string? err # Failure reason or nil on success.
function MODULE:TransferPlayerData(sender, recipient, key, amount, reason)
    local field = fields[key]
    if not field or not field.methods.Transfer then return false, "Transfers disabled" end
    local n = normalize(field, amount)
    if not n or compare(field, n, 0) <= 0 then return false, "Invalid transfer amount" end
    if reason == nil or reason == "" then reason = field.methods.Transfer end
    if type(reason) ~= "string" or #reason > config.History.ReasonBytes or reason:find("%z") then return false, "Invalid reason" end
    local from, err = resolve(sender)
    if not from then return false, err end
    local to, failure = resolve(recipient)
    if not to then return false, failure end
    if from.id == to.id or from.bot or to.bot or from.blocked or to.blocked then return false, "Unavailable accounts" end
    if not canAfford(field, from.values[key], n) then return false, "Insufficient units" end

    local left = calculate(field, from.values[key], "Remove", n)
    local right = calculate(field, to.values[key], "Add", n)
    if left == nil or right == nil then return false, "Transfer outside bounds" end
    local ok, problem = flush({
        stage(from, field, left, reason, from.id),
        stage(to, field, right, reason, from.id)
    }, field.History)
    if not ok then return false, problem end
    local beforeFrom, beforeTo = from.values[key], to.values[key]
    accept(from, field, left)
    accept(to, field, right)
    profileChanged(from, key, beforeFrom, left, key)
    profileChanged(to, key, beforeTo, right, key)
    return true
end

local function install(field, method)
    local key = field.key
    local name = field.methods[method]
    if method == "Get" then
        installed[name] = function(ply) return MODULE:GetPlayerData(ply, key) end
    elseif method == "Has" then
        installed[name] = function(ply, amount)
            local profile = sessions[ply]
            return IsValid(ply) and profile ~= nil and canAfford(field, profile.values[key], amount)
        end
    elseif method == "Transfer" then
        installed[name] = function(ply, recipient, amount, reason)
            return MODULE:TransferPlayerData(ply, recipient, key, amount, reason)
        end
    elseif method == "Toggle" or method == "Reset" then
        installed[name] = function(ply, reason, actor) return change(ply, key, method, nil, reason, actor) end
    else
        installed[name] = function(ply, value, reason, actor) return change(ply, key, method, value, reason, actor) end
    end
    meta[name] = installed[name]
end

-- Only a live session can initialize a migrated timestamp or advance the last visit.
local function recordVisit(profile, now, joining)
    for key, field in pairs(fields) do
        -- A pending save retained across reloads can predate a new timestamp field.
        local previous = profile.values[key] or field.Default
        local first = joining and field.Timestamp == "first" and previous == 0
        if first or (field.Timestamp == "last" and now > previous) then
            profile.values[key] = now
            if not profile.bot then profile.dirty[key] = true end
        end
    end
end

local function attach(ply)
    if not IsValid(ply) or sessions[ply] then
        waiting[ply] = nil
        return
    end
    waiting[ply] = true
    local bot = ply:IsBot()
    if not bot and not ply:IsFullyAuthenticated() then return end
    local id = bot and ("bot:" .. ply:UserID()) or identity(ply)
    if not bot and not validID(id) then return end

    local now = os.time()
    local profile, err = loadProfile(id, now, bot)
    if not profile then
        log.error(tag, "Cannot load profile", id, err)
        return
    end
    if profile.ply then return end
    profile.ply = ply
    sessions[ply], profiles[id], waiting[ply] = profile, profile, nil
    recordVisit(profile, now, true)
    if not profile.blocked then MODULE:Save(id) end
    if not bot then snapshots[ply] = true end
    local batch = { to = recipients() }
    if #batch.to == 0 then return end
    for _, field in pairs(fields) do
        if field.Sync == "public" then append(batch, profile, field) end
    end
    sendBatch(batch)
end

-- Wait until a new client has started sending commands before sending private data.
local function initialSync(_, ply, cmd)
    if not snapshots[ply] or cmd:IsForced() or not IsValid(ply) then return end
    snapshots[ply] = nil
    local batch = { to = ply }
    for owner, profile in pairs(sessions) do
        for _, field in pairs(fields) do
            if field.Sync == "public" or owner == ply and field.Sync == "private" then
                append(batch, profile, field)
                local updates = outgoing[profile]
                if updates and field.Sync == "private" then updates[field] = nil end
            end
        end
    end
    sendBatch(batch)
end

local function detach(_, ply)
    waiting[ply], snapshots[ply] = nil, nil
    local profile = sessions[ply]
    if not profile then return end
    -- Server hook BW.ProfileDetaching(ply, id): finish pending changes before disconnect saves
    -- the loaded profile. Handlers receive the departing player and profile key and return nothing.
    hook.Run("BW.ProfileDetaching", ply, profile.id)
    recordVisit(profile, os.time(), false)
    profile.ply, sessions[ply], outgoing[profile] = nil, nil, nil
    if MODULE:Save(profile.id) then profiles[profile.id] = nil end
end

local function prune()
    -- Bound the work on a busy server even if retention was previously disabled.
    query(statements.prune, os.time() - config.History.RetentionDays * 86400, config.History.BatchSize)
end

--- Validates the schema before exposing any Player methods. Server only. Returns nothing.
function MODULE:Init()
    config = BW.Config.Database
    big = BW.Loader.Modules.bigint
    meta = assert(FindMetaTable(config.Tables.Profile.Metatable))
    fields, sessions, waiting, outgoing, snapshots = {}, {}, {}, {}, {}
    assert(config.SaveInterval > 0 and config.SlowQueryThreshold >= 0, "Invalid database timing settings")
    assert(config.History.RetentionDays >= 0, "Invalid retention period")
    assert(config.History.BatchSize > 0 and config.History.CleanupInterval > 0, "Invalid cleanup settings")
    assert(config.Sync.Interval > 0 and config.RetryInterval > 0, "Invalid database intervals")
    assert(config.Sync.MaxValueBytes >= 17 and config.Sync.MaxValueBytes <= 65000, "Invalid synced value limit")
    prepareSchema()
    defineFields()
    local keys
    keys, layout, width = BW.ProfileSyncLayout()
    for i, key in ipairs(keys) do fields[key].index = i end
    assert(self:Transaction(migrate))
    util.AddNetworkString(config.Sync.Message)

    -- A failed final save keeps its original values and journal for the next retry.
    self.State.profiles = self.State.profiles or {}
    profiles = self.State.profiles
    for _, field in pairs(fields) do
        for method in pairs(field.methods) do install(field, method) end
    end

    self:Hook("PlayerInitialSpawn", function(_, ply) attach(ply) end)
    self:Hook("PlayerDisconnected", detach)
    self:Hook("StartCommand", initialSync)
    self:Timer("Sync", config.Sync.Interval, 0, syncChanges)
    self:Timer("Save", config.SaveInterval, 0, function() MODULE:SaveAll() end)
    self:Timer("RetryLoads", config.RetryInterval, 0, function()
        for ply in pairs(waiting) do attach(ply) end
    end)
    if config.History.RetentionDays > 0 then self:Timer("Retention", config.History.CleanupInterval, 0, prune) end
    for _, ply in ipairs(player.GetAll()) do attach(ply) end
end

--- Flushes cached changes and releases only this module's Player methods. Server only. Returns nothing.
function MODULE:Shutdown()
    for name, fn in pairs(installed) do
        if meta[name] == fn then meta[name] = nil end
        installed[name] = nil
    end
    if not profiles then return end
    -- The listen host can shut down without a PlayerDisconnected event.
    local now = os.time()
    for _, profile in pairs(sessions) do recordVisit(profile, now, false) end
    self:SaveAll()
    for id, profile in pairs(profiles) do
        profile.ply = nil
        if not next(profile.dirty) then profiles[id] = nil end
    end
    profiles = nil
end
