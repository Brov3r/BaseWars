return function(modules)
    return {
        Role = "superadmin", Args = "self number", Provider = "adminactions", Console = true,
        Run = function(ply, target, amount)
            return modules.database:RemovePlayerData(target, "Money", amount, "Admin takemoney", IsValid(ply) and ply or nil)
        end
    }
end
