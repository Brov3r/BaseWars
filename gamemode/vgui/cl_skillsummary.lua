---@class BWSkillSummary : EditablePanel # Read-only breakdown of the current F4 skill snapshot.
local PANEL = {}
local ui = BW.MenuUI
local caption, rect, fmt = ui.Caption, ui.Rect, string.Interpolate
local BASE, FINAL, CHANGE = 278, 158, 16
local ARROW = (BASE + FINAL) / 2
local sections = {
    { ID = "Movement", Icon = Material("icon16/lightning.png", "smooth"), Stats = {
        "RunSpeed", "WalkSpeed", "SlowWalkSpeed", "CrouchedWalkSpeed", "LadderClimbSpeed", "JumpPower"
    } },
    { ID = "Vitals", Icon = Material("icon16/heart.png", "smooth"), Stats = {
        "SpawnHealth", "SpawnArmor", "MaxArmor", "RecoveryHaste", "HealthRegen", "SecondWind",
        "ArmorRegen", "ArmorReserve", "KillHealth", "MeleeKillHealth", "MeleeKillArmor"
    } },
    { ID = "DamageDealt", Icon = Material("icon16/gun.png", "smooth"), Stats = { "DamageDealt" } },
    { ID = "DamageTaken", Icon = Material("icon16/shield.png", "smooth"), Stats = { "DamageTaken" } }
}
local abilities = {
    { ID = "Techniques", Icon = Material("icon16/star.png", "smooth") },
    { ID = "Mechanics", Icon = Material("icon16/cog.png", "smooth") }
}

local function value(stat, amount, percent)
    local c, t = BW.Config.Colors.Menu, BW.Config.Text.Skills.Summary
    -- Haste removes seconds from the delay. Less incoming damage and shorter delays are beneficial.
    if stat == "RecoveryHaste" then amount = -amount end
    amount = math.Round(amount, 2)
    local color = c.Muted
    local text = tostring(math.abs(amount))
    if amount ~= 0 then
        local lower = stat == "DamageTaken" or stat == "RecoveryHaste"
        color = (amount < 0) == lower and c.Active or c.Red
        text = fmt(amount > 0 and t.Positive or t.Negative, { amount = text })
    end
    if percent then text = fmt(t.Percent, { value = text }) end
    if stat == "RecoveryHaste" then text = fmt(t.Seconds, { value = text }) end
    return text, color
end

local function heading(parent, page, section, y, width)
    local s, f, c = page.Scale, page.Fonts, BW.Config.Colors.Menu
    local t = BW.Config.Text.Skills.Summary
    local label = t.Sections[section.ID]
    if section.ID == "Movement" then
        label = fmt(t.MovementTitle, { section = label })
    elseif section.ID == "DamageDealt" or section.ID == "DamageTaken" then
        label = fmt(t.DamageTitle, { section = label })
    end
    local panel = ui.Panel(parent, s, 0, y, width, 38)
    panel.Paint = function(_, w, h)
        rect(c.Toolbar, 0, 0, w, h)
        ui.Icon(section.Icon, 14 * s, h / 2, 16 * s)
        caption(label, f.Label, 40 * s, h / 2, BW.Config.Palette.White)
        if not section.Stats then return end
        caption(t.Base, f.Detail, w - BASE * s, h / 2, c.Muted, TEXT_ALIGN_CENTER)
        caption(t.WithSkills, f.Detail, w - FINAL * s, h / 2, c.Muted, TEXT_ALIGN_CENTER)
        caption(t.Change, f.Detail, w - CHANGE * s, h / 2, c.Muted, TEXT_ALIGN_RIGHT)
    end
    return y + 38
end

local function effect(parent, page, row, y, width)
    local s, f, c = page.Scale, page.Fonts, BW.Config.Colors.Menu
    local t, names = BW.Config.Text.Skills.Summary, BW.Config.Text.Skills.Names
    local stat = row.Stat
    local title = t.Stats[stat] or fmt(t.Scope, { target = t.Targets[row.Target], condition = t.Conditions[row.Condition] })
    if row.Capped then title = fmt(BW.Config.Text.Skills.Capped, { label = title }) end
    local total, tint = value(stat, row.Total, row.Percent)
    local before, after = tostring(math.Round(row.Base, 2)), tostring(math.Round(row.Final, 2))
    if stat == "RecoveryHaste" then
        before, after = fmt(t.Seconds, { value = before }), fmt(t.Seconds, { value = after })
    end
    surface.SetFont(f.Label)
    local textEnd = (width - BASE - 16) * s - surface.GetTextSize(before) / 2
    local sources, x, line = {}, 16 * s, 0
    local multiple = #row.Sources > 1
    surface.SetFont(f.Detail)
    for i, source in ipairs(row.Sources) do
        local label, color = names[source.ID], c.Muted
        if multiple then
            local text, tint = value(stat, source.Amount, row.Percent)
            label, color = fmt(t.Source, { skill = label, value = text }), tint
        end
        local size = surface.GetTextSize(label)
        if x + size > textEnd then x, line = 16 * s, line + 1 end
        sources[i] = { label = label, color = color, x = x, y = (40 + line * 20) * s }
        x = x + size + 22 * s
    end
    local height = 56 + line * 20
    local panel = ui.Panel(parent, s, 0, y, width, height)
    local label = ui.Fit(title, f.ButtonSmall, textEnd - 16 * s)
    if label ~= title then panel:SetTooltip(title) end
    panel.Paint = function(_, w, h)
        rect(c.Row, 0, 0, w, h)
        rect(c.RowBorder, 0, 0, w, 1)
        caption(label, f.ButtonSmall, 16 * s, 18 * s, BW.Config.Palette.White)
        for _, item in ipairs(sources) do
            caption(item.label, f.Detail, item.x, item.y, item.color)
        end
        caption(before, f.Label, w - BASE * s, h / 2, c.Muted, TEXT_ALIGN_CENTER)
        caption(t.Arrow, f.Label, w - ARROW * s, h / 2, c.Muted, TEXT_ALIGN_CENTER)
        caption(after, f.Name, w - FINAL * s, h / 2, BW.Config.Palette.White, TEXT_ALIGN_CENTER)
        caption(total, f.Name, w - CHANGE * s, h / 2, tint, TEXT_ALIGN_RIGHT)
    end
    return y + height
end

local function ability(parent, page, node, y, width)
    local s, f, c = page.Scale, page.Fonts, BW.Config.Colors.Menu
    local t, rank = BW.Config.Text.Skills, page.Ranks[node.Index]
    local mode = page.Slots[node.Branch]
    local active = not node.Technique or (mode > 0 and page.Tree:Eligible(node, page.Ranks))
    local effective = node.Technique and mode == 1 and math.min(rank, 2) or rank
    local title = fmt(t.SlotLabel, { skill = t.Names[node.ID], rank = fmt(t.PassiveRank, { rank = effective }) })
    local description = page:Description(node, effective, f.Detail, (width - 40) * s)
    local height = 38 + #description * 19
    local panel = ui.Panel(parent, s, 0, y, width, height)
    panel.Paint = function(_, w, h)
        rect(c.Row, 0, 0, w, h)
        rect(c.RowBorder, 0, 0, w, 1)
        caption(title, f.ButtonSmall, 16 * s, 18 * s, active and BW.Config.Palette.White or c.Muted)
        caption(page:Status(node), f.ButtonSmall, w - 16 * s, 18 * s, active and c.Active or c.Muted, TEXT_ALIGN_RIGHT)
        for i, line in ipairs(description) do
            caption(line, f.Detail, 16 * s, (18 + i * 19) * s, c.Muted)
        end
    end
    return y + height
end

local targetOrder = { Any = 1, Players = 2, Self = 3, Props = 4, Equipment = 5, Monsters = 6 }
local function byTarget(a, b)
    if a.Target ~= b.Target then return targetOrder[a.Target] < targetOrder[b.Target] end
    if a.Condition == "Always" then return b.Condition ~= "Always" end
    if b.Condition == "Always" then return false end
    return a.Condition < b.Condition
end

--- Builds category filters and a scrollable list once per confirmed snapshot. Client only. Returns nothing.
---@param page BWSkillsPage # Owning skill page with its current ranks, layout scale and fonts.
function PANEL:Populate(page)
    local s, f, c = page.Scale, page.Fonts, BW.Config.Colors.Menu
    local t = BW.Config.Text.Skills.Summary
    local width, height = self:GetWide() / s, self:GetTall() / s
    self:SetPaintBackgroundEnabled(false)
    if page.Spent == 0 then
        self.Paint = function(_, w, h)
            caption(t.Empty, f.Title, w / 2, h / 2 - 16 * s, BW.Config.Palette.White, TEXT_ALIGN_CENTER)
            caption(t.Hint, f.ButtonSmall, w / 2, h / 2 + 16 * s, c.Muted, TEXT_ALIGN_CENTER)
        end
        return
    end

    local groups = page.Tree:Summary(page.Ranks, page.MovementBase)
    local filters, visible = { "All" }, {}
    for i, section in ipairs(abilities) do
        local rows = {}
        for _, node in ipairs(page.Tree.Nodes) do
            if node.Mechanic and node.Technique == (i == 1) and page.Ranks[node.Index] > 0 then
                rows[#rows + 1] = node
            end
        end
        if #rows > 0 then
            if #filters == 1 then filters[2] = "Abilities" end
            visible[#visible + 1] = { section = section, rows = rows }
        end
    end
    for _, section in ipairs(sections) do
        local rows = {}
        for _, stat in ipairs(section.Stats) do
            if groups[stat] then
                table.sort(groups[stat], byTarget)
                for _, row in ipairs(groups[stat]) do
                    rows[#rows + 1] = row
                end
            end
        end
        if #rows > 0 then
            filters[#filters + 1] = section.ID
            visible[#visible + 1] = { section = section, rows = rows }
        end
    end

    local active, scroll
    local function show(id)
        active = id
        if IsValid(scroll) then scroll:Remove() end
        scroll = vgui.Create("DScrollPanel", self)
        ui.Place(scroll, s, 12, 60, width - 24, height - 68)
        ui.StyleScroll(scroll, s)
        local canvas, y = scroll:GetCanvas(), 32
        local limits = ui.Panel(canvas, s, 0, 0, width - 30, 30)
        local note = BW.Config.Text.Skills.Limits
        local label = ui.Fit(note, f.Detail, (width - 54) * s)
        if label ~= note then limits:SetTooltip(note) end
        limits.Paint = function(_, _, h)
            caption(label, f.Detail, 12 * s, h / 2, c.Gold)
        end
        for _, group in ipairs(visible) do
            if id == "All" or id == group.section.ID or id == "Abilities" and not group.section.Stats then
                y = heading(canvas, page, group.section, y, width - 30)
                local paintRow = group.section.Stats and effect or ability
                for _, row in ipairs(group.rows) do
                    y = paintRow(canvas, page, row, y, width - 30)
                end
                y = y + 10
            end
        end
    end

    self.Paint = function()
        caption(t.Title, f.Name, 18 * s, 30 * s, BW.Config.Palette.White)
    end
    if #filters == 2 then return show("All") end
    --- Derma allows per-button painting and click handlers.
    ---@diagnostic disable: inject-field
    surface.SetFont(f.Name)
    local available = width - 52 - surface.GetTextSize(t.Title) / s
    surface.SetFont(f.Small)
    local sizes, total = {}, 0
    for i, id in ipairs(filters) do
        sizes[i] = surface.GetTextSize(t.Sections[id]) / s
        total = total + sizes[i]
    end
    local padding = math.Clamp((available - total) / #filters, 12, 56)
    local scale = math.min(1, (available - padding * #filters) / total)
    local x = width - 12 - (scale * total + padding * #filters)
    for i, id in ipairs(filters) do
        local tabWidth = sizes[i] * scale + padding
        local btn = ui.Button(self)
        ui.Place(btn, s, x, 12, tabWidth - 2, 36)
        x = x + tabWidth
        local label = ui.Fit(t.Sections[id], f.Small, (tabWidth - 10) * s)
        if label ~= t.Sections[id] then btn:SetTooltip(t.Sections[id]) end
        btn.Paint = function(ctrl, w, h)
            local selected = active == id
            rect(selected and c.Selected or (ctrl:IsHovered() and c.Hover or c.Row), 0, 0, w, h)
            caption(label, f.Small, w / 2, h / 2, selected and c.Active or c.Muted, TEXT_ALIGN_CENTER)
            if selected then rect(c.Accent, 0, h - 2 * s, w, 2 * s) end
            return true
        end
        btn.DoClick = function()
            if active == id then return end
            ui.PlayClick()
            show(id)
        end
    end
    ---@diagnostic enable: inject-field
    show("All")
end

vgui.Register("BWSkillSummary", PANEL, "EditablePanel")
