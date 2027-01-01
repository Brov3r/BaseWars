---@class BWAchievementCatalog : BWModule # Server catalog of validated goals, personal draw options and calendar days.
---@field Index table<string, table> # Validated goals by immutable ID.
---@field Rows table[] # Ordered goals visible to the editor.
---@field Pools table<string, string[]> # Available IDs grouped by daily mission.
---@field Settings table # Validated calendar and reset settings.
---@field Version integer # Revision used for optimistic editor updates.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE
MODULE.Name = "Achievement Catalog"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "database", "admin", "achievementdefs", "spawnrestrictions" }

local db, defs, defaults, overrides
local maxRows = 600

local function integer(value, low, high)
    return type(value) == "number" and value % 1 == 0 and value >= low and value <= high
end

local function validSchedule(settings)
    if type(settings) ~= "table" then return false end
    for _, key in ipairs(defs.Switches) do
        if type(settings[key]) ~= "boolean" then return false end
    end
    for key, range in pairs(defs.Limits) do
        if not integer(settings[key], range[1], range[2]) then return false end
    end
    return true
end

local function valid(id, row)
    if id == "settings" then return validSchedule(row) end
    if type(row) ~= "table" or row.id ~= id or #id > 48 or not id:match("^[a-z][a-z0-9_]*$") then return false end
    local base = defaults[id]
    if base then
        if row.kind ~= base.kind or row.action ~= base.action then return false end
    elseif not id:match("^custom_%d+$") then return false end
    if type(row.title) ~= "string" or #row.title > 72 or row.title:find("[%c<>]") or not utf8.len(row.title)
        or type(row.enabled) ~= "boolean" or not integer(row.target, 1, 1000000000)
        or not integer(row.money, 0, 1000000000) or not integer(row.exp, 0, 10000000)
        or not integer(row.coins, 0, 1000000) or row.money + row.exp + row.coins == 0 then return false end
    if row.kind == "Login" then
        return base ~= nil and row.target == base.target and row.enabled and row.title == ""
    end
    local cfg = BW.Config.Achievements
    if row.kind == "Daily" then
        local pair = cfg.Missions[row.action]
        return pair and integer(row.target, 1, cfg.Objectives[pair.First].Max)
            and integer(row.extra, 1, cfg.Objectives[pair.Second].Max)
    end
    return row.kind == "Lifetime" and cfg.Tracks[row.action] ~= nil
end

local function define(cfg)
    defaults = { settings = cfg.Settings }
    assert(validSchedule(cfg.Settings), "Invalid achievement schedule")
    local function series(kind, action, list)
        local offset = kind == "Daily" and 1 or 0
        for i, tuple in ipairs(list) do
            local id = kind:lower() .. "_" .. action .. "_" .. (tuple.ID or i)
            assert(not defaults[id], "Duplicate achievement " .. id)
            defaults[id] = { id = id, kind = kind, action = action, title = "", enabled = tuple.Enabled ~= false,
                target = tuple[1], extra = offset == 1 and tuple[2] or nil,
                money = tuple[2 + offset], exp = tuple[3 + offset], coins = tuple[4 + offset] }
            assert(valid(id, defaults[id]), "Invalid achievement " .. id)
        end
    end
    for action, track in pairs(cfg.Tracks) do
        assert(track.Icon:match("^[a-z0-9_]+$") and BW.Config.Text.Achievements.Actions[action], "Invalid activity " .. action)
        series("Lifetime", action, track)
    end
    local text = BW.Config.Text.Achievements
    for action, pair in pairs(cfg.Missions) do
        assert(text.Missions[action] and pair.First ~= pair.Second and text.Objectives[pair.First]
            and text.Objectives[pair.Second] and cfg.Objectives[pair.First] and cfg.Objectives[pair.Second],
            "Invalid daily mission " .. action)
        series("Daily", action, pair)
    end
    for day = 1, 31 do
        local tuple, id = cfg.Days[day] or cfg.DefaultDay, "login_" .. day
        defaults[id] = { id = id, kind = "Login", action = "", title = "", enabled = true, target = day,
            money = tuple[1], exp = tuple[2], coins = tuple[3] }
        assert(valid(id, defaults[id]), "Invalid calendar day " .. day)
    end
end

local function sortRows(a, b)
    if a.action ~= b.action then return a.action < b.action end
    if a.target ~= b.target then return a.target < b.target end
    return a.id < b.id
end

local function rebuild(self)
    local rows, index, pools, goals, days = {}, {}, {}, {}, {}
    local function add(id, row)
        if id == "settings" then return end
        row.custom = overrides[id] ~= nil
        row.created = defaults[id] == nil
        rows[#rows + 1], index[id] = row, row
        local shop = BW.Config.Cosmetics
        row.active = row.enabled and (row.money + row.exp > 0 or shop.Enabled and shop.Shop.Enabled)
        if not row.active then return end
        if row.kind == "Daily" then
            local pool = pools[row.action] or {}
            pool[#pool + 1] = id
            pools[row.action] = pool
        elseif row.kind == "Lifetime" then
            local group = goals[row.action] or {}
            group[#group + 1] = row
            goals[row.action] = group
        else
            days[row.target] = row
        end
    end
    for id, row in pairs(defaults) do add(id, overrides[id] or row) end
    for id, row in pairs(overrides) do
        if not defaults[id] then add(id, row) end
    end
    assert(#rows <= maxRows, "Achievement catalog exceeds " .. maxRows .. " rows")
    table.sort(rows, sortRows)
    self.Settings = overrides.settings or defaults.settings
    self.Rows, self.Index, self.Goals, self.Days, self.Pools = rows, index, goals, days, pools
    self.State.version = (self.State.version or 0) % 4294967295 + 1
    self.Version = self.State.version
    self.CustomSchedule = overrides.settings ~= nil
end

local checkedModels, cached

-- Role access is personal. Model validity is shared by everyone drawing from the same prop list.
local function available(ply)
    local modules = BW.Loader.Modules
    local limits = { models = 0, heavy = 0, light = 0 }
    local maximum = GetConVar("sbox_maxprops")
    if BW.IsBuildBanned(ply) or not modules.spawnrestrictions:IsAllowed(BW.RoleID(ply), "Tabs", "props", true)
        or maximum and maximum:GetInt() == 0 then return limits end
    local models = modules.prophealth:Models()
    if checkedModels == models then return table.Copy(cached) end
    local seen = {}
    for _, entry in ipairs(models) do
        local model = entry.Model:lower()
        if not seen[model] and util.IsValidModel(model) and util.IsValidProp(model) then
            seen[model] = true
            limits.models = limits.models + 1
            local hp = modules.prophealth:Settings(entry.Model)
            if hp < 100 then limits.light = nil end
            if hp >= 150 then limits.heavy = nil end
        end
    end
    checkedModels, cached = models, table.Copy(limits)
    return limits
end

--- Chooses one variant per mission and alternates types while they are available. Server only.
---@param ply Player # Authenticated player whose current role determines access to building tasks.
---@return string[] ids # Personal task IDs, possibly fewer than requested when the pool is small.
function MODULE:Draw(ply)
    local limits, selected = available(ply), {}
    local groups = { Movement = {}, Building = {}, Mixed = {} }
    local cfg = BW.Config.Achievements
    local physgun = table.HasValue(BW.Config.Loadout.Weapons, "weapon_physgun")
    if not physgun then limits.raise, limits.move, limits.freeze = 0, 0, 0 end
    for key, ids in pairs(self.Pools) do
        local pair, group = cfg.Missions[key], defs:Group(key)
        if group == "Movement" or limits.models > 0 then
            local options = {}
            for _, id in ipairs(ids) do
                local row = self.Index[id]
                if row.target <= (limits[pair.First] or math.huge) and row.extra <= (limits[pair.Second] or math.huge) then
                    options[#options + 1] = id
                end
            end
            if #options > 0 then table.insert(groups[group], options) end
        end
    end
    local order, used = { "Movement", "Building", "Mixed" }, {}
    while #selected < self.Settings.Count do
        local before = #selected
        for _, name in ipairs(order) do
            local pool = groups[name]
            if #pool > 0 then
                local fresh = {}
                for i, options in ipairs(pool) do
                    local pair = cfg.Missions[self.Index[options[1]].action]
                    if not used[pair.First] and not used[pair.Second] then fresh[#fresh + 1] = i end
                end
                local index = #fresh > 0 and fresh[math.random(#fresh)] or math.random(#pool)
                local options = table.remove(pool, index)
                local id = options[math.random(#options)]
                local pair = cfg.Missions[self.Index[id].action]
                used[pair.First], used[pair.Second] = true, true
                selected[#selected + 1] = id
                if #selected == self.Settings.Count then break end
            end
        end
        if #selected == before then break end
    end
    return selected
end

local function schedule(args)
    local result = {}
    for i, key in ipairs(defs.Switches) do
        if args[i] ~= "1" and args[i] ~= "0" then return end
        result[key] = args[i] == "1"
    end
    for i, key in ipairs(defs.Numbers) do result[key] = tonumber(args[#defs.Switches + i]) end
    return result
end

--- Applies one validated editor operation and retains the original config for resets. Server only.
---@param ply Player # Authenticated staff member, checked again for server.edit.
---@param version integer # Revision of the catalog on which the edit was based.
---@param op string # Schedule, save or reset operation from the private editor.
---@param args string[] # Bounded form fields decoded in wire order.
---@return boolean saved # False on conflict, invalid values, insufficient rights or SQL failure.
---@return string message # Localized result for the editor.
function MODULE:Edit(ply, version, op, args)
    local t, admin = BW.TextFor(ply), BW.Loader.Modules.admin
    --- Server modules resolve the permission authority for this realm.
    ---@cast admin BWServerAdmin
    local labels = t.Achievements.Editor
    if not admin:Can(ply, "server.edit") or BW.IsJailed(ply) then return false, t.Admin.Denied end
    if version ~= self.Version then return false, labels.Conflict end
    local id, row = args[1], nil
    if op == "reset" then
        if not defaults[id] or not overrides[id] then return false, labels.Invalid end
        if not db:Query("DELETE FROM bw_achievement_settings WHERE id=?", { id }) then return false, t.Rewards.Failure end
    else
        if op == "schedule" then
            id, row = "settings", schedule(args)
        elseif op == "save" then
            if id == "" then
                if #self.Rows >= maxRows then return false, labels.Invalid end
                local n = 1
                while self.Index["custom_" .. n] do n = n + 1 end
                id = "custom_" .. n
            else
                local before = self.Index[id]
                if not before or before.kind ~= args[2] or before.action ~= args[3] then return false, labels.Invalid end
            end
            if args[8] ~= "0" and args[8] ~= "1" then return false, labels.Invalid end
            row = { id = id, kind = args[2], action = args[3], target = tonumber(args[4]), money = tonumber(args[5]),
                exp = tonumber(args[6]), coins = tonumber(args[7]), enabled = args[8] == "1", title = string.Trim(args[9]) }
            if row.kind == "Daily" then row.extra = tonumber(args[10]) end
        else
            return false, labels.Invalid
        end
        if not row or not valid(id, row) then return false, labels.Invalid end
        if not db:Query("INSERT OR REPLACE INTO bw_achievement_settings(id,data) VALUES(?,?)",
            { id, util.TableToJSON(row) }) then return false, t.Rewards.Failure end
    end
    overrides[id] = row
    rebuild(self)
    admin:Log("admin", ply, nil, string.Interpolate(BW.Config.Text.Achievements.Editor.Changed, { id = id }))
    return true, t.Admin.Saved
end

--- Loads configuration first, then verified stored overrides. Server only. Returns nothing.
function MODULE:Init()
    local cfg = BW.Config.Achievements
    if not cfg.Enabled then return end
    db, defs = BW.Loader.Modules.database, BW.Loader.Modules.achievementdefs
    define(cfg)
    overrides = {}
    assert(db:Query("CREATE TABLE IF NOT EXISTS bw_achievement_settings(id TEXT PRIMARY KEY, data TEXT NOT NULL)"))
    for _, item in ipairs(assert(db:Query("SELECT id,data FROM bw_achievement_settings"))) do
        local row = util.JSONToTable(item.data, false, true)
        if valid(item.id, row) then
            overrides[item.id] = row
        else
            BW.Log.warn("[Achievements]", "Ignored invalid override", item.id)
        end
    end
    rebuild(self)
end
