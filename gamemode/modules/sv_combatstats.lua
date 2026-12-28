---@class BWCombatStats : BWModule # Records lifetime player kills and deaths in the server profile.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Combat Statistics"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "database" }

---@type BWDatabase # Active profile store used for both permanent and temporary bot statistics.
local database

local function increment(ply, key)
    local ok, err = database:AddPlayerData(ply, key, 1)
    if not ok then BW.Log.error("[Combat Statistics]", ply, key, err) end
end

--- Counts ordinary deaths without crediting self-kills or silent team changes. Server only. Returns nothing.
function MODULE:Init()
    local store = BW.Loader.Modules.database
    --- The database dependency provides profile updates before death events can be handled.
    ---@cast store BWDatabase
    database = store
    self:Hook("PlayerDeath", function(_, victim, _, attacker)
        if not IsValid(victim) then return end
        increment(victim, "Deaths")
        if IsValid(attacker) and attacker:IsPlayer() and attacker ~= victim then
            increment(attacker, "Kills")
        end
    end)
end
