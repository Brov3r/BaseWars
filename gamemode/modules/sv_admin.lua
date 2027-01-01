--- Owns the single active BaseWars role independently of native GMod groups.
---@class BWServerAdmin : BWModule # Server roles, permissions and command identities.
---@field Accounts table<Player, table> # Active account records by player.
---@field Roles table<string, table> # Effective role definitions by ID.
---@field Permissions table<string, table> # Registered permissions by key.
local MODULE = MODULE
MODULE.Name = "Administration"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "database", "ownership", "commands" }

local db, keys, cfg, text
local accounts, original, mirrored, roles, permissions
local reserved = { admin = true, superadmin = true }
-- Only the engine console callback can substitute this server-local identity for NULL.
local console = { owner = true }
MODULE.Console = console

--- Supplies the localized actor name for announcements and direct messages. Server only.
---@return string name # Shared display name for server console and RCON actions.
function console:Nick()
    return text.ConsoleName
end

--- Routes private command output to the server console. Server only. Returns nothing.
---@param line string # Information intended only for the command sender.
function console:ChatPrint(line)
    BW.Log.info(line)
end

--- Reports a rejected or partially completed command. Server only. Returns nothing.
---@param _ integer # Notification category used for player callers.
---@param message string # Diagnostic for the console operator.
function console:Notify(_, message)
    BW.Log.warn(message)
end

local function account(ply)
    return keys:GetKey(ply)
end

local function owner(ply, key)
    return key and (cfg.Owners[key] == true or IsValid(ply) and ply:IsListenServerHost())
end

local function lookup(key)
    local rows = db:Query("SELECT role, temporary, expires FROM bw_admin_members WHERE account=?", { key })
    if rows then return rows[1] or { role = "user", expires = 0 } end
end

local function current(row)
    if row and row.expires > os.time() and roles[row.temporary] then return row.temporary end
    return row and roles[row.role] and row.role or "user"
end

--- Reads the authenticated player's active role. Server only.
---@param ply Player # Player whose temporary role may have expired.
---@return string id # Active role or user while authentication is pending.
function MODULE:RoleID(ply)
    return current(accounts and accounts[ply])
end

local function allowed(id, permission)
    local rule = permissions[permission]
    if not rule then return false end
    while id do
        local role = roles[id]
        if not role then return false end
        local custom = role.Permissions[permission]
        if custom ~= nil then return custom end
        if id == rule.default or rule.additional and rule.additional[id] then return true end
        id = role.Inherits
    end
    return false
end

local function permitted(actor, permission)
    return permissions[permission] ~= nil and (actor.owner or allowed(current(actor), permission))
end

--- Checks effective access, with no trust in networked group strings. Server only.
---@param ply Player|table # Calling player with a loaded assignment or the server console identity.
---@param permission string # Registered permission name.
---@return boolean granted # False for unauthenticated players and unknown permissions.
function MODULE:Can(ply, permission)
    if ply == console then return cfg.Enabled and permissions[permission] ~= nil end
    local row = accounts and accounts[ply]
    if not row or not account(ply) then return false end
    return permitted(row, permission)
end

local function canTarget(actor, key, row)
    if not key or not row or key == actor.key or row.owner or cfg.Owners[key] then return false end
    if permitted(actor, "immunity.bypass") then return true end
    local base = roles[row.role] or roles.user
    return roles[current(actor)].Immunity > math.max(base.Immunity, roles[current(row)].Immunity)
end

--- Checks a live target or an offline account before moderation. Server only.
---@param ply Player|table # Caller with a loaded role or the server console identity.
---@param target Player|string # Connected player or exact SteamID64.
---@return boolean allowed # False for self, owners, invalid identities and protected roles without a bypass.
function MODULE:CanTarget(ply, target)
    local actor = ply == console and console or accounts[ply]
    if not actor or ply ~= console and not account(ply) then return false end
    local key, row
    if type(target) == "string" then
        if #target ~= 17 or not target:match("^%d+$") or target < "76561197960265728" or target > "76561202255233023" then return false end
        local online = player.GetBySteamID64(target)
        --- SteamID64 lookup returns false when no player is connected.
        ---@cast online Player|false
        if online and IsValid(online) then return self:CanTarget(ply, online) end
        key, row = target, lookup(target)
    else
        key, row = account(target), accounts[target]
    end
    return canTarget(actor, key, row)
end

local function mirror(ply, row)
    local id = current(row)
    ply:SetNWString("bw_Role", id)
    if cfg.SyncUserGroup then
        original[ply] = original[ply] or ply:GetUserGroup()
        if ply:GetUserGroup() ~= id then ply:SetUserGroup(id) end
        mirrored[ply] = id
    end
    local netmod = BW.Loader.Modules.adminnet
    if netmod then netmod:Sync(ply) end
end

--- Resolves an inherited permission for the editor preview. Server only.
---@param id string # Role being inspected, without any protected account override.
---@param permission string # Registered permission.
---@return boolean granted # False when denied or absent from the parent chain.
function MODULE:RoleCan(id, permission)
    return allowed(id, permission)
end

local function load(ply, defer)
    local key = account(ply)
    if not key then return end
    local row
    if owner(ply, key) then
        row = { role = "superadmin", owner = true, expires = 0 }
    elseif ply:IsBot() then
        row = MODULE.State.bots[ply] or { role = "user", expires = 0 }
    else
        row = lookup(key)
    end
    if not row then return end
    row.key = key
    accounts[ply] = row
    if not defer then mirror(ply, row) end
end

local function changed()
    local gateway = BW.Loader.Modules.adminnet
    if gateway then gateway:QueueSync() end
end

--- Registers an inheritable privilege. Server only. Returns a cleanup callback for module shutdown.
---@param key string # Unique lowercase identifier, also used in saved overrides.
---@param label string # Display label from BW.Config.Text.
---@param default? string # Default role and key into Admin.DefaultGrants, omitted for owner-only defaults.
---@return function remove # Unregisters only this registration.
function MODULE:RegisterPermission(key, label, default)
    assert(key:match("^[a-z][a-z0-9_.%-]*$") and not permissions[key] and type(label) == "string", key)
    local entry = { label = label, default = default, additional = cfg.DefaultGrants[default] }
    permissions[key] = entry
    changed()
    return function()
        if permissions[key] == entry then
            permissions[key] = nil
            changed()
        end
    end
end

--- Records an event when audit storage is active. Server only. Returns nothing.
---@param category string # Registered category key.
---@param actor Player|string|table # Instigator, account ID or the server console identity.
---@param target? Player|string # Affected player or account ID, omitted for global actions.
---@param detail? string # Short event detail, empty if omitted.
function MODULE:Log(category, actor, target, detail)
    local audit = BW.Loader.Modules.adminlogs
    if audit then audit:Record(category, actor, target, detail) end
end

local function canGrant(actor, id, tree)
    local role = tree[id]
    if not role then return false end
    if actor.owner then return true end
    if reserved[id] or role.Immunity >= roles[current(actor)].Immunity then return false end
    for permission in pairs(permissions) do
        if allowed(id, permission) and not permitted(actor, permission) then return false end
    end
    return true
end

-- Promo claims can still roll back after the assignment write. Publish only after their commit.
local function stageRole(ply, target, id, seconds)
    if type(seconds) ~= "number" or seconds < 0 or seconds > cfg.MaxDuration or seconds % 1 ~= 0 then return end
    local offline = type(target) == "string"
    local key = offline and target or account(target)
    local other = offline and player.GetBySteamID64(key) or target
    local old = IsValid(other) and accounts[other] or lookup(key)
    if not old then return end
    local row = { key = key, role = seconds > 0 and old.role or id,
        temporary = seconds > 0 and id or "", expires = seconds > 0 and os.time() + seconds or 0 }
    if IsValid(other) and other:IsBot() then
        MODULE.State.bots[other] = row
    elseif not db:Query("INSERT OR REPLACE INTO bw_admin_members(account,role,temporary,expires) VALUES(?,?,?,?)",
        { key, row.role, row.temporary, row.expires }) then return end
    return function()
        if IsValid(other) and accounts[other] == old then
            accounts[other] = row
            mirror(other, row)
        end
        MODULE:Log("admin", ply, target, string.Interpolate(text.RoleChange, {
            before = current(old), after = id, duration = seconds == 0 and text.Forever or string.Interpolate(text.Times, { seconds = seconds })
        }))
    end
end

--- Replaces a single assignment. Temporary overrides never overwrite the permanent role. Server only.
---@param ply Player|table # Caller with assignment access or the server console identity.
---@param target Player|string # Authenticated player or offline SteamID64.
---@param id string # Existing role ID. Use user to revoke an assignment.
---@param seconds? integer # Temporary duration in seconds, omitted or zero for permanent changes.
---@return boolean changed # False for invalid, unauthorized or failed writes.
function MODULE:SetRole(ply, target, id, seconds)
    if not self:Can(ply, "roles.assign") or not self:CanTarget(ply, target) then return false end
    if not canGrant(ply == console and console or accounts[ply], id, roles) then return false end
    local publish = stageRole(ply, target, id, seconds or 0)
    if not publish then return false end
    publish()
    return true
end

-- A saved code must not retain privileges that its creator has since lost.
local function promoIssuer(key, id)
    if not cfg.Enabled or id == "user" then return end
    local ply = player.GetBySteamID64(key)
    local actor
    if IsValid(ply) then
        if account(ply) ~= key then return end
        actor = accounts[ply]
    elseif cfg.Owners[key] then
        actor = { key = key, owner = true }
    else
        actor = lookup(key)
        if actor then actor.key = key end
    end
    if actor and permitted(actor, "promo.manage") and permitted(actor, "roles.assign")
        and canGrant(actor, id, roles) then return actor end
end

--- Checks a role reward against the same grant restrictions as direct assignments. Server only.
---@param creator string # Authenticated promo creator's SteamID64.
---@param id string # Requested role ID. The default role is a revocation, not a reward.
---@return boolean allowed # False for unknown roles, disabled administration or insufficient permissions.
function MODULE:CanIssuePromoRole(creator, id)
    return promoIssuer(creator, id) ~= nil
end

--- Writes a role within the caller's promo transaction without changing live permissions yet. Server only.
---@param creator string # SteamID64 saved with the code, including offline issuers.
---@param target Player # Authenticated player redeeming the code.
---@param id string # Role ID requested by the stored reward.
---@param seconds integer # Duration in seconds, zero for permanent access.
---@return function? publish # Call only after commit to sync and audit the role. Nil on rejection or storage failure.
---@return string? reason # Localized rejection message, absent on success.
function MODULE:StagePromoRole(creator, target, id, seconds)
    local rewards = BW.TextFor(target).Rewards
    local actor, old = promoIssuer(creator, id), accounts[target]
    if not actor or not canTarget(actor, account(target), old) then return nil, rewards.RoleDenied end
    local active = current(old)
    local base = roles[old.role] or roles.user
    if old.role == id or roles[id].Immunity < math.max(base.Immunity, roles[active].Immunity) then
        return nil, rewards.RoleConflict
    end
    if seconds > 0 and active == id then
        seconds = seconds + math.max(0, old.expires - os.time())
        if seconds > cfg.MaxDuration then return nil, rewards.RoleConflict end
    end
    local publish = stageRole(creator, target, id, seconds)
    if not publish then return nil, rewards.Failure end
    return publish
end

-- Merge named fields recursively. Lists are replacements, including an explicit empty loadout.
local function merge(dst, src)
    for key, value in pairs(src) do
        if type(value) == "table" and key ~= "ExtraWeapons" and key ~= "PrefixColor" and key ~= "Permissions" then
            if type(dst[key]) ~= "table" then dst[key] = {} end
            merge(dst[key], value)
        else
            dst[key] = value
        end
    end
    return dst
end

local function resolve(definitions)
    local result, visiting = {}, {}
    local function visit(id)
        if result[id] then return result[id] end
        local raw = definitions[id]
        if not raw or visiting[id] then return end
        visiting[id] = true
        local role = {}
        if id ~= "user" then
            local parent = visit(raw.Inherits)
            if not parent then return end
            merge(role, parent)
        elseif raw.Inherits then return end
        merge(role, raw)
        -- Earlier saved definitions can predate the stock prop tab. Respect explicit tab and group denials.
        local defaults = BW.Config.Roles[id] and BW.Config.Roles[id].SpawnMenu
        local tabs = role.SpawnMenu and role.SpawnMenu.Tabs
        if defaults and type(defaults.Tabs) == "table" and defaults.Tabs.spawnlists
            and (tabs == nil or type(tabs) == "table" and tabs.spawnlists == nil) then
            role.SpawnMenu = role.SpawnMenu or {}
            role.SpawnMenu.Tabs = tabs or {}
            role.SpawnMenu.Tabs.spawnlists = true
        end
        role.Permissions = raw.Permissions or {}
        role.Immunity = role.Immunity or 0
        result[id] = role
        return role
    end
    for id in pairs(definitions) do if not visit(id) then return end end
    return result
end

local function flags(value, known)
    local result = {}
    for token in value:gmatch("%S+") do
        local sign, key = token:match("^([%+%-])([a-z0-9_.%-]+)$")
        if not key or known and not known[key] or result[key] ~= nil then return end
        result[key] = sign == "+"
    end
    return result
end

local function parse(id, fields)
    local role = table.Copy(BW.Config.Roles[id] or {})
    -- Join sounds belong to the server config and must not be persisted by the role editor.
    role.JoinSound, role.JoinSoundVolume = nil, nil
    local function number(value, max)
        if value == "" then return nil end
        local n = tonumber(value)
        if n and n >= 0 and n <= max and n % 1 == 0 then return n end
        return false
    end
    if id ~= "user" and fields.parent == "" or id == "user" and fields.parent ~= "" then return end
    role.Inherits = fields.parent ~= "" and fields.parent or nil
    role.Immunity = number(fields.immunity, 999)
    if role.Immunity == false or id == "user" and role.Immunity ~= 0 then return end
    if #fields.prefix > 40 or #fields.icon > 60 then return end
    if fields.icon ~= "" and not fields.icon:match("^icon16/[a-z0-9_]+%.png$") then return end
    local hex = fields.color:match("^#(%x%x%x%x%x%x)$")
    if fields.color ~= "" and not hex and not BW.Config.Palette[fields.color] then return end
    role.Prefix = fields.prefix ~= "" and fields.prefix or nil
    role.PrefixIcon = fields.icon ~= "" and fields.icon or nil
    role.PrefixColor = fields.color ~= "" and fields.color or nil
    if hex then
        role.PrefixColor = Color(tonumber(hex:sub(1, 2), 16) or 255, tonumber(hex:sub(3, 4), 16) or 255,
            tonumber(hex:sub(5, 6), 16) or 255)
    end
    role.Permissions = flags(fields.permissions, permissions)
    if not role.Permissions then return end
    role.Payday, role.DeathDrops = {}, {}
    for _, key in ipairs({ "Money", "Karma", "Exp" }) do
        if fields[key] ~= "" then
            local n = tonumber(fields[key])
            if not n or not (n >= 0 and n <= 100) then return end
            role.Payday[key] = n
        end
    end
    role.DeathDrops.MoneyPercent = number(fields.percent, 100)
    if role.DeathDrops.MoneyPercent == false then return end
    for _, key in ipairs({ "Weapons", "Money" }) do
        local value = fields["drop" .. key]
        if value ~= "" then
            if value ~= "1" and value ~= "0" then return end
            role.DeathDrops[key] = value == "1"
        end
    end
    role.ExtraWeapons = nil
    if fields.weapons ~= "" then
        role.ExtraWeapons = {}
        if fields.weapons ~= "-" then
            for class in fields.weapons:gmatch("%S+") do
                if not table.HasValue(cfg.Weapons, class) or #role.ExtraWeapons >= 32 then return end
                table.insert(role.ExtraWeapons, class)
            end
        end
    end
    role.SpawnMenu = {}
    for _, key in ipairs({ "Tabs", "Tools" }) do
        local value = fields[key]
        if value == "*" then role.SpawnMenu[key] = true
        elseif value == "-" then role.SpawnMenu[key] = false
        else
            role.SpawnMenu[key] = flags(value)
            if not role.SpawnMenu[key] then return end
        end
    end
    return role
end

--- Validates and commits an entire role before publishing its inherited fields. Server only.
---@param ply Player # Editor with the roles.edit permission.
---@param id string # Stable lowercase role identifier.
---@param fields table # Complete string form using the keys in Text.Admin.Fields.
---@return boolean saved # False on invalid input, cycles, unauthorized edits or storage failure.
function MODULE:SaveRole(ply, id, fields)
    if not self:Can(ply, "roles.edit") or #id > 24 or not id:match("^[a-z][a-z0-9_]*$") then return false end
    local actor = accounts[ply]
    if not self.Definitions[id] and table.Count(roles) >= 64 then return false end
    for key in pairs(text.Fields) do
        local v = fields[key]
        if type(v) ~= "string" or #v > (key == "permissions" and 4096 or 384) or v:find("%c") or not utf8.len(v) then return false end
    end
    local role = parse(id, fields)
    if not role then return false end
    local previous = self.Definitions[id]
    if previous then
        -- Disabling a command must not erase a saved denial when an unrelated field is edited.
        for key, value in pairs(previous.Permissions or {}) do
            if not permissions[key] then role.Permissions[key] = value end
        end
    end
    local defs = table.Copy(self.Definitions)
    defs[id] = role
    local resolved = resolve(defs)
    if not resolved then return false end
    if not actor.owner then
        -- Changing an ancestor also edits every protected descendant, including the editor.
        for key, item in pairs(resolved) do
            local parent = key
            while parent and parent ~= id do parent = resolved[parent].Inherits end
            if parent and (reserved[key] or item.Immunity >= roles[current(actor)].Immunity
                or roles[key] and not canGrant(actor, key, roles)) then return false end
        end
        if not canGrant(actor, role.Inherits, roles) then return false end
        -- Tool and weapon grants may expose administrative addon functions outside our permission registry.
        if fields.Tools ~= "" or fields.Tabs ~= "" or fields.weapons ~= "" then return false end
        for key, grant in pairs(role.Permissions) do
            if grant and not self:Can(ply, key) then return false end
        end
    end
    local encoded = util.TableToJSON(role)
    if not encoded or not db:Query("INSERT OR REPLACE INTO bw_admin_roles(id,definition) VALUES(?,?)", { id, encoded }) then return false end
    self.Definitions, self.Roles, roles = defs, resolved, resolved
    self:Log("admin", ply, nil, string.Interpolate(text.ChangedRole, { role = id }))
    for other, row in pairs(accounts) do mirror(other, row) end
    return true
end

--- Loads definitions and restores assignments after native PlayerInitialSpawn hooks. Server only. Returns nothing.
function MODULE:Init()
    cfg, text = BW.Config.Admin, BW.Config.Text.Admin
    accounts, original, mirrored, permissions = {}, {}, {}, {}
    self.Roles, self.Accounts, self.Permissions = nil, accounts, permissions
    if not cfg.Enabled then self.State.bots = nil return end
    db, keys = BW.Loader.Modules.database, BW.Loader.Modules.ownership
    self.State.bots = self.State.bots or {}
    assert(db:Query("CREATE TABLE IF NOT EXISTS bw_admin_roles(id TEXT PRIMARY KEY, definition TEXT NOT NULL)"))
    assert(db:Query([[CREATE TABLE IF NOT EXISTS bw_admin_members(account TEXT PRIMARY KEY,
        role TEXT NOT NULL, temporary TEXT NOT NULL, expires INTEGER NOT NULL)]]))
    self.Definitions = table.Copy(BW.Config.Roles)
    for _, row in ipairs(assert(db:Query("SELECT id,definition FROM bw_admin_roles"))) do
        self.Definitions[row.id] = assert(util.JSONToTable(row.definition, false, true))
    end
    roles = assert(resolve(self.Definitions), "Broken role inheritance")
    self.Roles = roles
    local defaults = { ["immunity.bypass"] = "superadmin", ["physgun.move"] = "admin", ["physgun.freeze"] = "admin",
        ["props.cleanup"] = "admin", ["reports.read"] = "moderator", ["actions.read"] = "moderator",
        ["vanish.see"] = "admin" }
    for key, label in pairs(BW.TextKeys.Admin.Permissions) do
        self:RegisterPermission(key, label, defaults[key] or "superadmin")
    end
    self:Hook("PlayerInitialSpawn", function(mod, ply)
        -- PlayerLoadout can run before a zero-delay timer. Only mirroring must wait for PlayerAuthSpawn.
        load(ply, true)
        mod:Timer("Join." .. ply:UserID(), 0, 1, function()
            if not IsValid(ply) then return end
            if accounts[ply] then mirror(ply, accounts[ply]) else load(ply) end
        end)
    end)
    self:Hook("PlayerDisconnected", function(mod, ply)
        accounts[ply], original[ply], mirrored[ply], mod.State.bots[ply] = nil, nil, nil, nil
    end)
    self:Timer("Assignments", 1, 0, function()
        for _, ply in player.Iterator() do
            local row = accounts[ply]
            if not row then load(ply)
            elseif row.expires > 0 and row.expires <= os.time() then
                row.expires = 0
                mirror(ply, row)
            end
        end
    end)
    for _, ply in player.Iterator() do load(ply) end
end

--- Restores native groups only while our last assignment is still in effect. Server only. Returns nothing.
function MODULE:Shutdown()
    for ply in pairs(accounts) do
        if IsValid(ply) then
            if mirrored[ply] == ply:GetUserGroup() then ply:SetUserGroup(original[ply]) end
            ply:SetNWString("bw_Role", "")
        end
    end
end
