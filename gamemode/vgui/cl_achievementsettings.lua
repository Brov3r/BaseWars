---@class BWAchievementSettings : BWAchievementPage # Server settings and reward editor available to authorized staff.
--- Per-control paint handlers belong to the currently mounted editor.
---@diagnostic disable: inject-field
local PANEL = { Editor = true }
local ui = BW.MenuUI
local rect, caption = ui.Rect, ui.Caption

local function label(p, parent, x, y, width, text, font, ink)
    local s = p.Scale
    local holder = ui.Panel(parent, s, x, y, width, 28)
    local value = ui.Fit(text, font, width * s)
    if value ~= text then holder:SetTooltip(text) end
    holder.Paint = function(_, _, h) caption(value, font, 0, h / 2, ink) end
end

local function group(p, y, height)
    local view = ui.Panel(p.Canvas, p.Scale, 0, y, p.Width, height)
    view.Paint = function(_, w, h) rect(p.C.Row, 0, 0, w, h) end
    return view
end

local function toggle(p, parent, x, y, initial)
    local admin = BW.Config.Text.Admin
    local function refresh(button)
        button.Caption = button.Value and admin.On or admin.Off
        button.Style = button.Value and "selected" or nil
    end
    local btn = p:Action(parent, x, y, 92, "", function(control)
        control.Value = not control.Value
        refresh(control)
    end)
    btn.Value = initial
    refresh(btn)
    return btn
end

local function schedule(p)
    local w, f, c = p.Width, p.Fonts, p.C
    local cfg, defs, t = p.Data.settings, p.Defs, p.T.Editor
    local values, white = {}, BW.Config.Palette.White
    local half = w / 2
    local toggles = group(p, 0, 162)
    for i, key in ipairs(defs.Switches) do
        local x, y = (i - 1) % 2 * half, 12 + math.floor((i - 1) / 2) * 51
        label(p, toggles, x + 14, y + 3, half - 130, t[key] or p.T[key], f.Small, white)
        values[key] = toggle(p, toggles, x + half - 106, y, cfg[key])
    end
    local fields = group(p, 174, 162)
    for i, key in ipairs(defs.Numbers) do
        local x, y = (i - 1) % 2 * half, 12 + math.floor((i - 1) / 2) * 51
        label(p, fields, x + 14, y + 3, half - 130, t[key], f.Small, c.Muted)
        values[key] = p:Field(fields, x + half - 106, y, 92, cfg[key], 5)
    end
    local buttons = group(p, 348, 58)
    if p.Data.custom then
        p:Action(buttons, 14, 12, 144, t.Default, function() p:Send("reset", { "settings" }) end)
    end
    p:Action(buttons, w - 178, 12, 164, t.Save, function()
        local args = {}
        for _, key in ipairs(defs.Switches) do args[#args + 1] = values[key].Value and "1" or "0" end
        for _, key in ipairs(defs.Numbers) do args[#args + 1] = string.Trim(values[key]:GetText()) end
        p:Send("schedule", args)
    end, "primary")
    p.Hint = t.Pool
end

local function activity(p, view, row, width, selectMission)
    local t, f = p.T, p.Fonts
    local cfg = BW.Config.Achievements
    local function describe(key)
        if selectMission then
            return string.Interpolate(t.TaskTitle, { group = t[p.Defs:Group(key)], title = t.Missions[key] })
        end
        local entry = t.Actions[key]
        return string.Interpolate(entry.Goal, { target = row and row.target or 1, currency = BW.Config.Economy.Currency })
    end
    if row then
        label(p, view, 14, 44, width, describe(row.action), f.ButtonSmall, BW.Config.Palette.White)
        return row.action
    end
    local button = p:Action(view, 14, 40, width, BW.Config.Text.Admin.Select, function(control)
        local menu = DermaMenu()
        for key in SortedPairs(selectMission and cfg.Missions or cfg.Tracks) do
            local text = describe(key)
            menu:AddOption(text, function()
                if not IsValid(control) or p.Request then return end
                control.Key = key
                control.Caption = ui.Fit(text, f.ButtonSmall, (width - 16) * p.Scale)
                if selectMission then selectMission(key) end
            end)
        end
        menu:Open()
    end)
    return button
end

local function edit(p, row)
    local w, f, c, t = p.Width, p.Fonts, p.C, p.T.Editor
    local login = p.Kind == "Login"
    p.Editing, p.Message, p.Hint = true, nil, t.Limits
    p:LayoutBody(56)
    local title = row and p.Defs:Describe(row, true) or t.NewTitle
    label(p, p.Head, 18, 14, w - 250, title, f.Name, BW.Config.Palette.White)
    p:Action(p.Head, w - 202, 11, 104, BW.Config.Text.Admin.Cancel, function() p:OnMenuBack() end)
    local y = 0
    local action, target, name, enabled, extra
    if not login then
        local daily = p.Kind == "Daily"
        local view = group(p, 0, daily and 258 or 168)
        local split = daily and w - 108 or w * 0.6
        label(p, view, 14, 8, split - 26, t.Action, f.Small, c.Muted)
        if daily then
            p.Hint = t.TaskLimits
            local conditions = ui.Panel(view, p.Scale, 14, 168, w - 28, 82)
            local function selectMission(key)
                local cfg = BW.Config.Achievements
                local pair = cfg.Missions[key]
                local function objective(id, fallback)
                    if not id then return fallback end
                    local goal = string.Interpolate(p.T.Objectives[id], { target = BW.Config.Text.Notify.Ellipsis })
                    return string.Interpolate(t.Objective, { goal = goal, max = cfg.Objectives[id].Max })
                end
                conditions:Clear()
                local width = w - 152
                label(p, conditions, 0, 4, width, objective(pair and pair.First, t.First), f.Small, c.Muted)
                label(p, conditions, 0, 46, width, objective(pair and pair.Second, t.Second), f.Small, c.Muted)
                target = p:Field(conditions, width + 10, 0, 114, row and row.target or 1, 4)
                extra = p:Field(conditions, width + 10, 42, 114, row and row.extra or 1, 4)
            end
            selectMission(row and row.action)
            action = activity(p, view, row, split - 26, selectMission)
        else
            action = activity(p, view, row, split - 26)
            label(p, view, split, 8, w - split - 130, t.Target, f.Small, c.Muted)
            target = p:Field(view, split, 40, w - split - 120, row and row.target or 1, 10)
        end
        label(p, view, w - 106, 8, 92, t.Status, f.Small, c.Muted)
        enabled = toggle(p, view, w - 106, 40, not row or row.enabled)
        label(p, view, 14, 88, w - 28, t.Title, f.Small, c.Muted)
        name = p:Field(view, 14, 120, w - 28, row and row.title or "", 72)
        y = daily and 270 or 180
    end
    local values, width = {}, (w - 16) / 3
    local rewards = group(p, y, 88)
    for i, key in ipairs({ "Money", "Exp", "Coins" }) do
        local x = 14 + (i - 1) * width
        label(p, rewards, x, 8, width - 12, BW.Config.Text.Rewards[key], f.Small, c.Muted)
        values[i] = p:Field(rewards, x, 40, width - 12, row and row[key:lower()] or 0, 10)
    end
    local buttons = group(p, y + 100, 58)
    if row and row.custom and not row.created then
        p:Action(buttons, 14, 12, 144, t.Default, function() p:Send("reset", { row.id }) end)
    end
    p:Action(buttons, w - 178, 12, 164, t.Save, function()
        local key = row and row.action or action.Key
        local titleValue = name and string.Trim(name:GetText()) or ""
        if not key or #titleValue > 72 or titleValue:find("[%c<>]") then return p:Result(false, t.Invalid) end
        p:Send("save", { row and row.id or "", p.Kind, key, target and target:GetText() or row.target,
            values[1]:GetText(), values[2]:GetText(), values[3]:GetText(), (login or enabled.Value) and "1" or "0",
            titleValue, extra and extra:GetText() or "" })
    end, "primary")
end

local function listing(p, rows)
    local c, f, w, t = p.C, p.Fonts, p.Width, p.T.Editor
    for i, row in ipairs(rows) do
        local view = group(p, (i - 1) * 78, 70)
        local title, goal, reward = p.Defs:Describe(row, true)
        if goal ~= "" then title = string.Interpolate(p.T.Award, { name = title, goal = goal }) end
        label(p, view, 14, 5, w - 242, title, f.ButtonSmall, row.active and BW.Config.Palette.White or c.Muted)
        label(p, view, 14, 35, w - 242, reward, f.Small, c.Gold)
        if not row.active then
            label(p, view, w - 214, 21, 94, BW.Config.Text.Admin.Off, f.Small, c.Red)
        elseif row.custom then
            label(p, view, w - 214, 21, 94, t.Custom, f.Small, c.Accent)
        end
        p:Action(view, w - 114, 18, 100, t.Edit, function()
            p.Offset = p.List:GetVBar():GetScroll()
            edit(p, row)
        end)
    end
end

--- Displays the schedule or a searchable editor for one reward type. Client only. Returns nothing.
function PANEL:RenderPage()
    local t, w = self.T.Editor, self.Width
    local settings = self.Kind == "Settings"
    self:LayoutBody(settings and 56 or 102)
    if not self.Data then return end
    for i, key in ipairs({ "Settings", "Lifetime", "Daily", "Login" }) do
        self:Action(self.Head, 18 + (i - 1) * 139, 11, 131, t[key] or self.T[key], function()
            self.Kind, self.Message, self.Query, self.Offset, self.Page = key, nil, nil, nil, 1
            self:RenderPage()
        end, key == self.Kind and "selected" or nil)
    end
    if settings then return schedule(self) end
    self.Hint = self.Kind == "Daily" and t.Pool or nil
    local width = w
    if self.Kind ~= "Login" then
        width = width - 164
        self:Action(self.Head, w - 134, 56, 152, t.New, function() edit(self) end, "primary")
    end
    self:Search(18, 56, width, function(rows) listing(self, rows) end)
end

--- Leaves an open form on Escape unless its save is still pending. Client only.
---@return boolean handled # False when the containing F4 window should close.
function PANEL:OnMenuBack()
    if not self.Editing then return false end
    if not self.Request then
        self.Editing, self.Message = nil, nil
        self:RenderPage()
    end
    return true
end

vgui.Register("BWAchievementSettings", PANEL, "BWAchievementPage")
