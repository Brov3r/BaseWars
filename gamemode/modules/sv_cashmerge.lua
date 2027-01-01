---@class BWCashMerge : BWModule # Combines nearby public cash pickups on the server.
---@field State table<BWMoneyPickup, Vector|false> # Last checked center, or false while a new check is needed.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Cash Merge"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "bigint" }

local radius = 32
local extent = Vector(radius, radius, radius)
local trace = { filter = { "spawned_money", "player" }, mask = MASK_SOLID, output = {} }
---@type BWBigInt # Preserves every digit when combining amounts beyond Lua's safe integer range.
local big

--- Schedules the first check after the caller has funded the pickup. Server only. Returns nothing.
---@param money BWMoneyPickup # New stack or one already present at module startup.
function MODULE:Track(money)
    self.State[money] = false
end

local function available(money, now)
    -- The module can reload before existing entities receive their new methods.
    return money.GetDeathDrops and not money.collecting and (money.BWStorageExit or 0) <= now
        and not money:IsPlayerHolding()
end

local function transfer(source, target)
    local amount, balance = source:GetAmount(), target:GetAmount()
    if big.Compare(amount, 0) <= 0 or big.Compare(balance, 0) <= 0 then return false end

    -- If the sum exceeds the network field limit, leave both stacks intact.
    source.collecting, target.collecting = true, true
    if not target:SetAmount(big.Add(balance, amount)) then
        source.collecting, target.collecting = nil, nil
        return false
    end

    local drops = source:GetDeathDrops()
    if drops then
        local totals = target:GetDeathDrops() or {}
        for victim, count in pairs(drops) do
            totals[victim] = (totals[victim] or 0) + count
        end
        target.BWDeathDrops = totals
    end
    -- Keep eligible amounts separate from withdrawals and voluntary drops in either merge order.
    if source.BWXPAmounts then
        local xp = BW.Loader.Modules.actionxp
        if source.BWXPAmounts.printer and xp then
            local prior = target.BWXPAmounts and target.BWXPAmounts.printer or 0
            target.BWPrintXP = (target.BWPrintXP or xp:PrintXP(prior))
                + (source.BWPrintXP or xp:PrintXP(source.BWXPAmounts.printer))
        end
        local totals = target.BWXPAmounts or {}
        for origin, value in pairs(source.BWXPAmounts) do
            totals[origin] = big.Add(totals[origin] or 0, value)
        end
        target.BWXPAmounts = totals
    end
    -- A newly merged stack must not bounce straight back through its arrival pad.
    local pad = source.BWExitPad
    if IsValid(pad) and pad.arrivals and not IsValid(target.BWExitPad) then
        pad.arrivals[target], target.BWExitPad = true, pad
    end
    target.collecting = nil
    source:Remove()
    return true
end

local function nearby(other, center, now)
    if not IsValid(other) or other:GetClass() ~= "spawned_money" or other:IsMarkedForDeletion()
        or not available(other, now) then return end
    local pos = other:WorldSpaceCenter()
    if center:DistToSqr(pos) <= radius * radius then return pos end
end

local function checkNearby(money, center, now)
    local last = center
    for _, other in ipairs(ents.FindInBox(center - extent, center + extent)) do
        local destination = other ~= money and nearby(other, center, now)
        --- nearby only returns a destination for spawned_money.
        ---@cast other BWMoneyPickup
        -- A merge must preserve both printer eligibility and the donor of every dollar.
        if destination and money.BWPrinterOwner == other.BWPrinterOwner and money.BWDonor == other.BWDonor then
            trace.start, trace.endpos = center, destination
            local hit = util.TraceLine(trace) or trace.output
            if hit.Hit then
                -- Doors can open without either stack moving.
                last = false
            elseif transfer(money, other) then
                return nil
            end
        end
    end
    return last
end

local function check(mod)
    local now = CurTime()
    for money, last in pairs(mod.State) do
        if not IsValid(money) or money:IsMarkedForDeletion() then
            mod.State[money] = nil
        elseif not available(money, now) then
            mod.State[money] = false
        else
            local center = money:WorldSpaceCenter()
            if center ~= last then mod.State[money] = checkNearby(money, center, now) end
        end
    end
end

--- Rechecks existing cash after reload and samples only tracked stacks. Server only. Returns nothing.
function MODULE:Init()
    big = assert(BW.Loader.Modules.bigint)
    for _, money in ipairs(ents.FindByClass("spawned_money")) do
        --- Only existing loose cash is indexed after a reload.
        ---@cast money BWMoneyPickup
        self:Track(money)
    end
    self:Timer("Merge", 0.25, 0, check)
end
