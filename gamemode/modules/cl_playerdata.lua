---@class BWPlayerData : BWModule # Read-only client cache for fields sent by the server.
---@field ExpRevision integer # Local XP snapshots received, including level-ups that leave the same XP remainder.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Player Data"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "bigint" }

local installed = {}
local meta, fields, big, cache, channel
local keys, layout, width

local function read(ply, key)
    if not IsValid(ply) then return nil end
    -- A config refresh can change scoreboard visibility without reinstalling player methods.
    local field = BW.Config.Database.Tables.Profile.Fields[key]
    if not field or not field.Sync or (field.Sync == "private" and ply ~= LocalPlayer()) then return nil end
    local values = cache[ply:UserID()]
    if values then return values[key] end
end

local function has(ply, key, amount)
    local current = read(ply, key)
    if current == nil then return false end
    if fields[key].Type == "BigInt" then
        amount = big.Normalize(amount)
        return amount ~= nil and big.Compare(amount, 0) >= 0 and big.Compare(current, amount) >= 0
    end
    if type(amount) ~= "number" or amount < 0 then return false end
    if fields[key].Type == "INTEGER" and amount % 1 ~= 0 then return false end
    return current >= amount
end

local function decode(field, raw)
    if field.Type == "BigInt" then return big.Normalize(raw) end
    if field.Type == "TEXT" then return raw end
    if field.Type == "BOOLEAN" then
        if raw == "0" or raw == "1" then return raw == "1" end
        return
    end
    return tonumber(raw)
end

local function receive(bits)
    if bits < 32 or bits % 8 ~= 0 or net.ReadUInt(32) ~= layout then return end
    local remaining, rows = bits - 32, {}
    -- Stage the complete message so a missing terminator cannot leave half a profile in the HUD.
    while remaining > 0 do
        if remaining < 16 + width * 2 + 8 then return end
        local id = net.ReadUInt(16)
        if rows[id] then return end
        local row = {}
        rows[id] = row
        remaining = remaining - 16
        while true do
            if remaining < width then return end
            local index = net.ReadUInt(width)
            remaining = remaining - width
            if index == 0 then break end
            local key = keys[index]
            if not key or row[key] ~= nil or remaining < width + 8 then return end
            local raw = net.ReadString()
            remaining = remaining - (#raw + 1) * 8
            if remaining < width then return end
            row[key] = decode(fields[key], raw)
            if row[key] == nil then return end
        end
        if not next(row) then return end
    end
    for id, row in pairs(rows) do
        local values = cache[id] or {}
        for key, value in pairs(row) do values[key] = value end
        cache[id] = values
        -- A level edit alone sends no Exp field, unlike a reward with the same XP remainder.
        if row.Exp ~= nil then
            local ply = LocalPlayer()
            if IsValid(ply) and id == ply:UserID() then MODULE.ExpRevision = MODULE.ExpRevision + 1 end
        end
    end
end

local function install(key, method)
    local name = method .. (fields[key].MethodSuffix or key)
    assert(meta[name] == nil, "Player method already exists: " .. name)
    if method == "Get" then
        installed[name] = function(ply) return read(ply, key) end
    else
        installed[name] = function(ply, amount) return has(ply, key, amount) end
    end
    meta[name] = installed[name]
end

--- Exposes configured client readers and accepts server snapshots. Client only. Returns nothing.
function MODULE:Init()
    local profile = BW.Config.Database.Tables.Profile
    meta = assert(FindMetaTable(profile.Metatable))
    fields = profile.Fields
    keys, layout, width = BW.ProfileSyncLayout()
    channel = BW.Config.Database.Sync.Message
    big = BW.Loader.Modules.bigint
    self.ExpRevision = 0
    self.State.values = self.State.values or {}
    cache = self.State.values

    for key, field in pairs(fields) do
        if field.Sync == "private" or field.Sync == "public" then
            for _, method in ipairs(field.Methods or BW.Config.Database.DefaultMethods) do
                if method == "Get" or method == "Has" then install(key, method) end
            end
        end
    end

    -- A snapshot can arrive before LocalPlayer is valid. User IDs need no entity lookup.
    net.Receive(channel, receive)
    self:Hook("EntityRemoved", function(_, ent, fullUpdate)
        if not fullUpdate and ent:IsPlayer() then cache[ent:UserID()] = nil end
    end)
end

--- Releases owned readers while retaining cached values across reloads. Client only. Returns nothing.
function MODULE:Shutdown()
    for name, fn in pairs(installed) do
        if meta[name] == fn then meta[name] = nil end
        installed[name] = nil
    end
    if channel then net.Receive(channel, function() end) end
end
