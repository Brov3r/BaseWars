---@class BWShopReceipt # A server-verified payment kept until its physical item leaves the world.
---@field price number|string # Original debit in whole units, preserved across catalog changes.
---@field id? integer # SQLite row for a covered purchase. Absent for bots and purchases made without coverage.
---@field owner? string # Current authenticated owner of a covered purchase.
---@field selling? boolean # Prevents a profile listener from selling the same entity twice.

---@class BWRefunds : BWModule # Tracks paid shop items and settles lost property once per receipt.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Shop Refunds"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "database", "bigint", "adminsettings", "notify" }

---@type BWDatabase # Owns both the receipt transaction and the player's balance.
local db
---@type BWBigInt # Keeps prices and aggregate refunds exact across SQLite and Lua.
local big
local state
local tag = "[Shop Refunds]"

--- Charges a verified purchase and records its full replacement value. Server only.
---@param ply BWShopBuyer # Buyer with a loaded profile and confirmed ownership.
---@param ent Entity # Spawned product, including purchased props.
---@param product string # Catalog ID for the balance audit.
---@param receipt BWShopReceipt # Receipt populated with the durable ID only for covered purchases.
---@return boolean paid # True after committing the charge and any required journal entry.
---@return string? err # Failure reason or nil on success.
function MODULE:Purchase(ply, ent, product, receipt)
    local reason = "Shop purchase " .. product
    if ply:IsBot() or not BW.Config.Shop.RefundsEnabled then return ply:RemoveMoney(receipt.price, reason) end
    local owner = ply:SteamID64()
    local ok, err = db:CommitMoney(ply, "Remove", receipt.price, reason, function(tx)
        if not IsValid(ent) or ent:IsMarkedForDeletion() then return false, "Purchase removed" end
        local rows, failure = tx:Query("INSERT INTO bw_shop_refunds(owner, amount) VALUES(?, ?)",
            { owner, big.Decimal(receipt.price) })
        if not rows then return false, failure end
        receipt.id, failure = tx:QueryValue("SELECT last_insert_rowid()")
        return receipt.id ~= nil, failure
    end)
    if ok then
        receipt.owner = owner
        state.live[ent] = receipt
    end
    return ok, err
end

--- Closes a covered receipt in the same transaction as the manual sale. Server only.
---@param ply BWShopSeller # Verified owner receiving the sale proceeds.
---@param ent Entity # Equipment selected by the server trace.
---@param product string # Catalog ID for the balance audit.
---@param receipt BWShopReceipt # Reserved receipt for this exact instance.
---@param amount number|string # Positive whole units after applying the role rate and remaining health.
---@return boolean sold # True only after committing the sale.
---@return string? err # Failure reason or nil on success.
function MODULE:Sell(ply, ent, product, receipt, amount)
    local reason = "Shop sale " .. product
    if not receipt.id then return ply:AddMoney(amount, reason, ply) end
    local ok, err = db:CommitMoney(ply, "Add", amount, reason, function(tx)
        local rows, failure = tx:Query("DELETE FROM bw_shop_refunds WHERE id=? AND owner=? AND pending=0",
            { receipt.id, ply:SteamID64() })
        if not rows then return false, failure end
        if tx:QueryValue("SELECT changes()") ~= 1 then return false, "Missing shop receipt" end
        return true
    end)
    if ok then state.live[ent] = nil end
    return ok, err
end

local function refund(big, price, percent, health, maximum)
    if health >= maximum then return big.Percent(price, percent) end
    local points = big.Percent(10000, percent)
    if not points then return end

    -- Combine the percentage and HP before rounding. Decimal digits keep large prices exact.
    local numerator, denominator = points * health, 10000 * maximum
    local digits, product, carry = big.Decimal(price), {}, 0
    for i = #digits, 1, -1 do
        local value = (digits:byte(i) - 48) * numerator + carry
        product[i], carry = value % 10, math.floor(value / 10)
    end
    -- The refund cannot exceed the price, so the leading carry is already below the divisor.
    for i = 1, #digits do
        local value = carry * 10 + product[i]
        product[i], carry = math.floor(value / denominator), value % denominator
    end
    return big.Normalize(table.concat(product))
end

--- Computes the same resale amount for an explicit sale or a voluntary disconnect. Server only.
---@param price number|string # Verified original cost in whole currency units.
---@param role string # Seller's role at sale or disconnect time.
---@param health integer # Remaining hit points immediately before removal.
---@param maximum integer # Maximum hit points. Objects without health use the full role rate.
---@return number|string? amount # Whole-unit payout rounded down, or nil for an invalid role rate.
function MODULE:SaleValue(price, role, health, maximum)
    local rates = BW.Config.Shop.SellPercent
    local percent = rates[role] or rates.user
    local amount = refund(big, price, percent, math.max(health, 0), maximum)
    if not amount then BW.Log.warn(tag, "Invalid SellPercent for", role, percent) end
    return amount
end

--- Transfers coverage with ownership. World objects and bots cannot collect money. Server only. Returns nothing.
---@param ent Entity # Object with a newly confirmed ownership assignment.
---@param key? string # New SteamID64, bot key or nil for released property.
function MODULE:Transfer(ent, key)
    local receipt = state.live[ent]
    if not receipt or receipt.owner == key then return end
    if key and key:match("^%d+$") then
        if db:Query("UPDATE bw_shop_refunds SET owner=? WHERE id=? AND pending=0", { key, receipt.id }) then
            receipt.owner, receipt.departure = key, nil
        end
    elseif db:Query("DELETE FROM bw_shop_refunds WHERE id=? AND pending=0", { receipt.id }) then
        receipt.id, state.live[ent] = nil, nil
    end
end

-- The game event and PlayerDisconnected can arrive in either order. Share one record per connection.
local function departure(userid)
    local record = state.events[userid]
    if not record then
        record = { time = RealTime() }
        state.events[userid] = record
    end
    return record
end

local function disconnectReason(_, event)
    if not event.userid then return end
    local reason = string.lower(string.Trim(event.reason or "")):gsub("[.!]+$", "")
    if reason == "disconnect by user" or reason == "disconnected by user" or reason == "#gameui_disconnectbyuser" then
        departure(event.userid).voluntary = true
    end
end

--- Keeps the role and connection reason available during the ownership grace period. Server only. Returns nothing.
---@param ply Player # Departing player, still valid in PlayerDisconnected.
---@param key string # Verified account key captured before the ownership session ended.
function MODULE:Depart(ply, key)
    if ply:IsBot() then return end
    local record = departure(ply:UserID())
    -- The admin module may already have released its local account in another disconnect hook.
    record.role = BW.Config.Admin.Enabled and ply:GetNWString("bw_Role", BW.RoleID(ply)) or BW.RoleID(ply)
    for _, receipt in pairs(state.live) do
        if receipt.owner == key then receipt.departure = record end
    end
end

--- Marks property selected by the server's disconnected-owner cleanup. Server only. Returns nothing.
---@param ent Entity # Still-live object about to be removed after checking ownership.
---@param key string # Offline owner's account key.
function MODULE:Abandon(ent, key)
    local receipt = state.live[ent]
    if receipt and receipt.owner == key then receipt.abandoned = true end
end

local function compensation(receipt)
    if not receipt.covered then return end
    if receipt.cleanup then return receipt.price end
    if not receipt.abandoned then return end
    local exit = receipt.departure
    if not exit or not exit.voluntary then return receipt.price end
    return MODULE:SaleValue(receipt.price, exit.role, receipt.health, receipt.maximum)
end

-- Batch map wipes into one commit. A failed write leaves the same batch available for retry.
local function settle()
    if not next(state.removed) then return end
    local recipients = {}
    local ok, err = db:Transaction(function(tx)
        for id, receipt in pairs(state.removed) do
            local amount = compensation(receipt)
            if amount and amount ~= 0 then
                tx:Query("UPDATE bw_shop_refunds SET amount=?, pending=1 WHERE id=? AND pending=0",
                    { big.Decimal(amount), id })
                recipients[receipt.owner] = true
            else
                tx:Query("DELETE FROM bw_shop_refunds WHERE id=? AND pending=0", { id })
            end
        end
    end)
    if not ok then
        BW.Log.error(tag, "Failed to settle removed items", err)
        MODULE:Timer("Settle", 5, 1, settle)
        return
    end
    for owner in pairs(recipients) do state.waiting[owner] = true end
    state.removed = {}
end

local function removed(mod, ent)
    local receipt = state.live[ent]
    if not receipt then return end
    state.live[ent] = nil
    receipt.health, receipt.maximum = ent:Health(), ent:GetMaxHealth()
    local destroyed = receipt.maximum > 0 and receipt.health <= 0
    receipt.covered = BW.Config.Shop.RefundsEnabled and not destroyed and not receipt.selling
    receipt.cleanup, receipt.tick = state.cleaning, engine.TickCount()
    if destroyed and db:Query("DELETE FROM bw_shop_refunds WHERE id=? AND pending=0", { receipt.id }) then return end
    -- Bound the delay even if a busy server keeps removing items on consecutive ticks.
    if not next(state.removed) then mod:Timer("Settle", 0.1, 1, settle) end
    state.removed[receipt.id] = receipt
end

local function beginCleanup()
    state.cleaning = true
    -- Sandbox removes its cleanup lists just before calling game.CleanUpMap.
    for _, receipt in pairs(state.removed) do
        if not receipt.abandoned and engine.TickCount() - receipt.tick <= 1 then receipt.cleanup = true end
    end
end

local function endCleanup()
    state.cleaning = false
    settle()
end

local function pay(ply, key)
    local rows = db:Query("SELECT amount FROM bw_shop_refunds WHERE owner=? AND pending=1", { key })
    if not rows then return end
    if #rows == 0 then state.waiting[key] = nil return end
    ---@type number|string # Aggregate without converting large decimal prices to floating point.
    local total = 0
    for _, row in ipairs(rows) do
        local amount = big.Normalize(row.amount)
        if not amount or big.Compare(amount, 0) <= 0 then
            BW.Log.error(tag, "Invalid pending amount for", key)
            return
        end
        total = big.Add(total, amount)
    end
    local ok, err = db:GrantRewards({ [key] = { Money = total } }, "Shop refund", function(tx)
        local result, failure = tx:Query("DELETE FROM bw_shop_refunds WHERE owner=? AND pending=1", { key })
        if not result then return false, failure end
        if tx:QueryValue("SELECT changes()") ~= #rows then return false, "Refund batch changed" end
        return true
    end)
    if not ok then
        BW.Log.warn(tag, "Refund pending for", key, err)
        return
    end
    state.waiting[key] = nil
    if not IsValid(ply) then return end
    ply:Notify(BW.NotifyType.Success, string.Interpolate(BW.Config.Text.Shop.Refunded, {
        amount = big.Decimal(total), currency = BW.Config.Economy.Currency
    }))
end

local function process()
    local now = RealTime()
    for userid, record in pairs(state.events) do
        if now - record.time > 5 then state.events[userid] = nil end
    end
    if not BW.Config.Shop.RefundsEnabled or not next(state.waiting) then return end
    for _, ply in player.Iterator() do
        local key = ply:SteamID64()
        if state.waiting[key] and not ply:IsBot() and ply:IsFullyAuthenticated()
            and db:GetPlayerData(ply, "Money") ~= nil then
            pay(ply, key)
        end
    end
end

--- Recovers active purchases once per map session, including after an unclean exit. Server only. Returns nothing.
function MODULE:Init()
    db = assert(BW.Loader.Modules.database)
    big = assert(BW.Loader.Modules.bigint)
    state = self.State
    if not state.live then
        assert(db:Transaction(function(tx)
            assert(tx:Query([[CREATE TABLE IF NOT EXISTS bw_shop_refunds(
                id INTEGER PRIMARY KEY AUTOINCREMENT, owner TEXT NOT NULL,
                amount TEXT NOT NULL, pending INTEGER NOT NULL DEFAULT 0
            )]]))
            assert(tx:Query("CREATE INDEX IF NOT EXISTS bw_shop_refunds_owner ON bw_shop_refunds(owner, pending)"))
            if BW.Config.Shop.RefundsEnabled then
                assert(tx:Query("UPDATE bw_shop_refunds SET pending=1 WHERE pending=0"))
            else
                assert(tx:Query("DELETE FROM bw_shop_refunds WHERE pending=0"))
            end
        end))
        state.live, state.removed, state.events = {}, {}, {}
    end
    state.waiting = {}
    local rows = assert(db:Query("SELECT DISTINCT owner FROM bw_shop_refunds WHERE pending=1"))
    for _, row in ipairs(rows) do state.waiting[row.owner] = true end
    if not state.listening then
        gameevent.Listen("player_disconnect")
        state.listening = true
    end
    self:Hook("player_disconnect", disconnectReason)
    self:Hook("EntityRemoved", removed)
    self:Hook("PreCleanupMap", beginCleanup)
    self:Hook("PostCleanupMap", endCleanup)
    self:Timer("Payments", 1, 0, process)
    if next(state.removed) then self:Timer("Settle", 0.1, 1, settle) end
end
