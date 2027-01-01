---@class BWWorkshopModels : BWModule # Shares verified player models and coordinates client downloads.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Workshop Player Models"
MODULE.Author = "Brov3r"
MODULE.Dependencies = SERVER and { "commands", "database" } or { "workshoparchive" }

local key = "bw_WorkshopModel"
local REQUEST, INSPECT, REVIEW, RESULT = 1, 2, 3, 4
local channel, receiver

local function send(ply, kind, serial, first, second, source)
    net.Start(channel)
    net.WriteUInt(kind, 8)
    net.WriteUInt(serial, 32)
    net.WriteString(first or "")
    net.WriteString(second or "")
    if source then net.WriteString(source) end
    if SERVER then net.Send(ply) else net.SendToServer() end
end

local function serial()
    local state = MODULE.State
    state.serial = (state.serial or 0) % 4294967295 + 1
    return state.serial
end

local function unbind()
    if channel and net.Receivers[channel:lower()] == receiver then net.Receivers[channel:lower()] = nil end
end

--- Extracts the item ID without requesting any user-supplied URL. Shared.
---@param source string # Decimal Workshop ID or Steam Community item link.
---@return string? id # Canonical decimal ID, nil for malformed or non-Workshop input.
function MODULE:ParseID(source)
    if type(source) ~= "string" or #source > 512 then return end
    local id = string.Trim(source)
    if not id:match("^%d+$") then
        local link = id:lower():gsub("^https?://", ""):gsub("^www%.", "")
        local query = link:match("^steamcommunity%.com/sharedfiles/filedetails/?%?([^#]+)")
            or link:match("^steamcommunity%.com/workshop/filedetails/?%?([^#]+)")
        if not query then return end
        id = ("&" .. query .. "&"):match("&id=(%d+)&")
    end
    if not id or not id:match("^[1-9]%d*$") or #id > 20 then return end
    if #id == 20 and id > "18446744073709551615" then return end
    return id
end

local function validPath(path)
    return type(path) == "string" and #path <= 180 and path:match("^models/[a-z0-9_./ ()%-]+%.mdl$")
        and not path:find("..", 1, true) and not path:find("//", 1, true) and not path:find("/%.")
end

-- Only the listen host shares a filesystem with the server. Restrict its reply to
-- Steam's item directory or the legacy GMod cache file for the exact requested ID.
local function archivePath(id, path)
    if not path or #path > 1024 then return end
    path = path:gsub("\\", "/")
    if path:find("[%c]") or path:find("..", 1, true) or path:find("//", 1, true) then return end
    local name = path:lower():gsub("^%a:/", "/")
    if name:find(":", 1, true) then return end
    local cache = "cache/workshop/" .. id .. ".gma"
    local suffix = "/garrysmod/" .. cache
    if name == cache or name:sub(-#suffix) == suffix then return cache end
    if ("/" .. name):match("/workshop/content/4000/" .. id .. "/[^/]+%.gma$") then return path end
end

local function allowed(id)
    local cfg = BW.Config.WorkshopModels
    return id and cfg.Enabled and not cfg.Blocked[id]
end

local function checkItem(id, callback)
    if not allowed(id) then return callback("unavailable") end
    steamworks.FileInfo(id, function(info)
        if not allowed(id) or not info or info.error or info.disabled or tostring(info.id) ~= id then
            return callback("unavailable")
        end
        if info.banned then return callback("banned") end
        if not info.tags or info.tags == "" then return callback("unavailable") end
        local tags = "," .. string.lower(info.tags):gsub("%s", "") .. ","
        if not tags:find(",model,", 1, true) then return callback("wrongtype") end
        if not info.size or info.size <= 0 then return callback("unavailable") end
        if info.size > BW.Config.WorkshopModels.MaxBytes then return callback("oversized") end
        callback(nil, info.size)
    end)
end

local function validChoice(choice)
    if validPath(choice) or choice == "list" then return true end
    return type(choice) == "string" and choice:match("^[1-9]%d?$") and tonumber(choice) <= 32
end

local function unpackSelection(value)
    local id, path = value:match("^(%d+)|(.+)$")
    if allowed(id) and validPath(path) then return id, path end
end

--- Reads the replicated selection independently of local download status. Shared.
---@param ply Player # Player whose current selection should be read.
---@return string? id # Workshop ID, nil for an invalid player or no permitted selection.
---@return string? path # Relative model path, nil when no item is selected.
function MODULE:Get(ply)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    return unpackSelection(ply:GetNW2String(key, ""))
end

--- Builds a private inventory key outside the static cosmetic ID namespace. Shared.
---@param id string # Canonical decimal Workshop ID.
---@param path string # Verified lowercase model path within the item.
---@return string item # Stable key for this exact model, independent of list order.
function MODULE:InventoryKey(id, path)
    return "model:" .. id .. ":" .. path
end

--- Checks a private inventory key without downloading or applying content. Shared.
---@param item string # Complete inventory key, up to 207 bytes.
---@return string? id # Canonical Workshop ID, nil for malformed or unrelated keys.
---@return string? path # Exact model path, nil if the key is invalid.
function MODULE:ParseKey(item)
    if type(item) ~= "string" or #item > 207 then return end
    local id, path = item:match("^model:(%d+):(.+)$")
    if id and self:ParseID(id) == id and validPath(path) then return id, path end
end

if SERVER then
    local commands, db
    local pending, checks, loading = {}, {}, {}
    local approved, rejected = {}, {}
    -- Source shares its finite model table with the map, props and weapons.
    local precacheLimit = 128
    local permanent = { wrongtype = true, banned = true, oversized = true, unsupported = true, empty = true }
    local temporary = { download = true, archive = true, invalid = true, unavailable = true, limited = true }

    local function connected(ply)
        return IsValid(ply) and ply:IsPlayer() and ply:IsConnected()
    end

    local function canChoose(ply)
        return connected(ply) and not ply:IsBot() and commands:CanRun(ply, "playermodel")
    end

    local function listenHost()
        for _, human in ipairs(player.GetHumans()) do
            if human:IsListenServerHost() then return human end
        end
    end

    local function mountArchive(id, source, paths)
        -- Client mounts can already be visible in the listen server's shared filesystem.
        local mounted = false
        for _, path in ipairs(paths) do
            if not file.Exists(path, "GAME") then
                if mounted or not source then return false end
                local ok, success = pcall(game.MountGMA, source)
                if not ok then
                    BW.Log.error("[WorkshopModels] Server mount failed", id, success)
                    return false
                end
                if not success or not file.Exists(path, "GAME") then return false end
                mounted = true
                if BW.Config.Debug then BW.Log.debug("[WorkshopModels] Server mounted archive", id) end
            end
        end
        return true
    end

    --- Looks up a permanent pack rejection without contacting Steam. Server only.
    ---@param source string # Decimal Workshop ID or item link.
    ---@return string? reason # Rejection code, invalid for bad input, unavailable on a database error, nil for a cache miss.
    function MODULE:Rejection(source)
        local id = self:ParseID(source)
        if not id then return "invalid" end
        if rejected[id] then return rejected[id] end
        if approved[id] or loading[id] then return end
        local rows = db:Query("SELECT reason FROM bw_workshop_rejections WHERE workshop_id = ?", { id })
        if not rows then return "unavailable" end
        if rows[1] then rejected[id] = rows[1].reason end
        return rejected[id]
    end

    --- Allows a corrected item to be inspected on the next request. Server only.
    ---@param source string # Decimal Workshop ID or item link to remove from the rejection cache.
    ---@return boolean cleared # False on invalid input or database failure, true even when no entry existed.
    function MODULE:Forget(source)
        local id = self:ParseID(source)
        if not id then return false end
        if not db:Query("DELETE FROM bw_workshop_rejections WHERE workshop_id = ?", { id }) then return false end
        approved[id], rejected[id] = nil, nil
        return true
    end

    local function closeGroup(group)
        checks[group.serial] = nil
        if loading[group.id] == group then loading[group.id] = nil end
    end

    -- A delayed host response must not mount an archive for an outfit that nobody wears anymore.
    local function stillNeeded(group)
        if next(group.jobs) then return true end
        for ply, current in pairs(MODULE.State.worn) do
            if current.id == group.id and connected(ply) then return true end
        end
        closeGroup(group)
        return false
    end

    local function release(job)
        pending[job.ply] = nil
        local group = job.group
        if not group then return end
        group.jobs[job.ply] = nil
        if not group.restore and not next(group.jobs) then closeGroup(group) end
    end

    local function restoreDefault(ply)
        local current = MODULE.State.worn[ply]
        MODULE.State.worn[ply] = nil
        if current and current.applied and ply:GetModel() == current.path then
            -- Restore Sandbox skin and body groups without rerunning spawn bonuses or loadout.
            player_manager.RunClass(ply, "SetModel")
        end
    end

    local function precache(id, path)
        local state = MODULE.State
        -- Never cache a missing model as ERROR before the host's download completes.
        if not file.Exists(path, "GAME") then return false, true end
        if not state.precached[path] then
            if state.precacheCount >= precacheLimit then return false end
            util.PrecacheModel(path)
            state.precached[path] = true
            state.precacheCount = state.precacheCount + 1
            if BW.Config.Debug then
                BW.Log.debug("[WorkshopModels] Server precache", id, path, "loaded", util.IsModelLoaded(path))
            end
        end
        return util.IsValidModel(path)
    end

    local requestArchive
    local function applyServer(ply, current)
        if not connected(ply) or MODULE.State.worn[ply] ~= current or not ply:Alive() then return end
        if not allowed(current.id) then return end
        local path = current.path
        if current.applied and ply:GetModel() == path then return end
        local ready, missing = precache(current.id, path)
        if not ready then
            -- A saved selection can arrive before the listen host has mounted the archive.
            if RealTime() < current.deadline and (not missing or requestArchive(current)) then
                MODULE:Timer("Mount." .. ply:EntIndex(), 2, 1, function() applyServer(ply, current) end)
            end
            return
        end
        if ply:GetModel() == path then return end
        -- The server model index survives local prediction and drives the normal animation system.
        ply:SetModel(path)
        current.applied = ply:GetModel() == path
        if not current.applied then
            BW.Log.warn("[WorkshopModels] Server model rejected", current.id, path)
            return
        end
        ply:SetSkin(0)
        for i = 0, ply:GetNumBodyGroups() - 1 do ply:SetBodygroup(i, 0) end
        if BW.Config.Debug then BW.Log.debug("[WorkshopModels] Server model", current.id, ply:GetModel()) end
    end

    local function publish(ply, id, path, trusted)
        local state = MODULE.State
        local value = id .. "|" .. path
        if ply:GetNW2String(key, "") ~= value then ply:SetNW2String(key, value) end
        local current = state.worn[ply]
        if current and (current.id ~= id or current.path ~= path or not trusted) then
            restoreDefault(ply)
            current = nil
        end
        -- Only a host inspection or a stored receipt may consume a slot, never a remote review.
        if not trusted then return end
        if not current then
            current = { id = id, path = path, deadline = RealTime() + 120 }
            state.worn[ply] = current
        end
        applyServer(ply, current)
    end

    local function complete(job, reason, paths)
        local ply = job.ply
        if pending[ply] ~= job then return end
        release(job)
        if not connected(ply) then return end
        if not reason and (not allowed(job.id) or job.client and not canChoose(ply)) then reason = "unavailable" end
        if not reason and job.choice ~= "list" then
            local path = paths[tonumber(job.choice)]
            if not path and table.HasValue(paths, job.choice) then path = job.choice end
            if path then
                publish(ply, job.id, path, approved[job.id] == paths)
            else
                reason = "invalid"
            end
        end
        job.callback(not reason, reason)
    end

    local function finishGroup(group, reason, paths, trusted)
        if checks[group.serial] ~= group then return end
        closeGroup(group)
        if trusted and permanent[reason] then
            rejected[group.id] = reason
            db:Query("INSERT OR IGNORE INTO bw_workshop_rejections(workshop_id, reason) VALUES (?, ?)", { group.id, reason })
        elseif trusted and paths then
            approved[group.id] = paths
        end
        for _, job in pairs(group.jobs) do
            local ok, err = pcall(complete, job, reason, paths)
            if not ok then BW.Log.error("[WorkshopModels]", "Selection callback failed", err) end
        end
        if group.restore and trusted and paths then
            for ply, current in pairs(MODULE.State.worn) do
                if current.id == group.id and table.HasValue(paths, current.path) then applyServer(ply, current) end
            end
        end
    end

    local function inspect(group, reason)
        if checks[group.serial] ~= group or not stillNeeded(group) then return end
        if reason then return finishGroup(group, reason, nil, true) end
        if not connected(group.viewer) then return finishGroup(group, "unavailable") end
        group.sent = RealTime()
        send(group.viewer, INSPECT, group.serial, group.id)
    end

    -- Saved outfits can be outside the host's PVS or arrive before InitPostEntity.
    -- Share one inspection with the shop and retry a lost initial message on the same serial.
    requestArchive = function(current)
        local id = current.id
        if rejected[id] then return false end
        local group = loading[id]
        if group then
            if group.restore then current.requested = true end
            if group.sent and RealTime() - group.sent >= 15 then inspect(group) end
            return true
        end
        if current.requested then return false end
        local viewer = listenHost()
        if not viewer then return true end
        current.requested = true
        group = { id = id, serial = serial(), viewer = viewer, jobs = {}, started = true, restore = true }
        checks[group.serial], loading[id] = group, group
        MODULE:Timer("Archive." .. id, 120, 1, function() finishGroup(group, "download") end)
        checkItem(id, function(reason) inspect(group, reason) end)
        return true
    end

    local function selectModel(ply, source, choice, callback, client)
        local id = MODULE:ParseID(source)
        if not connected(ply) or not id or not validChoice(choice) then return callback(false, "invalid") end
        if not allowed(id) then return callback(false, "unavailable") end
        if pending[ply] then complete(pending[ply], "cancelled") end
        local rejection = MODULE:Rejection(id)
        if rejection then return callback(false, rejection) end

        if client or choice == "list" then
            local ready, now = MODULE.State.ready, RealTime()
            local last = ready[ply]
            if last and last.id ~= id and now < last.expires then return callback(false, "cooldown") end
            if not last or last.id ~= id then ready[ply] = { id = id, expires = now + BW.Config.WorkshopModels.Cooldown } end
        end

        local job = { ply = ply, id = id, choice = choice, client = client, callback = callback }
        pending[ply] = job
        if approved[id] then return complete(job, nil, approved[id]) end

        -- Share one inspection for all choices in the same pack. Remote clients can only
        -- resolve their own selection and can never populate either server cache.
        local group = loading[id]
        if not group then
            local viewer = listenHost()
            if not viewer and (ply:IsBot() or choice == "list" and not client) then
                return complete(job, "unavailable")
            end
            group = { id = id, serial = serial(), viewer = viewer or ply, jobs = {} }
            checks[group.serial] = group
            if viewer then loading[id] = group end
        end
        group.jobs[ply], job.group = job, group
        MODULE:Timer("Check" .. ply:EntIndex(), 120, 1, function() complete(job, "download") end)
        if group.started then return end
        group.started = true
        checkItem(id, function(reason) inspect(group, reason) end)
    end

    --- Validates and publishes a model for a connected player, including a bot on a listen server. Server only. Returns nothing.
    ---@param ply Player # Recipient chosen by trusted server code.
    ---@param source string # Workshop ID or item link.
    ---@param choice? integer|string # One-based model number or exact lowercase path. Defaults to the first model.
    ---@param callback? fun(accepted: boolean, reason: string?) # Optional completion for a connected recipient. False includes the error code.
    function MODULE:Set(ply, source, choice, callback)
        selectModel(ply, source, choice ~= "list" and tostring(choice or 1), callback or function() end)
    end

    --- Checks a shop pack through the listen host without granting free selection. Server only. Returns nothing.
    ---@param ply Player # Authenticated shopper whose rate limit applies.
    ---@param id string # Canonical decimal Workshop ID.
    ---@param callback fun(paths: string[]?, reason: string?) # Read-only approved paths or nil and a failure code.
    function MODULE:Inspect(ply, id, callback)
        selectModel(ply, id, "list", function(ok, reason)
            if not ok or not approved[id] then return callback(nil, reason or "unavailable") end
            callback(approved[id])
        end)
    end

    --- Checks a stored receipt or a proposed sale against the current pack policy. Server only.
    ---@param id string # Decimal Workshop ID.
    ---@param path string # Exact model path from the purchase or receipt.
    ---@param purchase boolean # True requires a current trusted inspection. Existing receipts survive a restart.
    ---@return boolean accepted # False for a blocked pack, invalid path or unverified purchase.
    function MODULE:Accepts(id, path, purchase)
        if not allowed(id) or not validPath(path) or self:Rejection(id) then return false end
        if approved[id] then
            return table.HasValue(approved[id], path) and (not purchase or precache(id, path))
        end
        return not purchase
    end

    --- Restores a previously verified selection from a server-owned receipt. Server only. Returns nothing.
    ---@param ply Player # Connected owner whose active receipt was read or committed.
    ---@param id string # Canonical Workshop ID already checked by Accepts.
    ---@param path string # Exact path stored by the server, never a client-supplied result.
    function MODULE:Restore(ply, id, path)
        if not connected(ply) then return end
        if pending[ply] then complete(pending[ply], "cancelled") end
        publish(ply, id, path, true)
    end

    --- Cancels any pending selection and restores the server appearance for every viewer. Server only.
    ---@param ply Player # Connected player whose appearance should be reset.
    ---@return boolean accepted # False for an invalid or disconnected player.
    function MODULE:Reset(ply)
        if not connected(ply) then return false end
        if pending[ply] then complete(pending[ply], "cancelled") end
        restoreDefault(ply)
        ply:SetNW2String(key, "")
        return true
    end

    local function receive(bits, ply)
        if not connected(ply) or ply:IsBot() or bits < 56 or bits % 8 ~= 0 then return end
        local kind, number = net.ReadUInt(8), net.ReadUInt(32)
        if kind == REVIEW then
            local group = checks[number]
            if not group or not group.sent or group.viewer ~= ply or bits > 56 + (32 * 181 + 1024) * 8 then return end
            if not stillNeeded(group) then return end
            local code, packed = net.ReadString(), net.ReadString()
            local trusted = ply:IsListenServerHost()
            local expected = 56 + (#code + #packed) * 8
            local source
            if bits > expected then
                if not trusted or code ~= "" or bits > expected + 1025 * 8 then return end
                local raw = net.ReadString()
                if bits ~= expected + (#raw + 1) * 8 then return end
                source = archivePath(group.id, raw)
                if not source then return end
            elseif bits ~= expected then
                return
            end
            if code ~= "" then
                if packed ~= "" or not (permanent[code] or temporary[code]) then return end
                return finishGroup(group, code, nil, trusted)
            end
            local paths = {}
            for path in (packed .. "|"):gmatch("([^|]*)|") do
                if #paths >= 32 or not validPath(path) or #paths > 0 and paths[#paths] >= path then return end
                paths[#paths + 1] = path
            end
            if #paths == 0 then return end
            if not allowed(group.id) then return finishGroup(group, "unavailable") end
            if trusted and not mountArchive(group.id, source, paths) then
                BW.Log.warn("[WorkshopModels] Cannot mount host archive on server", group.id)
                return finishGroup(group, "archive")
            end
            return finishGroup(group, nil, paths, trusted)
        end
        if kind ~= REQUEST or bits > 1656 then return end
        local id, choice = net.ReadString(), net.ReadString()
        if bits ~= 56 + (#id + #choice) * 8 then return end
        -- A reset must be able to cancel an inspection immediately, even in the same tick.
        if id == "" and choice == "reset" then
            if (pending[ply] or ply:GetNW2String(key, "") ~= "") and canChoose(ply) then MODULE:Reset(ply) end
            return
        end
        local now, attempts = RealTime(), MODULE.State.attempts
        if now < (attempts[ply] or 0) then return end
        attempts[ply] = now + 1
        if not canChoose(ply) then return send(ply, RESULT, number, "unavailable") end
        if not id:match("^%d+$") then return end
        selectModel(ply, id, choice, function(_, reason)
            if connected(ply) then send(ply, RESULT, number, reason) end
        end, true)
    end

    --- Creates the permanent cache and binds the inspection channel. Server only. Returns nothing.
    function MODULE:Init()
        commands = assert(BW.Loader.Modules.commands)
        db = assert(BW.Loader.Modules.database)
        assert(db:Query([[CREATE TABLE IF NOT EXISTS bw_workshop_rejections (
            workshop_id TEXT PRIMARY KEY NOT NULL, reason TEXT NOT NULL
        )]]))
        self.State.ready = self.State.ready or {}
        self.State.attempts = self.State.attempts or {}
        self.State.precached = self.State.precached or {}
        self.State.precacheCount = self.State.precacheCount or 0
        self.State.worn = self.State.worn or {}
        channel, receiver = BW.Config.WorkshopModels.Message, receive
        util.AddNetworkString(channel)
        net.Receive(channel, receiver)
        self:Hook("PlayerSetModel", function(mod, ply)
            local current = mod.State.worn[ply]
            if not current then return end
            -- Sandbox assigns the default model after the hook. Let other spawn handlers run first.
            mod:Timer("Spawn." .. ply:EntIndex(), 0, 1, function() applyServer(ply, current) end)
        end)
        self:Hook("PlayerDisconnected", function(mod, ply)
            mod.State.worn[ply] = nil
            mod.State.ready[ply], mod.State.attempts[ply] = nil, nil
            local job = pending[ply]
            if job then release(job) end
            for _, group in pairs(checks) do
                if group.viewer == ply then finishGroup(group, "unavailable") end
            end
        end)
        for ply, current in pairs(self.State.worn) do
            if not connected(ply) then
                self.State.worn[ply] = nil
            elseif not allowed(current.id) then
                self:Reset(ply)
            else
                current.requested, current.deadline = nil, RealTime() + 120
                applyServer(ply, current)
            end
        end
    end

    --- Invalidates outstanding Steam callbacks and releases the receiver. Server only. Returns nothing.
    function MODULE:Shutdown()
        pending, checks, loading = {}, {}, {}
        unbind()
    end
    return
end

---@type BWWorkshopArchive # Local archive inspector resolved when both client modules are active.
local archive
local waiting, appearances = {}, {}
local request

local function finish(id, pack, reason)
    local callbacks = waiting[id]
    waiting[id] = nil
    if pack then MODULE.State.cache[id] = pack end
    for _, callback in ipairs(callbacks) do
        -- A consumer error must not strand the other players waiting for the same item.
        local ok, err = pcall(callback, pack, reason)
        if not ok then BW.Log.error("[WorkshopModels]", "Download callback failed", err) end
    end
end

local function loadPack(id, callback)
    if not id then return callback(nil, "invalid") end
    if not allowed(id) then return callback(nil, "unavailable") end
    local state = MODULE.State
    if state.cache[id] then return callback(state.cache[id]) end
    if waiting[id] then
        if RealTime() < waiting[id].expires then
            table.insert(waiting[id], callback)
            return
        end
        finish(id, nil, "download")
    end

    local callbacks = { callback, expires = RealTime() + 120 }
    waiting[id] = callbacks
    checkItem(id, function(reason, bytes)
        if waiting[id] ~= callbacks then return end
        if reason then return finish(id, nil, reason) end
        if state.bytes + bytes > BW.Config.WorkshopModels.SessionBytes then return finish(id, nil, "limited") end
        state.bytes = state.bytes + bytes
        steamworks.DownloadUGC(id, function(path, handle)
            if waiting[id] ~= callbacks then return end
            if not path or not handle then return finish(id, nil, "download") end
            if not allowed(id) then return finish(id, nil, "unavailable") end
            --- A successful DownloadUGC callback provides the opened archive as its second argument.
            ---@cast handle File
            local extra = math.max(0, handle:Size() - bytes)
            state.bytes = state.bytes + extra
            if state.bytes > BW.Config.WorkshopModels.SessionBytes then return finish(id, nil, "limited") end
            local ok, pack, failure = pcall(archive.Mount, archive, path, handle, validPath)
            if not ok then
                BW.Log.error("[WorkshopModels]", "Archive check failed", id, pack)
                return finish(id, nil, "archive")
            end
            finish(id, pack, failure)
        end)
    end)
end

local function loadModels(id, callback)
    loadPack(id, function(pack, reason)
        if not pack then return callback(nil, reason) end
        local models, failure = archive:List(pack)
        if failure == "empty" then MODULE.State.cache[id] = nil end
        callback(models, failure, pack.source)
    end)
end

--- Checks thumbnail availability without downloading a pack or probing an unused model. Client only.
---@param id string # Decimal Workshop item ID.
---@param path string # Exact model path from an inventory entry.
---@return boolean ready # True only after a successful local compatibility check for this model.
function MODULE:IsLoaded(id, path)
    local pack = self.State.cache[id]
    return pack ~= nil and pack.candidates[path] == true and allowed(id) == true
end

--- Loads one approved model for a local fitting room without changing the player. Client only. Returns nothing.
---@param item string # Inventory key returned by the shop or constructed from an inspected path.
---@param callback fun(path: string?, reason: string?) # Verified local model path, or nil and an error code.
function MODULE:Preview(item, callback)
    local id, path = self:ParseKey(item)
    if not id or not path then return callback(nil, "invalid") end
    loadPack(id, function(pack, reason)
        if not pack then return callback(nil, reason) end
        if not archive:Supports(pack, path) then return callback(nil, "empty") end
        callback(path)
    end)
end

local function resolve(reason)
    local current = request
    request = nil
    if current and current.callback then current.callback(reason == nil, reason) end
end

local function submit(id, choice, callback)
    if not id or not validChoice(choice) then
        if callback then callback(false, "invalid") end
        return
    end
    resolve("cancelled")
    local current = { serial = serial(), callback = callback }
    request = current
    local function dispatch()
        if request ~= current then return end
        MODULE.State.nextRequest = RealTime() + 1.1
        send(nil, REQUEST, current.serial, id, choice)
        MODULE:Timer("Response", 125, 1, function()
            if request == current then resolve("download") end
        end)
    end
    local delay = (MODULE.State.nextRequest or 0) - RealTime()
    if delay > 0 then MODULE:Timer("Send", delay, 1, dispatch) else dispatch() end
end

local function receive()
    local kind, number = net.ReadUInt(8), net.ReadUInt(32)
    local first, choice = net.ReadString(), net.ReadString()
    if kind == RESULT then
        if request and request.serial == number then resolve(first ~= "" and first or nil) end
        return
    end
    if kind ~= INSPECT then return end
    local id = MODULE:ParseID(first)
    if waiting[id] and waiting[id].review == number and RealTime() < waiting[id].expires then return end
    loadModels(id, function(models, reason, source)
        if not models then return send(nil, REVIEW, number, reason) end
        local ply = LocalPlayer()
        local path = IsValid(ply) and ply:IsListenServerHost() and archivePath(id, source)
        send(nil, REVIEW, number, "", table.concat(models, "|"), path)
    end)
    if waiting[id] then waiting[id].review = number end
end

--- Checks the server cache before mounting a pack locally. Replaces a pending request. Client only. Returns nothing.
---@param source string # Decimal Workshop ID or item link.
---@param callback fun(paths: string[]?, reason: string?) # Receives a sorted copy or nil and a failure code, including cancelled.
function MODULE:List(source, callback)
    local id = self:ParseID(source)
    submit(id, "list", function(ok, reason)
        if not ok then return callback(nil, reason) end
        loadModels(id, function(models, failure)
            callback(models and table.Copy(models), failure)
        end)
    end)
end

--- Requests a model for the local player, replacing a pending choice. Client only. Returns nothing.
---@param source string # Decimal Workshop ID or item link.
---@param choice? integer|string # One-based list index or exact model path. Defaults to the first model.
---@param callback? fun(accepted: boolean, reason: string?) # Optional server result. False includes a rejection code or cancelled.
function MODULE:Request(source, choice, callback)
    submit(self:ParseID(source), choice ~= "list" and tostring(choice or 1), callback)
end

--- Cancels a pending local choice and asks the server to clear it. Client only. Returns nothing.
function MODULE:RequestReset()
    resolve("cancelled")
    send(nil, REQUEST, serial(), "", "reset")
end

-- A new mesh may use different bone indices. Let the animation pass choose its
-- sequence before building the skeleton, or rebuild it here for a late model change.
local function setAppearance(ply, path, animating)
    ply:InvalidateBoneCache()
    ply:SetModel(path)
    ply:InvalidateBoneCache()
    if not animating and ply:Alive() and not ply:IsDormant() then ply:SetupBones() end
end

local function restore(ply)
    local current = appearances[ply]
    appearances[ply] = nil
    if current and current.original and IsValid(ply) and ply:GetModel() == current.path then
        setAppearance(ply, current.original)
    end
end

local function synchronize(ply, value)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    local id, path = unpackSelection(value or "")
    local current = appearances[ply]
    if id and current and current.value == value then return end
    restore(ply)
    if not id then return end

    local selection = { value = value }
    appearances[ply] = selection
    loadPack(id, function(pack, reason)
        if appearances[ply] ~= selection or not IsValid(ply) then return end
        if not pack or not archive:Supports(pack, path) then
            appearances[ply] = nil
            BW.Log.warn("[WorkshopModels]", "Cannot display", id, path, reason or "missing model")
            return
        end
        selection.path = path
    end)
end

local function apply(ply, current, animating)
    if not current.path or not ply:Alive() or ply:IsDormant() then return end
    local model = ply:GetModel()
    -- Even setting the same model can restart the player at the reference pose.
    if not model or model == "" or model == current.path then return end

    setAppearance(ply, current.path, animating)
    if BW.Config.Debug and ply == LocalPlayer() and not current.original then
        BW.Log.debug("[WorkshopModels] Local model", model, "->", ply:GetModel(), "requested", current.path)
    end
    -- A respawn or full update can change the model we must restore on unequip.
    current.original = model
end

local function prepareModels()
    -- Catch a network correction before the renderer takes its snapshot, never mid-draw.
    for ply, current in pairs(appearances) do
        if IsValid(ply) then apply(ply, current, false) end
    end
end

local function synchronizePlayers()
    for _, ply in ipairs(player.GetAll()) do synchronize(ply, ply:GetNW2String(key, "")) end
end

--- Restores the initial snapshot and tracks changed NW2 values, including players entering PVS. Client only. Returns nothing.
function MODULE:Init()
    archive = assert(BW.Loader.Modules.workshoparchive)
    channel, receiver = BW.Config.WorkshopModels.Message, receive
    net.Receive(channel, receiver)
    self.State.cache = self.State.cache or {}
    self.State.bytes = self.State.bytes or 0
    self:Hook("EntityNetworkedVarChanged", function(_, ent, name, _, value)
        if name == key then synchronize(ent, value) end
    end)
    self:Hook("EntityRemoved", function(_, ent) appearances[ent] = nil end)
    self:Hook("InitPostEntity", synchronizePlayers)
    self:Hook("OnReloaded", synchronizePlayers)
    self:Hook("CalcMainActivity", function(_, ply)
        local current = appearances[ply]
        if current then apply(ply, current, true) end
    end)
    self:Hook("PreRender", prepareModels)
    if IsValid(LocalPlayer()) then synchronizePlayers() end
end

--- Drops pending callbacks and restores any models still owned by this module. Client only. Returns nothing.
function MODULE:Shutdown()
    waiting, request = {}, nil
    unbind()
    for ply in pairs(appearances) do restore(ply) end
end
