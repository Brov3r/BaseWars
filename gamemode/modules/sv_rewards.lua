--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Reward Requests"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "database", "promocodes", "referrals", "requeststats" }

local receiver

---@type BWDatabase # Verifies profile readiness before dispatching requests.
local database
---@type BWPromoCodes # Handles code redemption and admin actions.
local promos
---@type BWReferrals # Handles private invite status and linking requests.
local referrals
local channel
local limits = {}
local counts = { info = 0, link = 1, redeem = 1, list = 1, state = 3, edit = 5, delete = 3 }

local function reply(ply, id, success, message, data)
    if not IsValid(ply) then return end
    net.Start(channel)
    net.WriteUInt(id, 16)
    net.WriteBool(success)
    net.WriteString(message)
    net.WriteString(data and util.TableToJSON(data) or "")
    net.Send(ply)
end

local function receive(bits, ply)
    if not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() or not ply:IsFullyAuthenticated() then return "denied" end
    if bits < 56 or bits > 8192 or bits % 8 ~= 0 then return "invalid" end
    local now, text = RealTime(), BW.TextFor(ply).Rewards
    local limit = limits[ply]
    if not limit then
        limit = {}
        limits[ply] = limit
    end
    local id, action = net.ReadUInt(16), net.ReadString()
    local cfg = BW.Config.Rewards
    local count = action == "create" and 4 + #cfg.PromoCodes.Types or counts[action]
    if not count then return "invalid" end
    -- Switching tabs should not consume a redemption attempt. Suppress repeated cooldown replies.
    if limit[action] and limit[action] > now then
        if not limit.warned or now >= limit.warned then
            limit.warned = now + 0.5
            reply(ply, id, false, text.Wait)
        end
        return "limited"
    end
    limit[action] = now + ((action == "redeem" or action == "link") and 1 or 0.25)
    local referral = action == "info" or action == "link"
    if not referral and action ~= "redeem" and not cfg.PromoCodes.CanManage(ply) then
        reply(ply, id, false, text.Denied)
        return "denied"
    end
    local bytes, args = 3 + #action, {}
    for i = 1, count do
        if bytes >= bits / 8 then return "invalid" end
        local value = net.ReadString()
        if #value > 64 then return "invalid" end
        bytes, args[i] = bytes + #value + 1, value
    end
    if bytes * 8 ~= bits then return "invalid" end
    if action ~= "info" and action ~= "list" then
        if BW.IsJailed(ply) then
            reply(ply, id, false, BW.TextFor(ply).Admin.Jailed)
            return "denied"
        end
        local code = string.Trim(args[1]):upper()
        if #code < 3 or #code > 24 or not code:match("^[A-Z0-9_%-]+$") then
            return reply(ply, id, false, text.Format)
        end
        args[1] = code
    end
    if not database:GetPlayerData(ply, "PlayTime") then return reply(ply, id, false, text.NotReady) end
    if referral then
        reply(ply, id, referrals:Request(ply, args[1]))
    else
        reply(ply, id, promos:Request(ply, action, args))
    end
end

--- Binds private F4 requests to their authenticated sender. Server only. Returns nothing.
function MODULE:Init()
    database = assert(BW.Loader.Modules.database)
    promos = assert(BW.Loader.Modules.promocodes)
    referrals = assert(BW.Loader.Modules.referrals)
    channel = BW.Config.Rewards.Message
    util.AddNetworkString(channel)
    ---@type BWRequestStats # Counts requests without retaining redemption codes.
    local stats = assert(BW.Loader.Modules.requeststats)
    receiver = stats:Watch(channel, receive)
    net.Receive(channel, receiver)
    self:Hook("PlayerDisconnected", function(_, ply) limits[ply] = nil end)
end

--- Leaves no obsolete request callback after a reload. Server only. Returns nothing.
function MODULE:Shutdown()
    if channel and net.Receivers[channel:lower()] == receiver then net.Receivers[channel:lower()] = nil end
    limits = {}
end
