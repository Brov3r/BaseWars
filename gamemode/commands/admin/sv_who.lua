return function(modules)
    return {
        Role = "moderator", Args = "any", Provider = "adminmoderation", Console = true,
        Audit = false,
        Run = function(_, target) return modules.adminmoderation.Identity(target) end
    }
end
