---@class BWPaydayPlayer : Player # Connected player with the server profile methods used by payday.
---@field GetMoney fun(self: BWPaydayPlayer): number|string|nil # Exact balance or nil while the profile loads.
---@field GetLevel fun(self: BWPaydayPlayer): integer # Current level used to determine the experience range.
---@field GetKarma fun(self: BWPaydayPlayer): integer # Current reputation before the capped award.
---@field AddMoney fun(self: BWPaydayPlayer, amount: integer, reason: string): boolean, string? # Credits whole units and returns success or a failure reason.
---@field AddCoins fun(self: BWPaydayPlayer, amount: integer, reason: string): boolean, string? # Credits private cosmetic coins and reports storage or profile errors.
---@field AddKarma fun(self: BWPaydayPlayer, amount: integer, reason: string): boolean, string? # Awards karma and returns success or a failure reason.
---@field AddExp fun(self: BWPaydayPlayer, amount: integer, reason: string): boolean, string? # Awards experience and returns success or a failure reason.
---@field Notify fun(self: BWPaydayPlayer, id: integer, text: string, duration?: number) # Displays a private card for the recipient when the notification module is active.

---@class BWPayday : BWModule # Pays active participants on a single server-wide schedule.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Payday"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "database", "progression", "cosmetics", "reputation" }

local settings, roles
local defaults = {}

--- Rolls the cash reward using the player's balance before this payday. Server only.
---@param balance number|string # Exact nonnegative balance supplied by the profile.
---@param multiplier number # Factor applied to both cash limits. One preserves base pay.
---@return integer amount # Whole currency units inside the group's inclusive cash limits.
local function cashReward(balance, multiplier)
    local minimum = math.floor(settings.Min * multiplier + 0.5)
    local maximum = math.floor(settings.Max * multiplier + 0.5)
    local span = maximum - minimum
    if span == 0 then return minimum end
    if span == 1 then return math.random(minimum, maximum) end
    local width = math.Clamp(math.floor(span * settings.RandomFraction + 0.5), 1, span - 1)

    -- The cube root keeps the curve gradual across thousands, millions and billions.
    -- Only the curve uses an approximation. AddMoney applies the reward to the exact balance.
    local ratio = (tonumber(balance) or math.huge) / settings.HalfBalance
    local offset = (span - width) / (1 + ratio ^ (1 / 3))
    local low = minimum + math.floor(offset + 0.5)
    return math.random(low, low + width)
end

--- Rounds only the fractional part at random so small bonuses still matter. Server only.
---@param current integer # Reputation before the payout.
---@param multiplier number # Factor applied to the base karma reward.
---@return integer amount # Points that fit below the configured karma cap.
local function karmaReward(current, multiplier)
    local remaining = BW.Config.Database.Tables.Profile.Fields.Karma.Max - current
    if remaining <= 0 then return 0 end
    local reward = math.min(remaining, settings.Karma * multiplier)
    local whole = math.floor(reward)
    if reward > whole and math.random() < reward - whole then return whole + 1 end
    return whole
end

--- Rolls an activity payout independent of the current level cost and player role. Server only.
---@param level integer # Profile level before the payout.
---@return integer amount # Whole experience points, or zero at the level cap.
local function experienceReward(level)
    if level >= BW.Config.Database.Tables.Profile.Fields.Level.Max then return 0 end
    return math.random(settings.Exp.Min, settings.Exp.Max)
end

--- Marks a server-confirmed action in the current minute. Server only. Returns nothing.
---@param ply Player # Player who moved, built, fought, repaired or completed a task.
function MODULE:Activity(ply)
    if not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() or BW.IsJailed(ply) or BW.IsHidden(ply) then return end
    local now = CurTime()
    local state = self.State.active[ply]
    if not state then
        state = { joined = now }
        self.State.active[ply] = state
    end
    local minute = math.floor((now - state.joined) / 60)
    if minute ~= state.minute then
        state.third, state.second, state.minute = state.second, state.last, minute
    end
    state.last = now
end

--- Checks recent participation for scheduled rewards and automatic collection. Server only.
---@param ply Player # Connected player being considered for active rewards.
---@return boolean active # True after an action in three of five minutes, prorated on arrival.
function MODULE:IsActive(ply)
    local state = self.State.active[ply]
    if not state or not state.last or BW.IsJailed(ply) or BW.IsHidden(ply) then return false end
    local now = CurTime()
    local elapsed = now - state.joined
    if elapsed < 60 then return true end
    if elapsed < 120 then return state.second ~= nil end
    return state.third ~= nil and state.third > now - 300
end

--- Reports successful credits together without making payouts depend on the UI. Server only. Returns nothing.
---@param ply BWPaydayPlayer # Recipient of the credited rewards.
---@param money integer # Currency units credited to the player's balance.
---@param karma integer # Reputation points granted after applying the cap.
---@param exp integer # Experience awarded before any level rollover.
---@param coins integer # Whole cosmetic coins actually credited on this payday.
local function notifyPayday(ply, money, karma, exp, coins)
    if not BW.NotifyType or ply:IsBot() or money + karma + exp + coins == 0 then return end

    local economy = BW.Config.Economy
    local values = {
        currency = economy.Currency,
        money = money > 0 and string.Comma(money, economy.Separator) or 0,
        karma = karma,
        coins = coins > 0 and BW.Loader.Modules.cosmetics:FormatCoins(coins, ply) or 0,
        exp = exp > 0 and string.Comma(exp, economy.Separator) or 0
    }

    -- Keep both separators in the translation so the final conjunction follows the language.
    local function joinRewards(first, separator, second, _, third, conjunction, fourth)
        local parts = {}
        for _, block in ipairs({ first, second, third, fourth }) do
            local show = true
            for key in block:gmatch("{(%w+)}") do
                if values[key] == 0 then show = false end
            end
            if show then parts[#parts + 1] = block end
        end
        if #parts < 2 then return parts[1] or "" end
        return table.concat(parts, separator, 1, #parts - 1) .. conjunction .. parts[#parts]
    end

    local template = BW.TextFor(ply).Payday:gsub("%[(.-)%](.-)%[(.-)%](.-)%[(.-)%](.-)%[(.-)%]", joinRewards)
    ply:Notify(BW.NotifyType.Success, string.Interpolate(template, values))
end

--- Grants rewards only after the profile is available. Server only.
---@param ply BWPaydayPlayer # Recipient present when the server timer fired.
---@return boolean handled # False only while waiting for an authenticated profile.
local function pay(ply)
    if not IsValid(ply) then return true end
    local balance = ply:GetMoney()
    if balance == nil then return false end
    if not MODULE:IsActive(ply) then return true end

    local roleID = BW.RoleID(ply)
    local role = BW.Role(roleID)
    local factors = role and role.Payday or defaults
    -- Crossing a threshold with this payout only affects the next payday.
    local current = ply:GetKarma()
    local level = BW.Loader.Modules.reputation:Level(current)
    local amount = cashReward(balance, (factors.Money or 1) * level.Payday)
    if amount > 0 then
        local ok, err = ply:AddMoney(amount, "Payday")
        if not ok then
            BW.Log.error("[Payday]", ply, "Cash credit failed", err)
            return true
        end
    end

    local karma = karmaReward(current, factors.Karma or 1)
    if karma > 0 then
        local ok, err = ply:AddKarma(karma, "Payday")
        if not ok then
            karma = 0
            BW.Log.error("[Payday]", ply, "Karma credit failed", err)
        end
    end

    local exp = experienceReward(ply:GetLevel())
    if exp > 0 then
        local ok, err = ply:AddExp(exp, "Payday")
        if not ok then
            exp = 0
            BW.Log.error("[Payday]", ply, "Experience credit failed", err)
        end
    end
    local coins = 0
    local cosmetics = BW.Config.Cosmetics
    if cosmetics.Enabled and cosmetics.Shop.Enabled and not ply:IsBot() then
        local range = settings.Coins.Roles[roleID] or settings.Coins
        coins = math.random(range.Min, range.Max)
    end
    if coins > 0 then
        local ok, err = ply:AddCoins(coins, "Payday")
        if not ok then
            coins = 0
            BW.Log.error("[Payday]", ply, "Coin credit failed", err)
        end
    end
    local achievements = BW.Loader.Modules.achievements
    if achievements and amount > 0 then
        achievements:Record(ply, "paydays")
        if ply:InFaction() then achievements:Record(ply, "squad") end
        achievements:Record(ply, "salary", amount)
    end
    notifyPayday(ply, amount, karma, exp, coins)
    return true
end

--- Pays the online roster, including players who joined just before the tick. Server only. Returns nothing.
---@param mod BWModule # Module owning the temporary retry for profiles still loading.
local function distribute(mod)
    local pending = {}
    for _, ply in ipairs(player.GetAll()) do
        --- The database dependency installs the configured player methods before the timer starts.
        ---@cast ply BWPaydayPlayer
        if not pay(ply) then pending[#pending + 1] = ply end
    end
    if #pending == 0 then return end

    -- Give the database's authentication retry a chance to attach new profiles.
    -- Only retry unpaid players from this tick, never a new arrival.
    mod:Timer("Pending", BW.Config.Database.RetryInterval + 1, 1, function()
        for _, ply in ipairs(pending) do
            if not pay(ply) then BW.Log.warn("[Payday]", ply, "Profile still unavailable") end
        end
    end)
end

local function validCoinRange(range)
    return type(range) == "table" and type(range.Min) == "number" and type(range.Max) == "number"
        and range.Min >= 0 and range.Min % 1 == 0 and range.Max % 1 == 0
        and range.Min <= range.Max and range.Max <= 2147483647
end

--- Updates the shared schedule without restarting the countdown on Lua refresh. Server only. Returns nothing.
local function configure()
    local config, groups = BW.Config.Economy.Payday, BW.Config.Roles
    if config == settings and groups == roles then return end
    assert(config.Interval >= 1 and config.Interval % 1 == 0, "Invalid payday interval")
    assert(config.Min >= 1 and config.Min % 1 == 0 and config.Max % 1 == 0 and config.Max - config.Min >= 2,
        "Payday requires positive whole cash limits at least two units apart")
    assert(config.HalfBalance > 0 and config.RandomFraction > 0 and config.RandomFraction < 1,
        "Invalid payday balance curve")
    assert(config.Karma >= 0 and config.Karma % 1 == 0, "Invalid payday karma")
    assert(validCoinRange(config.Coins), "Invalid payday coin range")
    for id, range in pairs(config.Coins.Roles) do
        assert(validCoinRange(range), "Invalid payday coin range for " .. id)
    end
    assert(config.Exp.Min > 0 and config.Exp.Min <= config.Exp.Max
        and config.Exp.Min % 1 == 0 and config.Exp.Max % 1 == 0, "Invalid payday experience range")
    for group, role in pairs(groups) do
        local factors = role.Payday or defaults
        assert(type(factors) == "table", "Invalid payday settings for " .. group)
        for key, factor in pairs(factors) do
            assert(key == "Money" or key == "Karma" or key == "Exp", "Unknown payday multiplier for " .. group)
            assert(type(factor) == "number" and factor >= 0 and factor < math.huge, "Invalid " .. key .. " multiplier for " .. group)
        end
    end

    local interval = config.Interval
    local previous = settings
    settings, roles = config, groups
    if previous and previous.Interval == interval then return end

    local now = CurTime()
    local state = MODULE.State
    state.last = state.last or now
    local delay = math.max(0, interval - (now - state.last))
    local id
    id = MODULE:Timer("Pay", delay, 0, function(mod)
        -- Only the first tick after a reload may need a shorter interval.
        if delay ~= interval then
            timer.Adjust(id, interval, 0)
            delay = interval
        end
        state.last = CurTime()
        distribute(mod)
    end)
end

--- Starts the payout timer and accepts valid edits to the economy config. Server only. Returns nothing.
function MODULE:Init()
    self.State.active = self.State.active or {}
    for _, ply in ipairs(player.GetHumans()) do
        self.State.active[ply] = self.State.active[ply] or { joined = CurTime() }
    end
    self:Hook("PlayerInitialSpawn", function(mod, ply) mod.State.active[ply] = { joined = CurTime() } end)
    self:Hook("PlayerDisconnected", function(mod, ply) mod.State.active[ply] = nil end)
    self:Hook("PlayerSpawnedProp", self.Activity)
    self:Hook("PhysgunPickup", function(mod, ply, ent)
        if IsValid(ent) and BW.Loader.Modules.ownership:GetObjectOwner(ent) == ply then mod:Activity(ply) end
    end)
    self:Hook("PlayerFootstep", function(mod, ply)
        if ply:Alive() and ply:GetMoveType() == MOVETYPE_WALK and ply:GetVelocity():Length2DSqr() > 225 then
            mod:Activity(ply)
        end
    end)
    self:Hook("PostEntityTakeDamage", function(mod, victim, info, taken)
        if not taken or info:GetDamage() <= 0 or not IsValid(victim) then return end
        local attacker = info:GetAttacker()
        if not IsValid(attacker) or not attacker:IsPlayer() or victim == attacker then return end
        if victim:IsPlayer() then mod:Activity(victim) end
        local source = info:GetInflictor()
        if IsValid(source) and source.IsBWTurret then return end
        if victim:IsPlayer() or victim:IsNPC() or victim.IsBWBase then mod:Activity(attacker) end
    end)
    settings = nil
    configure()
    self:Hook("OnReloaded", function()
        local ok, err = pcall(configure)
        if not ok then BW.Log.error("[Payday]", err) end
    end)
end
