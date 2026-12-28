---@class BWVoiceHUD : BWModule # Client speaker cards and the local estimate of nearby listeners.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Voice HUD"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "hud" }

---@type BWVoiceCard[] # Speakers in start order, including cards finishing their fade.
local cards = {}
local hud
local sound = Material("icon16/sound.png", "smooth")
local distances, nearest, labels, overflow = {}, {}, {}, {}
local visible, more, bottom, width, rowHeight, left
local round = math.Round

local function showListeners()
    local settings = BW.Config.VoiceChat
    return BW.Config.HUD.Enabled and settings.Enabled and settings.MaxDist > 0 and settings.MaxListenerNames >= 1
end

-- Only keep the nearest few players. A dormant entity's last position can be arbitrarily stale.
local function collect(talker, radius, limit)
    local origin, total, maxSquared = talker:GetPos(), 0, radius * radius
    for _, ply in player.Iterator() do
        if IsValid(ply) and ply ~= talker and not ply:IsDormant() then
            local distance = origin:DistToSqr(ply:GetPos())
            if distance <= maxSquared then
                total = total + 1
                if total <= limit or distance < distances[limit] then
                    local slot = math.min(total, limit)
                    while slot > 1 and distance < distances[slot - 1] do
                        distances[slot], nearest[slot] = distances[slot - 1], nearest[slot - 1]
                        slot = slot - 1
                    end
                    distances[slot], nearest[slot] = distance, ply:Nick()
                end
            end
        end
    end
    return total
end

local function refreshListeners(mod)
    visible = nil
    local talker = mod.State.talker
    if not IsValid(talker) or talker ~= LocalPlayer() or not showListeners() then return end
    local style = hud.style or BW.Loader.Fonts.HUD[1]
    local s, settings = style.Scale, BW.Config.VoiceChat
    local _, chatTop = chat.GetChatBoxPos()
    left, width, rowHeight = round(BW.Config.HUD.Margin * s), round(268 * s), round(22 * s)
    bottom = math.min(chatTop > 0 and chatTop or ScrH(), ScrH() * 0.58) - left
    local room = math.floor((bottom - left - 12 * s) / rowHeight) - 1
    if room < 1 then return end
    local limit = math.min(math.floor(settings.MaxListenerNames), room)
    local total = collect(talker, settings.MaxDist, limit)
    visible = math.min(total, limit)
    for i = 1, visible do
        labels[i] = BW.MenuUI.Fit(nearest[i], style.AmmoReserve, width - 48 * s)
    end
    overflow.count = total - visible
    more = overflow.count > 0 and string.Interpolate(BW.Config.Text.HUD.VoiceMore, overflow) or nil
end

local function listenerText(value, font, x, y, color, offset, align)
    BW.MenuUI.Caption(value, font, x + offset, y + offset, BW.Config.Palette.Black, align)
    BW.MenuUI.Caption(value, font, x, y, color, align)
end

local function drawListeners(style)
    if not visible or not showListeners() then return end
    local s, colors, text = style.Scale, BW.Config.Colors, BW.Config.Text.HUD
    local height = (visible + 1) * rowHeight + round(12 * s)
    local y = round(bottom - height)
    local x, middle = left + 36 * s, y + 6 * s + rowHeight / 2
    local offset = hud.shadow or 2
    local iconX, iconY, size = round(left + 12 * s), round(middle - 8 * s), round(16 * s)
    surface.SetMaterial(sound)
    surface.SetDrawColor(BW.Config.Palette.Black)
    surface.DrawTexturedRect(iconX + offset, iconY + offset, size, size)
    surface.SetDrawColor(BW.Config.Palette.White)
    surface.DrawTexturedRect(iconX, iconY, size, size)

    listenerText(visible > 0 and text.VoiceRange or text.VoiceEmpty, style.Stats, x, middle, colors.Accent, offset)
    if more then
        listenerText(more, style.Stats, left + width - 12 * s, middle, colors.Accent, offset, TEXT_ALIGN_RIGHT)
    end
    for i = 1, visible do
        listenerText(labels[i], style.AmmoReserve, x, middle + i * rowHeight, colors.Text, offset)
    end
end

local function findCard(index)
    for _, card in ipairs(cards) do
        if card.Index == index then return card end
    end
end

local function startVoice(mod, ply, index)
    if IsValid(ply) then index = ply:EntIndex() end
    if not index then return end
    if IsValid(ply) and ply == LocalPlayer() then
        mod.State.talker = ply
        refreshListeners(mod)
    end
    if not BW.Config.HUD.Enabled or not BW.Config.VoiceChat.CustomCards then return end

    local card = findCard(index)
    if not card then
        local panel = vgui.Create("BWVoiceCard")
        --- The registered voice control provides speaker binding and volume history.
        ---@cast panel BWVoiceCard
        card = panel
        cards[#cards + 1] = card
    end
    mod.State.speakers[index] = ply
    card:Bind(ply, index)
    -- Skip the stock VoiceNotify only when its replacement is active.
    return true
end

local function endVoice(mod, ply, index)
    if IsValid(ply) then index = ply:EntIndex() end
    if not index then return end
    if IsValid(mod.State.talker) and mod.State.talker:EntIndex() == index then
        mod.State.talker, visible = nil, nil
    end
    mod.State.speakers[index] = nil
    local card = findCard(index)
    if card then card.Closing = true end
end

local function refresh(mod)
    refreshListeners(mod)
    -- The engine can start a voice before the corresponding player enters the visibility set.
    for index, ply in pairs(mod.State.speakers) do
        if not IsValid(ply) then
            local speaker = Entity(index)
            if not util.IsPlayerSpeaking(index) then
                endVoice(mod, ply, index)
            elseif IsValid(speaker) and speaker:IsPlayer() then
                startVoice(mod, speaker, index)
            end
        end
    end
end

local function paint()
    if not visible and #cards == 0 then return end
    local style = hud.style or BW.Loader.Fonts.HUD[1]
    drawListeners(style)
    local enabled = BW.Config.HUD.Enabled and BW.Config.VoiceChat.CustomCards
    local s, dt = style.Scale, RealFrameTime()
    local margin = round(BW.Config.HUD.Margin * s)
    -- Match the stock voice list's lower edge, reserving room for allies and ammunition.
    local edge = math.min(round(ScrH() * 0.87), (hud.allyTop or hud.ammoY or ScrH()) - margin)
    for i = #cards, 1, -1 do
        local card = cards[i]
        if card.Closing then
            card.Fade = math.max(0, card.Fade - dt / 0.2)
        else
            card.Fade = math.min(1, card.Fade + dt / 0.12)
        end
        if card.Closing and card.Fade == 0 then
            card:Remove()
            table.remove(cards, i)
        elseif enabled then
            if card.Style ~= style then card:ApplyStyle(style) end
            local rise = round(16 * s * (1 - card.Fade))
            card:SetPos(ScrW() - margin - card:GetWide(), edge - card:GetTall() + rise)
            card:SetAlpha(round(255 * card.Fade))
            card:PaintManual()
            edge = edge - round((card:GetTall() + 6 * s) * card.Fade)
        end
    end
end

--- Restores active speakers and updates listener distances outside drawing. Client only. Returns nothing.
function MODULE:Init()
    hud = BW.Loader.Modules.hud
    self.State.speakers = self.State.speakers or {}
    for index, ply in pairs(self.State.speakers) do startVoice(self, ply, index) end
    self:Hook("PlayerStartVoice", startVoice)
    self:Hook("PlayerEndVoice", endVoice)
    self:Hook("HUDPaint", paint)
    self:Timer("Refresh", 0.2, 0, refresh)
end

--- Releases manually painted cards and their avatars on reload. Client only. Returns nothing.
function MODULE:Shutdown()
    for i = #cards, 1, -1 do
        cards[i]:Remove()
        cards[i] = nil
    end
    visible = nil
end
