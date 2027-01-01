---@class BWChat : BWModule # Carries chat lines that would be truncated by native say commands.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Long Chat Messages"
MODULE.Author = "Brov3r"
MODULE.Dependencies = SERVER and { "commands", "factionmanager", "requeststats" } or {}

local receiver

-- Leave headroom for the engine's quoting. This threshold is in bytes, unlike the UI limit.
local nativeBytes = 120
local channel, receive

if SERVER then
    local function validText(value, limit)
        if type(value) ~= "string" or value == "" or #value > limit * 4 or value:find("%c") then return false end
        local count = utf8.len(value)
        return count and count <= limit and value:find("%S") ~= nil
    end

    receive = function(bits, ply)
        local cfg = BW.Config.ChatBox
        if not cfg.Enabled or not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() or not ply:IsConnected() then return "denied" end
        -- One channel byte and a null-terminated string. Reject trailing data before dispatching commands.
        local bytes = bits / 8 - 2
        if bytes % 1 ~= 0 or bytes <= nativeBytes or bytes > cfg.MaxLength * 4 then return "invalid" end
        local now, deadlines = RealTime(), MODULE.State.deadlines
        if now < (deadlines[ply] or 0) then return "limited" end
        deadlines[ply] = now + cfg.LongMessageInterval

        local mode = net.ReadUInt(8)
        if mode > 1 then return "invalid" end
        local text = net.ReadString()
        if #text ~= bytes or not validText(text, cfg.MaxLength) then return "invalid" end
        text = string.Trim(text)
        if #text <= nativeBytes then return "invalid" end
        local teamOnly = mode == 1
        local result = hook.Run("PlayerSay", ply, text, teamOnly)
        if not IsValid(ply) or (result ~= text and not validText(result, cfg.MaxLength)) then return end

        -- Commands can cancel delivery, and the faction module owns the visibility decision for each listener.
        local recipients = {}
        for _, listener in ipairs(player.GetHumans()) do
            if IsValid(listener) and hook.Run("PlayerCanSeePlayersChat", result, teamOnly, listener, ply) == true then
                recipients[#recipients + 1] = listener
            end
        end
        if #recipients == 0 then return end
        net.Start(channel)
        net.WritePlayer(ply)
        net.WriteBool(teamOnly)
        net.WriteBool(not ply:Alive())
        net.WriteString(result)
        net.Send(recipients)
    end
else
    --- Submits a validated draft through one transport. Client only.
    ---@param text string # Trimmed chat text including literal emoji shortcodes.
    ---@param teamOnly boolean # True for the private team channel.
    ---@return boolean sent # False during the long-message cooldown, so the editor can keep the draft.
    function MODULE:Send(text, teamOnly)
        if #text <= nativeBytes then
            RunConsoleCommand(teamOnly and "say_team" or "say", text)
            return true
        end
        local now = RealTime()
        if now < (self.State.nextSend or 0) then return false end
        self.State.nextSend = now + BW.Config.ChatBox.LongMessageInterval
        net.Start(channel)
        net.WriteUInt(teamOnly and 1 or 0, 8)
        net.WriteString(text)
        net.SendToServer()
        return true
    end

    receive = function()
        local ply = net.ReadPlayer()
        if not IsValid(ply) or not ply:IsPlayer() then return end
        local teamOnly, dead = net.ReadBool(), net.ReadBool()
        hook.Run("OnPlayerChat", ply, net.ReadString(), teamOnly, dead)
    end
end

--- Registers the same channel in both realms. Returns nothing.
function MODULE:Init()
    local cfg = BW.Config.ChatBox
    assert(cfg.MaxLength >= 1 and cfg.MaxLength <= 2048 and cfg.MaxLength % 1 == 0, "Invalid ChatBox.MaxLength")
    assert(cfg.LongMessageInterval > 0, "Invalid ChatBox.LongMessageInterval")
    channel = cfg.Message
    receiver = receive
    if SERVER then
        util.AddNetworkString(channel)
        self.State.deadlines = self.State.deadlines or {}
        self:Hook("PlayerDisconnected", function(_, ply) self.State.deadlines[ply] = nil end)
        ---@type BWRequestStats # Only the server observes incoming long chat messages.
        local stats = assert(BW.Loader.Modules.requeststats)
        receiver = stats:Watch(channel, receive)
    end
    net.Receive(channel, receiver)
end

--- Releases only this instance's listener on reload. Shared. Returns nothing.
function MODULE:Shutdown()
    if channel and net.Receivers[channel:lower()] == receiver then net.Receivers[channel:lower()] = nil end
end
