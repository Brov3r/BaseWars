return function(modules)
    return {
        Role = "superadmin", Args = "self number", Provider = "adminactions", Console = true,
        Run = function(ply, target, amount)
            return modules.database:AddPlayerData(target, "Money", amount, "Admin addmoney", IsValid(ply) and ply or nil)
        end
    }
end
