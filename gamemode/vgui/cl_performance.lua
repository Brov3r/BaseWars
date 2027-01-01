---@class BWPerformanceButton : DButton # Navigation or refresh control for the current snapshot.
---@field Paint fun(self: BWPerformanceButton, w: number, h: number): boolean # Draws the button in the current F4 theme.
---@field DoClick fun(self: BWPerformanceButton) # Selects a view, changes a page or requests a fresh report.

local PANEL = {}
local ui = BW.MenuUI
local refresh = Material("icon16/arrow_refresh.png", "smooth")
local views = {
    Material("icon16/chart_line.png", "smooth"),
    Material("icon16/group.png", "smooth"),
    Material("icon16/clock.png", "smooth"),
    (Material("icon16/transmit.png", "smooth")) -- Discard the load time returned by Material.
}
local back = Material("icon16/resultset_previous.png", "smooth")
local forward = Material("icon16/resultset_next.png", "smooth")
local playerColumns = { 0.024, 0.085, 0.46, 0.595, 0.745, 0.91 }
local incidentColumns = { 0.018, 0.235, 0.36, 0.55, 0.749, 0.909 }
local networkColumns = { 0.024, 0.364, 0.478, 0.599, 0.735, 0.909 }
local detailColumns = { 0.024, 0.643, 0.87 }

local function updatePages(p)
    local view, traffic = p.ReportView, p.Text.Traffic
    p.Rows, p.RowHeight = nil, 32
    if view == 2 then
        p.Rows, p.Labels, p.Columns = p.RankingRows, p.Text.Players, playerColumns
    elseif view == 3 then
        p.Rows, p.Labels, p.Columns = p.IncidentRows, p.Text.Incidents, incidentColumns
        p.RowHeight = 46
    elseif view == 4 and not p.NetworkGraphs then
        local detail = p.NetworkID and p.Details[p.NetworkID]
        if detail then
            p.Rows, p.Labels, p.Columns = detail, traffic.Detail, detailColumns
        else
            p.NetworkID = nil
            p.Rows, p.Labels, p.Columns = p.NetworkRows, traffic, networkColumns
        end
    end
    if p.NetworkButton then
        p.NetworkButton:SetVisible(view == 4)
        p.NetworkLabel = p.NetworkID and traffic.Back or p.NetworkGraphs and traffic.Ranking or traffic.Charts
    end
    p.RowCount = math.max(1, math.floor((p:GetTall() / p.Scale - 246) / p.RowHeight))
    local count = p.Rows and #p.Rows or 0
    local pages = math.max(1, math.ceil(count / p.RowCount))
    p.TablePage = math.Clamp(p.TablePage, 1, pages)
    p.PageCount = pages
    p.PageLabel = string.Interpolate(p.Text.Page, { page = p.TablePage, pages = pages })
    local show = pages > 1
    p.BackPage:SetVisible(show)
    p.ForwardPage:SetVisible(show)
end

local function navigation(p, x, icon, index, step)
    local s, f, c = p.Scale, p.Fonts, p.Colors
    local button = ui.Button(p)
    --- Navigation uses the same flat button as the manual refresh control.
    ---@cast button BWPerformanceButton
    ui.Place(button, s, x, 134, index and 110 or 32, 32)
    if not index then button:SetTooltip(step < 0 and p.Text.Previous or p.Text.Next) end
    button.Paint = function(btn, w, h)
        local selected = index == p.ReportView
        ui.Rect(selected and c.Selected or btn:IsHovered() and c.Hover or c.Toolbar, 0, 0, w, h)
        ui.Icon(icon, (index and 11 or 8) * s, h / 2, 16 * s)
        if index then
            ui.Caption(p.Text.Views[index], f.ButtonSmall, 35 * s, h / 2, selected and c.Accent or c.Muted)
            if selected then ui.Rect(c.Accent, 0, h - 2, w, 2) end
        end
        return true
    end
    button.DoClick = function()
        if index then
            if p.ReportView == index then return end
            p.ReportView, p.TablePage = index, 1
            p.NetworkID = nil
        else
            p.TablePage = p.TablePage + step
        end
        ui.PlayClick()
        updatePages(p)
    end
    return button
end

local function networkButton(p)
    local s, f, c = p.Scale, p.Fonts, p.Colors
    local button = ui.Button(p)
    --- Switch between the network leaderboard, channel detail and the shared graph timeline.
    ---@cast button BWPerformanceButton
    ui.Place(button, s, 481, 134, 132, 32)
    button.Paint = function(btn, w, h)
        ui.Rect(btn:IsHovered() and c.Hover or c.Control, 0, 0, w, h)
        ui.Caption(p.NetworkLabel, f.ButtonSmall, w / 2, h / 2, c.Accent, TEXT_ALIGN_CENTER)
        return true
    end
    button.DoClick = function()
        if p.NetworkID then
            p.NetworkID, p.TablePage = nil, p.RankingPage
        else
            p.NetworkGraphs, p.TablePage = not p.NetworkGraphs, 1
        end
        ui.PlayClick()
        updatePages(p)
    end
    return button
end

local function playerName(p, row, width)
    local ply = Player(row.id)
    local name = IsValid(ply) and not BW.IsHidden(ply) and ply:Nick()
        or string.Interpolate(p.Text.Players.Unknown, row)
    return ui.Fit(name, p.Fonts.Small, width)
end

local function prepareNetwork(p, users, width)
    local labels = p.Text.Traffic.Detail
    local channels = BW.Config.AntiLag.Network.Channels
    p.NetworkRows, p.Details = {}, {}
    for i, row in ipairs(users) do
        local name = playerName(p, row, width * 0.27)
        p.NetworkRows[i] = {
            name, tostring(row.rate), tostring(row.peak), tostring(math.Round(row.bytes / 1024, 2)),
            tostring(row.rejected), p.Text.Levels[row.level], id = row.id, color = p.Tints[row.level]
        }
        local details = { title = string.Interpolate(labels.Columns[1], { player = name }) }
        for j, count in ipairs(row.counts) do
            if count > 0 then
                local label = channels[j] or (j == #channels + 1 and labels.Refresh or labels.Commands)
                details[#details + 1] = {
                    ui.Fit(label, p.Fonts.Small, width * 0.5), tostring(count), tostring(row.drops[j]),
                    color = row.drops[j] > 0 and p.Colors.Red or p.Colors.Muted
                }
            end
        end
        p.Details[row.id] = details
    end
end

local function prepareRows(p, data)
    local t, s = p.Text, p.Scale
    local width = p:GetWide() - 36 * s
    p.RankingRows, p.IncidentRows = {}, {}
    prepareNetwork(p, data.users, width)
    for i, row in ipairs(data.ranking) do
        p.RankingRows[i] = {
            tostring(i), playerName(p, row, width * 0.30), tostring(row.active),
            tostring(row.props), tostring(row.spawn), tostring(row.blocked),
            color = row.blocked > 0 and p.Colors.Red or p.Colors.Muted
        }
    end
    local events = t.Incidents
    for i, row in ipairs(data.incidents) do
        local duration = string.Interpolate(events.Duration, {
            minutes = math.floor(row.duration / 60), seconds = row.duration % 60
        })
        local peak = row.kind and string.Interpolate(t.Traffic.Peak, { value = row.peak, unit = t.Traffic.Units[row.kind] })
            or string.Interpolate(events.Minimum, row)
        p.IncidentRows[i] = {
            os.date(events.Timestamp, row.stamp), duration, t.Levels[row.level],
            t.Traffic.Types[row.kind] or events.Server, peak, row.ongoing and events.Open or events.Closed,
            detail = row.kind and playerName(p, row, width * 0.22) or string.Interpolate(events.Physics, row),
            level = row.level, color = row.ongoing and p.Colors.Gold or p.Colors.Accent
        }
    end
    updatePages(p)
end

--- Binds the admin page to the existing F4 layout. Client only. Returns nothing.
---@param window BWMenu # Menu providing the current scale and fonts.
---@param request function # Requests a fresh snapshot through the admin command router.
function PANEL:Activate(window, request)
    if IsValid(self.RefreshButton) then return end
    local s, f, c = window.Scale, window.Fonts, BW.Config.Colors.Menu
    local t = BW.Config.Text.AntiLag
    self.Scale, self.Fonts, self.Colors, self.Text = s, f, c, t
    self.Tints = { c.Accent, c.Gold, BW.Config.Palette.Orange, c.Red }
    self.ReportView, self.TablePage = 1, 1
    for i, icon in ipairs(views) do
        if i ~= 4 or BW.Config.AntiLag.Network.Enabled then navigation(self, 18 + (i - 1) * 114, icon, i) end
    end
    self.BackPage = navigation(self, self:GetWide() / s - 148, back, nil, -1)
    self.ForwardPage = navigation(self, self:GetWide() / s - 50, forward, nil, 1)
    if BW.Config.AntiLag.Network.Enabled then self.NetworkButton = networkButton(self) end
    updatePages(self)
    self.Times = {}
    for i = 0, 5 do
        self.Times[i] = i == 5 and t.Now or string.Interpolate(t.Minutes, { minutes = 5 - i })
    end
    local button = ui.Button(self)
    --- This page supplies the button's paint and input handlers.
    ---@cast button BWPerformanceButton
    self.RefreshButton = button
    ui.Place(button, s, self:GetWide() / s - 138, 14, 120, 34)
    button.Paint = function(btn, w, h)
        ui.Rect(btn:IsHovered() and c.Hover or c.Control, 0, 0, w, h)
        ui.Icon(refresh, 12 * s, h / 2, 16 * s)
        ui.Caption(BW.Config.Text.Admin.Refresh, f.ButtonSmall, 38 * s, h / 2, BW.Config.Palette.White)
        return true
    end
    button.DoClick = function()
        ui.PlayClick()
        request()
    end
end

--- Prepares tables and aligned graphs once per snapshot. Client only. Returns nothing.
---@param data table # Oldest-to-newest samples, or an empty list during warmup.
function PANEL:Display(data)
    local t, s, points = self.Text, self.Scale, data.samples
    local last = points[#points]
    self.Deadline, self.Points = nil, points
    prepareRows(self, data)
    if not last then return end
    self.Status = t.Levels[last.level]
    self.Stamp = string.Interpolate(t.Snapshot, data)
    self.Objects = string.Interpolate(t.Objects, data)
    self.Runtime = string.Interpolate(t.Runtime, data)
    self.Network = string.Interpolate(t.Network, data)
    surface.SetFont(self.Fonts.Detail)
    self.Runtime = ui.Fit(self.Runtime, self.Fonts.Detail, self:GetWide() - 256 * s - surface.GetTextSize(self.Network))
    self.Rate = string.Interpolate(t.Target, { tps = last.tps, target = data.target })
    local maxTPS, maxSpawn, maxActive = data.target, 1, 1
    local maxRequests, maxBytes, maxRejected = 1, 1, 1
    for _, point in ipairs(points) do
        maxTPS = math.max(maxTPS, point.tps)
        maxSpawn = math.max(maxSpawn, point.spawn, point.blocked)
        maxActive = math.max(maxActive, point.active or 0)
        if point.requests then
            maxRequests = math.max(maxRequests, point.requests)
            maxBytes = math.max(maxBytes, point.bytes)
            maxRejected = math.max(maxRejected, point.rejected)
        end
    end
    maxSpawn = math.ceil(maxSpawn)
    self.TPSMax, self.SpawnMax, self.PhysicsMax = tostring(maxTPS), tostring(maxSpawn), tostring(maxActive)
    self.RequestMax, self.RejectMax = tostring(maxRequests), tostring(maxRejected)
    self.PayloadMax = tostring(math.max(0.01, math.Round(maxBytes / 1024, 2)))
    maxBytes = math.max(10.24, maxBytes)
    local left, right = math.Round(66 * s), self:GetWide() - math.Round(32 * s)
    local height = math.max(1, math.floor((self:GetTall() - 344 * s) / 3))
    self.Left, self.Right, self.Height = left, right, height
    self.ByAge = {}
    for _, point in ipairs(points) do
        self.ByAge[point.age] = point
        point.x = right - math.Round((right - left) * point.age / 300)
        point.y = math.Round(height * (1 - point.tps / maxTPS))
        point.physicsY = point.active and math.Round(height * (1 - point.active / maxActive))
        point.spawnHeight = math.Round(height * point.spawn / maxSpawn)
        point.blockHeight = math.Round(height * point.blocked / maxSpawn)
        if point.requests then
            point.requestY = math.Round(height * (1 - point.requests / maxRequests))
            point.payloadY = math.Round(height * (1 - point.bytes / maxBytes))
            point.rejectedY = math.Round(height * (1 - point.rejected / maxRejected))
        end
        point.netCaption = string.Interpolate(t.Traffic.Sample, {
            age = point.age, requests = point.requests or t.NoSample, tps = point.tps,
            kb = point.bytes and math.Round(point.bytes / 1024, 2) or t.NoSample, rejected = point.rejected or t.NoSample
        })
        point.caption = string.Interpolate(t.Sample, {
            age = point.age, level = t.Levels[point.level], tps = point.tps, active = point.active or t.NoSample,
            spawn = point.spawn, blocked = point.blocked
        })
    end
end

local function grid(p, top, maximum)
    local left, right, h, s = p.Left, p.Right, p.Height, p.Scale
    local c, font = p.Colors, p.Fonts.Detail
    ui.Rect(c.Header, left, top, right - left, h)
    for i = 0, 5 do
        local x = left + math.Round((right - left) * i / 5)
        ui.Rect(c.RowBorder, x, top, 1, h)
    end
    ui.Rect(c.RowBorder, left, top + math.floor(h / 2), right - left, 1)
    ui.Rect(c.Border, left, top + h, right - left, 1)
    ui.Caption(maximum, font, left - 8 * s, top, c.Muted, TEXT_ALIGN_RIGHT)
    ui.Caption(tostring(0), font, left - 8 * s, top + h, c.Muted, TEXT_ALIGN_RIGHT)
end

local function hoveredRow(p)
    if p.ReportView ~= 4 or p.NetworkGraphs or p.NetworkID or not p.Rows then return end
    local x, y = p:CursorPos()
    if x < 18 * p.Scale or x > p:GetWide() - 18 * p.Scale then return end
    local index = math.floor((y / p.Scale - 208) / p.RowHeight) + 1
    if index < 1 or index > p.RowCount then return end
    return p.Rows[(p.TablePage - 1) * p.RowCount + index]
end

function PANEL:OnMousePressed(code)
    if code ~= MOUSE_LEFT then return end
    local row = hoveredRow(self)
    if not row then return end
    self.NetworkID, self.RankingPage, self.TablePage = row.id, self.TablePage, 1
    ui.PlayClick()
    updatePages(self)
end

local function drawRows(p, w, h, pad)
    local s, f, c = p.Scale, p.Fonts, p.Colors
    local players = p.ReportView == 2
    local rows, labels, columns = p.Rows, p.Labels, p.Columns
    local width, top, height = w - pad * 2, 176 * s, p.RowHeight * s
    local first = (p.TablePage - 1) * p.RowCount + 1
    local hovered = hoveredRow(p)
    ui.Rect(c.Header, pad, top, width, 32 * s)
    for i, fraction in ipairs(columns) do
        local left = i == 1 or (players and i == 2)
        ui.Caption(i == 1 and rows.title or labels.Columns[i], f.Detail, pad + fraction * width, top + 16 * s,
            c.Muted, left and TEXT_ALIGN_LEFT or TEXT_ALIGN_CENTER)
    end
    if #rows == 0 then
        ui.Caption(labels.Empty, f.Body, w / 2, (top + h) / 2, c.Muted, TEXT_ALIGN_CENTER)
    end
    for i = first, math.min(#rows, first + p.RowCount - 1) do
        local row, y = rows[i], top + 32 * s + (i - first) * height
        ui.Rect(hovered == row and c.Hover or i % 2 == 1 and c.Toolbar or c.Field, pad, y, width, height)
        local tint = players and BW.Config.Palette.Violet or p.Tints[row.level]
        if row.detail then
            ui.Rect(tint, pad, y, 3 * s, height)
            ui.Caption(row.detail, f.Detail, pad + columns[4] * width, y + 33 * s, c.Muted, TEXT_ALIGN_CENTER)
        end
        for j, fraction in ipairs(columns) do
            local left = j == 1 or (players and j == 2)
            local color = j == 3 and tint or j == #columns and row.color or BW.Config.Palette.White
            local center = row.detail and j == 4 and 13 * s or height / 2
            ui.Caption(row[j], f.Small, pad + fraction * width, y + center,
                color, left and TEXT_ALIGN_LEFT or TEXT_ALIGN_CENTER)
        end
    end
    ui.Caption(labels.Note, f.Detail, pad, h - 17 * s, c.Muted)
end

local function trace(previous, point, field, top, color)
    local value = point[field]
    if not value then return end
    local x, y = point.x, top + value
    -- Keep gaps visible during warmup or when a retained sample has no physics reading.
    if previous and previous[field] and previous.age - point.age <= 2 then
        surface.SetDrawColor(color)
        surface.DrawLine(previous.x, top + previous[field], x, y)
        surface.DrawLine(previous.x, top + previous[field] + 1, x, y + 1)
    else
        ui.Rect(color, x - 1, y - 1, 3, 3)
    end
end

function PANEL:Paint(w, h)
    if not self.Scale then return end
    local s, f, c, t = self.Scale, self.Fonts, self.Colors, self.Text
    local white, blue = BW.Config.Palette.White, BW.Config.Colors.Info
    local pad = math.Round(18 * s)
    ui.Caption(t.Heading, f.Title, pad, 30 * s, white)
    local points = self.Points
    if not points or #points == 0 then
        local message = self.Deadline and BW.Config.Text.Admin.Loading or t.WarmingUp
        if self.Deadline and RealTime() > self.Deadline then message = BW.Config.Text.Admin.Timeout end
        ui.Caption(message, f.Body, w / 2, h / 2, c.Muted, TEXT_ALIGN_CENTER)
        return
    end
    local left, right = self.Left, self.Right
    local last = points[#points]
    local tint = self.Tints[last.level]
    ui.Caption(self.Stamp, f.Small, w - 158 * s, 30 * s, c.Muted, TEXT_ALIGN_RIGHT)
    ui.Rect(c.Toolbar, pad, 60 * s, w - 2 * pad, 64 * s)
    ui.Rect(tint, pad, 60 * s, 3 * s, 64 * s)
    ui.Caption(self.Status, f.Label, pad + 15 * s, 79 * s, tint)
    ui.Caption(self.Rate, f.Label, pad + 15 * s, 104 * s, white)
    ui.Caption(self.Objects, f.Small, 210 * s, 79 * s, white)
    ui.Caption(self.Runtime, f.Detail, 210 * s, 104 * s, c.Muted)
    ui.Caption(self.Network, f.Detail, w - 32 * s, 104 * s, c.Muted, TEXT_ALIGN_RIGHT)

    local paged = self.ReportView ~= 1 and self.PageCount > 1
    ui.Caption(t.Ranges[self.ReportView], f.Detail, w - (paged and 162 * s or pad), 150 * s, c.Muted, TEXT_ALIGN_RIGHT)
    if paged then ui.Caption(self.PageLabel, f.Small, w - 83 * s, 150 * s, white, TEXT_ALIGN_CENTER) end
    if self.Rows then return drawRows(self, w, h, pad) end

    local network = self.ReportView == 4
    local top, height = math.Round(198 * s), self.Height
    local step = height + math.Round(40 * s)
    local middle, bottom = top + step, top + step * 2
    local violet = BW.Config.Palette.Violet
    if network then
        ui.Caption(t.Traffic.Requests, f.Label, pad, top - 16 * s, blue)
        ui.Caption(t.Ranges[1], f.Detail, w - pad, top - 16 * s, c.Muted, TEXT_ALIGN_RIGHT)
        ui.Caption(t.Traffic.Bytes, f.Label, pad, middle - 18 * s, violet)
        ui.Caption(t.Traffic.Rejected, f.Label, pad, bottom - 18 * s, c.Red)
    else
        ui.Caption(t.Ticks, f.Label, pad, top - 16 * s, white)
        for i, label in ipairs(t.Levels) do
            local x = w - (5 - i) * 102 * s
            ui.Rect(self.Tints[i], x, top - 20 * s, 8 * s, 8 * s)
            ui.Caption(label, f.Detail, x + 14 * s, top - 16 * s, c.Muted)
        end
        ui.Caption(t.Physics, f.Label, pad, middle - 18 * s, violet)
        ui.Caption(t.Spawns, f.Label, pad, bottom - 18 * s, blue)
        ui.Caption(t.Blocked, f.Small, w - pad, bottom - 18 * s, c.Red, TEXT_ALIGN_RIGHT)
    end
    grid(self, top, network and self.RequestMax or self.TPSMax)
    grid(self, middle, network and self.PayloadMax or self.PhysicsMax)
    grid(self, bottom, network and self.RejectMax or self.SpawnMax)
    local width = math.max(1, math.floor((right - left) / 300))
    local previous
    for _, point in ipairs(points) do
        local x = point.x
        if network then
            trace(previous, point, "requestY", top, blue)
            trace(previous, point, "payloadY", middle, violet)
            trace(previous, point, "rejectedY", bottom, c.Red)
        else
            trace(previous, point, "y", top, self.Tints[point.level])
            trace(previous, point, "physicsY", middle, violet)
            if point.spawnHeight > 0 then
                ui.Rect(blue, x - width + 1, bottom + height - point.spawnHeight, width, point.spawnHeight)
            end
            if point.blocked > 0 then
                ui.Rect(c.Red, x - 1, bottom + height - point.blockHeight, 3, 3)
            end
        end
        previous = point
    end
    for i = 0, 5 do
        local x = left + (right - left) * i / 5
        ui.Caption(self.Times[i], f.Detail, x, bottom + height + 15 * s, c.Muted, i == 5 and TEXT_ALIGN_RIGHT or TEXT_ALIGN_CENTER)
    end
    local mx, my = self:CursorPos()
    local selected
    if mx >= left and mx <= right and my >= top and my <= bottom + height then
        selected = self.ByAge[math.Round((right - mx) * 300 / (right - left))]
    end
    if selected then
        ui.Rect(white, selected.x, top, 1, height)
        ui.Rect(white, selected.x, middle, 1, height)
        ui.Rect(white, selected.x, bottom, 1, height)
    end
    local point = selected or last
    ui.Caption(network and point.netCaption or point.caption, f.Small, pad, h - 17 * s, white)
end

vgui.Register("BWPerformance", PANEL, "Panel")
