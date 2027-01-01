return function(modules)
    return {
        Role = "superadmin", Args = "account role duration", Provider = "adminmoderation", Console = true,
        Permission = "roles.assign", Audit = false, OptionalDuration = true,
        Run = function(ply, target, role, seconds) return modules.admin:SetRole(ply, target, role, seconds) end
    }
end
