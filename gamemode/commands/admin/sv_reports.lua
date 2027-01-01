return function(modules)
    return {
        Role = "moderator", Provider = "adminreports", Permission = "reports.read",
        Announce = false, Audit = false, Console = true,
        Run = modules.adminreports.Open
    }
end
