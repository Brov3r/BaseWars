return function()
    return {
        Role = "moderator", Args = "target reason", Provider = "adminmoderation", Console = true,
        Column = "ping",
        Run = function(_, target, reason)
            target:Kick(reason)
            return true
        end
    }
end
