return function(modules)
    return {
        WhileJailed = true,
        Role = "user", Args = "any text", Provider = "adminmoderation", Console = true,
        Run = function(ply, other, message)
            if modules.adminmoderation:Muted(ply, "mute") then return BW.TextFor(ply).Admin.Muted end
            modules.adminmoderation.Tell(ply, other, message)
            return true
        end
    }
end
