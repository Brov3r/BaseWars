include("shared.lua")
include("sh_config.lua")
include("sh_log.lua")
include("sh_loader.lua")

--- The active gamemode instance overrides the gesture declared by the engine's GM type.
---@type GM # BaseWars client gamemode inheriting the sandbox animation handlers.
local GM = GM

--- Raises the hand for custom chat and lets sandbox handle native chat and the fade-out. Client only. Returns nothing.
---@param ply Player # Player whose gesture is being updated by the base animation system.
function GM:GrabEarAnimation(ply)
    if not IsValid(ply) then return end
    local typing = BW.Loader.Modules.chattyping
    --- The loader may temporarily remove the gesture module during a refresh.
    ---@cast typing BWChatTyping, +nil
    if not typing or not BW.Config.ChatBox.Enabled or not typing:IsOpen(ply) or not ply:Alive() then
        self.BaseClass.GrabEarAnimation(self, ply)
        return
    end
    if ply:IsPlayingTaunt() then return end

    -- Share the base gesture's weight so closing chat reverses the motion from its current pose.
    local data = ply:GetTable()
    data.ChatGestureWeight = math.Approach(data.ChatGestureWeight or 0, 1, FrameTime() * 5)
    ply:AnimRestartGesture(GESTURE_SLOT_VCD, ACT_GMOD_IN_CHAT, true)
    ply:AnimSetGestureWeight(GESTURE_SLOT_VCD, data.ChatGestureWeight)
end
