return function(modules)
    return {
        Role = "moderator", Args = "target reason", Provider = "adminvotes", Console = true,
        Cooldown = 5, Announce = false,
        OptionalReason = BW.Config.Text.Admin.Votes.Reason,
        Run = function(ply, target, reason)
            return modules.adminvotes.Penalty("votekick", ply, target, 0, reason)
        end
    }
end
