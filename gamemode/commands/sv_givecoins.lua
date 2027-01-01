--- Transfers whole coins between authenticated players. Server only. Returns nothing.
---@param ply BWCommandPlayer # Player authorizing the debit.
---@param args string[] # Exact recipient name or #UserID followed by the decimal amount.
return function(ply, args)
    local shop = BW.Loader.Modules.cosmeticshop
    if not shop then return ply:Notify(BW.NotifyType.Error, BW.TextFor(ply).Cosmetics.Unavailable) end
    shop:Give(ply, args[1], "coins", args[2])
end
