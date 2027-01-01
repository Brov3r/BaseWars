---@class BWSkills : BWModule # Handles private skill purchases against the authenticated player's saved effects.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Skills"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "database", "effects", "skilltree", "bigint", "skillvitals", "requeststats", "skillstate" }

local receiver

---@type BWDatabase # Authoritative current level and balance.
local database
---@type BWEffects # Saved skill sources and the transactional reset operation.
local effects
---@type BWSkillTree # Shared rank prices, prerequisites and stable effect IDs.
local tree
---@type BWBigInt # Compares exact balances before confirming a paid reset.
local big
---@type BWSkillVitals # Removes life-specific bonuses only after a paid reset commits.
local vitals
local channel
local sessions = {}
---@type BWSkillState # Persistent technique selections and revision receipts.
local runtime

-- A snapshot is sent on open and when resynchronizing. A successful purchase sends only its new rank.
local function reply(ply, session, request, ok, message, index, ranks)
    session.token = (session.token + 1) % 65536
    net.Start(channel)
    net.WriteUInt(request, 16)
    net.WriteUInt(session.token, 16)
    net.WriteBool(ok)
    net.WriteString(message)
    net.WriteBool(ranks ~= nil)
    if ranks then
        local s = runtime.State[ply]
        net.WriteBool(s.free)
        for i = 1, #tree.Branches do net.WriteUInt(s.slots[i], 2) end
        net.WriteUInt(index, 8)
        if index == 0 then
            for i = 1, #tree.Nodes do net.WriteUInt(ranks[i], 3) end
            -- Admin overrides can differ from the client's config. Player getters also include temporary effects.
            local movement = BW.Config.Movement
            local speeds = movement.Speeds
            net.WriteFloat(speeds.Run)
            net.WriteFloat(speeds.Walk)
            net.WriteFloat(speeds.SlowWalk)
            net.WriteFloat(speeds.Ladder)
            net.WriteFloat(movement.Crouch.SpeedMultiplier)
            net.WriteFloat(movement.JumpPower)
        elseif tree.Nodes[index] then
            net.WriteUInt(ranks[index], 3)
        end
    end
    net.Send(ply)
end

local function learn(ply, node, ranks, available)
    local text = BW.TextFor(ply).Skills
    local rank = ranks[node.Index] + 1
    local cost = node.Costs[rank]
    if not cost then return false, text.Mastered end
    if not tree:Unlocked(node, ranks) then return false, text.Locked end
    if available < cost then return false, string.Interpolate(text.Missing, { points = cost - available }) end

    -- Some admin level changes are cached until the next save. Persist the earned budget first.
    if not database:Save(ply) then return false, text.Failed end
    if not effects:Apply(ply, node.Effects[rank], { Source = node.Source }) then return false, text.Failed end
    ranks[node.Index] = rank
    local achievements = BW.Loader.Modules.achievements
    if achievements then achievements:RecordSkill(ply, node, ranks, tree.Nodes) end
    return true, string.Interpolate(text.Learned, { skill = text.Names[node.ID], rank = rank })
end

local function reset(s, level, branch)
    local text = BW.TextFor(s.ply).Skills
    local points = tree:Spent(s.ranks, tree.Branches[branch])
    if points == 0 then return false, text.Empty end
    local price = tree:ResetPrice(points, level, branch ~= nil, s.free or s.paused)
    local money = database:GetPlayerData(s.ply, "Money")
    if not money then return false, text.Unavailable end
    if big.Compare(money, price) < 0 then return false, text.Funds end
    if not runtime:Refund(s, branch, price) then return false, text.Failed end
    vitals:Reset(s.ply, branch)
    return true, branch and text.BranchCleared or text.Cleared
end

local function receive(bits, ply)
    if not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() or not ply:IsFullyAuthenticated() then return "denied" end
    if bits ~= 40 then return "invalid" end
    local request, index, token = net.ReadUInt(16), net.ReadUInt(8), net.ReadUInt(16)
    local node = tree.Nodes[index]
    local branch = tree.Branches[index - 160] and index - 160 or nil
    local equip = tree.Branches[index - 180] and index - 180 or nil
    local mastery = tree.Branches[index - 200] and index - 200 or nil
    if not node and not branch and not equip and not mastery and index ~= 0 and index ~= 255 then return "invalid" end
    local session = sessions[ply]
    if not session then
        session = { token = 0, nextRead = 0, nextChange = 0, nextWarning = 0 }
        sessions[ply] = session
    end
    local now, text = RealTime(), BW.TextFor(ply).Skills
    local limit = index == 0 and "nextRead" or "nextChange"
    if now < session[limit] then
        if session.nextWarning <= now then
            session.nextWarning = now + 0.5
            reply(ply, session, request, false, text.Wait)
        end
        return "limited"
    end
    session[limit] = now + 0.15

    local level = database:GetPlayerData(ply, "Level")
    local s = level and runtime:Get(ply)
    if not s then
        reply(ply, session, request, false, text.Unavailable)
        return
    end
    local spent = tree:Spent(s.ranks)
    local ok, message = true, ""
    -- Each action consumes one previously issued view. Never trust a client-supplied price or rank.
    if index == 0 then
        runtime:Sync(s)
    else
        if token ~= session.token or session.spent ~= spent or session.level ~= level then
            ok, message = false, text.Changed
        elseif not ply:Alive() or BW.IsJailed(ply) then
            ok, message = false, text.State
        elseif (s.cool.combat or 0) > CurTime() then
            ok, message = false, string.Interpolate(text.LockedCombat, { seconds = math.ceil(s.cool.combat - CurTime()) })
        elseif s.paused and index ~= 255 then
            ok, message = false, text.OverBudget
        elseif index == 255 or branch then
            ok, message = reset(s, level, branch)
        elseif equip or mastery then
            ok = runtime:Toggle(s, equip or mastery, mastery ~= nil)
            message = ok and text.Swapped or text.Full
        else
            ok, message = learn(ply, node, s.ranks, level - spent)
            if ok then
                local rank = s.ranks[index]
                local auto = node.Technique and (rank == 1 or rank == 3 and s.slots[node.Branch] == 1)
                if not auto or not runtime:Toggle(s, node.Branch, rank == 3) then runtime:Update(s) end
            end
        end
    end
    session.spent, session.level = tree:Spent(s.ranks), level
    reply(ply, session, request, ok, message, ok and index or 0, s.ranks)
end

--- Installs private requests for the current tree. Server only. Returns nothing.
function MODULE:Init()
    database = assert(BW.Loader.Modules.database)
    effects = assert(BW.Loader.Modules.effects)
    tree = assert(BW.Loader.Modules.skilltree)
    big = assert(BW.Loader.Modules.bigint)
    vitals = assert(BW.Loader.Modules.skillvitals)
    runtime = assert(BW.Loader.Modules.skillstate)
    effects:SetCatalog(tree.Catalog, true)
    self:Hook("BW.ProfileChanged", function(_, ply, key, previous, level)
        if key ~= "Level" then return end
        local s = runtime.State[ply]
        if s and s.paused ~= (tree:Spent(s.ranks) > level) then
            runtime:Update(s)
            if s.paused then vitals:Reset(ply) end
        end
    end)
    channel = BW.Config.Skills.Message
    util.AddNetworkString(channel)
    ---@type BWRequestStats # Records incoming skill requests and rejection counts.
    local stats = assert(BW.Loader.Modules.requeststats)
    receiver = stats:Watch(channel, receive)
    net.Receive(channel, receiver)
    self:Hook("PlayerDisconnected", function(_, ply) sessions[ply] = nil end)
end

--- Drops outstanding confirmations when the catalog or server handler changes. Server only. Returns nothing.
function MODULE:Shutdown()
    if channel and net.Receivers[channel:lower()] == receiver then net.Receivers[channel:lower()] = nil end
    if effects and tree then effects:SetCatalog(tree.Catalog, false) end
    sessions = {}
end
