return function(modules)
    return {
        Role = "admin", Args = "duration", Provider = "adminvanish", OptionalDuration = true,
        Announce = false, Run = modules.adminvanish.Toggle
    }
end
