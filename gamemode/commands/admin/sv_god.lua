return function(modules)
    return {
        Role = "admin", Args = "self duration", Provider = "adminactions", Console = true,
        Multi = true, Column = "life", OptionalDuration = true,
        Run = function(ply, target, seconds) return modules.adminactions.SetGod(target, ply, seconds) end
    }
end
