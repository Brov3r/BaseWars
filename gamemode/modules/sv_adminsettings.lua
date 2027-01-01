---@class BWAdminSettings : BWModule # Server-owned gameplay settings.
local MODULE = MODULE
MODULE.Name = "Server Settings"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "admin", "movement" }

local db, admin, options, stored
local function validate(entry, value)
    local n = tonumber(value)
    if not n or n % 1 ~= 0 or n < entry.min or n > entry.max then return end
    if entry.check and not entry.check(n) then return end
    return n
end

--- Exposes one validated numeric or toggle setting to authorized admins. Server only.
---@param id string # Unique stable lowercase key, also used to persist the override.
---@param spec table # Label, Min, Max, Get and Set callbacks. Optional Check rejects cross-field conflicts.
---@return function remove # Restores the original value and unregisters this setting on extension shutdown.
function MODULE:Register(id, spec)
    assert(id:match("^[a-z][a-z0-9_]*$") and not options[id], "Invalid setting " .. id)
    local entry = { label = spec.Label, min = spec.Min, max = spec.Max, get = spec.Get,
        set = spec.Set, check = spec.Check, initial = spec.Get(), group = spec.Group or "BaseWars" }
    options[id] = entry
    if stored[id] then
        local n = validate(entry, stored[id])
        if n then
            entry.set(n)
            entry.applied = n
        else
            BW.Log.warn("[Admin Settings]", "Ignored invalid setting", id)
        end
    end
    return function()
        if options[id] ~= entry then return end
        if entry.applied and entry.get() == entry.applied then entry.set(entry.initial) end
        options[id] = nil
    end
end

--- Reads a fresh settings form. Server only.
---@param ply Player # Authenticated editor.
---@return table? values # Current values and limits, nil if unauthorized.
function MODULE:List(ply)
    if not admin:Can(ply, "server.edit") then return end
    local result, text = {}, BW.TextFor(ply)
    for id, entry in pairs(options) do
        local tool = text.BuildTools.Modes[id]
        local label = tool and string.Interpolate(text.BuildTools.Setting, tool) or text.Admin.Options[id]
        result[id] = { label = label or entry.label, group = entry.group, min = entry.min, max = entry.max,
            value = entry.applied or entry.get(), custom = entry.applied ~= nil }
    end
    return result
end

--- Applies one allowlisted override after persisting it. Server only.
---@param ply Player # Authenticated editor.
---@param id string # Registered setting ID, never a console line.
---@param value string # Decimal integer, or an empty string to reset.
---@return boolean saved # False for invalid values, denied access or failed persistence.
function MODULE:Change(ply, id, value)
    local entry = options[id]
    if not entry or not admin:Can(ply, "server.edit") then return false end
    local reset = value == ""
    local n = validate(entry, reset and entry.initial or value)
    if not n then return false end
    local before = entry.get()
    if reset then
        if not db:Query("DELETE FROM bw_admin_settings WHERE id=?", { id }) then return false end
    elseif not db:Query("INSERT OR REPLACE INTO bw_admin_settings(id,value) VALUES(?,?)", { id, n }) then return false end
    entry.set(n)
    entry.applied = n
    if reset then entry.applied = nil end
    -- Hot-reloaded extensions register again without reopening the settings table.
    stored[id] = entry.applied
    admin:Log("admin", ply, nil, string.Interpolate(BW.Config.Text.Admin.ChangedSetting,
        { option = entry.label, before = before, after = n }))
    local gateway = BW.Loader.Modules.adminnet
    if gateway then gateway:PublishSetting(id, n) end
    return true
end

local function movement()
    local mod = BW.Loader.Modules.movement
    if not mod then return end
    for _, ply in player.Iterator() do mod:ApplyMovement(ply, BW.Loader.Modules.effects) end
end

local function registerConfig(mod, labels)
    local c = BW.Config
    local function field(id, section, key, min, max, check, update)
        local toggle = type(section[key]) == "boolean"
        mod:Register(id, {
            Label = labels[id], Min = min or 0, Max = max or 1, Check = check,
            Get = function()
                if toggle then return section[key] and 1 or 0 end
                return section[key]
            end,
            Set = function(n)
                if toggle then section[key] = n == 1 else section[key] = n end
                if update then update() end
            end
        })
    end
    field("voice", c.VoiceChat, "Enabled")
    field("radius", c.VoiceChat, "MaxDist", 0, 100000)
    field("spatial", c.VoiceChat, "Spatial")
    local shield = c.SpawnProtection
    field("protection", shield, "Enabled")
    field("duration", shield, "Duration", 0, 3600)
    field("weapon", shield, "EndOnWeapon")
    field("purchase", shield, "EndOnPurchase")
    field("faction", shield, "EndOnFaction")
    field("refunds", c.Shop, "RefundsEnabled")
    local drops, payday = c.Economy.DeathDrops, c.Economy.Payday
    field("money", drops, "Money")
    field("weapons", drops, "Weapons")
    field("percent", drops, "MoneyPercent", 0, 100)
    field("balance", drops, "MinBalance", 0, 1000000000)
    field("maxdrop", c.Economy, "MaxDropAmount", 1, 1000000000)
    field("karma", payday, "Karma", 0, 100)
    local function minimum()
        field("minimum", payday, "Min", 1, 1000000000, function(n) return n <= payday.Max - 2 end)
    end
    if not stored.minimum or stored.minimum <= payday.Max - 2 then minimum() end
    field("maximum", payday, "Max", 3, 1000000000, function(n) return n >= payday.Min + 2 end)
    if not options.minimum then minimum() end
    field("bunnyhop", c.Movement, "BunnyHop")
    field("fall", c.Movement.FallDamage, "Enabled")
    field("damage", c.Movement.FallDamage, "ReferenceDamage", 0, 10000)
    field("jump", c.Movement, "JumpPower", 1, 1500, nil, movement)
    for id, key in pairs({ walk = "Walk", run = "Run", slow = "SlowWalk", ladder = "Ladder" }) do
        field(id, c.Movement.Speeds, key, 7, 2000, nil, movement)
    end
end

--- Loads only registered settings, with explicit bounds for every server ConVar. Server only. Returns nothing.
function MODULE:Init()
    options, stored = {}, {}
    if not BW.Config.Admin.Enabled then return end
    db, admin = BW.Loader.Modules.database, BW.Loader.Modules.admin
    assert(db:Query("CREATE TABLE IF NOT EXISTS bw_admin_settings(id TEXT PRIMARY KEY, value INTEGER NOT NULL)"))
    for _, row in ipairs(assert(db:Query("SELECT id,value FROM bw_admin_settings"))) do stored[row.id] = row.value end
    local labels = BW.Config.Text.Admin.Options
    local function convar(id, min, max)
        local cv = GetConVar(id)
        if not cv then return end
        self:Register(id, {
            Label = labels[id], Min = min or 0, Max = max or 1, Group = "GMod",
            Get = function() return cv:GetInt() end,
            Set = function(n) RunConsoleCommand(id, tostring(n)) end
        })
    end
    convar("sv_gravity", 0, 5000)
    convar("sv_friction", 0, 100)
    convar("sv_maxvelocity", 100, 100000)
    convar("sv_alltalk", 0, 2)
    convar("sbox_maxprops", 0, 2000)
    convar("sbox_maxragdolls", 0, 100)
    convar("sbox_maxvehicles", 0, 100)
    convar("sbox_maxnpcs", 0, 300)
    convar("sbox_maxsents", 0, 500)
    convar("sbox_noclip")
    convar("sbox_godmode")
    convar("sbox_playershurtplayers")
    registerConfig(self, labels)
end

--- Restores the config in place for consumers holding references across reloads. Server only. Returns nothing.
function MODULE:Shutdown()
    for _, entry in pairs(options) do
        if entry.applied and entry.get() == entry.applied then entry.set(entry.initial) end
    end
end
