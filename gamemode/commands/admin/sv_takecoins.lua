return function(modules)
    return {
        Role = "superadmin", Args = "self number", Provider = "adminactions", Console = true,
        Run = function(ply, target, amount)
            if amount <= 0 then return false end
            return modules.database:RemovePlayerData(target, "Coins", amount, "Admin takecoins", IsValid(ply) and ply or nil)
        end
    }
end
