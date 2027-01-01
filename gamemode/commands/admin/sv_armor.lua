return function()
    return {
        Role = "admin", Args = "self number", Provider = "adminactions", Console = true,
        Multi = true, Column = "armor",
        Run = function(_, target, value)
            if not target:Alive() or value < 0 or value > 10000 then return false end
            target:SetArmor(value)
            return true
        end
    }
end
