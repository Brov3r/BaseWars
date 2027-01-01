---@class BWRaids : BWModule # Server authority for combat between two fixed rosters and their property.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Raids"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "shop", "factionmanager", "propprotection", "bigint", "refunds", "notify" }

local state, cfg, ownership, big, refunds, shop
local clock = CurTime
local finish

--- Looks up a participant independently of their current connection or faction. Server only.
---@param key? string|integer # Account key or faction ID, absent for unowned objects.
---@return table? raid # Active conflict, nil outside combat or after the last personal timer expired.
function MODULE:Active(key)
    local raid = state.byKey[key]
    if raid and clock() < raid.deadline then return raid end
end

--- Checks whether a player is subject to raid restrictions. Server only.
---@param ply Player # Player attempting a restricted action.
---@return boolean active # False outside the original online roster.
function MODULE:InRaid(ply)
    return self:Active(ownership:GetKey(ply)) ~= nil
end

--- Compares an attacker to a player or property owner, including a disconnected defender. Server only.
---@param ply Player # Responsible player.
---@param key? string # Victim's account key, absent for unowned property.
---@return boolean hostile # True only for participants on opposite sides of this exact raid.
function MODULE:Opponents(ply, key)
    local raid = self:Active(key)
    if not raid then return false end
    local actor = ownership:GetKey(ply)
    return state.byKey[actor] == raid and (raid.attack.members[actor] ~= nil) ~= (raid.attack.members[key] ~= nil)
end

--- Takes an online roster snapshot and checks the faction and individual cooldowns. Server only.
---@param ply Player # Selected player or the caller, always included for a solo side.
---@return table side # Side ID, online roster, lock state and display label at evaluation time.
function MODULE:Side(ply)
    local group = ply:GetFaction()
    local id = group and group.ID or ownership:GetKey(ply)
    local side = { id = id, label = group and group.Label or ply:Nick(), color = group and group.Color,
        members = {}, count = 0,
        rest = state.rest[id] or 0, busy = state.byKey[id] ~= nil }
    local players = group and group:GetOnlineMembers() or { ply }
    for _, member in ipairs(players) do
        local key = ownership:GetKey(member)
        if key then
            side.members[key] = member:Nick()
            side.count = side.count + 1
            side.rest = math.max(side.rest, state.rest[key] or 0)
            if state.byKey[key] then side.busy = true end
        end
    end
    return side
end

--- Checks the original side and current authority for a raid decision. Server only.
---@param ply Player # Authenticated player making the decision.
---@param side table # Attacking roster at declaration or the candidate side before a raid.
---@return boolean allowed # True for the original solo player or a current officer or leader on that roster.
function MODULE:CanLead(ply, side)
    local key = ownership:GetKey(ply)
    if not side.members[key] then return false end
    if side.id == key then return true end
    if ply:GetFactionID() ~= side.id then return false end
    local rank = ply:GetFactionRank()
    return rank == "leader" or rank == "officer"
end

local function track(raid, ent, receipt)
    local value = refunds:Investment(ent, receipt)
    local previous = raid.values[receipt] or 0
    if value == previous then return end
    raid.total = big.Add(big.Add(raid.total, previous, true), value)
    raid.values[receipt], raid.dirty = value, true
end

--- Includes newly acquired equipment and changes in its paid value. Server only. Returns nothing.
---@param ent Entity # Purchased object, filtered to equipment before tracking.
---@param receipt BWShopReceipt # Live receipt shared with the refund journal.
---@param key? string # Confirmed new owner on transfer. Omit to resolve the current owner.
function MODULE:Track(ent, receipt, key)
    if not next(state.active) or not (ent.IsBWElectric or ent.IsBWStorage) then return end
    if not key then key = select(2, ownership:GetObjectOwner(ent)) end
    local raid = self:Active(key)
    if raid and raid.defense.members[key] then track(raid, ent, receipt) end
end

--- Credits an attacker once, leaving the destroyed value in the denominator. Server only. Returns nothing.
---@param ent BWBaseEntity # Equipment at zero HP before automatic removal.
---@param receipt BWShopReceipt # Exact purchase record, independent of entity index reuse.
---@param ply? Player # Player credited for the lethal hit, absent for environmental damage.
---@param paid? number|string # Exact reward credited for this hit, nil when no payment was made.
function MODULE:Destroyed(ent, receipt, ply, paid)
    local _, key = ownership:GetObjectOwner(ent)
    local raid = self:Active(key)
    if not raid or not raid.defense.members[key] or not ply or not IsValid(ply) or not self:Opponents(ply, key) then return end
    local amount = raid.values[receipt]
    if not amount then return end
    raid.values[receipt] = nil
    raid.destroyed, raid.dirty = big.Add(raid.destroyed, amount), true
    if paid then raid.earned = big.Add(raid.earned or 0, paid) end
    -- The ordinary 50% threshold decides the result only when combat ends.
    if big.Compare(raid.destroyed, raid.total) == 0 then
        raid.deadline = clock()
        finish(raid)
    end
end

--- Quotes only the selected account or records the whole defending side at declaration. Server only.
---@param key string # Selected account that must own an eligible printer.
---@param raid? table # Newly declared raid to populate. Omit for a private scan.
---@return boolean eligible # False without printers or with only a single Copper.
---@return number|string reward # Sum of per-device rewards for this player, zero when preparing a raid.
function MODULE:Survey(key, raid)
    local eligible, reward, printers = false, 0, 0
    for _, active in pairs(shop.State) do
        for ent, receipt in pairs(active) do
            if type(receipt) == "table" and not receipt.selling and not receipt.rewarded and IsValid(ent)
                and not ent:IsMarkedForDeletion() and (ent.IsBWElectric or ent.IsBWStorage) and ent:Health() > 0 then
                local _, owner = ownership:GetObjectOwner(ent)
                if owner == key then
                    if ent.Printer then
                        printers = printers + 1
                        if printers > 1 or ent:GetClass() ~= "bw_printer_copper" then eligible = true end
                    end
                    if not raid then
                        local value = refunds:Investment(ent, receipt)
                        reward = big.Add(reward, big.Percent(value, BW.Config.Shop.DestructionPercent))
                    end
                end
                if raid and raid.defense.members[owner] then track(raid, ent, receipt) end
            end
        end
    end
    return eligible, reward
end

local function participants(raid, callback)
    for _, ply in ipairs(player.GetHumans()) do
        local key = ownership:GetKey(ply)
        if raid.attack.members[key] or raid.defense.members[key] then callback(ply, key) end
    end
end

local function sync(ply)
    local scanner = BW.Loader.Modules.raidscanner
    if scanner then scanner:Sync(ply) end
end

local function index(side, raid, rest)
    state.byKey[side.id], state.rest[side.id] = raid, rest
    for key in pairs(side.members) do
        state.byKey[key], state.rest[key] = raid, rest
    end
end

--- Copies the public fields for BW.RaidStarted, BW.RaidEnded and addon queries. Server only.
---@param raid table # Internal conflict record, never passed directly to addons.
---@return table snapshot # Map-local ID, account-to-name rosters, personal seconds left and exact monetary totals.
function MODULE:Snapshot(raid)
    local now, timers = clock(), {}
    for key, untilTime in pairs(raid.support) do timers[key] = math.max(0, untilTime - now) end
    return {
        ID = raid.id, Attackers = table.Copy(raid.attack.members), Defenders = table.Copy(raid.defense.members),
        AttackerName = raid.attack.label, DefenderName = raid.defense.label, Support = timers,
        Remaining = math.max(0, raid.ends - now), Destroyed = raid.destroyed, Total = raid.total
    }
end

finish = function(raid)
    local rest = raid.deadline + cfg.Cooldown
    index(raid.attack, nil, rest)
    index(raid.defense, nil, rest)
    state.active[raid] = nil
    -- Double the exact numerator so an odd total cannot round down to a win.
    local won = big.Compare(big.Add(raid.destroyed, raid.destroyed), raid.total) >= 0
    local scanner = BW.Loader.Modules.raidscanner
    if scanner then scanner:Announce(raid, won) end
    participants(raid, function(ply, key)
        local text = BW.TextFor(ply).Raids
        local values = { currency = BW.Config.Economy.Currency,
            lost = big.Compact(raid.destroyed, nil, ply), total = big.Compact(raid.total, nil, ply) }
        local victory = (raid.attack.members[key] ~= nil) == won
        ply:Notify(victory and BW.NotifyType.Success or BW.NotifyType.Warning,
            string.Interpolate(victory and text.Won or text.Lost, values))
        sync(ply)
    end)
    local result = MODULE:Snapshot(raid)
    result.Remaining, result.AttackersWon = 0, won
    hook.Run("BW.RaidEnded", result)
end

--- Ends a confirmed attack using the current score and the ordinary cooldown. Server only.
---@param ply Player # Sender of the private F4 request.
---@param id integer # Raid ID displayed when the attacker confirmed the action.
---@return string? problem # Localized rejection for an expired raid or insufficient rights, nil on success.
function MODULE:EndEarly(ply, id)
    local text = BW.TextFor(ply).Raids
    local raid = self:Active(ownership:GetKey(ply))
    if not raid or raid.id ~= id then return text.NoRaid end
    if not self:CanLead(ply, raid.attack) then return text.EndDenied end
    raid.deadline = clock()
    finish(raid)
end

local function updateDeadline(raid)
    local last = 0
    for _, deadline in pairs(raid.support) do last = math.max(last, deadline) end
    raid.deadline = math.min(raid.ends, last)
    raid.dirty = true
end

--- Revalidates printer ownership and creates the roster in one server action. Server only.
---@param attack table # Verified ready side of the declaring player.
---@param defense table # Verified ready side of the scanned player.
---@param targetKey string # Account of the player who was successfully scanned.
---@param reader? Player # Attacker receiving a failed survey message. Omit for English.
---@return string? problem # Localized eligibility failure, or nil after starting the raid.
function MODULE:Start(attack, defense, targetKey, reader)
    local now = clock()
    local raid = { attack = attack, defense = defense, ends = now + cfg.Duration,
        values = {}, destroyed = 0, total = 0, support = {} }
    if not self:Survey(targetKey, raid) then return BW.TextFor(reader).Raids.Copper end
    state.serial = (state.serial or 0) + 1
    raid.id = state.serial
    for _, ply in ipairs(player.GetAll()) do
        local key = ownership:GetKey(ply)
        if attack.members[key] and ply:Alive() then raid.support[key] = now + cfg.Inactivity end
        if attack.members[key] or defense.members[key] then
            local weapon = ply:GetActiveWeapon()
            if IsValid(weapon) and (weapon:GetClass() == "weapon_physgun" or weapon:GetClass() == "weapon_physcannon") then
                ply:DropObject()
                if ply:HasWeapon("hands") then ply:SelectWeapon("hands") end
            end
        end
    end
    updateDeadline(raid)
    state.active[raid] = true
    index(attack, raid)
    index(defense, raid)
    BW.Loader.Modules.propprotection:RecheckHolds()
    local scanner = BW.Loader.Modules.raidscanner
    if scanner then scanner:Announce(raid) end
    local values = {
        attack = attack.label, defense = defense.label, minutes = cfg.Duration / 60
    }
    participants(raid, function(ply, key)
        local text = BW.TextFor(ply).Raids
        ply:Notify(BW.NotifyType.Warning, string.Interpolate(text.Started, values))
        if attack.members[key] then
            ply:Notify(BW.NotifyType.Info, string.Interpolate(text.Rule, { seconds = cfg.Inactivity }))
        end
        sync(ply)
    end)
    raid.dirty = nil
    hook.Run("BW.RaidStarted", self:Snapshot(raid))
end

local function death(mod, ply)
    local key = ownership:GetKey(ply)
    local raid = mod:Active(key)
    if not raid or not raid.support[key] then return end
    raid.support[key] = nil
    updateDeadline(raid)
    if raid.deadline <= clock() then
        raid.deadline = clock()
        finish(raid)
    elseif not ply:IsBot() then
        ply:Notify(BW.NotifyType.Warning, BW.TextFor(ply).Raids.Dead)
    end
end

--- Extends only a surviving attacker's personal timer on confirmed enemy damage. Server only. Returns nothing.
---@param target Entity # Damaged player, prop or purchased entity.
---@param info CTakeDamageInfo # Hit credited to the player after damage protection and resistance.
function MODULE:Engage(target, info)
    if not next(state.active) then return end
    local ply, source = info:GetAttacker(), info:GetInflictor()
    if not IsValid(ply) or not ply:IsPlayer() or (IsValid(source) and source.IsBWTurret) then return end
    --- The attacker passed IsPlayer and automated turret damage is excluded.
    ---@cast ply Player
    local actor = ownership:GetKey(ply)
    local raid = self:Active(actor)
    if not raid then return end
    local key
    if target:IsPlayer() then
        key = ownership:GetKey(target)
    else
        key = select(2, ownership:GetObjectOwner(target))
    end
    if not self:Opponents(ply, key) then return end
    local xp = BW.Loader.Modules.actionxp
    if xp then xp:Participate(raid, actor) end
    -- Defenders can contribute by damaging enemy property without extending attacker timers.
    if not target:IsPlayer() and not raid.attack.members[actor] then return end
    local attacker = raid.attack.members[actor] and actor or key
    local now = clock()
    if (raid.support[attacker] or 0) <= now then return end
    local deadline = now + cfg.Inactivity
    raid.support[attacker] = deadline
    raid.deadline = math.min(raid.ends, math.max(raid.deadline, deadline))
    raid.dirty = true
end

local function update()
    local now = clock()
    for key, untilTime in pairs(state.rest) do
        if untilTime <= now then state.rest[key] = nil end
    end
    for raid in pairs(state.active) do
        if now >= raid.deadline then
            finish(raid)
        else
            for key, untilTime in pairs(raid.support) do
                if now >= untilTime then
                    raid.support[key], raid.dirty = nil, true
                    participants(raid, function(ply, id)
                        if key == id then ply:Notify(BW.NotifyType.Warning, BW.TextFor(ply).Raids.Inactive) end
                    end)
                end
            end
            if raid.dirty then
                raid.dirty = nil
                local scanner = BW.Loader.Modules.raidscanner
                if scanner then scanner:Progress(raid) end
            end
        end
    end
end

--- Retains raid scores, account locks and personal deadlines across refresh. Server only. Returns nothing.
function MODULE:Init()
    local modules = BW.Loader.Modules
    ownership, big, refunds, shop = modules.ownership, modules.bigint, modules.refunds, modules.shop
    state, cfg = self.State, BW.Config.Raids
    state.byKey, state.active, state.rest = state.byKey or {}, state.active or {}, state.rest or {}
    self:Hook("PostPlayerDeath", death)
    self:Hook("PostEntityTakeDamage", function(mod, target, info, taken)
        if taken and info:GetDamage() > 0 and target:IsPlayer() then mod:Engage(target, info) end
    end)
    self:Timer("Deadlines", 1, 0, update)
end
