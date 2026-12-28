---@class BWKillFeed : BWModule # Displays player, NPC and world deaths as individual HUD cards.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Kill Feed"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "hud" }

local round = math.Round
local drawHUD = GetConVar("cl_drawhud")
local noticeTime, defaultTime
local hud, cards, style, screenWidth
local margin, padding, gap, height, stride, maxWidth
local visible, scroll

local function duration()
    -- Base registers this convar in its client script, which can load after our module.
    if not noticeTime then
        noticeTime = GetConVar("hud_deathnotice_time")
        if noticeTime then defaultTime = tonumber(noticeTime:GetDefault()) end
    end
    local seconds = noticeTime and noticeTime:GetFloat()
    if seconds and seconds ~= defaultTime then return seconds end
    return BW.Config.HUD.KillFeed.Duration
end

local function clean(value)
    if type(value) ~= "string" then return end
    local name = string.Trim(utf8.force((value:gsub("%c+", " "))))
    if name ~= "" then return name end
end

local function displayName(value)
    local key = value:gsub("^#", "")
    local translated = language.GetPhrase(key)
    if translated ~= key then return clean(translated) or key end

    local definition = weapons.GetStored(key) or list.GetEntry("NPC", key) or list.GetEntry("SpawnableEntities", key)
    if not definition then
        -- Purchased equipment may be registered without a spawn menu entry.
        local stored = scripted_ents.GetStored(key)
        definition = stored and stored.t
    end
    local name = definition and clean(definition.PrintName or definition.Name)
    if name and name ~= key and name ~= "<MISSING SWEP PRINT NAME>" then
        if name:sub(1, 1) == "#" then return clean(language.GetPhrase(name)) or key end
        return name
    end
    return (key:gsub("^weapon_", ""):gsub("^npc_", ""):gsub("_", " "))
end

local function participant(name, teamID, ply)
    local label = clean(name)
    if not label then return end
    -- GMod has already converted player entities to names and team IDs at this point.
    if teamID and teamID >= 0 then
        if IsValid(ply) and teamID == ply:Team() and name == ply:Name() then
            return language.GetPhrase(BW.Config.Text.KillFeed.You), true
        end
        return label
    end
    if label:match("^#?worldspawn$") or label:match("^#?trigger_hurt$") then return end
    return displayName(label)
end

local function fit(value, font, limit)
    local label = BW.MenuUI.Fit(value, font, limit)
    return label, (surface.GetTextSize(label))
end

local function measure(card)
    local room = maxWidth - 3 * padding - (card.attacker and 2 or 1) * gap
    surface.SetFont(style.KillName)
    local attackerWidth = card.attacker and surface.GetTextSize(card.attacker) or 0
    local victimWidth = surface.GetTextSize(card.victim)

    -- Let the weapon use spare name space without crowding out two long names.
    local causeLimit = math.max(round(room * 0.42), room - attackerWidth - victimWidth)
    local cause, width = fit(card.cause, style.KillCause, causeLimit)
    card.badge, card.badgeWidth = cause, width + padding
    room = room - width

    -- A short nickname frees up space for the other participant.
    local left = 0
    if card.attacker then
        local reserve = math.min(math.floor(room / 2), victimWidth)
        card.left, left = fit(card.attacker, style.KillName, room - reserve)
    end
    local right
    card.right, right = fit(card.victim, style.KillName, room - left)
    card.badgeX = padding + (card.attacker and left + gap or 0)
    card.width = card.badgeX + card.badgeWidth + gap + right + padding
end

local function layout()
    local fonts = BW.Loader.Fonts.HUD
    local current = hud.fonts == fonts and hud.style or fonts[1]
    if style == current and screenWidth == ScrW() then return end
    style, screenWidth = current, ScrW()
    local s = style.Scale
    margin, padding, gap = round(BW.Config.HUD.Margin * s), round(12 * s), round(10 * s)
    height, stride = round(32 * s), round(37 * s)
    maxWidth = math.min(round(376 * s), math.floor(screenWidth * 0.36))
    for i = 1, visible do measure(cards[i]) end
end

-- Only the visible prefix of the queue has a running clock. Resizing can pause a
-- card midway through its lifetime without changing the order of later events.
local function update(now, lifetime)
    local settings = BW.Config.HUD.KillFeed
    if lifetime <= 0 or not BW.Config.HUD.Enabled or not settings.Enabled then
        for i = #cards, 1, -1 do cards[i] = nil end
        visible, scroll = 0, 0
        return
    end

    layout()
    for i = visible, 1, -1 do
        if now - cards[i].started >= lifetime then
            table.remove(cards, i)
            visible = visible - 1
            scroll = visible > 0 and 1 or 0
        end
    end

    -- Reserve a row for the slide when an expired card leaves the stack.
    local space = math.max(1, math.floor((ScrH() * 0.5 - margin - height) / stride))
    local count = math.min(#cards, space, math.Clamp(math.floor(settings.MaxVisible), 1, 8))
    for i = count + 1, visible do
        local card = cards[i]
        card.elapsed, card.started = now - card.started, nil
    end
    for i = visible + 1, count do
        local card = cards[i]
        card.started = now - (card.elapsed or 0)
        measure(card)
    end
    visible = count
end

--- Resolves the same localized cause for the public feed and the victim's card. Client only.
---@param class string? # Weapon, projectile or entity class. A missing class means environmental damage.
---@param labels? table # Plain HUD labels for non-weapon deaths. Omit for translated kill feed labels.
---@return string label # Localized cause, falling back to a readable class name for unknown weapons.
function MODULE:CauseName(class, labels)
    local text = BW.Config.Text.KillFeed
    if class == "suicide" then return labels and labels.Suicide or language.GetPhrase(text.Suicide) end
    if not class or class == "worldspawn" or class == "trigger_hurt" then
        return labels and labels.Environment or language.GetPhrase(text.Environment)
    end
    if class == "" then return labels and labels.Unknown or language.GetPhrase(text.Unknown) end
    return displayName(BW.Config.DeathScreen.ProjectileWeapons[class] or class)
end

local function add(mod, attacker, attackerTeam, inflictor, victim, victimTeam)
    local config = BW.Config.HUD
    if not config.Enabled or not config.KillFeed.Enabled then return end
    local now, lifetime = RealTime(), duration()
    update(now, lifetime)
    local limit = math.Clamp(math.floor(config.KillFeed.MaxQueued), 1, 256)
    if lifetime <= 0 or #cards - visible >= limit then return true end

    local text, ply = BW.Config.Text.KillFeed, LocalPlayer()
    local target, died = participant(victim, victimTeam, ply)
    local source, killed = participant(attacker, attackerTeam, ply)
    local class = clean(inflictor)
    local cause = mod:CauseName(class)
    if class == "suicide" then
        source, killed = nil, false
    elseif class and class ~= "worldspawn" and class ~= "trigger_hurt" then
        -- Melee NPCs and physics props often appear as both attacker and inflictor.
        if source == cause and attackerTeam and attackerTeam < 0 then source = nil end
    end

    cards[#cards + 1] = {
        attacker = source, cause = cause, victim = target or language.GetPhrase(text.Unknown),
        killed = killed, died = died
    }
    update(now, lifetime)
    -- Consume the event only while replacing the stock queue, so no duplicate is drawn.
    return true
end

local function drawCard(card, x, y)
    local colors, s = BW.Config.Colors, style.Scale
    local middle = y + height / 2
    local badgeHeight = round(19 * s)
    draw.RoundedBox(round(5 * s), x, y, card.width, height, colors.KillFeed.Panel)

    local caption = BW.MenuUI.Caption
    if card.left then
        caption(card.left, style.KillName, x + padding, middle, card.killed and colors.Accent or colors.Text)
    end
    local badgeX = x + card.badgeX
    draw.RoundedBox(round(3 * s), badgeX, round(middle - badgeHeight / 2), card.badgeWidth, badgeHeight, colors.KillFeed.Cause)
    caption(card.badge, style.KillCause, badgeX + card.badgeWidth / 2, middle, colors.TextMuted, TEXT_ALIGN_CENTER)
    caption(card.right, style.KillName, badgeX + card.badgeWidth + gap, middle, card.died and colors.Error or colors.Text)
end

local function paint()
    if #cards == 0 then return end
    local config = BW.Config.HUD
    local now, lifetime = RealTime(), duration()
    update(now, lifetime)
    if visible == 0 or not drawHUD:GetBool() then return end

    local anim = math.min(config.AnimTime, lifetime / 3)
    scroll = anim > 0 and scroll * math.exp(-RealFrameTime() * 4 / anim) or 0
    local previous = surface.GetAlphaMultiplier()
    for i = 1, visible do
        local card = cards[i]
        local age = now - card.started
        local t = anim > 0 and math.Clamp(math.min(age, (lifetime - age) / 2) / anim, 0, 1) or 1
        local fade = t * t * (3 - 2 * t)
        local x = screenWidth - card.width - round(margin * fade)
        surface.SetAlphaMultiplier(previous * fade)
        drawCard(card, x, margin + round((i - 1 + scroll) * stride))
    end
    surface.SetAlphaMultiplier(previous)
end

--- Listens for standard death notices and paints them on the stock HUD pass. Client only. Returns nothing.
function MODULE:Init()
    hud = BW.Loader.Modules.hud
    self.State.cards = self.State.cards or {}
    cards, style = self.State.cards, nil
    visible, scroll = 0, 0
    for i, card in ipairs(cards) do
        if not card.started then break end
        visible = i
    end
    self:Hook("AddDeathNotice", add)
    self:Hook("DrawDeathNotice", paint)
end
