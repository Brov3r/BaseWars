---@class BWActivityLog : BWModule # Reports confirmed purchases and Sandbox prop spawns to the server console.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Activity Log"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "ownership", "bigint" }

---@type BWOwnership # Provides verified SteamID64 strings and map-local bot keys.
local ownership
---@type BWBigInt # Preserves every digit of the charged price, including large integer strings.
local big

local function actor(ply)
    -- Keep player-controlled names on one line and distinguish unauthenticated connections.
    local key = ownership:GetKey(ply) or ("user:" .. ply:UserID())
    return string.format("%q [%s]", ply:Nick():gsub("%c+", " "), key)
end

--- Logs one committed purchase from any shop command route. Server only. Returns nothing.
---@param ply Player # Buyer whose debit succeeded.
---@param item BWShopItem # Server catalog entry used to create the purchased object.
---@param price number|string # Exact normalized price in whole currency units.
function MODULE:Purchase(ply, item, price)
    local logs = BW.Loader.Modules.adminlogs
    if logs and IsValid(ply) then
        logs:Record("purchases", ply, nil, string.Interpolate(BW.Config.Text.Admin.Events.Buy,
            { item = item.ID, price = big.Decimal(price) }))
    end
    if not BW.Config.ServerLogs.ShopPurchases or not IsValid(ply) then return end
    BW.Log.info("[Shop]", actor(ply), "purchased", item.ID, "for", BW.Config.Economy.Currency .. big.Decimal(price))
end

--- Watches completed Sandbox spawns so shop products and map objects do not generate spawn entries. Server only. Returns nothing.
function MODULE:Init()
    ownership = assert(BW.Loader.Modules.ownership)
    big = assert(BW.Loader.Modules.bigint)
    self:Hook("PlayerSpawnedProp", function(_, ply, _model, ent)
        if not BW.Config.ServerLogs.PropSpawns or not IsValid(ply) or not ply:IsPlayer() then return end
        if not IsValid(ent) or ent:IsMarkedForDeletion() or ent:CreatedByMap() then return end
        local model = ent:GetModel()
        if not model or model == "" then return end
        BW.Log.info("[Props]", actor(ply), "spawned", model:gsub("%c+", " "), "at", ent:GetPos())
    end)
end
