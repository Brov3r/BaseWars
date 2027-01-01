---@class BWDashboardPlayer : BWScoreboardPlayer # Local profile with private experience in addition to public stats.
---@field GetExp fun(self: BWDashboardPlayer): integer? # XP earned this level, absent before the private snapshot.

---@class BWDashboard : Panel # Standalone F4 summary using the current connection and local profile.
---@field Fonts table # Menu text styles for the current viewport.
---@field Data table # Reusable interpolation values and fitted labels for this panel.
---@field NextUpdate number # Earliest real time in seconds to refresh the displayed values.
local PANEL = {}
local ui = BW.MenuUI
local rect, caption, icon = ui.Rect, ui.Caption, ui.Icon
local map = Material("icon16/map.png", "smooth")
local ping = Material("icon16/transmit.png", "smooth")
local level = Material("icon16/award_star_gold_3.png", "smooth")
local profile = Material("icon16/user.png", "smooth")
local stats = Material("icon16/chart_bar.png", "smooth")
local profileRows = { "Group", "Karma", "Joined" }
local statRows = { "Time", "Kills", "Deaths" }

local function slice(d, name, count, color, font)
    d.visible = d.visible + 1
    local row = d.rows[d.visible]
    if row.name ~= name then
        row.name, row.label = name, ui.Fit(name, font, d.nameWidth)
    end
    row.count, row.color = count, color
    -- Keep dark custom colors on the ring and swatch without losing the percentage on graphite.
    local brightness = color.r * 0.2126 + color.g * 0.7152 + color.b * 0.0722
    row.shareColor = brightness < 130 and BW.Config.Colors.Menu.Muted or color
    if not d.largest or count > d.largest.count then d.largest = row end
    row.percent = math.Round(100 * count / d.count, 1)
    row.share = string.Interpolate(BW.Config.Text.Dashboard.Share, row)
    d.covered = d.covered + count
    local angle = 2 * math.pi * d.covered / d.count
    row.x, row.y, row.angle = math.cos(angle), math.sin(angle), -math.deg(angle)
end

local function population(d, f)
    local groups, counts = d.groups, d.counts
    for i = #groups, 1, -1 do
        counts[groups[i]] = nil
        groups[i] = nil
    end
    -- Count connected players only. Reserved seats must not keep an empty faction active.
    local total, citizens, levels, known = 0, 0, 0, 0
    for _, member in player.Iterator() do
        if IsValid(member) and not BW.IsHidden(member) then
            --- Public profile fields may arrive after the player entity.
            ---@cast member BWScoreboardPlayer
            total = total + 1
            local value = member.GetLevel and member:GetLevel()
            if value then levels, known = levels + value, known + 1 end
            local group = member.GetFaction and member:GetFaction()
            if group then
                if not counts[group] then groups[#groups + 1] = group end
                counts[group] = (counts[group] or 0) + 1
            else
                citizens = citizens + 1
            end
        end
    end
    d.count, d.visible, d.covered, d.largest = total, 0, 0, nil
    d.active = tostring(#groups)
    d.average = known > 0 and tostring(math.Round(levels / known, 1)) or BW.Config.Text.HUD.Loading
    table.sort(groups, d.bySize)

    -- Keep citizens separate even when the smallest factions share the last available row.
    local slots = #d.rows - (citizens > 0 and 1 or 0)
    local shown = #groups > slots and slots - 1 or #groups
    for i = 1, shown do
        local group = groups[i]
        slice(d, group.Name, counts[group], group.Color or BW.Config.Colors.Menu.Accent, f.Label)
    end
    local text = BW.Config.Text.Dashboard
    if shown < #groups then
        slice(d, text.Others, total - citizens - d.covered, BW.Config.Palette.Violet, f.Label)
    end
    if citizens > 0 then slice(d, text.Unaffiliated, citizens, BW.Config.Colors.Menu.Muted, f.Label) end
end

local function refresh(self)
    self.NextUpdate = RealTime() + 0.5
    local ply = LocalPlayer()
    if not IsValid(ply) then return end
    --- Player data installs the local readers before the dashboard is registered.
    ---@cast ply BWDashboardPlayer
    local d, f = self.Data, self.Fonts
    local text, loading = BW.Config.Text.Dashboard, BW.Config.Text.HUD.Loading
    local server = GetHostName()
    if server ~= d.server then
        d.server = server
        d.title = ui.Fit(server, f.Title, self:GetWide() - 318 * f.Scale)
    end
    population(d, f)
    d.max, d.ping = game.MaxPlayers(), ply:Ping()
    d.online = string.Interpolate(text.Online, d)
    d.latency = string.Interpolate(text.Ping, d)
    d.occupancy = math.Clamp(d.count / math.max(1, d.max), 0, 1)

    local current, xp = ply.GetLevel and ply:GetLevel(), ply:GetExp()
    d.level = current or loading
    d.levelText = string.Interpolate(text.Level, d)
    d.progress, d.experience = 0, loading
    if current and current >= BW.Config.Database.Tables.Profile.Fields.Level.Max then
        d.progress, d.experience = 1, text.MaxLevel
    elseif current and xp then
        local required = BW.Config.Progression.MaxExp(current + 1)
        if required > 0 then
            d.progress = math.Clamp(xp / required, 0, 1)
            d.xp = string.Comma(xp, BW.Config.Economy.Separator)
            d.required = string.Comma(required, BW.Config.Economy.Separator)
            d.experience = string.Interpolate(text.Experience, d)
        end
    end

    local joined, seconds = ply:GetFirstJoin(), ply:GetPlayTime()
    d.Joined = joined and joined > 0 and os.date(BW.Config.Text.Scoreboard.DateFormat, joined) or loading
    d.hours = seconds and math.floor(seconds / 3600)
    d.minutes = seconds and math.floor(seconds / 60) % 60
    d.Time = seconds and string.Interpolate(text.Duration, d) or loading
    d.Group = ui.Fit(BW.RoleID(ply), f.Body, self:GetWide() / 2 - 200 * f.Scale)
    local karma = ply.GetKarma and ply:GetKarma()
    local reputation = BW.Loader.Modules.reputation
    if reputation then
        local status, color = reputation:Status(karma)
        d.Karma, d.KarmaColor = ui.Fit(status, f.Body, self:GetWide() / 2 - 200 * f.Scale), color
    else
        d.Karma, d.KarmaColor = tostring(karma or loading), nil
    end
    d.Kills = tostring(ply:GetTotalKills() or loading)
    d.Deaths = tostring(ply:GetTotalDeaths() or loading)
end

--- Initializes a newly sized dashboard. Client only. Returns nothing.
---@param fonts table # Loaded font names and layout scale from the parent F4 window.
function PANEL:Setup(fonts)
    self.Fonts = fonts
    local s = fonts.Scale
    local width = self:GetWide() - 36 * s
    local step = math.min(56 * s, (self:GetTall() - 120 * s) / 14)
    local chartWidth = width - math.max(196 * s, width * 0.26) - 10 * s
    local size = math.min(6 * step, width * 0.29)
    local counts = {}
    self.Data = {
        map = game.GetMap(), step = step, chartWidth = chartWidth, size = size,
        nameWidth = chartWidth - size - 162 * s, groups = {}, counts = counts,
        bySize = function(a, b)
            if counts[a] == counts[b] then return a.ID < b.ID end
            return counts[a] > counts[b]
        end,
        rows = { {}, {}, {}, {}, {} }
    }
    local label = string.Interpolate(BW.Config.Text.Dashboard.Map, self.Data)
    self.Data.mapLabel = ui.Fit(label, fonts.Body, self:GetWide() - 318 * fonts.Scale)
    refresh(self)
end

--- Samples synchronized values only while the dashboard is mounted. Client only. Returns nothing.
function PANEL:Think()
    if self.NextUpdate and RealTime() >= self.NextUpdate then refresh(self) end
end

local function meter(x, y, width, scale, fraction, colors)
    rect(colors.RowBorder, x, y, width, 5 * scale)
    if fraction > 0 then rect(colors.Accent, x, y, width * fraction, 5 * scale) end
end

-- Leave the largest slice underneath so each remaining wedge spans at most half a circle.
-- Two rotated rectangles clip each disk to the exact angles of the neighboring radii.
local function sectors(d, x, y, r)
    local bit, diameter = 0x40, r * 2
    render.SetStencilEnable(true)
    render.SetStencilWriteMask(bit)
    render.SetStencilTestMask(bit)
    render.SetStencilReferenceValue(bit)
    render.SetStencilZFailOperation(STENCIL_KEEP)
    render.SetStencilPassOperation(STENCIL_KEEP)
    local previous = d.rows[d.visible]
    for i = 1, d.visible do
        local row = d.rows[i]
        if row ~= d.largest then
            render.SetStencilCompareFunction(STENCIL_NEVER)
            render.SetStencilFailOperation(STENCIL_REPLACE)
            surface.DrawRect(x - r, y - r, diameter, diameter)
            render.SetStencilFailOperation(STENCIL_ZERO)
            draw.NoTexture()
            surface.DrawTexturedRectRotated(x - r * previous.x, y - r * previous.y, diameter, diameter, previous.angle)
            surface.DrawTexturedRectRotated(x + r * row.x, y + r * row.y, diameter, diameter, row.angle)
            render.SetStencilFailOperation(STENCIL_KEEP)
            render.SetStencilCompareFunction(STENCIL_EQUAL)
            draw.RoundedBox(r, x - r, y - r, diameter, diameter, row.color)
        end
        previous = row
    end
    render.SetStencilCompareFunction(STENCIL_NEVER)
    render.SetStencilFailOperation(STENCIL_ZERO)
    surface.DrawRect(x - r, y - r, diameter, diameter)
    render.SetStencilFailOperation(STENCIL_KEEP)
    render.SetStencilCompareFunction(STENCIL_ALWAYS)
    render.SetStencilReferenceValue(0)
    render.SetStencilWriteMask(0xFF)
    render.SetStencilTestMask(0xFF)
    render.SetStencilEnable(false)
end

local function ring(d, x, y)
    local r = math.Round(d.size * 0.4)
    local inner = math.Round(r * 0.81)
    local c = BW.Config.Colors.Menu
    x, y = math.Round(x), math.Round(y)
    draw.RoundedBox(r, x - r, y - r, 2 * r, 2 * r, d.largest and d.largest.color or c.RowBorder)
    if d.visible > 1 then sectors(d, x, y, r) end
    draw.RoundedBox(inner, x - inner, y - inner, 2 * inner, 2 * inner, c.Row)
end

local function chart(self, x, y, width)
    local d, f, t = self.Data, self.Fonts, BW.Config.Text.Dashboard
    local s, c, white = f.Scale, BW.Config.Colors.Menu, BW.Config.Palette.White
    local height = 6 * d.step
    local cx, cy = x + d.size / 2, y + height / 2
    rect(c.Row, x, y, d.chartWidth, height)
    ring(d, cx, cy)
    caption(d.count, f.Symbol, cx, cy - 9 * s, white, TEXT_ALIGN_CENTER)
    caption(t.OnlineLabel, f.Small, cx, cy + 18 * s, c.Muted, TEXT_ALIGN_CENTER)

    local left, right = x + d.size + 4 * s, x + d.chartWidth - 18 * s
    local spacing = math.min(d.step, (height - 56 * s) / math.max(1, d.visible))
    local top = cy - d.visible * spacing / 2
    caption(t.Population, f.Name, left, top - 7 * s, white)
    for i = 1, d.visible do
        local row = d.rows[i]
        local center = top + 14 * s + (i - 0.5) * spacing
        rect(row.color, left, center - 5 * s, 10 * s, 10 * s)
        caption(row.label, f.Label, left + 22 * s, center, c.Muted)
        caption(row.count, f.Label, right - 78 * s, center, white, TEXT_ALIGN_RIGHT)
        caption(row.share, f.Small, right, center, row.shareColor, TEXT_ALIGN_RIGHT)
    end

    local side = x + d.chartWidth + 10 * s
    local span = x + width - side
    local middle = side + span / 2
    rect(c.Row, side, y, span, height)
    rect(c.RowBorder, side + 18 * s, cy, span - 36 * s, 1)
    caption(d.active, f.Symbol, middle, y + height * 0.25 - 10 * s, white, TEXT_ALIGN_CENTER)
    caption(t.ActiveFactions, f.Label, middle, y + height * 0.25 + 19 * s, c.Muted, TEXT_ALIGN_CENTER)
    caption(d.average, f.Symbol, middle, y + height * 0.75 - 10 * s, white, TEXT_ALIGN_CENTER)
    caption(t.AverageLevel, f.Label, middle, y + height * 0.75 + 19 * s, c.Muted, TEXT_ALIGN_CENTER)
end

local function column(self, x, y, width, step, image, title, rows)
    local f, colors = self.Fonts, BW.Config.Colors.Menu
    local s, white = f.Scale, BW.Config.Palette.White
    local left, right = x + 18 * s, x + width - 18 * s
    rect(colors.Row, x, y, width, (1 + #rows) * step)
    icon(image, left, y + step / 2, 16 * s)
    caption(title, f.Name, left + 26 * s, y + step / 2, white)
    rect(colors.RowBorder, left, y + step, right - left, 1)
    for i, key in ipairs(rows) do
        local center = y + (i + 0.5) * step
        caption(BW.Config.Text.Dashboard[key], f.Label, left, center, colors.Muted)
        local color = key == "Karma" and self.Data.KarmaColor or white
        caption(self.Data[key], f.Body, right, center, color, TEXT_ALIGN_RIGHT)
    end
end

--- Draws the server population and player progress above two aligned stat columns. Client only.
---@param w number # Available page width in pixels.
---@param h number # Available page height in pixels.
---@return boolean handled # Always true to keep the menu surface visible between panels.
function PANEL:Paint(w, h)
    local d, f = self.Data, self.Fonts
    if not d or not d.title then return true end
    local s, t = f.Scale, BW.Config.Text.Dashboard
    local c, white = BW.Config.Colors.Menu, BW.Config.Palette.White
    local pad, gap = 18 * s, 10 * s
    local width, step = w - 2 * pad, d.step
    local left, right = 2 * pad, w - 2 * pad
    rect(c.Toolbar, 0, 0, w, 54 * s)
    rect(c.RowBorder, 0, 54 * s - 1, w, 1)
    caption(t.Title, f.Title, pad, 27 * s, white)
    icon(ping, w - pad - 16 * s, 27 * s, 16 * s)
    caption(d.latency, f.Label, w - pad - 26 * s, 27 * s, c.Muted, TEXT_ALIGN_RIGHT)

    local y, serverHeight = 64 * s, 2 * step + 8 * s
    local titleY, mapY = y + serverHeight * 0.31, y + serverHeight * 0.71
    rect(c.Row, pad, y, width, serverHeight)
    rect(c.Accent, pad, y, 3 * s, serverHeight)
    caption(d.title, f.Title, left, titleY, white)
    icon(map, left, mapY, 16 * s)
    caption(d.mapLabel, f.Body, left + 26 * s, mapY, c.Muted)
    caption(d.online, f.Name, right, titleY, c.Accent, TEXT_ALIGN_RIGHT)
    meter(right - 180 * s, mapY - 2 * s, 180 * s, s, d.occupancy, c)

    y = y + serverHeight + gap
    chart(self, pad, y, width)
    y = y + 6 * step + gap
    rect(c.Row, pad, y, width, 2 * step)
    icon(level, left, y + 0.68 * step, 16 * s)
    caption(d.levelText, f.Name, left + 26 * s, y + 0.68 * step, white)
    caption(d.experience, f.Body, right, y + 0.68 * step, c.Muted, TEXT_ALIGN_RIGHT)
    meter(left, y + 1.3 * step, right - left, s, d.progress, c)

    y = y + 2 * step + gap
    local half = (width - gap) / 2
    column(self, pad, y, half, step, profile, t.Profile, profileRows)
    column(self, pad + half + gap, y, half, step, stats, t.Stats, statRows)
    return true
end

vgui.Register("BWDashboard", PANEL, "Panel")
