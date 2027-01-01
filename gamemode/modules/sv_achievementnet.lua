--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE
MODULE.Name = "Achievement Requests"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "achievements" }

local channel, catalog, tracker, counts
local limits, synced = {}, {}

local function visibility(ply)
    local cfg = catalog.Settings
    local mask = cfg.Enabled and ((cfg.Lifetime and 1 or 0) + (cfg.Daily and 2 or 0) + (cfg.Login and 4 or 0)) or 0
    net.Start(channel)
    net.WriteUInt(0, 16)
    net.WriteUInt(mask, 3)
    net.Send(ply)
    synced[ply] = mask
end

local function reply(ply, id, ok, message, data)
    local packed = data and util.Compress(util.TableToJSON(data)) or ""
    if data and (#packed == 0 or #packed > 60000) then
        BW.Log.error("[Achievements]", "Could not pack catalog", #packed)
        ok, message, packed = false, BW.TextFor(ply).Rewards.Failure, ""
    end
    net.Start(channel)
    net.WriteUInt(id, 16)
    net.WriteBool(ok)
    net.WriteString(message or "")
    net.WriteUInt(#packed, 16)
    if #packed > 0 then net.WriteData(packed, #packed) end
    net.Send(ply)
end

-- Remote F4 operations have no world target. Progress, account and prices never come from the reader.
local function receive(bits, ply)
    if not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() or not ply:IsConnected() or not ply:IsFullyAuthenticated()
        or bits < 88 or bits > 4096 or bits % 8 ~= 0 or not BW.Config.Achievements.Enabled then return end
    local now = RealTime()
    local nextSlot = math.max(now, limits[ply] or 0)
    if nextSlot - now > 0.6 then return end
    limits[ply] = nextSlot + 0.25
    local id, op, version = net.ReadUInt(16), net.ReadString(), net.ReadUInt(32)
    local bytes, count = 7 + #op, counts[op]
    if id == 0 or not count or bytes + count > bits / 8 then return end
    local text, cfg = BW.TextFor(ply), BW.Config.Admin
    if op ~= "view" and (not cfg.Enabled or not cfg.Menu or BW.IsJailed(ply)
        or not BW.Loader.Modules.admin:Can(ply, "server.edit")) then
        return reply(ply, id, false, text.Admin.Denied)
    end
    local args = {}
    for i = 1, count do
        if bytes >= bits / 8 then return end
        local value = net.ReadString()
        bytes = bytes + #value + 1
        if #value > 72 or value:find("%c") or not utf8.len(value) then return end
        args[i] = value
    end
    if bytes * 8 ~= bits then return end
    if op == "view" then
        if not catalog.Settings.Enabled then return reply(ply, id, false, text.Achievements.Disabled) end
        local view = tracker:View(ply)
        if not view then return reply(ply, id, false, text.Rewards.NotReady) end
        return reply(ply, id, true, "", view)
    end
    local ok, message = true, ""
    if op ~= "editor" then
        ok, message = catalog:Edit(ply, version, op, args)
        if not ok then return reply(ply, id, false, message) end
        if op == "schedule" or op == "reset" and args[1] == "settings" then
            for recipient in pairs(synced) do
                if IsValid(recipient) then visibility(recipient) end
            end
        end
    end
    reply(ply, id, ok, message, { rows = catalog.Rows, settings = catalog.Settings,
        custom = catalog.CustomSchedule, version = catalog.Version })
end

--- Exposes one private read channel and a permission-gated catalog editor. Server only. Returns nothing.
function MODULE:Init()
    if not BW.Config.Achievements.Enabled then return end
    local modules = BW.Loader.Modules
    catalog, tracker = modules.achievementcatalog, modules.achievements
    local defs = modules.achievementdefs
    counts = { view = 0, editor = 0, save = 10, reset = 1, schedule = #defs.Switches + #defs.Numbers }
    channel = BW.Config.Achievements.Message
    util.AddNetworkString(channel)
    net.Receive(channel, receive)
    self:Hook("StartCommand", function(_, ply, cmd)
        if synced[ply] == nil and not ply:IsBot() and not cmd:IsForced() and ply:IsFullyAuthenticated() then
            visibility(ply)
            tracker:Join(ply)
        end
    end)
    self:Hook("PlayerDisconnected", function(_, ply) limits[ply], synced[ply] = nil, nil end)
end

--- Releases the private receiver and transient connection state. Server only. Returns nothing.
function MODULE:Shutdown()
    if channel and net.Receivers[channel:lower()] == receive then net.Receivers[channel:lower()] = nil end
    limits, synced = {}, {}
end
