--- Gives an unworn item or explicitly buys a new copy for another player. Server only. Returns nothing.
---@param ply BWCommandPlayer # Owner or buyer authorizing the gift.
---@param args string[] # Exact name or #UserID, cosmetic ID and optional literal buy.
return function(ply, args)
    local shop = BW.Loader.Modules.cosmeticshop
    if not shop then return ply:Notify(BW.NotifyType.Error, BW.TextFor(ply).Cosmetics.Unavailable) end
    if args[3] and args[3] ~= "buy" then
        return ply:Notify(BW.NotifyType.Error, string.Interpolate(BW.TextFor(ply).Commands.Arguments, {
            command = BW.Config.Commands.ChatPrefix .. "giftitem"
        }))
    end
    shop:Give(ply, args[1], args[3] and "purchase" or "item", args[2])
end
