---@class BWCosmeticShop : BWModule # Authorizes private purchases, sales, outfit changes and player gifts.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Cosmetic Shop"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "database", "cosmetics", "requeststats", "modelinventory" }

local receiver

---@type BWDatabase # Commits ownership and coin changes together.
local database
---@type BWCosmetics # Resolves server prices and controls the actual body slots.
local cosmetics
---@type BWModelInventory # Keeps Workshop receipts separate from tradeable static items.
local modelInventory
local channel, limits
local schema = [[CREATE TABLE IF NOT EXISTS bw_cosmetic_inventory (
    owner TEXT NOT NULL, item TEXT NOT NULL, PRIMARY KEY (owner, item)
)]]
local owned = "SELECT 1 FROM bw_cosmetic_inventory WHERE owner = ? AND item = ?"
local insert = "INSERT OR IGNORE INTO bw_cosmetic_inventory (owner, item) VALUES (?, ?)"
local sellItem = [[DELETE FROM bw_cosmetic_inventory WHERE owner = ? AND item = ?
    AND NOT EXISTS (SELECT 1 FROM bw_cosmetics WHERE owner = ? AND item = ?)]]

local function reply(ply, request, ok, message, selection)
    if not IsValid(ply) then return end
    net.Start(channel)
    net.WriteUInt(request, 16)
    net.WriteBool(ok)
    net.WriteString(message or "")
    if selection then net.WriteString(selection) end
    net.Send(ply)
end

local function inventory(ply, request, owner)
    local rows = database:Query("SELECT item FROM bw_cosmetic_inventory WHERE owner = ?", { owner })
    if not rows then return reply(ply, request, false, BW.TextFor(ply).Cosmetics.Unavailable) end
    local selections = {}
    for _, row in ipairs(rows) do
        if cosmetics:GetShopItem(row.item) then
            selections[#selections + 1] = cosmetics:PackSelection(ply, row.item)
        end
    end
    if not modelInventory:Append(owner, selections) then
        return reply(ply, request, false, BW.TextFor(ply).Cosmetics.Unavailable)
    end
    -- A Workshop key can take 208 bytes with its terminator. Leave room for the packet header.
    local pageSize = 300
    for first = 1, math.max(1, #selections), pageSize do
        local last = math.min(first + pageSize - 1, #selections)
        net.Start(channel)
        net.WriteUInt(request, 16)
        net.WriteBool(true)
        net.WriteString("")
        net.WriteBool(last == #selections)
        net.WriteUInt(last - first + 1, 10)
        for i = first, last do net.WriteString(selections[i]) end
        net.Send(ply)
    end
end

-- The buyer pays for a single insert under the final owner's key. No intermediate copy can be equipped or traded.
local function purchase(buyer, target, balance, id, item)
    local text = BW.TextFor(buyer).Cosmetics
    if balance < item.Price then return false, text.Funds end
    local owner = target:SteamID64()
    local ok, reason = database:CommitCoinPurchase(buyer, item.Price, function(db)
        local rows, problem = db:Query(insert, { owner, id })
        if not rows then return false, problem end
        local changed, err = db:QueryValue("SELECT changes()")
        if err then return false, err end
        if changed ~= 1 then return false, "duplicate" end
        return true
    end)
    if ok then
        local achievements = BW.Loader.Modules.achievements
        if achievements then
            achievements:Record(buyer, "cosmetics")
            if buyer ~= target then achievements:Record(buyer, "gifts") end
        end
        return true
    end
    if reason == "duplicate" then return false, buyer == target and text.Duplicate or text.RecipientOwns end
    BW.Log.error("[CosmeticShop] Purchase failed", buyer:SteamID64(), owner, id, reason)
    return false, text.Failed
end

local function sell(ply, owner, id)
    local text = BW.TextFor(ply).Cosmetics
    local amount = cosmetics:GetSellPrice(ply, id)
    if not amount then return false, text.Changed end
    -- Check durable equipment even before the outfit finishes loading. Only one deleted copy earns coins.
    local ok, reason = database:GrantRewards({ [owner] = { Coins = amount } }, "Cosmetic sale", function(db)
        local rows, problem = db:Query(sellItem, { owner, id, owner, id })
        if not rows then return false, problem end
        local changed, err = db:QueryValue("SELECT changes()")
        if err then return false, err end
        if changed ~= 1 then return false, "equipped" end
        return true
    end)
    if not ok then
        if reason == "equipped" then return false, text.RemoveFirst end
        BW.Log.error("[CosmeticShop] Sale failed", owner, id, reason)
        return false, text.Failed
    end
    local achievements = BW.Loader.Modules.achievements
    if achievements then achievements:Record(ply, "cosales") end
    return true, string.Interpolate(text.Sale.Sold, { item = text.Items[id], coins = cosmetics:FormatCoins(amount, ply) })
end

local function change(ply, owner, balance, action, id, values)
    local text = BW.TextFor(ply).Cosmetics
    if not ply:Alive() or BW.IsJailed(ply) then return false, text.State end
    local item = cosmetics:GetShopItem(id)
    if not item then return false, text.Changed end
    if action == "buy" then
        local ok, reason = purchase(ply, ply, balance, id, item)
        if not ok then return false, reason end
        return true, string.Interpolate(text.Bought, { item = text.Items[id] }), cosmetics:PackSelection(ply, id)
    end

    local has, err = database:QueryValue(owned, { owner, id })
    if err then return false, text.Unavailable end
    if not has then return false, text.NotOwned end
    local key, worn = cosmetics:GetLayer(ply, id)
    if action == "sell" then
        if worn then return false, text.RemoveFirst end
        return sell(ply, owner, id)
    end
    local ok, reason
    local achievements = BW.Loader.Modules.achievements
    if action == "equip" then
        if not key then return false, text.Full end
        ok, reason = cosmetics:Equip(ply, id)
        if ok and achievements and not worn then achievements:Record(ply, "outfit") end
    elseif not key or not worn then
        -- An old button must never clear or adjust a newer item in the same layer.
        return false, text.Changed
    elseif action == "fit" then
        ok, reason = cosmetics:SaveFit(ply, id, values)
        if ok and achievements then achievements:Record(ply, "tailor") end
        if ok then return true, text.Saved, cosmetics:PackSelection(ply, id) end
    else
        ok, reason = cosmetics:Unequip(ply, key)
    end
    if not ok then
        BW.Log.error("[CosmeticShop] Outfit change failed", owner, id, reason)
        return false, text.Failed
    end
    return true
end

-- Optional RGB (24 bits) and paired trail percentages (16 bits) have distinct lengths, including together.
local fitBits = 3 * 8 + 3 * 9 + 8
local function receive(bits, ply)
    if not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() or not ply:IsFullyAuthenticated() then return "denied" end
    if bits < 64 or bits > (4 + 10 + 207) * 8 then return "invalid" end
    local request, action, id = net.ReadUInt(16), net.ReadString(), net.ReadString()
    local extra = bits - (4 + #action + #id) * 8
    local trailFit = extra == fitBits + 16 or extra == fitBits + 40
    if request == 0 then return "invalid" end
    if action == "fit" then
        if extra ~= fitBits and extra ~= fitBits + 24 and not trailFit then return "invalid" end
    elseif extra ~= 0 then
        return "invalid"
    end
    local modelAction = action == "modelbuy" or action == "modelequip" or action == "modeloff"
    if action == "inspect" then
        if #id > 20 or not id:match("^[1-9]%d*$") then return "invalid" end
    elseif modelAction then
        if #id > 207 or not id:match("^model:%d+:models/") then return "invalid" end
    elseif action == "list" then
        if id ~= "" then return "invalid" end
    elseif action ~= "buy" and action ~= "sell" and action ~= "equip" and action ~= "unequip" and action ~= "fit" then
        return "invalid"
    elseif #id > 64 or not id:match("^[a-z0-9_%-]+$") then
        return "invalid"
    end

    local now, text = RealTime(), BW.TextFor(ply).Cosmetics
    local limit = limits[ply] or {}
    limits[ply] = limit
    local key = action == "list" and "read" or action == "inspect" and "inspect" or "write"
    if limit[key] and now < limit[key] then
        if not limit.warned or now >= limit.warned then
            limit.warned = now + 0.5
            reply(ply, request, false, text.Wait)
        end
        return "limited"
    end
    limit[key] = now + (key == "read" and 0.5 or key == "inspect" and 1 or 0.25)
    local cfg = BW.Config.Cosmetics
    if not cfg.Enabled or not cfg.Shop.Enabled then return reply(ply, request, false, text.Unavailable) end
    local values
    if action == "fit" then
        values = {}
        for i = 1, 7 do
            local v = i <= 3 and net.ReadInt(8) or net.ReadUInt(i == 7 and 8 or 9)
            local low, high = cosmetics:FitBounds(i)
            if v < low or v > high then return "invalid" end
            values[i] = v
        end
        if extra >= fitBits + 24 then values[8] = net.ReadUInt(24) end
        if trailFit then
            local item = cosmetics:GetShopItem(id)
            if not item or not item.Trail then return "invalid" end
            for i = 9, 10 do
                local v = net.ReadUInt(8)
                local low, high = cosmetics:FitBounds(i)
                if v < low or v > high then return "invalid" end
                values[i] = v
            end
        end
    end
    local balance = database:GetPlayerData(ply, "Coins")
    if balance == nil then return reply(ply, request, false, text.Unavailable) end
    local owner = ply:SteamID64()
    if action == "list" then return inventory(ply, request, owner) end
    if action == "inspect" then
        modelInventory:Inspect(ply, id, function(ok, message, paths)
            if limits[ply] == limit then reply(ply, request, ok, message, paths) end
        end)
        return
    end
    if modelAction then return reply(ply, request, modelInventory:Change(ply, action, id)) end
    reply(ply, request, change(ply, owner, balance, action, id, values))
end

local function recipient(ply, token)
    if token == "" then return end
    local id = token:match("^#(%d+)$")
    local match
    for _, other in ipairs(player.GetHumans()) do
        if IsValid(other) and not BW.IsHidden(other, ply) and not BW.IsHidden(ply, other)
            and ((id and tostring(other:UserID()) == id) or (not id and other:Nick():lower() == token:lower())) then
            if match then return end
            match = other
        end
    end
    if match ~= ply and IsValid(match) and match:IsFullyAuthenticated() then return match end
end

local function ownershipChanged(ply, id, gained)
    -- Request zero is reserved for a private change initiated outside the open menu.
    net.Start(channel)
    net.WriteUInt(0, 16)
    net.WriteBool(gained)
    net.WriteString(gained and cosmetics:PackSelection(ply, id) or id)
    net.Send(ply)
end

local function gift(ply, target, id)
    local t = BW.TextFor(ply).Cosmetics
    local item = cosmetics:GetShopItem(id)
    if not item then return false, t.Changed end
    local from, to = ply:SteamID64(), target:SteamID64()
    local has, err = database:QueryValue(owned, { from, id })
    if err then return false, t.Failed end
    if not has then return false, t.NotOwned end
    -- Check durable selections as well, even while the sender's outfit is still loading.
    local worn, problem = database:QueryValue("SELECT 1 FROM bw_cosmetics WHERE owner = ? AND item = ?", { from, id })
    if problem then return false, t.Failed end
    if worn then return false, t.RemoveFirst end
    local ok, reason = database:Transaction(function(db)
        -- The unique owner/item key prevents a gift from overwriting an existing copy.
        local rows, failure = db:Query("UPDATE OR IGNORE bw_cosmetic_inventory SET owner = ? WHERE owner = ? AND item = ?",
            { to, from, id })
        if not rows then return false, failure end
        if db:QueryValue("SELECT changes()") ~= 1 then return false, "duplicate" end
        return true
    end)
    if not ok then return false, reason == "duplicate" and t.RecipientOwns or t.Failed end
    ownershipChanged(ply, id, false)
    ownershipChanged(target, id, true)
    return true
end

--- Resolves one online recipient and privately confirms a permanent transfer. Server only. Returns nothing.
---@param ply BWCommandPlayer # Authenticated sender supplied by the rate-limited command router.
---@param token string # Exact nickname or #UserID of another visible human player.
---@param kind "coins"|"item"|"purchase" # Transfer coins, give an existing item or pay for a new gift.
---@param value string # Positive decimal coin amount or stable cosmetic ID.
function MODULE:Give(ply, token, kind, value)
    if not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() or not ply:IsFullyAuthenticated() then return end
    local cfg, t = BW.Config.Cosmetics, BW.TextFor(ply).Cosmetics
    local function reject(message) ply:Notify(BW.NotifyType.Error, message) end
    if not cfg.Enabled or not cfg.Shop.Enabled or BW.IsJailed(ply) then return reject(t.Unavailable) end
    local target = recipient(ply, token)
    if not target then return reject(t.Recipient) end
    local balance = database:GetPlayerData(ply, "Coins")
    if not balance or not database:GetPlayerData(target, "Coins") then return reject(t.Unavailable) end
    local other = BW.TextFor(target).Cosmetics
    local sent, received, values, amount
    if kind == "coins" then
        local n = value:match("^%d+$") and tonumber(value)
        if not n or n < 1 or n > 9007199254740991 then return reject(t.Amount) end
        if n > balance then return reject(t.Funds) end
        if not database:TransferPlayerData(ply, target, "Coins", n, "Coin transfer") then return reject(t.Failed) end
        sent, received = t.CoinsSent, other.CoinsReceived
        amount = n
        values = { coins = cosmetics:FormatCoins(n, ply) }
    elseif kind == "purchase" then
        if not ply:Alive() then return reject(t.State) end
        local item = cosmetics:GetShopItem(value)
        if not item then return reject(t.Changed) end
        local ok, reason = purchase(ply, target, balance, value, item)
        if not ok then return reject(reason) end
        ownershipChanged(target, value, true)
        sent, received = t.GiftBought, other.GiftReceived
        values = { item = t.Items[value], coins = cosmetics:FormatCoins(item.Price, ply) }
    elseif kind == "item" then
        local ok, reason = gift(ply, target, value)
        if not ok then return reject(reason) end
        sent, received = t.GiftSent, other.GiftReceived
        values = { item = t.Items[value] }
    else
        return reject(t.Unavailable)
    end
    values.player = target:Nick()
    ply:Notify(BW.NotifyType.Success, string.Interpolate(sent, values))
    values.player = ply:Nick()
    if amount then values.coins = cosmetics:FormatCoins(amount, target) else values.item = other.Items[value] end
    target:Notify(BW.NotifyType.Success, string.Interpolate(received, values))
end

--- Opens the private inventory endpoint and its persistent ownership table. Server only. Returns nothing.
function MODULE:Init()
    database = assert(BW.Loader.Modules.database)
    cosmetics = assert(BW.Loader.Modules.cosmetics)
    modelInventory = assert(BW.Loader.Modules.modelinventory)
    assert(database:Query(schema))
    channel, limits = BW.Config.Cosmetics.Shop.Message, {}
    util.AddNetworkString(channel)
    ---@type BWRequestStats # Records inventory requests and rejected changes.
    local stats = assert(BW.Loader.Modules.requeststats)
    receiver = stats:Watch(channel, receive)
    net.Receive(channel, receiver)
    self:Hook("PlayerDisconnected", function(_, ply) limits[ply] = nil end)
end

--- Releases this endpoint before Lua refresh. Server only. Returns nothing.
function MODULE:Shutdown()
    if channel and net.Receivers[channel:lower()] == receiver then net.Receivers[channel:lower()] = nil end
end
