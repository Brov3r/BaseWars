---@class BWShopBuyer : BWCommandPlayer # Server player whose loaded profile funds a shop purchase.
---@field GetLevel fun(self: BWShopBuyer): integer? # Current level, or nil until the profile loads.
---@field HasMoney fun(self: BWShopBuyer, amount: number|string): boolean # True if the exact balance covers the price.
---@field RemoveMoney fun(self: BWShopBuyer, amount: number|string, reason: string): boolean, string? # Commits the debit or returns false and a failure reason.
---@field AddMoney fun(self: BWShopBuyer, amount: number|string, reason: string, actor: Player): boolean, string? # Credits a cancelled upgrade or reports why the refund failed.

local padding = Vector(1, 1, 1)

--- Resolves only products listed in a server category. Server only.
---@param id string # Product ID from the command, never a model path.
---@return BWShopItem? item # Matching product, or nil for an unknown ID.
local function lookup(id)
    for _, category in ipairs(BW.Config.Shop.Categories) do
        for _, item in ipairs(category.Items) do
            if item.ID == id then return item end
        end
    end
end

local function untrack(ent, active)
    active[ent] = nil
end

local function freezePurchase(ply, ent, item)
    local freeze = item.FreezeOnPurchase
    if freeze == nil then freeze = BW.Config.Shop.FreezeOnPurchase end
    local protection = BW.Loader.Modules.propprotection
    --- Spawn restrictions load this policy before the shop accepts purchases.
    ---@cast protection BWPropProtection
    if not freeze or not protection:CanFreeze(ent) then return end

    -- Some models have independently simulated parts beyond the root body.
    for i = 0, ent:GetPhysicsObjectCount() - 1 do
        local phys = ent:GetPhysicsObjectNum(i)
        if IsValid(phys) and phys:IsMotionEnabled() then
            phys:EnableMotion(false)
            ply:AddFrozenPhysicsObject(ent, phys)
        end
    end
end

local function overlapsPlayer(low, high, liftedBuyer)
    -- Only a pad moves its buyer to a separately checked position above the purchase.
    for _, other in player.Iterator() do
        if other ~= liftedBuyer and IsValid(other) and other:Alive()
            and util.IsBoxIntersectingBox(low, high, other:WorldSpaceAABB()) then
            return true
        end
    end
    return false
end

local function place(ply, ent, scale, directional)
    local mins, maxs = ent:GetModelBounds()
    if scale then mins, maxs = mins * scale, maxs * scale end
    if directional then
        ent:SetAngles(Angle(0, ply:EyeAngles().y, 0))
        mins, maxs = ent:GetRotatedAABB(mins, maxs)
    end
    local offset, half = (mins + maxs) * 0.5, (maxs - mins) * 0.5 + padding
    local start = ply:EyePos()
    local target = start + ply:GetAimVector() * BW.Config.Shop.Distance
    -- Prefer a clean fit, especially for movable purchases.
    local tr = util.TraceHull({
        start = start, endpos = target, mins = -half, maxs = half, filter = ply, mask = MASK_SOLID
    })
    local function tryCenter(center)
        local pos = center - offset
        if not util.IsInWorld(center) or overlapsPlayer(pos + mins, pos + maxs) then return false end
        ent:SetPos(pos)
        return true
    end
    if not tr.StartSolid and not tr.AllSolid and not tr.HitSky and tryCenter(tr.HitPos) then return true end

    -- In tight bases the hull may already touch a wall at eye height. Keep the center
    -- on the visible side of the map surface, but let the casing intersect walls and props.
    local protection = BW.Loader.Modules.propprotection
    local aim = util.TraceLine({
        start = start, endpos = target, mask = MASK_SOLID,
        filter = function(other) return other ~= ply and not protection:IsProp(other) end
    })
    if not aim or aim.StartSolid or aim.AllSolid or aim.HitSky then return false end

    -- The aim ray can end above the floor while the lower half of a tall purchase is underground.
    -- Sweep a thin slice of the footprint down to its base, then check headroom after lifting it.
    local function fitHeight(center)
        local reach = vector_up * (half.z - padding.z)
        local probe = {
            start = center, endpos = center - reach, mask = MASK_SOLID, filter = ply,
            mins = Vector(-half.x, -half.y, -padding.z), maxs = Vector(half.x, half.y, padding.z)
        }
        local trace = util.TraceHull
        local floor = trace(probe)
        if floor.StartSolid or floor.AllSolid then
            -- On a slope the uphill edge can already be underground at mid-height.
            -- Start higher only if the center can reach that height without crossing a ceiling.
            local top = center + reach
            local headroom = util.TraceLine({ start = center, endpos = top, mask = MASK_SOLID, filter = ply })
            if headroom.Hit or headroom.StartSolid or headroom.AllSolid then return false end
            probe.start = top
            floor = trace(probe)
        end
        if floor.StartSolid or floor.AllSolid then
            -- A side wall can cover both slices. A center line is sufficient only on level ground.
            trace = util.TraceLine
            reach = vector_up * half.z
            probe.start = center
            probe.mins, probe.maxs, probe.endpos = nil, nil, center - reach
            floor = trace(probe)
            if floor.Hit and floor.HitNormal.z < 0.999 then return false end
        end
        if floor.StartSolid or floor.AllSolid or floor.HitSky then return false end
        if floor.Hit then center = floor.HitPos + reach end
        probe.endpos = center + reach
        local ceiling = trace(probe)
        if ceiling.Hit or ceiling.StartSolid or ceiling.AllSolid then return false end
        return tryCenter(center)
    end
    if not aim.Hit then return fitHeight(target) end
    local normal = aim.HitNormal
    if not normal then return false end
    local clearance = math.abs(normal.x) * half.x + math.abs(normal.y) * half.y + math.abs(normal.z) * half.z
    return fitHeight(aim.HitPos + normal * clearance) or fitHeight(aim.HitPos + normal)
end

--- Finishes placement and ownership before committing the balance change. Server only.
---@param ply BWShopBuyer # Verified buyer with sufficient funds.
---@param item BWShopItem # Server-selected model and price.
---@param ent Entity # Provisional object removed by the caller on any failure.
---@param ownership BWOwnership # Server authority that selects and verifies the configured provider.
---@param receipt BWShopReceipt # Exact price validated before spawning the item and recorded for resale.
---@return boolean paid # True only after the profile debit succeeds.
---@return string? message # Private rejection text, or nil on success.
---@return Vector? landing # New buyer position above a paid spawn pad, otherwise nil.
local function purchase(ply, item, ent, ownership, receipt)
    local text = BW.TextFor(ply).Shop
    ent:SetModel(item.Model)
    local landing
    if item.ID == "bw_spawnpoint" then
        local pads = BW.Loader.Modules.spawnpoint
        --- The shop must never fall back to aimed placement for a spawn pad.
        ---@cast pads BWSpawnPoint, +nil
        if not pads then return false, text.Unavailable end
        landing = pads:Place(ply, ent)
        if not landing then return false, BW.TextFor(ply).Equipment.Ground end
    else
        if not place(ply, ent, item.ModelScale, item.Machine and item.Machine.Directional) then
            return false, text.NoSpace
        end
        ent:Spawn()
        if item.ModelScale and IsValid(ent) and not ent:IsMarkedForDeletion() then
            -- Rebuild the pickup's physics at its final size before checking for overlap.
            ent:SetModelScale(item.ModelScale, 0)
            ent:Activate()
        end
    end
    if not IsValid(ent) or ent:IsMarkedForDeletion() or not IsValid(ent:GetPhysicsObject()) then
        return false, text.Unavailable
    end
    -- The initialized physics mesh can be larger than the preview bounds.
    local low, high = ent:WorldSpaceAABB()
    if overlapsPlayer(low, high, landing and ply) then return false, text.NoSpace end
    local paid, err
    if item.Class == "spawned_weapon" then
        -- Public cases have no owner or resale receipt. Block use and bin deposits during payment.
        if not weapons.GetStored(item.ID) and not list.HasEntry("Weapon", item.ID) then return false, text.Unavailable end
        -- A script refresh cannot register new ammo until the next map initialization.
        if item.ID == "bw_weapon_gas_grenade" and game.GetAmmoID(BW.Config.Gas.Ammo) < 0 then
            return false, text.Unavailable
        end
        --- The server catalog selected the existing weapon pickup entity.
        ---@cast ent BWWeaponCase
        ent.collecting = true
        ent:SetWeaponClass(item.ID)
        ent.BWCasePrice = receipt.price
        if item.Ammo then ent:SetAmmoCount(item.Ammo) end
        paid, err = ply:RemoveMoney(receipt.price, "Shop purchase " .. item.ID)
        if paid then ent.collecting = nil end
    else
        if not ownership:SetObjectOwner(ent, ply, true) or not IsValid(ent) or ent:IsMarkedForDeletion()
            or ownership:GetObjectOwner(ent) ~= ply then
            return false, text.Unavailable
        end

        local refunds = BW.Loader.Modules.refunds
        --- The shop requires the server journal before accepting a debit.
        ---@cast refunds BWRefunds
        paid, err = refunds:Purchase(ply, ent, item.ID, receipt)
    end
    if not paid then
        BW.Log.warn("[Shop]", "Debit rejected for", ply, item.ID, err)
        return false, text.Unavailable
    end
    return true, nil, landing
end

--- Handles one rate-limited purchase from the Q menu, console or chat. Server only. Returns nothing.
---@param ply BWShopBuyer # Command sender validated by the commands module.
---@param args string[] # One catalog ID, with no price, model, position or owner supplied by the client.
return function(ply, args)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    local text, kind = BW.TextFor(ply).Shop, BW.NotifyType
    if BW.IsBuildBanned(ply) then return ply:ChatPrint(BW.TextFor(ply).Admin.BuildBlocked) end
    local shop, rules = BW.Loader.Modules.shop, BW.Loader.Modules.spawnrestrictions
    local ownership = BW.Loader.Modules.ownership
    --- The shop depends on server ownership even when CPPI is disabled.
    ---@cast ownership BWOwnership
    --- The shop must be active even for direct console purchases.
    ---@cast shop BWShop
    --- The same tab permission controls visibility and server access.
    ---@cast rules BWSpawnRestrictions
    local group = BW.RoleID(ply)
    if not shop or not rules or not rules:IsAllowed(group, "Tabs", "shop", true)
        or not ply:Alive() or ply:InVehicle() or ply:GetObserverMode() ~= OBS_MODE_NONE or ply:Team() == TEAM_SPECTATOR then
        ply:Notify(kind.Error, text.Unavailable)
        return
    end

    local item = lookup(args[1])
    local level = ply:GetLevel()
    if not item or not level then
        ply:Notify(kind.Error, text.Unavailable)
        return
    end
    local levelLocked, roleLocked = shop:GetLocks(item, level, group)
    if levelLocked or roleLocked then
        ply:Notify(kind.Error, shop:LockMessage(item, levelLocked, roleLocked, ply))
        return
    end
    local active = shop.State[item.ID]
    local limit = shop:FullLimit(ply, item)
    if limit then
        ply:Notify(kind.Error, string.Interpolate(text.LimitReached, { item = text.Items[item.ID], limit = limit }))
        return
    end
    local cost, amount = shop:GetPrice(item, ply)
    if not cost then
        BW.Log.warn("[Shop]", "Invalid price for", item.ID)
        ply:Notify(kind.Error, text.Unavailable)
        return
    end
    if not ply:HasMoney(cost) then
        ply:Notify(kind.Error, BW.TextFor(ply).Commands.InsufficientFunds)
        return
    end
    -- Only the server catalog chooses the entity class and corresponding Sandbox limit.
    local class = item.Class or "prop_physics"
    local raids = BW.Loader.Modules.raids
    if item.Machine and not item.PowerUsage and class ~= "bw_fake_money" then
        local key = ownership:GetKey(ply)
        local raid = raids and raids:Active(key)
        if not raids or item.Machine.RaidOnly and not raid or raid and not raid.attack.members[key] then
            return ply:Notify(kind.Error, BW.TextFor(ply).Machines.AttackOnly)
        end
        if class == "bw_power_leech" and not raid then
            return ply:Notify(kind.Error, BW.TextFor(ply).Machines.InvalidLeech)
        end
        if class == "bw_breach_drill" and not raid then
            return ply:Notify(kind.Error, BW.TextFor(ply).Machines.InvalidDrill)
        end
    end
    if class == "prop_physics" and raids and raids:InRaid(ply) then
        ply:Notify(kind.Error, BW.TextFor(ply).Raids.Restricted)
        return
    end
    local countType = class == "prop_physics" and "props" or "sents"
    if not ply:CheckLimit(countType) then return end
    if not util.IsValidModel(item.Model) or (not item.BoxPhysics and not util.IsValidProp(item.Model)) then
        BW.Log.warn("[Shop]", "Invalid prop model for", item.ID, item.Model)
        ply:Notify(kind.Error, text.Unavailable)
        return
    end

    local ent = ents.Create(class)
    if not IsValid(ent) then
        ply:Notify(kind.Error, text.Unavailable)
        return
    end
    -- A provider may raise an error during assignment. Never leave an unpaid object behind.
    local receipt = { price = cost }
    local ok, paid, message, landing = pcall(purchase, ply, item, ent, ownership, receipt)
    if not ok or not paid then
        if IsValid(ent) then ent:Remove() end
        if not ok then BW.Log.error("[Shop]", item.ID, tostring(paid)) end
        if IsValid(ply) then ply:Notify(kind.Error, message or text.Unavailable) end
        return
    end

    -- Keep live instances across Lua refresh, including when a limit is added to an existing product.
    if class ~= "spawned_weapon" then
        active = active or {}
        shop.State[item.ID] = active
        active[ent] = receipt
        if raids then raids:Track(ent, receipt) end
        ent:CallOnRemove("BW.Shop.Untrack", untrack, active)
    end
    local protection = BW.Loader.Modules.spawnprotection
    --- Only the confirmed purchase can end protection. Provisional assignments can still fail.
    ---@cast protection BWSpawnProtection, +nil
    if protection then protection:OnPurchase(ply) end
    ent:SetCreator(ply)
    if landing then
        -- The fixed pad stays out of Sandbox's list of objects the owner can unfreeze.
        ply:SetPos(landing)
    else
        freezePurchase(ply, ent, item)
    end
    ply:AddCount(countType, ent)
    ply:AddCleanup(countType, ent)
    local activity = BW.Loader.Modules.activitylog
    --- Logging may be unavailable while the server reloads modules.
    ---@cast activity BWActivityLog, +nil
    if activity then activity:Purchase(ply, item, cost) end
    local xp = BW.Loader.Modules.actionxp
    if xp then xp:Purchase(ply, item.ID, cost) end
    local achievements = BW.Loader.Modules.achievements
    if achievements then
        achievements:Record(ply, "purchases")
        if ent.IsBWElectric or ent.IsBWStorage then achievements:Record(ply, "equipment") end
        achievements:Record(ply, "spending", math.min(tonumber(cost), 1000000000))
    end
    --- Portable items have a deadline independent of who picks them up.
    ---@cast ent BWProtectedEntity
    local purchased = class == "spawned_weapon" and text.WeaponPurchased
        or item.Supply and BW.TextFor(ply).Supplies.Purchased
        or ent.IsBWBooster and BW.TextFor(ply).Boosters.Purchased or text.Purchased
    ply:Notify(kind.Success, string.Interpolate(purchased, {
        item = text.Items[item.ID], currency = BW.Config.Economy.Currency, amount = amount,
        seconds = ent.AutoSellTime
    }))
    local sound = BW.Config.Menu.SuccessSound
    if sound and sound ~= "" and not ply:IsBot() then
        local recipients = RecipientFilter()
        recipients:AddPlayer(ply)
        ply:EmitSound(sound, SNDLVL_NONE, 100, 1, CHAN_AUTO, 0, 1, recipients)
    end
end
