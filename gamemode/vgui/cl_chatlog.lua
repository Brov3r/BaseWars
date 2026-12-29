---@class BWChatMessage # Immutable local snapshot, independent of the sender's current entity and faction.
---@field time number # RealTime in seconds when the message arrived.
---@field icon IMaterial # Server or role badge shown only on the first line.
---@field parts table[] # Ordered text and Silk runs with their display colors.
---@field plain string # Copyable message body with the original emoji shortcodes.
---@field mentioned? boolean # True for incoming messages addressed to the local player.
---@field stamp? string # Client-local clock at delivery, absent for history predating timestamps.
---@field player? Player # Original author, absent for system messages and possibly disconnected.
---@field uid? integer # Session user ID captured before the author's player slot could be reused.

---@class BWChatScrollBar : DVScrollBar # Derma scrollbar tracking the visible part of the chat history.
---@field btnGrip DScrollBarGrip # Draggable handle created by Derma.

---@class BWChatLog : DPanel # Scrollable history and the passive feed share one set of measured lines.
---@field Bar BWChatScrollBar # Only visible in the open window when messages overflow the viewport.
---@field History BWChatMessage[] # Messages retained by the client module between panel rebuilds.
---@field Lines table[] # Cached rows in reading order, each pointing back to its source message.
---@field Offset integer # Number of lines scrolled up from the newest message.
---@field Count integer # Number of rows the viewport can display.
---@field Step integer # Vertical distance in pixels between adjacent baselines.
---@field DigitWidth integer # Widest clock digit in pixels at the current chat scale.
---@field Style table # Scaled chat fonts supplied by the loader.
---@field Options table # Client display duration, timestamp and animation preferences.
---@field CopiedUntil? number # Real time in seconds until the copy confirmation expires.
---@field LinkCursor? boolean # Whether the pointer is over a clickable part of a URL.
local PANEL = {}
local round = math.Round

-- A long URL or a word without spaces must break on UTF-8 boundaries.
local function splitWord(word, width)
    local last = 0
    for boundary in word:gmatch(utf8.charpattern .. "()") do
        if last > 0 and surface.GetTextSize(word:sub(1, boundary - 1)) > width then break end
        last = boundary - 1
    end
    if last == 0 then return word, "" end
    return word:sub(1, last), word:sub(last + 1)
end

local function linkPreview(self, url)
    -- Keep the actual destination visible in the header without covering the hovered line.
    surface.SetFont(self.Style.Detail)
    local width = self:GetWide() - round(26 * self.Style.Scale)
    if surface.GetTextSize(url) <= width then return url end
    local suffix = BW.Config.Text.Notify.Ellipsis
    local prefix = splitWord(url, width - surface.GetTextSize(suffix))
    return prefix .. suffix
end

local function layoutStamp(self, line, stamp, x, gap)
    local font, color = self.Style.Detail, BW.Config.Colors.TextMuted
    local first, spare = #line + 1, 0
    surface.SetFont(font)
    for char in stamp:gmatch(utf8.charpattern) do
        local width = surface.GetTextSize(char)
        line[#line + 1] = { x = x, text = char, font = font, color = color }
        if char:match("%d") then spare = spare + self.DigitWidth - width end
        x = x + width
    end

    -- Spread the space saved by narrow digits inside the clock so both edges stay fixed.
    if spare > 0 and #line > first then
        for i = first + 1, #line do
            line[i].x = line[i].x + round(spare * (i - first) / (#line - first))
        end
        x = x + spare
    end

    local separator = string.Trim(BW.Config.Text.ChatBox.TimeSeparator)
    if separator ~= "" then
        x = x + gap
        line[#line + 1] = { x = x, text = separator, font = font, color = color }
        x = x + surface.GetTextSize(separator)
    end
    return x + gap
end

local function layoutMessage(self, message)
    local style, lines = self.Style, self.Lines
    local gap = round(7 * style.Scale)
    -- Keep the mention gutter clear on every row so mentions do not shift the columns.
    local indent = gap + self.IconSize + gap
    -- Reserve the track even before overflow so older messages never need to be rewrapped.
    local right = self.Bar:GetX() - gap
    local x, line
    local function nextLine()
        line = { message = message }
        lines[#lines + 1] = line
        x = indent
    end
    nextLine()
    line[1] = { x = gap, icon = message.icon }
    if self.Options.Timestamps == 1 and message.stamp and message.stamp ~= "" then
        x = layoutStamp(self, line, message.stamp, x, gap)
    end
    -- Player labels include spaces for the console. Use the same pixel gap up to the speaker here.
    local header = message.uid ~= nil
    for _, part in ipairs(message.parts) do
        if part.icon then
            if x + self.IconSize > right then nextLine() end
            line[#line + 1] = { x = x, icon = part.icon }
            x = x + self.IconSize + round(2 * style.Scale)
        else
            local text = header and string.Trim(part.text) or part.text
            local font = part.bold and style.Name or style.Body
            local preview = part.named and linkPreview(self, part.url)
            surface.SetFont(font)
            local run
            if text:match("^%s+$") then x = x + surface.GetTextSize(text) end
            for word in text:gmatch("%s*%S+%s*") do
                local width = surface.GetTextSize(word)
                if x > indent and x + width > right then
                    nextLine()
                    run = nil
                end
                while word ~= "" and width > right - indent do
                    local chunk
                    chunk, word = splitWord(word, right - indent)
                    line[#line + 1] = { x = x, text = chunk, font = font, color = part.color,
                        url = part.url, preview = preview, speaker = part.speaker, width = surface.GetTextSize(chunk) }
                    nextLine()
                    width = surface.GetTextSize(word)
                end
                -- Batch adjacent words so each colored span needs only one draw call per line.
                if run then
                    run.text = run.text .. word
                    if run.url or run.speaker then run.width = surface.GetTextSize(run.text) end
                else
                    run = { x = x, text = word, font = font, color = part.color,
                        url = part.url, preview = preview, speaker = part.speaker, width = width }
                    line[#line + 1] = run
                end
                x = x + width
            end
            if header then
                if text ~= "" then x = x + gap end
                header = not part.speaker
            end
        end
    end
end

--- Moves the history and its grip together. Client only. Returns nothing.
---@param offset number # Lines above the newest message, clamped by the scrollbar.
function PANEL:ScrollTo(offset)
    self.Bar:SetScroll((#self.Lines - self.Count - offset) * self.Step)
end

--- Converts Derma's negative pixel offset from the top to whole lines from the bottom. Client only. Returns nothing.
---@param offset number # Negative scroll distance in pixels, zero at the oldest line.
function PANEL:OnVScroll(offset)
    self.Offset = math.max(0, #self.Lines - self.Count - round(-offset / self.Step))
end

local function syncBar(self)
    self.Bar:SetUp(self:GetTall(), #self.Lines * self.Step)
    self:ScrollTo(self.Offset)
end

--- Derma controls support per-instance paint and mouse callbacks.
---@diagnostic disable: inject-field
local function createBar(self)
    local bar = vgui.Create("DVScrollBar", self)
    --- DVScrollBar creates its grip during initialization.
    ---@cast bar BWChatScrollBar
    local width = round(8 * self.Style.Scale)
    bar:SetPos(self:GetWide() - width, 0)
    bar:SetSize(width, self:GetTall())
    bar:SetHideButtons(true)
    bar.OnMouseWheeled = function(_, delta) return self:OnMouseWheeled(delta) end
    bar.Paint = function(_, w, h)
        draw.RoundedBox(round(w / 2), 0, 0, w, h, BW.Config.Colors.ChatBox.Input)
    end
    bar.btnGrip.Paint = function(grip, w, h)
        local colors = BW.Config.Colors
        draw.RoundedBox(round(w / 2), 0, 0, w, h, grip:IsHovered() and colors.Accent or colors.TextMuted)
    end
    return bar
end
---@diagnostic enable: inject-field

--- Reflows retained messages after a font or resolution change. Client only. Returns nothing.
---@param history BWChatMessage[] # Bounded history owned by the chat module.
---@param style table # Font names and scale for the new viewport.
---@param count integer # Number of visible lines, at least one.
---@param step integer # Height of one visible line in pixels.
---@param options table # Client preferences used for this layout and the passive feed.
function PANEL:Configure(history, style, count, step, options)
    self.Options = options
    self.History, self.Style = history, style
    self.Count, self.Step = count, step
    self.IconSize = round(16 * style.Scale)
    self.DigitWidth = 0
    if options.Timestamps == 1 then
        surface.SetFont(style.Detail)
        for digit = 0, 9 do
            local width = surface.GetTextSize(tostring(digit))
            self.DigitWidth = math.max(self.DigitWidth, width)
        end
    end
    self.Lines, self.Offset = {}, 0
    self.Bar = createBar(self)
    for _, message in ipairs(history) do layoutMessage(self, message) end
    syncBar(self)
end

--- Appends one message without jumping away from older lines being read. Client only. Returns nothing.
---@param message BWChatMessage # Formatted server or player message.
function PANEL:Push(message)
    local history, lines = self.History, self.Lines
    local previous = #lines
    history[#history + 1] = message
    layoutMessage(self, message)
    if self.Offset > 0 then self.Offset = self.Offset + #lines - previous end
    while #history > math.max(1, BW.Config.ChatBox.History) do
        local oldest = table.remove(history, 1)
        while lines[1] and lines[1].message == oldest do table.remove(lines, 1) end
    end
    syncBar(self)
end

local function underCursor(self)
    if not self:IsHovered() then return end
    local x, y = self:CursorPos()
    local index = #self.Lines - self.Offset - self.Count + math.floor(y / self.Step) + 1
    local line = self.Lines[index]
    if not line then return end
    for _, run in ipairs(line) do
        if (run.url or run.speaker) and x >= run.x and x < run.x + run.width then
            if run.url then return line, run.url, run.preview end
            local ply = line.message.player
            if IsValid(ply) and ply:UserID() == line.message.uid then return line, nil, nil, ply end
        end
    end
    return line
end

--- Looks up the destination behind the hovered Markdown label. Client only.
---@return string? address # Fitted URL for the header, or nil outside a named link.
function PANEL:GetLinkPreview()
    local _, _, address = underCursor(self)
    return address
end

--- Scrolls through the open history. Client only.
---@param delta number # Signed mouse wheel steps, positive for older lines.
---@return boolean handled # Always consumes wheel input over the log.
function PANEL:OnMouseWheeled(delta)
    self:ScrollTo(self.Offset + delta * 3)
    return true
end

--- Opens a link or author menu on left click and copies raw text on right click. Client only. Returns nothing.
---@param button number # Mouse button from the engine.
function PANEL:OnMousePressed(button)
    local line, url, _, ply = underCursor(self)
    if not line then return end
    if button == MOUSE_LEFT and url then gui.OpenURL(url) end
    if button == MOUSE_LEFT and ply then
        local owner = self:GetParent()
        --- The log is a direct child of the chat window.
        ---@cast owner BWChatBox
        owner:ShowPlayerMenu(ply, line.message.uid)
    end
    if button ~= MOUSE_RIGHT then return end
    SetClipboardText(line.message.plain)
    self.CopiedUntil = RealTime() + 1.5
end

--- Draws premeasured lines in the HUD or in the open chat box. Client only. Returns nothing.
---@param left number # Left edge in the current drawing context, in pixels.
---@param top number # Top edge in the current drawing context, in pixels.
---@param open boolean # True for scrollable history, false for the transparent fading feed.
function PANEL:DrawLines(left, top, open)
    local config, now = BW.Config.ChatBox, RealTime()
    local alpha = surface.GetAlphaMultiplier()
    local hover, link, speaker
    if open then
        local preview
        hover, link, preview, speaker = underCursor(self)
        local clickable = link ~= nil or speaker ~= nil
        if self.LinkCursor ~= clickable then
            self.LinkCursor = clickable
            self:SetCursor(clickable and "hand" or "arrow")
        end
    end
    local last = #self.Lines - (open and self.Offset or 0)
    local size, shadow = self.IconSize, round(2 * self.Style.Scale)
    for i = last, math.max(1, last - self.Count + 1), -1 do
        local row = self.Lines[i]
        local age = now - row.message.time
        local expired = age - self.Options.DisplayTime
        if not open and expired >= config.FadeTime then break end
        local fade = not open and expired >= 0 and 1 - expired / config.FadeTime or 1
        local enter = self.Options.Animation == 1 and math.Clamp(age / 0.18, 0, 1) or 1
        surface.SetAlphaMultiplier(alpha * fade * enter)
        local y = top + (self.Count - (last - i) - 0.5) * self.Step
        -- Keep open history hitboxes still while new messages fade in.
        if not open and enter < 1 then y = y + round(8 * self.Style.Scale * (1 - enter) ^ 2) end
        if hover and row.message == hover.message then
            surface.SetDrawColor(BW.Config.Colors.ChatBox.Hover)
            surface.DrawRect(left, y - self.Step / 2, self.Bar:GetX(), self.Step)
        end
        if row.message.mentioned then
            surface.SetDrawColor(BW.Config.Colors.ChatBox.Mention)
            surface.DrawRect(left, y - self.Step / 2, round(3 * self.Style.Scale), self.Step)
        end
        for _, run in ipairs(row) do
            local x = left + run.x
            if run.icon then
                surface.SetMaterial(run.icon)
                local iconY = round(y - size / 2)
                if not open then
                    surface.SetDrawColor(BW.Config.Palette.Black)
                    surface.DrawTexturedRect(x + shadow, iconY + shadow, size, size)
                end
                surface.SetDrawColor(BW.Config.Palette.White)
                surface.DrawTexturedRect(x, iconY, size, size)
            else
                if not open then
                    BW.MenuUI.Caption(run.text, run.font, x + shadow, y + shadow, BW.Config.Palette.Black)
                end
                local highlighted = hover and hover.message == row.message
                    and ((link and link == run.url) or (speaker and run.speaker))
                local color = highlighted and BW.Config.Palette.LightSky or run.color
                BW.MenuUI.Caption(run.text, run.font, x, y, color)
                if highlighted then
                    surface.SetDrawColor(color)
                    surface.DrawRect(x, round(y + size / 2), run.width, math.max(1, round(self.Style.Scale)))
                end
            end
        end
    end
    surface.SetAlphaMultiplier(alpha)
end

--- Paints the scrollable history inside the chat panel. Client only.
---@return boolean handled # True to suppress the default panel background.
function PANEL:Paint()
    self:DrawLines(0, 0, true)
    return true
end

vgui.Register("BWChatLog", PANEL, "DPanel")
