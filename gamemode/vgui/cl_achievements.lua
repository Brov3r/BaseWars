---@class BWAchievementPage : EditablePanel # Scaled F4 achievement collection and shared staff controls.
---@field Deadline number # Timeout of the pending request in real seconds.
---@field Editor? boolean # True for the staff view, absent for the personal collection.
---@field Send fun(self: BWAchievementPage, op: string, args?: table) # Queues a view or settings request with optional arguments.
--- The menu supplies per-instance drawing and action handlers for Derma.
---@diagnostic disable: inject-field
local PANEL = {}

---@class BWAchievementAction : DButton # Action built for one achievement or filter.
---@field Caption string # Fitted caption used in custom painting.
---@field Style? string # Current selection or primary action style.

local ui = BW.MenuUI
local rect, caption, place = ui.Rect, ui.Caption, ui.Place
local medal = Material("icon16/medal_gold_1.png", "smooth")
local check = Material("icon16/accept.png", "smooth")
local calendar = Material("icon16/calendar.png", "smooth")
local taskIcons = {
    Movement = Material("icon16/map.png", "smooth"), Building = Material("icon16/bricks.png", "smooth"),
    Mixed = Material("icon16/flag_blue.png", "smooth")
}
local icons = {}
for key, track in pairs(BW.Config.Achievements.Tracks) do
    icons[key] = Material("icon16/" .. track.Icon .. ".png", "smooth")
end

--- Creates a themed action with centered text. Client only.
---@param parent Panel # Toolbar or card that owns the action.
---@param x number # Left edge in layout units.
---@param y number # Top edge in layout units.
---@param width number # Width in layout units.
---@param title string # Localized caption.
---@param click function # Called only when no server response is pending.
---@param style? string # Optional primary or selected emphasis.
---@return DButton button # Control whose caption and style can change after selection.
function PANEL:Action(parent, x, y, width, title, click, style)
    local button, tint = ui.Button(parent), ui.Transition()
    local c, f = self.C, self.Fonts
    place(button, self.Scale, x, y, width, 34)
    button.Caption, button.Style = title, style
    ---@param btn BWAchievementAction # Action with a dynamic caption and style.
    button.Paint = function(btn, w, h)
        local hot = btn:IsHovered() and not self.Request
        local fill, ink = hot and c.Border or c.Control, BW.Config.Palette.White
        if btn.Style == "primary" then fill, ink = hot and c.Active or c.Accent, c.Field end
        if btn.Style == "selected" then fill, ink = c.Selected, c.Accent end
        if self.Request then fill, ink = c.Control, c.Muted end
        rect(tint(fill), 0, 0, w, h)
        caption(btn.Caption, f.ButtonSmall, w / 2, h / 2, ink, TEXT_ALIGN_CENTER)
        return true
    end
    button.DoClick = function()
        if self.Request then return end
        ui.PlayClick()
        click(button)
    end
    return button
end

--- Creates a menu text field with an editable value. Client only.
---@param parent Panel # Owner of the field.
---@param x number # Left edge in layout units.
---@param y number # Top edge in layout units.
---@param width number # Width in layout units.
---@param value string|number # Initial content, including zero.
---@param limit number # Maximum number of editable characters.
---@param hint? string # Placeholder shown while blank, omitted for numeric inputs.
---@return DTextEntry entry # Field ready for value or search handlers.
function PANEL:Field(parent, x, y, width, value, limit, hint)
    local s, f, c = self.Scale, self.Fonts, self.C
    local holder = ui.Panel(parent, s, x, y, width, 34)
    local box = vgui.Create("DTextEntry", holder)
    place(box, s, 9, 0, width - 18, 34)
    box:SetDrawLanguageID(false)
    box:SetMaximumCharCount(limit)
    box:SetFont(f.ButtonSmall)
    box:SetText(tostring(value))
    holder.Paint = function(_, w, h)
        rect(c.Field, 0, 0, w, h)
        rect(box:HasFocus() and c.Accent or c.Border, 0, h - 1, w, 1)
    end
    box.Paint = function(entry, _, h)
        if hint and entry:GetText() == "" and not entry:HasFocus() then caption(hint, f.Small, 0, h / 2, c.Muted) end
        entry:DrawTextEntryText(BW.Config.Palette.White, c.Selected, c.Accent)
        return true
    end
    return box
end

--- Replaces the page body while retaining the current request and receipt. Client only. Returns nothing.
---@param height number # Space reserved for the fixed header in layout units.
function PANEL:LayoutBody(height)
    if IsValid(self.Body) then self.Body:Remove() end
    if IsValid(self.Pager) then self.Pager:Remove() end
    self.Pager = nil
    local s, c, w = self.Scale, self.C, self.Width
    local h = self:GetTall() / s - 36
    self.Body = ui.Panel(self, s, 0, 0, w + 36, h)
    self.Head = ui.Panel(self.Body, s, 0, 0, w + 36, height)
    self.Head.Paint = function(_, wide, tall)
        rect(c.Toolbar, 0, 0, wide, tall)
        rect(c.RowBorder, 0, tall - 1, wide, 1)
    end
    self.List = vgui.Create("DScrollPanel", self.Body)
    place(self.List, s, 18, height + 12, w + 12, h - height - 12)
    ui.StyleScroll(self.List, s)
    self.Canvas = self.List:GetCanvas()
    self:Action(self.Head, w - 86, 11, 104, BW.Config.Text.Admin.Refresh, function()
        self:Send(self.Editor and "editor" or "view")
    end)
end

local function nearest(a, b)
    if a.done ~= b.done then return not a.done end
    local pa, pb = a.value / a.target, b.value / b.target
    if pa ~= pb then return pa > pb end
    if a.target ~= b.target then return a.target < b.target end
    return a.id < b.id
end

-- Keep the number of Derma controls bounded even for a full staff catalog.
local function paginate(p, rows, render)
    if IsValid(p.Pager) then p.Pager:Remove() end
    local limit, s, t = 24, p.Scale, p.T
    local pages = math.max(1, math.ceil(#rows / limit))
    local function show(index)
        p.Page = index
        p.Canvas:Clear()
        local visible = {}
        for i = (index - 1) * limit + 1, math.min(#rows, index * limit) do
            visible[#visible + 1] = rows[i]
        end
        render(visible)
        p.List:InvalidateLayout(true)
        p.List:GetVBar():SetScroll(p.Offset or 0)
        p.Offset = nil
        if pages == 1 then return end
        p.Pager:Clear()
        local label = string.Interpolate(t.Page, { page = index, pages = pages })
        p.Pager.Paint = function(_, w, h)
            caption(label, p.Fonts.Small, w / 2, h / 2, p.C.Muted, TEXT_ALIGN_CENTER)
        end
        if index > 1 then p:Action(p.Pager, 0, 0, 92, t.Previous, function() show(index - 1) end) end
        if index < pages then p:Action(p.Pager, 172, 0, 92, t.Next, function() show(index + 1) end) end
    end
    if pages > 1 then p.Pager = ui.Panel(p, s, p.Width - 246, p:GetTall() / s - 35, 264, 34) end
    show(math.min(p.Page or 1, pages))
end

--- Searches by display title and objective, preserving the search field while scrolling. Client only. Returns nothing.
---@param x number # Search field left edge in layout units.
---@param y number # Search field top edge in layout units.
---@param width number # Search field width in layout units.
---@param render function # Receives the filtered rows and creates cards on the current canvas.
function PANEL:Search(x, y, width, render)
    local box = self:Field(self.Head, x, y, width, self.Query or "", 64, BW.Config.Text.Admin.Search)
    local function filter()
        self.Query = box:GetText()
        local query, rows = string.lower(self.Query), {}
        for _, row in ipairs(self.Data.rows) do
            if row.kind == self.Kind and (not self.Status or row.done == (self.Status == "Earned")) then
                local title, goal, reward = self.Defs:Describe(row, self.Editor)
                if string.lower(title .. " " .. goal .. " " .. reward):find(query, 1, true) then rows[#rows + 1] = row end
            end
        end
        if not self.Editor then table.sort(rows, nearest) end
        paginate(self, rows, render)
        if #rows == 0 then
            local empty = ui.Panel(self.Canvas, self.Scale, 0, 0, self.Width, 60)
            empty.Paint = function(_, w, h)
                caption(self.T.Empty, self.Fonts.Body, w / 2, h / 2, self.C.Muted, TEXT_ALIGN_CENTER)
            end
        end
    end
    box.OnValueChange = function()
        self.Page = 1
        filter()
    end
    filter()
end

local function card(self, row, n, columns)
    local s, c, f, t = self.Scale, self.C, self.Fonts, self.T
    local width = (self.Width + 10) / columns
    local tile = ui.Panel(self.Canvas, s, (n % columns) * width, math.floor(n / columns) * 126, width - 10, 116)
    local title, goal, reward = self.Defs:Describe(row)
    local separator = BW.Config.Economy.Separator
    local count = row.done and t.Earned or string.Interpolate(t.Count, {
        amount = string.Comma(row.value, separator), target = string.Comma(row.target, separator)
    })
    local tip = title .. "\n" .. goal .. "\n" .. reward .. "\n" .. count
    local space = tile:GetWide() - 34 * s
    surface.SetFont(f.Small)
    title = ui.Fit(title, f.Name, space - 45 * s - surface.GetTextSize(count))
    goal = ui.Fit(goal, f.Small, space)
    reward = ui.Fit(reward, f.Small, space)
    local fraction, tint = row.value / row.target, ui.Transition()
    tile:SetTooltip(tip)
    tile.Paint = function(panel, w, h)
        local hot = panel:IsHovered()
        local fill = row.done and (hot and c.OwnFactionHover or c.OwnFaction) or (hot and c.Hover or c.Row)
        rect(tint(fill), 0, 0, w, h)
        rect(row.done and c.Accent or c.Border, 0, 0, 3 * s, h)
        ui.Icon(row.done and check or icons[row.action] or medal, 17 * s, 23 * s, 16 * s)
        caption(title, f.Name, 44 * s, 23 * s, row.done and c.Accent or BW.Config.Palette.White)
        caption(count, f.Small, w - 17 * s, 23 * s, row.done and c.Accent or c.Muted, TEXT_ALIGN_RIGHT)
        caption(goal, f.Small, 17 * s, 50 * s, c.Muted)
        caption(reward, f.Small, 17 * s, 77 * s, c.Gold)
        rect(c.Field, 17 * s, 98 * s, space, 5 * s)
        rect(c.Accent, 17 * s, 98 * s, space * fraction, 5 * s)
    end
end

local function calendarDay(self, row, n)
    local s, c, f, t = self.Scale, self.C, self.Fonts, self.T
    local columns = math.max(3, math.floor((self.Width + 10) / 179))
    local width = (self.Width + 10) / columns
    local tile = ui.Panel(self.Canvas, s, n % columns * width, math.floor(n / columns) * 158, width - 10, 148)
    local title, _, reward, parts = self.Defs:Describe(row)
    local today = row.target == self.Data.slot
    local state = today and t.Today or row.done and t.Earned or row.target == self.Data.slot + 1 and t.Next or t.Upcoming
    local accent = today and c.Accent or row.done and c.Active or c.Muted
    tile:SetTooltip(reward)
    for i, part in ipairs(parts) do parts[i] = ui.Fit(part, f.ButtonSmall, tile:GetWide() - 28 * s) end
    tile.Paint = function(_, w, h)
        rect(today and c.Selected or row.done and c.OwnFaction or c.Row, 0, 0, w, h)
        rect(today and c.Accent or c.Border, 0, 0, w, 3 * s)
        ui.Icon(row.done and check or calendar, 14 * s, 23 * s, 16 * s)
        caption(title, f.Name, 40 * s, 23 * s, BW.Config.Palette.White)
        for i, part in ipairs(parts) do
            caption(part, f.ButtonSmall, 14 * s, (27 + i * 23) * s, c.Gold)
        end
        caption(state, f.Small, 14 * s, h - 21 * s, accent)
    end
end

local function mission(self, row, n)
    local s, f, c, t = self.Scale, self.Fonts, self.C, self.T
    local view = ui.Panel(self.Canvas, s, 0, n * 138, self.Width, 128)
    local title, goal, reward = self.Defs:Describe(row)
    local icon = row.done and check or taskIcons[self.Defs:Group(row.action)]
    local pair = BW.Config.Achievements.Missions[row.action]
    local space = view:GetWide() - 34 * s
    local function step(key, value, target, y)
        local text = string.Interpolate(t.Objectives[key], { target = target })
        local count = value == target and t.Earned or string.Interpolate(t.Count, { amount = value, target = target })
        local fitted = ui.Fit(text, f.Small, space - 92 * s)
        return function(w)
            local ink = value == target and c.Accent or c.Muted
            caption(fitted, f.Small, 17 * s, y * s, ink)
            caption(count, f.Small, w - 17 * s, y * s, ink, TEXT_ALIGN_RIGHT)
            rect(c.Field, 17 * s, (y + 15) * s, space, 4 * s)
            rect(c.Accent, 17 * s, (y + 15) * s, space * value / target, 4 * s)
        end
    end
    local first = step(pair.First, row.value, row.target, 56)
    local second = step(pair.Second, row.other, row.extra, 96)
    view:SetTooltip(title .. "\n" .. goal .. "\n" .. reward)
    reward = ui.Fit(reward, f.Small, space * 0.46)
    surface.SetFont(f.Small)
    title = ui.Fit(title, f.Name, space - surface.GetTextSize(reward) - 48 * s)
    view.Paint = function(_, w, h)
        rect(row.done and c.OwnFaction or c.Row, 0, 0, w, h)
        rect(row.done and c.Accent or c.Border, 0, 0, 3 * s, h)
        ui.Icon(icon, 17 * s, 23 * s, 16 * s)
        caption(title, f.Name, 44 * s, 23 * s, row.done and c.Accent or BW.Config.Palette.White)
        caption(reward, f.Small, w - 17 * s, 23 * s, c.Gold, TEXT_ALIGN_RIGHT)
        first(w)
        second(w)
    end
end

--- Rebuilds the selected view from the last private snapshot. Client only. Returns nothing.
function PANEL:RenderPage()
    local data, t, f, s, c = self.Data, self.T, self.Fonts, self.Scale, self.C
    local lifetime, login = self.Kind == "Lifetime", self.Kind == "Login"
    self:LayoutBody(lifetime and 109 or 78)
    if not data then return end
    local w, total, done, rows = self.Width, 0, 0, {}
    for _, row in ipairs(data.rows) do
        if row.kind == self.Kind then
            total = total + 1
            if row.done then done = done + 1 end
            rows[total] = row
        end
    end
    local summary = login and string.Interpolate(t.Cycle, { day = data.slot, total = data.cycle })
        or string.Interpolate(t.Progress, { done = done, total = total })
    local label = login and string.Interpolate(t.Streak, { count = data.streak }) or lifetime and t.Category or t.Personal
    local heading = ui.Panel(self.Head, s, 18, 0, w - 122, 70)
    local meter = total > 0 and done / total or 0
    local cached, countdown
    heading.Paint = function(_, wide)
        ui.Icon(login and calendar or medal, 0, 28 * s, 16 * s)
        caption(label, f.Name, 26 * s, 28 * s, BW.Config.Palette.White)
        caption(summary, f.Label, wide, 28 * s, c.Accent, TEXT_ALIGN_RIGHT)
        local length = lifetime and wide or wide - 198 * s
        rect(c.Field, 0, 54 * s, length, 5 * s)
        rect(c.Accent, 0, 54 * s, length * meter, 5 * s)
        if lifetime then return end
        local minutes = math.max(0, math.ceil((self.ResetAt - RealTime()) / 60))
        if cached ~= minutes then
            cached = minutes
            countdown = string.Interpolate(login and t.NextDay or t.Reset,
                { hours = math.floor(minutes / 60), minutes = minutes % 60 })
        end
        caption(countdown, f.Small, wide, 56 * s, c.Muted, TEXT_ALIGN_RIGHT)
    end
    self.Hint = login and (data.reset and t.Restart or t.Resume)
        or lifetime and t.Automatic or t.DailyHint
    if not lifetime then
        for i, row in ipairs(rows) do
            if login then calendarDay(self, row, i - 1) else mission(self, row, i - 1) end
        end
        if total == 0 then self.Hint = t.Empty end
        return
    end
    for i, key in ipairs({ "All", "Active", "Earned" }) do
        local status = key ~= "All" and key or nil
        local label = t[key]
        --- These three filter keys always reference localized captions.
        ---@cast label string
        self:Action(self.Head, 18 + (i - 1) * 124, 66, 116, label, function()
            self.Status, self.Page = status, 1
            self:RenderPage()
        end, self.Status == status and "selected" or nil)
    end
    self:Search(394, 66, w - 376, function(matches)
        local columns = math.max(1, math.floor((w + 10) / 404))
        for i, row in ipairs(matches) do card(self, row, i - 1, columns) end
    end)
end

--- Reuses the same private snapshot between player tabs. Client only. Returns nothing.
---@param window BWMenu # F4 window providing the shared font sizes and scale.
---@param id string # Registered navigation ID identifying this tab.
function PANEL:Activate(window, id)
    self.Scale, self.Fonts = window.Scale, window.Fonts
    self.Width = self:GetWide() / self.Scale - 36
    self.T, self.C = BW.Config.Text.Achievements, BW.Config.Colors.Menu
    self.Defs = BW.Loader.Modules.achievementdefs
    self.Kind = self.Editor and "Settings" or id:match("%.(%w+)$")
    self:SetPaintBackgroundEnabled(false)
    self:RenderPage()
    if not self.Data and not self.Request then self:Send(self.Editor and "editor" or "view") end
end

--- Applies a matching reply or a timeout without discarding rejected form values. Client only. Returns nothing.
---@param ok boolean # True for a successful read or committed edit.
---@param message string # Localized feedback or an empty string on reads.
---@param data? table # New private snapshot, absent on failure.
function PANEL:Result(ok, message, data)
    self.Request, self.Success = nil, ok
    self.Message = message ~= "" and ui.Fit(message, self.Fonts.Small, self.Width * self.Scale) or nil
    if self.Message then ui.PlayResult(ok) end
    if not ok or not data then return end
    self.Data, self.Editing = data, nil
    if data.remaining then self.ResetAt, self.Expired = RealTime() + data.remaining, nil end
    self:RenderPage()
end

--- Requests the next draw once at rollover and unlocks unanswered forms. Client only. Returns nothing.
function PANEL:Think()
    if self.Request and RealTime() >= self.Deadline then self:Result(false, BW.Config.Text.Rewards.Timeout) end
    if self.ResetAt and not self.Expired and RealTime() >= self.ResetAt and not self.Request then
        self.Expired = true
        self:Send("view")
    end
end

--- Draws persistent feedback below the scroll area. Client only. Returns nothing.
---@param _ number # Available width in pixels.
---@param h number # Available height in pixels.
function PANEL:Paint(_, h)
    local message = self.Request and self.T.Loading or self.Message or self.Hint
    if not message then return end
    local c = self.C
    local ink = self.Request and c.Muted or self.Message and (self.Success and c.Accent or c.Red) or c.Muted
    caption(message, self.Fonts.Small, 18 * self.Scale, h - 18 * self.Scale, ink)
end

vgui.Register("BWAchievementPage", PANEL, "EditablePanel")
