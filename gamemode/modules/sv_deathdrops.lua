---@class BWDeathDrops : BWModule # Creates server-owned pickups once per normal death.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Death Drops"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "bigint", "pickups", "reputation" }

local tag = "[Death Drops]"
---@type BWPickups # Active pickup provider resolved when the loader starts this module.
local pickups

-- A group can explicitly disable one kind of pickup while inheriting the other.
local function setting(overrides, key)
    if overrides and overrides[key] ~= nil then return overrides[key] end
    return BW.Config.Economy.DeathDrops[key]
end

--- Sends each eligible weapon away from the cash in a different direction. Server only.
---@param ply Player # Owner whose spawn weapons are exempt.
---@param weapon Weapon # Inventory item to pack into an individual case.
---@param position Vector # Origin shared by all pickups from this death.
---@param index integer # Inventory position used to spread cases without counting them first.
---@return BWWeaponCase? case # New case, or nil for invalid weapons, spawn items or failed creation.
local function dropWeapon(ply, weapon, position, index)
    local case = pickups:CreateWeapon(ply, weapon, position)
    if not case then return end
    local angle = index * 2.39996323 -- Golden angle in radians.
    case:GetPhysicsObject():SetVelocity(Vector(math.cos(angle) * 90, math.sin(angle) * 90, 75))
    return case
end

--- Shares each primary reserve only between successfully created cases. Server only. Returns nothing.
---@param ply Player # Victim whose inventory is still available before the engine clears it.
---@param position Vector # Origin shared by all pickups from this death.
local function dropWeapons(ply, position)
    ---@type table<number, BWWeaponCase[]> # Successfully spawned cases grouped by primary ammo ID.
    local pools = {}
    for index, weapon in ipairs(ply:GetWeapons()) do
        local case = dropWeapon(ply, weapon, position, index)
        local ammo = case and weapon:GetPrimaryAmmoType()
        if case and ammo and ammo >= 0 then
            local pool = pools[ammo] or {}
            pools[ammo] = pool
            pool[#pool + 1] = case
        end
    end

    -- Rounds live in a shared reserve, even when several weapons use that ammo type.
    for ammo, pool in pairs(pools) do
        local count = ply:GetAmmoCount(ammo)
        if count > 0 then
            local share, remainder = math.floor(count / #pool), count % #pool
            for index, case in ipairs(pool) do
                case:SetAmmoCount(share + (index <= remainder and 1 or 0))
            end
            ply:RemoveAmmo(count, ammo)
        end
    end
end

--- Uses the HUD's compact notation for amounts that would overwhelm the card. Server only. Returns nothing.
---@param ply BWPickupPlayer # Victim whose funds were successfully committed.
---@param digits string # Exact positive decimal amount debited, without currency or separators.
local function notifyLoss(ply, digits)
    if not BW.NotifyType or not IsValid(ply) or ply:IsBot() then return end
    local economy, text = BW.Config.Economy, BW.TextFor(ply)
    local amount
    if #digits > 64 then
        amount = string.Interpolate(text.HUD.CompactAmount, {
            first = digits:sub(1, 1), fraction = digits:sub(2, 4), exponent = #digits - 1
        })
    else
        local first = (#digits - 1) % 3 + 1
        local groups = digits:sub(first + 1):gsub("(%d%d%d)", economy.Separator .. "%1")
        amount = digits:sub(1, first) .. groups
    end
    ply:Notify(BW.NotifyType.Warning, string.Interpolate(text.MoneyLost, {
        currency = economy.Currency, amount = amount
    }))
end

--- Makes the pickup usable only after committing the exact debit. Server only. Returns nothing.
---@param ply BWPickupPlayer # Victim whose balance supplies the money.
---@param position Vector # Center of the victim's hull at death.
---@param percent number # Group or default percentage of the balance above the protected minimum.
local function dropMoney(ply, position, percent)
    local balance = ply:GetMoney()
    if not balance then return end
    local big = BW.Loader.Modules.bigint
    --- The bigint dependency preserves large balances during threshold and percentage calculations.
    ---@cast big BWBigInt
    local minimum = big.Normalize(BW.Config.Economy.DeathDrops.MinBalance)
    if not minimum or big.Compare(minimum, 0) < 0 then
        BW.Log.warn(tag, "Invalid MinBalance")
        return
    end
    if big.Compare(balance, minimum) < 0 then return end

    -- Preserve an explicit zero and validate the base rate before clamping the adjusted rate.
    if percent == 0 then return end
    local amount
    if big.Percent(10000, percent) then
        local karma = BW.Loader.Modules.database:GetPlayerData(ply, "Karma")
        local level = BW.Loader.Modules.reputation:Level(karma)
        amount = big.Percent(big.Add(balance, minimum, true), math.Clamp(percent + level.DropDelta, 0, 100))
        local cap = BW.Config.Economy.DeathDrops.MaxLoss
        if amount and big.Compare(amount, cap) > 0 then amount = cap end
    end
    if not amount then
        BW.Log.warn(tag, "Invalid MoneyPercent for", BW.RoleID(ply), percent)
        return
    end
    if amount == 0 then return end

    if pickups:CreateMoney(ply, position, amount, "Death drop") then
        notifyLoss(ply, big.Decimal(amount))
    end
end

--- Reads the inventory before cleanup without interrupting the base death handler. Server only. Returns nothing.
---@param mod BWDeathDrops # Tracks deaths already processed for this life across hot reloads.
---@param ply BWPickupPlayer # Player who died normally, excluding silent team changes.
local function onDeath(mod, ply)
    if not IsValid(ply) or mod.State[ply] then return end
    mod.State[ply] = true
    ply:ShouldDropWeapon(false)
    if BW.IsJailed(ply) then return end
    local position = ply:WorldSpaceCenter()
    if not util.IsInWorld(position) then return end

    local role = BW.Role(BW.RoleID(ply))
    local settings = role and role.DeathDrops
    if setting(settings, "Weapons") then dropWeapons(ply, position) end
    if not setting(settings, "Money") then return end
    local percent = setting(settings, "MoneyPercent")
    if type(percent) ~= "number" then
        BW.Log.warn(tag, "Missing or non-numeric MoneyPercent for", BW.RoleID(ply))
        return
    end
    dropMoney(ply, position, percent)
end

local function reset(mod, ply)
    mod.State[ply] = nil
end

--- Attaches pickup handling to normal deaths only. Server only. Returns nothing.
function MODULE:Init()
    local provider = assert(BW.Loader.Modules.pickups)
    --- The loader restarts this module whenever its pickup dependency changes.
    ---@cast provider BWPickups
    pickups = provider
    self:Hook("DoPlayerDeath", onDeath)
    self:Hook("PlayerSpawn", reset)
    self:Hook("PlayerDisconnected", reset)
end
