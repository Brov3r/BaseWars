---@class BWAdminVotePanel : BWModule # Client ballot controls.
local MODULE = MODULE
MODULE.Name = "Voting Panel"
MODULE.Author = "Brov3r"

local ui = BW.MenuUI
local icon = Material("icon16/chart_bar.png", "smooth")
local panel, ballot, deadline, interactive
local function close()
    if IsValid(panel) then panel:Remove() end
    panel, interactive = nil, false
end

local function fontSet()
    local styles = BW.Loader.Fonts.Menu
    local scale = math.min(ScrW() / 1060, ScrH() / 880)
    for i = #styles, 2, -1 do
        if styles[i].Scale <= scale then return styles[i] end
    end
    return styles[1]
end

local function build(open)
    close()
    if not ballot or RealTime() >= deadline then return end
    local t, c, white = BW.Config.Text.Admin.Votes, BW.Config.Colors.Menu, BW.Config.Palette.White
    local f = fontSet()
    local scale, width = f.Scale, 324
    local vote = ballot
    interactive = open and IsValid(g_ContextMenu) and g_ContextMenu:IsVisible()
    -- Only the existing Sandbox context menu owns the cursor. The passive card never takes focus.
    panel = vgui.Create("EditablePanel", interactive and g_ContextMenu or vgui.GetWorldPanel())
    panel:SetMouseInputEnabled(interactive)
    panel:SetKeyboardInputEnabled(interactive)
    panel:MoveToFront()
    local lines, y = {}, 48
    local function wrap(text, font, color, height)
        surface.SetFont(font)
        local line = ""
        local function push()
            lines[#lines + 1] = { text = line, font = font, color = color, y = (y + height / 2) * scale }
            y, line = y + height, ""
        end
        for word in text:gmatch("%S+") do
            local nextLine = line == "" and word or line .. " " .. word
            if surface.GetTextSize(nextLine) <= (width - 28) * scale then line = nextLine
            else
                if line ~= "" then push() end
                for char in word:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
                    if surface.GetTextSize(line .. char) > (width - 28) * scale then push() end
                    line = line .. char
                end
            end
        end
        if line ~= "" then push() end
    end
    wrap(vote.question, f.Body, white, 22)
    if vote.reason and vote.reason ~= t.Reason then wrap(vote.reason, f.Small, c.Muted, 19) end
    if vote.required then wrap(string.Interpolate(t.Required, { count = vote.required }), f.Small, c.Muted, 19) end
    y = y + 10
    local waiting = 0
    for index, name in ipairs(vote.choices) do
        local selected = index == vote.choice
        local button = ui.Button(panel)
        local canVote = interactive and vote.choice == 0
        button:SetMouseInputEnabled(canVote)
        button:SetKeyboardInputEnabled(false)
        button:SetTooltip(name)
        local top = y
        local start = #lines + 1
        wrap(name, f.ButtonSmall, selected and c.Accent or white, 20)
        local height = y - top + 14
        local labels = {}
        for i = #lines, start, -1 do
            local line = table.remove(lines)
            line.y = line.y - (top - 7) * scale
            labels[#labels + 1] = line
        end
        ui.Place(button, scale, 10, top, width - 20, height)
        button.Paint = function(btn, w, h)
            ui.Rect(selected and c.Selected or canVote and btn:IsHovered() and c.Hover or c.Control, 0, 0, w, h)
            if selected then ui.Rect(c.Accent, 0, 0, 3 * scale, h) end
            for _, line in ipairs(labels) do
                ui.Caption(line.text, line.font, w / 2, line.y, line.color, TEXT_ALIGN_CENTER)
            end
            return true
        end
        button.DoClick = function()
            if not canVote or ballot ~= vote or not interactive or not IsValid(g_ContextMenu)
                or not g_ContextMenu:IsVisible() or RealTime() >= deadline or RealTime() < waiting then return end
            waiting = RealTime() + 0.5
            local admin = BW.Loader.Modules.admin
            --- The client controller sends votes to the server.
            ---@cast admin BWClientAdmin
            admin:Send(nil, "ballot", { vote.id, index })
            ui.PlayClick()
        end
        y = top + height + 5
    end
    local key = input.LookupBinding("+menu_context") or t.Key
    local hint = vote.choice == -1 and t.Watching or vote.choice > 0 and t.Voted
        or interactive and t.Pick or string.Interpolate(t.Hint, { key = key:upper() })
    local height = y + 34
    local top = math.max(36 * scale, math.min((ScrH() - height * scale) / 2, ScrH() - (height + 132) * scale))
    ui.Place(panel, scale, 20, top / scale, width, height)
    local last, remaining
    panel.Paint = function(_, w, h)
        local seconds = math.max(0, math.ceil(deadline - RealTime()))
        if last ~= seconds then
            last, remaining = seconds, string.Interpolate(t.Time, { seconds = seconds })
        end
        ui.Rect(c.Background, 0, 0, w, h)
        ui.Rect(c.Header, 0, 0, w, 38 * scale)
        ui.Icon(icon, 14 * scale, 19 * scale, 16 * scale)
        ui.Caption(t.Title, f.ButtonSmall, 38 * scale, 19 * scale, c.Accent)
        ui.Caption(remaining, f.ButtonSmall, w - 14 * scale, 19 * scale, seconds <= 10 and c.Red or c.Muted, TEXT_ALIGN_RIGHT)
        for _, line in ipairs(lines) do ui.Caption(line.text, line.font, 14 * scale, line.y, line.color) end
        ui.Caption(hint, f.Small, w / 2, h - 18 * scale, vote.choice > 0 and c.Accent or c.Muted, TEXT_ALIGN_CENTER)
    end
end

local function refresh()
    build(IsValid(g_ContextMenu) and g_ContextMenu:IsVisible())
end

--- Displays an eligible ballot or receipt without opening a popup. Client only. Returns nothing.
---@param data? table # Server snapshot, close marker or nil when no vote is active.
function MODULE:Display(data)
    if data and data.done and ballot and data.id ~= ballot.id then return end
    if not data or data.done then ballot = nil return close() end
    ballot, deadline = data, RealTime() + data.seconds
    refresh()
end

--- Rebuilds the passive card as clickable controls only inside the C menu. Client only. Returns nothing.
function MODULE:Init()
    if not BW.Config.Admin.Enabled then return end
    self:Hook("ContextMenuOpened", function() if ballot then build(true) end end)
    self:Hook("ContextMenuClosed", function() if ballot then build(false) end end)
    self:Hook("OnScreenSizeChanged", function() if ballot then refresh() end end)
    self:Timer("Expire", 0.25, 0, function()
        if not ballot then return end
        if RealTime() >= deadline then ballot = nil close()
        elseif not IsValid(panel) or interactive and (not IsValid(g_ContextMenu) or not g_ContextMenu:IsVisible()) then refresh() end
    end)
end

--- Discards the old panel and ballot on refresh. Client only. Returns nothing.
function MODULE:Shutdown()
    ballot = nil
    close()
end
