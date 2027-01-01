--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Media Input"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "media", "playback" }

local channel, window, picker, shortcut
local link = Material("icon16/link.png", "smooth")
local cross = Material("icon16/cross.png", "smooth")
local play = Material("icon16/control_play_blue.png", "smooth")
local stop = Material("icon16/control_stop_blue.png", "smooth")
local star = Material("icon16/star.png", "smooth")
local speaker = Material("icon16/sound.png", "smooth")
local film = Material("icon16/film.png", "smooth")
local back = Material("icon16/arrow_left.png", "smooth")

local function closePicker()
    if not picker then return end
    if IsValid(picker) then picker:Remove() end
    picker = nil
    local playback = BW.Loader.Modules.playback
    if playback then playback:SetPreview(nil) end
end

local function close()
    closePicker()
    if IsValid(window) then window:Remove() end
    window = nil
end

local function action(parent, fonts, x, y, width, icon, label, callback)
    local ui, c, s = BW.MenuUI, BW.Config.Colors.Menu, fonts.Scale
    local button = ui.Button(parent)
    ui.Place(button, s, x, y, width, 36)
    button.Paint = function(btn, w, h)
        ui.Rect(btn:IsHovered() and c.Hover or icon == play and c.Selected or c.Row, 0, 0, w, h)
        ui.Icon(icon, 14 * s, h / 2, 16 * s)
        ui.Caption(label, fonts.Label, 42 * s, h / 2, BW.Config.Colors.Text)
        return true
    end
    button.DoClick = callback
end

local function withinReach(ent)
    local ply = LocalPlayer()
    if not IsValid(ply) or not ply:Alive() or not IsValid(ent) then return false end
    local eye = ply:EyePos()
    return ent:NearestPoint(eye):DistToSqr(eye) <= BW.Config.Shop.Distance ^ 2
end

---@class BWYouTubePicker : DHTML # Client-only search page for selecting one video to share.
---@field ConsoleMessage fun(self: BWYouTubePicker, message: string) # Accepts only a requested video selection.

---@class BWYouTubeWindow : EditablePanel # Hosts the browser and the persistent selection toolbar.
---@field PaintOver fun(self: BWYouTubeWindow, w: number, h: number) # Draws a loading indicator below the toolbar in pixel coordinates.

local function browse(ent, fonts, submit)
    if not withinReach(ent) then return close() end
    if IsValid(picker) then return end
    local ui, text, c, s = BW.MenuUI, BW.Config.Text.Media, BW.Config.Colors.Menu, fonts.Scale
    local width = math.min(1240, math.floor((ScrW() - 24) / s))
    local height = math.min(820, math.floor((ScrH() - 24) / s))
    local hint = ui.Fit(text.BrowseHint, fonts.Small, (width - 318) * s)
    local invalid = ui.Fit(text.ChooseVideo, fonts.Small, (width - 318) * s)
    local pending, selected, failed
    local frame = vgui.Create("EditablePanel")
    --- This window paints above the browser until its first frame is available.
    ---@cast frame BWYouTubeWindow
    picker = frame
    window:SetVisible(false)
    BW.Loader.Modules.playback:SetPreview(ent)
    frame:SetSize(width * s, height * s)
    frame:Center()
    frame.Paint = function(_, w, h)
        ui.Rect(c.Header, 0, 0, w, h)
        ui.Caption(failed and invalid or hint, fonts.Small, 140 * s, 30 * s, failed and BW.Config.Colors.Error or c.Muted)
    end
    local view = vgui.Create("DHTML", frame)
    --- Only this browser instance can respond to the local selection button.
    ---@cast view BWYouTubePicker
    ui.Place(view, s, 0, 60, width, height - 60)
    view:SetAllowLua(false)
    -- DHTML skips painting during navigation. Keep the toolbar accessible while the page is blank.
    local pageReady = false
    frame.PaintOver = function(_, w, h)
        if not IsValid(view) then return end
        if view:IsLoading() then pageReady = false
        elseif not pageReady then pageReady = view:GetHTMLMaterial() ~= nil end
        if pageReady then return end
        local top = 60 * s
        ui.Rect(c.Background, 0, top, w, h - top)
        BW.Loader.Modules.playback:DrawLoading(text.WatchLoading, fonts, w / 2, (h + top) / 2)
    end
    local function goBack()
        closePicker()
        if IsValid(window) then
            window:SetVisible(true)
            window:MakePopup()
        end
    end
    action(frame, fonts, 12, 12, 112, back, text.Back, goBack)
    action(frame, fonts, width - 162, 12, 150, play, text.PlayOnTV, function()
        if not IsValid(view) or pending then return end
        pending = RealTime() + 2
        -- YouTube changes the URL without reloading. Read only the ID at the user's explicit click.
        view:RunJavascript([[(function(){
            var id="", path=location.pathname;
            if(location.origin==="https://www.youtube.com" || location.origin==="https://m.youtube.com"){
                if(path==="/watch") id=new URLSearchParams(location.search).get("v");
                else if(/^\/(shorts|live)\//.test(path)) id=path.split("/")[2];
            }
            console.log("bw-select-"+(/^[a-zA-Z0-9_-]{11}$/.test(id) ? id : ""));
        })();]])
    end)
    view.ConsoleMessage = function(_, message)
        if picker ~= frame or not pending or RealTime() > pending then return end
        if type(message) ~= "string" or message:sub(1, 10) ~= "bw-select-" then return end
        pending = nil
        local id = message:match("^bw%-select%-([%w_%-]+)$")
        if id and #id == 11 then selected = BW.Loader.Modules.media:Parse("tv", "https://youtu.be/" .. id) end
        failed = not selected
    end
    frame.Think = function()
        if picker ~= frame then return end
        if not withinReach(ent) then return close() end
        if pending and RealTime() > pending then pending, failed = nil, true end
        if selected then
            BW.Loader.Modules.playback:AwaitVideo(ent)
            submit(selected)
        end
    end
    frame.OnKeyCodePressed = function(_, key)
        if key == KEY_ESCAPE then goBack() end
    end
    frame:MakePopup()
    view:OpenURL("https://www.youtube.com/")
end

local function stationButtons(ent, fonts, rows, choose)
    local ui, c, s = BW.MenuUI, BW.Config.Colors.Menu, fonts.Scale
    local stations, labels = BW.Config.Media.Stations, BW.Config.Text.Media.Stations
    local list = vgui.Create("DScrollPanel", window)
    ui.Place(list, s, 18, 278, 564, rows * 64 - 6)
    ui.StyleScroll(list, s)
    local width = #stations > rows * 2 and 272 or 278
    for i, station in ipairs(stations) do
        local label, url = labels[station.Label], station.URL
        local name = ui.Fit(label.Name, fonts.Label, (width - 56) * s)
        local genre = ui.Fit(label.Genre, fonts.Detail, (width - 56) * s)
        local button = ui.Button(list:GetCanvas())
        ui.Place(button, s, (i - 1) % 2 * (width + 8), math.floor((i - 1) / 2) * 64, width, 56)
        button:SetTooltip(url)
        button.Paint = function(btn, w, h)
            local selected = IsValid(ent) and ent:GetMediaURL() == url
            ui.Rect(selected and c.Selected or btn:IsHovered() and c.Hover or c.Row, 0, 0, w, h)
            if selected then ui.Rect(c.Accent, 0, 0, 3 * s, h) end
            ui.Icon(selected and speaker or play, 14 * s, h / 2, 16 * s)
            ui.Caption(name, fonts.Label, 42 * s, 18 * s, selected and c.Active or BW.Config.Colors.Text)
            ui.Caption(genre, fonts.Detail, 42 * s, 39 * s, c.Muted)
            return true
        end
        button.DoClick = function() choose(url) end
    end
end

local function shiftDown()
    return input.IsKeyDown(KEY_LSHIFT) or input.IsKeyDown(KEY_RSHIFT)
end

local function onUse(_, ply, bind, pressed)
    if not pressed or bind ~= "+use" then return end
    shortcut = nil
    if not shiftDown() or not IsValid(ply) or not ply:Alive() then return end
    local ent = ply:GetEyeTrace().Entity
    if not IsValid(ent) or ent.Media ~= "tv" then return end
    --- Only the TV exposes an interactive YouTube page.
    ---@cast ent BWMediaDevice
    local opened = BW.Loader.Modules.playback:OpenWatch(ent)
    -- Keep the key-down intent across network latency, scoped to this TV and this press.
    shortcut = { ent = ent, expires = RealTime() + 2, opened = opened }
    if opened then return true end
    -- Browsing requires the same server-issued session as the normal controls.
end

local function receive()
    local token, ent = net.ReadUInt(32), net.ReadEntity()
    if not IsValid(ent) or not ent.Media then return end
    --- Only registered shop radios and televisions receive the control session.
    ---@cast ent BWMediaDevice
    if not ent.GetMediaURL then return end
    local request = shortcut
    shortcut = nil
    local matched = request and request.ent == ent and request.expires >= RealTime()
    if matched and request.opened then return end
    local openPicker = ent.Media == "tv" and (matched or shiftDown())
    if openPicker and BW.Loader.Modules.playback:OpenWatch(ent) then return end
    close()
    local ui, c, text = BW.MenuUI, BW.Config.Colors.Menu, BW.Config.Text.Media
    local radio = ent.Media == "radio"
    local rows = radio and math.min(3, math.ceil(#BW.Config.Media.Stations / 2)) or 0
    local height = rows > 0 and 288 + rows * 64 or 232
    local styles = BW.Loader.Fonts.Menu
    local fonts = styles[1]
    local scale = math.min(ScrW() / 640, ScrH() / (height + 28), math.max(1, ScrH() / 1080))
    for _, style in ipairs(styles) do
        if style.Scale <= scale then fonts = style end
    end
    local s, errorText = fonts.Scale, nil
    local hint = ui.Fit(radio and text.Radio or text.TV, fonts.Small, 564 * s)
    local hosts = string.Interpolate(radio and text.RadioHosts or text.Hosts, {
        hosts = table.concat(BW.Config.Media.Hosts, ", "),
        streams = radio and table.concat(BW.Config.Media.StreamHosts, ", ")
    })
    local caption = ui.Fit(radio and text.RadioHint or hosts, fonts.Small, 564 * s)
    local current = BW.Loader.Modules.playback:Status(ent)
    local statusWidth = (radio and 310 or 182) * s
    local status = ui.Fit(current, fonts.Small, statusWidth)
    local title = ent.PrintName
    window = vgui.Create("EditablePanel")
    window:SetSize(600 * s, height * s)
    window:Center()
    local entry = vgui.Create("DTextEntry", window)
    ui.Place(entry, s, 54, 91, 516, 38)
    entry:SetFont(fonts.Body)
    entry:SetDrawLanguageID(false)
    entry:SetText(ent:GetMediaURL())
    entry:SetTooltip(hosts)
    entry.OnChange = function() errorText = nil end
    entry.Paint = function(view)
        view:DrawTextEntryText(BW.Config.Colors.Text, c.Selected, c.Accent)
        return true
    end
    window.Paint = function(_, w, h)
        ui.Rect(c.Border, 0, 0, w, h)
        ui.Rect(c.Background, 1, 1, w - 2, h - 2)
        ui.Rect(c.Header, 1, 1, w - 2, 46 * s)
        ui.Caption(title, fonts.Name, 18 * s, 23 * s, BW.Config.Colors.Text)
        ui.Caption(hint, fonts.Small, 18 * s, 68 * s, BW.Config.Colors.Text)
        ui.Rect(c.Field, 18 * s, 90 * s, w - 36 * s, 40 * s)
        ui.Rect(entry:HasFocus() and c.Accent or c.Border, 18 * s, 129 * s, w - 36 * s, 1)
        ui.Icon(link, 28 * s, 110 * s, 16 * s)
        ui.Caption(errorText or caption, fonts.Small, 18 * s, 150 * s, errorText and BW.Config.Colors.Error or c.Muted)
        ui.Caption(status, fonts.Small, 18 * s, 196 * s, c.Muted)
        if rows > 0 then
            ui.Rect(c.RowBorder, 18 * s, 231 * s, w - 36 * s, 1)
            ui.Icon(star, 18 * s, 255 * s, 16 * s)
            ui.Caption(text.Favorites, fonts.Label, 44 * s, 255 * s, BW.Config.Colors.Text)
        end
    end
    local exit = ui.Button(window)
    ui.Place(exit, s, 554, 0, 46, 46)
    exit:SetTooltip(BW.Config.Text.Menu.Close)
    exit.Paint = function(btn, w, h)
        if btn:IsHovered() then ui.Rect(c.Hover, 1, 1, w - 2, h - 2) end
        ui.Icon(cross, 16 * s, h / 2, 14 * s)
        return true
    end
    exit.DoClick = close

    local function submit(source)
        ui.PlayClick()
        if BW.Config.Debug then BW.Log.debug("[Media/CL]", ent, source == "" and "requesting stop" or "requesting playback") end
        net.Start(channel)
        net.WriteUInt(token, 32)
        net.WriteString(source)
        net.SendToServer()
        close()
    end
    local function start()
        if not IsValid(ent) then return close() end
        -- Rich text pasted from chat can end with a non-breaking space.
        local input = string.Trim((entry:GetText():gsub("\194\160", " ")))
        local source = BW.Loader.Modules.media:Parse(ent.Media, input)
        if source then return submit(source) end
        errorText = text.Invalid
        entry:RequestFocus()
    end
    entry.OnEnter = start
    if not radio then
        action(window, fonts, 212, 178, 130, film, text.YouTube, function() browse(ent, fonts, submit) end)
    end
    action(window, fonts, 350, 178, 112, stop, text.Stop, function() submit("") end)
    action(window, fonts, 470, 178, 112, play, text.Play, start)
    if rows > 0 then
        stationButtons(ent, fonts, rows, function(url)
            entry:SetText(url)
            start()
        end)
    end
    window.OnKeyCodePressed = function(_, key)
        if key == KEY_ESCAPE then close() end
    end
    window.Think = function()
        if not withinReach(ent) then return close() end
        local nextStatus = BW.Loader.Modules.playback:Status(ent)
        if current ~= nextStatus then
            current = nextStatus
            status = ui.Fit(current, fonts.Small, statusWidth)
        end
    end
    if openPicker then return browse(ent, fonts, submit) end
    window:MakePopup()
    entry:RequestFocus()
    entry:SelectAll()
end

--- Opens controls only for an authorized use request. Client only. Returns nothing.
function MODULE:Init()
    channel = BW.Config.Media.Channel
    self:Hook("PlayerBindPress", onUse)
    net.Receive(channel, receive)
end

--- Releases the input window and private receiver on refresh. Client only. Returns nothing.
function MODULE:Shutdown()
    shortcut = nil
    close()
    if channel and net.Receivers[channel:lower()] == receive then net.Receivers[channel:lower()] = nil end
end
