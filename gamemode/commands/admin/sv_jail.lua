return function(modules)
    return {
        Role = "moderator", Args = "target duration", Provider = "adminactions", Console = true,
        Multi = true, OptionalDuration = true,
        Run = function(_, target, seconds) return modules.adminactions.SetJailed(target, true, seconds) end
    }
end
