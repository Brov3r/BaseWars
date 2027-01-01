return function(modules)
    return {
        WhileJailed = true,
        Role = "user", Args = "any reason", Provider = "adminreports",
        Cooldown = 30,
        Run = modules.adminreports.Submit
    }
end
