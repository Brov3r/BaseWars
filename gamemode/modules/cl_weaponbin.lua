--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Weapon Bin Menu"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "entityinfo" }

local channel, window
local briefcase = Material("icon16/briefcase.png", "smooth")
local cross = Material("icon16/cross.png", "smooth")

local function close()
    if IsValid(window) then window:Remove() end
    window = nil
end

local function addCase(list, fonts, token, index, class, ammo)
    local ui, colors, text = BW.MenuUI, BW.Config.Colors.Menu, BW.Config.Text.Storage
    local scale = fonts.Scale
    local row = ui.Button(list)
    row:Dock(TOP)
    row:SetTall(math.Round(54 * scale))
    row:DockMargin(0, 0, 0, math.Round(4 * scale))
    local name = BW.Loader.Modules.entityinfo:WeaponName(class)
    local label = ui.Fit(name, fonts.Body, list:GetWide() - 112 * scale)
    local rounds = string.Interpolate(text.Rounds, { count = ammo })
    local tint = ui.Transition()
    row:SetTooltip(name)
    row.Paint = function(btn, w, h)
        local hover = btn:IsHovered()
        ui.Rect(tint(hover and colors.Selected or colors.Row), 0, 0, w, h)
        ui.Caption(label, fonts.Body, 12 * scale, h * 0.33, BW.Config.Palette.White)
        ui.Caption(rounds, fonts.Small, 12 * scale, h * 0.72, colors.Muted)
        ui.Caption(text.Take, fonts.ButtonSmall, w - 14 * scale, h / 2, colors.Accent, TEXT_ALIGN_RIGHT)
        return true
    end
    row.DoClick = function()
        ui.PlayClick()
        net.Start(channel)
        net.WriteUInt(token, 32)
        net.WriteUInt(index, 8)
        net.SendToServer()
        close()
    end
end

local function receive()
    local token, bin = net.ReadUInt(32), net.ReadEntity()
    local count, capacity = net.ReadUInt(8), net.ReadUInt(8)
    if not IsValid(bin) or count == 0 then return end
    close()
    local ui, colors = BW.MenuUI, BW.Config.Colors.Menu
    local styles = BW.Loader.Fonts.Menu
    local fonts = styles[1]
    for _, style in ipairs(styles) do
        if style.Scale <= math.min(ScrW() / 460, ScrH() / 560, math.max(1, ScrH() / 1080)) then fonts = style end
    end
    local s = fonts.Scale
    local pad, header, width = math.Round(10 * s), math.Round(46 * s), math.Round(392 * s)
    local height = math.min(count, 7) * (math.Round(54 * s) + math.Round(4 * s))
    local title = string.Interpolate(BW.Config.Text.Storage.Menu, { count = count, capacity = capacity })
    window = vgui.Create("EditablePanel")
    window:SetSize(width, header + height + pad * 2)
    window:Center()
    window.Paint = function(_, w, h)
        ui.Rect(colors.Border, 0, 0, w, h)
        ui.Rect(colors.Background, 1, 1, w - 2, h - 2)
        ui.Rect(colors.Header, 1, 1, w - 2, header)
        ui.Icon(briefcase, pad * 1.5, header / 2, 16 * s)
        ui.Caption(title, fonts.Name, pad * 4, header / 2, BW.Config.Palette.White)
    end
    local exit = ui.Button(window)
    exit:SetPos(width - header, 0)
    exit:SetSize(header, header)
    exit:SetTooltip(BW.Config.Text.Menu.Close)
    exit.Paint = function(btn, w, h)
        if btn:IsHovered() then ui.Rect(colors.Hover, 1, 1, w - 2, h - 2) end
        ui.Icon(cross, w / 2 - 7 * s, h / 2, 14 * s)
        return true
    end
    exit.DoClick = close
    local list = vgui.Create("DScrollPanel", window)
    list:SetPos(pad, header + pad)
    list:SetSize(width - pad * 2, height)
    ui.StyleScroll(list, s)
    for i = 1, count do
        addCase(list, fonts, token, i, net.ReadString(), net.ReadUInt(31))
    end
    window.OnKeyCodePressed = function(_, key)
        if key == KEY_ESCAPE then close() end
    end
    window.Think = function()
        local ply = LocalPlayer()
        if not IsValid(ply) or not ply:Alive() or not IsValid(bin) then return close() end
        local eye = ply:EyePos()
        if bin:NearestPoint(eye):DistToSqr(eye) > BW.Config.Shop.Distance ^ 2 then close() end
    end
    window:MakePopup()
    window:RequestFocus()
end

--- Opens the menu only in response to a server-approved use. Client only. Returns nothing.
function MODULE:Init()
    channel = BW.Config.Equipment.BinMessage
    net.Receive(channel, receive)
end

--- Removes any stale menu and releases its receiver. Client only. Returns nothing.
function MODULE:Shutdown()
    close()
    if channel and net.Receivers[channel:lower()] == receive then net.Receivers[channel:lower()] = nil end
end
