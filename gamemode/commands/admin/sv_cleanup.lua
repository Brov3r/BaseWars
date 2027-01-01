return function(modules)
    return {
        Role = "admin", Provider = "adminactions", Console = true,
        Cooldown = 5,
        Run = function(ply)
            return modules.proppermissions:ManageProps(ply, "cleanup")
        end
    }
end
