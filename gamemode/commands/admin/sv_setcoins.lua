return function(modules)
    return {
        Role = "superadmin", Args = "self number", Provider = "adminactions", Console = true,
        Run = function(ply, target, amount)
            return modules.database:SetPlayerData(target, "Coins", amount, "Admin setcoins", IsValid(ply) and ply or nil)
        end
    }
end
