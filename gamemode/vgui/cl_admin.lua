---@class BWAdminButton : DButton # Action or choice with a caption fitted to its width.
---@field Title string # Current truncated action name.
---@field Style? string # Visual emphasis, absent for a normal action.
---@field Rename fun(title: string) # Recalculates the caption and tooltip for this action.

---@class BWAdminPage : EditablePanel # Private administrative view waiting for a single authorized reply.
---@field Outcome? DTextEntry # Resolution editor while a report is open.
---@field ReportField? DTextEntry # Search input on the reports page.
---@field Popup? DButton # Background used to dismiss the active choice or color popup.
---@field Error? boolean # Whether to draw the current message as an error.
---@field Request? integer # Sequence number of the pending request.
---@field Deadline number # Real time in seconds when the current request expires.
---@field Message? string # Pending status or last feedback fitted to this view.
local PANEL = {}
local ui = BW.MenuUI
local rect, caption, place = ui.Rect, ui.Caption, ui.Place
local icons = {}
for _, id in ipairs({ "bullet_arrow_down", "bullet_arrow_right", "bullet_arrow_up", "tick", "shield",
    "group_key", "group", "key", "cog", "money", "wrench", "server_edit", "book_open", "user", "magnifier",
    "application_osx_terminal", "palette", "lock", "cross", "arrow_refresh", "add", "disk", "flag_red", "comment" }) do
    icons[id] = Material("icon16/" .. id .. ".png", "smooth")
end

local function heading(p, parent, x, y, width, title, icon)
    local s, c = p.Scale, p.C
    local view = ui.Panel(parent, s, x, y, width, 38)
    local titleText = ui.Fit(title, p.Fonts.Name, (width - 34) * s)
    view.Paint = function(_, w, h)
        ui.Icon(icon, 2 * s, h / 2, 16 * s)
        caption(titleText, p.Fonts.Name, 27 * s, h / 2, BW.Config.Palette.White)
        rect(c.RowBorder, 0, h - 1, w, 1)
    end
end

local function label(p, parent, x, y, w, text, color, font)
    local s, f = p.Scale, font or p.Fonts.Small
    local panel = ui.Panel(parent, s, x, y, w, 34)
    local fitted = ui.Fit(text, f, w * s)
    if fitted ~= text then panel:SetTooltip(text) end
    panel.Paint = function(_, _, h) caption(fitted, f, 0, h / 2, color or p.C.Muted) end
end

local function button(p, parent, x, y, w, title, action, style)
    local b, c, f = ui.Button(parent), p.C, p.Fonts.ButtonSmall
    --- The action builder adds a caption and a rename callback to this button.
    ---@cast b BWAdminButton
    place(b, p.Scale, x, y, w, 34)
    local tint = ui.Transition()
    local function rename(value)
        b.Title = ui.Fit(value, f, (w - 14) * p.Scale)
        b:SetTooltip(b.Title ~= value and value or nil)
    end
    rename(title)
    ---@param btn BWAdminButton # Action with a fitted title and visual style.
    b.Paint = function(btn, width, height)
        local hot = btn:IsHovered()
        local bg, ink = hot and c.Border or c.Control, BW.Config.Palette.White
        if btn.Style == "primary" then bg, ink = hot and c.Active or c.Accent, c.Field
        elseif btn.Style == "danger" then bg, ink = hot and c.DangerHover or c.Danger, c.Red
        elseif btn.Style == "selected" then bg, ink = c.Selected, c.Accent
        elseif btn.Style == "quiet" then bg, ink = hot and c.Hover or c.Toolbar, hot and c.Accent or c.Muted end
        rect(tint(bg), 0, 0, width, height)
        caption(btn.Title, f, width / 2, height / 2, ink, TEXT_ALIGN_CENTER)
        return true
    end
    b.Style, b.Rename = style, rename
    b.DoClick = function()
        if p.Request then return end
        ui.PlayClick()
        action(b)
    end
    return b
end

local function field(p, parent, x, y, width, hint, value, limit)
    local frame = ui.Panel(parent, p.Scale, x, y, width, 34)
    local box, c = vgui.Create("DTextEntry", frame), p.C
    local search = hint == p.T.Search or hint == p.T.PlayerSearch or hint == p.T.Filter or hint == p.T.SearchPermissions
    local inset = search and 32 or 9
    place(box, p.Scale, inset, 1, width - inset - 6, 32)
    local placeholder = ui.Fit(hint, p.Fonts.Small, (width - inset - 8) * p.Scale)
    frame.Paint = function(_, w, h)
        rect(box:HasFocus() and c.Accent or c.Border, 0, 0, w, h)
        rect(c.Field, 1, 1, w - 2, h - 2)
        if search then ui.Icon(icons.magnifier, 9 * p.Scale, h / 2, 16 * p.Scale) end
    end
    box:SetDrawLanguageID(false)
    box:SetUpdateOnType(true)
    box:SetMaximumCharCount(limit or 96)
    box:SetFont(p.Fonts.ButtonSmall)
    box:SetText(tostring(value or ""))
    box:SetTooltip(hint)
    box.Paint = function(entry, w, h)
        rect(c.Field, 0, 0, w, h)
        if not entry:HasFocus() and entry:GetText() == "" then caption(placeholder, p.Fonts.Small, 0, h / 2, c.Muted) end
        entry:DrawTextEntryText(BW.Config.Palette.White, c.Selected, c.Accent)
        return true
    end
    return box
end

local function scroll(p, parent, x, y, w, h)
    local list = vgui.Create("DScrollPanel", parent)
    place(list, p.Scale, x, y, w, h)
    ui.StyleScroll(list, p.Scale)
    return list:GetCanvas(), list
end

local function dismiss(p)
    if IsValid(p.Popup) then p.Popup:Remove() end
    p.Popup, p.OpenChoice = nil, nil
end

-- Anchor the list in page space so scrolling forms cannot clip it or capture outside clicks.
local function choose(p, parent, x, y, w, title, choices, onSelect)
    local s, c, f = p.Scale, p.C, p.Fonts.Small
    local current = title
    local function open(btn)
        dismiss(p)
        local overlay = ui.Button(p)
        p.Popup, p.OpenChoice = overlay, btn
        overlay:SetSize(p:GetWide(), p:GetTall())
        overlay:SetZPos(1000)
        overlay.Paint = function() return true end
        overlay.DoClick = function() dismiss(p) end
        local sx, sy = btn:LocalToScreen(0, 0)
        local left, top = p:ScreenToLocal(sx, sy)
        local width = math.max(w, 228)
        local height = math.min(258, table.Count(choices) * 34 + 8)
        left, top = math.Clamp(left / s, 4, p:GetWide() / s - width - 4), top / s
        local above = top + 40 + height > p:GetTall() / s and top >= height + 5
        top = above and top - height - 4 or top + 38
        height = math.min(height, p:GetTall() / s - top - 4)
        local box = ui.Panel(overlay, s, left, top, width, height)
        box.Paint = function(_, wide, tall)
            rect(c.Border, 0, 0, wide, tall)
            rect(c.Header, 1, 1, wide - 2, tall - 2)
        end
        local canvas = scroll(p, box, 4, 4, width - 8, height - 8)
        local index = 0
        for key, name in SortedPairs(choices) do
            local option, active = ui.Button(canvas), current == name
            place(option, s, 0, index * 34, width - 16, 33)
            local text = ui.Fit(name, f, (width - 80) * s)
            if text ~= name then option:SetTooltip(name) end
            option.Paint = function(control, wide, tall)
                rect(control:IsHovered() and c.Hover or active and c.Selected or c.Header, 0, 0, wide, tall)
                caption(text, f, 10 * s, tall / 2, active and c.Accent or BW.Config.Palette.White)
                if active then ui.Icon(icons.tick, wide - 24 * s, tall / 2, 16 * s) end
                return true
            end
            option.DoClick = function()
                dismiss(p)
                if not IsValid(btn) then return end
                current = name
                btn.Rename(name)
                onSelect(key)
            end
            index = index + 1
        end
    end
    local b = button(p, parent, x, y, w, title, open)
    b.Rename = function(value)
        b.Title = ui.Fit(value, f, (w - 48) * s)
        b:SetTooltip(value)
    end
    b.Rename(title)
    ---@param btn BWAdminButton # Action with a fitted title and visual style.
    b.Paint = function(btn, width, height)
        local active, hot = p.OpenChoice == btn, btn:IsHovered()
        rect((active or hot) and c.Accent or c.Border, 0, 0, width, height)
        rect(hot and c.Hover or c.Control, 1, 1, width - 2, height - 2)
        rect(c.Border, width - 32 * s, 6 * s, 1, height - 12 * s)
        caption(btn.Title, f, 10 * s, height / 2, BW.Config.Palette.White)
        ui.Icon(active and icons.bullet_arrow_up or icons.bullet_arrow_down, width - 24 * s, height / 2, 16 * s)
        return true
    end
    return b
end

local function row(p, parent, y, w, h)
    local box = ui.Panel(parent, p.Scale, 0, y, w, h)
    box.Paint = function(_, width, height) rect(p.C.Row, 0, 0, width, height) end
    return box
end

local function clear(p)
    dismiss(p)
    if IsValid(p.Body) then p.Body:Remove() end
    p.Body = ui.Panel(p, p.Scale, 14, 14, p.W, p.H)
    p.Message = nil
    return p.Body
end

local function feedback(p, message, error)
    p.Message = ui.Fit(message, p.Fonts.Small, p.W * p.Scale)
    p.Error = error
    ui.PlayResult(not error)
end

local function playerField(p, parent, x, y, w)
    local box = field(p, parent, x, y, w - 200, p.T.Args.account)
    local players = {}
    for _, ply in player.Iterator() do
        if not BW.IsHidden(ply) then
            players["#" .. ply:UserID()] = string.Interpolate(p.T.RolePlayer, { name = ply:Nick(), role = BW.RoleID(ply) })
        end
    end
    choose(p, parent, x + w - 192, y, 192, p.T.Choose, players, function(key) box:SetText(key) end)
    return box
end

local function roleOptions(p, except)
    local names = {}
    for id in pairs(p.Admin.Roles) do
        if id ~= except then names[id] = id end
    end
    return names
end

local function run(p, name, args)
    local spec = p.Admin.Commands[name]
    if not spec then return feedback(p, p.T.Denied, true) end
    local quoted = {}
    for _, value in ipairs(args) do
        if value:find("%c") then return feedback(p, p.T.Invalid, true) end
        if spec.args[1] == "arguments" then
            -- Preserve subcommands and quoted names for the regular command parser.
            quoted[1] = value
        else
            if value == "" or value:find('"', 1, true) then return feedback(p, p.T.Invalid, true) end
            quoted[#quoted + 1] = '"' .. value .. '"'
        end
    end
    local raw = table.concat(quoted, " ")
    if #raw > BW.Config.Commands.MaxBytes then return feedback(p, p.T.Invalid, true) end
    local function execute()
        if IsValid(p) then p.Admin:Send(nil, "run", { name, raw }) end
    end
    if spec.audit or name == "setrole" or name == "removerole" or name == "temprole" then
        local prompt = string.Interpolate(p.T.Prompt, { command = BW.Config.Commands.ChatPrefix .. name, args = raw })
        Derma_Query(prompt, p.T.Title, p.T.Confirm, execute, p.T.Cancel)
    else execute() end
end

local tick = icons.tick
local function columnValue(p, ply, key)
    if not key then return "" end
    local provider = BW.Config.Admin.PlayerColumns[key]
    if provider then return tostring(provider(ply) or "") end
    if key == "health" then return tostring(ply:Health()) end
    if key == "armor" then return tostring(ply:Armor()) end
    if key == "life" then return ply:Alive() and p.T.Alive or p.T.Dead end
    if key == "level" and ply.GetLevel then return tostring(ply:GetLevel() or "") end
    if key == "ping" then return tostring(ply:Ping()) end
    if key == "weapon" then
        local weapon = ply:GetActiveWeapon()
        return IsValid(weapon) and weapon:GetClass() or ""
    end
    return ""
end

local function roster(p, parent, y, w, height, spec, inputs)
    local s, t, f, c = p.Scale, p.T, p.Fonts, p.C
    local extra = spec.column and t.Columns[spec.column]
    local max, selected, order, descending = spec.multi or 1, {}, "name", false
    local target, dest = spec.args[1], spec.args[2] == "other"
    local mode, destination, sourceButton, destButton = 1, nil, nil, nil
    local offline = target == "account" or target == "steam"
    local everyone = false
    local search = field(p, parent, 0, y, w - (spec.multi and 332 or 208), t.PlayerSearch)
    local canvas, list = scroll(p, parent, 0, y + 80, w, height - 80)
    local function getValue(i)
        if i == 2 then return destination or "" end
        if everyone then return "*" end
        if spec.defaultSelf and not next(selected) then return "^" end
        local ids = {}
        for id in SortedPairs(selected) do ids[#ids + 1] = id end
        return table.concat(ids, ",")
    end
    local function reset()
        everyone = false
        selected, destination, mode = {}, nil, 1
        if offline then inputs[1]:SetText("") end
        if dest and sourceButton and destButton then
            sourceButton.Rename(t.Target)
            destButton.Rename(t.Destination)
        end
    end
    local function pick(id)
        everyone = false
        if mode == 2 then
            if selected[id] then return end
            destination = id
        elseif selected[id] then selected[id] = nil
        else
            if max == 1 then selected = {}
            elseif table.Count(selected) >= max then
                return feedback(p, string.Interpolate(t.Limit, { max = max }), true)
            end
            selected[id] = true
            if id == destination then destination = nil end
            if dest then mode = 2 end
        end
        if dest and sourceButton and destButton then
            sourceButton.Rename(t.Target .. " " .. getValue(1))
            destButton.Rename(t.Destination .. " " .. getValue(2))
        end
        if offline then inputs[1]:SetText("") end
    end
    local function createLine(item, index, widths)
        local b = ui.Button(canvas)
        place(b, s, 0, (index - 1) * 36, w - 10, 34)
        b:SetTooltip(string.Interpolate(t.PlayerDetails, item))
        local values = {}
        for i, key in ipairs(widths.keys) do
            values[i] = ui.Fit(item[key], f.Detail, (widths[i] - (i == 1 and 32 or 12)) * s)
        end
        b.Paint = function(btn, width, tall)
            if not IsValid(item.ply) then return true end
            local chosen = everyone or selected[item.id] or destination == item.id
            rect(chosen and c.Selected or btn:IsHovered() and c.Hover or c.Row, 0, 0, width, tall)
            if chosen then ui.Icon(tick, 6 * s, tall / 2, 14 * s) end
            local x = 0
            for i, value in ipairs(values) do
                local ink = i == 1 and BW.Config.Palette.White or i == 3 and c.Accent or c.Muted
                caption(value, f.Detail, (x + (i == 1 and 25 or 6)) * s, tall / 2, ink)
                x = x + widths[i]
            end
            return true
        end
        b.DoClick = function()
            if IsValid(item.ply) then pick(item.id) end
        end
    end
    local detailWidth = extra and math.min(100, w * 0.16) or 0
    local widths = { w - 302 - detailWidth, 178, 114, detailWidth, keys = { "name", "steam", "role" } }
    if extra then widths.keys[4] = "info" end
    local function populate()
        canvas:Clear()
        list:GetVBar():SetScroll(0)
        local filter, rows = BW.FoldSearch(search:GetText()), {}
        for _, ply in player.Iterator() do
            local id = "#" .. ply:UserID()
            if target == "steam" then id = ply:IsBot() and "" or ply:SteamID64() or "" end
            local name, role, steam, steam64 = ply:Nick(), BW.RoleID(ply), ply:SteamID(), ply:SteamID64() or ""
            local key = name .. " " .. role .. " " .. steam .. " " .. steam64 .. " " .. id
            if not BW.IsHidden(ply) and id and id ~= "" and BW.FoldSearch(key):find(filter, 1, true) then
                rows[#rows + 1] = { id = id, ply = ply, name = name, role = role, steam = steam,
                    steam64 = steam64, info = columnValue(p, ply, spec.column) }
            end
        end
        table.sort(rows, function(a, b)
            local left, right = a[order], b[order]
            if left == right then return a.id < b.id end
            if order == "info" and tonumber(left) and tonumber(right) then left, right = tonumber(left), tonumber(right) end
            if descending then return left > right end
            return left < right
        end)
        for i, item in ipairs(rows) do createLine(item, i, widths) end
        if #rows == 0 then label(p, canvas, 0, 0, w - 18, t.Empty) end
    end
    search.OnValueChange = populate
    if spec.multi then
        button(p, parent, w - 324, y, 116, t.Everyone, function()
            local active = everyone
            reset()
            everyone = not active
        end, "selected")
    end
    button(p, parent, w - 200, y, 100, t.Refresh, populate)
    button(p, parent, w - 94, y, 94, t.Clear, reset)
    local x = 0
    for i, key in ipairs(widths.keys) do
        local title = key == "info" and extra or t.Columns[key]
        local header = button(p, parent, x, y + 40, widths[i] - 2, title, function()
            descending = order == key and not descending
            order = key
            populate()
        end)
        header.Paint = function(btn, width, tall)
            rect(btn:IsHovered() and c.Hover or c.Toolbar, 0, 0, width, tall)
            caption(title, f.Detail, (i == 1 and 25 or 6) * s, tall / 2, order == key and c.Accent or c.Muted)
            if order == key then
                ui.Icon(descending and icons.bullet_arrow_down or icons.bullet_arrow_up, width - 18 * s, tall / 2, 14 * s)
                rect(c.Accent, 0, tall - 1, width, 1)
            end
            return true
        end
        x = x + widths[i]
    end
    populate()
    local bottom = y + height + 4
    local status = ui.Panel(parent, s, 0, bottom, w, 34)
    local last, display
    status.Paint = function(_, _, tall)
        local count = table.Count(selected)
        if last ~= count then
            display = count == 0 and spec.defaultSelf and t.DefaultSelf
                or string.Interpolate(t.Selection, { count = count, max = max })
            last = count
        end
        caption(everyone and t.AllSelected or display, f.Small, 0, tall / 2, everyone and c.Gold or c.Muted)
    end
    if dest then
        sourceButton = button(p, parent, w - 270, bottom, 125, t.Target, function() mode = 1 end)
        destButton = button(p, parent, w - 138, bottom, 138, t.Destination, function() mode = 2 end)
        inputs[2] = function() return getValue(2) end
    end
    if offline then
        local box = field(p, parent, w - 242, bottom, 242, t.Offline, "", 17)
        box.OnValueChange = function(_, value) if value ~= "" then selected, everyone = {}, false end end
        inputs[1] = box
        inputs.offline = function()
            local value = string.Trim(box:GetText())
            return value ~= "" and value or getValue(1)
        end
    else
        inputs[1] = function() return getValue(1) end
    end
    return bottom + 42
end

local targets = { self = true, target = true, any = true, account = true, steam = true }
local function commandForm(p, parent, w, h, name)
    parent:Clear()
    local t, spec = p.T, p.Admin.Commands[name]
    if not spec then return end
    local canvas = scroll(p, parent, 0, 0, w, h)
    w = w - 12
    heading(p, canvas, 0, 0, w, spec.label, icons.application_osx_terminal)
    label(p, canvas, 0, 38, w, BW.Config.Commands.ChatPrefix .. name, p.C.Accent, p.Fonts.Body)
    local inputs, y, first = {}, 78, 1
    if targets[spec.args[1]] then
        first = spec.args[2] == "other" and 3 or 2
        local height = math.Clamp(h - 174 - (#spec.args - first + 1) * 72, 158, 380)
        y = roster(p, canvas, y, w, height, spec, inputs)
    end
    for i = first, #spec.args do
        local kind = spec.args[i]
        label(p, canvas, 0, y, w, kind == "duration" and t.Timed or t.Args[kind])
        local box
        if kind == "poll" then
            local question = field(p, canvas, 0, y + 32, w, t.Args.poll, "", 140)
            y = y + 72
            local counter = ui.Panel(canvas, p.Scale, 0, y, w, 32)
            local options = field(p, canvas, 0, y + 32, w, t.Votes.OptionHint, "", 240)
            local limit, title, tint = BW.VoteOptionLimit()
            box = function()
                local prompt, choices = string.Trim(question:GetText()), string.Trim(options:GetText())
                local raw = choices == "" and prompt or prompt .. " | " .. choices
                -- Count the full command, including options pasted into the question field.
                local _, count = raw:gsub("|", "")
                title = string.Interpolate(t.Votes.Options, { count = count, max = limit })
                tint = (count == 1 or count > limit) and p.C.Red or p.C.Muted
                if count > limit then return nil, t.VoteLimit end
                if count == 1 then return nil, t.VoteInvalid end
                return raw
            end
            question.OnValueChange, options.OnValueChange = box, box
            box()
            counter.Paint = function(_, _, height) caption(title, p.Fonts.Small, 0, height / 2, tint) end
        elseif kind == "view" then
            local value = "chase"
            choose(p, canvas, 0, y + 32, w, t.Chase, { chase = t.Chase, eyes = t.Eyes }, function(key) value = key end)
            box = function() return value end
        elseif kind == "role" or kind == "weapon" then
            local choices = {}
            if kind == "role" then choices = roleOptions(p)
            else for _, class in ipairs(BW.Config.Admin.Weapons) do choices[class] = class end end
            local value = ""
            choose(p, canvas, 0, y + 32, w, t.Select, choices, function(key) value = key end)
            box = function() return value end
        elseif kind == "duration" then
            local permanent = name == "ban" or name == "banid" or name == "setrole"
            local hint = permanent and t.Permanent or spec.optionalDuration and t.NoExpiry or t.Duration
            if name == "history" then hint = t.HistoryRange end
            if spec.defaultTime then hint = string.Interpolate(t.Votes.DefaultBan, { seconds = spec.defaultTime:match("%d+") }) end
            box = field(p, canvas, 0, y + 32, w, hint, "", 80)
        else
            local hint = kind == "reason" and spec.optionalReason and t.Votes.OptionalReason or t.Args[kind]
            box = field(p, canvas, 0, y + 32, w, hint, "", kind == "arguments" and BW.Config.Commands.MaxBytes or 300)
        end
        inputs[i], y = box, y + 72
    end
    button(p, canvas, 0, y + 12, w, t.Run, function()
        local args = {}
        for i, box in ipairs(inputs) do
            if i == 1 and inputs.offline then args[i] = inputs.offline()
            elseif type(box) == "function" then
                local value, problem = box()
                if problem then return feedback(p, problem, true) end
                args[i] = value
            else args[i] = string.Trim(box:GetText()) end
            if i == spec.duration and spec.optionalDuration then
                if args[i] == "" then
                    if i < #spec.args then args[i] = spec.defaultTime or "0" else args[i] = nil end
                elseif not args[i]:match("^%d") then return feedback(p, t.InvalidTime, true) end
            end
            if spec.args[i] == "reason" and spec.optionalReason and args[i] == "" then args[i] = nil end
        end
        run(p, name, args)
    end, "primary")
end

local function commands(p)
    local body, w, h = clear(p), p.W, p.H
    local width = math.Clamp(math.floor(w * 0.23), 164, 242)
    heading(p, body, 0, 0, width - 10, p.T.CommandList, icons.application_osx_terminal)
    local search = field(p, body, 0, 46, width - 10, p.T.Search)
    local canvas, list = scroll(p, body, 0, 88, width, h - 88)
    local form = ui.Panel(body, p.Scale, width + 14, 0, w - width - 14, h)
    local function populate()
        canvas:Clear()
        list:GetVBar():SetScroll(0)
        local query, y, first, selected = BW.FoldSearch(search:GetText()), 0, nil, nil
        local function select(btn, name)
            if selected then selected.Style = "quiet" end
            selected, btn.Style = btn, "selected"
            commandForm(p, form, w - width - 14, h, name)
        end
        for name, spec in SortedPairs(p.Admin.Commands) do
            if BW.FoldSearch(name .. " " .. spec.label):find(query, 1, true) then
                local b = button(p, canvas, 0, y, width - 10, BW.Config.Commands.ChatPrefix .. name,
                    function(btn) select(btn, name) end, "quiet")
                ---@param btn BWAdminButton # Command row using the action builder.
                b.Paint = function(btn, wide, tall)
                    local c, active = p.C, selected == btn
                    rect(active and c.Selected or btn:IsHovered() and c.Hover or c.Toolbar, 0, 0, wide, tall)
                    if active then rect(c.Accent, 0, 0, 3 * p.Scale, tall) end
                    caption(btn.Title, p.Fonts.ButtonSmall, 10 * p.Scale, tall / 2, active and c.Accent or BW.Config.Palette.White)
                    return true
                end
                b:SetTooltip(spec.hint)
                if not first then select(b, name) first = b end
                y = y + 38
            end
        end
        if not first then form:Clear() end
    end
    search.OnValueChange = populate
    populate()
end

local function tree(p, body, w, selected, select)
    local t, c, s, roles = p.T, p.C, p.Scale, p.Admin.Roles
    heading(p, body, 0, 0, w, t.Tree, icons.group_key)
    local edit = p.Admin.Access["roles.edit"]
    if edit then
        button(p, body, 0, p.H - 34, w - 6, t.Create, function()
            p.ParentRole = selected ~= "" and selected or "user"
            p.RoleTab = "profile"
            select("")
        end, "selected")
    end
    local canvas, list = scroll(p, body, 0, 48, w, p.H - (edit and 96 or 48))
    local children = {}
    for id, role in SortedPairs(roles) do
        if role.Inherits then
            local parent = role.Inherits
            children[parent] = children[parent] or {}
            table.insert(children[parent], id)
        end
    end
    local y = 0
    local render, redraw
    render = function(id, depth)
        local nested, active = children[id], id == selected
        local x = math.min(depth * 13, w * 0.35)
        local b = ui.Button(canvas)
        place(b, s, 0, y, w - 10, 40)
        local title = ui.Fit(id, p.Fonts.ButtonSmall, (w - x - 68) * s)
        if title ~= id then b:SetTooltip(id) end
        b.Paint = function(btn, width, height)
            rect(active and c.Selected or btn:IsHovered() and c.Hover or c.Toolbar, 0, 0, width, height)
            if active then rect(c.Accent, 0, 0, 3 * s, height) end
            if depth > 0 then
                rect(c.Border, (x + 1) * s, 0, 1, height / 2)
                rect(c.Border, (x + 1) * s, height / 2, 6 * s, 1)
            end
            ui.Icon(roles[id].Badge or icons.user, (x + 26) * s, height / 2, 16 * s)
            caption(title, p.Fonts.ButtonSmall, (x + 50) * s, height / 2, active and c.Accent or BW.Config.Palette.White)
            return true
        end
        b.DoClick = function() if not p.Request and not active then select(id) end end
        if nested then
            local expander = ui.Button(b)
            place(expander, s, x + 5, 0, 21, 40)
            expander.Paint = function(_, _, height)
                ui.Icon(p.Collapsed[id] and icons.bullet_arrow_right or icons.bullet_arrow_down, 2 * s, height / 2, 16 * s)
                return true
            end
            expander.DoClick = function()
                p.Collapsed[id] = not p.Collapsed[id]
                redraw()
            end
        end
        y = y + 42
        if nested and not p.Collapsed[id] then
            for _, child in ipairs(nested) do render(child, depth + 1) end
        end
    end
    redraw = function()
        canvas:Clear()
        y = 0
        render("user", 0)
    end
    redraw()
    list:InvalidateLayout(true)
    list:GetVBar():SetScroll(p.TreeOffset or 0)
    p.TreeList = list
end

local function colorField(p, view, x, w, values)
    local s, t, c, palette = p.Scale, p.T, p.C, BW.Config.Palette
    local shade, title
    local function refresh()
        local role = p.Admin.Roles[values.parent]
        local color = values.color
        if color == "" then color = role and role.PrefixColor or palette.White end
        if type(color) == "table" then shade = color
        elseif color:match("^#%x%x%x%x%x%x$") then
            shade = Color(tonumber(color:sub(2, 3), 16) or 255, tonumber(color:sub(4, 5), 16) or 255,
                tonumber(color:sub(6), 16) or 255)
        else shade = palette[color] or c[color] or palette.White end
        title = values.color ~= "" and values.color or t.Default
    end
    local function open()
        dismiss(p)
        local overlay = ui.Button(p)
        p.Popup = overlay
        overlay:SetSize(p:GetWide(), p:GetTall())
        overlay:SetZPos(1000)
        overlay.Paint = function(_, width, height)
            rect(BW.Config.Colors.Scoreboard.Backdrop, 0, 0, width, height)
            return true
        end
        overlay.DoClick = function() dismiss(p) end
        local height = math.min(390, p:GetTall() / s - 24)
        local box = ui.Panel(overlay, s, (p.W + 28 - 430) / 2, (p:GetTall() / s - height) / 2, 430, height)
        box.Paint = function(_, wide, tall)
            rect(c.Border, 0, 0, wide, tall)
            rect(c.Background, 1, 1, wide - 2, tall - 2)
        end
        heading(p, box, 16, 8, 398, t.Fields.color, icons.palette)
        local mixer = vgui.Create("DColorMixer", box)
        mixer:SetPalette(false)
        mixer:SetAlphaBar(false)
        mixer:SetWangs(true)
        place(mixer, s, 16, 56, 398, height - 160)
        mixer:SetColor(Color(shade.r, shade.g, shade.b))
        local preview, hex = ui.Panel(box, s, 16, height - 96, 398, 38), nil
        local prefix = ui.Fit(values.prefix ~= "" and values.prefix or t.Fields.prefix, p.Fonts.Body, 262 * s)
        local function changed(_, color)
            hex = string.format("#%02X%02X%02X", math.Round(color.r), math.Round(color.g), math.Round(color.b))
        end
        mixer.ValueChanged = changed
        changed(mixer, mixer:GetColor())
        preview.Paint = function(_, wide, tall)
            rect(c.Field, 0, 0, wide, tall)
            caption(prefix, p.Fonts.Body, 12 * s, tall / 2, mixer:GetColor())
            caption(hex, p.Fonts.Small, wide - 12 * s, tall / 2, palette.White, TEXT_ALIGN_RIGHT)
        end
        local function finish(value)
            if value then values.color = value end
            refresh()
            dismiss(p)
        end
        button(p, box, 16, height - 48, 122, t.Default, function() finish("") end)
        button(p, box, 154, height - 48, 120, t.Cancel, function() finish() end, "quiet")
        button(p, box, 282, height - 48, 132, t.Apply, function() finish(hex) end, "primary")
    end
    refresh()
    local swatch = button(p, view, x, 6, w, title, open)
    swatch.Paint = function(btn, width, height)
        rect(btn:IsHovered() and c.Accent or c.Border, 0, 0, width, height)
        rect(c.Field, 1, 1, width - 2, height - 2)
        rect(shade, 8 * s, 7 * s, 22 * s, 20 * s)
        caption(title, p.Fonts.Small, 40 * s, height / 2, palette.White)
        ui.Icon(icons.palette, width - 26 * s, height / 2, 16 * s)
        return true
    end
    return refresh
end

local function roleProfile(p, parent, w, h, data, values)
    local t, c = p.T, p.C
    local canvas = scroll(p, parent, 0, 0, w, h)
    w = w - 12
    local y = 0
    local function section(title, icon)
        heading(p, canvas, 0, y, w, title, icon)
        y = y + 44
    end
    local refreshColor
    local function setting(key, choices)
        local view = row(p, canvas, y, w, 46)
        local x = math.floor(w * 0.48)
        label(p, view, 12, 6, x - 22, t.Fields[key], BW.Config.Palette.White)
        if key == "parent" and data.id == "user" then
            label(p, view, x + 8, 6, w - x - 16, t.NoParent, c.Gold)
        elseif key == "color" then
            refreshColor = colorField(p, view, x, w - x - 8, values)
        elseif choices then
            choose(p, view, x, 6, w - x - 8, choices[values[key]] or t.Default, choices,
                function(v)
                    values[key] = v
                    if key == "parent" then refreshColor() end
                end)
        else
            local box = field(p, view, x, 6, w - x - 8, t.Default, values[key], 384)
            box.OnValueChange = function(_, value) values[key] = string.Trim(value) end
            if key == "Exp" or key == "immunity" and data.id == "user" then box:SetEditable(false) end
        end
        y = y + 49
    end
    local parents = {}
    for id in pairs(p.Admin.Roles) do
        local ancestor = id
        while ancestor and ancestor ~= data.id do ancestor = p.Admin.Roles[ancestor].Inherits end
        if not ancestor then parents[id] = id end
    end
    section(t.Inheritance, icons.group_key)
    setting("parent", parents)
    setting("immunity")
    local native = data.id == "admin" or data.id == "superadmin"
    label(p, canvas, 0, y, w, native and t.UnsafeGroup or t.Blank, native and c.Gold or c.Muted)
    y = y + 40
    section(t.Appearance, icons.palette)
    setting("prefix")
    setting("color")
    setting("icon")
    y = y + 12
    section(t.Income, icons.money)
    setting("Money")
    setting("Karma")
    setting("Exp")
    y = y + 12
    section(t.Loadout, icons.shield)
    local toggle = { [""] = t.Default, ["1"] = t.On, ["0"] = t.Off }
    setting("weapons")
    setting("dropMoney", toggle)
    setting("dropWeapons", toggle)
    setting("percent")
    y = y + 12
    section(t.Sandbox, icons.wrench)
    setting("Tabs")
    setting("Tools")
    label(p, canvas, 0, y, w, t.RoleHelp)
end

local function permissionEditor(p, parent, w, h, data)
    local t, c, flags = p.T, p.C, data.overrides
    local search = field(p, parent, 0, 0, w - 10, t.SearchPermissions)
    local canvas, list = scroll(p, parent, 0, 42, w, h - 42)
    w = w - 12
    local function populate()
        canvas:Clear()
        list:GetVBar():SetScroll(0)
        local query, y = BW.FoldSearch(search:GetText()), 0
        label(p, canvas, 0, y, w, t.AccessHelp)
        y = y + 36
        for _, group in ipairs({ "core", "cmd", "logs" }) do
            local first = true
            for key, info in SortedPairs(data.permissions) do
                local prefix = key:match("^([^.]+)%.")
                if prefix ~= "cmd" and prefix ~= "logs" then prefix = "core" end
                if prefix == group and BW.FoldSearch(key .. " " .. info.label):find(query, 1, true) then
                    if first then
                        heading(p, canvas, 0, y, w, group == "cmd" and t.Commands or group == "logs" and t.Logs or t.System,
                            group == "cmd" and icons.application_osx_terminal or group == "logs" and icons.book_open or icons.key)
                        y, first = y + 42, false
                    end
                    local view = row(p, canvas, y, w, 56)
                    local saved = ui.Panel(view, p.Scale, 8, 0, 18, 56)
                    saved:SetTooltip(string.Interpolate(t.PermissionStatus, { status = info.granted and t.Granted or t.Blocked }))
                    saved.Paint = function(_, _, height) ui.Icon(info.granted and icons.tick or icons.cross, 0, height / 2, 16 * p.Scale) end
                    label(p, view, 34, 1, w - 298, info.label, BW.Config.Palette.White)
                    label(p, view, 34, 23, w - 298, key, c.Muted, p.Fonts.Detail)
                    local choices = {}
                    local function update()
                        for i, btn in ipairs(choices) do
                            local active = flags[key] == nil and 1 or flags[key] and 2 or 3
                            btn.Style = active == i and (i == 3 and "danger" or i == 2 and "selected" or "default") or "quiet"
                        end
                    end
                    for i, title in ipairs({ t.Default, t.Grant, t.Deny }) do
                        choices[i] = button(p, view, w - 254 + (i - 1) * 82, 11, 80, title, function()
                            if i == 1 then flags[key] = nil else flags[key] = i == 2 end
                            update()
                        end)
                    end
                    update()
                    y = y + 60
                end
            end
        end
    end
    search.OnValueChange = populate
    populate()
end

local function members(p, parent, w, h, id)
    local t, c = p.T, p.C
    local canvas = scroll(p, parent, 0, 0, w, h)
    w = w - 12
    heading(p, canvas, 0, 0, w, t.NewMember, icons.group)
    local playerBox = playerField(p, canvas, 0, 48, w)
    local duration = field(p, canvas, 0, 90, w - 228, t.Timed, "", 80)
    duration:SetTooltip(t.Duration)
    local function assign()
        local time = string.Trim(duration:GetText())
        local target = string.Trim(playerBox:GetText())
        if time == "" or time == "0" then run(p, "setrole", { target, id })
        else run(p, "temprole", { target, id, time }) end
    end
    button(p, canvas, w - 220, 90, 106, t.Assign, assign, "primary")
    button(p, canvas, w - 106, 90, 106, t.Revoke, function() run(p, "removerole", { playerBox:GetText() }) end, "danger")
    label(p, canvas, 0, 128, w, t.MembersHint)
    heading(p, canvas, 0, 174, w - 126, string.Interpolate(t.CurrentRole, { role = id }), icons.user)
    button(p, canvas, w - 118, 174, 118, t.Refresh, function()
        parent:Clear()
        members(p, parent, w + 12, h, id)
    end)
    local y = 222
    for _, ply in player.Iterator() do
        if not BW.IsHidden(ply) and BW.RoleID(ply) == id then
            local view = row(p, canvas, y, w, 46)
            label(p, view, 12, 6, w - 316, ply:Nick(), BW.Config.Palette.White)
            label(p, view, w - 296, 6, 178, ply:SteamID(), c.Muted, p.Fonts.Detail)
            if id ~= "user" then
                button(p, view, w - 108, 6, 100, t.Revoke, function()
                    if IsValid(ply) then run(p, "removerole", { "#" .. ply:UserID() }) end
                end, "danger")
            end
            y = y + 49
        end
    end
    if y == 222 then label(p, canvas, 0, y, w, t.NoMembers) end
end

local function editor(p, data)
    local body, t = clear(p), p.T
    local edit, assign = p.Admin.Access["roles.edit"], p.Admin.Access["roles.assign"]
    local id = data and data.id or "user"
    local left = math.Clamp(math.floor(p.W * 0.26), 202, 294)
    local w, x = p.W - left - 18, left + 18
    local function select(key)
        p.TreeOffset = IsValid(p.TreeList) and p.TreeList:GetVBar():GetScroll() or 0
        if edit then p.Admin:Send(p, "role", { key }) else editor(p, { id = key }) end
    end
    tree(p, body, left, id, select)
    local area = ui.Panel(body, p.Scale, x, 0, w, p.H)
    local values, idBox = {}, nil
    if edit then
        for key in pairs(t.Fields) do values[key] = tostring(data.fields[key] or "") end
        if id == "" then values.parent = p.ParentRole or "user" end
    end
    if id == "" then
        idBox = field(p, area, 0, 0, w - 164, t.RoleID, "", 24)
        idBox:SetTooltip(t.NewRoleHint)
    else
        local role = p.Admin.Roles[id]
        heading(p, area, 0, 0, w - 162, string.Interpolate(t.RoleTitle, { id = id }), role and role.Badge or icons.shield)
    end
    if edit then
        button(p, area, w - 150, 0, 150, t.Save, function()
            local args = { idBox and string.Trim(idBox:GetText()) or id }
            if idBox and p.Admin.Roles[args[1]] then return feedback(p, t.InvalidRole, true) end
            local list = {}
            for key, grant in pairs(data.overrides) do list[#list + 1] = (grant and "+" or "-") .. key end
            values.permissions = table.concat(list, " ")
            for key in SortedPairs(t.Fields) do args[#args + 1] = values[key] end
            p.Admin:Send(p, "save", args)
        end, "primary")
    end
    local tabs = {}
    if edit then
        tabs[#tabs + 1] = { key = "profile", title = t.Profile, build = function(parent, height)
            roleProfile(p, parent, w, height, data, values)
        end }
        tabs[#tabs + 1] = { key = "permissions", title = t.Fields.permissions, build = function(parent, height)
            permissionEditor(p, parent, w, height, data)
        end }
    end
    if assign and id ~= "" then
        tabs[#tabs + 1] = { key = "members", title = t.Members, build = function(parent, height)
            members(p, parent, w, height, id)
        end }
    end
    local current = tabs[1].key
    for _, tab in ipairs(tabs) do if tab.key == p.RoleTab then current = tab.key end end
    local function activate(key)
        p.RoleTab = key
        for _, tab in ipairs(tabs) do
            local active = tab.key == key
            tab.btn.Style = active and "selected" or "quiet"
            if active and not tab.content then
                tab.content = ui.Panel(area, p.Scale, 0, 96, w, p.H - 96)
                tab.build(tab.content, p.H - 96)
            end
            if tab.content then tab.content:SetVisible(active) end
        end
    end
    local width = (w + 4) / #tabs
    for i, tab in ipairs(tabs) do
        tab.btn = button(p, area, (i - 1) * width, 49, width - 4, tab.title, function() activate(tab.key) end)
    end
    activate(current)
end

local function settings(p, data)
    local body, w, t = clear(p), p.W, p.T
    heading(p, body, 0, 0, w * 0.36, t.ServerOptions, icons.server_edit)
    local search = field(p, body, w * 0.36 + 12, 0, w * 0.64 - 148, t.Search, p.Query)
    button(p, body, w - 128, 0, 128, t.Refresh, function() p.Admin:Send(p, "settings") end)
    local canvas, list = scroll(p, body, 0, 46, w, p.H - 46)
    w = w - 12
    local function populate()
        p.Query = search:GetText()
        canvas:Clear()
        local y = 0
        for _, group in ipairs({ "BaseWars", "GMod" }) do
            heading(p, canvas, 0, y, w, group == "GMod" and t.Native or t.Mode, group == "GMod" and icons.cog or icons.shield)
            y = y + 46
            for key, spec in SortedPairs(data) do
                if spec.group == group and BW.FoldSearch(spec.label .. key):find(BW.FoldSearch(p.Query), 1, true) then
                    local view = row(p, canvas, y, w, 52)
                    label(p, view, 12, 0, w - 374, spec.label, BW.Config.Palette.White, p.Fonts.ButtonSmall)
                    label(p, view, 12, 22, w - 374, key .. "   ·   " .. string.Interpolate(t.Range, spec),
                        spec.custom and p.C.Gold or p.C.Muted, p.Fonts.Detail)
                    local function change(n)
                        p.Offset = list:GetVBar():GetScroll()
                        p.Admin:Send(p, "change", { key, n })
                    end
                    if spec.min == 0 and spec.max == 1 then
                        button(p, view, w - 230, 9, 112, spec.value == 1 and t.On or t.Off,
                            function() change(1 - spec.value) end, spec.value == 1 and "selected" or nil)
                    else
                        local box = field(p, view, w - 356, 9, 118, key, spec.value, 12)
                        button(p, view, w - 230, 9, 112, t.Apply, function()
                            if box:GetText() ~= "" then change(box:GetText()) end
                        end)
                    end
                    button(p, view, w - 110, 9, 102, t.Reset, function() change("") end)
                    y = y + 56
                end
            end
        end
        list:InvalidateLayout(true)
        list:GetVBar():SetScroll(p.Offset or 0)
        p.Offset = nil
    end
    search.OnValueChange = populate
    populate()
end

local function reportDetails(p, parent, w, h, item)
    parent:Clear()
    local t, c, allowed = p.T.Reports, p.C, p.Admin.Commands
    if not item then return label(p, parent, 12, 0, w - 24, t.Empty) end
    if p.ReportID ~= item.id then p.ReportDraft = nil end
    p.ReportID = item.id
    local function submit(action, value)
        if not IsValid(p) or p.Request or p.Section ~= "admin.reports" or p.ReportID ~= item.id then return end
        p.Admin:Send(p, "reports", { tostring(item.id), action, value or "" })
    end
    local canvas = scroll(p, parent, 0, 0, w, h)
    w = w - 12
    local stamp = string.Interpolate(t.Number, { id = item.id, time = os.date(t.Date, item.created) })
    heading(p, canvas, 0, 0, w - 154, stamp, icons.flag_red)
    if item.free and allowed.claim and item.target.uid ~= LocalPlayer():UserID() then
        button(p, canvas, w - 146, 0, 146, t.Claim, function() submit("claim") end, "primary")
    elseif item.mine and allowed.claim then
        button(p, canvas, w - 146, 0, 146, t.Release, function() submit("release") end, "quiet")
    end
    label(p, canvas, 0, 40, w, item.status, item.mine and c.Accent or c.Muted)
    local y = 78
    heading(p, canvas, 0, y, w, t.Reason, icons.comment)
    y = y + 40
    -- Wrap even an unbroken token without splitting a UTF-8 character.
    surface.SetFont(p.Fonts.Body)
    local line = ""
    for symbol in item.reason:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        if surface.GetTextSize(line .. symbol) > (w - 8) * p.Scale then
            label(p, canvas, 0, y, w, line, BW.Config.Palette.White, p.Fonts.Body)
            y, line = y + 24, ""
        end
        line = line .. symbol
    end
    label(p, canvas, 0, y, w, line, BW.Config.Palette.White, p.Fonts.Body)
    y = y + 42
    local canMove = item.mine and allowed["return"]
    for _, key in ipairs({ "reporter", "target" }) do
        local person = item[key]
        local title = string.Interpolate(t.Position, {
            role = key == "target" and t.Target or t.Reporter, status = person.uid and t.Online or t.Offline
        })
        local tools = {}
        local function tool(name, fn) tools[#tools + 1] = { name, fn } end
        if person.eligible then
            if canMove and allowed["goto"] then tool(t.Goto, function() submit("goto", key) end) end
            if canMove and allowed.bring then tool(t.Bring, function() submit("bring", key) end) end
            if allowed.spectate then
                tool(t.Watch, function() run(p, "spectate", { "#" .. person.uid, "eyes" }) end)
            end
        end
        if allowed.history and next(p.Admin.Logs) and (person.eligible or not person.uid and #person.key == 17) then
            tool(t.History, function()
                p.Admin.BackReport = item.id
                run(p, "history", { person.uid and "#" .. person.uid or person.key })
            end)
        end
        local box = row(p, canvas, y, w, #tools > 0 and 112 or 70)
        label(p, box, 12, 2, w - 24, title, person.uid and c.Accent or c.Muted)
        label(p, box, 12, 30, w - 24, string.Interpolate(t.Identity, person), BW.Config.Palette.White, p.Fonts.Body)
        for i, action in ipairs(tools) do
            local slot = (w - 18) / #tools
            button(p, box, 12 + (i - 1) * slot, 68, slot - 6, action[1], action[2])
        end
        y = y + (#tools > 0 and 122 or 80)
    end
    if allowed.unspectate and LocalPlayer():GetObserverMode() ~= OBS_MODE_NONE then
        button(p, canvas, 0, y, w, t.Stop, function() run(p, "unspectate", {}) end)
        y = y + 42
    end
    if not item.mine then return end
    if canMove then
        local both = allowed.bring and item.reporter.eligible and item.target.eligible
        if both then
            button(p, canvas, 0, y, w / 2 - 4, t.Both, function() submit("both") end)
        end
        if item.moved > 0 then
            local x = both and w / 2 + 4 or 0
            button(p, canvas, x, y, w - x, string.Interpolate(t.Return, { count = item.moved }),
                function() submit("return") end, "primary")
        end
        if both or item.moved > 0 then y = y + 44 end
    end
    if item.moved > 0 then return label(p, canvas, 0, y, w, t.ReturnHint, c.Accent) end
    if not allowed.resolve then return end
    label(p, canvas, 0, y, w, t.Outcome)
    local outcome = field(p, canvas, 0, y + 32, w - 144, t.Hint, p.ReportDraft, 300)
    p.Outcome = outcome
    outcome.OnValueChange = function(_, value) p.ReportDraft = value end
    button(p, canvas, w - 136, y + 32, 136, t.Resolve, function()
        local value = string.Trim(outcome:GetText())
        if value == "" or #value > 300 or value:find("%c") then return feedback(p, t.Hint, true) end
        Derma_Query(string.Interpolate(t.Confirm, item), t.Title, p.T.Confirm, function()
            submit("resolve", value)
        end, p.T.Cancel)
    end, "danger")
end

local function reports(p, data)
    local body, w, h, t, s = clear(p), p.W, p.H, p.T.Reports, p.Scale
    local left = math.Clamp(w * 0.33, 236, 360)
    heading(p, body, 0, 0, left, string.Interpolate(t.Queue, { count = #data.rows }), icons.flag_red)
    local search = field(p, body, 0, 46, left - 100, t.Search, p.ReportSearch)
    p.ReportField = search
    button(p, body, left - 94, 46, 94, p.T.Refresh, function() p.Admin:Send(p, "reports") end)
    local list = scroll(p, body, 0, 90, left, h - 90)
    local panel = ui.Panel(body, s, left + 18, 0, w - left - 18, h)
    local function select(item)
        reportDetails(p, panel, w - left - 18, h, item)
    end
    local function populate()
        list:Clear()
        local query, y = BW.FoldSearch(search:GetText()), 0
        local first, selected
        for _, item in ipairs(data.rows) do
            local pair = string.Interpolate(p.T.Parties, { actor = item.reporter.name, target = item.target.name })
            local line = string.Interpolate(t.Row, { id = item.id, player = item.reporter.name,
                target = item.target.name, status = item.status, reason = item.reason })
            if BW.FoldSearch(line):find(query, 1, true) then
                first = first or item
                if item.id == p.ReportID then selected = item end
                local b = ui.Button(list)
                place(b, s, 0, y, left - 12, 94)
                local max = (left - 38) * s
                local stamp = string.Interpolate(t.Number, { id = item.id, time = os.date(t.Date, item.created) })
                local names = ui.Fit(pair, p.Fonts.ButtonSmall, max)
                local status = ui.Fit(item.status, p.Fonts.Small, max)
                b:SetTooltip(line)
                b.Paint = function(btn, width, height)
                    local c, active = p.C, item.id == p.ReportID
                    rect(active and c.Selected or btn:IsHovered() and c.Hover or c.Row, 0, 0, width, height)
                    if active then rect(c.Accent, 0, 0, 3 * s, height) end
                    caption(stamp, p.Fonts.Detail, 12 * s, 18 * s, c.Muted)
                    caption(names, p.Fonts.ButtonSmall, 12 * s, 45 * s, BW.Config.Palette.White)
                    caption(status, p.Fonts.Small, 12 * s, 73 * s, item.mine and c.Accent or c.Muted)
                    return true
                end
                b.DoClick = function() if not p.Request then select(item) end end
                y = y + 100
            end
        end
        select(selected or first)
    end
    search.OnValueChange = function(_, value) p.ReportSearch = value populate() end
    populate()
    if data.message or data.problem then feedback(p, data.problem or data.message, data.problem ~= nil) end
end

local function readLogs(p, query, page)
    if p.Request then return end
    p.Filter = query
    p.Admin:Send(p, "logs", { query.category, query.search, query.sort, math.max(1, page), query.hours })
end

local function logs(p, data)
    local body, w, h, t = clear(p), p.W, p.H, p.T
    local applied, q = p.Filter, table.Copy(p.Filter)
    local categories = table.Copy(p.Admin.Logs)
    categories[""] = t.All
    local sorts = { newest = t.Newest, oldest = t.Oldest, category = t.Category, actor = t.Actor }
    local times = {}
    for _, hours in ipairs({ 1, 6, 24, 72, 168 }) do times[hours] = string.Interpolate(t.Hours, { hours = hours }) end
    local period = type(q.hours) == "string" and 0 or q.hours
    if period == 0 then times[0] = q.hours
    elseif not times[period] then times[period] = string.Interpolate(t.Hours, { hours = period }) end
    if p.Admin.BackReport and p.Admin.Commands.reports then
        button(p, body, 0, 0, w * 0.26 - 12, t.Reports.Back, function() p.Window:Select("admin.reports") end)
    else heading(p, body, 0, 0, w * 0.26 - 12, t.Audit, icons.book_open) end
    label(p, body, 0, 42, w * 0.4, t.FilterLabel)
    label(p, body, w * 0.4, 42, w * 0.35, t.Sort)
    label(p, body, w * 0.75, 42, w * 0.25, t.Period)
    choose(p, body, 0, 74, w * 0.4 - 6, categories[q.category] or t.All, categories, function(key) q.category = key end)
    choose(p, body, w * 0.4, 74, w * 0.35 - 6, sorts[q.sort], sorts, function(key) q.sort = key end)
    choose(p, body, w * 0.75, 74, w * 0.25, times[period], times, function(key)
        q.hours = key == 0 and applied.hours or key
    end)
    local search = field(p, body, w * 0.26, 0, w * 0.74 - 140, t.Filter, q.search, 64)
    local function requestPage(page)
        if p.Request then return end
        q.search = search:GetText()
        local changed = q.search ~= applied.search or q.category ~= applied.category
            or q.sort ~= applied.sort or q.hours ~= applied.hours
        -- Always start from the last confirmed page, including after a rejection or timeout.
        readLogs(p, q, changed and 1 or page)
    end
    local function refresh() requestPage(1) end
    search.OnEnter = refresh
    button(p, body, w - 132, 0, 132, t.Search, refresh, "primary")
    local canvas = scroll(p, body, 0, 118, w, h - 164)
    if #data.rows == 0 then label(p, canvas, 0, 0, w, t.Empty) end
    for i, record in ipairs(data.rows) do
        local category = p.Admin.Logs[record.category] or record.category
        local parties = record.target ~= "" and string.Interpolate(t.Parties, record) or record.actor
        local time = os.date("%d.%m %H:%M:%S", record.created)
        local line = string.Interpolate(t.LogRow, { time = time, category = category, parties = parties, detail = record.detail })
        local btn = ui.Button(canvas)
        place(btn, p.Scale, 0, (i - 1) * 70, w - 12, 66)
        local who = ui.Fit(parties, p.Fonts.Small, (w - 336) * p.Scale)
        local detail = ui.Fit(record.detail, p.Fonts.ButtonSmall, (w - 38) * p.Scale)
        btn:SetTooltip(line)
        btn.Paint = function(b, width, height)
            rect(b:IsHovered() and p.C.Hover or p.C.Row, 0, 0, width, height)
            caption(time, p.Fonts.Detail, 12 * p.Scale, 17 * p.Scale, p.C.Muted)
            caption(category, p.Fonts.Small, 155 * p.Scale, 17 * p.Scale, p.C.Accent)
            caption(who, p.Fonts.Small, 310 * p.Scale, 17 * p.Scale, BW.Config.Palette.White)
            caption(detail, p.Fonts.ButtonSmall, 12 * p.Scale, 46 * p.Scale, BW.Config.Palette.White)
            return true
        end
        btn.DoClick = function() SetClipboardText(line) feedback(p, t.Copied) end
    end
    label(p, body, 0, h - 34, w - 380, string.Interpolate(t.Page, data))
    if data.page > 1 then button(p, body, w - 368, h - 34, 118, t.Prev, function() requestPage(data.page - 1) end) end
    button(p, body, w - 244, h - 34, 118, t.Refresh, function() requestPage(data.page) end)
    if data.more then button(p, body, w - 120, h - 34, 120, t.Next, function() requestPage(data.page + 1) end) end
end

--- Builds a single role-filtered F4 section. Client only. Returns nothing.
---@param window BWMenu # Parent menu supplying fonts and layout scale.
---@param id string # Active section ID.
---@param admin table # Private client controller providing permissions and request transport.
function PANEL:Activate(window, id, admin)
    self.Window = window
    self.Scale, self.Fonts, self.Admin = window.Scale, window.Fonts, admin
    self.W, self.H = self:GetWide() / self.Scale - 28, self:GetTall() / self.Scale - 58
    self.C, self.T = BW.Config.Colors.Menu, BW.Config.Text.Admin
    self.Request, self.Query, self.Offset, self.Section = nil, nil, nil, id
    self.Collapsed, self.RoleTab, self.TreeOffset = {}, nil, nil
    self.ReportsDirty = nil
    if id ~= "admin.logs" then admin.BackReport = nil end
    clear(self)
    if id == "admin.commands" then commands(self)
    elseif id == "admin.reports" then admin:Send(self, "reports")
    elseif id == "admin.settings" then admin:Send(self, "settings")
    elseif id == "admin.roles" then
        if admin.Access["roles.edit"] then admin:Send(self, "role", { "user" })
        else editor(self) end
    elseif id == "admin.logs" then
        readLogs(self, admin.InitialFilter or { category = "", search = "", sort = "newest", hours = 168 }, 1)
    end
end

--- Applies only the most recent request on the active page. Client only. Returns nothing.
---@param action string # Server-validated response operation.
---@param data table # Authorized page content or localized error message.
function PANEL:Result(action, data)
    self.Request, self.Message = nil, nil
    if action == "error" then return feedback(self, data.message, true) end
    if action == "role" or action == "save" then editor(self, data)
    elseif action == "reports" then reports(self, data)
    elseif action == "logs" then logs(self, data)
    else settings(self, data) end
    if action == "save" or action == "change" then feedback(self, self.T.Saved) end
end

function PANEL:Think()
    if self.ReportsDirty and self.Section == "admin.reports" and not self.Request
        and not (IsValid(self.Outcome) and self.Outcome:HasFocus())
        and not (IsValid(self.ReportField) and self.ReportField:HasFocus()) then
        self.ReportsDirty = nil
        self.Admin:Send(self, "reports")
    end
    if self.Request and RealTime() > self.Deadline then
        self.Request = nil
        feedback(self, self.T.Timeout, true)
    end
end

--- Dismisses an open dropdown or color picker before closing F4. Client only.
---@return boolean handled # False when Escape should close the menu instead.
function PANEL:OnMenuBack()
    if not IsValid(self.Popup) then return false end
    dismiss(self)
    return true
end

function PANEL:Paint(_, h)
    if self.Message then
        caption(self.Message, self.Fonts.Small, 14 * self.Scale, h - 20 * self.Scale, self.Error and self.C.Red or self.C.Accent)
    end
end

vgui.Register("BWAdminPage", PANEL, "EditablePanel")
