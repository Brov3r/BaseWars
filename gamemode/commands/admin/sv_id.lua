return function(modules)
    return {
        WhileJailed = true,
        Role = "user", Provider = "adminmoderation",
        Run = modules.adminmoderation.Identity
    }
end
