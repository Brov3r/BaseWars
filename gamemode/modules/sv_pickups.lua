---@class BWPickupPlayer : Player # Player with the server profile methods needed for cash drops.
---@field GetMoney fun(self: BWPickupPlayer): number|string|nil # Exact balance, or nil until the profile is available.
---@field RemoveMoney fun(self: BWPickupPlayer, amount: number|string, reason: string): boolean, string? # Debits the exact amount, returning false and a reason if the write fails.
---@field Notify fun(self: BWPickupPlayer, id: integer, text: string) # Displays a private card for the player.

---@class BWPickups : BWModule # Creates funded cash pickups and individual weapon cases on the server.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Pickups"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "database", "bigint", "loadout" }

local tag = "[Pickups]"
local mins, maxs = Vector(-16, -16, -10), Vector(16, 16, 10)

--- Checks the player's state and sweeps a pickup-sized hull to avoid dropping through walls. Server only.
---@param ply BWPickupPlayer # Player voluntarily dropping an item in front of them.
---@return Vector? position # Safe position, or nil after notifying the player why the drop was refused.
function MODULE:GetDropPosition(ply)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    local text = BW.TextFor(ply).Commands
    if not ply:Alive() or ply:InVehicle() or ply:GetObserverMode() ~= OBS_MODE_NONE then
        ply:Notify(BW.NotifyType.Error, text.CannotDrop)
        return
    end

    local start = ply:WorldSpaceCenter()
    local trace = util.TraceHull({
        start = start, endpos = start + ply:GetAimVector() * 48,
        mins = mins, maxs = maxs, filter = ply, mask = MASK_SOLID
    })
    if trace.StartSolid or trace.AllSolid or trace.Fraction < 0.5 or not util.IsInWorld(trace.HitPos) then
        ply:Notify(BW.NotifyType.Error, text.NoSpace)
        return
    end
    return trace.HitPos
end

--- Requires usable physics before transferring any resources. Server only.
---@param class string # Pickup entity registered by the gamemode.
---@param position Vector # World position chosen on the server.
---@return Entity? pickup # Spawned pickup, or nil if creation or physics initialization failed.
local function spawnPickup(class, position)
    local pickup = ents.Create(class)
    if IsValid(pickup) then
        pickup:SetPos(position)
        pickup:Spawn()
        if IsValid(pickup) and not pickup:IsMarkedForDeletion() then
            -- Public drops never acquire ownership. BWDropper only identifies the original victim.
            if IsValid(pickup:GetPhysicsObject()) then return pickup end
            pickup:Remove()
        end
    end
    BW.Log.warn(tag, "Could not spawn", class, "at", position)
end

---@class BWStoredCase # Server snapshot of a deposited weapon case.
---@field class string # Registered weapon class from the original case.
---@field ammo integer # Reserve rounds originally packed with the weapon.
---@field price? number|string # Original paid cost when the case came from a factory or shop.
---@field dropper? string # Original account for loot credit, absent for untracked cases.

--- Restores previously funded loot without debiting another wallet or inventory. Server only.
---@param position Vector # Safe drop origin chosen by the storage entity.
---@param contents BWStoredCase|number|string # Case snapshot or exact positive cash amount.
---@return BWMoneyPickup|BWWeaponCase|nil pickup # Locked pickup for the caller to release after commit, or nil on failure.
function MODULE:PrepareDrop(position, contents)
    local case = type(contents) == "table"
    local drop = spawnPickup(case and "spawned_weapon" or "spawned_money", position)
    if not drop then return end
    --- Only the two physical pickup classes are created here.
    ---@cast drop BWMoneyPickup|BWWeaponCase
    drop.collecting = true
    -- Prevent the output from feeding straight back into this or a neighboring container.
    drop.BWStorageExit = CurTime() + 1
    if case then
        --- Table snapshots select spawned_weapon.
        ---@cast drop BWWeaponCase
        drop:SetWeaponClass(contents.class)
        drop.BWCasePrice = contents.price
        drop:SetAmmoCount(contents.ammo)
        drop.BWDropper = contents.dropper
    else
        --- Exact amounts select spawned_money.
        ---@cast drop BWMoneyPickup
        --- Case tables are handled by the preceding branch.
        ---@cast contents string|number
        local ok, err = drop:SetAmount(contents)
        if not ok then
            drop:Remove()
            BW.Log.warn(tag, "Stored cash rejected", err)
            return
        end
    end
    return drop
end

--- Unlocks a batch of cases together or discards all provisional drops. Server only. Returns nothing.
---@param drops BWWeaponCase[] # Locked pickups prepared from the same bin.
---@param cancel? boolean # True to cancel a failed sale, otherwise release the loot.
function MODULE:FinishCases(drops, cancel)
    for i, drop in ipairs(drops) do
        if IsValid(drop) and not drop:IsMarkedForDeletion() then
            if cancel then
                drop:Remove()
            else
                drop.collecting = nil
                local angle = i * 2.39996323
                drop:GetPhysicsObject():SetVelocity(Vector(math.cos(angle) * 90, math.sin(angle) * 90, 75))
            end
        end
    end
end

--- Reserves physical cases before the shop commits a sale. Server only.
---@param origin Vector # World center recorded before the bin disappears.
---@param cases BWStoredCase[] # Server snapshots to restore with their original ammunition.
---@param destroyed? boolean # On destruction release every possible case even at the engine's entity limit.
---@return BWWeaponCase[]? drops # Locked pickups, or nil if a sale could not restore every case.
function MODULE:PrepareCases(origin, cases, destroyed)
    local drops = {}
    for _, contents in ipairs(cases) do
        local drop = self:PrepareDrop(origin, contents)
        if drop then
            drops[#drops + 1] = drop
        elseif not destroyed then
            self:FinishCases(drops, true)
            return
        end
    end
    return drops
end

--- Packs a non-loadout weapon without changing the owner's inventory or reserve. Server only.
---@param ply Player # Owner whose spawn weapons are exempt.
---@param weapon Weapon # Inventory item to pack into an individual case.
---@param position Vector # Server-selected position for this case.
---@return BWWeaponCase? case # New case, or nil for invalid weapons, spawn items or failed creation.
function MODULE:CreateWeapon(ply, weapon, position)
    if not IsValid(weapon) then return end
    local class = weapon:GetClass()
    local loadout = BW.Loader.Modules.loadout
    --- The loadout dependency tracks the classes actually granted to this player.
    ---@cast loadout BWLoadout
    if loadout:IsSpawnWeapon(ply, class) then return end

    local case = spawnPickup("spawned_weapon", position)
    if not case then return end
    --- The spawned_weapon data table stores one class and its share of reserve ammo.
    ---@cast case BWWeaponCase
    case:SetWeaponClass(class)
    case.BWCasePrice = weapon.BWCasePrice
    if not ply:IsBot() then case.BWDropper = ply:SteamID64() end
    return case
end

--- Unlocks a cash pickup only after the database commits the exact debit. Server only.
---@param ply BWPickupPlayer # Player whose balance funds the pickup.
---@param position Vector # Server-selected position for the cash.
---@param amount number|string # Positive normalized integer in currency units.
---@param reason string # Audit reason distinguishing voluntary drops from deaths.
---@return BWMoneyPickup? pickup # Funded pickup, or nil on creation or debit failure.
function MODULE:CreateMoney(ply, position, amount, reason)
    if not IsValid(ply) or amount == 0 then return end
    local money = spawnPickup("spawned_money", position)
    if not money then return end
    --- Only the cash pickup exposes SetAmount and the collection lock.
    ---@cast money BWMoneyPickup
    money.collecting = true
    local ok, err = money:SetAmount(amount)
    if ok then ok, err = ply:RemoveMoney(amount, reason) end
    if not ok then
        money:Remove()
        BW.Log.warn(tag, "Cash drop rejected for", ply, err)
        return
    end
    if reason == "Death drop" and not ply:IsBot() then
        money.BWDropper = ply:SteamID64()
        if money.BWDropper then money.BWXPAmounts = { [money.BWDropper] = amount } end
    elseif reason == "Money drop" then
        -- Keep attribution separate from loot credit, even after the donor disconnects.
        money.BWDonor = ply:IsBot() and ("bot:" .. ply:UserID()) or ply:SteamID64()
        money.BWDonorName = ply:Nick():gsub("%c", " ")
    end
    money.collecting = nil
    return money
end
