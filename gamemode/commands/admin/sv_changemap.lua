return function()
    return {
        Role = "superadmin", Args = "map", Provider = "adminactions", Console = true,
        Cooldown = 15,
        Run = function(_, map)
            RunConsoleCommand("changelevel", map)
            return true
        end
    }
end
