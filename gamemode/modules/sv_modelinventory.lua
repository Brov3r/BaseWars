---@class BWModelInventory : BWModule # Owns durable Workshop receipts and the single worn player model per account.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Workshop Model Inventory"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "database", "workshopmodels" }

---@type BWDatabase # Commits each debit and its unique receipt together.
local db
---@type BWWorkshopModels # Authoritative host inspections and replicated player appearances.
local models
local quotes, pending = {}, {}
local schema = [[CREATE TABLE IF NOT EXISTS bw_cosmetic_models (
    owner TEXT NOT NULL, workshop_id TEXT NOT NULL, model TEXT NOT NULL, equipped INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (owner, workshop_id, model)
)]]
local insert = "INSERT OR IGNORE INTO bw_cosmetic_models (owner, workshop_id, model) VALUES (?, ?, ?)"
local owned = "SELECT 1 FROM bw_cosmetic_models WHERE owner = ? AND workshop_id = ? AND model = ?"
local worn = "SELECT workshop_id, model FROM bw_cosmetic_models WHERE owner = ? AND equipped = 1 LIMIT 1"
local equip = [[UPDATE bw_cosmetic_models SET equipped = (workshop_id = ? AND model = ?)
    WHERE owner = ? AND (equipped = 1 OR (workshop_id = ? AND model = ?))]]
local clear = "UPDATE bw_cosmetic_models SET equipped = 0 WHERE owner = ? AND workshop_id = ? AND model = ?"

local function restore(mod, ply)
    if not IsValid(ply) or ply:IsBot() or not BW.Config.Cosmetics.Enabled or not BW.Config.WorkshopModels.Enabled then return end
    if not ply:IsFullyAuthenticated() then
        if not next(pending) then
            mod:Timer("Authenticate", BW.Config.Database.RetryInterval, 1, function(active)
                local batch = pending
                pending = {}
                for target in pairs(batch) do restore(active, target) end
            end)
        end
        pending[ply] = true
        return
    end
    local rows = db:Query(worn, { ply:SteamID64() })
    local row = rows and rows[1]
    -- A refresh can retain the replicated receipt while losing the server-side model.
    -- Preserve an administrator's temporary override if it differs from the purchase.
    local id, path = models:Get(ply)
    if id and (not row or id ~= row.workshop_id or path ~= row.model) then return end
    if row and models:Accepts(row.workshop_id, row.model, false) then
        models:Restore(ply, row.workshop_id, row.model)
    end
end

--- Adds lightweight model keys to the private inventory without requesting any downloads. Server only.
---@param owner string # Authenticated SteamID64 of the inventory recipient.
---@param selections string[] # Outgoing cosmetic selection keys for this owner only.
---@return boolean loaded # False if storage failed and the listing must be retried.
function MODULE:Append(owner, selections)
    local rows = db:Query("SELECT workshop_id, model FROM bw_cosmetic_models WHERE owner = ?", { owner })
    if not rows then return false end
    for _, row in ipairs(rows) do
        selections[#selections + 1] = models:InventoryKey(row.workshop_id, row.model)
    end
    return true
end

--- Issues a private price quote only after the listen host has verified the pack. Server only. Returns nothing.
---@param ply Player # Authenticated shopper with a loaded coin balance.
---@param id string # Decimal Workshop item ID.
---@param callback fun(ok: boolean, message: string?, paths: string?) # Reports failure or returns the approved paths separated by pipes.
function MODULE:Inspect(ply, id, callback)
    local text, price = BW.TextFor(ply).Cosmetics, BW.Config.Cosmetics.Shop.ModelPrice
    quotes[ply] = nil
    if not ply:Alive() or BW.IsJailed(ply) then return callback(false, text.State) end
    if (db:GetPlayerData(ply, "Coins") or 0) < price then return callback(false, text.Funds) end
    local owner = ply:SteamID64()
    models:Inspect(ply, id, function(paths, reason)
        if BW.Loader.Modules.modelinventory ~= self or not IsValid(ply) or ply:SteamID64() ~= owner then return end
        if not paths then return callback(false, BW.TextFor(ply).WorkshopModels[reason] or text.Unavailable) end
        if price ~= BW.Config.Cosmetics.Shop.ModelPrice then return callback(false, text.Changed) end
        quotes[ply] = { id = id, price = price }
        callback(true, nil, table.concat(paths, "|"))
    end)
end

local function buy(ply, owner, id, path, item)
    local text, price = BW.TextFor(ply).Cosmetics, BW.Config.Cosmetics.Shop.ModelPrice
    local quote = quotes[ply]
    if not quote or quote.id ~= id or quote.price ~= price or not models:Accepts(id, path, true) then
        return false, text.Changed
    end
    if (db:GetPlayerData(ply, "Coins") or 0) < price then return false, text.Funds end
    local ok, reason = db:CommitCoinPurchase(ply, price, function(store)
        local rows, problem = store:Query(insert, { owner, id, path })
        if not rows then return false, problem end
        local changed, err = store:QueryValue("SELECT changes()")
        if err then return false, err end
        if changed ~= 1 then return false, "duplicate" end
        return true
    end)
    if ok then return true, text.Workshop.Bought, item end
    if reason == "duplicate" then return false, text.Duplicate end
    BW.Log.error("[ModelInventory]", "Purchase failed", owner, id, reason)
    return false, text.Failed
end

--- Purchases or toggles one exact player model through the rate-limited shop endpoint. Server only.
---@param ply Player # Authenticated shopper supplied by the shop receiver.
---@param action string # One of modelbuy, modelequip or modeloff.
---@param item string # Inventory key containing the requested Workshop ID and path.
---@return boolean accepted # False if validation, ownership or storage rejected the request.
---@return string? message # Private feedback, absent for silent equipment changes.
---@return string? selection # Purchased key for the private inventory, absent for other actions and failures.
function MODULE:Change(ply, action, item)
    local text = BW.TextFor(ply).Cosmetics
    if not ply:Alive() or BW.IsJailed(ply) then return false, text.State end
    local id, path = models:ParseKey(item)
    if not id or not path then return false, text.Changed end
    local owner = ply:SteamID64()
    if action == "modelbuy" then return buy(ply, owner, id, path, item) end
    local has, err = db:QueryValue(owned, { owner, id, path })
    if err then return false, text.Unavailable end
    if not has then return false, text.NotOwned end
    if action == "modeloff" then
        local current, currentPath = models:Get(ply)
        if current ~= id or currentPath ~= path then return false, text.Changed end
        if not db:Query(clear, { owner, id, path }) then return false, text.Failed end
        models:Reset(ply)
    elseif action == "modelequip" and models:Accepts(id, path, false) then
        -- One atomic statement replaces the active receipt. Only publish after SQLite succeeds.
        if not db:Query(equip, { id, path, owner, id, path }) then return false, text.Failed end
        models:Restore(ply, id, path)
    else
        return false, text.Changed
    end
    pending[ply] = nil
    return true
end

--- Restores purchased appearances after authentication without delaying normal spawns. Server only. Returns nothing.
function MODULE:Init()
    db = assert(BW.Loader.Modules.database)
    models = assert(BW.Loader.Modules.workshopmodels)
    assert(db:Query(schema))
    self:Hook("PlayerInitialSpawn", restore)
    self:Hook("PlayerDisconnected", function(_, ply) pending[ply], quotes[ply] = nil, nil end)
    for _, ply in ipairs(player.GetHumans()) do restore(self, ply) end
end
