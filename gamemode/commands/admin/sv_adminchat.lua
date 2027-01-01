return function(modules)
    return {
        Role = "moderator", Args = "text", Provider = "adminmoderation", Console = true,
        Audit = false, Announce = false,
        Run = modules.adminmoderation.Broadcast(true)
    }
end
