---@class BWChatChoice : DButton # One reusable suggestion slot.
---@field Avatar AvatarImage # Steam portrait hidden for commands.
---@field Label string # Fitted nickname or command token.
---@field Detail? string # Fitted argument hint and description for commands.

---@class BWChatSuggestions : DPanel # Keyboard and mouse selection above the chat input.
---@field Rows BWChatChoice[] # Reusable visible slots, independent of the online player count.
---@field Matches table[] # Current nickname or command completions.
---@field Selected integer # One-based highlighted result.
---@field Offset integer # Number of results hidden above the first slot.
---@field Owner BWChatBox # The chat whose current draft is being completed.
local PANEL = {}
local ui, round = BW.MenuUI, math.Round
local terminal = Material("icon16/application_osx_terminal.png", "smooth")

local function commands(text)
    local cfg, ply = BW.Config.Commands, LocalPlayer()
    local prefix = cfg.ChatPrefix
    if not IsValid(ply) or text:sub(1, #prefix) ~= prefix or text:find("%s") then return end
    local query, matches = text:sub(#prefix + 1):lower(), {}
    local group = ply:GetUserGroup()
    local function add(name, description)
        if name:sub(1, #query) ~= query then return end
        local label = prefix .. name
        matches[#matches + 1] = { name = label, value = label .. " ", detail = description }
    end
    -- Server-only files are not on the client. The shared options describe their public names and roles.
    for name, options in pairs(cfg.Options) do
        if not options.Roles or table.HasValue(options.Roles, group) then
            local description = BW.Config.Text.ChatBox.Commands[name]
            add(name, description)
            if options.Aliases then
                for _, alias in ipairs(options.Aliases) do add(alias, description) end
            end
        end
    end
    table.sort(matches, function(a, b) return a.name < b.name end)
    return matches
end

local function fill(self)
    local style, s = self.Owner.Style, self.Owner.Style.Scale
    for i, row in ipairs(self.Rows) do
        local item = self.Matches[self.Offset + i]
        row:SetVisible(item ~= nil)
        if item then
            local avatar = row.Avatar
            avatar:SetVisible(IsValid(item.player))
            if IsValid(item.player) then avatar:SetPlayer(item.player, s > 1 and 64 or 32) end
            local width = row:GetWide() - round(48 * s)
            row.Label = ui.Fit(item.name, style.Name, width)
            surface.SetFont(style.Name)
            local rest = width - surface.GetTextSize(row.Label) - round(12 * s)
            row.Detail = item.detail and rest > 20 * s and ui.Fit(item.detail, style.Detail, rest) or nil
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
            if value then accept(value) end
            self:Hide()
        end
        row.OnMouseWheeled = function(_, delta) return self:OnMouseWheeled(delta) end
    end
end
---@diagnostic enable: inject-field

--- Filters only when the draft changes. Client only. Returns nothing.
---@param text string # Full current draft with no command parsing or execution.
function PANEL:Refresh(text)
    local owner = self.Owner
    if owner.Options.Suggestions == 0 or text == "" or owner.Picker:IsVisible() then return self:Hide() end
    local matches = owner.Matcher:Suggestions(text) or commands(text)
    if not matches or #matches == 0 then return self:Hide() end
    self.Matches, self.Selected, self.Offset, self.Source = matches, 1, 0, text
    local field, s = owner.Input, owner.Style.Scale
    local height = math.min(#matches, #self.Rows) * self.Step + round(8 * s)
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
    if item.player and (not IsValid(item.player) or string.Trim(item.player:Nick()) ~= item.name) then return end
    return item.value
end

--- Moves selection and scrolls the reusable slots when necessary. Client only. Returns nothing.
---@param direction integer # Signed number of results to advance, wrapping at either end.
function PANEL:MoveSelection(direction)
    self.Selected = (self.Selected - 1 + direction) % #self.Matches + 1
    local offset = math.Clamp(self.Offset, self.Selected - #self.Rows, self.Selected - 1)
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
    draw.RoundedBox(5 * self.Owner.Style.Scale, 0, 0, w, h, BW.Config.Colors.Surface)
    return true
end

vgui.Register("BWChatSuggestions", PANEL, "DPanel")
