return function()
    return {
        Role = "admin", Args = "self weapon", Provider = "adminactions", Console = true,
        Multi = true, Column = "weapon",
        Run = function(_, target, value)
            if not target:Alive() then return false end
            return IsValid(target:Give(value))
        end
    }
end
