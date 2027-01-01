---@class BWChatEntry : DTextEntry # Native single-line editor with Derma's history enabled.
---@field History string[] # Previously submitted lines ordered from oldest to newest.
---@field HistoryPos integer # Current history index or zero for a fresh draft.
---@field m_bLoseFocusOnClickAway boolean # Derma's default click-away behavior, disabled while browsing messages.

---@class BWChatBox : EditablePanel # Movable chat window shared by the editor and passive message feed.
---@field FinishDrag fun(cancelResize?: boolean) # Releases mouse capture and discards an unfinished resize when closing.
---@field Log BWChatLog # History shared with the passive HUD feed.
---@field Entry BWChatEntry # Text editor used to submit chat and commands.
---@field Sent table<boolean, string[]> # Separate input histories for public and team chat.
---@field Transport BWChat # Sends the draft using its original chat channel.
---@field Matcher BWChatMentions # Current client nickname matcher.
---@field Options table # Numeric preferences resolved at layout time.
---@field Defaults table # Reset values fitted to the current screen before opening the dialog.
---@field Limits table # Width and height ranges in pixels shared by the resize grips and settings sliders.
---@field Background Color # Private copy of the chat background at the chosen opacity.
---@field Suggestions BWChatSuggestions # List of matching players or commands above the input.
---@field Dialog? BWChatSettingsDialog # Settings popup while editing archived preferences.
---@field Actions? DMenu # Context menu for the selected message's author.
---@field Counter? string # Current UTF-8 length and limit, hidden when the editor is empty.
---@field Warning? string # Length or rate warning shown while a draft cannot be sent.
---@field Picker DScrollPanel # Grid of allowed Silk emoji.
---@field TeamOnly boolean # True for native team chat, which the server restricts to faction members.
---@field Channel string # Localized label for the selected channel.
---@field CopyHint string # Copy shortcut fitted beside the channel at the selected font size.
---@field Hint string # Input placeholder or a reminder that faction chat requires membership.
---@field Style table # Current font names and viewport scale.
---@field Input table # Pixel bounds and corner radius shared by the entry background and its buttons.
local PANEL = {}
local ui, round = BW.MenuUI, math.Round
local smile = Material("icon16/emoticon_smile.png", "smooth")
local send = Material("icon16/arrow_right.png", "smooth")
local world = Material("icon16/world.png", "smooth")
local group = Material("icon16/group.png", "smooth")
local linkIcon = Material("icon16/link.png", "smooth")
local gear = Material("icon16/cog.png", "smooth")

local function replaceText(entry, value, caret)
    entry:SetText(value)
    entry:SetCaretPos(caret or utf8.len(entry:GetText()))
    entry:OnTextChanged()
    entry:RequestFocus()
end

local function insertEmoji(self, code)
    local entry = self.Entry
    local value = utf8.force(entry:GetText())
    local caret = math.Clamp(entry:GetCaretPos(), 0, utf8.len(value))
    -- GMod advances by n characters from the first byte. An empty field has no starting byte.
    local pos = caret == 0 and 1 or utf8.offset(value, caret) or #value + 1
    self.Picker:Hide()
    replaceText(entry, value:sub(1, pos - 1) .. code .. value:sub(pos), caret + utf8.len(code))
end

local function measureDraft(self, raw)
    local value = string.Trim((raw:gsub("%c", " ")))
    local count = utf8.len(value)
    if not count then
        value = utf8.force(value)
        count = utf8.len(value)
    end
    local limit, text = BW.Config.ChatBox.MaxLength, BW.Config.Text.ChatBox
    self.Counter, self.Warning = nil, nil
    if count > limit then
        self.Warning = string.Interpolate(text.TooLong, { count = count, limit = limit })
    elseif count > 0 then
        self.Counter = string.Interpolate(text.Length, { count = count, limit = limit })
    end
    return value
end

local function submit(self)
    local value = measureDraft(self, self.Entry:GetText())
    if value ~= "" then
        if self.Warning or not self.Transport:Send(value, self.TeamOnly) then
            self.Warning = self.Warning or BW.Config.Text.ChatBox.SlowDown
            self.Entry:RequestFocus()
            return
        end
        self.Entry:AddHistory(value)
        while #self.Entry.History > math.max(1, BW.Config.ChatBox.History) do table.remove(self.Entry.History, 1) end
    end
    self:CloseChat()
end

--- Derma controls support per-instance input and paint callbacks.
---@diagnostic disable: inject-field
local function iconButton(self, parent, image, hint, click, rightRadius)
    local button = ui.Button(parent)
    button:SetTooltip(hint)
    button.Paint = function(btn, w, h)
        if btn:IsHovered() and rightRadius then
            draw.RoundedBoxEx(rightRadius, 0, 0, w, h, BW.Config.Colors.ChatBox.Hover, false, true, false, true)
        elseif btn:IsHovered() then
            surface.SetDrawColor(BW.Config.Colors.ChatBox.Hover)
            surface.DrawRect(0, 0, w, h)
        end
        local size = round(16 * self.Style.Scale)
        ui.Icon(image, (w - size) / 2, h / 2, size)
        return true
    end
    button.DoClick = click
    return button
end

-- Keep the opposite edge fixed even when the cursor moves past a size limit.
local function resizeAxis(origin, size, delta, direction, limits, screen)
    if direction == 0 then return origin, size end
    local available = direction < 0 and origin + size or screen - origin
    local length = math.Clamp(size + direction * delta, limits.min, math.min(limits.max, available))
    return direction < 0 and origin + size - length or origin, length
end

local function setupWindow(self, client, defaultX, defaultY, footerSize)
    local cfg, s = self.Options, self.Style.Scale
    local w, h = self:GetWide(), self:GetTall()
    local screenW, screenH = ScrW(), ScrH()
    -- Store fractions of the free space so the window stays on screen after resizing.
    local maxX, maxY = screenW - w, screenH - h
    self:SetPos(cfg.PositionX >= 0 and round(cfg.PositionX * maxX) or defaultX,
        cfg.PositionY >= 0 and round(cfg.PositionY * maxY) or defaultY)
    local active, startX, startY, grabX, grabY, dirX, dirY
    local x, y, width, height
    self.FinishDrag = function(cancelResize)
        if not active then return end
        local grip = active
        active = nil
        grip:MouseCapture(false)
        local resized = width ~= w or height ~= h
        if resized and cancelResize then return end
        if not resized and x == startX and y == startY then return end
        cfg.PositionX = x / math.max(1, screenW - width)
        cfg.PositionY = y / math.max(1, screenH - height)
        client.settings:SavePosition(cfg.PositionX, cfg.PositionY)
        if resized then
            -- Wrapping shortcuts onto another row would change automatic height after a horizontal drag.
            local keepHeight = height ~= h or footerSize(width) ~= footerSize(w)
            client.settings:SaveSize(width ~= w and width or nil, keepHeight and height or nil)
            client.rebuild()
        end
    end
    local function move(grip)
        if grip ~= active then return end
        if not input.IsMouseDown(MOUSE_LEFT) then return self.FinishDrag() end
        local mx, my = input.GetCursorPos()
        local dx, dy = mx - grabX, my - grabY
        if dirX == 0 and dirY == 0 then
            x, y = math.Clamp(startX + dx, 0, maxX), math.Clamp(startY + dy, 0, maxY)
            self:SetPos(x, y)
            return
        end
        x, width = resizeAxis(startX, w, dx, dirX, self.Limits.Width, screenW)
        y, height = resizeAxis(startY, h, dy, dirY, self.Limits.Height, screenH)
    end
    local function release(grip, button)
        if grip ~= active or button ~= MOUSE_LEFT then return end
        self.Entry:RequestFocus()
        self.FinishDrag()
    end
    local function handle(cursor, horizontal, vertical, left, top, wide, tall)
        local grip = vgui.Create("DPanel", self)
        grip:SetPos(left, top)
        grip:SetSize(wide, tall)
        grip:SetPaintBackground(false)
        grip:SetCursor(cursor)
        grip:SetKeyboardInputEnabled(false)
        if horizontal ~= 0 or vertical ~= 0 then grip:SetZPos(2) end
        grip.OnMousePressed = function(_, button)
            if button ~= MOUSE_LEFT or active then return end
            active, dirX, dirY = grip, horizontal, vertical
            startX, startY = self:GetPos()
            grabX, grabY = input.GetCursorPos()
            x, y, width, height = startX, startY, w, h
            grip:MouseCapture(true)
        end
        grip.OnCursorMoved, grip.OnMouseReleased = move, release
        return grip
    end

    local edge, corner = round(5 * s), round(10 * s)
    handle("sizeall", 0, 0, 0, 0, w, round(36 * s))
    handle("sizewe", -1, 0, 0, corner, edge, h - 2 * corner)
    handle("sizewe", 1, 0, w - edge, corner, edge, h - 2 * corner)
    handle("sizens", 0, -1, corner, 0, w - 2 * corner, edge)
    handle("sizens", 0, 1, corner, h - edge, w - 2 * corner, edge)
    handle("sizenwse", -1, -1, 0, 0, corner, corner)
    handle("sizenesw", 1, -1, w - corner, 0, corner, corner)
    handle("sizenesw", -1, 1, 0, h - corner, corner, corner)
    local grip = handle("sizenwse", 1, 1, w - corner, h - corner, corner, corner)
    grip.Paint = function(panel)
        local colors = BW.Config.Colors
        surface.SetDrawColor(panel:IsHovered() and colors.Accent or colors.TextMuted)
        local endAt = corner - round(2 * s)
        surface.DrawLine(0, endAt, endAt, 0)
        surface.DrawLine(edge, endAt, endAt, edge)
    end

    -- Preview the bounds without rewrapping the entire history on each mouse event.
    self.PaintOver = function()
        if not active or (dirX == 0 and dirY == 0) then return end
        local previous = DisableClipping(true)
        surface.SetDrawColor(BW.Config.Colors.ChatBox.Hover)
        surface.DrawRect(x - startX, y - startY, width, height)
        surface.SetDrawColor(BW.Config.Colors.Accent)
        surface.DrawOutlinedRect(x - startX, y - startY, width, height, round(2 * s))
        DisableClipping(previous)
    end
end

local function setupEntry(self)
    local entry = vgui.Create("DTextEntry", self)
    --- DTextEntry initializes the history list and cursor in its native Init.
    ---@cast entry BWChatEntry
    self.Entry = entry
    entry:SetFont(self.Style.Body)
    entry:SetDrawLanguageID(false)
    entry:SetAllowNonAsciiCharacters(true)
    -- Leave room to edit pasted text above the limit instead of silently sending a truncated draft.
    entry:SetMaximumCharCount(BW.Config.ChatBox.MaxLength * 4 + 1)
    entry:SetTabbingDisabled(true)
    entry:SetHistoryEnabled(true)
    entry.m_bLoseFocusOnClickAway = false
    entry.OnChange = function(box)
        if not self:IsVisible() then return end
        local raw = box:GetText()
        measureDraft(self, raw)
        self.Suggestions:Refresh(raw)
        hook.Run("ChatTextChanged", raw)
    end
    entry.OnEnter = function() submit(self) end
    local original = entry.OnKeyCodeTyped
    entry.OnKeyCodeTyped = function(box, key)
        local list = self.Suggestions
        if list:IsVisible() and #list.Matches > 0 and (key == KEY_UP or key == KEY_DOWN) then
            list:MoveSelection(key == KEY_UP and -1 or 1)
            return
        end
        if key == KEY_TAB then
            local completed
            if list:IsVisible() then
                if #list.Matches == 0 then return end
                completed = list:Choice()
            else
                completed = hook.Run("OnChatTab", box:GetText())
            end
            -- Replacing the draft immediately opens suggestions for the next argument.
            list:Hide()
            if type(completed) == "string" then replaceText(box, completed) end
            return
        end
        original(box, key)
    end
    entry.Paint = function(box, _, h)
        local colors = BW.Config.Colors
        if box:GetText() == "" then
            ui.Caption(self.Hint, self.Style.Body, 3, h / 2, colors.TextMuted)
        end
        box:DrawTextEntryText(colors.Text, colors.ChatBox.Hover, colors.Accent)
        return true
    end
end

local function setupPicker(self, emojis)
    local s, text = self.Style.Scale, BW.Config.Text.ChatBox
    local field = self.Input
    local right = field.x + field.w
    local picker = vgui.Create("DScrollPanel", self)
    self.Picker = picker
    local cell, pad = round(32 * s), round(6 * s)
    local columns = math.max(1, math.min(8, math.floor((field.w - 2 * pad - 16) / cell)))
    local w = columns * cell + 2 * pad + 16
    local h = math.min(math.ceil(#emojis / columns) * cell + 2 * pad, field.y - pad * 2)
    picker:SetSize(w, h)
    picker:SetPos(right - w, field.y - h - pad)
    picker:SetZPos(5)
    picker.Paint = function(_, wide, tall)
        draw.RoundedBox(pad, 0, 0, wide, tall, BW.Config.Colors.Surface)
    end
    for i, emoji in ipairs(emojis) do
        local code = emoji.code
        local button = iconButton(self, picker:GetCanvas(), emoji.icon, code, function() insertEmoji(self, code) end)
        button:SetSize(cell, cell)
        button:SetPos(pad + (i - 1) % columns * cell, pad + math.floor((i - 1) / columns) * cell)
    end
    picker:Hide()
    local toggle = iconButton(self, self, smile, text.Picker, function()
        self.Suggestions:Hide()
        picker:SetVisible(not picker:IsVisible())
        self.Entry:RequestFocus()
    end)
    toggle:SetVisible(#emojis > 0)
    toggle:SetPos(right - 2 * field.h, field.y)
    toggle:SetSize(field.h, field.h)
    local submitButton = iconButton(self, self, send, text.Send, function() submit(self) end, field.radius)
    submitButton:SetPos(right - field.h, field.y)
    submitButton:SetSize(field.h, field.h)
end

local function setupLinks(self, links, cell, columns, client)
    local field = self.Input
    local top = field.y + field.h + round(5 * self.Style.Scale)
    for i, link in ipairs(links) do
        local url = link.url
        local button = iconButton(self, self, link.icon, link.hint, function()
            if url then gui.OpenURL(url) end
        end)
        button:SetPos(field.x + (i - 1) % columns * cell, top + math.floor((i - 1) / columns) * cell)
        button:SetSize(cell, cell)
        if not url then
            button:SetEnabled(false)
            button:SetAlpha(110)
        end
    end
    local settings = iconButton(self, self, gear, BW.Config.Text.ChatBox.Settings.Title, function()
        if IsValid(self.Dialog) then return end
        self.Picker:Hide()
        self.Suggestions:Hide()
        local dialog = vgui.Create("BWChatSettingsDialog")
        --- The settings control owns its temporary values until the user applies them.
        ---@cast dialog BWChatSettingsDialog
        self.Dialog = dialog
        dialog:Setup(self, client.settings, client.rebuild)
    end)
    settings:SetSize(cell, cell)
    settings:SetPos(field.x + field.w - cell, top)
end

--- Builds the controls once per layout and measures the retained history. Client only. Returns nothing.
---@param history BWChatMessage[] # Current session's messages in arrival order.
---@param sent table<boolean, string[]> # Public and team messages available to the arrow keys.
---@param emojis table[] # Allowed shortcodes and their preloaded materials in display order.
---@param links table[] # Visible shortcuts in config order, with nil URLs for unconfigured destinations.
---@param client table # Active chat sender, matcher, preference store and rebuild callback.
function PANEL:Setup(history, sent, emojis, links, client)
    self:Hide()
    self.Sent = sent
    self.Transport, self.Matcher = client.transport, client.matcher
    local styles = BW.Loader.Fonts.ChatBox
    local target = math.min(ScrW() / 1280, ScrH() / 1080)
    local style = styles[1]
    for i = 2, #styles do
        if math.abs(styles[i].Scale - target) < math.abs(style.Scale - target) then style = styles[i] end
    end
    local s = style.Scale
    local cfg = client.settings:Read(s)
    self.Options, self.Defaults = cfg, client.settings:Read(s, true)
    self.Style = client.settings:Fonts(cfg, style)
    local panel = BW.Config.Colors.ChatBox.Panel
    self.Background = Color(panel.r, panel.g, panel.b, round(cfg.Opacity * 255 / 100))
    local margin = round(BW.Config.HUD.Margin * s)
    local inset, cell = round(10 * s), round(26 * s)
    local _, chatTop = chat.GetChatBoxPos()
    local y = round(math.min(chatTop > 0 and chatTop or ScrH(), ScrH() * 0.58))
    local space = ScrH() - round((BW.Config.HUD.Dimensions.Avatar + 2 * BW.Config.HUD.Margin) * s)
    local function footerSize(width)
        local columns = math.max(1, math.floor((width - 2 * inset) / cell) - 1)
        return math.max(1, math.ceil(#links / columns)) * cell, columns
    end
    local minWidth = math.min(round(280 * s), ScrW() - 2 * margin)
    -- Even the narrowest layout must fit the shortcut rows and one full line at maximum size.
    local minHeight = round(134 * s) + footerSize(minWidth)
    self.Limits = {
        Width = { min = minWidth, max = ScrW() - 2 * margin },
        Height = { min = math.min(minHeight, space - margin), max = space - margin }
    }
    local function fit(options)
        local limits = self.Limits
        options.Width = math.Clamp(options.Width, limits.Width.min, limits.Width.max)
        local footer, columns = footerSize(options.Width)
        local controls = round(90 * s) + footer
        if not options.Height then
            -- Preserve the original line-based layout until a pixel height is chosen.
            local room = space - math.min(y, round(ScrH() / 3)) - controls
            local rows = math.min(math.floor(options.Lines), math.floor(room / options.LegacyStep))
            options.Height = controls + rows * options.LegacyStep
        end
        options.Height = math.Clamp(options.Height, limits.Height.min, limits.Height.max)
        return footer, columns, options.Height - controls
    end
    fit(self.Defaults)
    local footer, columns, available = fit(cfg)
    local w, h = cfg.Width, cfg.Height
    local step = round((math.max(self.Style.Size, 16) + cfg.Spacing) * s)
    local count = math.max(1, math.floor(available / step))
    self:SetSize(w, h)
    setupWindow(self, client, margin, math.max(margin, math.min(y, space - h)), footerSize)
    local log = vgui.Create("BWChatLog", self)
    --- The chat log control is registered before client modules start.
    ---@cast log BWChatLog
    self.Log = log
    log:SetPos(round(12 * s), round(36 * s) + available - count * step)
    log:SetSize(w - round(24 * s), count * step)
    log:Configure(history, self.Style, count, step, cfg)

    -- One set of rounded edges avoids seams at fractional UI scales.
    local field = { x = inset, y = h - footer - inset - round(36 * s), w = w - 2 * inset,
        h = round(36 * s), radius = round(5 * s) }
    self.Input = field
    local entryX = inset + round(7 * s)
    local controls = #emojis > 0 and 2 or 1
    setupEntry(self)
    self.Entry:SetPos(entryX, field.y)
    self.Entry:SetSize(field.x + field.w - controls * field.h - entryX, field.h)
    setupPicker(self, emojis)
    local list = vgui.Create("BWChatSuggestions", self)
    --- The suggestion list completes the draft independently of command dispatch.
    ---@cast list BWChatSuggestions
    self.Suggestions = list
    list:Setup(self, function(value) replaceText(self.Entry, value) end)
    setupLinks(self, links, cell, columns, client)
    local latest = ui.Button(self)
    self.Latest = latest
    latest:SetZPos(1)
    latest:SetPos(w - round(164 * s), 0)
    latest:SetSize(round(152 * s), round(34 * s))
    latest.Paint = function(btn, wide, tall)
        local c = BW.Config.Colors
        ui.Caption(BW.Config.Text.ChatBox.Latest, style.Detail, wide, tall / 2,
            btn:IsHovered() and c.Text or c.Accent, TEXT_ALIGN_RIGHT)
        return true
    end
    latest.DoClick = function()
        log:ScrollTo(0)
        self.Entry:RequestFocus()
    end
    latest:Hide()
end
---@diagnostic enable: inject-field

--- Opens local actions for the author of a delivered player message. Client only. Returns nothing.
---@param ply Player # Connected player whose nickname was clicked.
---@param uid integer # Session user ID used to reject a recycled entity slot.
function PANEL:ShowPlayerMenu(ply, uid)
    if not IsValid(ply) or ply:UserID() ~= uid then return end
    self.Suggestions:Hide()
    self.Picker:Hide()
    if IsValid(self.Actions) then self.Actions:Remove() end
    local menu, text = DermaMenu(), BW.Config.Text
    self.Actions = menu
    local function option(label, icon, action)
        menu:AddOption(label, function()
            if not IsValid(self) or not IsValid(ply) or ply:UserID() ~= uid then return end
            action()
            self.Entry:RequestFocus()
        end):SetIcon(icon)
    end
    option(text.ChatBox.Mention, "icon16/comment_add.png", function()
        local draft = self.Entry:GetText()
        if draft:find("%S$") then draft = draft .. " " end
        local name = string.Trim(utf8.force(ply:Nick()))
        replaceText(self.Entry, draft .. string.Interpolate(text.ChatBox.MentionCode, { name = name }))
        self.Suggestions:Hide()
    end)
    if not ply:IsBot() then
        option(text.Factions.Menu.Profile, "icon16/user.png", function() ply:ShowProfile() end)
        option(text.Factions.Menu.CopyID, "icon16/page_copy.png", function() SetClipboardText(ply:SteamID()) end)
    end
    if ply ~= LocalPlayer() then
        local muted = ply:IsMuted()
        option(muted and text.Scoreboard.Unmute or text.Scoreboard.Mute,
            muted and "icon16/sound.png" or "icon16/sound_mute.png", function() ply:SetMuted(not ply:IsMuted()) end)
    end
    menu:Open()
end

--- Opens the requested channel without changing the engine's recipient rules. Client only. Returns nothing.
---@param teamOnly boolean # True when the player used the team chat binding.
function PANEL:OpenChat(teamOnly)
    local text = BW.Config.Text.ChatBox
    self.TeamOnly = teamOnly
    self.Channel = teamOnly and (BW.Config.Factions.Enabled and text.Faction or text.Team) or text.Global
    surface.SetFont(self.Style.Heading)
    local space = self:GetWide() - 60 * self.Style.Scale - surface.GetTextSize(self.Channel)
    surface.SetFont(self.Style.Detail)
    self.CopyHint = surface.GetTextSize(text.CopyHint) <= space and text.CopyHint
        or ui.Fit(text.CopyHintShort, self.Style.Detail, space)
    self.Hint = text.Placeholder
    local ply = LocalPlayer()
    --- The chat module requires the faction accessors before creating this panel.
    ---@cast ply BWFactionPlayer
    if teamOnly and BW.Config.Factions.Enabled and IsValid(ply) and not ply:InFaction() then
        self.Hint = BW.Config.Text.Factions.NoFaction
    end
    self.Hint = ui.Fit(self.Hint, self.Style.Body, self.Entry:GetWide() - 6)
    -- Up in public chat must never recall a private message.
    self.Entry.History = self.Sent[teamOnly]
    self.Entry.HistoryPos = 0
    self.Log:ScrollTo(0)
    self:Show()
    self:MakePopup()
    self.Entry:RequestFocus()
    hook.Run("StartChat", teamOnly)
end

--- Releases input and resets the draft without clearing received messages. Client only. Returns nothing.
function PANEL:CloseChat()
    if not self:IsVisible() then return end
    self.FinishDrag(true)
    if IsValid(self.Dialog) then self.Dialog:Remove() end
    if IsValid(self.Actions) then self.Actions:Remove() end
    self.Dialog, self.Actions = nil, nil
    self.Suggestions:Hide()
    self.Picker:Hide()
    self.Entry:KillFocus()
    self:Hide()
    self.Entry:SetText("")
    self.Counter, self.Warning = nil, nil
    self.Log:ScrollTo(0)
    hook.Run("FinishChat")
    hook.Run("ChatTextChanged", "")
end

--- Draws the interactive background and channel label. Client only.
---@param w number # Panel width in pixels.
---@param h number # Panel height in pixels.
---@return boolean handled # Always true to replace the default background.
function PANEL:Paint(w, h)
    local s, c, t = self.Style.Scale, BW.Config.Colors, BW.Config.Text.ChatBox
    draw.RoundedBox(round(8 * s), 0, 0, w, h, self.Background)
    local field = self.Input
    draw.RoundedBox(field.radius, field.x, field.y, field.w, field.h, c.ChatBox.Input)
    local preview = self.Log:GetLinkPreview()
    local showLatest = self.Log.Offset > 0 and not self.Warning and not preview
    if self.Latest:IsVisible() ~= showLatest then self.Latest:SetVisible(showLatest) end
    if preview then
        ui.Icon(linkIcon, 12 * s, 18 * s, 16 * s)
        ui.Caption(preview, self.Style.Detail, 36 * s, 18 * s, c.Accent)
        return true
    end
    ui.Icon(self.TeamOnly and group or world, 12 * s, 18 * s, 16 * s)
    if self.Warning then
        ui.Caption(self.Warning, self.Style.Detail, 36 * s, 18 * s, c.Error)
        return true
    end
    ui.Caption(self.Channel, self.Style.Heading, 36 * s, 18 * s, self.TeamOnly and c.Success or c.Accent)
    if not showLatest then
        local copied = self.Log.CopiedUntil and self.Log.CopiedUntil > RealTime()
        local hint = (copied and t.Copied) or self.Counter or self.CopyHint
        local color = copied and c.Success or c.TextMuted
        ui.Caption(hint, self.Style.Detail, w - 12 * s, 18 * s, color, TEXT_ALIGN_RIGHT)
    end
    return true
end

vgui.Register("BWChatBox", PANEL, "EditablePanel")
