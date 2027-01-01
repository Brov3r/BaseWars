---@class BWAdminModeration : BWModule # Communication and account penalties.
local MODULE = MODULE
MODULE.Name = "Moderation"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "admin", "playtime" }

local db, admin, t, restrictions, builders
local function key(target)
    if type(target) == "string" then return target end
    return BW.Loader.Modules.ownership:GetKey(target)
end

local function banMessage(row, viewer)
    local t = BW.TextFor(viewer).Admin
    return string.Interpolate(t.Banned, {
        untilDate = row.expires == 0 and t.Forever or os.date("%Y-%m-%d %H:%M:%S", row.expires),
        reason = row.reason
    })
end

--- Persists a ban before kicking a connected player. Server only.
---@param _ Player|table # Administrator or server console identity already authorized by the router.
---@param ply Player|string # Live target or validated SteamID64.
---@param seconds integer # Ban length in seconds, zero for permanent.
---@param reason string # Validated explanation shown on disconnect.
---@return boolean applied # False for an invalid account or failed write.
function MODULE.Ban(_, ply, seconds, reason)
    local id = key(ply)
    if not id or #id ~= 17 then return false end
    local expires = seconds == 0 and 0 or os.time() + seconds
    if not db:Query("INSERT OR REPLACE INTO bw_admin_bans(account,expires,reason) VALUES(?,?,?)",
        { id, expires, reason }) then return false end
    local other = player.GetBySteamID64(id)
    --- SteamID64 lookup returns false when no player is connected.
    ---@cast other Player|false
    if other and IsValid(other) then other:Kick(banMessage({ expires = expires, reason = reason }, other)) end
    return true
end

local function check(_, id)
    if BW.Config.Admin.Owners[id] then return end
    local rows = db:Query("SELECT expires,reason FROM bw_admin_bans WHERE account=? AND (expires=0 OR expires>?)", { id, os.time() })
    if not rows then return false, t.Failed end
    if rows[1] then return false, banMessage(rows[1]) end
end

--- Checks communication penalties for this connection. Server only.
---@param ply Player|table # Authenticated speaker or the server console identity.
---@param kind string # Either mute for text or gag for voice.
---@return boolean restricted # True until expiry or manual revocation.
function MODULE:Muted(ply, kind)
    if not restrictions or ply == admin.Console then return false end
    local row = restrictions[ply]
    local expires = row and row[kind]
    return expires ~= nil and (expires == 0 or expires > RealTime())
end

--- Creates a text, voice or combined restriction handler. Server only.
---@param kind string # One of mute, gag or silence.
---@param remove boolean # True to lift the selected restrictions.
---@return function run # Command handler returning false for a disconnected target.
function MODULE.Restriction(kind, remove)
    return function(_, target, seconds)
        if not IsValid(target) or not target:IsPlayer() then return false end
        local row = restrictions[target] or {}
        local expiry
        if not remove then expiry = seconds == 0 and 0 or RealTime() + seconds end
        if kind ~= "gag" then row.mute = expiry end
        if kind ~= "mute" then row.gag = expiry end
        restrictions[target] = next(row) and row or nil
        return true
    end
end

--- Applies or releases a connection-local building restriction. Server only.
---@param target Player # Player authorized by the command handler.
---@param seconds? integer # Seconds to restrict, zero until disconnect, omitted to release.
---@return boolean changed # False for a missing player or an already unrestricted release.
function MODULE.SetBuildBan(target, seconds)
    if not IsValid(target) or not seconds and not builders[target] then return false end
    builders[target] = seconds and (seconds > 0 and RealTime() + seconds or 0)
    target:SetNWBool("bw_BuildBan", seconds ~= nil)
    if seconds then
        BW.Loader.Modules.propprotection:RecheckHolds()
        target:DropObject()
    end
    local labels = BW.TextFor(target).Admin
    target:ChatPrint(seconds and labels.BuildBlocked or labels.BuildRestored)
    return true
end

--- Formats a player identity for the id and who commands. Server only.
---@param other Player # Connected player to identify.
---@param viewer? Player # Reader of the identity. Defaults to the identified player.
---@return string message # Private role and account details.
function MODULE.Identity(other, viewer)
    return string.Interpolate(BW.TextFor(viewer or other).Admin.Identity, {
        player = other:Nick(), id = other:UserID(), steam = key(other) or other:SteamID(), role = admin:RoleID(other)
    })
end

--- Delivers a direct message after the command has checked communication restrictions. Server only. Returns nothing.
---@param ply Player|table # Authenticated sender or the server console identity.
---@param other Player # Authorized recipient.
---@param message string # Validated message body.
function MODULE.Tell(ply, other, message)
    local labels = BW.TextFor(other).Admin
    BW.Loader.Modules.adminnet:Chat(other, string.Interpolate(labels.Notice, {
        player = ply == admin.Console and labels.ConsoleName or ply:Nick(), message = message
    }))
end

--- Builds a broadcast handler with a fixed audience. Server only.
---@param staff boolean # True to limit recipients to staff chat participants.
---@return function run # Command handler returning feedback for a muted sender or true after delivery.
function MODULE.Broadcast(staff)
    return function(ply, message)
        if MODULE:Muted(ply, "mute") then return BW.TextFor(ply).Admin.Muted end
        for _, other in ipairs(player.GetHumans()) do
            if not staff or admin:Can(other, "cmd.adminchat") then MODULE.Tell(ply, other, message) end
        end
        return true
    end
end

--- Keeps communication restrictions through Lua refresh only. Bans persist in SQLite. Server only. Returns nothing.
function MODULE:Init()
    restrictions = nil
    builders = self.State.builders or {}
    self.State.builders = builders
    if not BW.Config.Admin.Enabled then table.Empty(builders) end
    if not BW.Config.Admin.Enabled then self.State.restrictions = nil return end
    db, admin = BW.Loader.Modules.database, BW.Loader.Modules.admin
    t = BW.Config.Text.Admin
    assert(db:Query("CREATE TABLE IF NOT EXISTS bw_admin_bans(account TEXT PRIMARY KEY, expires INTEGER, reason TEXT)"))
    assert(db:Query([[CREATE TABLE IF NOT EXISTS bw_admin_warnings(id INTEGER PRIMARY KEY AUTOINCREMENT,
        account TEXT, actor TEXT, reason TEXT, created INTEGER)]]))
    assert(db:Query("CREATE INDEX IF NOT EXISTS bw_admin_warn_account ON bw_admin_warnings(account,id)"))
    self.State.restrictions = self.State.restrictions or {}
    restrictions = self.State.restrictions
    for ply in pairs(builders) do
        if IsValid(ply) then ply:SetNWBool("bw_BuildBan", true) else builders[ply] = nil end
    end
    self:Timer("BuildBans", 0.5, 0, function()
        local now = RealTime()
        for ply, expires in pairs(builders) do
            if not IsValid(ply) then builders[ply] = nil
            elseif expires > 0 and now >= expires then MODULE.SetBuildBan(ply) end
        end
    end)
    self:Hook("CheckPassword", check)
    self:Hook("PlayerDisconnected", function(_, ply)
        restrictions[ply], builders[ply] = nil, nil
    end)
end

--- Releases cached penalties without touching stored sanctions. Server only. Returns nothing.
function MODULE:Shutdown()
    for ply in pairs(builders) do
        if IsValid(ply) then ply:SetNWBool("bw_BuildBan", false) end
    end
    restrictions = nil
end
