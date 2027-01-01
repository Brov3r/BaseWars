--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Raids"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "menu", "factions", "bigint", "chatformat", "chatbox" }

local menu, cfg, page, state

local function request(op, id)
    net.Start(cfg.ActionMessage)
    net.WriteUInt(op, 2)
    if op == 3 then
        net.WriteUInt(id, 32)
    else
        net.WriteUInt(id or 0, 16)
        net.WriteUInt(LocalPlayer():GetFactionID() or 0, 16)
    end
    net.SendToServer()
end

local function side()
    local group = { label = net.ReadString(), members = {} }
    for i = 1, net.ReadUInt(8) do group.members[i] = { name = net.ReadString() } end
    return group
end

local function progress(raid)
    local id = net.ReadUInt(32)
    if not raid or raid.id and raid.id ~= id then return end
    raid.id = id
    local lost, total = net.ReadString(), net.ReadString()
    if lost ~= raid.destroyed or total ~= raid.total then
        local big = BW.Loader.Modules.bigint
        raid.destroyed, raid.total = lost, total
        raid.winning = big.Compare(big.Add(lost, lost), total) >= 0
        raid.revision = (raid.revision or 0) + 1
    end
    for _, member in ipairs(raid.attack.members) do member.untilTime = net.ReadFloat() end
end

local function tint(color)
    return string.format("<#%02X%02X%02X>", color.r, color.g, color.b)
end

local function announce(kind)
    local attack, attackColor = net.ReadString(), net.ReadColor(false)
    local defense, defenseColor = net.ReadString(), net.ReadColor(false)
    local t, modules = BW.Config.Text.Raids, BW.Loader.Modules
    local template, amount = t.ChatStart, nil
    local economy = BW.Config.Economy
    if kind == 3 then
        template = net.ReadBool() and t.ChatWin or t.ChatDefense
        amount = string.Comma(net.ReadString(), economy.Separator)
    end
    local body = tint(BW.Config.Colors.ChatBox.Message)
    -- Parse trusted colors before substituting names so a player's name cannot inject formatting.
    local line = string.Interpolate(template, {
        attack = tint(attackColor) .. "{attack}" .. body,
        defense = tint(defenseColor) .. "{defense}" .. body,
        earnings = tint(BW.Config.Colors.Success) .. t.ChatEarnings .. body
    })
    local parts = modules.chatformat:Parse(body .. line, {
        attack = attack, defense = defense,
        currency = economy.Currency, amount = amount
    })
    if parts then modules.chatbox:PrintNotice(parts) end
end

local function receive()
    local kind = net.ReadUInt(2)
    if kind >= 2 then return announce(kind) end
    if kind == 1 then return progress(state.raid) end
    local scanned, previous = net.ReadBool(), state.raid
    state.ready, state.rest = net.ReadFloat(), net.ReadFloat()
    state.count, state.reports = net.ReadUInt(8), {}
    for i = 1, net.ReadUInt(8) do
        state.reports[i] = {
            uid = net.ReadUInt(16), count = net.ReadUInt(8), expires = net.ReadFloat(),
            reward = net.ReadString(), problem = net.ReadString()
        }
    end
    table.sort(state.reports, function(a, b) return a.expires > b.expires end)
    state.raid = nil
    if net.ReadBool() then
        state.raid = { canEnd = net.ReadBool(), ends = net.ReadFloat(), attack = side(), defense = side() }
        progress(state.raid)
    end
    if not IsValid(page) then return end
    page.Dirty = true
    local nextTab = scanned and "raids.intel" or state.raid and not previous and "raids.active"
    if nextTab and page.Tab ~= nextTab then
        -- Selecting another raid tab reuses the panel and already has a fresh server snapshot.
        page.OpeningFromSync = true
        page.Window:Select(nextTab)
        page.OpeningFromSync = nil
    end
end

local function activate(panel, window, id)
    page = panel
    panel:Activate(window, id, state, request)
    if not panel.OpeningFromSync then request(0) end
end

--- Register the shared F4 page and private state receiver. Client only. Returns nothing.
function MODULE:Init()
    menu = assert(BW.Loader.Modules.menu)
    cfg, state = BW.Config.Raids, self.State
    state.reports = state.reports or {}
    net.Receive(cfg.StateMessage, receive)
    local t = BW.TextKeys.Raids
    menu:RegisterCategory("raids", {
        Label = t.Category, Icon = "icon16/bomb.png", Order = 110,
        Tabs = {
            { ID = "raids", Label = t.Scanner, Icon = "icon16/magnifier.png", Panel = "BWRaidMenu", Open = activate },
            { ID = "raids.intel", Label = t.Intel, Icon = "icon16/report.png", Panel = "BWRaidMenu", Open = activate },
            { ID = "raids.active", Label = t.Active, Icon = "icon16/shield.png", Panel = "BWRaidMenu", Open = activate }
        }
    })
end

--- Release the F4 page and owned receiver during refresh. Client only. Returns nothing.
function MODULE:Shutdown()
    if menu then menu:UnregisterCategory("raids") end
    page = nil
    local key = cfg.StateMessage:lower()
    if net.Receivers[key] == receive then net.Receivers[key] = nil end
end
