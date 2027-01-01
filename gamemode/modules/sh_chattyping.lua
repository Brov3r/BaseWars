---@class BWChatTyping : BWModule # Synchronizes custom chat visibility for the player model's typing gesture.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Chat Typing Gesture"
MODULE.Author = "Brov3r"
MODULE.Dependencies = SERVER and { "requeststats" } or {}

local receiver

local channel

if SERVER then
    local pending = {}

    -- Coalesce rapid toggles, including the close/open pair when chat settings are applied.
    -- Keeping the last value also prevents a rate limit from discarding a close.
    local function flush()
        for ply, open in pairs(pending) do
            pending[ply] = nil
            local active = open and BW.Config.ChatBox.Enabled
            if IsValid(ply) and ply:IsConnected() and ply:GetNW2Bool(channel) ~= active then
                ply:SetNW2Bool(channel, active)
            end
        end
    end

    local function receive(bits, ply)
        if not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() or not ply:IsConnected() then return "denied" end
        if bits ~= 1 then return "invalid" end
        local open = net.ReadBool()
        if open and not BW.Config.ChatBox.Enabled then return "denied" end
        if pending[ply] == open or (pending[ply] == nil and ply:GetNW2Bool(channel) == open) then return end
        if not next(pending) then MODULE:Timer("Sync", 0.1, 1, flush) end
        pending[ply] = open
    end

    --- Accepts only the sending player's own chat state. Server only. Returns nothing.
    function MODULE:Init()
        channel = BW.Config.ChatBox.TypingMessage
        util.AddNetworkString(channel)
        ---@type BWRequestStats # Counts client toggles before the next batched gesture update.
        local stats = assert(BW.Loader.Modules.requeststats)
        receiver = stats:Watch(channel, receive)
        net.Receive(channel, receiver)
        self:Hook("PlayerDisconnected", function(_, ply) pending[ply] = nil end)
    end

    --- Applies pending changes before the loader cancels the timer. Server only. Returns nothing.
    function MODULE:Shutdown()
        flush()
        if net.Receivers[channel:lower()] == receiver then net.Receivers[channel:lower()] = nil end
    end
    return
end

local function setOpen(open)
    if open and not BW.Config.ChatBox.Enabled then return end
    if MODULE.State.open == open then return end
    MODULE.State.open = open
    net.Start(channel)
    net.WriteBool(open)
    net.SendToServer()
end

--- Tracks the window lifetime for both public and team chat. Client only. Returns nothing.
function MODULE:Init()
    channel = BW.Config.ChatBox.TypingMessage
    self.State.open = self.State.open or false
    self:Hook("StartChat", function() setOpen(true) end)
    self:Hook("FinishChat", function() setOpen(false) end)
end

--- Uses the local window immediately and the replicated state for other players. Client only.
---@param ply Player # Valid player whose model is being animated.
---@return boolean open # True while that player has the custom chat open.
function MODULE:IsOpen(ply)
    if ply == LocalPlayer() then return self.State.open == true end
    return ply:GetNW2Bool(channel)
end
