return function(modules)
    return {
        Role = "moderator", Args = "self", Provider = "adminactions",
        Run = function(ply, target)
            local trace = ply:GetEyeTrace()
            return trace.Hit and not trace.HitSky and modules.adminactions.Move(target, trace.HitPos + trace.HitNormal * 20)
        end
    }
end
