--- Splits a shared primary reserve before removing the active weapon. Server only.
---@param ply Player # Owner whose inventory still includes the weapon being dropped.
---@param ammo integer # Primary ammo ID, negative for a weapon without a reserve.
---@return integer share # Rounds for this case, including one leftover round if the split is uneven.
local function reserveShare(ply, ammo)
    if ammo < 0 then return 0 end
    local reserve = ply:GetAmmoCount(ammo)
    if reserve <= 0 then return 0 end

    local count = 0
    for _, weapon in ipairs(ply:GetWeapons()) do
        if IsValid(weapon) and not weapon:IsMarkedForDeletion() and weapon:GetPrimaryAmmoType() == ammo then
            count = count + 1
        end
    end
    return count > 0 and math.ceil(reserve / count) or 0
end

--- Exchanges the active non-loadout weapon for one case. Server only. Returns nothing.
---@param ply BWPickupPlayer # Player requesting a drop from their own inventory.
return function(ply)
    local pickups = assert(BW.Loader.Modules.pickups, "Pickups is unavailable")
    --- Resolve the active module on each invocation so a reload cannot leave a stale reference.
    ---@cast pickups BWPickups
    local position = pickups:GetDropPosition(ply)
    if not position then return end

    local text = BW.TextFor(ply).Commands
    local weapon = ply:GetActiveWeapon()
    if not IsValid(weapon) or weapon:IsMarkedForDeletion() or weapon:GetOwner() ~= ply then
        ply:Notify(BW.NotifyType.Error, text.DropWeapon)
        return
    end

    -- Match the case's pickup rules before taking anything out of the inventory.
    local class = weapon:GetClass()
    if not weapons.GetStored(class) and not list.HasEntry("Weapon", class) then
        ply:Notify(BW.NotifyType.Error, text.DropWeapon)
        return
    end
    local ammo = weapon:GetPrimaryAmmoType()
    local share = reserveShare(ply, ammo)
    local case = pickups:CreateWeapon(ply, weapon, position)
    if not case then
        ply:Notify(BW.NotifyType.Error, text.DropWeapon)
        return
    end

    -- StripWeapon has no return value and can invoke callbacks on the removed weapon.
    case.collecting = true
    local ok, err = pcall(ply.StripWeapon, ply, class)
    if not ok or (IsValid(weapon) and not weapon:IsMarkedForDeletion() and ply:GetWeapon(class) == weapon) then
        case:Remove()
        if not ok then BW.Log.error("[Commands]", "Failed to strip", class, err) end
        ply:Notify(BW.NotifyType.Error, text.CannotDrop)
        return
    end
    if share > 0 then
        local before = ply:GetAmmoCount(ammo)
        ply:RemoveAmmo(math.min(share, before), ammo)
        case:SetAmmoCount(math.max(0, before - ply:GetAmmoCount(ammo)))
    end
    case.collecting = nil
end
