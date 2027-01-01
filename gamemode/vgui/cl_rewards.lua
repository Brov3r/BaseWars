---@class BWRewardButton : DButton # Form action with a page-specific appearance and submission handler.
---@field Caption string # Visible button label, updated when the selected role changes.
---@field Paint fun(self: BWRewardButton, w: number, h: number): boolean # Draws the button in its current availability state.
---@field DoClick fun(self: BWRewardButton) # Checks for pending requests before running the action.

---@class BWRewardEntry : DTextEntry # Reward form field with a custom hint and keyboard submission.
---@field OnEnter fun(self: BWRewardEntry) # Submits the active form when no request is pending.
---@field Paint fun(self: BWRewardEntry, w: number, h: number): boolean # Draws the placeholder and native editable text.

---@class BWRewardsPage : EditablePanel # Shared F4 page for promo codes, referrals and administration.
---@field Send fun(self: BWRewardsPage, action: string, args?: table) # Sends the current form through the client module.
---@field Request? integer # Sequence number of the only pending request for this page.
---@field Action? string # Current operation, cleared after its response.
---@field Deadline number # Real time in seconds after which the pending request expires.
---@field DueAt? number # Local estimate for one server check when the playtime interval ends.
---@field Section string # Selected menu tab ID.
---@field Fonts table # Scaled menu fonts for this window.
---@field Scale number # Layout multiplier for the current display.
---@field Width number # Width of the padded content area in layout units.
---@field Text table # Localized reward labels and feedback.
---@field Body DPanel # Replaceable content under the active tab.
---@field Canvas Panel # Scrollable area for the current form or listing.
---@field Header BWMenuSurface # Fixed toolbar containing the current page actions.
---@field List? table # Last authorized page of promo codes, absent until requested.
---@field Editing? boolean # Whether Escape should return to the admin list.
---@field Message? string # Fitted feedback for the fixed footer.
---@field Success? boolean # Whether to use the positive feedback color.
local PANEL = {}
local ui = BW.MenuUI
local rect, caption, place = ui.Rect, ui.Caption, ui.Place
local icons = {
    promo = Material("icon16/key.png", "smooth"),
    invite = Material("icon16/user_add.png", "smooth"),
    admin = Material("icon16/shield.png", "smooth")
}

local function feedback(self, ok, message)
    self.Success = ok
    self.Message = ui.Fit(message, self.Fonts.Small, self:GetWide() - 36 * self.Scale)
    self:SetTooltip(message ~= self.Message and message or nil)
end

local function layout(self, title, image)
    if IsValid(self.Body) then self.Body:Remove() end
    local s, f, c = self.Scale, self.Fonts, BW.Config.Colors.Menu
    local w, h = self:GetWide() / s, self:GetTall() / s
    self.Body = ui.Panel(self, s, 0, 0, w, h - 38)
    self.Header = ui.Panel(self.Body, s, 0, 0, w, 56)
    self.Header.Paint = function(_, wide, tall)
        rect(c.Toolbar, 0, 0, wide, tall)
        rect(c.RowBorder, 0, tall - 1, wide, 1)
        ui.Icon(image, 18 * s, tall / 2, 16 * s)
        caption(title, f.Name, 44 * s, tall / 2, BW.Config.Palette.White)
    end
    local list = vgui.Create("DScrollPanel", self.Body)
    place(list, s, 18, 68, w - 24, h - 106)
    ui.StyleScroll(list, s)
    self.Canvas = list:GetCanvas()
    self.Width = w - 36
    self.Message, self.Editing, self.DueAt = nil, false, nil
    self:SetTooltip(nil)
end

local function card(self, y, height)
    local view = ui.Panel(self.Canvas, self.Scale, 0, y, self.Width, height)
    view.Paint = function(_, w, h) rect(BW.Config.Colors.Menu.Row, 0, 0, w, h) end
    return view
end

local function label(self, parent, x, y, w, value, font, color, align)
    local s = self.Scale
    local line = ui.Panel(parent, s, x, y - 14, w, 28)
    local fitted = ui.Fit(value, font, w * s)
    if value ~= fitted then line:SetTooltip(value) end
    line.Paint = function(_, wide, h)
        caption(fitted, font, align == TEXT_ALIGN_RIGHT and wide or 0, h / 2, color, align)
    end
    return fitted
end

local function button(self, parent, x, y, w, title, action, style)
    local btn, c, f = ui.Button(parent), BW.Config.Colors.Menu, self.Fonts
    --- Reward buttons share the same request lock and animated feedback.
    ---@cast btn BWRewardButton
    local tint = ui.Transition()
    btn.Caption = title
    place(btn, self.Scale, x, y, w, 38)
    btn.Paint = function(control, wide, tall)
        local hot = control:IsHovered() and not self.Request
        local fill, ink = hot and c.Border or c.Control, BW.Config.Palette.White
        if style == "danger" then
            fill, ink = hot and c.DangerHover or c.Danger, BW.Config.Palette.LightRed
        elseif style == "primary" then
            fill, ink = hot and c.Active or c.Accent, c.Field
        end
        if self.Request then fill, ink = c.Control, c.Muted end
        rect(tint(fill), 0, 0, wide, tall)
        caption(control.Caption, f.ButtonSmall, wide / 2, tall / 2, ink, TEXT_ALIGN_CENTER)
        return true
    end
    btn.DoClick = function()
        if self.Request then return end
        ui.PlayClick()
        action()
    end
    return btn
end

local function field(self, parent, x, y, w, hint, value, limit, enter)
    local s, c, f = self.Scale, BW.Config.Colors.Menu, self.Fonts
    local frame = ui.Panel(parent, s, x, y, w, 38)
    local box = vgui.Create("DTextEntry", frame)
    --- This entry handles the form's submit action and placeholder text.
    ---@cast box BWRewardEntry
    place(box, s, 9, 2, w - 18, 34)
    box:SetDrawLanguageID(false)
    box:SetMaximumCharCount(limit)
    box:SetFont(f.ButtonSmall)
    box:SetText(tostring(value or ""))
    box.OnEnter = function() if enter and not self.Request then enter() end end
    frame.Paint = function(_, wide, tall)
        rect(c.Field, 0, 0, wide, tall)
        if box:HasFocus() then rect(c.Accent, 0, tall - 2, wide, 2) end
    end
    box.Paint = function(entry, _, tall)
        if not entry:HasFocus() and entry:GetText() == "" then caption(hint, f.ButtonSmall, 0, tall / 2, c.Muted) end
        entry:DrawTextEntryText(BW.Config.Palette.White, c.Selected, c.Accent)
        return true
    end
    return box
end

local function codeForm(self, y, referral)
    local t, f, c = self.Text, self.Fonts, BW.Config.Colors.Menu
    local w, view = self.Width, card(self, y, 150)
    local title = referral and t.Invite.Enter or t.Enter
    label(self, view, 18, 29, w - 36, title, f.Name, BW.Config.Palette.White)
    label(self, view, 18, 61, w - 36, referral and t.Invite.Rule or t.PromoHint, f.Small, c.Muted)
    local input
    local function submit()
        local code = string.Trim(input:GetText()):upper()
        if #code < 3 or #code > 24 or not code:match("^[A-Z0-9_%-]+$") then return feedback(self, false, t.Format) end
        self:Send(referral and "link" or "redeem", { code })
    end
    input = field(self, view, 18, 92, w - 198, t.Manage.Code, "", 24, submit)
    button(self, view, w - 168, 92, 150, referral and t.Apply or t.Redeem, submit, "primary")
end

local function invite(self, data)
    local t, f, c = self.Text.Invite, self.Fonts, BW.Config.Colors.Menu
    local cfg = BW.Config.Rewards.Referrals
    layout(self, self.Text.Referral, icons.invite)
    local w = self.Width
    button(self, self.Header, w - 100, 9, 118, self.Text.Refresh, function() self:Send("info") end)
    if not data then return end
    local view = card(self, 0, 202)
    local split = w * 0.4
    label(self, view, 18, 27, split - 26, t.Own, f.Label, c.Muted)
    label(self, view, split, 27, w - split - 18, string.Interpolate(t.Stats, data), f.Label, c.Muted, TEXT_ALIGN_RIGHT)
    label(self, view, 18, 75, w - 210, data.code, f.Symbol, c.Accent)
    button(self, view, w - 168, 56, 150, t.Copy, function()
        SetClipboardText(data.code)
        feedback(self, true, t.Copied)
    end)
    local _, inviter = BW.ReferralReward("Inviter")
    local _, guest = BW.ReferralReward("Guest")
    local hint = string.Interpolate(t.Hint, { minutes = math.Round(cfg.RequiredSeconds / 60, 1) })
    label(self, view, 18, 118, w - 36, hint, f.Small, c.Muted)
    label(self, view, 18, 146, w - 36, string.Interpolate(t.Inviter, { rewards = inviter }), f.Small, BW.Config.Palette.White)
    label(self, view, 18, 174, w - 36, string.Interpolate(t.Guest, { rewards = guest }), f.Small, BW.Config.Palette.White)
    if not data.linked then return codeForm(self, 214, true) end
    local progress = card(self, 214, 92)
    local started = RealTime() - data.played
    if not data.completed and data.played < data.required then self.DueAt = started + data.required end
    local title = t.Paid
    local values = { required = math.Round(data.required / 60, 1) }
    progress.Paint = function(_, wide, tall)
        local s = self.Scale
        local elapsed = math.min(data.required, RealTime() - started)
        local share = data.completed and 1 or elapsed / math.max(1, data.required)
        local minutes = math.floor(elapsed / 60)
        if not data.completed and minutes ~= values.played then
            values.played = minutes
            title = string.Interpolate(t.Progress, values)
        end
        rect(c.Row, 0, 0, wide, tall)
        caption(title, f.Body, 18 * s, 30 * s, BW.Config.Palette.White)
        rect(c.RowBorder, 18 * s, 60 * s, wide - 36 * s, 6 * s)
        rect(c.Accent, 18 * s, 60 * s, (wide - 36 * s) * share, 6 * s)
    end
end

local listing

local function editor(self, row)
    local t, f, c = self.Text.Manage, self.Fonts, BW.Config.Colors.Menu
    layout(self, row and t.Edit or t.New, icons.admin)
    self.Editing = true
    local w = self.Width
    local view, unit = card(self, 0, 94), (w - 72) / 4
    local function setting(i, title, value, hint)
        local x = 18 + (i - 1) * (unit + 12)
        label(self, view, x, 22, unit, title, f.Detail, c.Muted)
        return field(self, view, x, 40, unit, hint or "", value, i == 1 and 24 or 10)
    end
    local code
    if row then
        label(self, view, 18, 22, unit, t.Code, f.Detail, c.Muted)
        label(self, view, 18, 58, unit, row.code, f.Body, c.Accent)
    else
        code = setting(1, t.Code, "")
        code:SetTooltip(self.Text.Format)
    end
    local cap = setting(2, t.Total, row and row.cap or 0)
    local per = setting(3, t.PerPlayer, row and row.per_player or 1)
    local hours = setting(4, t.Hours, row and "" or 0, row and t.Unchanged)
    local inputs, types, role = {}, BW.Config.Rewards.PromoCodes.Types, ""
    if row then
        local details = card(self, 106, 92)
        label(self, details, 18, 28, w - 36, row.rewards, f.ButtonSmall, BW.Config.Palette.White)
        label(self, details, 18, 62, w - 36, t.Fixed, f.Small, c.Muted)
    else
        local grid = card(self, 106, 58 + 76 * math.ceil(#types / 3))
        local col = (w - 60) / 3
        local cosmetics = BW.Config.Cosmetics
        local canAssign = BW.HasAccess(LocalPlayer(), "roles.assign", false)
        label(self, grid, 18, 25, w - 36, t.Rewards, f.Name, BW.Config.Palette.White)
        for i, spec in ipairs(types) do
            local x, y = 18 + ((i - 1) % 3) * (col + 12), 55 + math.floor((i - 1) / 3) * 76
            label(self, grid, x, y, col, self.Text[spec.ID], f.Small, c.Muted)
            if spec.Disabled or (spec.ID == "Role" or spec.ID == "RoleDuration") and not canAssign
                or spec.ID == "Coins" and not (cosmetics.Enabled and cosmetics.Shop.Enabled) then
                label(self, grid, x, y + 36, col, self.Text.NotAvailable, f.Small, c.Muted)
            elseif spec.ID == "Role" then
                local picker
                local function selectRole(id)
                    if not IsValid(picker) or self.Request then return end
                    role = id
                    picker.Caption = ui.Fit(id ~= "" and id or self.Text.NoRole, f.ButtonSmall, (col - 16) * self.Scale)
                end
                picker = button(self, grid, x, y + 17, col, self.Text.NoRole, function()
                    local menu = DermaMenu()
                    menu:AddOption(self.Text.NoRole, function() selectRole("") end)
                    for id in SortedPairs(BW.Loader.Modules.admin.Roles) do
                        if id ~= "user" then menu:AddOption(id, function() selectRole(id) end) end
                    end
                    menu:Open()
                end)
            elseif spec.ID == "RoleDuration" then
                inputs[i] = field(self, grid, x, y + 17, col, BW.Config.Text.Admin.Duration, "", 64)
                inputs[i]:SetTooltip(BW.Config.Text.Admin.Permanent)
            else
                inputs[i] = field(self, grid, x, y + 17, col, spec.Field and "0" or "", "", spec.Field and 10 or 64)
            end
        end
    end
    button(self, self.Header, w - 228, 9, 116, t.Cancel, function() listing(self, self.List) end)
    button(self, self.Header, w - 100, 9, 118, row and t.Save or t.Create, function()
        local args = { row and row.code or string.Trim(code:GetText()), cap:GetText(), per:GetText(), hours:GetText() }
        if row then
            args[5] = self.List.page
        else
            for i, spec in ipairs(types) do
                args[i + 4] = spec.ID == "Role" and role or inputs[i] and string.Trim(inputs[i]:GetText()) or ""
            end
        end
        self:Send(row and "edit" or "create", args)
    end, "primary")
end

local function confirmDelete(self, row)
    local t, f, c = self.Text.Manage, self.Fonts, BW.Config.Colors.Menu
    layout(self, self.Text.Admin, icons.admin)
    self.Editing = true
    local w, view = self.Width, card(self, 0, 180)
    label(self, view, 18, 30, w - 36, string.Interpolate(t.ConfirmDelete, row), f.Name, BW.Config.Palette.White)
    label(self, view, 18, 65, w - 36, t.DeleteWarning, f.Small, c.Muted)
    label(self, view, 18, 91, w - 36, t.KeepRewards, f.Small, c.Muted)
    button(self, view, w - 262, 122, 116, t.Cancel, function() listing(self, self.List) end)
    button(self, view, w - 136, 122, 118, t.Delete, function()
        self:Send("delete", { row.code, row.created, self.List.page })
    end, "danger")
end

local function codeTitle(self, view, row, right)
    local t, f, c = self.Text.Manage, self.Fonts, BW.Config.Colors.Menu
    local s = self.Scale
    local status, fill, ink = t.Active, c.Selected, c.Accent
    if row.active ~= 1 then
        status, fill, ink = t.Disabled, c.Control, c.Muted
    elseif row.expired then
        status, fill, ink = t.Expired, c.Danger, BW.Config.Palette.LightRed
    elseif row.cap > 0 and row.used >= row.cap then
        status, fill, ink = t.Full, c.LeaderBadge, c.Gold
    end
    surface.SetFont(f.Detail)
    local width = math.ceil(surface.GetTextSize(status) / s) + 20
    local code = label(self, view, 18, 24, right - width - 30, row.code, f.Name, BW.Config.Palette.White)
    surface.SetFont(f.Name)
    local x = 30 + math.ceil(surface.GetTextSize(code) / s)
    local badge = ui.Panel(view, s, x, 12, width, 24)
    badge.Paint = function(_, w, h)
        draw.RoundedBox(math.Round(5 * s), 0, 0, w, h, fill)
        caption(status, f.Detail, w / 2, h / 2, ink, TEXT_ALIGN_CENTER)
    end
end

local function adminRow(self, row, i)
    local t, f, c = self.Text.Manage, self.Fonts, BW.Config.Colors.Menu
    local view, w = card(self, (i - 1) * 112, 102), self.Width
    local active = row.active == 1
    local usage = string.Interpolate(t.Usage, {
        used = row.used, limit = row.cap > 0 and row.cap or t.Unlimited, perPlayer = row.per_player
    })
    codeTitle(self, view, row, w - 330)
    label(self, view, 18, 52, w - 348, row.rewards, f.Small, c.Muted)
    label(self, view, 18, 80, w - 290, usage, f.Detail, c.Muted)
    if row.expires > 0 then
        local expiry = string.Interpolate(t.Until, { date = os.date(t.Date, row.expires) })
        label(self, view, w - 252, 80, 234, expiry, f.Detail, c.Muted)
    end
    button(self, view, w - 314, 16, 80, t.Edit, function() editor(self, row) end)
    button(self, view, w - 224, 16, 104, active and t.Disable or t.Enable, function()
        self:Send("state", { row.code, active and 0 or 1, self.List.page })
    end)
    button(self, view, w - 110, 16, 92, t.Delete, function() confirmDelete(self, row) end, "danger")
end

listing = function(self, data)
    local t, f, c = self.Text.Manage, self.Fonts, BW.Config.Colors.Menu
    layout(self, self.Text.Admin, icons.admin)
    self.List = data
    local w, head = self.Width, self.Header
    local function request(page) self:Send("list", { page }) end
    if not data then
        button(self, head, w - 100, 9, 118, self.Text.Refresh, function() request(1) end)
        return
    end
    button(self, head, w - 120, 9, 138, t.New, function() editor(self) end, "primary")
    if data.page > 1 then
        button(self, head, w - 462, 9, 110, t.Previous, function() request(data.page - 1) end)
    end
    label(self, head, w - 328, 28, 94, string.Interpolate(t.Page, data), f.Small, c.Muted)
    if data.more then
        button(self, head, w - 230, 9, 98, t.Next, function() request(data.page + 1) end)
    end
    if #data.rows == 0 then label(self, self.Canvas, 0, 24, w, t.Empty, f.Body, c.Muted) end
    for i, row in ipairs(data.rows) do adminRow(self, row, i) end
end

--- Opens the selected tab and requests only the private data it displays. Client only. Returns nothing.
---@param window BWMenu # Parent window providing the shared font scale.
---@param id string # Active rewards tab ID.
function PANEL:Activate(window, id)
    self.Scale, self.Fonts, self.Section = window.Scale, window.Fonts, id
    self.Text, self.Request, self.List = BW.Config.Text.Rewards, nil, nil
    self:SetPaintBackgroundEnabled(false)
    if id == "rewards.promo" then
        layout(self, self.Text.Promo, icons.promo)
        codeForm(self, 0, false)
    elseif id == "rewards.referrals" then
        invite(self)
        self:Send("info")
    else
        listing(self)
        self:Send("list", { 1 })
    end
end

--- Receives only a response matching the current request. Client only. Returns nothing.
---@param ok boolean # True for a successful read or committed change.
---@param message string # Server feedback or a local timeout message.
---@param data? table # Referral summary or private administration page when supplied.
function PANEL:Result(ok, message, data)
    self.Request, self.Action = nil, nil
    if ok and data then
        if self.Section == "rewards.referrals" then invite(self, data) else listing(self, data) end
    elseif ok and self.Section == "rewards.promo" then
        layout(self, self.Text.Promo, icons.promo)
        codeForm(self, 0, false)
    end
    feedback(self, ok, message)
    if message ~= "" then ui.PlayResult(ok) end
end

--- Lets the user leave a pending read without abandoning a submitted edit. Client only.
---@return boolean allowed # False while waiting for a mutation result.
function PANEL:CanSwitchSection()
    return not self.Request or self.Action == "list" or self.Action == "info"
end

--- Returns from the editor to the list on Escape. Client only.
---@return boolean handled # True while an editor is open.
function PANEL:OnMenuBack()
    if not self.Editing then return false end
    if not self.Request then listing(self, self.List) end
    return true
end

--- Checks completion once at the estimated deadline. Only the server can confirm payment. Client only. Returns nothing.
function PANEL:Think()
    if self.Request and RealTime() >= self.Deadline then self:Result(false, self.Text.Timeout) end
    if self.DueAt and not self.Request and RealTime() >= self.DueAt then
        self.DueAt = nil
        self:Send("info")
    end
end

--- Keeps feedback visible below the scroll area. Client only. Returns nothing.
---@param _ number # Available width in pixels.
---@param h number # Available height in pixels.
function PANEL:Paint(_, h)
    local c = BW.Config.Colors.Menu
    local message = self.Request and BW.Config.Text.HUD.Loading or self.Message
    if message then
        local color = self.Request and c.Muted or self.Success and c.Accent or c.Red
        caption(message, self.Fonts.Small, 18 * self.Scale, h - 19 * self.Scale, color)
    end
end

vgui.Register("BWRewardsPage", PANEL, "EditablePanel")
