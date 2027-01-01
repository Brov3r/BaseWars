return function()
    return {
        Role = "user", Provider = "adminactions",
        Run = function(ply)
            ply:ConCommand("stopsound")
            return true
        end
    }
end
