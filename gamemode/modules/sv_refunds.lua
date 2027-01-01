---@class BWShopReceipt # A server-verified payment kept until its physical item leaves the world.
---@field price number|string # Original debit in whole units, preserved across catalog changes.
---@field id? integer # SQLite row for a covered purchase. Absent for bots and purchases made without coverage.
---@field owner? string # Current authenticated owner of a covered purchase.
---@field selling? boolean # Prevents a profile listener from selling the same entity twice.
---@field upgrading? boolean # Prevents reentrant sales and upgrades while a level is being paid for.
---@field storing? boolean # Blocks nested interactions while a pickup is being prepared.
---@field atRest? boolean # True after a stationary contact supply has received its final overlap check.
---@field deposit? number|string # Exact bank contents, excluded from depreciation and upgrade pricing.
---@field invested? number|string # Purchase price plus installed upgrades and modules, independent of stored loot.
---@field rewarded? boolean # Blocks nested destruction payouts while profile listeners run.
---@field cases? BWStoredCase[] # Individual weapon bin entries, retained only for this live purchase.
---@field autoSale? boolean # True when an automatic sale must pay the offline owner at the resale rate.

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

--- Commits the replacement value before consuming a cash drop or releasing a withdrawal. Server only.
---@param ent BWStorage # Purchased bank whose displayed balance follows the journal.
---@param receipt BWShopReceipt # Live purchase shared by the shop and refund queue.
---@param amount number|string # New normalized bank balance in whole currency units, zero to empty it.
---@param collector? Player # Owner collecting the entire donation balance into their wallet. Omit for physical cash.
---@return boolean saved # False if a single pickup cannot hold the balance or the journal did not commit.
function MODULE:SetDeposit(ent, receipt, amount, collector)
    local digits = big.Decimal(amount)
    -- One withdrawal must fit the String NetworkVar on spawned_money.
    if #digits > 511 or big.Compare(amount, 0) < 0 then return false end
    if receipt.id or collector then
        if receipt.id and state.live[ent] ~= receipt then return false end
        local previous = big.Decimal(big.Add(receipt.price, receipt.deposit or 0))
        local total = big.Decimal(big.Add(receipt.price, amount))
        local function update(tx)
            if collector and (not IsValid(ent) or ent:IsMarkedForDeletion() or not ent:CanUse(collector)
                or receipt.id and receipt.owner ~= collector:SteamID64()) then return false, "Donation owner changed" end
            if not receipt.id then return true end
            local rows, failure = tx:Query([[
                UPDATE bw_shop_refunds SET amount=? WHERE id=? AND owner=? AND pending=0 AND amount=?
            ]], { total, receipt.id, receipt.owner, previous })
            if not rows then return false, failure end
            if tx:QueryValue("SELECT changes()") ~= 1 then return false, "Bank receipt changed" end
            return true
        end
        local ok, err
        if collector then
            if amount ~= 0 or ent:GetClass() ~= "bw_donation_box" or not receipt.deposit
                or receipt.deposit == 0 or BW.Loader.Modules.shop:ActiveReceipt(ent) ~= receipt then return false end
            -- Commit both sides together. Profile callbacks must not sell or collect this balance twice.
            receipt.storing = true
            ok, err = db:CommitMoney(collector, "Add", receipt.deposit, "Collect donations", update)
            receipt.storing = nil
        else
            ok, err = db:Transaction(update)
        end
        if not ok then
            BW.Log.warn(tag, "Bank update rejected", receipt.id, err)
            return false
        end
    end
    receipt.deposit = amount
    if IsValid(ent) then ent:SetNWString("bw_Storage", digits) end
    return true
end

local function closeReceipt(tx, id, owner)
    local rows, failure = tx:Query("DELETE FROM bw_shop_refunds WHERE id=? AND owner=? AND pending=0", { id, owner })
    if not rows then return false, failure end
    if tx:QueryValue("SELECT changes()") ~= 1 then return false, "Missing shop receipt" end
    return true
end

-- The recipient of a destruction reward differs from the original account on the receipt.
local function creditAndClose(ply, ent, receipt, amount, reason, owner)
    if not receipt.id then return ply:AddMoney(amount, reason, ply) end
    local ok, err = db:CommitMoney(ply, "Add", amount, reason, function(tx)
        return closeReceipt(tx, receipt.id, owner)
    end)
    if ok then state.live[ent] = nil end
    return ok, err
end

--- Closes a covered receipt in the same transaction as the manual sale. Server only.
---@param ply BWShopSeller # Verified owner receiving the sale proceeds.
---@param ent Entity # Equipment selected by the server trace.
---@param product string # Catalog ID for the balance audit.
---@param receipt BWShopReceipt # Reserved receipt for this exact instance.
---@param amount number|string # Depreciated price plus any undiminished bank deposit, in whole units.
---@return boolean sold # True only after committing the sale.
---@return string? err # Failure reason or nil on success.
function MODULE:Sell(ply, ent, product, receipt, amount)
    return creditAndClose(ply, ent, receipt, amount, "Shop sale " .. product, ply:SteamID64())
end

--- Credits one confirmed batch and retires its covered purchases atomically. Server only.
---@param ply BWShopSeller # Authenticated seller who confirmed the current offer.
---@param items table<Entity, BWShopReceipt> # Live receipts reserved by the sale command.
---@param amount number|string # Exact total recomputed by the server, including deposits.
---@return boolean sold # True only after committing the balance and every receipt.
---@return string? err # Failure reason or nil after a successful commit.
function MODULE:SellBatch(ply, items, amount)
    local owner = ply:SteamID64()
    local ok, err = db:CommitMoney(ply, "Add", amount, "Shop sale all", function(tx)
        for ent, receipt in pairs(items) do
            if not IsValid(ent) or ent:IsMarkedForDeletion() or not receipt.selling
                or not BW.Loader.Modules.propprotection:CanEdit(ply, ent) then return false, "Sale target changed" end
            if receipt.id then
                if state.live[ent] ~= receipt then return false, "Shop receipt changed" end
                local closed, reason = closeReceipt(tx, receipt.id, owner)
                if not closed then return false, reason end
            end
        end
        return true
    end)
    if ok then
        for ent in pairs(items) do state.live[ent] = nil end
    end
    return ok, err
end

local function liveReceipt(ent)
    local shop = BW.Loader.Modules.shop
    local active = shop and shop.State[ent:GetClass()]
    local receipt = active and active[ent]
    if type(receipt) == "table" then return receipt end
end

--- Retires the original purchase before a one-shot device starts or a recycler releases cash. Server only.
---@param ent Entity # Paid supply or single-use raid device about to be consumed.
---@param receipt BWShopReceipt # Original unreserved receipt for this exact instance.
---@return boolean spent # False leaves the purchase intact if it changed or its journal could not be closed.
function MODULE:Consume(ent, receipt)
    if not receipt or liveReceipt(ent) ~= receipt or receipt.selling or receipt.storing
        or receipt.rewarded or receipt.upgrading or receipt.deposit then return false end
    if receipt.id then
        if state.live[ent] ~= receipt then return false end
        local ok, err = db:Transaction(function(tx)
            return closeReceipt(tx, receipt.id, receipt.owner)
        end)
        if not ok then
            BW.Log.error(tag, "Failed to consume purchase", ent:GetClass(), err)
            return false
        end
        state.live[ent] = nil
    end
    receipt.selling = true
    return true
end

--- Quotes the purchase and paid upgrades, excluding deposits and loose contents. Server only.
---@param ent BWBaseEntity # Shop item whose level may predate the current receipt format.
---@param receipt BWShopReceipt # Verified receipt for this exact instance.
---@return number|string total # Whole currency units invested, preserving large balances.
function MODULE:Investment(ent, receipt)
    if receipt.invested then return receipt.invested end
    local level = ent.GetUpgradeLevel and ent:GetUpgradeLevel() or 1
    return BW.Loader.Modules.shop:Investment(receipt.price, level)
end

--- Records a paid upgrade before raising the level, or an installed module at its paid price. Server only.
---@param ent BWBaseEntity # Live shop item receiving or losing the component.
---@param cost number|string # Positive whole units actually paid for this component.
---@param detached? boolean # True to subtract a removed module. Omit for an installation.
---@return boolean changed # False for an invalid receipt, cost or deduction below the original price.
function MODULE:AdjustInvestment(ent, cost, detached)
    local receipt = IsValid(ent) and liveReceipt(ent)
    local amount = big.Normalize(cost)
    if not receipt or receipt.selling or receipt.rewarded or not amount or big.Compare(amount, 0) <= 0 then return false end
    local total = big.Add(self:Investment(ent, receipt), amount, detached)
    if big.Compare(total, receipt.price) < 0 then return false end
    receipt.invested = total
    local raids = BW.Loader.Modules.raids
    if raids then raids:Track(ent, receipt) end
    return true
end

-- Only committed payments belong in the public raid earnings.
local function payDestruction(ent, receipt, ply, factions, ownership)
    if not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() then return end
    local key = ownership:GetKey(ply)
    local owner, ownerKey = ownership:GetObjectOwner(ent)
    if not key or not ownerKey or key == ownerKey then return end
    local group = ply:GetFaction()
    if group and (owner and ply:IsFactionMember(owner) or factions:OwnerFaction(ownerKey) == group) then return end

    local amount = big.Percent(MODULE:Investment(ent, receipt), BW.Config.Shop.DestructionPercent)
    if not amount or amount == 0 then return end
    receipt.rewarded = true
    local class = ent:GetClass()
    local reason = "Equipment destroyed " .. class
    local ok, err
    if receipt.deposit and receipt.deposit ~= 0 then
        -- A failed cash drop still needs the owner's receipt for the pending deposit.
        ok, err = ply:AddMoney(amount, reason, ply)
    else
        ok, err = creditAndClose(ply, ent, receipt, amount, reason, ownerKey)
    end
    if not ok then
        BW.Log.error(tag, "Destruction reward rejected", class, err)
        return
    end
    return amount
end

--- Credits the player responsible for destroying hostile purchased property. Server only. Returns nothing.
---@param ent BWBaseEntity # Lethally damaged item, still present after spilling its contents.
---@param attacker Entity # Damage source, or the initiator of the current auto-ignited fire.
function MODULE:RewardDestruction(ent, attacker)
    local receipt = liveReceipt(ent)
    if not receipt or receipt.selling or receipt.rewarded or ent:Health() > 0 then return end
    local modules = BW.Loader.Modules
    local factions, ownership = modules.factionmanager, modules.ownership
    if not factions or not ownership then return end
    local ply = factions:DamagePlayer(attacker)
    local amount = payDestruction(ent, receipt, ply, factions, ownership)
    -- The last hit can end the raid immediately, even when the payment failed.
    if modules.raids then modules.raids:Destroyed(ent, receipt, ply, amount) end
    if not amount or not ply or not IsValid(ply) or not IsValid(ent) then return end
    local text = BW.TextFor(ply).Shop
    ply:Notify(BW.NotifyType.Success, string.Interpolate(text.Destroyed, {
        item = text.Items[ent:GetClass()] or ent.PrintName, currency = BW.Config.Economy.Currency, amount = big.Decimal(amount)
    }))
end

--- Computes the same resale amount for an explicit sale or disconnected-owner cleanup. Server only.
---@param price number|string # Verified cost including paid upgrades, in whole currency units.
---@param role string # Seller's role at sale or disconnect time.
---@param health integer # Remaining hit points immediately before removal.
---@param maximum integer # Maximum hit points. Objects without health use the full role rate.
---@param deposit? number|string # Cash returned in full for a manual bank sale. Omit for equipment alone.
---@return number|string? amount # Whole-unit payout rounded down, or nil for an invalid role rate.
function MODULE:SaleValue(price, role, health, maximum, deposit)
    local rates = BW.Config.Shop.SellPercent
    local percent = rates[role] or rates.user
    local amount = big.ProratedPercent(price, percent, health, maximum)
    if not amount then BW.Log.warn(tag, "Invalid SellPercent for", role, percent) end
    if amount and deposit then return big.Add(amount, deposit) end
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

--- Keep the seller's role through the grace period. All disconnects use the same sale terms. Server only. Returns nothing.
---@param ply Player # Departing player, still valid in PlayerDisconnected.
---@param key string # Verified account key captured before the ownership session ended.
function MODULE:Depart(ply, key)
    if ply:IsBot() then return end
    local record = {}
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

--- Sells an expired or out-of-world purchase at its current owner's rate. Server only.
---@param ent Entity # Live purchase to remove after successful settlement.
---@param receipt BWShopReceipt # Live payment for this exact instance.
---@param owner Player? # Current online owner, or nil during disconnect grace.
---@param product? string # Catalog ID for an out-of-world sale. Omit for a normal timer expiry.
---@return boolean settled # True when the item can be removed, false if the payment needs a retry.
function MODULE:AutoSell(ent, receipt, owner, product)
    if receipt.selling or receipt.upgrading or receipt.storing or receipt.rewarded then return false end
    if not owner or not IsValid(owner) then
        -- Use the existing offline payout queue, including after an involuntary disconnect.
        receipt.autoSale = true
        return true
    end
    --- The shop requires the profile and notification methods before selling equipment.
    ---@cast owner BWShopSeller
    local amount = self:SaleValue(self:Investment(ent, receipt), BW.RoleID(owner), ent:Health(), ent:GetMaxHealth(), receipt.deposit)
    if not amount then return false end
    receipt.selling = true
    local class = product or ent:GetClass()
    if amount ~= 0 then
        local sold, err = self:Sell(owner, ent, class, receipt, amount)
        if not sold then
            receipt.selling = nil
            BW.Log.warn(tag, "Auto-sale failed for", class, err)
            return false
        end
    end
    if IsValid(owner) then
        local text = BW.TextFor(owner)
        owner:Notify(BW.NotifyType.Info, string.Interpolate(product and text.Shop.OutOfWorld or text.Boosters.Sold, {
            item = text.Shop.Items[class] or class, amount = big.Decimal(amount), currency = BW.Config.Economy.Currency
        }))
    end
    return true
end

local function compensation(receipt)
    if not receipt.covered then return end
    if receipt.autoSale then
        local role = receipt.departure and receipt.departure.role or "user"
        local amount = MODULE:SaleValue(receipt.invested or receipt.price, role, receipt.health, receipt.maximum, receipt.deposit)
        if amount and amount ~= 0 then return amount end
        return
    end
    local deposit = receipt.deposit or 0
    if receipt.cleanup then return big.Add(receipt.price, deposit) end
    if not receipt.abandoned then return deposit end
    local exit = receipt.departure
    local sale = MODULE:SaleValue(receipt.invested or receipt.price, exit and exit.role or "user", receipt.health, receipt.maximum)
    return big.Add(sale or 0, deposit)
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
    if destroyed then
        if not receipt.selling and receipt.deposit and receipt.deposit ~= 0 then
            -- A physical drop failed. Preserve only the unclaimed cash for the normal payout queue.
            receipt.covered, receipt.price, receipt.invested = true, 0, nil
        elseif db:Query("DELETE FROM bw_shop_refunds WHERE id=? AND pending=0", { receipt.id }) then
            return
        end
    end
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
    ply:Notify(BW.NotifyType.Success, string.Interpolate(BW.TextFor(ply).Shop.Refunded, {
        amount = big.Decimal(total), currency = BW.Config.Economy.Currency
    }))
end

local function process()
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
    util.AddNetworkString(BW.Config.Shop.SellAllMessage)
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
        state.live, state.removed = {}, {}
    end
    state.waiting = {}
    local rows = assert(db:Query("SELECT DISTINCT owner FROM bw_shop_refunds WHERE pending=1"))
    for _, row in ipairs(rows) do state.waiting[row.owner] = true end
    self:Hook("EntityRemoved", removed)
    self:Hook("PreCleanupMap", beginCleanup)
    self:Hook("PostCleanupMap", endCleanup)
    self:Timer("Payments", 1, 0, process)
    if next(state.removed) then self:Timer("Settle", 0.1, 1, settle) end
end
