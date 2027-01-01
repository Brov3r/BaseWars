return function(modules)
    return {
        Role = "moderator", Args = "target", Provider = "adminactions",
        Run = modules.adminactions.Nearby
    }
end
