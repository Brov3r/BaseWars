---@class BWReputation : BWModule # Resolves public reputation rules identically for server rewards and client displays.
---@field WantedIcon? IMaterial # Shared Silk badge loaded on the client only.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Reputation"
MODULE.Author = "Brov3r"

--- Looks up the highest applicable threshold. Shared.
---@param karma integer # Signed profile value before the current action.
---@return table level # Configured title ID, cash multiplier and death loss adjustment in percentage points.
function MODULE:Level(karma)
    local levels = BW.Config.Reputation.Levels
    for _, level in ipairs(levels) do
        if karma >= level.Min then return level end
    end
    return levels[#levels]
end

--- Resolves the advertised reward independently of private claim restrictions. Shared.
---@param karma integer # Signed reputation of the target.
---@param bot boolean # Whether the target uses a temporary bot profile.
---@return table? reward # Money and karma for this band, or nil when the target is not wanted.
function MODULE:Bounty(karma, bot)
    local wanted = BW.Config.Reputation.Wanted
    if not wanted.Enabled or (bot and not wanted.AllowBotTargets) then return end
    for _, reward in ipairs(wanted.Rewards) do
        if karma <= reward.Max then return reward end
    end
end

local function loadBadge(mod)
    local path = BW.Config.Reputation.Wanted.Icon
    if mod.badgePath == path then return end
    mod.WantedIcon, mod.badgePath = Material(path, "smooth"), path
end

if CLIENT then
    local parts = {}

    --- Formats a public profile field without allocating interpolation tables while drawing. Client only.
    ---@param karma integer? # Synchronized score, absent until the profile arrives.
    ---@return string label # Localized title and score or the loading placeholder.
    ---@return Color color # Configured status color or the default text color before synchronization.
    function MODULE:Status(karma)
        if not karma then return BW.Config.Text.HUD.Loading, BW.Config.Colors.Text end
        local id = self:Level(karma).ID
        local text = BW.Config.Text.Reputation
        parts.title, parts.value = text.Titles[id], karma
        return string.Interpolate(text.Status, parts), BW.Config.Colors.Reputation[id]
    end
end

--- Validates the ordered thresholds before any payouts or UI lookups. Shared. Returns nothing.
function MODULE:Init()
    local cfg = BW.Config.Reputation
    assert(cfg.SelfDefenseSeconds >= 0 and #cfg.Levels > 0, "Invalid reputation settings")
    local last = math.huge
    for _, level in ipairs(cfg.Levels) do
        assert(level.Min % 1 == 0 and level.Min < last, "Reputation levels must have decreasing minima")
        assert(BW.Config.Text.Reputation.Titles[level.ID] and BW.Config.Colors.Reputation[level.ID],
            "Missing reputation title or color for " .. level.ID)
        assert(level.Payday >= 0 and level.Payday < math.huge and level.DropDelta >= -100
            and level.DropDelta <= 100, "Invalid economy settings for " .. level.ID)
        last = level.Min
    end
    local wanted = cfg.Wanted
    assert(wanted.TargetCooldown >= 0 and wanted.PairCooldown >= 0, "Invalid bounty cooldowns")
    last = -math.huge
    for _, reward in ipairs(wanted.Rewards) do
        assert(reward.Max % 1 == 0 and reward.Max > last, "Bounties must have increasing maxima")
        assert(reward.Money > 0 and reward.Money % 1 == 0 and reward.Karma >= 0 and reward.Karma % 1 == 0,
            "Bounties require positive whole cash and nonnegative whole karma")
        last = reward.Max
    end
    if CLIENT then
        loadBadge(self)
        self:Hook("OnReloaded", loadBadge)
    end
end
