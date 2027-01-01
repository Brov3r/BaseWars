return function(modules)
    return {
        Role = "moderator", Args = "target duration reason", Provider = "adminvotes", Console = true,
        Cooldown = 5, Announce = false,
        OptionalReason = BW.Config.Text.Admin.Votes.Reason, OptionalDuration = true,
        Run = function(ply, target, seconds, reason)
            return modules.adminvotes.Penalty("votemute", ply, target, seconds, reason)
        end
    }
end
