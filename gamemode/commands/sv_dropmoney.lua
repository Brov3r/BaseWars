--- Creates one cash pickup within the voluntary drop limit. Server only. Returns nothing.
---@param ply BWPickupPlayer # Player funding the pickup from their own profile.
---@param args string[] # One whole amount in decimal currency units.
return function(ply, args)
    local pickups = assert(BW.Loader.Modules.pickups, "Pickups is unavailable")
    --- The active provider validates placement and commits the debit before enabling pickup.
    ---@cast pickups BWPickups
    local big = assert(BW.Loader.Modules.bigint, "BigInt is unavailable")
    --- Compare even oversized input without converting it to a rounded Lua number.
    ---@cast big BWBigInt
    local economy, text = BW.Config.Economy, BW.TextFor(ply).Commands
    local amount = big.Normalize(args[1])
    if not amount or big.Compare(amount, 0) <= 0 or big.Compare(amount, economy.MaxDropAmount) > 0 then
        ply:Notify(BW.NotifyType.Error, string.Interpolate(text.DropAmount, {
            currency = economy.Currency, max = string.Comma(economy.MaxDropAmount, economy.Separator)
        }))
        return
    end

    local balance = ply:GetMoney()
    if not balance or big.Compare(balance, amount) < 0 then
        ply:Notify(BW.NotifyType.Error, text.InsufficientFunds)
        return
    end
    local position = pickups:GetDropPosition(ply)
    if position and not pickups:CreateMoney(ply, position, amount, "Money drop") then
        ply:Notify(BW.NotifyType.Error, text.CannotDrop)
    end
end
