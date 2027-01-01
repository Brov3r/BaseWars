return function(modules)
    return {
        Role = "moderator", Args = "poll", Provider = "adminvotes", Console = true,
        Cooldown = 5, Announce = false,
        Run = modules.adminvotes.Poll
    }
end
