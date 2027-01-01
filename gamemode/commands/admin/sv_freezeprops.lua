return function(modules)
    return {
        Role = "admin", Args = "target", Provider = "adminactions", Console = true,
        Cooldown = 5,
        Run = function(ply, target)
            return modules.proppermissions:ManageProps(ply, "freezeprops", target)
        end
    }
end
