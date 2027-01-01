---@class BWActionXP : BWModule # Awards server-confirmed gameplay experience through the existing profile.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Action XP"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "progression", "raids" }

local db, big, ownership, factions, raids, cfg, limits, contributors

local function account(ply)
    if not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() or BW.IsJailed(ply) or BW.IsHidden(ply) then return end
    local level = db:GetPlayerData(ply, "Level")
    if level and level < BW.Config.Database.Tables.Profile.Fields.Level.Max then return ownership:GetKey(ply) end
end

-- Reserve before profile callbacks run. Account keys survive reconnects and entity index reuse.
local function reserve(key, seconds, requested, maximum)
    local now = CurTime()
    local window = limits[key]
    if not window or window.expires <= now then
        window = { expires = now + seconds, used = 0 }
        limits[key] = window
    end
    local amount = math.min(requested, maximum - window.used)
    if amount <= 0 then return 0 end
    window.used = window.used + amount
    return amount
end

local function first(key, seconds)
    return reserve(key, seconds, 1, 1) == 1
end

local function grant(ply, id, action, amount)
    if amount <= 0 then return end
    if action ~= "RaidWin" then
        amount = reserve(id .. "/" .. action, cfg.Window, amount, cfg[action].Limit)
        if amount <= 0 then return end
    end
    if action == "Purchase" or action == "Pickup" or action == "Upgrade" then
        amount = reserve(id .. "/economy", cfg.Window, amount, cfg.EconomyLimit)
    else
        amount = reserve(id .. "/combat", cfg.LongWindow, amount, cfg.CombatLimit)
    end
    if amount <= 0 then return end
    amount = reserve(id .. "/actions", cfg.LongWindow, amount, cfg.ActionLimit)
    if amount <= 0 then return end
    local ok, err = db:AddPlayerData(ply, "Exp", amount, "Action XP " .. action)
    if not ok then BW.Log.error("[Action XP]", action, ply, err) end
end

-- Compare exact decimal values before converting even a very large stack into a small XP award.
local function scaled(amount, rule)
    if big.Compare(amount, 0) <= 0 then return 0 end
    if big.Compare(amount, rule.PerXP * rule.Max) >= 0 then return rule.Max end
    return math.max(1, math.floor(amount / rule.PerXP))
end

--- Credits a completed shop purchase at most once per product cooldown. Server only. Returns nothing.
---@param ply Player # Buyer charged by the shop.
---@param product string # Unique server catalog ID, independent of the spawned entity.
---@param cost number|string # Exact positive price paid in whole currency units.
function MODULE:Purchase(ply, product, cost)
    local id = account(ply)
    if not id or not first(id .. "/buy/" .. product, cfg.Purchase.RepeatDelay) then return end
    grant(ply, id, "Purchase", scaled(cost, cfg.Purchase))
end

--- Credits the installed levels of one committed upgrade transaction. Server only. Returns nothing.
---@param ply Player # Buyer who paid for the upgrades.
---@param count integer # Number of paid levels applied, including a batch of nearby equipment.
function MODULE:Upgrade(ply, count)
    local id = account(ply)
    if id then grant(ply, id, "Upgrade", count * cfg.Upgrade.XP) end
end

--- Preserves the per-batch ceiling before merging cash. Server only.
---@param amount number|string # Positive printed cash from one completed cycle.
---@return integer experience # Pickup XP before the collector's time window limits.
function MODULE:PrintXP(amount)
    return scaled(amount, cfg.Pickup)
end

--- Credits only the eligible portion of a consumed money stack. Server only. Returns nothing.
---@param ply Player # Collector whose wallet accepted the full stack.
---@param sources table<string, number|string> # Exact currency by victim SteamID64 or the reserved printer key.
---@param printed? integer # Sum of per-batch rewards before merging fresh printer cash.
function MODULE:Pickup(ply, sources, printed)
    local id = account(ply)
    if not id then return end
    local amount = 0
    printed = printed or scaled(sources.printer or 0, cfg.Pickup)
    for victim, cash in pairs(sources) do
        if victim ~= "printer" and victim ~= id and first(id .. "/loot/" .. victim, cfg.Pickup.RepeatDelay) then
            amount = big.Add(amount, cash)
        end
    end
    grant(ply, id, "Pickup", printed + scaled(amount, cfg.Pickup))
end

--- Credits the lethal hit on an opposing raid owner's property. Server only. Returns nothing.
---@param ent Entity # Depleted prop or purchased equipment before removal.
---@param attacker Entity # Server damage source, including the initiator of an equipment fire.
function MODULE:Destroyed(ent, attacker)
    if ent.IsBWBase and not (ent.IsBWElectric or ent.IsBWStorage) then return end
    local ply = factions:DamagePlayer(attacker)
    local id = account(ply)
    if not id then return end
    local _, owner = ownership:GetObjectOwner(ent)
    if not raids:Opponents(ply, owner) then return end
    local points = ent.IsBWBase and cfg.Destruction.Equipment or cfg.Destruction.Prop
    grant(ply, id, "Destruction", points)
end

--- Records direct hostile damage on the server's frozen raid roster. Server only. Returns nothing.
---@param raid table # Active raid with the original rosters and personal participation deadlines.
---@param actor string # Verified account key of the participant who dealt damage.
function MODULE:Participate(raid, actor)
    if raid.attack.members[actor] and (raid.support[actor] or 0) <= CurTime() then return end
    local roster = contributors[raid.id]
    if not roster then
        roster = {}
        contributors[raid.id] = roster
    end
    roster[actor] = true
end

local function killed(mod, victim, attacker, info)
    local ply = factions:DamagePlayer(attacker)
    local id = account(ply)
    if not id or not IsValid(victim) or victim == ply or ply:IsFactionMember(victim)
        or BW.IsJailed(victim) or BW.IsHidden(victim) then return end
    local target = ownership:GetKey(victim)
    if not target then return end
    -- PostPlayerDeath can end a raid before the killing blow reaches PostEntityTakeDamage.
    local raid = raids:Active(id)
    if raid and attacker == ply and raids:Opponents(ply, target) then
        local source = info:GetInflictor()
        if not (IsValid(source) and source.IsBWTurret) then mod:Participate(raid, id) end
    end
    if not first(id .. "/kill/" .. (victim:IsBot() and "bots" or target), cfg.Kill.RepeatDelay) then return end
    grant(ply, id, "Kill", victim:IsBot() and cfg.Kill.Bot or cfg.Kill.Player)
end

local function finished(_, result)
    local roster = contributors[result.ID]
    if not roster then return end
    contributors[result.ID] = nil
    local winners = result.AttackersWon and result.Attackers or result.Defenders
    for _, ply in ipairs(player.GetHumans()) do
        local id = ownership:GetKey(ply)
        if roster[id] and winners[id] and account(ply) then grant(ply, id, "RaidWin", cfg.RaidWin) end
    end
end

--- Retains account limits across reloads and expires them without keeping player references. Server only. Returns nothing.
function MODULE:Init()
    local modules = BW.Loader.Modules
    db, big, ownership = modules.database, modules.bigint, modules.ownership
    factions, raids = modules.factionmanager, modules.raids
    self.State.limits = self.State.limits or {}
    self.State.contributors = self.State.contributors or {}
    cfg, limits, contributors = BW.Config.Progression.Rewards, self.State.limits, self.State.contributors
    self:Hook("DoPlayerDeath", killed)
    self:Hook("BW.RaidEnded", finished)
    self:Timer("Expire", 60, 0, function()
        local now = CurTime()
        for key, window in pairs(limits) do
            if window.expires <= now then limits[key] = nil end
        end
    end)
end
