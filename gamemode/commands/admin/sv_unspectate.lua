return function(modules)
    return {
        Role = "moderator", Provider = "adminactions",
        Run = modules.adminactions.Spectate
    }
end
