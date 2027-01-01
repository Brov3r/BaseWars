return function(modules)
    return {
        Role = "admin", Args = "map", Provider = "adminvotes", Console = true,
        Cooldown = 5, Announce = false,
        Run = modules.adminvotes.Map
    }
end
