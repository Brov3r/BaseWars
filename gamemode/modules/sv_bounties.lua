---@class BWBounties : BWModule # Pays wanted kills once per target and account pair on the current map.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Bounties"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "database", "ownership", "factions", "propprotection", "reputation", "notify" }

local db, ownership, rules, reputation

local function statusChanged(_, ply, field, before, after)
    if field ~= "Karma" or not IsValid(ply) or ply:IsBot() then return end
    local old = reputation:Bounty(before, false)
    local reward = reputation:Bounty(after, false)
    local text, economy = BW.TextFor(ply).Reputation, BW.Config.Economy
    if reward and not old then
        ply:Notify(BW.NotifyType.Warning, string.Interpolate(text.Listed, {
            currency = economy.Currency, amount = string.Comma(reward.Money, economy.Separator)
        }))
    elseif old and not reward then
        ply:Notify(BW.NotifyType.Info, text.Cleared)
    end
end

-- Only authenticated account keys survive a reconnect. Never treat missing grants as an empty friend list.
local function restricted(ply, victim, hunter, target, cfg)
    local text = BW.TextFor(ply).Reputation
    if cfg.BlockFaction and ply:IsFactionMember(victim) then return text.Ineligible end
    if not cfg.BlockFriends or not BW.Config.PropProtection.Enabled then return end
    local outgoing, incoming = rules.Grants[hunter], rules.Grants[target]
    if not outgoing or not incoming then return text.Unavailable end
    if bit.band(outgoing[target] or 0, rules.Friend) ~= 0 or bit.band(incoming[hunter] or 0, rules.Friend) ~= 0 then
        return text.Ineligible
    end
end

local function pay(state, ply, victim, reward)
    if ply:IsBot() or BW.IsJailed(ply) or BW.IsJailed(victim) or BW.IsHidden(ply) or BW.IsHidden(victim) then return end
    local hunter, target = ownership:GetKey(ply), ownership:GetKey(victim)
    local current = db:GetPlayerData(ply, "Karma")
    local text, cfg = BW.TextFor(ply).Reputation, BW.Config.Reputation.Wanted
    if not hunter or not target or hunter == target or not current then
        ply:Notify(BW.NotifyType.Warning, text.Unavailable)
        return
    end
    local reason = restricted(ply, victim, hunter, target, cfg)
    if reason then
        ply:Notify(BW.NotifyType.Warning, reason)
        return
    end

    -- One symmetric key also stops two wanted players from taking turns killing each other.
    local pair = hunter < target and hunter .. "/" .. target or target .. "/" .. hunter
    local now, locks = CurTime(), state.locks
    local remaining = math.max(locks[target] or 0, locks[pair] or 0) - now
    if remaining > 0 then
        ply:Notify(BW.NotifyType.Info, string.Interpolate(text.Cooldown, { seconds = math.ceil(remaining) }))
        return
    end
    if now >= state.pruneAt then
        for key, expires in pairs(locks) do
            if expires <= now then locks[key] = nil end
        end
        state.pruneAt = now + math.max(cfg.TargetCooldown, cfg.PairCooldown)
    end

    local karma = math.min(reward.Karma, BW.Config.Database.Tables.Profile.Fields.Karma.Max - current)
    local credits = { Money = reward.Money }
    if karma > 0 then credits.Karma = karma end
    -- Reserve before profile callbacks run. A failed cash or karma write rolls back both credits.
    local ok, err = db:GrantRewards({ [hunter] = credits }, "Wanted bounty", function()
        locks[target], locks[pair] = now + cfg.TargetCooldown, now + cfg.PairCooldown
        return true
    end)
    if not ok then
        locks[target], locks[pair] = nil, nil
        BW.Log.error("[Bounties]", ply, err)
        ply:Notify(BW.NotifyType.Error, text.Unavailable)
        return
    end
    local economy = BW.Config.Economy
    ply:Notify(BW.NotifyType.Success, string.Interpolate(text.Paid, {
        target = victim:Nick(), currency = economy.Currency,
        amount = string.Comma(reward.Money, economy.Separator), karma = karma
    }))
end

--- Resolves wanted status at death before normal kill karma can be applied. Server only.
---@param ply Player # Responsible player resolved from the server damage source.
---@param victim Player # Player killed by someone other than themselves.
---@return boolean wanted # True even for a blocked claim. False allows normal raid or self-defense rules.
function MODULE:HandleKill(ply, victim)
    local karma = db:GetPlayerData(victim, "Karma")
    local reward = karma and reputation:Bounty(karma, victim:IsBot())
    if not reward then return false end
    pay(self.State, ply, victim, reward)
    return true
end

--- Retains account cooldowns on reload and reports changes from any profile writer. Server only. Returns nothing.
function MODULE:Init()
    local modules = BW.Loader.Modules
    db, ownership = modules.database, modules.ownership
    rules, reputation = modules.propprotection, modules.reputation
    self.State.locks = self.State.locks or {}
    self.State.pruneAt = self.State.pruneAt or 0
    self:Hook("BW.ProfileChanged", statusChanged)
end
