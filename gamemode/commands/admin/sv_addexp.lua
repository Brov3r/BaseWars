return function(modules)
    return {
        Role = "superadmin", Args = "self number", Provider = "adminactions", Console = true,
        Column = "level",
        Run = function(ply, target, amount)
            return modules.database:AddPlayerData(target, "Exp", amount, "Admin addexp", IsValid(ply) and ply or nil)
        end
    }
end
