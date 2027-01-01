return function(modules)
    return {
        Role = "admin", Args = "target duration reason", Provider = "adminmoderation", Console = true,
        OptionalDuration = true,
        Run = modules.adminmoderation.Ban
    }
end
