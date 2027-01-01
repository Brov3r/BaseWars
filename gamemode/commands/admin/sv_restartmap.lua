return function()
    return {
        Role = "superadmin", Provider = "adminactions", Console = true,
        Cooldown = 15,
        Run = function()
            RunConsoleCommand("changelevel", game.GetMap())
            return true
        end
    }
end
