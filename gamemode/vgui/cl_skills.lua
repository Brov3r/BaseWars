---@class BWSkillsPage : EditablePanel # F4 skill tree and details for one private player snapshot.
---@field Tree BWSkillTree # Active skill catalog shared with the server.
---@field State table # Last branch and node chosen across menu openings.
---@field Ranks integer[] # Learned ranks in network order.
---@field MovementBase table<string, number> # Server speeds and jump power in units per second, plus the crouch multiplier, available after the first snapshot.
---@field Send fun(self: BWSkillsPage, index: integer) # Requests a snapshot, one purchase or a confirmed reset.
---@field Token? integer # Latest view issued by the server, absent until the first response.
---@field Pending? integer # Outstanding request ID, nil when controls are available.
---@field Deadline number # Real time in seconds after which the snapshot must be requested again.
---@field Ready boolean # True after an authoritative snapshot arrives.
---@field ShowSummary boolean # True while the build breakdown replaces the tree.
---@field Free boolean # One free full reset remains from a balance revision.
---@field Slots integer[] # Equipped branch modes, zero off, one active, two mastered.
---@field Times string[] # Countdown labels indexed by whole seconds.
---@field ActiveTimes string[] # Temporary effect labels indexed by whole seconds.
---@field Level integer # Last observed player level, zero until synchronized.
---@field Spent integer # Points currently committed to all branches.
---@field Scale number # Layout multiplier from the F4 window.
---@field Fonts table # Scaled menu fonts for this window.
---@field Width number # Current page width in design units.
---@field Height number # Current page height in design units.
---@field Body? BWMenuSurface # Content replaced on selection or rank changes.
---@field Dialog? BWMenuSurface # Modal reset confirmation, absent during normal navigation.
---@field Message? string # Current feedback or nil before the first request.
---@field Success? boolean # Last server response status for feedback tinting.
local PANEL = {}
local ui = BW.MenuUI
local rect, caption, place = ui.Rect, ui.Caption, ui.Place
local fmt = string.Interpolate
local icons = {}
local function icon(name)
    if not icons[name] then icons[name] = Material("icon16/" .. name .. ".png", "smooth") end
    return icons[name]
end
local resetIcon, lockedIcon, doneIcon = icon("arrow_undo"), icon("lock"), icon("accept")
local levelIcon = icon("star")
local summaryIcon, treeIcon = icon("chart_bar"), icon("chart_organisation")
local rebuild

local function level()
    local ply = LocalPlayer()
    --- The synchronized player data module installs this getter before the menu opens.
    ---@cast ply BWHUDPlayer
    return IsValid(ply) and ply.GetLevel and ply:GetLevel() or 0
end

local function price(self, template, branch)
    local currency = BW.Config.Economy
    local spent = branch and self.Tree:Spent(self.Ranks, branch) or self.Spent
    local amount = self.Tree:ResetPrice(spent, self.Level, branch ~= nil, self.Free or self.Spent > self.Level)
    local text = BW.Config.Text.Skills
    if amount == 0 then return template == text.Pay and text.Free or text.NoCost end
    return fmt(template, {
        currency = currency.Currency,
        amount = string.Comma(amount, currency.Separator)
    })
end

--- Derma buttons expose per-instance callbacks outside the generated panel signatures.
---@diagnostic disable: inject-field
local function action(self, parent, x, y, w, h, title, enabled, callback, danger)
    local s, f, c = self.Scale, self.Fonts, BW.Config.Colors.Menu
    local btn = ui.Button(parent)
    place(btn, s, x, y, w, h)
    local label = ui.Fit(title, f.ButtonSmall, (w - 16) * s)
    if label ~= title then btn:SetTooltip(title) end
    btn:SetCursor(enabled and "hand" or "arrow")
    btn.Paint = function(ctrl, width, height)
        local active = enabled and not self.Pending
        local background, ink = c.Control, c.Muted
        if active and danger then
            background, ink = ctrl:IsHovered() and c.DangerHover or c.Danger, c.Red
        elseif active then
            background, ink = ctrl:IsHovered() and c.Active or c.Accent, c.Background
        end
        rect(background, 0, 0, width, height)
        caption(label, f.ButtonSmall, width / 2, height / 2, ink, TEXT_ALIGN_CENTER)
        return true
    end
    btn.DoClick = function()
        if not enabled or self.Pending then return end
        ui.PlayClick()
        callback()
    end
    return btn
end

-- Wrap once at the real font scale so translated labels do not overflow the details column.
local function lines(value, font, width)
    surface.SetFont(font)
    local rows, row = {}, ""
    for word in value:gmatch("%S+") do
        local nextRow = row == "" and word or row .. " " .. word
        if row ~= "" and surface.GetTextSize(nextRow) > width then
            rows[#rows + 1], row = row, word
        else
            row = nextRow
        end
    end
    rows[#rows + 1] = row
    return rows
end

local function closeDialog(self)
    if IsValid(self.Dialog) then self.Dialog:Remove() end
    self.Dialog = nil
end

local function confirm(self, index)
    if self.Pending or not self.Ready or self.Spent == 0 then return end
    local s, f, c, t = self.Scale, self.Fonts, BW.Config.Colors.Menu, BW.Config.Text.Skills
    local branch = self.Tree.Branches[index]
    local args = { points = self.Tree:Spent(self.Ranks, branch), branch = branch and t.Branches[branch.ID] }
    local title = branch and fmt(t.BranchTitle, args) or t.ResetTitle
    local overlay = ui.Panel(self, s, 0, 0, self.Width, self.Height)
    self.Dialog = overlay
    overlay:SetMouseInputEnabled(true)
    overlay:SetZPos(100)
    overlay.Paint = function(_, w, h) rect(BW.Config.Colors.Scoreboard.Backdrop, 0, 0, w, h) end
    local description = lines(fmt(branch and t.BranchRefund or t.Refund, args), f.Label, 408 * s)
    local selected = branch or self.Tree.Branches[self.State.branch]
    local comparison
    if self.Spent <= self.Level and self.Tree:Spent(self.Ranks, selected) > 0 then
        comparison = fmt(t.CompareResets, {
            branch = t.Branches[selected.ID], cost = price(self, t.ResetAmount, selected),
            total = price(self, t.ResetAmount)
        })
    end
    local height = 202 + (comparison and 28 or 0) + math.max(0, #description - 3) * 22
    local box = ui.Panel(overlay, s, (self.Width - 456) / 2, (self.Height - height) / 2, 456, height)
    box.Paint = function(_, w, h)
        rect(c.Border, 0, 0, w, h)
        rect(c.Background, 1, 1, w - 2, h - 2)
        ui.Icon(resetIcon, 24 * s, 31 * s, 16 * s)
        caption(title, f.Title, 52 * s, 31 * s, BW.Config.Palette.White)
        for i, row in ipairs(description) do caption(row, f.Label, 24 * s, (48 + i * 22) * s, c.Muted) end
        if comparison then caption(comparison, f.ButtonSmall, 24 * s, h - 92 * s, c.Active) end
    end
    action(self, box, 24, height - 66, 148, 42, t.Cancel, true, function() closeDialog(self) end)
    action(self, box, 184, height - 66, 248, 42, price(self, t.Pay, branch), true, function()
        closeDialog(self)
        self:Send(index and 160 + index or 255)
    end, true)
end

local function header(self)
    local s, f, c, t = self.Scale, self.Fonts, BW.Config.Colors.Menu, BW.Config.Text.Skills
    local bar = ui.Panel(self.Body, s, 0, 0, self.Width, 68)
    local loaded = self.Ready and self.Level > 0
    local available = fmt(t.Points, { points = math.max(0, self.Level - self.Spent) })
    local spent = fmt(t.Points, { points = self.Spent })
    local current = fmt(t.Level, { level = self.Level })
    local right = (self.Width - 192) * s
    local left = right - math.Clamp(self.Width * 0.43, 320, 510) * s
    surface.SetFont(f.Title)
    local badgeX = 36 * s + surface.GetTextSize(t.Title)
    surface.SetFont(f.ButtonSmall)
    local badgeW = 42 * s + surface.GetTextSize(current)
    local toggleX = (badgeX + badgeW) / s + 12
    left = math.max(left, (toggleX + 144) * s)
    local trackX, trackW = left + 106 * s, right - left - 212 * s
    local filled = math.Round(trackW * math.min(1, self.Spent / math.max(1, self.Level)))
    bar.Paint = function(_, w, h)
        rect(c.Toolbar, 0, 0, w, h)
        rect(c.RowBorder, 0, h - 1, w, 1)
        caption(t.Title, f.Title, 18 * s, h / 2, BW.Config.Palette.White)
        if not loaded then return end
        rect(c.Control, badgeX, 18 * s, badgeW, 32 * s)
        ui.Icon(levelIcon, badgeX + 9 * s, h / 2, 16 * s)
        caption(current, f.ButtonSmall, badgeX + 31 * s, h / 2, c.Gold)
        caption(t.Spent, f.Small, left, 19 * s, c.Muted)
        caption(spent, f.Title, left, 45 * s, BW.Config.Palette.White)
        caption(t.Available, f.Small, right, 19 * s, c.Muted, TEXT_ALIGN_RIGHT)
        caption(available, f.Title, right, 45 * s, c.Accent, TEXT_ALIGN_RIGHT)
        if trackW >= 16 * s then
            rect(c.Accent, trackX, 32 * s, trackW, 4 * s)
            rect(c.Grip, trackX, 32 * s, filled, 4 * s)
        end
        rect(c.Border, w - 172 * s, 16 * s, 1, 36 * s)
    end
    local btn = action(self, bar, self.Width - 152, 16, 134, 36, t.Reset, loaded and self.Spent > 0,
        function() confirm(self) end, true)
    if self.Spent > 0 then btn:SetTooltip(price(self, t.ResetCost)) end
    if not loaded then return end
    local toggle = ui.Button(bar)
    place(toggle, s, toggleX, 16, 126, 36)
    local title = self.ShowSummary and t.Summary.Back or t.Summary.Open
    local label = ui.Fit(title, f.ButtonSmall, 82 * s)
    if label ~= title then toggle:SetTooltip(title) end
    toggle.Paint = function(ctrl, w, h)
        rect(ctrl:IsHovered() and c.Selected or c.MemberBadge, 0, 0, w, h)
        ui.Icon(self.ShowSummary and treeIcon or summaryIcon, 10 * s, h / 2, 16 * s)
        caption(label, f.ButtonSmall, 34 * s, h / 2, self.Pending and c.Muted or c.Active)
        return true
    end
    toggle.DoClick = function()
        if self.Pending then return end
        ui.PlayClick()
        self.ShowSummary, self.Message = not self.ShowSummary, nil
        rebuild(self)
    end
end

--- Wraps a localized rank description including the preceding technique benefits. Client only.
---@param node BWSkillNode # Selected skill from the shared catalog.
---@param rank integer # Positive rank to describe.
---@param font string # Scaled menu font used to measure the text.
---@param width number # Available width in pixels.
---@return string[] rows # Lines prepared outside the paint loop.
function PANEL:Description(node, rank, font, width)
    local t = BW.Config.Text.Skills
    local text = t.Descriptions[node.ID]
    if node.Technique then
        local description = rank == 3 and fmt(t.Joined, { first = text[2], next = text[3] }) or text[rank]
        return lines(description, font, width)
    end
    local amount = node.Values and node.Values[rank] or node.Value * rank
    --- Non-technique nodes always use a single interpolated template.
    ---@cast text string
    local secondary = node.Bonuses[2]
    return lines(fmt(text, { amount = amount, extra = secondary and secondary.Amount * rank }), font, width)
end

--- Reads an owner's private countdown without sending menu polling requests. Client only.
---@param node BWSkillNode # Learned technique or triggered passive.
---@return string status # Localized live state, or an empty string for a passive with no active timer.
function PANEL:Status(node)
    local t = BW.Config.Text.Skills
    local mode = self.Slots[node.Branch]
    if self.Spent > self.Level then return t.Suspended end
    if node.Technique and not self.Tree:Eligible(node, self.Ranks) then return t.Suspended end
    if node.Technique and mode == 0 then return t.Inactive end
    local move = BW.Loader.Modules.skillmove
    local record = move and move.State.clocks[node.Index]
    if record then
        local now = CurTime()
        if record.active > now then
            if record.stacks > 0 then return record.countText end
            return self.ActiveTimes[math.ceil(record.active - now)] or t.Active
        end
        if record.stacks > 0 and record.active == 0 then return record.countText end
        if record.cooldown > now then return self.Times[math.ceil(record.cooldown - now)] or t.Active end
    end
    if not node.Technique then return "" end
    return mode == 2 and t.Mastery or t.Active
end

local killSkills = { adrenaline = true, overdrive = true, relocation = true, executioner = true, vampire = true, combo = true }

local function details(self, node, x, y, w, h)
    local s, f, c, t = self.Scale, self.Fonts, BW.Config.Colors.Menu, BW.Config.Text.Skills
    local panel = ui.Panel(self.Body, s, x, y, w, h)
    local rank, max = self.Ranks[node.Index] or 0, #node.Costs
    local cost = node.Costs[rank + 1]
    local available = self.Level - self.Spent
    local unlocked = self.Tree:Unlocked(node, self.Ranks)
    local title = ui.Fit(t.Names[node.ID], f.Name, (w - 62) * s)
    local count = fmt(t.Rank, { rank = rank, max = max })
    local image = icon(node.Icon)
    local requirements = {}
    for i, parent in ipairs(node.Parents) do
        requirements[i] = {
            label = ui.Fit(fmt(t.Requirement, { skill = t.Names[parent.ID], rank = node.Required }), f.Small, (w - 60) * s),
            met = (self.Ranks[parent.Index] or 0) >= node.Required
        }
    end
    local eligible = not node.Technique or self.Tree:Eligible(node, self.Ranks)
    if node.Technique and (rank < 2 or not eligible) then
        local goal = (rank == 0 or not eligible) and t.PassiveCost or t.InBranch
        requirements = { { label = ui.Fit(goal, f.Small, (w - 60) * s), met = unlocked } }
    end
    local function describe(n)
        local width = (w - 36) * s
        local rows = self:Description(node, n, f.ButtonSmall, width)
        if killSkills[node.ID] and n == math.max(1, rank) then
            for _, line in ipairs(lines(t.KillRule, f.ButtonSmall, width)) do rows[#rows + 1] = line end
        end
        return rows
    end
    local dormant = node.Technique and rank == 3 and self.Slots[node.Branch] == 1
    local current = rank > 0 and describe(dormant and 2 or rank)
    local nextRank = dormant and lines(t.Descriptions[node.ID][3], f.ButtonSmall, (w - 36) * s)
        or cost and describe(rank + 1)
    if nextRank and self.Tree:MayCap(self.Ranks, node) then
        for _, line in ipairs(lines(t.LimitWarning, f.ButtonSmall, (w - 36) * s)) do
            nextRank[#nextRank + 1] = line
        end
    end
    local nextLabel = dormant and t.Mastery or (rank == 0 and t.First or t.Next)
    local offset = 80
    if current then offset = offset + 30 + #current * 20 end
    if nextRank then offset = offset + 30 + #nextRank * 20 end
    local controls = node.Technique and rank > 0
    local footer = controls and cost and 108 or 64
    local bodyHeight = math.max(h - footer - 2, offset + 34 + math.max(1, #requirements) * 22)
    local scroll = vgui.Create("DScrollPanel", panel)
    place(scroll, s, 0, 0, w, h - footer)
    ui.StyleScroll(scroll, s)
    local body = ui.Panel(scroll:GetCanvas(), s, 0, 0, w - 6, bodyHeight)
    panel.Paint = function(_, wide, tall)
        rect(c.Sidebar, 0, 0, wide, tall)
        rect(c.RowBorder, 0, tall - footer * s, wide, 1)
    end
    body.Paint = function(_, wide)
        ui.Icon(image, 16 * s, 25 * s, 20 * s)
        caption(title, f.Name, 46 * s, 25 * s, BW.Config.Palette.White)
        caption(count, f.Small, 16 * s, 51 * s, c.Muted)
        if node.Mechanic then
            caption(rank > 0 and self:Status(node) or (node.Technique and t.Technique or t.Passive),
                f.Detail, wide - 12 * s, 51 * s, c.Gold, TEXT_ALIGN_RIGHT)
        end
        rect(c.RowBorder, 16 * s, 67 * s, wide - 26 * s, 1)
        local top = 88
        if current then
            caption(t.Current, f.Small, 16 * s, top * s, c.Muted)
            for i, row in ipairs(current) do caption(row, f.ButtonSmall, 16 * s, (top + 20 * i) * s, c.Active) end
            top = top + 30 + #current * 20
        end
        if nextRank then
            caption(nextLabel, f.Small, 16 * s, top * s, c.Muted)
            for i, row in ipairs(nextRank) do
                caption(row, f.ButtonSmall, 16 * s, (top + 20 * i) * s, BW.Config.Palette.White)
            end
        end
        rect(c.RowBorder, 16 * s, offset * s, wide - 26 * s, 1)
        caption(t.Requires, f.Small, 16 * s, (offset + 18) * s, c.Muted)
        if #requirements == 0 then caption(t.Unlocked, f.Small, 16 * s, (offset + 40) * s, c.Active) end
        for i, req in ipairs(requirements) do
            local line = (offset + 18 + i * 22) * s
            ui.Icon(req.met and doneIcon or lockedIcon, 16 * s, line, 14 * s)
            caption(req.label, f.Small, 38 * s, line, req.met and c.Active or c.Muted)
        end
    end
    local label
    if not self.Ready or self.Level == 0 then
        label = t.Loading
    elseif not cost then
        label = t.Mastered
    elseif not unlocked then
        label = t.Locked
    elseif available < cost then
        label = fmt(t.Missing, { points = cost - available })
    else
        label = fmt(rank == 0 and t.Learn or t.Upgrade, { cost = cost })
    end
    local enabled = self.Ready and unlocked and cost and available >= cost
    if controls then
        local mode = self.Slots[node.Branch]
        local size = rank == 3 and mode > 0 and (w - 36) / 2 or w - 28
        action(self, panel, 14, h - footer + 12, size, 38, mode > 0 and t.Unequip or t.Equip, mode > 0 or eligible,
            function() self:Send(180 + node.Branch) end, mode > 0)
        if size < w - 28 then
            action(self, panel, 22 + size, h - 52, size, 38, mode == 2 and t.DisableMastery or t.EnableMastery, true,
                function() self:Send(200 + node.Branch) end)
        end
    end
    if cost or not controls then
        action(self, panel, 14, h - 52, w - 28, 40, label, enabled, function() self:Send(node.Index) end)
    end
end

local function navigation(self)
    local s, f, c, t = self.Scale, self.Fonts, BW.Config.Colors.Menu, BW.Config.Text.Skills
    local width = (self.Width - 24) / #self.Tree.Branches
    for i, group in ipairs(self.Tree.Branches) do
        local active, tint = i == self.State.branch, BW.Config.Palette[group.Color]
        local image = icon(group.Icon)
        local label = ui.Fit(t.Branches[group.ID], f.Small, (width - 10) * s)
        local spent = self.Tree:Spent(self.Ranks, group)
        local btn = ui.Button(self.Body)
        place(btn, s, 12 + (i - 1) * width, 76, width - 2, 60)
        btn:SetTooltip(fmt(t.Invested, { spent = spent, total = group.Total }))
        btn.Paint = function(ctrl, w, h)
            rect(active and c.Selected or (ctrl:IsHovered() and c.Hover or c.Row), 0, 0, w, h)
            ui.Icon(image, w / 2 - 8 * s, 17 * s, 16 * s)
            caption(label, f.Small, w / 2, 40 * s, active and c.Accent or BW.Config.Palette.White, TEXT_ALIGN_CENTER)
            if active then rect(c.Accent, 0, 0, w, math.max(1, 2 * s)) end
            if self.Slots[i] > 0 then
                ui.Icon(self.Slots[i] == 2 and levelIcon or doneIcon, w - 20 * s, 14 * s, 13 * s)
            end
            rect(c.Border, 0, h - 3 * s, w, 3 * s)
            if spent > 0 then rect(tint, 0, h - 3 * s, math.max(2, w * spent / group.Total), 3 * s) end
            return true
        end
        btn.DoClick = function()
            if active or self.Pending then return end
            ui.PlayClick()
            self.State.branch, self.State.position = i, 1
            self.Message = nil
            rebuild(self)
        end
    end
end

local function nodeButton(self, graph, node, pos, box, tint)
    local s, f, c, t = self.Scale, self.Fonts, BW.Config.Colors.Menu, BW.Config.Text.Skills
    local rank, max = self.Ranks[node.Index] or 0, #node.Costs
    local cost = node.Costs[rank + 1]
    local selected = self.State.position == pos
    local unlocked = self.Tree:Unlocked(node, self.Ranks)
    local affordable = unlocked and cost and cost <= self.Level - self.Spent
    local image = icon(node.Icon)
    local title = ui.Fit(t.Names[node.ID], f.ButtonSmall, (box.w - 68) * s)
    local tag = cost and fmt(t.Price, { cost = cost }) or t.Mastered
    if node.Technique and rank > 0 then
        tag = self.Slots[node.Branch] == 2 and t.Mastery or (self.Slots[node.Branch] == 1 and t.Active or t.Inactive)
        if not self.Tree:Eligible(node, self.Ranks) then tag = t.Suspended end
    end
    local btn = ui.Button(graph)
    place(btn, s, box.x, box.y, box.w, box.h)
    if title ~= t.Names[node.ID] then btn:SetTooltip(t.Names[node.ID]) end
    btn.Paint = function(ctrl, w, h)
        local hover = ctrl:IsHovered()
        local border = (selected or hover) and c.Accent or (rank > 0 and tint or c.Border)
        local gap = selected and math.max(2, math.Round(2 * s)) or 1
        rect(border, 0, 0, w, h)
        rect(selected and c.Selected or (hover and c.Hover or (unlocked and c.Row or c.Sidebar)),
            gap, gap, w - gap * 2, h - gap * 2)
        ui.Icon(image, 12 * s, h * 0.32, 16 * s)
        caption(title, f.ButtonSmall, 36 * s, h * 0.32, unlocked and BW.Config.Palette.White or c.Muted)
        if not unlocked or not cost then
            ui.Icon(cost and lockedIcon or doneIcon, w - 26 * s, h * 0.32, 14 * s)
        end
        local step = math.min(18 * s, (w - 112 * s) / max)
        for i = 1, max do
            rect(i <= rank and tint or c.Border, (12 * s) + (i - 1) * step, h * 0.71 - 2 * s, step - 2 * s, 4 * s)
        end
        caption(tag, f.Detail, w - 12 * s, h * 0.71, not cost and c.Active or (affordable and c.Gold or c.Muted),
            TEXT_ALIGN_RIGHT)
        return true
    end
    btn.DoClick = function()
        if selected or self.Pending then return end
        ui.PlayClick()
        self.State.position, self.Message = pos, nil
        rebuild(self)
    end
end

local function graph(self, group, x, y, w, h)
    local s, c, tint = self.Scale, BW.Config.Colors.Menu, BW.Config.Palette[group.Color]
    local view = ui.Panel(self.Body, s, x, y, w, h)
    local cardW = math.min(272, (w - 44) / 2)
    local cardH = math.min(82, math.floor((h - 64) / 5))
    local step = math.min((h - cardH) / 4, cardH + 58)
    local top = (h - 4 * step - cardH) / 2
    local side = cardW / 2 + math.Clamp(w * 0.04, 12, 56)
    local edges, boxes = {}, {}
    for i, node in ipairs(group.Nodes) do
        local cx = w / 2 + side * node.Column
        local box = { x = cx - cardW / 2, y = top + (node.Row - 1) * step, w = cardW, h = cardH }
        boxes[node.Index] = box
        for _, parent in ipairs(node.Parents) do
            local prev = boxes[parent.Index]
            edges[#edges + 1] = {
                x1 = math.Round((prev.x + cardW / 2) * s), y1 = math.Round((prev.y + cardH) * s),
                x2 = math.Round(cx * s), y2 = math.Round(box.y * s),
                color = (self.Ranks[parent.Index] or 0) >= node.Required and tint or c.Border
            }
        end
        nodeButton(self, view, node, i, box, tint)
    end
    local stroke = math.max(1, math.Round(2 * s))
    view.Paint = function()
        for _, edge in ipairs(edges) do
            local mid = math.floor((edge.y1 + edge.y2) / 2)
            rect(edge.color, edge.x1, edge.y1, stroke, mid - edge.y1 + stroke)
            rect(edge.color, math.min(edge.x1, edge.x2), mid, math.abs(edge.x2 - edge.x1) + stroke, stroke)
            rect(edge.color, edge.x2, mid, stroke, edge.y2 - mid)
        end
    end
end

rebuild = function(self)
    if IsValid(self.Body) then self.Body:Remove() end
    local s, f, c, t = self.Scale, self.Fonts, BW.Config.Colors.Menu, BW.Config.Text.Skills
    local w, h = self.Width, self.Height
    self.Body = ui.Panel(self, s, 0, 0, w, h)
    header(self)
    if not self.Ready then
        local message = self.Message or t.Loading
        self.Body.Paint = function(_, wide, tall)
            caption(message, f.Body, wide / 2, tall / 2, c.Muted, TEXT_ALIGN_CENTER)
        end
        if self.Message then
            action(self, self.Body, w / 2 - 70, h / 2 + 28, 140, 38, t.Retry, true, function() self:Send(0) end)
        end
        return
    end
    local group = self.Tree.Branches[self.State.branch]
    if self.Spent > self.Level then
        self.Body.Paint = function(_, wide, tall)
            caption(t.OverBudget, f.ButtonSmall, wide / 2, tall / 2, c.Gold, TEXT_ALIGN_CENTER)
            if self.Message then
                caption(self.Message, f.Small, wide / 2, tall / 2 + 28 * s, c.Muted, TEXT_ALIGN_CENTER)
            end
        end
        return
    end
    local progress, hint
    if self.ShowSummary then
        local summary = vgui.Create("BWSkillSummary", self.Body)
        --- The summary consumes the same private snapshot as the tree.
        ---@cast summary BWSkillSummary
        place(summary, s, 0, 68, w, h - 104)
        summary:Populate(self)
        if self.Spent > 0 then hint = t.Summary.Stacking end
    else
        navigation(self)
        local detailW = math.Clamp(w * 0.31, 254, 360)
        graph(self, group, 12, 154, w - detailW - 36, h - 204)
        details(self, group.Nodes[self.State.position], w - detailW - 12, 148, detailW, h - 192)
        local spent = self.Tree:Spent(self.Ranks, group)
        progress = fmt(t.Invested, { spent = spent, total = group.Total })
        local reset = action(self, self.Body, 142, h - 32, 132, 28, t.BranchReset, spent > 0,
            function() confirm(self, self.State.branch) end, true)
        if spent > 0 then reset:SetTooltip(price(self, t.ResetCost, group)) end
        local used, mastered = 0, 0
        for _, mode in ipairs(self.Slots) do
            if mode > 0 then used = used + 1 end
            if mode == 2 then mastered = mastered + 1 end
        end
        hint = fmt(t.Slots, { used = used, max = BW.Config.Skills.Slots, active = mastered, limit = BW.Config.Skills.Masteries })
        if self.Free then hint = t.FreeRevision end
    end
    local feedback = ui.Fit(self.Message or hint or "", f.Small, (w - 306) * s)
    local tint = BW.Config.Palette[group.Color]
    self.Body.Paint = function(_, wide, tall)
        rect(c.RowBorder, 0, tall - 36 * s, wide, 1)
        if progress then
            caption(progress, f.Small, 18 * s, tall - 18 * s, tint)
        elseif hint then
            caption(t.Summary.Bonus, f.Small, 18 * s, tall - 18 * s, c.Active)
            caption(t.Summary.Penalty, f.Small, 92 * s, tall - 18 * s, c.Red)
        end
        caption(self.Pending and t.Pending or feedback, f.Small, wide - 18 * s, tall - 18 * s,
            (self.Pending or not self.Message) and c.Muted or (self.Success and c.Active or c.Red), TEXT_ALIGN_RIGHT)
    end
end
---@diagnostic enable: inject-field

--- Mounts the private tree in the current F4 viewport. Client only. Returns nothing.
---@param window BWMenu # Scaled menu already owning this page.
---@param tree BWSkillTree # Ordered branches used on both sides.
---@param state table # Last selected branch and node, retained across menu openings.
function PANEL:Activate(window, tree, state)
    self.Scale, self.Fonts = window.Scale, window.Fonts
    self.Width, self.Height = self:GetWide() / self.Scale, self:GetTall() / self.Scale
    self.Tree, self.State = tree, state
    if not tree.Branches[state.branch] then state.branch = 1 end
    if not tree.Branches[state.branch].Nodes[state.position] then state.position = 1 end
    self.Level, self.Ranks, self.Spent, self.Ready = level(), {}, 0, false
    self.ShowSummary = false
    self.Slots = {}
    local text = BW.Config.Text.Skills
    if state.timerText ~= text then
        state.timerText, state.times, state.activeTimes = text, {}, {}
        for i = 1, 300 do
            state.times[i] = fmt(text.Countdown, { seconds = i })
            state.activeTimes[i] = fmt(text.Remaining, { seconds = i })
        end
    end
    self.Times, self.ActiveTimes = state.times, state.activeTimes
    self:SetPaintBackgroundEnabled(false)
    rebuild(self)
end

--- Displays the authoritative result after the client module applies its rank delta. Client only. Returns nothing.
---@param ok boolean # False on a rejected request or timeout.
---@param message string # Localized feedback. An empty string denotes the initial snapshot.
---@param ready boolean # False when a fresh snapshot must be requested before further actions.
function PANEL:Result(ok, message, ready)
    self.Ready, self.Success = ready, ok
    self.Message = message ~= "" and message or nil
    self.Spent = self.Tree:Spent(self.Ranks)
    if self.Message then ui.PlayResult(ok) end
    rebuild(self)
end

--- Returns to the skill tree before allowing Escape to close F4. Client only.
---@return boolean handled # True after dismissing the reset prompt or returning from the build summary.
function PANEL:OnMenuBack()
    if IsValid(self.Dialog) then
        closeDialog(self)
        return true
    end
    if not self.ShowSummary then return false end
    self.ShowSummary = false
    rebuild(self)
    return true
end

--- Watches the existing private request and synchronized level without polling the server. Client only. Returns nothing.
function PANEL:Think()
    if self.Pending and RealTime() >= self.Deadline then
        self.Pending = nil
        self:Result(false, BW.Config.Text.Skills.Timeout, false)
    end
    local current = level()
    if self.Level and self.Level ~= current then
        self.Level = current
        rebuild(self)
    end
end

vgui.Register("BWSkillsPage", PANEL, "EditablePanel")
