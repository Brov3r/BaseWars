return function(modules)
    return {
        Role = "admin", Args = "target", Provider = "adminscreenshot",
        Aliases = { "ss" }, Cooldown = 10, Announce = false, Audit = false, Column = "ping",
        Run = function(ply, target)
            local service = modules.adminscreenshot
            if not service then return false end
            return service:Request(ply, target)
        end
    }
end
