return function(modules)
    return {
        Role = "moderator", Args = "ticket reason", Provider = "adminreports",
        Announce = false, Audit = false, Console = true,
        Run = function(ply, id, reason) return modules.adminreports.Change(ply, id, "resolve", reason) end
    }
end
