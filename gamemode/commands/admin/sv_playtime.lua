return function(modules)
    return {
        WhileJailed = true,
        Role = "user", Provider = "adminmoderation",
        Cooldown = 10,
        Run = function(ply)
            local seconds = modules.playtime:Checkpoint(ply)
            return seconds and string.Interpolate(BW.Config.Text.Admin.Playtime, { minutes = math.floor(seconds / 60) })
        end
    }
end
