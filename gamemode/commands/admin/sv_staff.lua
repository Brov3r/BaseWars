return function(modules)
    return {
        WhileJailed = true,
        Role = "user", Provider = "adminmoderation", Console = true,
        Run = function(ply)
            local names = {}
            for _, other in ipairs(player.GetHumans()) do
                if modules.admin:Can(other, "reports.read") and not BW.IsHidden(other, ply) then
                    names[#names + 1] = other:Nick()
                end
            end
            return #names > 0 and table.concat(names, ", ") or BW.TextFor(ply).Admin.Empty
        end
    }
end
