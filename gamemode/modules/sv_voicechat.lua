---@class BWVoiceChat : BWModule # Controls which nearby players receive voice audio on the server.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Voice Chat"
MODULE.Author = "Brov3r"

--- Applies the same voice radius to all factions. Server only. Returns nothing.
function MODULE:Init()
    self:Hook("PlayerCanHearPlayersVoice", function(_, listener, talker)
        if BW.IsHidden(talker, listener) then return false, false end
        local moderation = BW.Loader.Modules.adminmoderation
        if moderation and moderation:Muted(talker, "gag") then return false, false end
        local settings = BW.Config.VoiceChat
        if not settings.Enabled then return end
        if not IsValid(listener) or not IsValid(talker) then return false, false end

        local radius = settings.MaxDist
        local audible = radius > 0 and listener:GetPos():DistToSqr(talker:GetPos()) <= radius * radius
        return audible, audible and settings.Spatial
    end)
end
