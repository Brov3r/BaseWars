return function(modules)
    return {
        Role = "admin", Provider = "antilag", Console = true,
        Cooldown = 2, Announce = false, Audit = false,
        Run = function(ply)
            local monitor = modules.antilag
            if not monitor then return BW.TextFor(ply).AntiLag.Unavailable end
            return monitor:Report(ply, ply == modules.admin.Console or not BW.Config.Admin.Menu)
        end
    }
end
