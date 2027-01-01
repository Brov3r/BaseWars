---@class BWFactionRowPlayer : BWFactionPlayer # Connected player displayed in the F4 roster.
---@field GetLevel? fun(self: BWFactionRowPlayer): integer? # Public level, absent before client profile sync.
---@field Notify fun(self: BWFactionRowPlayer, id: integer, text: string) # Local feedback for a copied SteamID.

---@class BWFactionMenu : EditablePanel # F4 roster and faction editor bound to the local player.
---@field Context integer # Faction displayed by the editor, or zero for a citizen.
---@field OnSubmit fun(self: BWFactionMenu, action: string, ...: string) # Sends one explicit intent with its arguments.
---@field Request? integer # Current network request ID, absent when controls are available.
---@field LastAction? string # Last submitted action, absent before the first request.
---@field PlayerCount integer # Player count at the last refresh, including citizens without roster deltas.
---@field Dirty boolean # Rebuild the visible roster after the next batch of server changes.
---@field Dialog? Panel # Temporary confirmation, password prompt or color picker.
---@field Problem? string # Private rejection shown next to the relevant controls.
---@field Deadline number # Real time in seconds after which a pending action can be retried.
---@field Mine boolean # True on the personal tab, false on the public roster.
---@field Expanded table<integer, boolean> # Independently expanded sections by faction ID, with zero for Citizens.
---@field Window BWMenu # Common F4 window handling navigation, focus and keyboard shortcuts.
---@field Fonts table # Shared menu fonts for the current UI scale.
---@field Scale number # Layout multiplier provided by the menu.
---@field Colors table # Common F4 color roles.
---@field Filter string # Active roster filter, one of all, open or free.
---@field Query string # Local search text retained while switching tabs and receiving roster updates.
---@field Search? DTextEntry # Current filter input, absent while managing a faction.
---@field ContentWidth number # Unscaled space between equal page margins, with the scrollbar in the right margin.
---@field List DScrollPanel # Scrollable content below the active section heading.
---@field BottomInset number # Space below the list for padding or a temporary status line.
local PANEL = {}

local LIST_TOP, PADDING, GAP, SHORTCUT = 72, 18, 10, 44

local function silk(name)
    return Material("icon16/" .. name .. ".png", "smooth")
end

local icons = {
    lock = silk("lock"), leader = silk("award_star_gold_3"),
    expand = silk("bullet_arrow_down"), collapse = silk("bullet_arrow_up"),
    all = silk("application_view_list"), open = silk("lock_open"), free = silk("user_green"),
    search = silk("magnifier"),
    current = silk("tick"), full = silk("stop"), joined = silk("group"), manage = silk("group_gear"),
    join = silk("door_in"), leave = silk("door_out"), disband = silk("group_delete"),
    invite = silk("user_add"), kick = silk("user_delete"), promote = silk("arrow_up"), demote = silk("arrow_down"),
    cancel = silk("cancel"), confirm = silk("accept"), password = silk("eye"), random = silk("color_wheel"),
    create = silk("group_add"), save = silk("disk"), players = silk("shield"),
    objects = silk("bricks"), highlight = silk("lightbulb"),
    nametags = silk("user_comment"), walls = silk("brick_go"), allies = silk("application_view_tile")
}

-- All game sections use the same drawing and scaling helpers as the parent window.
local ui = BW.MenuUI
local rect = ui.Rect
local icon, caption, fit, place, avatar, panel = ui.Icon, ui.Caption, ui.Fit, ui.Place, ui.Avatar, ui.Panel

local function dim(w, h)
    local alpha = surface.GetAlphaMultiplier()
    surface.SetAlphaMultiplier(alpha * 0.66)
    surface.SetDrawColor(BW.Config.Palette.Black)
    surface.DrawRect(0, 0, w, h)
    surface.SetAlphaMultiplier(alpha)
end

local function hex(color)
    return string.format("#%02X%02X%02X", color.r, color.g, color.b)
end

local function count(group)
    return table.Count(group.Members) + group.Reserved
end

local function capacity(self, group)
    return string.Interpolate(self.Text.Capacity, { count = count(group), max = BW.Config.Factions.MaxMembers })
end

local function feedback(self, x, y)
    local c = self.Colors
    local message = self.Request and self.Text.PendingAction or self.Problem
    if message then
        caption(message, self.Fonts.Small, x, y, self.Request and c.Muted or c.Red)
    end
end

local function problem(self, message)
    self.Problem = fit(message, self.Fonts.Small, (IsValid(self.Dialog) and 456 or self.ContentWidth - 60) * self.Scale)
    ui.PlayResult(false)
end

local function submit(self, action, ...)
    if self.Request then return end
    local now = RealTime()
    if now < self.NextAction then
        return problem(self, string.Interpolate(BW.Config.Text.Commands.Cooldown, {
            command = BW.Config.Commands.ChatPrefix .. "faction", seconds = math.ceil((self.NextAction - now) * 10) / 10
        }))
    end
    self.Problem, self.Deadline = nil, now + 6
    self.LastAction = action
    local cfg = BW.Config.Commands
    local options = cfg.Options.faction
    self.NextAction = now + (options and options.Cooldown or cfg.Cooldown)
    self:RequestFocus()
    self:OnSubmit(action, ...)
end

-- Measure only when the label changes, keeping the icon and text centered as one unit.
local function buttonLabel(self, btn, material, label, preferred)
    local s, f = self.Scale, self.Fonts
    local size, gap = math.Round(16 * s), math.Round(6 * s)
    local width, middle = btn:GetWide(), btn:GetTall() / 2
    local limit = width - size - gap - math.Round(10 * s)
    local dynamic = type(label) == "function"
    local previous, value, font, left
    return function(ink)
        local text = dynamic and label() or label
        if text ~= previous then
            previous, font = text, preferred
            surface.SetFont(font)
            if surface.GetTextSize(text) > limit then
                font = preferred == f.Label and f.ButtonSmall or f.Detail
            end
            value = fit(text, font, limit)
            left = math.Round((width - size - gap - surface.GetTextSize(value)) / 2)
        end
        icon(material, left, middle, size)
        caption(value, font, left + size + gap, middle, ink)
    end
end

--- Derma controls use per-instance Paint and input overrides omitted by the generated stubs.
---@diagnostic disable: inject-field
local function button(self, parent, x, y, w, h, label, material, action, mode)
    local s, f, c = self.Scale, self.Fonts, self.Colors
    local btn = ui.Button(parent)
    place(btn, s, x, y, w, h)
    local drawLabel = buttonLabel(self, btn, material, label, h <= 36 and f.ButtonSmall or f.Label)
    local background = ui.Transition()
    btn.DoClick = function()
        if self.Request or not action then return end
        ui.PlayClick()
        action()
    end
    btn.Paint = function(control, wide, tall)
        local hover = action and control:IsHovered() and not self.Request
        local style = type(mode) == "function" and mode() or mode
        local fill, ink = hover and c.Border or c.Control, BW.Config.Palette.White
        if not action then
            ink, fill = c.Muted, style == "status" and c.Background or c.Row
        elseif style == "primary" then
            fill, ink = hover and c.Active or c.Accent, c.Field
        elseif style == "enabled" then
            fill, ink = hover and c.OwnFactionHover or c.Selected, c.Accent
        elseif style == "danger" then
            fill, ink = hover and c.DangerHover or c.Danger, BW.Config.Palette.LightRed
        elseif style == "leader" then
            ink = c.Gold
        end
        if hover and control:IsDown() then fill, ink = c.Selected, c.Accent end
        rect(background(fill), 0, 0, wide, tall)
        drawLabel(ink)
        return true
    end
    return btn
end

local function field(self, parent, x, y, w, hint, limit, order, changed, enter, password)
    local s, t = self.Scale, self.Text
    local frame = panel(parent, s, x, y, w, 44)
    local entry = vgui.Create("DTextEntry", frame)
    local hidden = password
    place(entry, s, 11, 4, w - (password and 107 or 22), 36)
    entry:SetMaximumCharCount(limit)
    entry:SetTabPosition(order)
    entry:SetDrawLanguageID(false)
    entry:SetAllowNonAsciiCharacters(true)
    entry:SetFont(self.Fonts.Body)
    entry.OnChange = function(box)
        self.Problem = nil
        if password and box:GetText() == "" then
            hidden = true
            box:SetTextHidden(true)
        end
        if changed then changed(box:GetText()) end
    end
    entry.OnEnter = function() if not self.Request then enter() end end
    frame.Paint = function(_, wide, tall)
        local c = self.Colors
        rect(c.Field, 0, 0, wide, tall)
        if entry:HasFocus() then
            surface.SetDrawColor(c.Accent)
            surface.DrawRect(7 * s, tall - 2, wide - 14 * s, 2)
        end
    end
    entry.Paint = function(box, _, tall)
        local c = self.Colors
        if box:GetText() == "" and not box:HasFocus() then caption(hint, self.Fonts.Body, 2, tall / 2, c.Muted) end
        box:DrawTextEntryText(BW.Config.Palette.White, c.Selected, c.Accent)
        return true
    end
    if password then
        entry:SetTextHidden(true)
        local function label() return hidden and t.Show or t.Hide end
        button(self, frame, w - 90, 6, 84, 32, label, icons.password, function()
            hidden = not hidden
            entry:SetTextHidden(hidden)
        end)
    end
    return entry, frame
end

local function closeDialog(self)
    if IsValid(self.Dialog) then self.Dialog:Remove() end
    self.Dialog, self.Problem = nil, nil
    self:RequestFocus()
end

local function dialog(self, title, height)
    local s, f = self.Scale, self.Fonts
    local layer = vgui.Create("DPanel", self)
    layer:SetSize(self:GetWide(), self:GetTall())
    layer:SetZPos(5)
    layer.Paint = function(_, w, h) dim(w, h) end
    self.Dialog, self.Problem = layer, nil
    local box = panel(layer, s, 0, 0, 512, height)
    box:Center()
    box.Paint = function(_, w, h)
        local c = self.Colors
        rect(c.Sidebar, 0, 0, w, h)
        caption(title, f.Name, 28 * s, 39 * s, BW.Config.Palette.White)
        feedback(self, 28 * s, h - 84 * s)
    end
    button(self, box, 28, height - 66, 150, 42, self.Text.Cancel, icons.cancel, function() closeDialog(self) end)
    self:RequestFocus()
    return box
end

local function confirm(self, action, target, id)
    local t, s = self.Text, self.Scale
    local message = string.Interpolate(t.Confirmations[action], { target = fit(target, self.Fonts.Body, 246 * s) })
    local box = dialog(self, t.Confirm, 234)
    local label = panel(box, s, 28, 64, 456, 58)
    local font = self.Fonts.Small
    local first, second = message, ""
    surface.SetFont(font)
    while surface.GetTextSize(first) > 456 * s do
        local left, word = first:match("^(.*) (%S+)$")
        if not left then break end
        first, second = left, word .. " " .. second
    end
    second = fit(second, font, 456 * s)
    label.Paint = function()
        caption(first, font, 0, 14 * s, BW.Config.Palette.White)
        caption(second, font, 0, 40 * s, BW.Config.Palette.White)
    end
    button(self, box, 192, 168, 292, 42, t.Confirm, icons.confirm, function()
        if id then submit(self, action, id) else submit(self, action) end
    end, "primary")
end

local function requestJoin(self, group)
    local id = tostring(group.ID)
    if not group.Locked then return submit(self, "join", id, "") end
    local s, t = self.Scale, self.Text
    local box = dialog(self, fit(group.Label, self.Fonts.Name, 450 * s), 246)
    local entry
    local function send() submit(self, "join", id, entry:GetText()) end
    entry = field(self, box, 28, 72, 456, t.Password, BW.Config.Factions.MaxPasswordBytes, 1, nil, send, true)
    entry:RequestFocus()
    local info = panel(box, s, 28, 120, 456, 26)
    info.Paint = function() caption(t.JoinHint, self.Fonts.Small, 0, 13 * s, self.Colors.Muted) end
    button(self, box, 192, 180, 292, 42, t.Join, icons.join, send, "primary")
end

local function layoutList(self)
    -- Only inline feedback needs space outside the scrolling viewport.
    local status = (self.Request or self.Problem) and not IsValid(self.Dialog)
    local inset = status and 36 or PADDING
    if inset == self.BottomInset then return end
    self.BottomInset = inset
    -- The track and its gap fit inside the right margin, even when scrolling is enabled.
    place(self.List, self.Scale, PADDING, LIST_TOP, self.ContentWidth + 12, self:GetTall() / self.Scale - LIST_TOP - inset)
end

local function scrollPanel(self, parent)
    local list = vgui.Create("DScrollPanel", parent)
    self.List, self.BottomInset = list, 0
    layoutList(self)
    ui.StyleScroll(list, self.Scale)
    return list:GetCanvas()
end

local function stripe(tint, scale, height)
    rect(tint, 0, 2 * scale, 3 * scale, height - 4 * scale)
end

local function toolbar(self, w)
    local h = math.Round(62 * self.Scale)
    rect(self.Colors.Toolbar, 0, 0, w, h)
    rect(self.Colors.RowBorder, 0, h - 1, w, 1)
end

local function section(self, canvas, y, h, title, subtitle, tint, width, x)
    local s, f = self.Scale, self.Fonts
    local card = panel(canvas, s, x or 0, y, width or self.ContentWidth, h)
    card.Paint = function(_, w, height)
        rect(self.Colors.Row, 0, 0, w, height)
        if tint then stripe(tint, s, 62 * s) end
        caption(title, f.Name, PADDING * s, 20 * s, BW.Config.Palette.White)
        caption(subtitle, f.Small, PADDING * s, 42 * s, self.Colors.Muted)
    end
    return card
end

local function playerMenu(self, member)
    if not IsValid(member) then return end
    local t, options = self.Text, DermaMenu()
    if not member:IsBot() then
        options:AddOption(t.Profile, function()
            if not IsValid(member) then return end
            ui.PlayClick()
            member:ShowProfile()
        end):SetIcon("icon16/user.png")
    end
    options:AddOption(t.CopyID, function()
        if not IsValid(member) then return end
        ui.PlayClick()
        local id = member:SteamID()
        SetClipboardText(id)
        local ply = LocalPlayer()
        --- The shared notify module handles local clipboard feedback.
        ---@cast ply BWFactionRowPlayer
        if IsValid(ply) and ply.Notify then
            ply:Notify(BW.NotifyType.Success, string.Interpolate(t.Copied, { id = id }))
        end
    end):SetIcon("icon16/page_copy.png")
    options:Open()
end

local ranks = { leader = 1, officer = 2, member = 3 }

-- A fitted badge reserves its width before the adjacent name is shortened.
local function badge(self, text, tint, fill, image)
    local s, font = self.Scale, self.Fonts.Detail
    local label = fit(text, font, 112 * s)
    local margin = image and 19 * s or 0
    local width = surface.GetTextSize(label) + margin + 16 * s
    local function paint(x, y)
        rect(fill, x, y - 10 * s, width, 20 * s)
        if image then icon(image, x + 7 * s, y, 14 * s) end
        caption(label, font, x + margin + 8 * s, y, tint)
    end
    return width, paint
end

local function memberRow(self, parent, y, member, group)
    local s, f, t, c, ply = self.Scale, self.Fonts, self.Text, self.Colors, LocalPlayer()
    --- The roster module installs permissions for the observer and rank data for each row.
    ---@cast ply BWFactionPlayer
    --- Player levels are optional while the profile is synchronizing.
    ---@cast member BWFactionRowPlayer
    local uid, name = member:UserID(), member:Nick()
    local rank = group and group.Members[uid]
    local width = math.floor(parent:GetWide() / s + 0.5) - 32
    local row = panel(parent, s, 16, y, width, 56)
    row:SetTooltip(t.PlayerHint)
    row.OnMousePressed = function(_, key)
        if key == MOUSE_RIGHT then playerMenu(self, member) end
    end
    avatar(row, member, s, 9, 6, 44)
    local rankName = rank and BW.Config.Text.Factions.Ranks[rank] or BW.Config.Text.Factions.Citizen
    local tint, fill, image = c.Muted, c.Field, nil
    if rank == "leader" then
        tint, fill, image = c.Gold, c.LeaderBadge, icons.leader
    elseif rank == "officer" then
        tint, fill = BW.Config.Palette.LightSky, c.OfficerBadge
    elseif rank == "member" then
        tint, fill = c.Accent, c.MemberBadge
    end
    local badgeW, drawBadge = badge(self, rankName, tint, fill, image)
    local actions = group and self.Context == group.ID and member ~= ply and rank ~= "leader"
    local left, available = 64 * s, (width - (actions and 412 or 192)) * s
    local nick = fit(name, f.Body, available - badgeW - 9 * s)
    local badgeX = left + surface.GetTextSize(nick) + 9 * s
    local background = ui.Transition()
    local cached, cachedRole, details
    row.Paint = function(btn, w, h)
        if not IsValid(member) then return end
        local level = member.GetLevel and member:GetLevel() or BW.Config.Text.HUD.Loading
        local role = BW.RoleID(member)
        if level ~= cached or role ~= cachedRole then
            cached, cachedRole = level, role
            details = fit(string.Interpolate(t.PlayerInfo, { level = level, role = role }), f.Detail, available)
        end
        rect(background(btn:IsHovered() and c.RowBorder or c.Hover), 0, 0, w, h)
        caption(nick, f.Body, left, 17 * s, BW.Config.Palette.White)
        drawBadge(badgeX, 17 * s)
        caption(details, f.Detail, left, 38 * s, c.Muted)
    end
    if member == ply then return end
    local id = tostring(uid)
    if not group then
        if ply:HasFactionPermission("Invite") then
            button(self, row, width - 114, 11, 104, 34, t.Invite, icons.invite, function()
                submit(self, "invite", id)
            end, "primary")
        end
        return
    end
    if self.Context ~= group.ID or rank == "leader" then return end
    local leader = ply:GetFactionRank() == "leader"
    if leader then
        local promote = rank == "member"
        local arrow = promote and icons.promote or icons.demote
        button(self, row, width - 338, 11, 102, 34, promote and t.Promote or t.Demote, arrow, function()
            submit(self, promote and "promote" or "demote", id)
        end)
        button(self, row, width - 228, 11, 134, 34, t.Transfer, icons.leader, function()
            confirm(self, "transfer", name, id)
        end, "leader")
    end
    if ply:HasFactionPermission("Kick") and (leader or rank == "member") then
        button(self, row, width - 86, 11, 76, 34, t.Kick, icons.kick, function()
            confirm(self, "kick", name, id)
        end, "danger")
    end
end

local function sortedMembers(group, citizens)
    local members = group and group:GetOnlineMembers() or citizens
    for i = #members, 1, -1 do
        if BW.IsHidden(members[i]) then table.remove(members, i) end
    end
    table.sort(members, function(a, b)
        local left = group and ranks[group.Members[a:UserID()]] or 0
        local right = group and ranks[group.Members[b:UserID()]] or 0
        if left ~= right then return left < right end
        return a:Nick() < b:Nick()
    end)
    return members
end

local function memberHeight(group, members)
    return math.max(1, #members) * 62 + (group and group.Reserved > 0 and 24 or 0)
end

local function rows(self, parent, y, group, members)
    for _, member in ipairs(members) do
        memberRow(self, parent, y, member, group)
        y = y + 62
    end
    local function note(label)
        local view = panel(parent, self.Scale, 18, y, parent:GetWide() / self.Scale - 36, 24)
        view.Paint = function(_, _, h) caption(label, self.Fonts.Small, 0, h / 2, self.Colors.Muted) end
    end
    if #members == 0 then
        note(self.Text.NoPlayers)
        y = y + 62
    end
    if group and group.Reserved > 0 then
        note(string.Interpolate(self.Text.Reserved, { count = group.Reserved }))
    end
end

local function leaderName(self, group)
    local leader = group:GetLeader()
    return IsValid(leader) and not BW.IsHidden(leader) and leader:Nick() or self.Text.Offline
end

local function accessLabel(self, group)
    return group.Locked and self.Text.PrivateAccess or self.Text.PublicAccess
end

local function groupCard(self, canvas, id, group, citizens, relayout)
    local s, t, f, c = self.Scale, self.Text, self.Fonts, self.Colors
    local own = self.Context == id
    local mine = own and group ~= nil
    local color = group and group.Color or team.GetColor(BW.Config.Factions.CitizenTeam)
    local width = self.ContentWidth
    local actionX = width - 126
    local firstActionX = mine and actionX - 100 or actionX
    -- Anchor the counter and its meter to the first action actually present in this row.
    local capacityX = (firstActionX - 16 - 100) * s
    local wide = width >= 980
    local maxText = capacityX - (wide and 272 or 60) * s
    local badgeW, drawBadge = 0, nil
    if mine then badgeW, drawBadge = badge(self, t.Own, c.Accent, c.MemberBadge) end
    local lockW = group and group.Locked and 24 * s or 0
    local label = fit(group and group.Label or t.Citizens, f.Name, maxText - lockW - badgeW - 8 * s)
    local lockX = 52 * s + surface.GetTextSize(label)
    local subtitle = group and string.Interpolate(t.Leader, { player = leaderName(self, group) }) or t.CitizenHint
    subtitle = fit(subtitle, f.Small, maxText)
    local access = group and fit(accessLabel(self, group), f.Small, wide and 196 * s or maxText)
    local occupancy = group and capacity(self, group) or string.Interpolate(t.Unlimited, { count = #citizens })
    local fill = group and math.min(1, count(group) / BW.Config.Factions.MaxMembers) or 1
    local card = panel(canvas, s, 0, 0, width, 68)
    local header = ui.Button(card)
    local background = ui.Transition()
    place(header, s, 0, 0, width, 68)
    header.Paint = function(btn, w, h)
        local normal, hover = c.Row, c.Hover
        if mine then normal, hover = c.OwnFaction, c.OwnFactionHover end
        local fillColor = background(btn:IsHovered() and hover or normal)
        rect(fillColor, 0, 0, w, h)
        stripe(color, s, h)
        icon(self.Expanded[id] and icons.collapse or icons.expand, 14 * s, h / 2, 16 * s)
        caption(label, f.Name, 44 * s, 22 * s, BW.Config.Palette.White)
        if lockW > 0 then icon(icons.lock, lockX, 22 * s, 16 * s) end
        if drawBadge then drawBadge(lockX + lockW, 22 * s) end
        caption(not wide and self.Expanded[id] and access or subtitle, f.Small, 44 * s, 46 * s, c.Muted)
        caption(occupancy, f.Small, capacityX + 100 * s, group and 24 * s or h / 2, c.Muted, TEXT_ALIGN_RIGHT)
        if group then
            if wide then caption(access, f.Small, capacityX - 212 * s, h / 2, c.Muted) end
            rect(c.Border, capacityX, 43 * s, 100 * s, 4 * s)
            if fill > 0 then rect(color, capacityX, 43 * s, math.max(1, 100 * s * fill), 4 * s) end
        end
        return true
    end
    local labelAction, image, action
    if mine then
        button(self, header, firstActionX, 16, 92, 36, t.LeaveShort, icons.leave, function()
            confirm(self, "leave", group.Name)
        end, "danger")
        labelAction, image = t.Mine, icons.manage
        action = function() self.Window:Select("factions.manage") end
    elseif own then
        labelAction, image = t.Current, icons.current
    elseif not group then
        labelAction, image = t.Join, icons.join
        action = function() confirm(self, "leave", self.Current.Name) end
    elseif self.Context ~= 0 then
        labelAction, image = t.Joined, icons.joined
    elseif fill >= 1 then
        labelAction, image = t.Full, icons.full
    else
        labelAction, image = t.Join, icons.join
        action = function() requestJoin(self, group) end
    end
    local btn = button(self, header, actionX, 16, 110, 36, labelAction, image, action, action and "primary" or "status")
    if labelAction == t.Joined then btn:SetTooltip(t.LeaveFirst) end

    local details
    local function expand(show, animate)
        if show and not details then
            local members = sortedMembers(group, citizens)
            local height = 16 + memberHeight(group, members)
            details = panel(card, s, 0, 68, width, height)
            details.Paint = function(_, w, h) rect(c.Row, 0, 0, w, h) end
            rows(self, details, 10, group, members)
        end
        if not details then return end
        local target = header:GetTall() + (show and details:GetTall() or 0)
        if not animate then
            card:SetTall(target)
            return
        end
        -- Clip the existing rows while resizing. Reversing a click starts at the current height.
        card:Stop()
        details:SetVisible(true)
        card:SizeTo(-1, target, 0.18, 0, -1, function()
            if IsValid(details) then details:SetVisible(show) end
        end)
    end
    header.DoClick = function()
        if self.Request then return end
        ui.PlayClick()
        self.Expanded[id] = not self.Expanded[id]
        expand(self.Expanded[id], true)
    end
    expand(self.Expanded[id] == true, false)
    card.OnSizeChanged = relayout
    return card
end

-- Match the same Latin and Cyrillic letters as the server's faction name check.
local function fold(value)
    return (value:lower():gsub("\208[\129\144-\175]", function(letter)
        local code = utf8.codepoint(letter)
        return utf8.char(code == 1025 and 1105 or code + 32)
    end))
end

local function createShortcut(self, page)
    local s, c = self.Scale, self.Colors
    local btn = ui.Button(page)
    local diameter = 2 * math.Round(SHORTCUT * s / 2)
    local inset = math.Round(PADDING * s) + diameter
    btn:SetSize(diameter, diameter)
    btn:SetPos(page:GetWide() - inset, page:GetTall() - inset)
    btn:SetZPos(1)
    btn:SetTooltip(self.Text.Title)
    btn.OnMouseWheeled = function(_, delta) return self.List:OnMouseWheeled(delta) end
    local background = ui.Transition()
    btn.Paint = function(ctrl, w, h)
        local hot = ctrl:IsHovered() and not self.Request
        draw.RoundedBox(w / 2, 0, 0, w, h, background(hot and c.Active or c.Accent))
        caption(self.Text.CreateSymbol, self.Fonts.Symbol, w / 2, h / 2 - 2 * s, c.Field, TEXT_ALIGN_CENTER)
        return true
    end
    btn.DoClick = function()
        if self.Context == 0 and self.Window:Select("factions.manage") then ui.PlayClick() end
    end
end

local function roster(self, page, scroll)
    local s, t, c, f = self.Scale, self.Text, self.Colors, self.Fonts
    local registry = BW.Loader.Modules.factions
    --- The shared registry owns all visible faction snapshots.
    ---@cast registry BWFactions
    local ids, citizens, names = { 0 }, {}, { [0] = { t.Citizens } }
    for id, group in pairs(registry.Groups) do
        ids[#ids + 1] = id
        names[id] = { group.Label }
    end
    for _, member in player.Iterator() do
        --- Every connected player has the roster's membership reader.
        ---@cast member BWFactionPlayer
        if IsValid(member) and not BW.IsHidden(member) then
            local id = member:GetFactionID() or 0
            if id == 0 then citizens[#citizens + 1] = member end
            if names[id] then table.insert(names[id], member:Nick()) end
        end
    end
    local max = BW.Config.Factions.MaxMembers
    table.sort(ids, function(a, b)
        if a == b then return false end
        if a == 0 or b == 0 then return a == 0 end
        if a == self.Context or b == self.Context then return a == self.Context end
        local left, right = registry.Groups[a], registry.Groups[b]
        local l, r = count(left), count(right)
        if (l >= max) ~= (r >= max) then return l < max end
        if l ~= r then return l > r end
        return left.Name:lower() < right.Name:lower()
    end)

    -- Only the stack contributes to scroll height. Hidden results keep their expanded controls.
    local canvas = scrollPanel(self, page)
    local stack = panel(canvas, s, 0, 0, self.ContentWidth, 0)
    -- Let the last action scroll clear of the floating button without shortening the viewport.
    local tail = self.Context == 0 and math.Round((SHORTCUT + GAP) * s) or 0
    local cards, visible, counter = {}, {}, ""
    local function relayout()
        local y = 0
        for _, card in ipairs(visible) do
            card:SetY(y)
            y = y + card:GetTall() + math.Round(6 * s)
        end
        stack:SetTall(y + tail)
        self.List:InvalidateLayout(true)
    end
    for _, id in ipairs(ids) do
        local group = registry.Groups[id]
        cards[id] = {
            panel = groupCard(self, stack, id, group, citizens, relayout),
            search = fold(table.concat(names[id], "\n")),
            open = not group or not group.Locked,
            free = not group or count(group) < max
        }
    end
    local function applyFilter(offset)
        local query = fold(string.Trim(self.Query))
        visible = {}
        for _, id in ipairs(ids) do
            local card = cards[id]
            local match = (self.Filter == "all" or card[self.Filter])
                and (query == "" or card.search:find(query, 1, true) ~= nil)
            card.panel:SetVisible(match)
            if match then visible[#visible + 1] = card.panel end
        end
        counter = string.Interpolate(t.Showing, { visible = #visible, total = #ids })
        relayout()
        self.List:GetVBar():SetScroll(offset)
    end

    page.Paint = function(_, w)
        toolbar(self, w)
        caption(counter, f.Small, w - PADDING * s, 31 * s, c.Muted, TEXT_ALIGN_RIGHT)
        if #visible == 0 then
            caption(t.NoMatches, f.Body, w / 2, (LIST_TOP + 44) * s, c.Muted, TEXT_ALIGN_CENTER)
        end
    end
    local width = math.min(460, math.floor(self.ContentWidth * 0.41))
    local hint = fit(t.Search, f.Body, (width - 48) * s)
    local search, frame = field(self, page, PADDING, 9, width, hint, 96, 1, function(value)
        self.Query = value
        applyFilter(0)
    end, function() self:RequestFocus() end)
    search:SetWide(math.Round((width - 46) * s))
    search:SetText(self.Query)
    self.Search = search
    frame.PaintOver = function(_, w, h) icon(icons.search, w - 28 * s, h / 2, 16 * s) end

    local function filter(key, label, x)
        local btn = ui.Button(page)
        place(btn, s, x, 12, 82, 38)
        local drawLabel = buttonLabel(self, btn, icons[key], label, f.ButtonSmall)
        btn.Paint = function(control, w, h)
            local active = self.Filter == key
            if active or control:IsHovered() then rect(active and c.Selected or c.Hover, 0, 0, w, h) end
            drawLabel(active and c.Accent or (control:IsHovered() and BW.Config.Palette.White or c.Muted))
            return true
        end
        btn.DoClick = function()
            if key == self.Filter then return end
            ui.PlayClick()
            self.Filter = key
            applyFilter(0)
        end
    end
    filter("all", t.FilterAll, width + 34)
    filter("open", t.Open, width + 122)
    filter("free", t.FilterFree, width + 210)
    if self.Context == 0 then createShortcut(self, page) end
    applyFilter(scroll)
end

-- Preview the exact RGB value sent on creation, including the first random choice.
local function editor(self, canvas, y, group, x)
    local s, f, t, c, cfg = self.Scale, self.Fonts, self.Text, self.Colors, BW.Config.Factions
    local subtitle = group and t.SettingsHint or string.Interpolate(t.Subtitle, { max = cfg.MaxMembers })
    local width = self.ContentWidth - (x or 0)
    local inner = width - 2 * PADDING
    local side = math.max(220, math.Round(inner * 0.3))
    local main = inner - side - GAP
    local right = PADDING + main + GAP
    local height = group and 418 or math.Clamp(self:GetTall() / s - LIST_TOP - PADDING, 418, 542)
    local extra = height - 418
    local box = section(self, canvas, y, height, group and t.Settings or t.Details, subtitle, nil, width, x)
    local name, tag, password, selected, invalid, updating
    local function save()
        if invalid then return problem(self, t.BadColor) end
        local value = string.Trim(name:GetText()):gsub(" +", " ")
        local short = string.Trim(tag:GetText())
        local n, k = utf8.len(value) or 0, utf8.len(short) or 0
        if n < cfg.MinNameLength or n > cfg.MaxNameLength then
            return problem(self, string.Interpolate(BW.Config.Text.Factions.InvalidName, {
                min = cfg.MinNameLength, max = cfg.MaxNameLength
            }))
        end
        if short ~= "" and short ~= "-" and (k < cfg.MinTagLength or k > cfg.MaxTagLength or short:find("%s")) then
            return problem(self, string.Interpolate(t.InvalidTag, { min = cfg.MinTagLength, max = cfg.MaxTagLength }))
        end
        local secret = password:GetText()
        if secret ~= "" and (#secret < cfg.MinPasswordBytes or #secret > cfg.MaxPasswordBytes or not secret:find("%S")) then
            return problem(self, string.Interpolate(BW.Config.Text.Factions.InvalidPassword, {
                min = cfg.MinPasswordBytes, max = cfg.MaxPasswordBytes
            }))
        end
        submit(self, group and "edit" or "create", value, short, secret, selected and hex(selected) or "")
    end
    name = field(self, box, PADDING, 66, main, t.Name, cfg.MaxNameLength, 1, nil, save)
    local hint = string.Interpolate(t.TagHint, { min = cfg.MinTagLength, max = cfg.MaxTagLength })
    tag = field(self, box, right, 66, side, hint, cfg.MaxTagLength, 2, nil, save)
    password = field(self, box, PADDING, 120, inner, group and t.NewPassword or t.PasswordHint,
        cfg.MaxPasswordBytes, 3, nil, save, true)
    if group then
        name:SetText(group.Name)
        tag:SetText(group.Tag)
    end
    local label = panel(box, s, PADDING, 172, inner, 26)
    label.Paint = function(_, _, h) caption(t.Color, f.Small, 0, h / 2, c.Muted) end
    local mixer = vgui.Create("DColorMixer", box)
    place(mixer, s, PADDING, 202, main, 136 + extra)
    mixer:SetPalette(false)
    mixer:SetWangs(false)
    mixer:SetAlphaBar(false)
    local function setColor(color)
        updating = true
        mixer:SetColor(Color(color.r, color.g, color.b))
        updating = false
    end
    local function changed(value)
        if updating then return end
        local r, g, b = value:match("^#?(%x%x)(%x%x)(%x%x)$")
        invalid = not r
        if not r then return end
        selected = Color(tonumber(r, 16) or 0, tonumber(g, 16) or 0, tonumber(b, 16) or 0)
        setColor(selected)
    end
    local code = field(self, box, right, 202, side, t.Hex, 7, 4, changed, save)
    local function preview(color)
        updating, invalid = true, false
        code:SetText(hex(color))
        updating = false
    end
    mixer.ValueChanged = function(_, color)
        if updating then return end
        selected = Color(math.Round(color.r), math.Round(color.g), math.Round(color.b))
        preview(selected)
    end
    local function randomize()
        selected = Color(math.random(0, 255), math.random(0, 255), math.random(0, 255))
        self.Problem = nil
        setColor(selected)
        preview(selected)
    end
    local initial = group and group.Color
    if initial then
        setColor(initial)
        preview(initial)
    else
        randomize()
    end
    local swatch = panel(box, s, right, 254, side, group and 84 or 32 + extra)
    swatch.Paint = function(_, w, h)
        rect(selected or initial, 0, 0, w, h)
    end
    if not group then button(self, box, right, 294 + extra, side, 44, t.Random, icons.random, randomize) end
    local actionWidth = group and group.Locked and (inner - GAP) / 2 or inner
    button(self, box, PADDING, 356 + extra, actionWidth, 44, group and t.Save or t.Submit,
        group and icons.save or icons.create, save, "primary")
    if group and group.Locked then
        button(self, box, PADDING + actionWidth + GAP, 356, actionWidth, 44, t.Unlock, icons.open, function()
            confirm(self, "open", group.Name)
        end, "danger")
    end
end

local function manage(self, page, group, scroll)
    local t, s, c = self.Text, self.Scale, self.Colors
    local canvas = scrollPanel(self, page)
    page.Paint = function(_, w)
        toolbar(self, w)
        caption(group and t.Personal or t.Title, self.Fonts.Title, PADDING * s, 31 * s, BW.Config.Palette.White)
    end
    if not group then
        editor(self, canvas, 0)
        self.List:InvalidateLayout(true)
        return
    end
    local leader = group.Members[LocalPlayer():UserID()] == "leader"
    local summary = string.Interpolate(t.Summary, {
        members = capacity(self, group), access = accessLabel(self, group)
    })
    local split = leader and self.ContentWidth >= 1424
    local width = split and (self.ContentWidth - GAP) / 2 or self.ContentWidth
    local inner = width - 2 * PADDING
    local half = (inner - GAP) / 2
    local right = PADDING + half + GAP
    local settingsHeight = 210
    local hero = section(self, canvas, 0, settingsHeight, fit(group.Label, self.Fonts.Name, inner * s),
        fit(summary, self.Fonts.Small, inner * s), group.Color, width)
    button(self, hero, PADDING, 60, half, 38, t.Leave, icons.leave, function() confirm(self, "leave", group.Name) end)
    if leader then
        button(self, hero, right, 60, half, 38, t.Disband, icons.disband, function()
            confirm(self, "disband", group.Name)
        end, "danger")
    else
        local note = panel(hero, s, right, 60, half, 38)
        local hint = fit(t.LeaderOnly, self.Fonts.Small, half * s)
        if hint ~= t.LeaderOnly then note:SetTooltip(t.LeaderOnly) end
        note.Paint = function(_, _, h) caption(hint, self.Fonts.Small, 0, h / 2, c.Muted) end
    end
    local cell = (inner - 2 * GAP) / 3
    local middle, last = PADDING + cell + GAP, PADDING + 2 * (cell + GAP)
    local function damage(x, title, key, enabled)
        local value = string.Interpolate(t.Toggle, { label = title, state = enabled and t.Yes or t.No })
        button(self, hero, x, 114, cell, 34, value, icons[key], leader and function()
            submit(self, "damage", key, enabled and "off" or "on")
        end, enabled and "enabled" or nil)
    end
    damage(PADDING, t.Players, "players", group.PlayerDamage)
    damage(middle, t.Objects, "objects", group.ObjectDamage)
    local function preference(x, y, title, image, key, hint)
        local setting = GetConVar(key)
        if not setting then return end
        local on = string.Interpolate(t.Toggle, { label = title, state = t.Yes })
        local off = string.Interpolate(t.Toggle, { label = title, state = t.No })
        local btn = button(self, hero, x, y, cell, 34, function() return setting:GetBool() and on or off end, image,
            function() setting:SetBool(not setting:GetBool()) end,
            function() return setting:GetBool() and "enabled" or "neutral" end)
        if hint then btn:SetTooltip(hint) end
    end
    preference(last, 114, t.Highlight, icons.highlight, "bw_faction_highlight")
    preference(PADDING, 158, t.Nametags, icons.nametags, "bw_faction_nametags")
    preference(middle, 158, t.ThroughWalls, icons.walls, "bw_faction_through_walls", BW.Config.Text.Factions.ThroughWallsHelp)
    preference(last, 158, t.Allies, icons.allies, "bw_faction_hud")
    local members = sortedMembers(group)
    local rosterY = settingsHeight + GAP
    local height = 68 + memberHeight(group, members)
    local people = section(self, canvas, rosterY, height, t.Roster,
        string.Interpolate(t.Members, { count = #members }), nil, width)
    rows(self, people, 58, group, members)
    if leader then editor(self, canvas, split and 0 or rosterY + height + GAP, group, split and width + GAP or nil) end
    self.List:InvalidateLayout(true)
    self.List:GetVBar():SetScroll(scroll)
end

local function rebuild(self)
    local ply = LocalPlayer()
    --- The active registry exposes the local player's current faction.
    ---@cast ply BWFactionPlayer
    local group = ply:GetFaction()
    local id = group and group.ID or 0
    self.Dirty, self.PlayerCount = false, player.GetCount()
    if self.Context ~= id then
        self.Context, self.Problem, self.ResetScroll = id, nil, true
        self.Expanded[id] = true
        if IsValid(self.Dialog) then closeDialog(self) end
    end
    -- Ignore unrelated deltas while editing. Only a new snapshot of our faction can change this tab.
    if self.Mine and self.WasMine and self.Current == group and IsValid(self.Page) then return end
    self.Current, self.WasMine = group, self.Mine
    local scroll = not self.ResetScroll and IsValid(self.List) and self.List:GetVBar():GetScroll() or 0
    local caret = IsValid(self.Search) and self.Search:HasFocus() and self.Search:GetCaretPos()
    self.Search = nil
    self.ResetScroll = false
    if IsValid(self.Page) then self.Page:Remove() end
    local page = panel(self, self.Scale, 0, 0, self:GetWide() / self.Scale, self:GetTall() / self.Scale)
    self.Page = page
    if self.Mine then manage(self, page, group, scroll) else roster(self, page, scroll) end
    if caret and self.Search and not IsValid(self.Dialog) then
        self.Search:RequestFocus()
        self.Search:SetCaretPos(caret)
    end
end

--- The remaining methods belong to the registered faction page.
---@diagnostic enable: inject-field

--- Initializes state shared by the two faction sections. Client only. Returns nothing.
function PANEL:Init()
    self.Text, self.Colors = BW.Config.Text.Factions.Menu, BW.Config.Colors.Menu
    self.Expanded, self.Filter, self.Query = {}, "all", ""
    self.NextAction, self.Context = 0, -1
    self:SetPaintBackgroundEnabled(false)
end

--- Activates either the public list or the editor inside the shared window. Client only. Returns nothing.
---@param window BWMenu # Common window that controls the active section and font scale.
---@param mine boolean # True for management, false for the faction browser.
function PANEL:Activate(window, mine)
    self.Window, self.Scale, self.Fonts = window, window.Scale, window.Fonts
    self.ContentWidth = self:GetWide() / self.Scale - 2 * PADDING
    self.Mine, self.Problem, self.ResetScroll = mine, nil, true
    rebuild(self)
end

--- Keeps an unfinished request or confirmation attached to its original page. Client only.
---@return boolean allowed # False while awaiting the server or while a modal has focus.
function PANEL:CanSwitchSection()
    return not self.Request and not IsValid(self.Dialog)
end

--- Closes a nested prompt before dismissing the window. Client only.
---@return boolean handled # True after dismissing a dialog, false to close the menu.
function PANEL:OnMenuBack()
    if not IsValid(self.Dialog) or self.Request then return false end
    closeDialog(self)
    return true
end

--- Handles a matching server reply or a local timeout. Client only. Returns nothing.
---@param message string # Localized error to retain alongside the input, or an empty string after success.
function PANEL:Result(message)
    self.Request = nil
    if message ~= "" then return problem(self, message) end
    ui.PlayResult(true)
    closeDialog(self)
    if self.LastAction == "leave" or self.LastAction == "disband" then
        self.Window:Select("factions")
    end
    self.Dirty = true
end

--- Draws feedback in the reserved space below the scroll area. Client only. Returns nothing.
---@param _ number # Available content width in pixels.
---@param h number # Available content height in pixels.
function PANEL:Paint(_, h)
    if not IsValid(self.Dialog) then feedback(self, PADDING * self.Scale, h - 19 * self.Scale) end
end

--- Coalesces incoming snapshots and handles pending requests. Client only. Returns nothing.
function PANEL:Think()
    if not IsValid(LocalPlayer()) then return end
    if self.Request and RealTime() >= self.Deadline then self:Result(self.Text.Timeout) end
    local admin = BW.Loader.Modules.admin
    local hidden = admin and admin.Hidden
    if self.Dirty or self.PlayerCount ~= player.GetCount() or self.Hidden ~= hidden then
        self.Hidden = hidden
        rebuild(self)
    end
    layoutList(self)
end

vgui.Register("BWFactionMenu", PANEL, "EditablePanel")
