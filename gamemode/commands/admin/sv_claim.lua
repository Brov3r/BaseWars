return function(modules)
    return {
        Role = "moderator", Args = "ticket", Provider = "adminreports",
        Announce = false, Audit = false, Console = true,
        Run = function(ply, id) return modules.adminreports.Change(ply, id, "claim") end
    }
end
