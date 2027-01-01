return function(modules)
    return {
        Role = "admin", Args = "target duration reason", Provider = "adminvotes", Console = true,
        Cooldown = 5, Announce = false,
        OptionalReason = BW.Config.Text.Admin.Votes.Reason, OptionalDuration = true,
        DefaultTime = math.Clamp(math.floor(BW.Config.Admin.Votes.DefaultBanSeconds), 1, BW.Config.Admin.MaxDuration) .. "s",
        Run = function(ply, target, seconds, reason)
            return modules.adminvotes.Penalty("voteban", ply, target, seconds, reason)
        end
    }
end
