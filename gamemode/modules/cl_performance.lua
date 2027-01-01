--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Server Performance"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "admin", "menu" }

local section = "admin.performance"
---@type BWMenuModule? # F4 registry while the administration category is active.
local menu
local admin, channel, page, latest
local cooldown, refreshInterval
local pending, nextRequest = 0, 0

local function visible()
    return admin.Commands.performance ~= nil and admin:Can(LocalPlayer(), "cmd.performance")
end

local function request()
    local now = RealTime()
    if not IsValid(page) or not visible() or now < pending or now < nextRequest then return end
    pending, nextRequest = now + 6, now + cooldown
    page.Deadline = pending
    -- The regular command path also checks the role, jail state and shared cooldown on the server.
    admin:Send(nil, "run", { "performance", "" })
end

local function open(panel, window)
    page = panel
    panel:Activate(window, request)
    if latest then panel:Display(latest) end
    request()
    if refreshInterval <= 0 then return end

    -- Reopening the section replaces this module's single timer, including after a resize.
    local id
    id = MODULE:Timer("AutoRefresh", refreshInterval, 0, function()
        if not IsValid(panel) or not IsValid(window) or window.Active ~= section or window.Page ~= panel
            or window:IsMarkedForDeletion() or panel:IsMarkedForDeletion() or not visible() then
            timer.Remove(id)
            return
        end
        if window:IsVisible() and panel:IsVisible() then request() end
    end)
end

local function receive(bits)
    if not visible() or bits < 9 then return end
    local count = net.ReadUInt(9)
    if count > 300 or (count == 0 and bits ~= 9) or (count > 0 and bits < 213) then return end
    local data = { samples = {}, ranking = {}, incidents = {}, users = {} }
    if count > 0 then
        local ranked, incidents = net.ReadUInt(4), net.ReadUInt(5)
        local users, events = net.ReadUInt(4), net.ReadUInt(5)
        if ranked > 10 or incidents > 20 or users > 10 or events > 20 then return end
        local channels = #BW.Config.AntiLag.Network.Channels + 2
        local size = 213 + count * 131 + ranked * 96 + incidents * 99 + users * (114 + channels * 40) + events * 125
        if bits ~= size then return end
        data.target = math.Round(net.ReadFloat(), 1)
        data.gap = net.ReadUInt(32)
        data.players = net.ReadUInt(16)
        data.entities = net.ReadUInt(32)
        data.active = net.ReadUInt(16)
        data.memory = net.ReadUInt(32)
        data.ping = net.ReadUInt(16)
        data.loss = net.ReadUInt(10) / 10
        data.time = os.date(BW.Config.Text.AntiLag.Clock)
        for i = 1, count do
            data.samples[i] = {
                age = net.ReadUInt(9), level = net.ReadUInt(2) + 1,
                tps = net.ReadUInt(16) / 10, spawn = net.ReadUInt(16) / 10, blocked = net.ReadUInt(16) / 10,
                active = net.ReadUInt(16), requests = net.ReadUInt(16), bytes = net.ReadUInt(24), rejected = net.ReadUInt(16) / 10
            }
            local sample = data.samples[i]
            if sample.active == 65535 then sample.active = nil end
            if sample.requests == 65535 then
                sample.requests, sample.bytes, sample.rejected = nil, nil, nil
            else
                sample.requests = sample.requests / 10
            end
        end
        for i = 1, ranked do
            data.ranking[i] = {
                id = net.ReadUInt(32), props = net.ReadUInt(16), active = net.ReadUInt(16),
                spawn = net.ReadUInt(16), blocked = net.ReadUInt(16)
            }
        end
        for i = 1, incidents do
            data.incidents[i] = {
                stamp = net.ReadUInt(32), duration = net.ReadUInt(32), level = net.ReadUInt(2) + 1,
                low = net.ReadUInt(16) / 10, peak = net.ReadUInt(16), ongoing = net.ReadBool()
            }
        end
        for i = 1, users do
            local row = {
                id = net.ReadUInt(32), rate = net.ReadUInt(16) / 10, peak = net.ReadUInt(16),
                bytes = net.ReadUInt(24), rejected = net.ReadUInt(24), level = net.ReadUInt(2) + 1,
                counts = {}, drops = {}
            }
            for j = 1, channels do
                row.counts[j], row.drops[j] = net.ReadUInt(20), net.ReadUInt(20)
            end
            data.users[i] = row
        end
        for i = 1, events do
            data.incidents[incidents + i] = {
                stamp = net.ReadUInt(32), duration = net.ReadUInt(32), kind = net.ReadUInt(2) + 1,
                level = net.ReadUInt(2) + 1, id = net.ReadUInt(32), peak = net.ReadUInt(24), ongoing = net.ReadBool()
            }
        end
        if events > 0 then
            table.sort(data.incidents, function(a, b) return a.stamp > b.stamp end)
        end
    end
    -- The retry deadline may have passed while a response was in transit.
    local requested = pending ~= 0
    latest, pending, nextRequest = data, 0, RealTime() + cooldown
    if IsValid(page) then
        page:Display(data)
    elseif not requested then
        -- A chat command opens the tab. A late reply to a closed tab should leave it closed.
        if menu and not menu:OpenSection(section) then LocalPlayer():ChatPrint(BW.Config.Text.Admin.Invalid) end
    end
end

--- Adds the role-filtered tab once the administration category exists. Client only. Returns nothing.
function MODULE:Init()
    if not BW.Config.Admin.Enabled or not BW.Config.Admin.Menu or not BW.Config.AntiLag.Enabled then return end
    admin = BW.Loader.Modules.admin
    menu = assert(BW.Loader.Modules.menu)
    channel = BW.Config.AntiLag.Message
    local override = BW.Config.Admin.Commands.performance
    cooldown = math.max(2, override and override.Cooldown or 0)
    refreshInterval = BW.Config.AntiLag.RefreshInterval
    if refreshInterval > 0 then refreshInterval = math.max(refreshInterval, cooldown + 0.5) end
    menu:Register(section, {
        Category = "admin", Order = 25, Label = BW.Config.Text.AntiLag.Title,
        Icon = "icon16/chart_line.png", Panel = "BWPerformance", Open = open, Enabled = visible
    })
    net.Receive(channel, receive)
end

--- Releases the tab and its private snapshot on reload. Client only. Returns nothing.
function MODULE:Shutdown()
    if menu then menu:Unregister(section) end
    if channel and net.Receivers[channel:lower()] == receive then net.Receivers[channel:lower()] = nil end
    admin, menu, channel, page, latest = nil, nil, nil, nil, nil
    pending, nextRequest = 0, 0
end
