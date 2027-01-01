return function()
    return {
        Role = "admin", Args = "self number", Provider = "adminactions", Console = true,
        Multi = true, Column = "health",
        Run = function(_, target, value)
            if not target:Alive() or value < 1 or value > 10000 then return false end
            target:SetHealth(value)
            return true
        end
    }
end
