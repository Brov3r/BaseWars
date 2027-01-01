return function()
    return {
        Role = "admin", Args = "target", Provider = "adminactions", Console = true,
        Multi = true, Column = "life",
        Run = function(_, target)
            if not target:Alive() or BW.IsJailed(target) then return false end
            target:Kill()
            return true
        end
    }
end
