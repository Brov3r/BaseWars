---@class BWDeathCard : DPanel # Private combat summary and manual respawn prompt at the bottom of the HUD.
---@field Avatar BWRoundAvatar # Steam portrait shown only for player kills.
---@field Style table # Shared HUD font names and current scale.
---@field ScreenWidth? number # Screen width in pixels used for the last layout, absent before the first paint.
local PANEL = {}
local round = math.Round
local heart = Material("icon16/heart.png", "smooth")
local shield = Material("icon16/shield.png", "smooth")

--- Keeps the prompt passive so respawn keys reach sandbox. Client only. Returns nothing.
function PANEL:Init()
    self:SetMouseInputEnabled(false)
    self:SetKeyboardInputEnabled(false)
    self:SetPaintedManually(true)
    local avatar = vgui.Create("BWRoundAvatar", self)
    --- The round avatar panel provides the player portrait used on PvP cards.
    ---@cast avatar BWRoundAvatar
    self.Avatar = avatar
    self.Countdown = {}
end

--- Binds the server snapshot once, so subsequent damage and weapon changes cannot alter it. Client only. Returns nothing.
---@param report table # Victim's death time, cause and optional killer profile and combat totals.
function PANEL:Bind(report)
    self.Report = report
    self.Avatar:SetVisible(report.userID ~= nil)
    if report.userID then self.Avatar:SetPlayer(report.owner or report.killer, 184) end
end

--- Fits translated labels, the weapon badge and both sets of hit totals. Client only. Returns nothing.
---@param style table # Font names and scale for the current HUD layout.
function PANEL:ApplyStyle(style)
    local s, data, text = style.Scale, self.Report, BW.Config.Text.DeathScreen
    local fit = BW.MenuUI.Fit
    local w = math.min(round(544 * s), ScrW() - round(2 * BW.Config.HUD.Margin * s))
    self.Header = data.userID and 124 or 96
    self:SetSize(w, round((data.name and self.Header + 84 or 112) * s))
    self.Style, self.Countdown.seconds = style, nil
    self.Heading = data.name and text.KilledBy or text.Died
    self.Ready, self.Waiting = text.Ready, text.Waiting
    if not data.name then
        self.Cause = fit(data.cause, style.Money, w - 32 * s)
        return
    end

    self.Left = round((data.userID and 124 or 16) * s)
    local width = w - self.Left - round(16 * s)
    if data.cause then
        self.Cause = fit(data.cause, style.KillName, width * 0.6)
        self.BadgeWidth = round(surface.GetTextSize(self.Cause) + 18 * s)
    end
    self.Health = tostring(data.health)
    surface.SetFont(style.KillName)
    self.HealthWidth = surface.GetTextSize(self.Health) + 22 * s
    if data.userID then
        BW.MenuUI.Place(self.Avatar, s, 16, 16, 92, 92)
        self.Armor = tostring(data.armor)
        self.ArmorWidth = surface.GetTextSize(self.Armor) + 22 * s
        self.Faction = fit(data.faction, style.VoiceDetail, width - self.HealthWidth - self.ArmorWidth - 28 * s)
    else
        width = width - self.HealthWidth - 16 * s
    end
    self.NameText = fit(data.name, style.Money, width)
    local limit = w / 2 - 20 * s
    self.Dealt = fit(string.Interpolate(text.Dealt, data.dealt), style.KillName, limit)
    self.Received = fit(string.Interpolate(text.Received, data.received), style.KillName, limit)
end

local function bar(x, y, w, h, fraction, color)
    surface.SetDrawColor(BW.Config.Palette.Gray800)
    surface.DrawRect(x, y, w, h)
    surface.SetDrawColor(color)
    surface.DrawRect(x, y, round(w * math.Clamp(fraction, 0, 1)), h)
end

local function drawKiller(self, w)
    local data, style = self.Report, self.Style
    local s, colors, palette = style.Scale, BW.Config.Colors, BW.Config.Palette
    local caption, icon = BW.MenuUI.Caption, BW.MenuUI.Icon
    local x, right = self.Left, w - round(16 * s)
    draw.RoundedBox(round(8 * s), 0, 0, w, round(self.Header * s), colors.KillFeed.Panel)
    caption(self.Heading, style.KillName, x, 20 * s, colors.Error)
    if self.Cause then
        local badge = self.BadgeWidth
        draw.RoundedBox(round(4 * s), right - badge, round(9 * s), badge, round(22 * s), colors.KillFeed.Cause)
        caption(self.Cause, style.KillName, right - badge / 2, 20 * s, colors.Text, TEXT_ALIGN_CENTER)
    end
    caption(self.NameText, style.Money, x, 46 * s, palette.White)

    local split, y = right, 46 * s
    if data.userID then
        split, y = right - self.ArmorWidth - 16 * s, 68 * s
        caption(self.Faction, style.VoiceDetail, x, y, colors.TextMuted)
        icon(shield, right - self.ArmorWidth, y, round(16 * s))
        caption(self.Armor, style.KillName, right, y, palette.Cyan, TEXT_ALIGN_RIGHT)
        bar(x, round(84 * s), right - x, round(7 * s), data.armor / math.max(1, data.maxArmor), palette.Cyan)
    end
    icon(heart, split - self.HealthWidth, y, round(16 * s))
    caption(self.Health, style.KillName, split, y, palette.White, TEXT_ALIGN_RIGHT)
    bar(x, round((self.Header - 29) * s), right - x, round(13 * s), data.health / math.max(1, data.maxHealth), palette.White)

    local row = self.Header + 6
    draw.RoundedBox(round(6 * s), 0, round(row * s), w, round(34 * s), colors.KillFeed.Panel)
    surface.SetDrawColor(colors.Border)
    surface.DrawRect(math.floor(w / 2), round((row + 8) * s), 1, round(18 * s))
    caption(self.Dealt, style.KillName, w / 4, (row + 17) * s, colors.Text, TEXT_ALIGN_CENTER)
    caption(self.Received, style.KillName, w * 0.75, (row + 17) * s, colors.Text, TEXT_ALIGN_CENTER)
end

--- Shows the remaining lockout, then keeps the input hint visible until the next life. Client only.
---@param w number # Card width in pixels.
---@param h number # Card height in pixels, shorter for deaths without a player killer.
---@return boolean handled # Always true to replace the stock DPanel background.
function PANEL:Paint(w, h)
    local data, style, colors = self.Report, self.Style, BW.Config.Colors
    local s, caption = style.Scale, BW.MenuUI.Caption
    if data.name then
        drawKiller(self, w)
    else
        draw.RoundedBox(round(8 * s), 0, 0, w, round(68 * s), colors.KillFeed.Panel)
        caption(self.Heading, style.KillName, w / 2, 18 * s, colors.Error, TEXT_ALIGN_CENTER)
        caption(self.Cause, style.Money, w / 2, 44 * s, colors.Text, TEXT_ALIGN_CENTER)
    end

    local left = math.max(0, data.readyAt - CurTime())
    local seconds = math.ceil(left)
    if self.Countdown.seconds ~= seconds then
        self.Countdown.seconds = seconds
        local hint = seconds > 0 and string.Interpolate(self.Waiting, self.Countdown) or self.Ready
        self.Prompt = BW.MenuUI.Fit(hint, style.KillName, w - 24 * s)
    end
    local progress = data.delay > 0 and 1 - left / data.delay or 1
    local height, strip = round(38 * s), round(4 * s)
    draw.RoundedBox(round(6 * s), 0, h - height, w, height, colors.KillFeed.Panel)
    caption(self.Prompt, style.KillName, w / 2, h - 21 * s, colors.Text, TEXT_ALIGN_CENTER)
    bar(0, h - strip, w, strip, progress, seconds > 0 and colors.Accent or colors.Success)
    return true
end

vgui.Register("BWDeathCard", PANEL, "DPanel")
