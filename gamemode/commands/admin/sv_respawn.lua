return function(modules)
    return {
        Role = "admin", Args = "self", Provider = "adminactions", Console = true,
        Multi = true, Column = "life",
        Run = function(_, target) return modules.adminactions.Respawn(target) end
    }
end
