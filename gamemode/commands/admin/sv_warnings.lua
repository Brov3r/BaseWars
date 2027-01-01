return function(modules)
    return {
        Role = "moderator", Args = "account", Provider = "adminmoderation", Console = true,
        Run = function(ply, target)
            local t = BW.TextFor(ply).Admin
            local account = type(target) == "string" and target or modules.ownership:GetKey(target)
            local rows = modules.database:Query(
                "SELECT id,reason FROM bw_admin_warnings WHERE account=? ORDER BY id DESC LIMIT 10", { account })
            if not rows then return false end
            if not rows[1] then return t.Empty end
            for _, row in ipairs(rows) do ply:ChatPrint(string.Interpolate(t.WarningRow, row)) end
            return ""
        end
    }
end
