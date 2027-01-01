---@class BWProgressionPlayer : Player # Connected player who can receive level-up notifications.
---@field Notify fun(self: BWProgressionPlayer, id: integer, text: string, duration?: number) # Displays a private card through the active notification module.

---@class BWProgression : BWModule # Converts experience into levels and announces successful level gains.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Progression"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "database" }

--- Resolves all crossed levels in a single profile update. Server only.
---@param _ BWProgression # Active progression module.
---@param target Player|string # Connected player or offline profile identifier.
---@param key string # Field being changed by the database.
---@param current any # Existing value before the requested operation.
---@param value any # Validated value that would be stored without progression.
---@return table|false|nil changes # Linked values on level-up, false to reject a broken calculation or nil for a normal write.
---@return string? err # Reason for rejecting the operation, absent for valid changes.
local function advance(_, target, key, current, value)
    if key ~= "Exp" or value <= current then return end
    local database = BW.Loader.Modules.database
    --- The database dependency supplies the same profile reader for players and offline identifiers.
    ---@cast database BWDatabase
    local level, err = database:GetPlayerData(target, "Level")
    if not level then return false, err end

    local limit = BW.Config.Database.Tables.Profile.Fields.Level.Max
    local start = level
    while level < limit do
        local cost = BW.Config.Progression.MaxExp(level + 1)
        if cost <= 0 or cost % 1 ~= 0 then return false, "Invalid level cost" end
        if value < cost then break end
        value, level = value - cost, level + 1
    end
    if level > start then return { Level = level, Exp = value } end
end

--- Announces the final level only after the experience and level updates have committed. Server only. Returns nothing.
---@param _ BWProgression # Active progression module.
---@param target BWProgressionPlayer|string # Connected player or offline profile identifier.
---@param key string # Field whose accepted value changed.
---@param previous any # Value before the change, an integer for Level.
---@param value any # Accepted value, the final level for Level changes.
---@param sourceKey string # Original field distinguishing experience gains from direct level edits.
local function notifyLevelUp(_, target, key, previous, value, sourceKey)
    if key ~= "Level" or sourceKey ~= "Exp" or value <= previous then return end
    if not BW.NotifyType or type(target) == "string" or not IsValid(target) or target:IsBot() then return end

    local text = string.Interpolate(BW.TextFor(target).LevelUp, { level = value, points = value - previous })
    target:Notify(BW.NotifyType.Success, text)
end

--- Applies progression to player methods and offline profile operations. Server only. Returns nothing.
function MODULE:Init()
    self:Hook("BW.ProfileChanging", advance)
    self:Hook("BW.ProfileChanged", notifyLevelUp)
end
