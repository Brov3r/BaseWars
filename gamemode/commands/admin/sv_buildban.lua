return function(modules)
    return {
        Role = "moderator", Args = "target duration", Provider = "adminmoderation", Console = true,
        Multi = true, OptionalDuration = true,
        Run = function(_, target, seconds) return modules.adminmoderation.SetBuildBan(target, seconds) end
    }
end
