return function(modules)
    return {
        Role = "superadmin", Args = "account role duration", Provider = "adminmoderation", Console = true,
        Permission = "roles.assign", Audit = false,
        Run = function(ply, target, role, seconds)
            return seconds > 0 and modules.admin:SetRole(ply, target, role, seconds)
        end
    }
end
