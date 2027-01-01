---@class BWChatChoice : DButton # One reusable suggestion slot.
---@field Avatar AvatarImage # Steam portrait hidden for commands.
---@field Label string # Fitted nickname or command token.
---@field Detail? string # Fitted argument hint and description for commands.

---@class BWChatSuggestions : DPanel # Keyboard and mouse selection above the chat input.
---@field Rows BWChatChoice[] # Reusable visible slots, independent of the online player count.
---@field Matches table[] # Current nickname or command completions.
---@field Selected integer # One-based highlighted result.
---@field Offset integer # Number of results hidden above the first slot.
---@field Hint? string # Current command argument, including when it requires free input.
---@field Header integer # Height in pixels reserved above selectable choices.
---@field PageSize integer # Number of visible slots that fit below the current hint.
---@field Owner BWChatBox # The chat whose current draft is being completed.
local PANEL = {}
local ui, round = BW.MenuUI, math.Round
local terminal = Material("icon16/application_osx_terminal.png", "smooth")

local function commands(text)
    local cfg, ply = BW.Config.Commands, LocalPlayer()
    local prefix = cfg.ChatPrefix
    if not IsValid(ply) or text:sub(1, #prefix) ~= prefix then return end
    local start = text:find("%s", #prefix + 1)
    local query = text:sub(#prefix + 1, start and start - 1 or -1):lower()
    local matches = {}
    local command, definition
    local function add(name, description, canonical, spec)
        if start then
            if name == query then command, definition = canonical, spec end
            return
        end
        if name:sub(1, #query) ~= query then return end
        local label = prefix .. name
        matches[#matches + 1] = { name = label, value = label .. " ", detail = description }
    end
    local admin = BW.Loader.Modules.admin
    --- Only commands in the client's permitted catalog can supply arguments.
    ---@cast admin { Commands?: table<string, table> }, +nil
    if not BW.Config.Admin.Enabled then
        -- With an external role provider the shared command options are the only catalog.
        local group = BW.RoleID(ply)
        for name, options in pairs(cfg.Options) do
            if options.Suggest ~= false and (not options.Roles or table.HasValue(options.Roles, group)) then
                local description = BW.Config.Text.ChatBox.Commands[name]
                add(name, description, name, options)
                if options.Aliases then
                    for _, alias in ipairs(options.Aliases) do add(alias, description, name, options) end
                end
            end
        end
    elseif admin and admin.Commands then
        for name, spec in pairs(admin.Commands) do
            if spec.suggest and (spec.native or BW.Config.Admin.Autocomplete) then
                add(name, spec.hint, name, spec)
                for _, alias in ipairs(spec.aliases) do add(alias, spec.hint, name, spec) end
            end
        end
    end
    if start then
        local completion = BW.Loader.Modules.chatcompletion
        --- The chat module loads the client argument matcher before building the panel.
        ---@cast completion BWChatCompletion
        if command then return completion:Arguments(text, start, command, definition) end
        return
    end
    table.sort(matches, function(a, b) return a.name < b.name end)
    return matches
end

local function fill(self)
    local style, s = self.Owner.Style, self.Owner.Style.Scale
    for i, row in ipairs(self.Rows) do
        local item = i <= self.PageSize and self.Matches[self.Offset + i] or nil
        row:SetVisible(item ~= nil)
        if item then
            row:SetY(round(4 * s) + self.Header + (i - 1) * self.Step)
            local avatar = row.Avatar
            avatar:SetVisible(IsValid(item.player))
            if IsValid(item.player) then avatar:SetPlayer(item.player, s > 1 and 64 or 32) end
            local width = row:GetWide() - round(48 * s)
            local labelWidth = width
            if item.player and item.detail then
                -- Always leave room to distinguish duplicate names by their user IDs.
                surface.SetFont(style.Detail)
                labelWidth = math.max(24 * s, width - surface.GetTextSize(item.detail) - round(12 * s))
            end
            row.Label = ui.Fit(item.name, style.Name, labelWidth)
            surface.SetFont(style.Name)
            local rest = width - surface.GetTextSize(row.Label) - round(12 * s)
            local minDetail = item.player and 0 or 20 * s
            row.Detail = item.detail and rest > minDetail and ui.Fit(item.detail, style.Detail, rest) or nil
        end
    end
end

--- Derma controls support per-instance painting and input callbacks.
---@diagnostic disable: inject-field
--- Allocates a bounded number of slots above the text entry. Client only. Returns nothing.
---@param owner BWChatBox # Panel supplying layout metrics and the input to complete.
---@param accept fun(value: string) # Replaces the draft without executing or sending it.
function PANEL:Setup(owner, accept)
    local field, style = owner.Input, owner.Style
    local s, step = style.Scale, round(32 * style.Scale)
    self.Owner, self.Rows, self.Step = owner, {}, step
    self:SetZPos(4)
    self:Hide()
    for i = 1, math.min(5, math.floor((field.y - 16 * s) / step)) do
        local row = ui.Button(self)
        --- Each pooled button carries the active result's fitted labels and avatar.
        ---@cast row BWChatChoice
        self.Rows[i] = row
        row:SetPos(round(4 * s), round(4 * s) + (i - 1) * step)
        row:SetSize(field.w - round(8 * s), step)
        local avatar = vgui.Create("AvatarImage", row)
        row.Avatar = avatar
        ui.Place(avatar, s, 5, 4, 24, 24)
        avatar:SetMouseInputEnabled(false)
        row.Paint = function(btn, w, h)
            local c = BW.Config.Colors
            local selected = self.Selected == self.Offset + i
            if selected or btn:IsHovered() then
                draw.RoundedBox(4 * s, 0, 0, w, h, selected and c.ChatBox.Hover or c.SurfaceHover)
            end
            if not avatar:IsVisible() then ui.Icon(terminal, 9 * s, h / 2, 16 * s) end
            ui.Caption(row.Label, style.Name, 36 * s, h / 2, selected and c.Accent or c.Text)
            if row.Detail then ui.Caption(row.Detail, style.Detail, w - 8 * s, h / 2, c.Menu.Muted, TEXT_ALIGN_RIGHT) end
            return true
        end
        row.DoClick = function()
            local value = self:Choice(self.Offset + i)
            self:Hide()
            if value then accept(value) end
        end
        row.OnMouseWheeled = function(_, delta) return self:OnMouseWheeled(delta) end
    end
end
---@diagnostic enable: inject-field

--- Filters only when the draft changes. Client only. Returns nothing.
---@param text string # Full current draft. Suggestions never execute commands.
function PANEL:Refresh(text)
    local owner = self.Owner
    if owner.Options.Suggestions == 0 or text == "" or owner.Picker:IsVisible() then return self:Hide() end
    local matches, hint = commands(text)
    if not matches then matches = owner.Matcher:Suggestions(text) end
    if not matches or (#matches == 0 and not hint) then return self:Hide() end
    self.Matches, self.Selected, self.Offset, self.Source = matches, 1, 0, text
    local field, s = owner.Input, owner.Style.Scale
    self.Hint = hint and ui.Fit(hint, owner.Style.Name, field.w - round(48 * s)) or nil
    self.Header = hint and round(26 * s) or 0
    self.PageSize = math.min(#self.Rows, math.max(1, math.floor((field.y - 16 * s - self.Header) / self.Step)))
    local height = self.Header + math.min(#matches, self.PageSize) * self.Step + round(8 * s)
    self:SetPos(field.x, field.y - height - round(5 * s))
    self:SetSize(field.w, height)
    fill(self)
    self:Show()
end

--- Returns a completion only for the draft and player that produced it. Client only.
---@param index? integer # Clicked slot's result index, or the selected result for Tab.
---@return string? value # Replacement text, or nil if the match is no longer valid.
function PANEL:Choice(index)
    if not self:IsVisible() or self.Source ~= self.Owner.Entry:GetText() then return end
    local item = self.Matches[index or self.Selected]
    if not item then return end
    if item.player and (not IsValid(item.player) or string.Trim(item.player:Nick()) ~= item.name) then return end
    return item.value
end

--- Moves selection and scrolls the reusable slots when necessary. Client only. Returns nothing.
---@param direction integer # Signed number of results to advance, wrapping at either end.
function PANEL:MoveSelection(direction)
    if #self.Matches == 0 then return end
    self.Selected = (self.Selected - 1 + direction) % #self.Matches + 1
    local offset = math.Clamp(self.Offset, self.Selected - self.PageSize, self.Selected - 1)
    if offset == self.Offset then return end
    self.Offset = offset
    fill(self)
end

--- Routes the mouse wheel to selection instead of chat history. Client only.
---@param delta number # Signed wheel movement in steps.
---@return boolean handled # Always consumes wheel input over the list.
function PANEL:OnMouseWheeled(delta)
    self:MoveSelection(-delta)
    return true
end

--- Draws an opaque background over history during completion. Client only.
---@param w number # List width in pixels.
---@param h number # List height in pixels.
---@return boolean handled # True to suppress the default panel background.
function PANEL:Paint(w, h)
    local style, colors = self.Owner.Style, BW.Config.Colors
    local s = style.Scale
    draw.RoundedBox(5 * s, 0, 0, w, h, colors.Surface)
    if self.Hint then
        local y = 4 * s + self.Header / 2
        ui.Icon(terminal, 13 * s, y, 16 * s)
        ui.Caption(self.Hint, style.Name, 40 * s, y, colors.Accent)
    end
    return true
end

vgui.Register("BWChatSuggestions", PANEL, "DPanel")
