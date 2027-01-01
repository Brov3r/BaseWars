return function(modules)
    return {
        Role = "moderator", Args = "target other", Provider = "adminactions", Console = true,
        Run = function(_, target, dest) return modules.adminactions.Nearby(target, dest) end
    }
end
