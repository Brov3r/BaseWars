return function(modules)
    return {
        Role = "moderator", Args = "any", Provider = "adminmoderation", Console = true,
        Audit = false,
        Run = function(ply, target) return modules.adminmoderation.Identity(target, ply) end
    }
end
