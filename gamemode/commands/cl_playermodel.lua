--- Lists models in the local console or requests one for this session. Client only. Returns nothing.
---@param ply BWCommandPlayer # Local player who invoked the command.
---@param args string[] # Workshop link or ID and optional index or list, or reset by itself.
return function(ply, args)
    ---@type BWWorkshopModels # Current API instance, resolved on demand across reloads.
    local models = assert(BW.Loader.Modules.workshopmodels)
    local text = BW.Config.Text.WorkshopModels
    local function result(sent, reason)
        if not sent and reason ~= "cancelled" and IsValid(ply) then
            ply:Notify(BW.NotifyType.Error, text[reason])
        end
    end

    if args[2] == "list" then
        models:List(args[1], function(paths, reason)
            if not paths then return result(false, reason) end
            if not IsValid(ply) then return end
            for index, path in ipairs(paths) do
                BW.Log.info(string.Interpolate(text.entry, { number = index, path = path }))
            end
            ply:Notify(BW.NotifyType.Info, string.Interpolate(text.listed, { count = #paths }))
        end)
        return
    end

    if args[1] == "reset" and not args[2] then
        models:RequestReset()
        return
    end
    if args[2] and not args[2]:match("^[1-9]%d*$") then return result(false, "invalid") end
    models:Request(args[1], tonumber(args[2]), result)
end
