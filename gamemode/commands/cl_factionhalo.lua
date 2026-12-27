--- Toggles the archived local outline preference without sending a setting to the server. Client only. Returns nothing.
---@param ply BWCommandPlayer # Local player who requested the change.
return function(ply)
    local setting = GetConVar("bw_faction_highlight")
    local text = BW.Config.Text.Factions
    if not setting or not BW.Config.Factions.Enabled then
        ply:Notify(BW.NotifyType.Error, text.Unavailable)
        return
    end
    local enabled = not setting:GetBool()
    setting:SetBool(enabled)
    ply:Notify(BW.NotifyType.Info, string.Interpolate(text.Halo, { state = enabled and text.On or text.Off }))
end
