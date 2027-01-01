---@class BWNotify : BWModule # Delivers private messages and manages the local notification stack.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Notify"
MODULE.Author = "Brov3r"

-- Sandbox assigns different meanings to IDs 2 through 4. Keep its globals intact.
local kind = { Info = 0, Error = 1, Success = 2, Warning = 3, Hint = 4 }
local names = {}
for key, id in pairs(kind) do names[id] = key end

local meta, channel
local startClient, stopClient

--- Validates a single message before sending it or adding it locally. Shared.
---@param id number # BaseWars notification type, falling back to Info for unknown IDs.
---@param text string # Message body, possibly containing newlines and legacy color tags.
---@param duration? number # Requested seconds on screen, excluding time in the queue.
---@return integer? id # Normalized type, or nil for an empty message.
---@return string? text # Plain UTF-8 body, or nil for an empty message.
---@return number? duration # Bounded display time, or nil for an empty message.
local function normalize(id, text, duration)
    local settings = BW.Config.Notify
    local category = tonumber(id)
    if not category or not names[category] then category = kind.Info end

    text = tostring(text or ""):gsub("\r\n", "\n"):gsub("\r", "\n"):gsub("%z", ""):gsub("\t", " ")
    text = text:gsub("<#%x%x%x%x%x%x>", ""):gsub("</?color[^>]*>", "")
    text = string.Trim(text)
    if text == "" then return end
    if text:find("[\128-\255]") then text = utf8.force(text) end

    -- The installed utf8.sub rescans the whole string for each output character.
    local limit = math.Clamp(math.floor(settings.MaxTextLength), 1, 2048)
    if #text > limit then
        local count = 0
        for pos in text:gmatch("()" .. utf8.charpattern) do
            if count == limit then
                text = text:sub(1, pos - 1) .. BW.Config.Text.Notify.Ellipsis
                break
            end
            count = count + 1
        end
    end

    duration = tonumber(duration)
    if not duration or not (duration > 0 and duration < math.huge) then duration = settings.DefaultDuration end
    return category, text, math.Clamp(duration, 0.75, math.Clamp(settings.MaxDuration, 0.75, 60))
end

--- Sends one private card from the server or displays it for LocalPlayer on the client. Returns nothing.
---@param ply Player # Recipient of the notification.
---@param id integer # One of BW.NotifyType.Info, Error, Success, Warning or Hint.
---@param text string # Localized body from BW.Config.Text with placeholders already filled in.
---@param duration? number # Seconds to display the card. Omit for Notify.DefaultDuration.
local function notify(ply, id, text, duration)
    if not IsValid(ply) then return end
    if SERVER then
        if ply:IsBot() then return end
        local category, body, seconds = normalize(id, text, duration)
        if not category or not body or not seconds then return end

        net.Start(channel)
        net.WriteUInt(category, 3)
        net.WriteString(body)
        net.WriteUInt(math.floor(seconds * 1000 + 0.5), 16)
        net.Send(ply)
    elseif ply == LocalPlayer() then
        MODULE:AddNotification(id, text, duration)
    end
end

--- Installs Player:Notify and the resources for this realm. Shared. Returns nothing.
function MODULE:Init()
    meta = assert(FindMetaTable("Player"))
    assert(meta.Notify == nil, "Player method already exists: Notify")
    channel = BW.Config.Notify.Message
    if SERVER then
        util.AddNetworkString(channel)
    else
        startClient(self)
    end
    BW.NotifyType = kind
    meta.Notify = notify
end

--- Removes only handlers still owned by this instance. Shared. Returns nothing.
function MODULE:Shutdown()
    if meta and meta.Notify == notify then meta.Notify = nil end
    if BW.NotifyType == kind then BW.NotifyType = nil end
    if CLIENT and channel then stopClient() end
end

if SERVER then return end

local legacyTypes = {
    [NOTIFY_GENERIC] = kind.Info,
    [NOTIFY_ERROR] = kind.Error,
    [NOTIFY_UNDO] = kind.Warning,
    [NOTIFY_HINT] = kind.Hint,
    [NOTIFY_CLEANUP] = kind.Success
}
local icons = {
    [kind.Info] = Material("icon16/information.png", "smooth"),
    [kind.Error] = Material("icon16/exclamation.png", "smooth"),
    [kind.Success] = Material("icon16/tick.png", "smooth"),
    [kind.Warning] = Material("icon16/error.png", "smooth"),
    [kind.Hint] = Material("icon16/lightbulb.png", "smooth")
}
local previousLegacy
local cards, visible
local config, fonts, screenWidth, bottom, maxWidth, maxLines, bodyTop, lineHeight

-- Search by byte index but measure only whole UTF-8 characters, even in long URLs.
local function fittingPrefix(text, width)
    local low, high = 0, #text
    while low < high do
        local mid = math.ceil((low + high) / 2)
        local boundary = (text:find(utf8.charpattern, mid + 1) or #text + 1) - 1
        if surface.GetTextSize(text:sub(1, boundary)) <= width then
            low = boundary
        else
            high = mid - 1
        end
    end
    return low
end

local function shorten(text, width)
    local suffix = BW.Config.Text.Notify.Ellipsis
    local room = width - surface.GetTextSize(suffix)
    if room < 0 then return suffix:sub(1, fittingPrefix(suffix, width)) end
    return text:sub(1, fittingPrefix(text, room)) .. suffix
end

local function wrap(lines, text, width)
    for i = #lines, 1, -1 do lines[i] = nil end
    for paragraph in (text .. "\n"):gmatch("(.-)\n") do
        if #lines == maxLines then
            lines[maxLines] = shorten(lines[maxLines], width)
            return
        end
        local current = ""
        for word in paragraph:gmatch("%S+") do
            local combined = current == "" and word or current .. " " .. word
            if current ~= "" and surface.GetTextSize(combined) > width then
                lines[#lines + 1], combined = current, word
            end
            while #lines < maxLines and surface.GetTextSize(combined) > width do
                local count = fittingPrefix(combined, width)
                if count == 0 then break end
                lines[#lines + 1] = combined:sub(1, count)
                combined = combined:sub(count + 1)
            end
            if #lines == maxLines then
                lines[maxLines] = shorten(lines[maxLines], width)
                return
            end
            current = combined
        end
        lines[#lines + 1] = current
    end
end

local function measure(card)
    local width = math.max(1, maxWidth - 70)
    surface.SetFont(fonts.Body)
    wrap(card.lines, card.text, width)
    local widest = 0
    for _, line in ipairs(card.lines) do
        widest = math.max(widest, (surface.GetTextSize(line)))
    end

    surface.SetFont(fonts.Title)
    local title = config.Text.Notify[names[card.id]]
    if surface.GetTextSize(title) > width then title = shorten(title, width) end
    card.title = title
    card.width = math.min(maxWidth, math.max(240, math.max(widest, (surface.GetTextSize(title))) + 70))
    card.height = bodyTop + #card.lines * lineHeight + 14
end

local function layout()
    local settings = BW.Config.Notify
    local edge = ScrH()
    local hud = BW.Loader.Modules.hud
    if hud and BW.Config.HUD.Enabled then
        --- A config refresh can enable the HUD just before its first layout.
        ---@cast hud BWHUD
        edge = math.min(edge, hud.ammoY or edge)
    end
    edge = edge - settings.Margin
    local styles = BW.Loader.Fonts.Notify[1]
    if config == BW.Config and fonts == styles and screenWidth == ScrW() and bottom == edge then return end

    config, fonts, screenWidth, bottom = BW.Config, styles, ScrW(), edge
    surface.SetFont(fonts.Title)
    local _, titleHeight = surface.GetTextSize("Ag")
    surface.SetFont(fonts.Body)
    local _, bodyHeight = surface.GetTextSize("Ag")
    bodyTop, lineHeight = titleHeight + 10, bodyHeight + 2
    maxWidth = math.min(math.Clamp(settings.MaxWidth, 160, 600), screenWidth - 2 * settings.Margin)
    local rows = math.floor((bottom - settings.Margin - bodyTop - 14) / lineHeight)
    maxLines = math.Clamp(math.floor(settings.MaxLines), 1, math.max(1, math.min(12, rows)))

    for _, card in ipairs(cards) do
        measure(card)
        card.x, card.y = screenWidth - settings.Margin - card.width, nil
    end
end

-- The visible prefix and the waiting list share one FIFO. A smaller screen pauses
-- the overflow in place, preserving both its remaining time and its original order.
local function update(now)
    layout()
    for i = visible, 1, -1 do
        local card = cards[i]
        if now - card.start >= card.duration then
            table.remove(cards, i)
            visible = visible - 1
        end
    end

    local settings = config.Notify
    local space = bottom - settings.Margin
    local count, sound = 0, nil
    for i = 1, math.min(#cards, math.Clamp(math.floor(settings.MaxVisible), 1, 8)) do
        local card = cards[i]
        if card.height > space then break end
        space = space - card.height - settings.Spacing
        count = i
        if not card.start then
            card.start = now - (card.elapsed or 0)
            card.x, card.y = screenWidth + 12, nil
            if not card.elapsed and not card.legacy then
                if card.id == kind.Error then sound = settings.ErrorSound end
                sound = sound or settings.Sound
            end
        end
    end
    for i = count + 1, visible do
        local card = cards[i]
        card.elapsed, card.start = now - card.start, nil
    end
    visible = count
    if sound and sound ~= "" then surface.PlaySound(sound) end
end

local function enqueue(id, text, duration, legacy)
    local now = RealTime()
    update(now)
    if #cards - visible >= math.Clamp(config.Notify.MaxQueued, 1, 256) then return end

    local card = { id = id, text = text, duration = duration, legacy = legacy, lines = {} }
    measure(card)
    cards[#cards + 1] = card
    update(now)
    if config.Notify.Log then
        -- An in-game error is feedback for the player, not a Lua exception with a stack trace.
        local write = BW.Log.info
        if id == kind.Success then write = BW.Log.success end
        if id == kind.Warning or id == kind.Error then write = BW.Log.warn end
        write("[Notify]", text)
    end
    return card
end

--- Queues a local card without requiring a valid LocalPlayer. Client only.
---@param id integer # Notification category from BW.NotifyType.
---@param text string # Localized message body, including optional line breaks.
---@param duration? number # Display time in seconds. Omit for Notify.DefaultDuration.
---@return table? card # Accepted card, or nil for empty text or a full queue.
function MODULE:AddNotification(id, text, duration)
    local category, body, seconds = normalize(id, text, duration)
    if category then return enqueue(category, body, seconds, false) end
end

local function receive()
    local id = net.ReadUInt(3)
    local text = net.ReadString()
    local duration = net.ReadUInt(16) / 1000
    if names[id] and text ~= "" and duration > 0 then enqueue(id, text, duration, false) end
end

local function legacyNotice(text, legacyType, duration)
    if type(text) == "string" and text:sub(1, 1) == "#" then text = language.GetPhrase(text) end
    local id, body, seconds = normalize(legacyTypes[legacyType], text, duration)
    if id then enqueue(id, body, seconds, true) end
end

local function drawCard(card, x, y, alpha, progress)
    local w, h = card.width, card.height
    local colors, palette = config.Colors, config.Palette
    local tint = card.id == kind.Hint and palette.Violet or colors[names[card.id]]

    surface.SetAlphaMultiplier(alpha * config.Notify.Opacity)
    draw.RoundedBox(9, x, y, w, h, colors.Background)
    surface.SetDrawColor(colors.Border)
    surface.DrawLine(x + 9, y, x + w - 9, y)

    surface.SetAlphaMultiplier(alpha * 0.12)
    draw.RoundedBox(7, x + 12, y + 12, 32, 32, tint)
    draw.RoundedBox(1, x + 12, y + h - 7, w - 24, 2, tint)
    surface.SetAlphaMultiplier(alpha * 0.7)
    draw.RoundedBox(1, x + 12, y + h - 7, (w - 24) * progress, 2, tint)

    surface.SetAlphaMultiplier(alpha)
    local icon = icons[card.id]
    if not icon:IsError() then
        surface.SetMaterial(icon)
        surface.SetDrawColor(palette.White)
        surface.DrawTexturedRect(x + 19, y + 19, 18, 18)
    end
    draw.SimpleText(card.title, fonts.Title, x + 56, y + 8, tint)
    for i, line in ipairs(card.lines) do
        draw.SimpleText(line, fonts.Body, x + 56, y + bodyTop + (i - 1) * lineHeight, palette.White)
    end
end

local function paint()
    if #cards == 0 then return end
    local shots = BW.Loader.Modules.adminscreenshot
    if shots and shots:DeferPrivateHUD(paint) then return end
    local now = RealTime()
    update(now)
    local settings = config.Notify
    local blend = 1 - math.exp(-RealFrameTime() * settings.SlideSpeed)
    local previousAlpha = surface.GetAlphaMultiplier()
    local edge = bottom
    for i = visible, 1, -1 do
        local card = cards[i]
        local elapsed = now - card.start
        local remaining = card.duration - elapsed
        local alpha = math.Clamp(math.min(elapsed / 0.16, remaining / 0.24), 0, 1)
        local top = edge - card.height
        card.x = Lerp(blend, card.x, screenWidth - settings.Margin - card.width)
        card.y = Lerp(blend, card.y or top, top)
        drawCard(card, math.floor(card.x), math.floor(card.y), previousAlpha * alpha, remaining / card.duration)
        edge = top - settings.Spacing
    end
    surface.SetAlphaMultiplier(previousAlpha)
end

startClient = function(mod)
    cards = mod.State.cards or {}
    mod.State.cards = cards
    visible = 0
    for _, card in ipairs(cards) do
        if not card.start then break end
        visible = visible + 1
    end
    config = nil
    update(RealTime())

    -- GM:AddNotify already delegates to AddLegacy. Sandbox owns its accompanying sounds.
    previousLegacy = notification.AddLegacy
    notification.AddLegacy = legacyNotice
    net.Receive(channel, receive)
    mod:Hook("HUDPaint", paint)
end

stopClient = function()
    if notification.AddLegacy == legacyNotice then notification.AddLegacy = previousLegacy end
    local key = channel:lower()
    if net.Receivers[key] == receive then net.Receivers[key] = nil end
end
