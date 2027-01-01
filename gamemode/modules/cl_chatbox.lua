---@class BWChatModule : BWModule # Routes native chat into a client-only history without changing server delivery.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Chat Box"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "factions", "chat", "chatmentions", "chatcompletion", "chatsettings", "chattyping" }

---@type BWChatBox? # Current input window, absent when the stock chat is in use.
local window
---@type BWChatMentions # Client-side name matching and sound feedback for incoming messages.
local mentions
local transport
local originalAddText, forwarding
local materials, badges, emojis, picker = {}, {}, {}, {}
local serverIcon, emojiPattern, config

-- Only configured Silk paths can reach Material. Never use a player's message as a path.
local function silk(path)
    if type(path) ~= "string" or not path:match("^icon16/[%w_]+%.png$") then return end
    if materials[path] == nil then
        local image = Material(path, "smooth")
        materials[path] = not image:IsError() and image or false
    end
    return materials[path]
end

local function loadIcons()
    badges, emojis, picker = {}, {}, {}
    serverIcon = silk(config.ChatBox.ServerIcon) or silk("icon16/information.png")
    local template = string.PatternSafe(config.Text.ChatBox.Emoji)
    emojiPattern = "()(" .. string.Interpolate(template, { name = "[%w_]+" }) .. ")()"
    for group, role in pairs(config.Roles) do badges[group] = silk(role.PrefixIcon) end
    badges.user = badges.user or silk("icon16/user.png")
    for name, file in pairs(config.ChatBox.Emojis) do
        local image = silk("icon16/" .. file .. ".png")
        if image and name:match("^[%w_]+$") then
            local code = string.Interpolate(config.Text.ChatBox.Emoji, { name = name })
            emojis[code] = image
            picker[#picker + 1] = { code = code, icon = image }
        end
    end
    table.sort(picker, function(a, b) return a.code < b.code end)
end

local function loadLinks()
    local links, text = {}, config.Text
    for _, link in ipairs(config.Links) do
        local label = text.Links[link.Label]
        if link.Enabled ~= false and label then
            local url = type(link.URL) == "string" and string.Trim(link.URL) or ""
            local valid = url:match("^https?://[^/?#%s]+") and not url:find("[%s%c]")
            links[#links + 1] = {
                icon = silk(link.Icon) or silk("icon16/link.png"),
                hint = valid and label or string.Interpolate(text.ChatBox.LinkUnavailable, { label = label }),
                url = valid and url or nil
            }
        end
    end
    return links
end

local function activePanel()
    if BW.Config.ChatBox.Enabled and window and IsValid(window) then return window end
end

local function clean(value)
    -- Do not let control codes or embedded newlines impersonate a second sender.
    return utf8.force((tostring(value):gsub("%c", " ")))
end

local function textPart(message, text, color, bold, url, named)
    if text == "" then return end
    local parts = message.parts
    parts[#parts + 1] = { text = text, color = color, bold = bold, url = url, named = named }
end

local function emojiText(message, text, color)
    local cursor = 1
    for first, code, after in text:gmatch(emojiPattern) do
        local image = emojis[code]
        if image then
            textPart(message, text:sub(cursor, first - 1), color)
            message.parts[#message.parts + 1] = { icon = image }
            cursor = after
        end
    end
    textPart(message, text:sub(cursor), color)
end

local function plainText(message, text, color)
    local matches = mentions:Find(text)
    if not matches then return emojiText(message, text, color) end
    local cursor = 1
    for _, match in ipairs(matches) do
        emojiText(message, text:sub(cursor, match.first - 1), color)
        textPart(message, text:sub(match.first, match.last), config.Colors.ChatBox.Mention, true)
        if match.own then message.mentioned = true end
        cursor = match.last + 1
    end
    emojiText(message, text:sub(cursor), color)
end

local function trimLink(word)
    -- Exclude sentence punctuation but keep balanced parentheses inside paths.
    word = word:gsub("[.,!;?%]}]+$", ""):gsub("»$", "")
    local tail = word:match("%)+$")
    if tail then
        local _, opened = word:gsub("%(", "")
        local _, closed = word:gsub("%)", "")
        if closed > opened then word = word:sub(1, #word - math.min(#tail, closed - opened)) end
    end
    return word
end

local function webLink(word)
    if word:find("[%s%c<>\"]") then return end
    local scheme, target = word:match("^(%a+)://(.+)$")
    if scheme then
        scheme = scheme:lower()
        if scheme ~= "http" and scheme ~= "https" then return end
    else
        target = word
    end
    local authority = target:match("^([^/?#]+)")
    if not authority or target:find("\\", 1, true) then return end
    local host = authority:gsub(":%d+$", "")
    if not host:match("^[%w\128-\255][%w%.\128-\255%-]*$") or host:find("..", 1, true) then return end
    if not scheme and not host:match("%.%a%a+$") then return end
    return (scheme or "https") .. "://" .. target
end

local function autoLinks(message, text, color)
    -- Keep query strings and shortcode-like URL segments intact when parsing the surrounding emoji.
    local cursor = 1
    for first, word in text:gmatch("()([%w][^%s<>\"']*)") do
        if text:sub(first - 1, first - 1) ~= "@" and (word:find(".", 1, true) or word:find("://", 1, true)) then
            local label = trimLink(word)
            local url = webLink(label)
            if url then
                plainText(message, text:sub(cursor, first - 1), color)
                textPart(message, label, config.Colors.Accent, false, url)
                cursor = first + #label
            end
        end
    end
    plainText(message, text:sub(cursor), color)
end

local function body(message, text, color)
    -- Balanced parentheses keep paths like /wiki/Item_(game) intact. Labels stay plain text.
    local cursor = 1
    for first, label, destination, after in text:gmatch("()%[([^%[%]]*)%](%b())()") do
        autoLinks(message, text:sub(cursor, first - 1), color)
        local url = webLink(destination:sub(2, -2))
        label = string.Trim(label)
        if url and label ~= "" then
            textPart(message, label, config.Colors.Accent, false, url, true)
        else
            textPart(message, text:sub(first, after - 1), color)
        end
        cursor = after
    end
    autoLinks(message, text:sub(cursor), color)
end

local function publish(panel, message, author)
    -- Signal on delivery only, never on a history reflow or on the sender's own echo.
    message.stamp = os.date(config.Text.ChatBox.TimeFormat)
    if author then message.player, message.uid = author, author:UserID() end
    if author and author == LocalPlayer() then message.mentioned = nil end
    panel.Log:Push(message)
    if message.mentioned and panel.Options.Sound == 1 then mentions:PlaySound() end
end

local function senderStyle(ply)
    local faction = ply:GetFaction()
    -- As in Tab, use the registered Citizen color even before the native team update arrives.
    local id = config.Factions.Enabled and config.Factions.CitizenTeam or ply:Team()
    local info = faction or team.GetAllTeams()[id]
    local tint = info and info.Color or config.Palette.Gray50
    local brightness = tint.r * 0.2126 + tint.g * 0.7152 + tint.b * 0.0722
    if brightness >= 150 then return tint, faction end

    -- Preserve hue and leave the original team color untouched.
    local lift = (150 - brightness) / (255 - brightness)
    local white = config.Palette.White
    return Color(math.Round(Lerp(lift, tint.r, white.r)), math.Round(Lerp(lift, tint.g, white.g)),
        math.Round(Lerp(lift, tint.b, white.b))), faction
end

-- Forward to GMod for console logging and chat sounds without feeding the same line back into ChatText.
local function forward(...)
    forwarding = true
    originalAddText(...)
    forwarding = false
end

-- System messages keep the sender label, if any, supplied by their caller.
local function systemMessage(literal, ...)
    local panel = activePanel()
    if not panel then return forward(...) end
    local message = { time = RealTime(), icon = serverIcon, parts = {} }
    local plain, color = {}, config.Colors.ChatBox.Message
    for i = 1, select("#", ...) do
        local value = select(i, ...)
        if IsColor(value) then
            color = value
        elseif isentity(value) and IsValid(value) and value:IsPlayer() then
            local name = clean(value:Nick())
            textPart(message, name, senderStyle(value), true)
            plain[#plain + 1] = name
        else
            local text = clean(value)
            if literal then textPart(message, text, color) else body(message, text, color) end
            plain[#plain + 1] = text
        end
    end
    message.plain = table.concat(plain)
    if message.plain ~= "" then publish(panel, message) end
    forward(...)
end

local function addText(...)
    systemMessage(false, ...)
end

--- Prints a precolored event without turning player-supplied values into links or mentions. Client only. Returns nothing.
---@param parts table # Alternating colors and literal strings for chat and console.
function MODULE:PrintNotice(parts)
    if not activePanel() then return chat.AddText(unpack(parts)) end
    systemMessage(true, unpack(parts))
end

local function rebuild()
    local old = window
    local draft, caret, teamOnly
    if old and IsValid(old) then
        if old:IsVisible() then
            draft, caret, teamOnly = old.Entry:GetText(), old.Entry:GetCaretPos(), old.TeamOnly
            old:CloseChat()
        end
        old:Remove()
    end
    window, config = nil, BW.Config
    if not config.ChatBox.Enabled then
        if chat.AddText == addText then chat.AddText = originalAddText end
        return
    end
    loadIcons()
    local panel = vgui.Create("BWChatBox")
    --- The loader has already registered the chat box and its log.
    ---@cast panel BWChatBox
    local settings = BW.Loader.Modules.chatsettings
    --- The loader supplies the archived preference store before the chat box is initialized.
    ---@cast settings BWChatSettings
    panel:Setup(MODULE.State.history, MODULE.State.sent, picker, loadLinks(), {
        transport = transport, matcher = mentions, settings = settings, rebuild = rebuild
    })
    window = panel
    if not originalAddText then originalAddText = chat.AddText end
    if chat.AddText == originalAddText then chat.AddText = addText end
    if draft then
        panel:OpenChat(teamOnly)
        panel.Entry:SetText(draft)
        panel.Entry:SetCaretPos(caret)
        panel.Entry:OnTextChanged(false)
    end
end

local function playerMessage(_, ply, raw, teamOnly, dead)
    local panel = activePanel()
    if not panel then return end
    local context = TEXT_FILTER_GAME_CONTENT
    if bit.band(GetConVarNumber("cl_chatfilters"), 64) ~= 0 then context = TEXT_FILTER_CHAT end
    local text = clean(util.FilterText(raw, context, IsValid(ply) and ply or nil))
    if not IsValid(ply) then
        addText(text)
        return true
    end

    local group = BW.RoleID(ply)
    local role = BW.Role(group) or config.Roles.user or {}
    local t, c, palette = config.Text.ChatBox, config.Colors, config.Palette
    local message = { time = RealTime(), icon = role.Badge or badges[group] or badges.user, parts = {}, plain = text }
    if dead then textPart(message, t.Dead, c.Error, true) end
    if teamOnly then
        local channel = config.Factions.Enabled and t.Faction or t.Team
        textPart(message, string.Interpolate(t.Private, { channel = channel }), c.Success, true)
    end
    if role.Prefix and role.Prefix ~= "" then
        local color = role.PrefixColor
        if not IsColor(color) then color = palette[color] or c.Menu[color] or c.Text end
        textPart(message, string.Interpolate(t.Prefix, { prefix = BW.Translate(role.Prefix) }), color, true)
    end
    local tint, faction = senderStyle(ply)
    if faction and faction.Tag and faction.Tag ~= "" then
        textPart(message, string.Interpolate(t.FactionTag, { tag = clean(faction.Tag) }), tint, true)
    end
    local sender = string.Interpolate(t.Speaker, { name = clean(ply:Nick()) })
    textPart(message, sender, tint, true)
    message.parts[#message.parts].speaker = true

    -- Mirror the colored header before the HUD replaces shortcodes with Silk materials.
    local console = {}
    for _, part in ipairs(message.parts) do
        console[#console + 1] = part.color
        console[#console + 1] = part.text
    end
    console[#console + 1] = c.ChatBox.Message
    console[#console + 1] = text
    body(message, text, c.ChatBox.Message)
    publish(panel, message, ply)
    forward(unpack(console))
    return true
end

local function refreshPanel()
    local panel = window
    if config ~= BW.Config or IsValid(panel) ~= BW.Config.ChatBox.Enabled
        or (panel and (panel.Setup ~= vgui.GetControlTable("BWChatBox").Setup
            or panel.Log.Push ~= vgui.GetControlTable("BWChatLog").Push
            or panel.Suggestions.Setup ~= vgui.GetControlTable("BWChatSuggestions").Setup)) then rebuild() end
end

local function bind(_, _, name, pressed)
    if not pressed or (name ~= "messagemode" and name ~= "messagemode2") then return end
    -- The local file watcher can register new VGUI methods after OnReloaded has fired.
    refreshPanel()
    local panel = activePanel()
    if not panel then return end
    panel:OpenChat(name == "messagemode2")
    return true
end

local function paint()
    local panel = activePanel()
    if not panel or panel:IsVisible() then return end
    local shots = BW.Loader.Modules.adminscreenshot
    if shots and shots:DeferPrivateHUD(paint) then return end
    local x, y = panel:GetPos()
    local log = panel.Log
    log:DrawLines(x + log:GetX(), y + log:GetY(), false)
end

--- Installs client chat integration while retaining the engine's send and filtering path. Client only. Returns nothing.
function MODULE:Init()
    transport = BW.Loader.Modules.chat
    local matcher = BW.Loader.Modules.chatmentions
    --- The loader initializes the client nickname matcher before this module.
    ---@cast matcher BWChatMentions
    mentions = matcher
    self.State.history = self.State.history or {}
    self.State.sent = self.State.sent or { [false] = {}, [true] = {} }
    rebuild()
    self:Hook("OnPlayerChat", playerMessage)
    self:Hook("OnChatTab", function(_, text)
        local panel = activePanel()
        if panel and panel:IsVisible() then return mentions:Complete(text) end
    end)
    self:Hook("ChatText", function(_, _, _, text, kind)
        if forwarding then return end
        -- Use one ChatText handler so hook order cannot let the native line reach the log first.
        if kind == "joinleave" and BW.Loader.Modules.playerconnections and BW.Config.PlayerConnections.Enabled then
            return true
        end
        if not activePanel() then return end
        addText(text)
        -- The base handler would print a second, uncolored line with Msg.
        return true
    end)
    self:Hook("PlayerBindPress", bind)
    self:Hook("HUDShouldDraw", function(_, name)
        if name == "CHudChat" and activePanel() then return false end
    end)
    self:Hook("HUDPaint", paint)
    self:Hook("OnPauseMenuShow", function()
        local panel = activePanel()
        if not panel or not panel:IsVisible() then return end
        if IsValid(panel.Dialog) then
            panel.Dialog:Dismiss()
        elseif IsValid(panel.Actions) then
            panel.Actions:Remove()
            panel.Entry:RequestFocus()
        elseif panel.Picker:IsVisible() then
            panel.Picker:Hide()
        elseif panel.Suggestions:IsVisible() then
            panel.Suggestions:Hide()
        else
            panel:CloseChat()
        end
        return false
    end)
    self:Hook("OnScreenSizeChanged", rebuild)
    self:Hook("OnReloaded", refreshPanel)
end

--- Restores the previous chat sink and releases any active input. Client only. Returns nothing.
function MODULE:Shutdown()
    if chat.AddText == addText then chat.AddText = originalAddText end
    if window and IsValid(window) then
        window:CloseChat()
        window:Remove()
    end
    window = nil
end
