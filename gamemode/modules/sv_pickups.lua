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
MODULE.Dependencies = { "database", "bigint", "loadout", "ownership" }

local tag = "[Pickups]"
local mins, maxs = Vector(-16, -16, -10), Vector(16, 16, 10)

--- Checks the player's state and sweeps a pickup-sized hull to avoid dropping through walls. Server only.
---@param ply BWPickupPlayer # Player voluntarily dropping an item in front of them.
---@return Vector? position # Safe position, or nil after notifying the player why the drop was refused.
function MODULE:GetDropPosition(ply)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    local text = BW.Config.Text.Commands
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
---@param ply Player # Player dropping this pickup. Collection remains open to other players.
---@return Entity? pickup # Spawned pickup, or nil if creation or physics initialization failed.
local function spawnPickup(class, position, ply)
    local pickup = ents.Create(class)
    if IsValid(pickup) then
        pickup:SetPos(position)
        pickup:Spawn()
        if IsValid(pickup) and not pickup:IsMarkedForDeletion() then
            if IsValid(pickup:GetPhysicsObject()) then
                local ownership = BW.Loader.Modules.ownership
                --- The loader resolves ownership before enabling drops.
                ---@cast ownership BWOwnership
                ownership:SetObjectOwner(pickup, ply)
                return pickup
            end
            pickup:Remove()
        end
    end
    BW.Log.warn(tag, "Could not spawn", class, "at", position)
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

    local case = spawnPickup("spawned_weapon", position, ply)
    if not case then return end
    --- The spawned_weapon data table stores one class and its share of reserve ammo.
    ---@cast case BWWeaponCase
    case:SetWeaponClass(class)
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
    local money = spawnPickup("spawned_money", position, ply)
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
    money.collecting = nil
    return money
end
