return function(modules)
    local t = BW.Config.Text.Admin
    return {
        Role = "moderator", Args = "target reason", Provider = "adminmoderation", Console = true,
        Run = function(ply, other, reason)
            local id = modules.ownership:GetKey(other)
            if not id or other:IsBot() then return false end
            local actor = ply == modules.admin.Console and t.ConsoleName or modules.ownership:GetKey(ply)
            if not modules.database:Query("INSERT INTO bw_admin_warnings(account,actor,reason,created) VALUES(?,?,?,?)",
                { id, actor, reason, os.time() }) then return false end
            other:Notify(BW.NotifyType.Warning, string.Interpolate(BW.TextFor(other).Admin.Warning, { reason = reason }))
            return true
        end
    }
end
