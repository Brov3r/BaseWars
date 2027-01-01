return function(modules)
    return {
        Role = "admin", Args = "target", Provider = "adminactions", Console = true,
        Cooldown = 5,
        Run = function(ply, target)
            return modules.proppermissions:ManageProps(ply, "cleanupprops", target)
        end
    }
end
