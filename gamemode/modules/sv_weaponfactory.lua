---@class BWFactoryServer : BWModule # Authorizes private recipe selections and reserves one paid order per factory.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Weapon Factory"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "shop", "pickups", "bigint", "notify" }

local channel, shop, big, catalog
local recipes, sessions, nextRequest = {}, {}, {}

local function weapon(class)
    -- On a live script refresh, a SWEP can be present before its reserve is registered.
    local ammo = class == "bw_weapon_gas_grenade" and BW.Config.Gas.Ammo
        or class == "bw_weapon_c4" and BW.Config.C4.Ammo
    if ammo and game.GetAmmoID(ammo) < 0 then return false end
    return weapons.GetStored(class) or list.HasEntry("Weapon", class)
end

local function valid(recipe)
    if type(recipe) ~= "table" or type(recipe.Class) ~= "string" or #recipe.Class > 96
        or not recipe.Class:match("^[%w_%-]+$") then return false end
    local price = big.Normalize(recipe.Price)
    return price and big.Compare(price, 0) > 0 and #big.Decimal(price) <= 64
        and type(recipe.Seconds) == "number" and recipe.Seconds > 0 and recipe.Seconds <= 65535 and recipe.Seconds % 1 == 0
        and type(recipe.Ammo) == "number" and recipe.Ammo >= 0 and recipe.Ammo <= 2147483647 and recipe.Ammo % 1 == 0
end

-- SWEPs can register after module startup. Build the list on first use and after config refresh.
local function loadRecipes(config)
    if catalog == config then return end
    recipes, catalog = {}, config
    if type(config.TimeReductionPerUpgrade) ~= "number" or not (config.TimeReductionPerUpgrade >= 0
        and config.TimeReductionPerUpgrade <= 100) then
        BW.Log.error("[Weapon Factory]", "Invalid time reduction per upgrade")
        return
    end
    for i, recipe in ipairs(config.Recipes) do
        if valid(recipe) and weapon(recipe.Class) and #recipes < 255 then
            recipes[#recipes + 1] = {
                Class = recipe.Class, Price = big.Normalize(recipe.Price), Seconds = recipe.Seconds, Ammo = recipe.Ammo
            }
        else
            BW.Log.warn("[Weapon Factory]", "Invalid, unavailable or excess recipe", i)
        end
    end
end

local function duration(factory, recipe)
    local reduction = (factory:GetUpgradeLevel() - 1) * BW.Config.WeaponFactory.TimeReductionPerUpgrade
    return math.max(1, math.ceil(recipe.Seconds * (100 - reduction) / 100))
end

local function purchased(factory)
    local active = shop.State.bw_weapon_factory
    local receipt = active and active[factory]
    return type(receipt) == "table" and not receipt.selling and not receipt.upgrading and not receipt.rewarded
end

--- Send server prices and times only to the player using this station. Server only. Returns nothing.
---@param ply BWShopBuyer # Living player allowed to use the factory by the dispenser base.
---@param factory BWWeaponFactory # Purchased station that received this use event.
function MODULE:Open(ply, factory)
    if ply:IsBot() or not ply:IsConnected() or BW.IsBuildBanned(ply) or not purchased(factory) then return end
    local now = RealTime()
    local previous = sessions[ply]
    if previous and now < previous.opened + 0.35 then return end
    loadRecipes(BW.Config.WeaponFactory)
    local token = ((self.State.token or 0) + 1) % 4294967296
    self.State.token = token
    sessions[ply] = { factory = factory, token = token, opened = now, catalog = catalog }
    if #recipes == 0 then return ply:Notify(BW.NotifyType.Error, BW.TextFor(ply).WeaponFactory.Unavailable) end

    net.Start(channel)
    net.WriteUInt(token, 32)
    net.WriteEntity(factory)
    net.WriteUInt(#recipes, 8)
    for _, recipe in ipairs(recipes) do
        net.WriteString(recipe.Class)
        net.WriteString(big.Decimal(recipe.Price))
        net.WriteUInt(duration(factory, recipe), 16)
        net.WriteUInt(recipe.Ammo, 31)
    end
    net.Send(ply)
end

local function start(ply, factory, recipe)
    local text, kind = BW.TextFor(ply).WeaponFactory, BW.NotifyType
    if factory.BWFactoryOrder then return ply:Notify(kind.Info, text.Busy) end
    if not factory:IsPowered() then return ply:Notify(kind.Error, text.NoPower) end
    if not weapon(recipe.Class) then return ply:Notify(kind.Error, text.Unavailable) end
    -- Manufacturing a shop weapon must respect the same requirements as buying its case.
    local item = shop.products[recipe.Class]
    if item then
        local levelLocked, roleLocked = shop:GetLocks(item, ply:GetLevel(), BW.RoleID(ply))
        if levelLocked or roleLocked then
            return ply:Notify(kind.Error, shop:LockMessage(item, levelLocked, roleLocked, ply))
        end
    end
    if not ply:HasMoney(recipe.Price) then return ply:Notify(kind.Error, BW.TextFor(ply).Commands.InsufficientFunds) end

    -- Reserve before the debit so balance listeners cannot sell the factory or start another order.
    local seconds = duration(factory, recipe)
    local order = { class = recipe.Class, ammo = recipe.Ammo, price = recipe.Price }
    factory.BWFactoryOrder = order
    local ok, paid, err = pcall(ply.RemoveMoney, ply, recipe.Price, "Weapon factory " .. recipe.Class)
    if not ok or not paid then
        if IsValid(factory) then factory.BWFactoryOrder = nil end
        if ok then
            BW.Log.warn("[Weapon Factory]", "Debit rejected", ply, tostring(err))
        else
            BW.Log.error("[Weapon Factory]", "Debit failed", ply, tostring(paid))
        end
        if IsValid(ply) then ply:Notify(kind.Error, BW.TextFor(ply).Shop.Unavailable) end
        return
    end
    -- Destruction forfeits the order, including during payment callbacks.
    if not IsValid(factory) or factory:IsMarkedForDeletion() or factory:Health() <= 0 then return end
    order.firstSecond = CurTime() + 1
    factory:SetCraftDuration(seconds)
    factory:SetCraftRemaining(seconds)
    factory:SetCraftClass(order.class)
    if IsValid(ply) then
        ply:Notify(kind.Success, string.Interpolate(text.Started, {
            currency = BW.Config.Economy.Currency, amount = big.Decimal(recipe.Price)
        }))
    end
end

local function receive(bits, ply)
    if not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() or not ply:IsConnected() then return end
    local now = RealTime()
    if (nextRequest[ply] or 0) > now then return end
    nextRequest[ply] = now + 0.25
    local session = sessions[ply]
    if bits ~= 40 or not session or now > session.opened + 60 or net.ReadUInt(32) ~= session.token then return end
    session.token = nil
    if session.catalog ~= BW.Config.WeaponFactory then
        ply:Notify(BW.NotifyType.Info, BW.TextFor(ply).WeaponFactory.Unavailable)
        return
    end
    local recipe = recipes[net.ReadUInt(8)]
    local factory = session.factory
    if not recipe or not ply:Alive() or BW.IsBuildBanned(ply) or not IsValid(factory)
        or factory:GetClass() ~= "bw_weapon_factory" or not purchased(factory) or not factory:CanUse(ply) then return end
    start(ply, factory, recipe)
end

--- Bind the private selection handler and release departed players. Server only. Returns nothing.
function MODULE:Init()
    shop, big = BW.Loader.Modules.shop, BW.Loader.Modules.bigint
    channel = BW.Config.WeaponFactory.Message
    util.AddNetworkString(channel)
    net.Receive(channel, receive)
    self:Hook("PlayerDisconnected", function(_, ply)
        sessions[ply], nextRequest[ply] = nil, nil
    end)
end

--- Invalidate outstanding selections without disturbing paid orders on live entities. Server only. Returns nothing.
function MODULE:Shutdown()
    if channel and net.Receivers[channel:lower()] == receive then net.Receivers[channel:lower()] = nil end
    recipes, sessions, nextRequest, catalog = {}, {}, {}, nil
end
