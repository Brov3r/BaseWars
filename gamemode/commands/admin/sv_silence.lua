return function(modules)
    return {
        Role = "moderator", Args = "target duration", Provider = "adminmoderation", Console = true,
        Multi = true, OptionalDuration = true,
        Run = modules.adminmoderation.Restriction("silence", false)
    }
end
