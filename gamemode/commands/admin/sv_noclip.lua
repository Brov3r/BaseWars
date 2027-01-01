return function(modules)
    return {
        Role = "admin", Args = "duration", Provider = "adminactions",
        Cooldown = 0, OptionalDuration = true,
        Run = modules.adminactions.ToggleNoclip
    }
end
