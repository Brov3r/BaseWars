return function(modules)
    return {
        Role = "admin", Args = "steam duration reason", Provider = "adminmoderation", Console = true,
        OptionalDuration = true,
        Run = modules.adminmoderation.Ban
    }
end
