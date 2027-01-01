--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE
MODULE.Name = "Achievements"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "menu", "admin", "achievementdefs" }

local menu, channel, page
local function send(panel, op, args)
    if panel.Request then return end
    MODULE.State.sequence = (MODULE.State.sequence or 0) % 65535 + 1
    panel.Request, panel.Deadline = MODULE.State.sequence, RealTime() + 8
    net.Start(channel)
    net.WriteUInt(panel.Request, 16)
    net.WriteString(op)
    net.WriteUInt(panel.Data and panel.Data.version or 0, 32)
    if args then
        for _, value in ipairs(args) do net.WriteString(tostring(value)) end
    end
    net.SendToServer()
end

local function receive()
    local id = net.ReadUInt(16)
    if id == 0 then
        local mask = net.ReadUInt(3)
        if MODULE.State.mask ~= mask then
            MODULE.State.mask = mask
            if not IsValid(page) or not page.Editor then menu:Invalidate() end
        end
        return
    end
    if not IsValid(page) or page.Request ~= id then return end
    local ok, message, size = net.ReadBool(), net.ReadString(), net.ReadUInt(16)
    local data
    if size > 0 then
        local raw = util.Decompress(net.ReadData(size), 256 * 1024)
        data = raw and util.JSONToTable(raw, false, true)
    end
    if ok and not data then
        BW.Log.error("[Achievements]", "Invalid catalog response")
        ok, message = false, BW.Config.Text.Rewards.Failure
    end
    page:Result(ok, message, data)
end

local function open(panel, window, id)
    page = panel
    panel.Send = send
    panel:Activate(window, id)
end

--- Registers the three personal views and a separate staff tab. Client only. Returns nothing.
function MODULE:Init()
    if not BW.Config.Achievements.Enabled then return end
    menu, channel = BW.Loader.Modules.menu, BW.Config.Achievements.Message
    local t = BW.TextKeys.Achievements
    net.Receive(channel, receive)
    local function tab(key, icon, flag)
        return { ID = "achievements." .. key, Label = t[key], Icon = icon, Panel = "BWAchievementPage", Open = open,
            Enabled = function() return bit.band(self.State.mask or 0, flag) ~= 0 end }
    end
    menu:RegisterCategory("achievements", {
        Label = t.Category, Icon = "icon16/award_star_gold_1.png", Order = 145,
        Tabs = {
            tab("Lifetime", "icon16/medal_gold_1.png", 1),
            tab("Daily", "icon16/calendar_view_day.png", 2),
            tab("Login", "icon16/date.png", 4)
        }
    })
    local admin = BW.Config.Admin
    if admin.Enabled and admin.Menu then
        menu:Register("admin.achievements", { Category = "admin", Label = t.Category,
            Icon = "icon16/award_star_gold_1.png", Panel = "BWAchievementSettings", Order = 45,
            Open = open, Enabled = function() return BW.HasAccess(LocalPlayer(), "server.edit", false) end })
    end
end

--- Releases owned pages and the private receiver during refresh. Client only. Returns nothing.
function MODULE:Shutdown()
    if menu then
        menu:Unregister("admin.achievements")
        menu:UnregisterCategory("achievements")
    end
    if channel and net.Receivers[channel:lower()] == receive then net.Receivers[channel:lower()] = nil end
    page, menu = nil, nil
end
