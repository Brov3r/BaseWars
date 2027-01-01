return function(modules)
    return {
        Role = "moderator", Args = "self", Provider = "adminactions", Console = true,
        Run = function(_, target) return modules.adminactions.Move(target) end
    }
end
