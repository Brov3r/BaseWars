return function(modules)
    return {
        Role = "superadmin", Args = "self number", Provider = "adminactions", Console = true,
        Run = function(ply, target, amount)
            if amount <= 0 then return false end
            return modules.database:AddPlayerData(target, "Coins", amount, "Admin addcoins", IsValid(ply) and ply or nil)
        end
    }
end
