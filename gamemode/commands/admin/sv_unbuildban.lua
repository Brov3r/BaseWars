return function(modules)
    return {
        Role = "moderator", Args = "target", Provider = "adminmoderation", Console = true, Multi = true,
        Run = function(_, target) return modules.adminmoderation.SetBuildBan(target) end
    }
end
