---@class BWEffectModifier # One conditional contribution to a numeric stat or ability score.
---@field Stat string # Stat to modify. MoveSpeed contributes to all four movement speeds.
---@field Add? number # Flat adjustment before scaling, default zero. Negative values reduce the stat.
---@field Multiply? number # Nonnegative factor, default one. Zero suppresses the entire result.
---@field Skill? boolean # Include this modifier in the skill-only limits before applying independent buffs.
---@field Targets? table<string, boolean> # Allowed categories or entity classes. Omit for unrestricted use.
---@field When? fun(owner: Player, other: Entity?, context: any): boolean # Optional read-only server condition evaluated at use time.

---@class BWEffectOptions # Lifetime and source of a grant to one connected player.
---@field Source? string # Independent slot, defaulting to the effect ID. Reusing the slot replaces its grant.
---@field Duration? number # Positive game seconds. Omit to persist until removed, including across reconnects.
---@field KeepOnDeath? boolean # Timed grants normally end on death. True keeps the original deadline.
---@field Debuff? boolean # Set true to allow Emergency Recovery to cleanse this timed effect.

---@class BWEffects : BWModule # Server authority for permanent and timed player effects.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Effects"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "database", "ownership", "propprotection", "movement" }

---@type BWDatabase # Binds SQLite parameters and reports query failures.
local database
---@type BWOwnership # Resolves authenticated accounts and temporary bot identities.
local ownership
---@type BWPropProtection # Uses the same physical prop classes as the permission system.
local props
---@type BWMovement # Reapplies speeds from the current configuration when grants change.
local movement
---@type table<string, BWEffectModifier[]> # Last validated definitions indexed by stable effect ID.
local definitions
local registered = {}
local speeds = { "SlowWalkSpeed", "WalkSpeed", "RunSpeed", "LadderClimbSpeed" }
local schema = [[CREATE TABLE IF NOT EXISTS bw_effects (
    owner TEXT NOT NULL, source TEXT NOT NULL, effect TEXT NOT NULL,
    PRIMARY KEY (owner, source)
)]]
local selectRows = "SELECT source, effect FROM bw_effects WHERE owner = ?"
local saveRow = "INSERT OR REPLACE INTO bw_effects (owner, source, effect) VALUES (?, ?, ?)"
local removeRow = "DELETE FROM bw_effects WHERE owner = ? AND source = ?"

local function validName(name)
    return type(name) == "string" and name:find("%S") and not name:find("%z")
end

local function finite(value)
    return type(value) == "number" and math.abs(value) < math.huge
end

local function validate(catalog)
    for id, rules in pairs(catalog) do
        assert(validName(id) and type(rules) == "table" and #rules > 0, "Invalid effect " .. tostring(id))
        local count = 0
        for i, rule in pairs(rules) do
            count = count + 1
            assert(type(i) == "number" and i >= 1 and i <= #rules and i % 1 == 0
                and type(rule) == "table" and validName(rule.Stat), "Invalid modifier in " .. id)
            assert(rule.Add ~= nil or rule.Multiply ~= nil, "Missing Add or Multiply in " .. id)
            assert(rule.Add == nil or finite(rule.Add), "Invalid Add in " .. id)
            assert(rule.Multiply == nil or (finite(rule.Multiply) and rule.Multiply >= 0), "Invalid Multiply in " .. id)
            assert(rule.When == nil or type(rule.When) == "function", "Invalid When in " .. id)
            if rule.Targets ~= nil then
                assert(type(rule.Targets) == "table", "Invalid Targets in " .. id)
                for name, enabled in pairs(rule.Targets) do
                    assert(validName(name) and type(enabled) == "boolean", "Invalid target in " .. id)
                end
            end
        end
        assert(count == #rules, "Missing modifier in " .. id)
    end
    return catalog
end

local function category(ply, other)
    if not IsValid(other) or other:IsWorld() then return "World" end
    if other == ply then return "Self" end
    if other:IsPlayer() then return "Player" end
    if other:IsNPC() then return "NPC" end
    if other:IsNextBot() then return "NextBot" end
    if props:IsProp(other) then return "Prop" end
    if other:IsVehicle() then return "Vehicle" end
    return "Entity"
end

local function index(stats, name, rule)
    local list = stats[name]
    if not list then
        list = {}
        stats[name] = list
    end
    list[#list + 1] = rule
end

local function modifiesMovement(stats)
    return stats and (stats.SlowWalkSpeed or stats.WalkSpeed or stats.RunSpeed or stats.LadderClimbSpeed
        or stats.CrouchedWalkSpeed or stats.JumpPower)
end

-- Rebuild on changes, never by scanning every grant for each hit. Keep unknown IDs dormant
-- so a temporarily missing definition cannot erase someone's permanent perk.
local function rebuild(mod, ply, state, died)
    local now, stats, deadline = CurTime(), {}, nil
    local runtime = BW.Loader.Modules.skillstate
    local session = runtime and runtime.State[ply]
    for source, grant in pairs(state.sources) do
        local expires = grant.expires
        if expires and (expires <= now or (died and not grant.keep)) then
            state.sources[source] = nil
        else
            if expires and (not deadline or expires < deadline) then deadline = expires end
            local rules = registered[grant.id] or definitions[grant.id]
            if rules and (not rules[1].Skill or (session and not session.paused)) then
                for _, rule in ipairs(rules) do
                    if rule.Stat == "MoveSpeed" then
                        for _, name in ipairs(speeds) do index(stats, name, rule) end
                    end
                    index(stats, rule.Stat, rule)
                end
            end
        end
    end
    -- Removing the last speed modifier also needs a reset. Combat-only grants can skip the setters.
    local updateMovement = modifiesMovement(state.stats) or modifiesMovement(stats)
    state.stats, state.deadline = stats, deadline
    if updateMovement then movement:ApplyMovement(ply, mod) end
end

-- A hit or a skill check can precede the player's next movement command.
local function current(mod, ply)
    local state = mod.State[ply]
    if not state or not state.key or not IsValid(ply) then return end
    if state.deadline and state.deadline <= CurTime() then rebuild(mod, ply, state) end
    return state
end

local function attach(mod, ply)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    local state = mod.State[ply]
    if not state then
        state = {}
        mod.State[ply] = state
    end
    if state.key then return current(mod, ply) end
    if state.retry and state.retry > CurTime() then return end
    local key = ownership:GetKey(ply)
    if not key then return end
    local rows = ply:IsBot() and {} or database:Query(selectRows, { key })
    if not rows then
        state.retry = CurTime() + BW.Config.Database.RetryInterval
        return
    end
    state.key, state.sources = key, {}
    for _, row in ipairs(rows) do state.sources[row.source] = { id = row.effect } end
    rebuild(mod, ply, state)
    return state
end

--- Attaches a module's generated definitions or releases the same table on shutdown. Server only. Returns nothing.
---@param catalog table<string, BWEffectModifier[]> # Unique effect IDs and rules owned by the calling module.
---@param enabled boolean # True to register, false to leave saved grants dormant until the owner returns.
function MODULE:SetCatalog(catalog, enabled)
    if enabled then
        validate(catalog)
        for id in pairs(catalog) do
            assert(not registered[id] and not definitions[id], "Duplicate effect " .. id)
        end
    end
    for id, rules in pairs(catalog) do
        if enabled then
            registered[id] = rules
        elseif registered[id] == rules then
            registered[id] = nil
        end
    end
    for ply in pairs(self.State) do self:Refresh(ply) end
end

--- Checks whether permanent effects are available for this life. Server only.
---@param ply Player # Player who may still be authenticating.
---@return boolean ready # False before the initial SQLite read succeeds.
function MODULE:IsReady(ply)
    local state = self.State[ply]
    return state ~= nil and state.key ~= nil and IsValid(ply)
end

--- Reads saved grants for a single feature without exposing mutable session data. Server only.
---@param ply Player # Authenticated player whose grants should be read.
---@param prefix string # Literal beginning of each source key, including its namespace separator.
---@return table<string, string>? grants # Effect IDs by source, empty for no grants or nil while unavailable.
function MODULE:SavedSources(ply, prefix)
    local state = attach(self, ply)
    if not state then return nil end
    local grants = {}
    for source, grant in pairs(state.sources) do
        if not grant.expires and source:sub(1, #prefix) == prefix then grants[source] = grant.id end
    end
    return grants
end

--- Refunds all or selected permanent grants and commits the matching receipt atomically. Server only.
---@param ply Player # Authenticated account paying for the reset.
---@param prefix string # Nonempty feature namespace.
---@param price integer # Nonnegative fee in whole currency units.
---@param reason string # Audit label recorded with the payment.
---@param selection? table<string, boolean> # Optional exact sources within the prefix, omitted for a full reset.
---@param receipt? fun(store: BWDatabase): boolean # Optional loadout update inside the same transaction.
---@return boolean cleared # False on invalid input, insufficient funds or a failed database transaction.
---@return string? err # Failure reason or nil after both payment and removal commit.
function MODULE:ResetPaid(ply, prefix, price, reason, selection, receipt)
    local state = attach(self, ply)
    if not state or not validName(prefix) or not finite(price) or price < 0 or price % 1 ~= 0 then
        return false, "Invalid reset"
    end
    local saved = self:SavedSources(ply, prefix)
    if not saved then return false, "Effects unavailable" end
    local count = 0
    for key in pairs(saved) do
        if selection and not selection[key] then saved[key] = nil else count = count + 1 end
    end
    if count == 0 then return false, "No grants to reset" end
    local function clear(store)
        if selection then
            for key, id in pairs(saved) do
                if not store:Query("DELETE FROM bw_effects WHERE owner = ? AND source = ? AND effect = ?",
                    { state.key, key, id }) or store:QueryValue("SELECT changes()") ~= 1 then return false end
            end
        elseif not store:Query("DELETE FROM bw_effects WHERE owner = ? AND instr(source, ?) = 1",
            { state.key, prefix }) or store:QueryValue("SELECT changes()") ~= count then
            return false
        end
        return not receipt or receipt(store) == true
    end
    local ok, err
    if price == 0 then
        ok, err = database:Transaction(clear)
    else
        ok, err = database:CommitMoney(ply, "Remove", price, reason, clear)
    end
    if not ok then return false, err end
    for key in pairs(saved) do state.sources[key] = nil end
    rebuild(self, ply, state)
    return true
end

--- Removes one explicitly dispellable temporary debuff. Server only.
---@param ply Player # Connected recipient of a cleanse.
---@return boolean removed # True if an effect marked as a removable debuff was cleared.
function MODULE:Cleanse(ply)
    local state = current(self, ply)
    if not state then return false end
    for key, grant in pairs(state.sources) do
        if grant.expires and grant.debuff then return self:Remove(ply, key) end
    end
    return false
end

--- Grants a configured effect or replaces one source, resetting its lifetime. Server only.
---@param ply Player # Authenticated online recipient. Bots keep all grants in memory only.
---@param id string # Definition in BW.Config.Effects.
---@param options? BWEffectOptions # Omit for a permanent grant keyed by its ID.
---@return boolean applied # False for invalid inputs, an unavailable session or a failed write.
---@return string? err # Failure reason, or nil after the grant becomes active.
function MODULE:Apply(ply, id, options)
    if not registered[id] and not definitions[id] then return false, "Unknown effect" end
    if options ~= nil and type(options) ~= "table" then return false, "Invalid effect options" end
    options = options or {}
    -- A misspelled Duration must not accidentally create a permanent grant.
    for key in pairs(options) do
        if key ~= "Source" and key ~= "Duration" and key ~= "KeepOnDeath" and key ~= "Debuff" then
            return false, "Unknown effect option " .. tostring(key)
        end
    end
    local source, duration, keep = options.Source, options.Duration, options.KeepOnDeath
    if source == nil then source = id end
    if not validName(source) then return false, "Invalid effect source" end
    if duration ~= nil and (not finite(duration) or duration <= 0) then return false, "Invalid duration" end
    if keep ~= nil and type(keep) ~= "boolean" then return false, "Invalid death policy" end
    if options.Debuff ~= nil and type(options.Debuff) ~= "boolean" then return false, "Invalid debuff flag" end
    local state = attach(self, ply)
    if not state then return false, "Effects unavailable" end

    -- Commit first. Replacing a permanent grant with a timed one must also retire the saved row.
    local previous = state.sources[source]
    if not ply:IsBot() then
        local statement, params
        if not duration then
            if previous and not previous.expires and previous.id == id then return true end
            statement, params = saveRow, { state.key, source, id }
        elseif previous and not previous.expires then
            statement, params = removeRow, { state.key, source }
        end
        if statement then
            local rows, err = database:Query(statement, params)
            if not rows then return false, err end
        end
    end
    state.sources[source] = { id = id, expires = duration and (CurTime() + duration), keep = keep, debuff = options.Debuff == true }
    rebuild(self, ply, state)
    return true
end

--- Removes one source, including a saved grant whose definition is currently missing. Server only.
---@param ply Player # Online owner of the grant.
---@param source string # Source used at application, or the effect ID for a default grant.
---@return boolean removed # False for a missing source, unavailable session or failed write.
---@return string? err # Failure reason, or nil after removal.
function MODULE:Remove(ply, source)
    local state = attach(self, ply)
    if not state then return false, "Effects unavailable" end
    local grant = state.sources[source]
    if not grant then return false, "Unknown effect source" end
    if not grant.expires and not ply:IsBot() then
        local rows, err = database:Query(removeRow, { state.key, source })
        if not rows then return false, err end
    end
    state.sources[source] = nil
    rebuild(self, ply, state)
    return true
end

--- Inspects one active source without exposing its mutable state. Server only.
---@param ply Player # Online player to inspect.
---@param source string # Grant slot, defaulting to the effect ID at application.
---@return string? id # Active effect ID, or nil for an absent, expired or unconfigured grant.
---@return number? remaining # Game seconds left, or nil for a permanent or absent grant.
function MODULE:Get(ply, source)
    local state = current(self, ply)
    local grant = state and state.sources[source]
    if not grant or not (registered[grant.id] or definitions[grant.id]) then return nil end
    return grant.id, grant.expires and (grant.expires - CurTime())
end

--- Combines all matching flat adjustments before multiplying their factors. Server only.
---@param ply Player # Owner of the modifiers.
---@param stat string # Built-in or custom stat name, including ability scores.
---@param base number # Unmodified value in the caller's units.
---@param other? Entity # Other participant for target filters. Omit for a stat without a target.
---@param context? any # Optional event data passed unchanged to each condition.
---@param skillFactor? number # Factor from triggered skills, one when omitted.
---@return number value # Modified value, or the original base when nothing matches.
function MODULE:GetValue(ply, stat, base, other, context, skillFactor)
    local state = current(self, ply)
    local list = state and state.stats[stat]
    if not list and not skillFactor then return base end
    local add, multiply, skills = 0, 1, skillFactor or 1
    local kind, class
    for i = 1, list and #list or 0 do
        --- A nonempty range implies an indexed rule list.
        ---@cast list -nil
        local rule = list[i]
        local targets = rule.Targets
        if targets and other ~= nil and not kind then
            kind = category(ply, other)
            if IsValid(other) then class = other:GetClass() end
        end
        if (not targets or targets[kind] or targets[class])
            and (not rule.When or rule.When(ply, other, context)) then
            add = add + (rule.Add or 0)
            if rule.Skill then
                skills = skills * (rule.Multiply or 1)
            else
                multiply = multiply * (rule.Multiply or 1)
            end
        end
    end
    if skills ~= 1 then
        local limits = BW.Config.Skills.Limits
        if stat == "RunSpeed" or stat == "JumpPower" then
            skills = math.min(skills, limits[stat])
        elseif other ~= nil and (stat == "DamageDealt" or stat == "DamageTaken") then
            kind = kind or category(ply, other)
            if stat == "DamageTaken" and kind == "Player" then
                skills = math.max(skills, limits.IncomingPlayerDamage)
            elseif stat == "DamageDealt" then
                --- An optional marker distinguishes destructible equipment from other entities.
                ---@cast other BWSkillObject
                if kind == "Player" then skills = math.min(skills, limits.PlayerDamage) end
                if kind == "Prop" or (IsValid(other) and other.IsBWBase) then
                    skills = math.min(skills, limits.StructureDamage)
                end
            end
        end
    end
    local value = (base + add) * multiply * skills
    if finite(value) then return value end
    BW.Log.error("[Effects]", "Non-finite result for", stat)
    return base
end

--- Checks a zero-based ability score across independent grants and suppressions. Server only.
---@param ply Player # Player attempting to use the ability.
---@param stat string # Ability stat granted with a positive Add modifier.
---@param other? Entity # Optional target of the ability.
---@param context? any # Optional ability-specific data for conditions.
---@return boolean allowed # False when the combined score is zero or negative.
function MODULE:HasAbility(ply, stat, other, context)
    return self:GetValue(ply, stat, 0, other, context) > 0
end

--- Re-evaluates movement after a condition changes outside the effect lifecycle. Server only. Returns nothing.
---@param ply Player # Connected player whose movement conditions changed.
function MODULE:Refresh(ply)
    local state = self.State[ply]
    if not state or not state.key or not IsValid(ply) then return end
    local wasMoving = modifiesMovement(state.stats)
    rebuild(self, ply, state)
    if not wasMoving and not modifiesMovement(state.stats) then movement:ApplyMovement(ply, self) end
end

--- Restores connected players and checks deadlines before movement simulation. Server only. Returns nothing.
function MODULE:Init()
    database = assert(BW.Loader.Modules.database)
    ownership = assert(BW.Loader.Modules.ownership)
    props = assert(BW.Loader.Modules.propprotection)
    movement = assert(BW.Loader.Modules.movement)
    definitions = validate(BW.Config.Effects)
    assert(database:Query(schema))
    for _, ply in ipairs(player.GetAll()) do
        if self.State[ply] and self.State[ply].key then self:Refresh(ply) else attach(self, ply) end
    end
    self:Hook("PlayerInitialSpawn", function(mod, ply) attach(mod, ply) end)
    self:Hook("StartCommand", function(mod, ply)
        local state = mod.State[ply]
        if not state then return end
        if not state.key then
            attach(mod, ply)
        elseif state.deadline and state.deadline <= CurTime() and IsValid(ply) then
            rebuild(mod, ply, state)
        end
    end)
    self:Hook("PostPlayerDeath", function(mod, ply)
        local state = mod.State[ply]
        if state and state.deadline and IsValid(ply) then rebuild(mod, ply, state, true) end
    end)
    self:Hook("PlayerDisconnected", function(mod, ply) mod.State[ply] = nil end)
    self:Hook("OnReloaded", function(mod)
        if definitions == BW.Config.Effects then return end
        local ok, catalog = pcall(validate, BW.Config.Effects)
        if not ok then
            BW.Log.error("[Effects]", catalog)
            return
        end
        definitions = catalog
        for ply in pairs(mod.State) do mod:Refresh(ply) end
    end)
end

--- Restores base movement while keeping grant IDs and absolute deadlines for Lua refresh. Server only. Returns nothing.
function MODULE:Shutdown()
    if not movement then return end
    for ply, state in pairs(self.State) do
        if IsValid(ply) and modifiesMovement(state.stats) then movement:ApplyMovement(ply) end
    end
end
