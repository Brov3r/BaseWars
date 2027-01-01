---@class BWScoreboardPlayer : BWFactionPlayer # Player with public profile readers on the client.
---@field GetLevel? fun(self: BWScoreboardPlayer): integer? # Current level, absent until synchronized.
---@field GetKarma? fun(self: BWScoreboardPlayer): integer? # Signed karma, absent until synchronized.
---@field GetFirstJoin fun(self: BWScoreboardPlayer): integer? # Unix time of first login, absent before the profile arrives.
---@field GetPlayTime fun(self: BWScoreboardPlayer): integer? # Recorded seconds on this server, absent before synchronization.
---@field GetTotalKills fun(self: BWScoreboardPlayer): integer? # Lifetime player kills, absent before synchronization.
---@field GetTotalDeaths fun(self: BWScoreboardPlayer): integer? # Lifetime deaths, absent before synchronization.

---@class BWScoreboardBar : DVScrollBar # Scrollbar with a narrow grip beside the roster.
---@field btnGrip DScrollBarGrip # Draggable control created by Derma.

---@class BWScoreboardRow : DButton # Player control with cached sort keys independent of its clipped text.
---@field Player BWScoreboardPlayer # Player represented by the button.
---@field Data table # Display values shared with the expanded details.
---@field Details? DPanel # Expanded or closing panel, absent while collapsed.
---@field Expansion number # Current progress from zero to one while the panel exists.

---@class BWScoreboard : EditablePanel # Full-screen Tab overlay with one expandable player at a time.
---@field Config table # Config used for the last layout, replaced on Lua refresh.
---@field RoleIcons table<string, IMaterial> # Silk badges indexed by exact server user group.
---@field List DScrollPanel # Scrollable rows below the fixed column headings.
---@field Rows table<Player, BWScoreboardRow> # Existing row controls reused across roster changes.
---@field Roster Player[] # Read-only engine player list used for the last layout.
---@field Order BWScoreboardRow[] # Local rows sorted by faction, nickname and connection ID.
---@field NextUpdate number # Earliest real time in seconds to check for changed player data.
---@field Selected? Player # Expanded player, absent when all rows are collapsed.
---@field Details? DPanel # Actions for the expanded player, removed on collapse or disconnect.
---@field Compact boolean # Move the actions below the profile when all columns cannot fit side by side.
---@field DetailHeight number # Height of a fully expanded panel in pixels.
---@field AnimatedAt? number # Previous animation step in real seconds, absent when the rows are stationary.
---@field Fonts table # Font names and scale for the current viewport.
---@field Width number # Roster width in pixels, excluding the scrollbar.
---@field Left number # Screen position of the left edge of the roster in pixels.
---@field Top number # Screen position of the first row in pixels.
---@field Columns table # Shared horizontal offsets and text limits in pixels.
---@field Title string # Current server name fitted to the roster width.
---@field TitleFont string # Largest available heading size that fits the current server name.
---@field Count string # Localized footer including bots.
local PANEL = {}
local ui = BW.MenuUI
local caption, icon, fit = ui.Caption, ui.Icon, ui.Fit
local round = math.Round

local materials = {}
local function silk(name)
    if not materials[name] then
        materials[name] = Material("icon16/" .. name .. ".png", "smooth")
    end
    return materials[name]
end

local icons = {
    user = silk("user"), group = silk("group"), bot = silk("computer"), rights = silk("shield"),
    expand = silk("bullet_arrow_down"), collapse = silk("bullet_arrow_up"),
    joined = silk("calendar"), time = silk("clock"), kills = silk("gun"), deaths = silk("user_gray"),
    profile = silk("user_go"), copy = silk("page_copy"), copied = silk("tick"),
    sound = silk("sound"), muted = silk("sound_mute"), ping = silk("transmit")
}

local function loadRoleIcons()
    local badges = {}
    for group, role in pairs(BW.Config.Roles) do
        local path = role.PrefixIcon
        local name = type(path) == "string" and path:match("^icon16/([%w_]+)%.png$")
        if name then
            local image = silk(name)
            if not image:IsError() then badges[group] = image end
        end
    end
    return badges
end

local function fill(color, w, h)
    surface.SetDrawColor(color)
    surface.DrawRect(0, 0, w, h)
end

local function columns(self, x, y, data)
    local pos, font, white = self.Columns, self.Fonts.Body, BW.Config.Palette.White
    caption(data.Name, font, x + pos.Name, y, data.NameColor or white)
    caption(data.Faction, font, x + pos.Faction, y, data.FactionColor or white, TEXT_ALIGN_CENTER)
    caption(data.Level, font, x + pos.Level, y, white, TEXT_ALIGN_CENTER)
    if data.Wanted then
        local offset = 9 * self.Fonts.Scale
        caption(data.Karma, self.Fonts.Detail, x + pos.Karma, y - offset, data.KarmaColor, TEXT_ALIGN_CENTER)
        caption(data.Wanted, self.Fonts.Detail, x + pos.Karma, y + offset, data.KarmaColor, TEXT_ALIGN_CENTER)
    else
        caption(data.Karma, font, x + pos.Karma, y, data.KarmaColor or white, TEXT_ALIGN_CENTER)
    end
    caption(data.Kills, font, x + pos.Kills, y, white, TEXT_ALIGN_CENTER)
    caption(data.Deaths, font, x + pos.Deaths, y, white, TEXT_ALIGN_CENTER)
    caption(data.Ping, font, x + pos.Ping, y, data.PingColor or white, TEXT_ALIGN_CENTER)
end

-- Animate from the current height so another click can reverse the transition without jumping.
local function arrange(self, reveal)
    local s, y = self.Fonts.Scale, 0
    local gap = round(4 * s)
    local now = RealTime()
    local step = (now - (self.AnimatedAt or now)) / 0.18
    self.AnimatedAt = nil
    for _, row in ipairs(self.Order) do
        row:SetY(y)
        y = y + row:GetTall()
        local details = row.Details
        if details then
            local target = self.Selected == row.Player and 1 or 0
            local progress = math.Approach(row.Expansion, target, step)
            row.Expansion = progress
            if progress ~= target then self.AnimatedAt = now end
            if progress == 0 and target == 0 then
                details:Remove()
                row.Details = nil
            else
                local eased = progress * progress * (3 - 2 * progress)
                details:SetY(y)
                details:SetTall(round(self.DetailHeight * eased))
                details:SetAlpha(round(255 * eased))
                y = y + details:GetTall()
            end
        end
        y = y + gap
    end
    self.List:InvalidateLayout(true)
    if not reveal or not self.Selected then return end
    local bar = self.List:GetVBar()
    local bottom = self.Details:GetY() + self.Details:GetTall()
    bar:SetScroll(math.Clamp(bar:GetScroll(), bottom - self.List:GetTall(), self.Rows[self.Selected]:GetY()))
end

--- Derma controls use per-instance Paint and DoClick overrides omitted by the generated stubs.
---@diagnostic disable: inject-field
local function action(self, x, width, label, callback)
    local s, font = self.Fonts.Scale, self.Fonts.Detail
    local button = ui.Button(self.Details)
    ui.Place(button, s, x, self.Compact and 80 or 22, width, 36)
    local target = self.Selected
    local last, text, left
    button.Paint = function(btn, w, h)
        if not IsValid(target) then return true end
        local value, image = label(target)
        if last ~= value then
            last, text = value, fit(value, font, w - 36 * s)
            left = round((w - surface.GetTextSize(text) - 23 * s) / 2)
        end
        local colors = BW.Config.Colors
        if btn:IsHovered() then fill(colors.Scoreboard.Hover, w, h) end
        icon(image, left, h / 2, 16 * s)
        caption(text, font, left + 23 * s, h / 2, btn:IsHovered() and colors.Scoreboard.Accent or colors.Text)
        return true
    end
    button.DoClick = function()
        if IsValid(target) and self.Selected == target then callback(target) end
    end
end

-- Lift dark labels to a readable brightness without changing the original faction stripe.
local function lighten(source, text)
    local white = BW.Config.Palette.White
    local brightness = source.r * 0.2126 + source.g * 0.7152 + source.b * 0.0722
    local amount = math.max(0, (150 - brightness) / math.max(1, 255 - brightness))
    text.r = round(Lerp(amount, source.r, white.r))
    text.g = round(Lerp(amount, source.g, white.g))
    text.b = round(Lerp(amount, source.b, white.b))
end

local function update(self, ply, data)
    --- Factions and playerdata install these public readers before the scoreboard starts.
    ---@cast ply BWScoreboardPlayer
    local colors, font, pos = BW.Config.Colors, self.Fonts.Body, self.Columns
    local nick, faction = ply:Nick(), ply:GetFaction()
    local label = faction and faction.Label or BW.Config.Text.Factions.Citizen
    local changed = data.nick ~= nick or data.group ~= faction
    if data.nick ~= nick then
        data.nick, data.Name = nick, fit(nick, font, pos.Limit)
        data.sortNick = nick:lower()
    end
    if data.group ~= faction or not data.Faction then
        data.group, data.Faction = faction, fit(label, font, pos.Limit)
        data.sortFaction = faction and faction.Name:lower()
        local teamInfo = faction or team.GetAllTeams()[BW.Config.Factions.CitizenTeam]
        data.Stripe = teamInfo and teamInfo.Color or BW.Config.Palette.Gray50
        lighten(data.Stripe, data.FactionColor)
    end
    data.NameColor = ply == LocalPlayer() and colors.Accent or nil
    local level = ply.GetLevel and ply:GetLevel()
    local karma = ply.GetKarma and ply:GetKarma()
    local loading = BW.Config.Text.HUD.Loading
    data.Level = tostring(level or loading)
    if data.karma ~= karma or not data.Karma then
        local reputation = BW.Loader.Modules.reputation
        local reward = karma and reputation:Bounty(karma, ply:IsBot())
        data.karma, data.Karma = karma, tostring(karma or loading)
        data.KarmaColor = karma and colors.Reputation[reputation:Level(karma).ID] or colors.Text
        data.Wanted = nil
        if reward then
            local width = 168 * self.Fonts.Scale
            local economy = BW.Config.Economy
            data.currency, data.amount = economy.Currency, string.Comma(reward.Money, economy.Separator)
            data.Wanted = fit(string.Interpolate(BW.Config.Text.Reputation.Wanted, data), self.Fonts.Detail, width)
        end
    end
    data.Kills, data.Deaths = tostring(ply:Frags()), tostring(ply:Deaths())
    if ply:IsBot() then
        data.Icon = icons.bot
        data.Ping, data.PingColor = BW.Config.Text.Scoreboard.Bot, colors.TextMuted
    else
        local role = BW.Role(BW.RoleID(ply))
        data.Icon = role and role.Badge or self.RoleIcons[BW.RoleID(ply)] or self.RoleIcons.user or icons.user
        local ping = ply:Ping()
        data.Ping = tostring(ping)
        data.PingColor = ping < 80 and colors.Success or ping < 150 and colors.Warning or colors.Error
    end
    return changed
end

local function byFaction(left, right)
    local a, b = left.Data, right.Data
    if a.group ~= b.group then
        if not a.group or not b.group then return a.group ~= nil end
        if a.sortFaction ~= b.sortFaction then return a.sortFaction < b.sortFaction end
        return a.group.ID < b.group.ID
    end
    if a.sortNick ~= b.sortNick then return a.sortNick < b.sortNick end
    return left.Player:UserID() < right.Player:UserID()
end

local function updateTitle(self)
    local name = GetHostName()
    if self.TitleParts.server == name then return end
    self.TitleParts.server = name
    local title = string.Interpolate(BW.Config.Text.Scoreboard.Title, self.TitleParts)
    local styles = BW.Loader.Fonts.Scoreboard
    for i = #styles, 1, -1 do
        if styles[i].Scale <= self.Fonts.Scale then
            self.TitleFont = styles[i].Title
            surface.SetFont(self.TitleFont)
            if surface.GetTextSize(title) <= self.Width then break end
        end
    end
    self.Title = fit(title, self.TitleFont, self.Width)
end

-- A player can switch factions without joining or leaving the server. Include off-screen rows.
local function refresh(self, changed)
    self.NextUpdate = RealTime() + 0.25
    updateTitle(self)
    for _, row in ipairs(self.Order) do
        if IsValid(row.Player) and update(self, row.Player, row.Data) then changed = true end
    end
    if not changed then return end
    table.sort(self.Order, byFaction)
    arrange(self)
end

-- Only the expanded player needs formatted profile data. Each field can arrive separately.
local function profileDetails(self, ply, details)
    --- The playerdata module supplies the four synchronized lifetime fields.
    ---@cast ply BWScoreboardPlayer
    local s, font, t = self.Fonts.Scale, self.Fonts.Detail, BW.Config.Text.Scoreboard
    local bot, values = ply:IsBot(), {}
    local joinedText, timeText, killsText, deathsText, roleText, groupText
    local second, third = 290, 495
    local firstLimit = (second - 82) * s
    local secondLimit = (third - second - 36) * s
    local thirdLimit = self.Width - (third + 36 + (self.Compact and 0 or 430)) * s
    local function stat(image, text, x, y)
        icon(image, x * s, y * s, 16 * s)
        caption(text, font, (x + 24) * s, y * s, BW.Config.Colors.Text)
    end
    details.Paint = function(_, w, h)
        if not IsValid(ply) then return end
        fill(BW.Config.Colors.Scoreboard.Details, w, h)
        local joined, seconds = ply:GetFirstJoin(), ply:GetPlayTime()
        local kills, deaths = ply:GetTotalKills(), ply:GetTotalDeaths()
        local loading = BW.Config.Text.HUD.Loading
        if not joinedText or values.joined ~= joined then
            values.joined = joined
            values.date = joined and joined > 0 and os.date(t.DateFormat, joined) or loading
            joinedText = fit(string.Interpolate(t.FirstJoin, values), font, firstLimit)
        end
        if not timeText or values.seconds ~= seconds then
            values.seconds = seconds
            values.hours = seconds and math.floor(seconds / 3600)
            values.minutes = seconds and math.floor(seconds / 60) % 60
            timeText = seconds and fit(string.Interpolate(t.PlayTime, values), font, firstLimit) or loading
        end
        if not killsText or values.kills ~= kills then
            values.kills = kills
            killsText = kills and fit(string.Interpolate(t.TotalKills, values), font, secondLimit) or loading
        end
        if not deathsText or values.deaths ~= deaths then
            values.deaths = deaths
            deathsText = deaths and fit(string.Interpolate(t.TotalDeaths, values), font, secondLimit) or loading
        end
        local rank = BW.Config.Text.Factions.Ranks[ply:GetFactionRank()] or t.NoRank
        local group = BW.RoleID(ply)
        if values.rank ~= rank or values.group ~= group then
            values.rank, values.group = rank, group
            roleText = fit(string.Interpolate(t.FactionRole, values), font, thirdLimit)
            groupText = fit(string.Interpolate(t.ServerGroup, values), font, thirdLimit)
        end
        if not bot then caption(ply:SteamID(), font, 46 * s, 14 * s, BW.Config.Colors.TextMuted) end
        local y = bot and 27 or 39
        stat(icons.joined, joinedText, 46, y)
        stat(icons.time, timeText, 46, y + 25)
        stat(icons.kills, killsText, second, y)
        stat(icons.deaths, deathsText, second, y + 25)
        stat(icons.group, roleText, third, y)
        stat(icons.rights, groupText, third, y + 25)
    end
end

local function toggle(self, ply)
    if not IsValid(ply) then return end
    if self.Details then self.Details:SetMouseInputEnabled(false) end
    if self.Selected == ply then
        self.Selected, self.Details = nil, nil
        return arrange(self)
    end

    local row = self.Rows[ply]
    self.Selected = ply
    if row.Details then
        self.Details = row.Details
        row.Details:SetMouseInputEnabled(true)
        return arrange(self, true)
    end
    local s, t = self.Fonts.Scale, BW.Config.Text.Scoreboard
    local details = vgui.Create("DPanel", self.List:GetCanvas())
    self.Details = details
    row.Details, row.Expansion = details, 0
    details:SetSize(self.Width, 0)
    profileDetails(self, ply, details)

    local right = self.Width / s - 12
    if ply ~= LocalPlayer() then
        action(self, right - 106, 106, function(target)
            if target:IsMuted() then return t.Unmute, icons.muted end
            return t.Mute, icons.sound
        end, function(target) target:SetMuted(not target:IsMuted()) end)
        right = right - 112
    end
    if not ply:IsBot() then
        local labels, copiedUntil = BW.Config.Text.Factions.Menu, 0
        action(self, right - 150, 150, function()
            if RealTime() < copiedUntil then return t.Copied, icons.copied end
            return labels.CopyID, icons.copy
        end, function(target)
            SetClipboardText(target:SteamID())
            copiedUntil = RealTime() + 1.5
        end)
        action(self, right - 306, 150, function() return labels.Profile, icons.profile end,
            function(target) target:ShowProfile() end)
    end
    arrange(self, true)
end

local function createRow(self, ply)
    local s, white = self.Fonts.Scale, BW.Config.Palette.White
    local data = { FactionColor = Color(white.r, white.g, white.b) }
    local row = ui.Button(self.List:GetCanvas())
    --- Keep sort keys on the row, leaving the shared player entity untouched.
    ---@cast row BWScoreboardRow
    row.Player, row.Data = ply, data
    row:SetSize(self.Width, round(40 * s))
    local avatar = vgui.Create("AvatarImage", row)
    ui.Place(avatar, s, 46, 4, 32, 32)
    avatar:SetPlayer(ply, s > 1 and 64 or 32)
    avatar:SetMouseInputEnabled(false)
    row.DoClick = function() toggle(self, ply) end
    row.Paint = function(btn, w, h)
        if not IsValid(ply) then return true end
        local c, selected = BW.Config.Colors.Scoreboard, self.Selected == ply
        fill(selected and c.Selected or btn:IsHovered() and c.Hover or c.Row, w, h)
        surface.SetDrawColor(data.Stripe)
        surface.DrawRect(0, 2 * s, 3 * s, h - 4 * s)
        icon(data.Icon, 14 * s, h / 2, 16 * s)
        local status = not ply:IsBot() and icons.ping
        if ply:IsMuted() then status = icons.muted end
        if btn:IsHovered() or selected then status = selected and icons.collapse or icons.expand end
        if status then icon(status, w - 79 * s, h / 2, 16 * s) end
        columns(self, 0, h / 2, data)
        return true
    end
    return row
end

local function layout(self, w, h)
    if IsValid(self.List) then self.List:Remove() end
    if self.Config ~= BW.Config then self.RoleIcons = loadRoleIcons() end
    self.Config, self.Roster, self.Rows = BW.Config, nil, {}
    self.TitleParts = {}
    self.Selected, self.Details, self.AnimatedAt = nil, nil, nil
    local styles = BW.Loader.Fonts.Scoreboard
    local target = math.min(w / 1040, math.max(0.85, h / 1080))
    local fonts = styles[1]
    for i = 2, #styles do
        if math.abs(styles[i].Scale - target) < math.abs(fonts.Scale - target) then fonts = styles[i] end
    end
    self.Fonts = fonts
    local s = fonts.Scale
    local width = math.min(w - 32, round(1300 * s))
    self.Compact = width < 1180 * s
    self.DetailHeight = round((self.Compact and 124 or 80) * s)
    self.Width, self.Left, self.Top = width, round((w - width) / 2), round(h * 0.278)
    local name = 94 * s
    local cell = (width - name - 490 * s) / 2
    self.Columns = {
        Name = name, Faction = name + 1.5 * cell, Limit = cell - 16 * s,
        Level = width - 430 * s, Karma = width - 300 * s,
        Kills = width - 190 * s, Deaths = width - 130 * s, Ping = width - 37 * s
    }

    local list = vgui.Create("DScrollPanel", self)
    self.List = list
    list:SetPos(self.Left, self.Top)
    list:SetSize(width + round(10 * s), round(h * 0.58))
    local bar = list:GetVBar()
    --- Derma creates the grip together with the scrollbar.
    ---@cast bar BWScoreboardBar
    bar:SetWide(round(6 * s))
    bar:SetHideButtons(true)
    bar.Paint = function(_, bw, bh) fill(BW.Config.Colors.Scoreboard.Row, bw, bh) end
    bar.btnGrip.Paint = function(btn, bw, bh)
        fill(btn:IsHovered() and BW.Config.Colors.Scoreboard.Accent or BW.Config.Colors.TextDisabled, bw, bh)
    end
end
--- Panel methods below belong to the registered control.
---@diagnostic enable: inject-field

--- Fits the overlay to the viewport before its first layout. Client only. Returns nothing.
function PANEL:Init()
    self:SetPaintBackgroundEnabled(false)
    self:SetSize(ScrW(), ScrH())
end

--- Reuses player controls until a disconnect or a layout change. Client only. Returns nothing.
---@param w number # Current screen width in pixels.
---@param h number # Current screen height in pixels.
function PANEL:PerformLayout(w, h)
    if self.Config ~= BW.Config or self.ScreenW ~= w or self.ScreenH ~= h then
        self.ScreenW, self.ScreenH = w, h
        layout(self, w, h)
    end
    local _, roster = player.Iterator()
    local admin = BW.Loader.Modules.admin
    local hidden = admin and admin.Hidden
    if self.Roster == roster and self.Hidden == hidden then return end
    self.Roster, self.Hidden = roster, hidden
    if not IsValid(self.Selected) or BW.IsHidden(self.Selected) then self.Selected, self.Details = nil, nil end
    for ply, row in pairs(self.Rows) do
        if not IsValid(ply) or BW.IsHidden(ply) then
            if row.Details then row.Details:Remove() end
            row:Remove()
            self.Rows[ply] = nil
        end
    end
    -- player.Iterator shares its cached list with every other consumer. Sort our own controls.
    self.Order = {}
    for _, ply in ipairs(roster) do
        if IsValid(ply) and not BW.IsHidden(ply) then
            self.Rows[ply] = self.Rows[ply] or createRow(self, ply)
            self.Order[#self.Order + 1] = self.Rows[ply]
        end
    end
    self.Count = string.Interpolate(BW.Config.Text.Scoreboard.Players, { count = #self.Order })
    refresh(self, true)
end

--- GMod replaces the cached player list on joins and departures, including same-count swaps.
--- Check its identity only while Tab is visible. Client only. Returns nothing.
function PANEL:Think()
    if not BW.Config.Scoreboard.Enabled then return self:Hide() end
    if self.ScreenW ~= ScrW() or self.ScreenH ~= ScrH() then self:SetSize(ScrW(), ScrH()) end
    local _, roster = player.Iterator()
    local admin = BW.Loader.Modules.admin
    if self.Roster ~= roster or self.Config ~= BW.Config or self.Hidden ~= (admin and admin.Hidden) then
        return self:InvalidateLayout()
    end
    if RealTime() >= self.NextUpdate then refresh(self, false) end
    if self.AnimatedAt then arrange(self, true) end
end

--- Keeps the title, column headings and player count outside the scrolling canvas. Client only.
---@param w number # Screen width in pixels.
---@param h number # Screen height in pixels.
---@return boolean handled # Always true to suppress the default background.
function PANEL:Paint(w, h)
    if not self.Fonts then return true end
    local t, white = BW.Config.Text.Scoreboard, BW.Config.Palette.White
    ui.Backdrop(w, h)
    caption(self.Title, self.TitleFont, w / 2, h * 0.153, white, TEXT_ALIGN_CENTER)
    columns(self, self.Left, self.Top - 18 * self.Fonts.Scale, t)
    caption(self.Count, self.Fonts.Body, w / 2, h * 0.91, white, TEXT_ALIGN_CENTER)
    return true
end

vgui.Register("BWScoreboard", PANEL, "EditablePanel")
