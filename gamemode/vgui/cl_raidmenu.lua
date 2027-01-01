---@class BWRaidMenu : EditablePanel # Shared scanner, reports and live raid progress in the F4 window.
---@field Empty? string # Message displayed when no rows are available.
---@field Expires number # Game time in seconds when the next report expires.
---@field Title string # Fitted heading for the current tab.
local PANEL = {}
local ui = BW.MenuUI
local caption, rect, fit, place = ui.Caption, ui.Rect, ui.Fit, ui.Place
local shield = Material("icon16/shield.png", "smooth")
local attackIcon = Material("icon16/bomb.png", "smooth")
local searchIcon = Material("icon16/magnifier.png", "smooth")
local refreshIcon = Material("icon16/arrow_refresh.png", "smooth")
local clockIcon = Material("icon16/clock.png", "smooth")
local hintIcon = Material("icon16/information.png", "smooth")
local interpolate = string.Interpolate

-- Share the same elapsed-second labels between all visible timers.
local times = {}
local function remaining(deadline)
    local seconds = math.max(0, math.ceil(deadline - CurTime()))
    if not times[seconds] then
        times[seconds] = interpolate(BW.Config.Text.Raids.Time, {
            minutes = string.format("%02d", math.floor(seconds / 60)), seconds = string.format("%02d", seconds % 60)
        })
    end
    return times[seconds]
end

local function timerLabel(view, template, deadline)
    local time = remaining(deadline)
    if view.lastTime ~= time or view.template ~= template then
        view.lastTime, view.template = time, template
        view.timeLabel = interpolate(template, { time = time })
    end
    return view.timeLabel
end

local function action(p, parent, x, y, width, title, submit, disabled, danger)
    local s, c, f = p.Scale, p.Colors, p.Fonts
    local btn = ui.Button(parent)
    place(btn, s, x, y, width, 36)
    local label = fit(title, f.ButtonSmall, (width - 12) * s)
    btn.DoClick = function()
        if disabled and disabled() then return end
        ui.PlayClick()
        submit()
    end
    btn.Paint = function(view, w, h)
        local inactive = disabled and disabled()
        local bg = danger and (view:IsHovered() and c.DangerHover or c.Danger) or (view:IsHovered() and c.Active or c.Accent)
        rect(inactive and c.Control or bg, 0, 0, w, h)
        local ink = inactive and c.Muted or danger and BW.Config.Palette.White or c.Field
        caption(label, f.ButtonSmall, w / 2, h / 2, ink, TEXT_ALIGN_CENTER)
        return true
    end
    return btn
end

local function search(p, width)
    local s, c, f = p.Scale, p.Colors, p.Fonts
    local holder = ui.Panel(p, s, 18, 14, width, 40)
    local box = vgui.Create("DTextEntry", holder)
    place(box, s, 36, 0, width - 46, 40)
    local hint = fit(p.Text.Search, f.Small, (width - 46) * s)
    box:SetDrawLanguageID(false)
    box:SetMaximumCharCount(64)
    box:SetAllowNonAsciiCharacters(true)
    box:SetFont(f.Body)
    box:SetText(p.Query or "")
    box.OnChange = function(view)
        p.Query, p.Dirty = view:GetText(), true
    end
    holder.OnMousePressed = function() box:RequestFocus() end
    holder.Paint = function(_, w, h)
        rect(c.Field, 0, 0, w, h)
        rect(box:HasFocus() and c.Accent or c.Border, 0, h - 1, w, 1)
        ui.Icon(searchIcon, 12 * s, h / 2, 16 * s)
    end
    box.Paint = function(view, _, h)
        if view:GetText() == "" and not view:HasFocus() then
            caption(hint, f.Small, 0, h / 2, c.Muted)
        end
        view:DrawTextEntryText(BW.Config.Palette.White, c.Selected, c.Accent)
        return true
    end
end

local function toolbar(p)
    local s, c, t = p.Scale, p.Colors, p.Text
    local right = 18 + p.Width
    if p.Tab == "raids" then
        -- Reserve both readings so equipping the shield or finishing a cooldown never shifts the search field.
        surface.SetFont(p.Fonts.Small)
        local fullTimer = interpolate(t.Recharge, { time = remaining(CurTime() + BW.Config.Raids.ScanCooldown) })
        local timerWidth = math.max(144, 52 + math.ceil(math.max(surface.GetTextSize(fullTimer), surface.GetTextSize(t.Ready)) / s))
        local guardWidth = math.max(172, 48 + math.ceil(math.max(surface.GetTextSize(t.Protected), surface.GetTextSize(t.Exposed)) / s))
        local recharge = right - 40 - 10 - timerWidth
        local protection = recharge - 10 - guardWidth
        search(p, protection - 10 - 18)
        local guard = ui.Panel(p, s, protection, 14, guardWidth, 40)
        guard.Paint = function(_, w, h)
            local equipped = LocalPlayer():GetNW2Bool("bw_AntiScan", false)
            rect(equipped and c.Selected or c.Control, 0, 0, w, h)
            ui.Icon(shield, 12 * s, h / 2, 16 * s)
            caption(equipped and t.Protected or t.Exposed, p.Fonts.Small, 36 * s, h / 2, equipped and c.Accent or c.Muted)
        end
        local timer = ui.Panel(p, s, recharge, 14, timerWidth, 40)
        timer.Paint = function(view, w, h)
            local waiting = (p.State.ready or 0) > CurTime()
            local label = waiting and timerLabel(view, t.Recharge, p.State.ready) or t.Ready
            rect(waiting and c.LeaderBadge or c.Selected, 0, 0, w, h)
            ui.Icon(clockIcon, 12 * s, h / 2, 16 * s)
            caption(label, p.Fonts.Small, 36 * s, h / 2, waiting and c.Gold or c.Accent)
        end
    end
    local btn = ui.Button(p)
    place(btn, s, right - 40, 14, 40, 40)
    btn:SetTooltip(p.Text.Refresh)
    btn.DoClick = function()
        ui.PlayClick()
        p.Request(0)
    end
    btn.Paint = function(view, w, h)
        rect(view:IsHovered() and p.Colors.Hover or p.Colors.Control, 0, 0, w, h)
        ui.Icon(refreshIcon, (w - 16 * p.Scale) / 2, h / 2, 16 * p.Scale)
        return true
    end
end

local function card(p, y, height)
    local view = ui.Panel(p.List:GetCanvas(), p.Scale, 0, y, p.Width, height)
    return view
end

local function row(p, y, ply, report)
    local s, c, f, t = p.Scale, p.Colors, p.Fonts, p.Text
    local group = ply:GetFaction()
    local nameWidth = (p.Width - (report and 526 or 252)) * s
    local name = fit(ply:Nick(), f.Body, nameWidth)
    local faction = fit(group and group.Label or t.Solo, f.Small, nameWidth)
    local view = card(p, y, report and 100 or 70)
    ui.Avatar(view, ply, s, 14, 13, 44)
    local uid = ply:UserID()
    local profit, balance, problem
    if report then
        profit = interpolate(t.Profit, {
            amount = BW.Loader.Modules.bigint.Compact(report.reward), currency = BW.Config.Economy.Currency
        })
        balance = interpolate(t.Sizes, { attack = p.State.count, defense = report.count })
        problem = report.problem ~= "" and fit(report.problem, f.Small, (p.Width - 32) * s)
        if problem then view:SetTooltip(report.problem) end
        p.Expires = math.min(p.Expires, report.expires)
    end
    action(p, view, p.Width - 164, 17, 150, report and t.Start or t.Scan, function()
        if IsValid(ply) and ply:UserID() == uid then p.Request(report and 2 or 1, uid) end
    end, function()
        if report then return problem or report.expires <= CurTime() end
        return not IsValid(ply) or (p.State.ready or 0) > CurTime() or not ply:Alive()
    end)
    view.Paint = function(control, w, h)
        rect(control:IsHovered() and c.Hover or c.Row, 0, 0, w, h)
        caption(name, f.Body, 74 * s, 24 * s, BW.Config.Palette.White)
        caption(faction, f.Small, 74 * s, 47 * s, c.Muted)
        if report then
            caption(profit, f.Label, w - 438 * s, 24 * s, c.Accent)
            caption(balance, f.Small, w - 438 * s, 47 * s, c.Muted)
            rect(c.RowBorder, 14 * s, 67 * s, w - 28 * s, 1)
            caption(problem or timerLabel(control, t.Valid, report.expires), f.Small, 14 * s, 83 * s,
                problem and c.Gold or c.Muted)
        end
    end
    return y + (report and 110 or 80)
end

local function targets(p)
    local me, y = LocalPlayer(), 0
    if p.Tab == "raids.intel" then
        for _, report in ipairs(p.State.reports) do
            local ply = Player(report.uid)
            if report.expires > CurTime() and IsValid(ply) and not BW.IsHidden(ply) and not me:IsFactionMember(ply) then
                y = row(p, y, ply, report)
            end
        end
        if y == 0 then p.Empty = p.Text.NoReports end
        return
    end
    local query = string.lower(string.Trim(p.Query or ""))
    for _, ply in ipairs(player.GetAll()) do
        if ply ~= me and not BW.IsHidden(ply) and not me:IsFactionMember(ply) and ply:Team() ~= TEAM_SPECTATOR
            and (query == "" or string.find(string.lower(ply:Nick() .. " " .. ply:GetFactionName()), query, 1, true)) then
            y = row(p, y, ply)
        end
    end
    if y == 0 then p.Empty = p.Text.Empty end
end

local function endControl(p, raid)
    local c, s, f, t = p.Colors, p.Scale, p.Fonts, p.Text
    ---@class BWRaidControls : BWMenuSurface # Attacker controls for ending a raid.
    ---@field Confirming? boolean # Whether the result preview and confirmation are visible.
    local bar = card(p, 116, 56)
    local hint = interpolate(t.EndHint, { minutes = BW.Config.Raids.Cooldown / 60 })
    hint = fit(hint, f.Small, (p.Width - 192) * s)
    local win = fit(t.ConfirmWin, f.Small, (p.Width - 324) * s)
    local loss = fit(t.ConfirmLoss, f.Small, (p.Width - 324) * s)
    local initial, confirm, cancel
    local function prompt(show)
        bar.Confirming = show
        initial:SetVisible(not show)
        confirm:SetVisible(show)
        cancel:SetVisible(show)
    end
    local function disabled()
        return p.State.raid ~= raid or raid.ends <= CurTime()
    end
    initial = action(p, bar, p.Width - 164, 10, 150, t.End, function() prompt(true) end, disabled, true)
    -- Place Cancel under the first click so a double click cannot end a raid.
    cancel = action(p, bar, p.Width - 146, 10, 132, t.Cancel, function() prompt(false) end)
    confirm = action(p, bar, p.Width - 306, 10, 150, t.ConfirmEnd, function()
        prompt(false)
        p.Request(3, raid.id)
    end, disabled, true)
    prompt(false)
    ---@param view BWRaidControls # Card that owns this display state.
    bar.Paint = function(view, w, h)
        rect(c.Row, 0, 0, w, h)
        local message = view.Confirming and (raid.winning and win or loss) or hint
        local color = view.Confirming and (raid.winning and c.Accent or c.Gold) or c.Muted
        caption(message, f.Small, 14 * s, h / 2, color)
    end
end

local function roster(p, side, left, top, attacking)
    local c, s, f, t = p.Colors, p.Scale, p.Fonts, p.Text
    local width = (p.Width - 12) / 2
    local title = ui.Panel(p.List:GetCanvas(), s, left, top, width, 42)
    title.Paint = function(_, w, h)
        rect(c.Toolbar, 0, 0, w, h)
        ui.Icon(attacking and attackIcon or shield, 14 * s, h / 2, 16 * s)
        caption(attacking and t.Attack or t.Defense, f.Label, 40 * s, h / 2, attacking and c.Gold or c.Active)
    end
    for i, member in ipairs(side.members) do
        local view = ui.Panel(p.List:GetCanvas(), s, left, top + i * 46, width, 42)
        local name = fit(member.name, f.Label, (width - (attacking and 211 or 28)) * s)
        view:SetTooltip(member.name)
        view.Paint = function(control, w, h)
            rect(c.Row, 0, 0, w, h)
            caption(name, f.Label, 14 * s, h / 2, BW.Config.Palette.White)
            if not attacking then return end
            local active = member.untilTime > CurTime()
            local value = active and timerLabel(control, t.Support, member.untilTime) or t.Out
            caption(value, f.Detail, w - 12 * s, h / 2, active and c.Accent or c.Muted, TEXT_ALIGN_RIGHT)
        end
    end
end

local function battle(p)
    local raid, c, s, f, t = p.State.raid, p.Colors, p.Scale, p.Fonts, p.Text
    if not raid then p.Empty = t.NoRaid return end
    ---@class BWRaidScore : BWMenuSurface # Progress cached until another server update.
    ---@field revision? integer # Last score revision painted.
    ---@field progress string # Localized caption for the current score.
    ---@field fraction number # Destroyed fraction of total equipment value, from zero to one.
    local score = card(p, 0, 108)
    local big = BW.Loader.Modules.bigint
    ---@param view BWRaidScore # Card that owns this display state.
    score.Paint = function(view, w, h)
        if view.revision ~= raid.revision then
            view.revision = raid.revision
            view.progress = interpolate(t.Progress, {
                currency = BW.Config.Economy.Currency, lost = big.Compact(raid.destroyed), total = big.Compact(raid.total)
            })
            view.fraction = math.Clamp(tonumber(raid.destroyed) / math.max(1, tonumber(raid.total)), 0, 1)
        end
        rect(c.Row, 0, 0, w, h)
        caption(view.progress, f.Name, 16 * s, 24 * s, BW.Config.Palette.White)
        caption(t.Threshold, f.Small, w - 16 * s, 24 * s, c.Gold, TEXT_ALIGN_RIGHT)
        local width = w - 32 * s
        rect(c.Field, 16 * s, 49 * s, width, 12 * s)
        rect(c.Accent, 16 * s, 49 * s, width * view.fraction, 12 * s)
        rect(c.Gold, w / 2 - 1, 44 * s, 2, 22 * s)
        caption(t.Objective, f.Small, 16 * s, 84 * s, c.Muted)
    end
    if raid.canEnd then endControl(p, raid) end
    local top = raid.canEnd and 184 or 120
    roster(p, raid.attack, 0, top, true)
    roster(p, raid.defense, (p.Width + 12) / 2, top, false)
    local y = top + 56 + math.max(#raid.attack.members, #raid.defense.members) * 46
    local rules = card(p, y, 56)
    local rule = interpolate(t.Rule, { seconds = BW.Config.Raids.Inactivity })
    rules.Paint = function()
        caption(rule, f.Detail, 0, 12 * s, c.Gold)
        caption(t.Limits, f.Detail, 0, 36 * s, c.Muted)
    end
end

local function rebuild(p)
    local state, t = p.State, p.Text
    p.Dirty, p.Empty, p.Expires = nil, nil, math.huge
    p.List:Clear()
    if p.Tab == "raids.active" then
        p.Title = state.raid and interpolate(t.Battle, { attack = state.raid.attack.label, defense = state.raid.defense.label }) or t.Active
        battle(p)
    else
        p.Title = t.Intel
        targets(p)
    end
    p.Title = fit(p.Title, p.Fonts.Title, (p.Width - 300) * p.Scale)
    p.List:InvalidateLayout(true)
end

--- Share the active page and the server snapshot across the three F4 tabs. Client only. Returns nothing.
---@param window BWMenu # Active F4 shell with resolution-specific fonts and helpers.
---@param id string # Selected tab key from the navigation registry.
---@param state table # Private reports and raid data from the server.
---@param request function # Sends the intent and selected connection or raid ID.
function PANEL:Activate(window, id, state, request)
    self:Clear()
    self.Window, self.Tab, self.State, self.Request = window, id, state, request
    local s = window.Scale
    self.Scale, self.Fonts = s, window.Fonts
    self.Colors, self.Text = BW.Config.Colors.Menu, BW.Config.Text.Raids
    self.Width = self:GetWide() / s - 36
    self.ToolbarHeight = id == "raids.active" and 68 or 94
    local top = self.ToolbarHeight + 12
    self.List = vgui.Create("DScrollPanel", self)
    place(self.List, s, 18, top, self.Width + 10, self:GetTall() / s - top - 16)
    ui.StyleScroll(self.List, s)
    toolbar(self)
    local hint = id == "raids" and interpolate(self.Text.Range, { range = BW.Config.Raids.RadarRange }) or self.Text.ReportsHint
    self.Hint = fit(hint, self.Fonts.Small, (self.Width - 36) * s)
    self.Context, self.Rank = LocalPlayer():GetFactionID(), LocalPlayer():GetFactionRank()
    self.PlayerCount = player.GetCount()
    rebuild(self)
end

--- Rebuild only for changed reports or roster membership. Client only. Returns nothing.
function PANEL:Think()
    if not self.State or not IsValid(self.List) then return end
    local me, count = LocalPlayer(), player.GetCount()
    local context, rank = me:GetFactionID(), me:GetFactionRank()
    if self.Context ~= context or self.Rank ~= rank or self.PlayerCount ~= count then
        self.Context, self.Rank, self.PlayerCount = context, rank, count
        self.Request(0)
        self.Dirty = true
    end
    if self.Dirty or CurTime() >= self.Expires then rebuild(self) end
end

--- Draw tab status and the shared radar cooldown. Client only. Returns nothing.
---@param w number # Page width in pixels.
---@param h number # Page height in pixels.
function PANEL:Paint(w, h)
    if not self.State then return end
    local state, s, t, f, c = self.State, self.Scale, self.Text, self.Fonts, self.Colors
    local x, y = w - 72 * s, 34 * s
    local height = math.Round(self.ToolbarHeight * s)
    rect(c.Toolbar, 0, 0, w, height)
    rect(c.RowBorder, 0, height - 1, w, 1)
    if self.Tab ~= "raids" then
        caption(self.Title, f.Title, 18 * s, y, BW.Config.Palette.White)
        if state.raid then
            caption(timerLabel(self, t.Remaining, state.raid.ends), f.Label, x, y, c.Accent, TEXT_ALIGN_RIGHT)
        elseif (state.rest or 0) > CurTime() then
            caption(timerLabel(self, t.Recovery, state.rest), f.Label, x, y, c.Gold, TEXT_ALIGN_RIGHT)
        end
    end
    if self.Tab ~= "raids.active" then
        ui.Icon(hintIcon, 30 * s, 74 * s, 16 * s)
        caption(self.Hint, f.Small, 54 * s, 74 * s, c.Muted)
    end
    if self.Empty then caption(self.Empty, f.Body, w / 2, (h + height) / 2, c.Muted, TEXT_ALIGN_CENTER) end
end

vgui.Register("BWRaidMenu", PANEL, "EditablePanel")
