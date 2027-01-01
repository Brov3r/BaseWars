return function(modules)
    return {
        Role = "moderator", Args = "target view duration", Provider = "adminactions",
        Column = "life", OptionalDuration = true,
        Run = function(ply, target, view, seconds)
            return modules.adminactions.Spectate(ply, target, seconds, view)
        end
    }
end
