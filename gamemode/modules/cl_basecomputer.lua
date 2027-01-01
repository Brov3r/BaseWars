--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Base Computer"
MODULE.Author = "Brov3r"

local channel, window, token, list, fonts, rows, summary
local icon = Material("icon16/computer.png", "smooth")
local cross = Material("icon16/cross.png", "smooth")

local function close(notify)
    if notify and token then
        net.Start(channel)
        net.WriteUInt(token, 32)
        net.SendToServer()
    end
    if IsValid(window) then window:Remove() end
    window, token, list, rows, summary = nil, nil, nil, nil, nil
end

local function open(serial)
    close(false)
    local ui, colors, text = BW.MenuUI, BW.Config.Colors.Menu, BW.Config.Text.Computer
    local styles = BW.Loader.Fonts.Menu
    fonts = styles[1]
    local scale = math.min(ScrW() / 1000, ScrH() / 600, math.max(1, ScrH() / 1080))
    for _, style in ipairs(styles) do
        if style.Scale <= scale then fonts = style end
    end
    local s = fonts.Scale
    local width, height = math.min(ScrW() - 24, 980 * s), math.min(ScrH() - 24, 580 * s)
    rows, token, summary = {}, serial, ""
    window = vgui.Create("EditablePanel")
    window:SetSize(width, height)
    window:Center()
    window.Paint = function(_, w, h)
        ui.Rect(colors.Border, 0, 0, w, h)
        ui.Rect(colors.Background, 1, 1, w - 2, h - 2)
        ui.Rect(colors.Header, 1, 1, w - 2, 50 * s)
        ui.Icon(icon, 14 * s, 25 * s, 16 * s)
        ui.Caption(text.Title, fonts.Name, 40 * s, 25 * s, BW.Config.Palette.White)
        ui.Caption(summary, fonts.Small, 14 * s, 70 * s, colors.Active)
        local y, span = 104 * s, w - 36 * s
        ui.Caption(text.Device, fonts.Small, 20 * s, y, colors.Muted)
        ui.Caption(text.Health, fonts.Small, 10 * s + span * 0.25, y, colors.Muted)
        ui.Caption(text.Power, fonts.Small, 10 * s + span * 0.36, y, colors.Muted)
        ui.Caption(text.Status, fonts.Small, 10 * s + span * 0.49, y, colors.Muted)
        ui.Caption(text.Production, fonts.Small, 10 * s + span * 0.60, y, colors.Muted)
    end
    local exit = ui.Button(window)
    exit:SetPos(width - 50 * s, 0)
    exit:SetSize(50 * s, 50 * s)
    exit:SetTooltip(text.Close)
    exit.Paint = function(btn, w, h)
        if btn:IsHovered() then ui.Rect(colors.Hover, 1, 1, w - 2, h - 2) end
        ui.Icon(cross, w / 2 - 7 * s, h / 2, 14 * s)
        return true
    end
    exit.DoClick = function() close(true) end
    list = vgui.Create("DScrollPanel", window)
    list:SetPos(10 * s, 122 * s)
    list:SetSize(width - 20 * s, height - 132 * s)
    ui.StyleScroll(list, s)
    window.OnKeyCodePressed = function(_, key)
        if key == KEY_ESCAPE then close(true) end
    end
    window:MakePopup()
end

local function add(id)
    local ui, colors, text = BW.MenuUI, BW.Config.Colors.Menu, BW.Config.Text.Computer
    local s, white = fonts.Scale, BW.Config.Palette.White
    local row = { id = id, currency = BW.Config.Economy.Currency }
    rows[id] = row
    local panel = vgui.Create("DPanel", list)
    panel:Dock(TOP)
    panel:SetTall(44 * s)
    panel:DockMargin(0, 0, 0, 3 * s)
    row.panel = panel
    panel.Paint = function(_, w, h)
        ui.Rect(colors.Header, 0, 0, w, h)
        ui.Caption(row.nameLabel, fonts.Small, 10 * s, h / 2, white)
        ui.Caption(row.hpLabel, fonts.Small, w * 0.25, h / 2, white)
        ui.Caption(row.powerLabel, fonts.Small, w * 0.36, h / 2, white)
        ui.Caption(row.status, fonts.Small, w * 0.49, h / 2, row.ink)
        if row.rate then ui.Caption(row.rate, fonts.Detail, w * 0.60, h / 2, colors.Muted) end
    end
    local button = ui.Button(panel)
    row.button = button
    button:Dock(RIGHT)
    button:DockMargin(0, 6 * s, 6 * s, 6 * s)
    button:SetWide(72 * s)
    button.Paint = function(btn, w, h)
        ui.Rect(btn:IsHovered() and colors.Hover or colors.Background, 0, 0, w, h)
        ui.Caption(row.disabled and text.Enable or text.Disable, fonts.ButtonSmall, w / 2, h / 2,
            row.disabled and colors.Active or white, TEXT_ALIGN_CENTER)
        return true
    end
    button.DoClick = function()
        if not token then return end
        net.Start(channel)
        net.WriteUInt(token, 32)
        net.WriteUInt(id, 32)
        net.WriteBool(not row.disabled)
        net.SendToServer()
    end
    return row
end

local function read()
    local id = net.ReadUInt(32)
    if not net.ReadBool() then
        if rows[id] then rows[id].panel:Remove() end
        rows[id] = nil
        return
    end
    local row, text = rows[id] or add(id), BW.Config.Text.Computer
    local class, state = net.ReadString(), net.ReadString()
    row.button:SetVisible(net.ReadBool())
    row.disabled = net.ReadBool()
    row.health, row.max, row.watts = net.ReadUInt(24), net.ReadUInt(24), net.ReadUInt(32)
    row.generator = net.ReadBool()
    if row.generator then row.used = net.ReadUInt(32) end
    if net.ReadBool() then
        row.paper, row.heat, row.income = net.ReadUInt(16), net.ReadUInt(8), net.ReadUInt(32)
        row.rate = BW.MenuUI.Fit(string.Interpolate(text.Printer, row), fonts.Detail, list:GetWide() * 0.285)
    end
    row.name = BW.Config.Text.Shop.Items[class]
    row.nameLabel = BW.MenuUI.Fit(string.Interpolate(text.Name, row), fonts.Small, list:GetWide() * 0.22)
    row.hpLabel = string.Interpolate(text.HP, row)
    row.powerLabel = string.Interpolate(row.generator and text.Generator or text.Watts, row)
    row.status = row.disabled and text.Off or BW.Config.Text.EntityInfo.Electric[state]
    row.online = state ~= "Waiting" and state ~= "Idle"
    row.ink = row.online and BW.Config.Colors.Success or BW.Config.Colors.Menu.Muted
end

local function receive()
    local serial = net.ReadUInt(32)
    if serial == 0 then return close(false) end
    if net.ReadBool() then open(serial) end
    if token ~= serial or not IsValid(window) then return end
    for _ = 1, net.ReadUInt(8) do read() end
    local stats = { count = 0, usage = 0, output = 0, income = 0, currency = BW.Config.Economy.Currency }
    for _, row in pairs(rows) do
        stats.count = stats.count + 1
        stats.income = stats.income + (row.income or 0)
        if row.generator then
            if row.online then stats.output = stats.output + row.watts end
        elseif not row.disabled then
            stats.usage = stats.usage + row.watts
        end
    end
    summary = string.Interpolate(BW.Config.Text.Computer.Summary, stats)
end

--- Receives only this player's active console updates. Client only. Returns nothing.
function MODULE:Init()
    channel = BW.Config.Computer.Channel
    net.Receive(channel, receive)
end

--- Releases the private menu on reload. Client only. Returns nothing.
function MODULE:Shutdown()
    close(true)
    if channel and net.Receivers[channel:lower()] == receive then net.Receivers[channel:lower()] = nil end
end
