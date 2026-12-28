---@class BWPlayerData : BWModule # Read-only client cache for fields sent by the server.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Player Data"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "bigint" }

local installed = {}
local meta, fields, big, cache, channel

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

local function receive()
    local id = net.ReadUInt(16)
    local key = net.ReadString()
    local raw = net.ReadString()
    local field = fields[key]
    if not field or not field.Sync then return end

    local value
    if field.Type == "BigInt" then
        value = big.Normalize(raw)
    elseif field.Type == "BOOLEAN" then
        value = raw == "1"
    elseif field.Type == "TEXT" then
        value = raw
    else
        value = tonumber(raw)
    end
    cache[id] = cache[id] or {}
    cache[id][key] = value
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
    channel = BW.Config.Database.Sync.Message
    big = BW.Loader.Modules.bigint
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
