return function(modules)
    return {
        Role = "moderator", Args = "target", Provider = "adminactions", Console = true,
        Multi = true,
        Run = function(_, target) return modules.adminactions.SetJailed(target, false) end
    }
end
