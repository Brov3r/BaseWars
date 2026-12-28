---@class BWVoiceCard : DPanel # One active or fading speaker on the right side of the HUD.
---@field Speaker Player # Voice source, possibly NULL outside the local visibility set.
---@field Index integer # Engine player index used when the entity is unavailable.
---@field Avatar BWRoundAvatar # Circular portrait bound to the current speaker.
---@field Style table # Scaled HUD fonts used to fit both lines.
---@field Fade number # Current opacity from zero to one.
---@field Closing boolean # True after voice ends until a restart or removal.
local PANEL = {}
local round = math.Round

--- Keeps the card outside the input path and lets the HUD position it. Client only. Returns nothing.
function PANEL:Init()
    self:SetMouseInputEnabled(false)
    self:SetKeyboardInputEnabled(false)
    self:SetPaintedManually(true)
    local portrait = vgui.Create("BWRoundAvatar", self)
    --- The registered portrait exposes the Steam player binding.
    ---@cast portrait BWRoundAvatar
    self.Avatar = portrait
    self.Fade, self.Closing = 0, false
    self.Samples = { 0, 0, 0, 0, 0, 0, 0, 0 }
    self.NextSample = 0
end

--- Binds an engine voice session and cancels any pending fade. Client only. Returns nothing.
---@param ply Player # Talking player or NULL if only the player index is known.
---@param index integer # Player index supplied by the voice event.
function PANEL:Bind(ply, index)
    self.Speaker, self.Index, self.Closing = ply, index, false
    self.Avatar:SetPlayer(ply)
    self.Unknown = string.Interpolate(BW.Config.Text.HUD.UnknownSpeaker, { index = index })
end

--- Fits the card to the current HUD scale. Client only. Returns nothing.
---@param style table # Font names and scale from the active HUD layout.
function PANEL:ApplyStyle(style)
    self.Style, self.Nick, self.Faction = style, nil, nil
    self:SetSize(round(268 * style.Scale), round(56 * style.Scale))
    BW.MenuUI.Place(self.Avatar, style.Scale, 12, 9, 38, 38)
end

-- Each bar is a recent microphone sample. Silence leaves a quiet baseline.
local function waveform(self, right, center, scale)
    local samples, now = self.Samples, RealTime()
    if now >= self.NextSample then
        self.NextSample = now + 0.045
        local volume
        if IsValid(self.Speaker) then
            volume = self.Speaker:VoiceVolume()
        else
            volume = select(2, util.IsPlayerSpeaking(self.Index))
        end
        for i = 1, #samples - 1 do samples[i] = samples[i + 1] end
        samples[#samples] = math.sqrt(math.Clamp(volume or 0, 0, 1))
    end
    for i = 1, #samples do
        local value = samples[i]
        local height = round((3 + 25 * value) * scale)
        surface.SetDrawColor(value > 0.04 and BW.Config.Colors.Accent or BW.Config.Colors.TextDisabled)
        local x = right - (#samples + 1 - i) * 5 * scale
        surface.DrawRect(round(x), round(center - height / 2), round(3 * scale), height)
    end
end

--- Draws the speaker's nickname, faction and recent volume. Client only.
---@param w number # Width of the scaled card in pixels.
---@param h number # Height of the scaled card in pixels.
---@return boolean handled # Always true to replace the stock DPanel background.
function PANEL:Paint(w, h)
    local ply, style = self.Speaker, self.Style
    --- Factions may be unavailable while modules are reloading.
    ---@cast ply BWFactionPlayer
    local valid = IsValid(ply)
    local group = valid and ply.GetFaction and ply:GetFaction()
    local nick = valid and ply:Nick() or self.Unknown
    local label = group and group.Label or BW.Config.Text.Factions.Citizen
    local s, colors = style.Scale, BW.Config.Colors
    if self.Nick ~= nick or self.Faction ~= label then
        self.Nick, self.Faction = nick, label
        self.NameText = BW.MenuUI.Fit(nick, style.Stats, w - 124 * s)
        self.GroupText = BW.MenuUI.Fit(label, style.VoiceDetail, w - 124 * s)
    end

    draw.RoundedBox(round(8 * s), 0, 0, w, h, colors.VoicePanel)
    BW.MenuUI.Caption(self.NameText, style.Stats, 60 * s, valid and 19 * s or h / 2, colors.Text)
    if valid then BW.MenuUI.Caption(self.GroupText, style.VoiceDetail, 60 * s, 38 * s, colors.TextMuted) end
    waveform(self, w - 10 * s, h / 2, s)
    return true
end

vgui.Register("BWVoiceCard", PANEL, "DPanel")
