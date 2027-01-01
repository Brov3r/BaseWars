return function()
    return {
        Role = "admin", Args = "self", Provider = "adminactions", Console = true,
        Multi = true, Column = "weapon",
        Run = function(_, target)
            if not target:Alive() then return false end
            target:StripWeapons()
            return true
        end
    }
end
