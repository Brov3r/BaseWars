return function(modules)
    return {
        Role = "moderator", Args = "target", Provider = "adminactions",
        Run = function(ply, other) return modules.adminactions.Nearby(other, ply) end
    }
end
