return function(modules)
    return {
        Role = "moderator", Args = "account duration", Provider = "adminlogs",
        OptionalDuration = true, Announce = false, Audit = false,
        Run = function(ply, target, seconds)
            if not BW.Config.Admin.Menu or not next(modules.adminlogs:Visible(ply)) then return false, "HistoryMenu" end
            local key = type(target) == "string" and target or modules.ownership:GetKey(target)
            if not key then return false end
            local limit = math.min(7, BW.Config.Admin.Logs.RetentionDays) * 86400
            seconds = seconds > 0 and math.min(seconds, limit) or limit
            modules.adminnet:OpenPage(ply, "admin.logs", {
                category = "", search = key, sort = "newest",
                hours = seconds % 3600 == 0 and seconds / 3600 or seconds .. "s"
            })
            return true
        end
    }
end
