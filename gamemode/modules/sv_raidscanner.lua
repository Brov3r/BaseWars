---@class BWRaidScanner : BWModule # Private faction intelligence and validated requests from F4 or addons.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Raid Scanner"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "raids", "requeststats" }

local state, cfg, raids, ownership, shop, big, receiver
local requests, refreshes = {}, {}

local function cooldown(side)
    local ready = state.ready[side.id] or 0
    for key in pairs(side.members) do ready = math.max(ready, state.ready[key] or 0) end
    return ready
end

local function targetAllowed(ply, target)
    return IsValid(target) and target:IsPlayer() and target ~= ply and not ply:IsFactionMember(target)
        and not BW.IsHidden(target, ply) and target:Team() ~= TEAM_SPECTATOR and ownership:GetKey(target) ~= nil
end

local function available(attack, defense, ply)
    local text = BW.TextFor(ply).Raids
    if attack.busy or defense.busy then return text.Busy end
    if math.max(attack.rest, defense.rest) > CurTime() then return text.Resting end
    if attack.count > defense.count * cfg.AttackersPerDefender then
        return string.Interpolate(text.Balance, { ratio = cfg.AttackersPerDefender })
    end
    if not raids:CanLead(ply, attack) then return text.Rank end
end

local function radarInReach(ply)
    local devices = shop.State.bw_radar
    if not devices then return false end
    local eye = ply:EyePos()
    for ent, receipt in pairs(devices) do
        if IsValid(ent) and not ent:IsMarkedForDeletion() and ent:Health() > 0 and not receipt.selling
            and ent:NearestPoint(eye):DistToSqr(eye) <= cfg.RadarRange ^ 2 and ent:IsPowered() then
            local owner = ownership:GetObjectOwner(ent)
            if (owner == ply or ply:IsFactionMember(owner)) and ply:Visible(ent) then return true end
        end
    end
    return false
end

local function sendProgress(raid)
    net.WriteUInt(raid.id, 32)
    net.WriteString(big.Decimal(raid.destroyed))
    net.WriteString(big.Decimal(raid.total))
    -- Member keys and their iteration order never change during a raid.
    for key in pairs(raid.attack.members) do net.WriteFloat(raid.support[key] or 0) end
end

local function sendSide(side)
    net.WriteString(side.label)
    net.WriteUInt(side.count, 8)
    for _, name in pairs(side.members) do net.WriteString(name) end
end

--- Broadcasts public names and colors without exposing private intel, equipment or rosters. Server only. Returns nothing.
---@param raid table # Original attacking and defending sides with their display colors at declaration.
---@param won? boolean # Omit for a declaration, true for an attacking win, false for a successful defense.
function MODULE:Announce(raid, won)
    local solo = BW.Config.Colors.Accent
    net.Start(cfg.StateMessage)
    net.WriteUInt(won == nil and 2 or 3, 2)
    net.WriteString(raid.attack.label)
    net.WriteColor(raid.attack.color or solo, false)
    net.WriteString(raid.defense.label)
    net.WriteColor(raid.defense.color or solo, false)
    if won ~= nil then
        net.WriteBool(won)
        net.WriteString(big.Decimal(raid.earned or 0))
    end
    net.Broadcast()
end

--- Sends a private snapshot with only the recipient's own reports. Server only. Returns nothing.
---@param ply Player # Authenticated human recipient.
---@param scanned? boolean # True to open the report tab after a successful local scan. Defaults to false.
function MODULE:Sync(ply, scanned)
    if not IsValid(ply) or ply:IsBot() then return end
    local key = ownership:GetKey(ply)
    if not key then return end
    local attack, raid = raids:Side(ply), raids:Active(key)
    local reports = {}
    local now = CurTime()
    for targetKey, report in pairs(state.reports[attack.id] or {}) do
        local target = Player(report.uid)
        if report.expires > now and targetAllowed(ply, target) and ownership:GetKey(target) == targetKey
            and target:GetFactionID() == report.group then
            local defense = raids:Side(target)
            reports[#reports + 1] = {
                data = report, count = defense.count,
                problem = available(attack, defense, ply) or (not report.eligible and BW.TextFor(ply).Raids.Copper or "")
            }
        end
    end
    net.Start(cfg.StateMessage)
    net.WriteUInt(0, 2)
    net.WriteBool(scanned == true)
    net.WriteFloat(cooldown(attack))
    net.WriteFloat(attack.rest)
    net.WriteUInt(attack.count, 8)
    net.WriteUInt(#reports, 8)
    for _, row in ipairs(reports) do
        local report = row.data
        net.WriteUInt(report.uid, 16)
        net.WriteUInt(row.count, 8)
        net.WriteFloat(report.expires)
        net.WriteString(big.Decimal(report.reward))
        net.WriteString(row.problem)
    end
    net.WriteBool(raid ~= nil)
    if raid then
        net.WriteBool(raids:CanLead(ply, raid.attack))
        net.WriteFloat(raid.ends)
        sendSide(raid.attack)
        sendSide(raid.defense)
        sendProgress(raid)
    end
    net.Send(ply)
end

--- Batches score and personal timer updates without repeating names or reports. Server only. Returns nothing.
---@param raid table # Active raid whose score or personal timers changed.
function MODULE:Progress(raid)
    local recipients = {}
    for _, ply in ipairs(player.GetHumans()) do
        if raids:Active(ownership:GetKey(ply)) == raid then recipients[#recipients + 1] = ply end
    end
    if #recipients == 0 then return end
    net.Start(cfg.StateMessage)
    net.WriteUInt(1, 2)
    sendProgress(raid)
    net.Send(recipients)
end

--- Arms one anti-scan pickup for the current life. Server only.
---@param ply Player # Player authorized to use the physical supply.
---@return boolean equipped # False on a duplicate, invalid or dead wearer. The pickup remains available.
function MODULE:Equip(ply)
    if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() or ply:GetNW2Bool("bw_AntiScan", false) then return false end
    local id = ownership:GetKey(ply)
    if not id or (state.ready["shield/" .. id] or 0) > CurTime() then return false end
    ply:SetNW2Bool("bw_AntiScan", true)
    ply:Notify(BW.NotifyType.Success, BW.TextFor(ply).Raids.Equipped)
    return true
end

local function scan(ply, target, attack, key)
    local text = BW.TextFor(ply).Raids
    local now = CurTime()
    local wait = cooldown(attack) - now
    if wait > 0 then return string.Interpolate(text.Cooling, { seconds = math.ceil(wait) }) end
    if not target:Alive() or target:GetObserverMode() ~= OBS_MODE_NONE then return text.Invalid end
    if not radarInReach(ply) then return text.NoRadar end
    local ready = now + cfg.ScanCooldown
    state.ready[attack.id] = ready
    for member in pairs(attack.members) do state.ready[member] = ready end

    local fx = EffectData()
    fx:SetEntity(target)
    fx:SetOrigin(target:WorldSpaceCenter())
    util.Effect("bw_scan", fx, true, true)
    local reports = state.reports[attack.id] or {}
    state.reports[attack.id] = reports
    local blocked = target:GetNW2Bool("bw_AntiScan", false)
    local eligible, reward
    if blocked then
        state.ready["shield/" .. key] = CurTime() + BW.Config.Supplies.AntiScanDelay
        target:SetNW2Bool("bw_AntiScan", false)
        reports[key] = nil
        target:Notify(BW.NotifyType.Warning, BW.TextFor(target).Raids.Blocked)
    else
        eligible, reward = raids:Survey(key)
        reports[key] = { uid = target:UserID(), group = target:GetFactionID(), expires = now + cfg.ScanLifetime,
            eligible = eligible, reward = reward }
        target:Notify(BW.NotifyType.Warning, string.Interpolate(BW.TextFor(target).Raids.Revealed, { player = ply:Nick() }))
        ply:Notify(BW.NotifyType.Success, string.Interpolate(text.Report, {
            player = target:Nick(), currency = BW.Config.Economy.Currency, amount = big.Compact(reward, nil, ply)
        }))
    end
    for _, member in ipairs(player.GetHumans()) do
        if attack.members[ownership:GetKey(member)] then MODULE:Sync(member, member == ply and not blocked) end
    end
    -- Blocked scans publish neither eligibility nor a reward estimate.
    hook.Run("BW.PlayerScanned", ply, target, blocked, reward, eligible)
    if blocked then return string.Interpolate(text.Jammed, { player = target:Nick() }), true end
end

--- Runs the same server checks for addons and F4. Server only.
---@param ply Player # Requesting operator or authorized raid leader.
---@param target Player # Selected enemy account, resolved from the current connection.
---@param start boolean # True for a declaration, false for a radar scan.
---@return string? problem # Localized failure or nil on success. A blocked scan still spends its cooldown.
---@return boolean? synced # True if an intercepted scan already sent the updated reports to the operator.
function MODULE:Act(ply, target, start)
    local text = BW.TextFor(ply).Raids
    if not IsValid(ply) or not ply:IsPlayer() or not ownership:GetKey(ply) or not ply:Alive()
        or ply:InVehicle() or ply:IsFrozen() or BW.IsJailed(ply) or ply:Team() == TEAM_SPECTATOR
        or ply:GetObserverMode() ~= OBS_MODE_NONE then return text.Unavailable end
    if not targetAllowed(ply, target) then return text.Invalid end
    local attack, key = raids:Side(ply), ownership:GetKey(target)
    if not attack.members[ownership:GetKey(ply)] then return text.Unavailable end
    if not start then return scan(ply, target, attack, key) end
    local reports = state.reports[attack.id]
    local report = reports and reports[key]
    if not report or report.expires <= CurTime() or report.uid ~= target:UserID()
        or report.group ~= target:GetFactionID() then return text.Expired end
    local defense = raids:Side(target)
    if not defense.members[key] then return text.Invalid end
    local problem = available(attack, defense, ply)
    if problem then return problem end
    if not report.eligible then return text.Copper end
    return raids:Start(attack, defense, key, ply)
end

local function receive(bits, ply)
    if not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() then return "denied" end
    if bits ~= 34 then return "invalid" end
    local op = net.ReadUInt(2)
    -- Ending a raid targets its map-local ID, independent of player connection IDs.
    local id = net.ReadUInt(op == 3 and 32 or 16)
    local context = op ~= 3 and net.ReadUInt(16)
    if (op == 0) ~= (id == 0) then return "invalid" end
    local now = RealTime()
    local limits = op == 0 and refreshes or requests
    if (limits[ply] or 0) > now then return "limited" end
    limits[ply] = now + (op == 0 and 0.5 or 0.35)
    if op == 0 then
        MODULE:Sync(ply)
        return "service"
    end
    local problem, synced
    if op == 3 then
        problem = raids:EndEarly(ply, id)
    elseif context ~= (ply:GetFactionID() or 0) then
        problem = BW.TextFor(ply).Raids.Expired
    else
        problem, synced = MODULE:Act(ply, Player(id), op == 2)
    end
    if not problem then return end
    ply:Notify(BW.NotifyType.Error, problem)
    if not synced then MODULE:Sync(ply) end
    return "denied"
end

local function expire()
    local now = CurTime()
    for id, ready in pairs(state.ready) do
        if ready <= now then state.ready[id] = nil end
    end
    for id, reports in pairs(state.reports) do
        for key, report in pairs(reports) do
            if report.expires <= now then reports[key] = nil end
        end
        if not next(reports) then state.reports[id] = nil end
    end
end

--- Restores map-local reports and registers the two private channels. Server only. Returns nothing.
function MODULE:Init()
    local modules = BW.Loader.Modules
    raids, ownership, shop, big = modules.raids, modules.ownership, modules.shop, modules.bigint
    state, cfg = self.State, BW.Config.Raids
    state.ready, state.reports = state.ready or {}, state.reports or {}
    util.AddNetworkString(cfg.ActionMessage)
    util.AddNetworkString(cfg.StateMessage)
    receiver = modules.requeststats:Watch(cfg.ActionMessage, receive)
    net.Receive(cfg.ActionMessage, receiver)
    self:Hook("PostPlayerDeath", function(_, ply)
        if ply:GetNW2Bool("bw_AntiScan", false) then ply:SetNW2Bool("bw_AntiScan", false) end
    end)
    self:Hook("PlayerDisconnected", function(_, ply)
        requests[ply], refreshes[ply] = nil, nil
    end)
    self:Timer("Expire", 15, 0, expire)
end

--- Unbinds the private receiver without replacing a newer handler. Server only. Returns nothing.
function MODULE:Shutdown()
    local key = cfg.ActionMessage:lower()
    if net.Receivers[key] == receiver then net.Receivers[key] = nil end
end
