return function(modules)
    return {
        Role = "admin", Args = "text", Provider = "adminmoderation", Console = true,
        Cooldown = 5,
        Run = modules.adminmoderation.Broadcast(false)
    }
end
