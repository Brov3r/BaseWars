---@class BWPlayerConnections : BWModule # Replaces native join and leave lines with configured chat announcements.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Player Connection Messages"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "chatbox", "chatformat" }

local chatBox, formatter

local function field(value, fallback)
    if type(value) ~= "string" then return fallback end
    local text = string.Trim(utf8.force((value:gsub("%c", " "))))
    return text ~= "" and text or fallback
end

local function announce(event, leaving)
    local cfg, text = BW.Config.PlayerConnections, BW.Config.Text.PlayerConnections
    if not cfg.Enabled then return end
    local bot = event.bot == 1 or event.bot == true or event.networkid == "BOT"
    if bot and not cfg.ShowBots then return end

    -- The player entity may not exist yet, or may already have been removed on disconnect.
    local parts = formatter:Parse(leaving and text.Leave or text.Join, {
        name = field(event.name, text.UnknownPlayer),
        steamid = bot and text.BotID or field(event.networkid, text.UnknownID),
        reason = leaving and field(event.reason, text.UnknownReason) or nil
    })
    if parts then chatBox:PrintNotice(parts) end
end

--- Subscribes to the engine's client events without a server relay. Client only. Returns nothing.
function MODULE:Init()
    chatBox, formatter = BW.Loader.Modules.chatbox, BW.Loader.Modules.chatformat
    if not self.State.listening then
        gameevent.Listen("player_connect_client")
        gameevent.Listen("player_disconnect")
        self.State.listening = true
    end
    self:Hook("player_connect_client", function(_, event) announce(event, false) end)
    self:Hook("player_disconnect", function(_, event) announce(event, true) end)
end
