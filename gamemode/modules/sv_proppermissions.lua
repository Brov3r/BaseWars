---@class BWPropPermissions : BWModule # Persists grants and processes authenticated requests from the Utilities panel.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Prop Permissions"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "database", "ownership", "propprotection", "requeststats" }

local receiver

---@type BWDatabase # Parameter binding and error logging are handled by the database module.
local database
---@type BWOwnership # Resolves identities from the server's player objects.
local ownership
---@type BWPropProtection # Live permissions read by the physics hooks.
local rules
local action, channel, sessions, prepared
local server = "server"
local schema = [[CREATE TABLE IF NOT EXISTS bw_prop_permissions (
    owner_id TEXT NOT NULL, target_id TEXT NOT NULL,
    flags INTEGER NOT NULL CHECK (flags BETWEEN 1 AND 31),
    PRIMARY KEY (owner_id, target_id)
)]]
local selectRows = "SELECT target_id, flags FROM bw_prop_permissions WHERE owner_id = ?"
local saveRow = "INSERT OR REPLACE INTO bw_prop_permissions (owner_id, target_id, flags) VALUES (?, ?, ?)"
local removeRow = "DELETE FROM bw_prop_permissions WHERE owner_id = ? AND target_id = ?"

-- SQLite cannot widen the original four-bit CHECK constraint in place.
local function widenFlags(db)
    if not db:Query("ALTER TABLE bw_prop_permissions RENAME TO bw_prop_permissions_4bit") then return false end
    if not db:Query(schema) then return false end
    if not db:Query([[INSERT INTO bw_prop_permissions (owner_id, target_id, flags)
        SELECT owner_id, target_id, flags FROM bw_prop_permissions_4bit]]) then return false end
    return db:Query("DROP TABLE bw_prop_permissions_4bit") ~= nil
end

local function loadRows(key)
    local rows = database:Query(selectRows, { key })
    if not rows then return end
    local grants = {}
    for _, row in ipairs(rows) do grants[row.target_id] = row.flags end
    return grants
end

local function prepare()
    if prepared then return true end
    if not database:Query(schema) then return false end
    local definition = database:QueryValue("SELECT sql FROM sqlite_master WHERE type = 'table' AND name = 'bw_prop_permissions'")
    if not definition then return false end
    if definition:find("flags BETWEEN 1 AND 15", 1, true) and not database:Transaction(widenFlags) then return false end
    local groups = loadRows(server)
    if not groups then return false end
    rules.Groups, prepared = groups, true
    return true
end

local function save(key, target, flags)
    if key:sub(1, 4) == "bot:" or target:sub(1, 4) == "bot:" then return true end
    if flags == 0 then return database:Query(removeRow, { key, target }) ~= nil end
    return database:Query(saveRow, { key, target, flags }) ~= nil
end

local function friendsChanged(ply, leaving)
    local adapter = BW.Loader.Modules.cppi
    --- Only the active BaseWars adapter owns CPPI friend notifications.
    ---@cast adapter BWCPPI, +nil
    if not adapter or not adapter.Installed then return end
    local friends = rules:GetFriends(ply)
    if leaving then table.RemoveByValue(friends, leaving) end
    hook.Run("CPPIFriendsChanged", ply, friends)
end

local function personal(ply, id, flags)
    if ply:IsBot() then return end
    net.Start(channel)
    net.WriteUInt(action.Personal, 4)
    net.WriteUInt(id, 32)
    net.WriteUInt(flags, rules.FlagBits)
    net.Send(ply)
end

-- Only the owner receives their private list. A newly connected friend gets a new UserID.
local function snapshot(ply, key, joining)
    local grants, entries = rules.Grants[key], {}
    for other, session in pairs(sessions) do
        if other ~= ply and IsValid(other) and session.key then
            local incoming = rules.Grants[session.key][key]
            if incoming and joining then
                personal(other, ply:UserID(), incoming)
                friendsChanged(other)
            end
            if grants[session.key] then entries[other:UserID()] = grants[session.key] end
        end
    end
    if joining then friendsChanged(ply) end
    if ply:IsBot() then return end
    net.Start(channel)
    net.WriteUInt(action.Snapshot, 4)
    local manager = rules:CanManageGroups(ply)
    net.WriteBool(manager)
    if manager then
        for op = action.GLOBAL, action.DISCONNECTED do
            net.WriteUInt(rules.Groups[rules.GroupNames[op]] or 0, rules.FlagBits)
        end
    end
    net.WriteUInt(table.Count(entries), 8)
    for id, flags in pairs(entries) do
        net.WriteUInt(id, 32)
        net.WriteUInt(flags, rules.FlagBits)
    end
    net.Send(ply)
end

local function ready(_, ply, cmd)
    local session = sessions[ply]
    if not session or session.key or not BW.Config.PropProtection.Enabled or cmd:IsForced() then return end
    local key = ownership:GetKey(ply)
    if not key or RealTime() < session.retry then return end
    session.retry = RealTime() + BW.Config.Database.RetryInterval
    if not prepare() then return end
    local grants = rules.Grants[key] or (ply:IsBot() and {} or loadRows(key))
    if not grants then return end
    rules.Grants[key], session.key, session.retry = grants, key, 0
    rules:RecheckHolds()
    snapshot(ply, key, true)
end

local function join(_, ply)
    sessions[ply] = { retry = 0, nextEdit = 0, nextAdmin = 0 }
end

local function leave(_, ply)
    local session = sessions[ply]
    sessions[ply] = nil
    if not session or not session.key then return end
    rules.Grants[session.key] = nil
    if not BW.Config.PropProtection.Enabled then return end
    for other, current in pairs(sessions) do
        if IsValid(other) and current.key and rules.Grants[current.key][session.key] then
            personal(other, ply:UserID(), 0)
            friendsChanged(other, ply)
        end
    end
end

local function change(ply, key, op, other, column, enabled)
    local grants, target = rules.Groups, rules.GroupNames[op]
    if op == action.Personal then
        local otherKey = ownership:GetKey(other)
        if not otherKey or otherKey == key then return false end
        grants, target = rules.Grants[key], otherKey
    else
        if not rules:CanManageGroups(ply) or column == 0 then return false end
        key = server
    end

    -- Apply one intent to the current server state, including concurrent edits by a second admin.
    local old, flag = grants[target] or 0, bit.lshift(1, column)
    local flags = enabled and bit.bor(old, flag) or bit.band(old, bit.bnot(flag))
    if op == action.Personal then
        if column == 0 and not enabled then flags = 0 end
        if enabled then flags = bit.bor(flags, rules.Friend) end
    end
    if old ~= flags then
        if not save(key, target, flags) then return false end
        grants[target] = flags ~= 0 and flags or nil
        if not enabled then rules:RecheckHolds() end
    end
    if op == action.Personal then
        personal(ply, other:UserID(), flags)
        if old ~= flags then friendsChanged(ply) end
    else
        net.Start(channel)
        net.WriteUInt(op, 4)
        net.WriteUInt(flags, rules.FlagBits)
        if old == flags then
            net.Send(ply)
        else
            local recipients = {}
            for other in pairs(sessions) do
                if rules:CanManageGroups(other) and not other:IsBot() then recipients[#recipients + 1] = other end
            end
            net.Send(recipients)
        end
    end
    return true
end

local function freeze(ent)
    ent:ForcePlayerDrop()
    local changed = false
    for i = 0, ent:GetPhysicsObjectCount() - 1 do
        local phys = ent:GetPhysicsObjectNum(i)
        if IsValid(phys) and phys:IsMotionEnabled() then
            phys:EnableMotion(false)
            changed = true
        end
    end
    return changed
end

local function administer(ply, op, target)
    local raids = BW.Loader.Modules.raids
    if op ~= action.Freeze and raids and IsValid(ply) and raids:InRaid(ply) then return end
    local count = 0
    for _, ent in ents.Iterator() do
        if rules:IsProp(ent) and not ent:CreatedByMap() and not ent:IsMarkedForDeletion() then
            local owner, key = ownership:GetObjectOwner(ent)
            if key and ((op == action.Cleanup and not owner) or (target and owner == target)) then
                if op ~= action.Freeze then
                    if op == action.Cleanup then
                        local refunds = BW.Loader.Modules.refunds
                        --- Early cleanup of abandoned props follows the owner's disconnect policy.
                        ---@cast refunds BWRefunds, +nil
                        if refunds then refunds:Abandon(ent, key) end
                    end
                    ent:Remove()
                    count = count + 1
                elseif freeze(ent) then
                    count = count + 1
                end
            end
        end
    end
    local admin = BW.Loader.Modules.admin
    --- Server modules resolve the permission authority for this realm.
    ---@cast admin BWServerAdmin
    local console = admin and ply == admin.Console
    BW.Log.info("[Prop Permissions]", console and ply:Nick() or ply, "action", op, "target", target or "disconnected", "props", count)
    local audit = BW.Loader.Modules.adminlogs
    if audit then
        local text = BW.Config.Text.Admin
        audit:Record("props", ply, target, string.Interpolate(op == action.Freeze and text.FrozenProps or text.RemovedProps, { count = count }))
    end
    if console then return end
    net.Start(channel)
    net.WriteUInt(op, 4)
    net.WriteUInt(count, 16)
    net.Send(ply)
end

--- Applies the same prop-only cleanup as Utilities for an authorized command. Server only.
---@param ply Player|table # Authenticated player or the server console identity.
---@param name string # Registered command for freeze, removal or disconnected owner cleanup.
---@param target? Player # Affected owner, absent only for disconnected owner cleanup.
---@return boolean accepted # False for a protected target or unavailable command.
function MODULE:ManageProps(ply, name, target)
    local admin = BW.Loader.Modules.admin
    --- Server modules resolve the permission authority for this realm.
    ---@cast admin BWServerAdmin
    if not admin or not admin:Can(ply, "cmd." .. name) or not BW.Config.PropProtection.Enabled then return false end
    local op = name == "cleanup" and action.Cleanup or name == "freezeprops" and action.Freeze
        or name == "cleanupprops" and action.Remove
    if not op or op ~= action.Cleanup and (not target or not admin:CanTarget(ply, target)) then return false end
    administer(ply, op, target)
    return true
end

local function reject(ply)
    net.Start(channel)
    net.WriteUInt(action.Error, 4)
    net.Send(ply)
end

-- These are remote list operations. No position or entity index supplied by the client is trusted.
local function receive(bits, ply)
    if not BW.Config.PropProtection.Enabled or not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() then return "denied" end
    local session, now = sessions[ply], RealTime()
    if not session or not session.key or not ply:Alive() then return "denied" end
    if bits < 4 then return "invalid" end
    if now < session.nextEdit then return "limited" end
    session.nextEdit = now + 0.08
    local op = net.ReadUInt(4)
    if op == action.Snapshot and bits == 4 then
        -- A promotion or client-only reload can make the group rows visible mid-session.
        if now < session.retry then return "limited" end
        if not rules:CanManageGroups(ply) then return "denied" end
        session.retry = now + 1
        snapshot(ply, session.key, false)
        return
    end
    if op < action.Personal or op > action.Cleanup then return "invalid" end
    if BW.IsJailed(ply) then
        reject(ply)
        return "denied"
    end
    local edit = op <= action.DISCONNECTED
    if not edit and not BW.HasAccess(ply, "props.cleanup", ply:IsAdmin()) then return "denied" end
    local targeted = op == action.Personal or op == action.Freeze or op == action.Remove
    if bits ~= 4 + (targeted and 32 or 0) + (edit and 4 or 0) then return "invalid" end
    local target
    if targeted then
        local id = net.ReadUInt(32)
        target = Player(id)
        if not IsValid(target) or not target:IsPlayer() or target:UserID() ~= id or not ownership:GetKey(target) then
            reject(ply)
            return "denied"
        end
    end
    if edit then
        local column = net.ReadUInt(3)
        if column >= rules.FlagBits then return "invalid" end
        if not change(ply, session.key, op, target, column, net.ReadBool()) then
            reject(ply)
            return "denied"
        end
        return
    end
    local admin = BW.Loader.Modules.admin
    --- Server modules resolve the permission authority for this realm.
    ---@cast admin BWServerAdmin
    if BW.Config.Admin.Enabled and target and target ~= ply and not admin:CanTarget(ply, target) then
        reject(ply)
        return "denied"
    end
    if now < session.nextAdmin then
        reject(ply)
        return "limited"
    end
    session.nextAdmin = now + 1
    administer(ply, op, target)
end

--- Opens the existing database service and waits for authenticated clients before syncing. Server only. Returns nothing.
function MODULE:Init()
    database = assert(BW.Loader.Modules.database)
    ownership = assert(BW.Loader.Modules.ownership)
    rules = assert(BW.Loader.Modules.propprotection)
    channel, action = BW.Config.PropProtection.Message, rules.Action
    sessions, prepared = {}, false
    if BW.Config.PropProtection.Enabled then prepare() end
    util.AddNetworkString(channel)
    ---@type BWRequestStats # Tracks permission edits and cleanup requests.
    local stats = assert(BW.Loader.Modules.requeststats)
    receiver = stats:Watch(channel, receive)
    net.Receive(channel, receiver)
    self:Hook("PlayerInitialSpawn", join)
    self:Hook("PlayerDisconnected", leave)
    self:Hook("StartCommand", ready)
    for _, ply in ipairs(player.GetAll()) do join(self, ply) end
end

--- Releases this receiver without disturbing replacements during refresh. Server only. Returns nothing.
function MODULE:Shutdown()
    if channel and net.Receivers[channel:lower()] == receiver then net.Receivers[channel:lower()] = nil end
end
