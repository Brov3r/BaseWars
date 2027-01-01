return function(modules)
    return {
        WhileJailed = true,
        Role = "user", Provider = "adminmoderation", Console = true,
        Run = function(ply)
            local names = {}
            for name in pairs(modules.admincommands.List) do
                if modules.commands:CanRun(ply, name) then names[#names + 1] = name end
            end
            table.sort(names)
            for i = 1, #names, 10 do
                ply:ChatPrint(string.Interpolate(BW.TextFor(ply).Admin.List, {
                    commands = table.concat(names, ", ", i, math.min(i + 9, #names))
                }))
            end
            return ""
        end
    }
end
