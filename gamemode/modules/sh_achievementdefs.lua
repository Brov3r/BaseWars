---@class BWAchievementDefs : BWModule # Shared catalog rules and localized achievement descriptions.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE
MODULE.Name = "Achievement Definitions"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "cosmetics" }

-- The editor and server use this same field order for a complete schedule update.
MODULE.Switches = { "Enabled", "Lifetime", "Daily", "Login", "Notify", "ResetOnMiss" }
MODULE.Numbers = { "Cycle", "Count", "ResetHour", "Offset", "KillCooldown" }
MODULE.Limits = { Cycle = { 1, 31 }, Count = { 1, 12 }, ResetHour = { 0, 23 },
    Offset = { -12, 14 }, KillCooldown = { 0, 3600 } }

--- Classifies a mission by its two distinct conditions. Shared.
---@param key string # Configured mission key, independent of lifetime activities.
---@return string group # Movement, Building or Mixed for the daily draw and card heading.
function MODULE:Group(key)
    local cfg = BW.Config.Achievements
    local pair = cfg.Missions[key]
    local a, b = cfg.Objectives[pair.First].Building, cfg.Objectives[pair.Second].Building
    if a and b then return "Building" end
    return (a or b) and "Mixed" or "Movement"
end

--- Formats the same title, objective and effective reward for F4 and notifications. Shared.
---@param row table # Validated catalog goal or calendar day.
---@param editor? boolean # Include inactive coin rewards when previewing administrative settings.
---@param ply? Player # Intended reader on the server. Defaults to English there and the local language on clients.
---@return string title # Localized or staff-provided name.
---@return string goal # Localized objective or empty text for a calendar day.
---@return string rewards # Payout formatted with the current money and cosmetic units.
---@return string[] parts # Individual rewards for narrow calendar columns.
function MODULE:Describe(row, editor, ply)
    local text, economy, shop = BW.TextFor(ply), BW.Config.Economy, BW.Config.Cosmetics
    local t, parts = text.Achievements, {}
    local function amount(n) return string.Comma(n, economy.Separator) end
    if row.money > 0 then
        parts[#parts + 1] = string.Interpolate(text.HUD.Balance, { currency = economy.Currency, amount = amount(row.money) })
    end
    if row.exp > 0 then
        parts[#parts + 1] = string.Interpolate(text.Rewards.Invite.Experience, { amount = amount(row.exp) })
    end
    if row.coins > 0 and (editor or shop.Enabled and shop.Shop.Enabled) then
        parts[#parts + 1] = BW.Loader.Modules.cosmetics:FormatCoins(row.coins, ply)
    end
    local rewards = table.concat(parts, text.Rewards.Separator)
    if row.kind == "Login" then
        return string.Interpolate(t.Day, { day = row.target }), "", rewards, parts
    end
    if row.kind == "Daily" then
        local pair = BW.Config.Achievements.Missions[row.action]
        local title = string.Interpolate(t.TaskTitle, { group = t[self:Group(row.action)],
            title = row.title ~= "" and row.title or t.Missions[row.action] })
        local goal = string.Interpolate(t.Pair, {
            first = string.Interpolate(t.Objectives[pair.First], { target = row.target }),
            second = string.Interpolate(t.Objectives[pair.Second], { target = row.extra })
        })
        return title, goal, rewards, parts
    end
    local action = t.Actions[row.action]
    local goal = string.Interpolate(action.Goal, { target = amount(row.target), currency = economy.Currency })
    return row.title ~= "" and row.title or action.Name, goal, rewards, parts
end
