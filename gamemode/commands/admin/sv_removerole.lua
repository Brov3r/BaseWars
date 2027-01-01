return function(modules)
    return {
        Role = "superadmin", Args = "account", Provider = "adminmoderation", Console = true,
        Permission = "roles.assign", Audit = false,
        Run = function(ply, target) return modules.admin:SetRole(ply, target, "user") end
    }
end
