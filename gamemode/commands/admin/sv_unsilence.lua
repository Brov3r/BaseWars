return function(modules)
    return {
        Role = "moderator", Args = "target", Provider = "adminmoderation", Console = true,
        Multi = true,
        Run = modules.adminmoderation.Restriction("silence", true)
    }
end
