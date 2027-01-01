---@class BWShopItem # One physical product in a configured shop category.
---@field ID string # Unique command argument and key in Text.Shop.Items.
---@field Class? string # Scripted entity class selected by the server catalog. Omit for prop_physics.
---@field Model string # Mounted physics model used for both the preview and placement.
---@field ModelScale? number # Positive size multiplier for a world pickup and its placement bounds. Defaults to 1.
---@field Price integer|string # Positive whole currency units, using decimal strings beyond Lua's safe range.
---@field Level? integer # Minimum player level, omitted for unrestricted levels.
---@field Role? string # Minimum group in the role hierarchy, omitted for unrestricted groups.
---@field Limit? integer # Maximum live copies of this product per owner. Omit for no product-specific cap.
---@field FreezeOnPurchase? boolean # Freeze eligible purchases on delivery. Omit to use the shop default.
---@field PowerOutput? integer # Rated output in watts. Only generator listings supply this field.
---@field PowerRadius? integer # Supply radius in Source units, required for generators only.
---@field PowerUsage? integer # Continuous draw in watts for powered consumers only.
---@field Machine? table # Operating limits for automation equipment and single-use raid devices.
---@field Printer? BWPrinterSettings # Casing and production rates for money printers only.
---@field Turret? BWTurretSettings # Battery and firing parameters for automated defenses only.
---@field Dispenser? string # Public use action, health or ammo. Omit for passive equipment.
---@field Storage? string # Physical drops accepted by a public container, cash or cases.
---@field Media? "radio"|"tv" # Standalone audio or video player. Omit for equipment without playback.
---@field BWInfoHeight? number # Local height of the equipment label in Source units. Omit to use the entity default.
---@field Supply? string # Single-use action for portable supplies. Omit for all other products.
---@field Ammo? integer # Reserve units supplied with a shop weapon case, zero if omitted.
---@field BoxPhysics? boolean # Use the model bounds for collision when a scripted product lacks a physics mesh.
---@field InitialHealth? integer # Starting and maximum HP for equipment. Other products use class defaults.

---@class BWShop : BWModule # Shares purchase requirements between the Q menu and server commands.
---@field products table<string, BWShopItem> # Current catalog by stable product ID on each realm.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Shop"
MODULE.Author = "Brov3r"
MODULE.Dependencies = SERVER and { "database", "ownership", "spawnrestrictions", "bigint", "refunds" } or { "playerdata", "bigint" }

---@type BWBigInt # Preserves decimal price strings across the two realms.
local big

--- Quotes the funded value of equipment using the original receipt and installed ranks. Shared.
---@param price number|string # Base payment without inventory or deposits.
---@param level integer # Installed rank starting at one.
---@return number|string total # Base price plus each individually rounded payment.
function MODULE:Investment(price, level)
    local total = price
    for i = 2, level do
        total = big.Add(total, big.Percent(price, BW.Config.Equipment.Levels[i].Cost))
    end
    return total
end

--- Resolves model and upgrade gates together for the next order or a transfer. Shared.
---@param ent Entity # Catalog equipment being evaluated.
---@param level integer # Requested equipment rank from one through five.
---@return integer required # Minimum profile level for the model at this rank.
function MODULE:RequiredLevel(ent, level)
    local item = self.products[ent:GetClass()]
    local cfg = BW.Config.Equipment
    local levels = ent.Printer and cfg.PrinterLevels or cfg.DeviceLevels
    return math.max(item and item.Level or 1, levels[level] or 1)
end

-- Keep the original price and deadline when the catalog reloads with new settings.
local function syncPurchases(active, item)
    if not active or not item.Class or item.Class == "prop_physics" then return end
    local price = big.Normalize(item.Price)
    for ent, receipt in pairs(active) do
        if IsValid(ent) and type(receipt) == "table" then
            local override = receipt.price ~= price and big.Decimal(receipt.price) or ""
            if ent:GetNWString("bw_PaidPrice", "") ~= override then ent:SetNWString("bw_PaidPrice", override) end
            if ent.IsBWBase and ent.SetupAutoSale then ent:SetupAutoSale() end
        end
    end
end

--- Binds the catalog arithmetic and preserves resale quotes across price changes. Shared. Returns nothing.
function MODULE:Init()
    big = assert(BW.Loader.Modules.bigint)
    if SERVER then
        self:Hook("CPPIAssignOwnership", function(mod, ply, ent)
            if IsValid(ply) and IsValid(ent) and not mod:CanReceive(ply, ent) then return false end
        end)
    end
    self.products = {}
    for _, category in ipairs(BW.Config.Shop.Categories) do
        for _, item in ipairs(category.Items) do
            self.products[item.ID] = item
            if SERVER then syncPurchases(self.State[item.ID], item) end
        end
    end
end

if SERVER then
    --- Evaluates per-model and combined owner caps against live purchases. Server only.
    ---@param ply Player # Authenticated buyer or recipient of the equipment.
    ---@param item BWShopItem # Server catalog entry for the requested model.
    ---@param skip? Entity # Already tracked item to omit when reassigning ownership.
    ---@return integer? limit # Binding cap if full, otherwise nil.
    function MODULE:FullLimit(ply, item, skip)
        local cfg, ownership = BW.Config.Equipment, BW.Loader.Modules.ownership
        local limit
        if item.Printer then
            limit = 0
            local level = ply:GetLevel() or 0
            for _, required in ipairs(cfg.PrinterSlots) do
                if level >= required then limit = limit + 1 end
            end
        elseif item.Turret then
            limit = cfg.TurretLimit
        end
        local perModel = item.Limit
        if not limit and not perModel then return end
        local same, total = 0, 0
        for id, active in pairs(self.State) do
            local model = self.products[id]
            if id == item.ID or model and (item.Printer and model.Printer or item.Turret and model.Turret) then
                for ent in pairs(active) do
                    if ent ~= skip and IsValid(ent) and not ent:IsMarkedForDeletion() and ownership:GetObjectOwner(ent) == ply then
                        total = total + 1
                        if id == item.ID then same = same + 1 end
                    end
                end
            end
        end
        if perModel and same >= perModel then return perModel end
        if limit and total >= limit then return limit end
    end

    --- Checks established shop equipment before an ownership change. Server only.
    ---@param ply Player # Prospective online owner.
    ---@param ent Entity # Object offered for transfer.
    ---@return boolean allowed # False for a busy, locked or over-limit product.
    function MODULE:CanReceive(ply, ent)
        local id = ent:GetClass()
        local tracked = self.State[id]
        if not tracked or not tracked[ent] then return true end
        local item = self.products[id]
        if not item or not self:ActiveReceipt(ent) then return false end
        local level = ply:GetLevel() or 0
        local locked, restricted = self:GetLocks(item, level, BW.RoleID(ply))
        if locked or restricted or self:FullLimit(ply, item, ent) then return false end
        return not ent.GetUpgradeLevel or level >= self:RequiredLevel(ent, ent:GetUpgradeLevel())
    end

    --- Checks that a purchased entity is live and free for a new interaction. Server only.
    ---@param ent Entity # Catalog instance whose class matches the product ID.
    ---@return BWShopReceipt? receipt # Paid receipt, nil for provisional, busy or destroyed objects.
    function MODULE:ActiveReceipt(ent)
        if not IsValid(ent) or ent:IsMarkedForDeletion() or ent:Health() <= 0 then return end
        local active = self.State[ent:GetClass()]
        local receipt = active and active[ent]
        if type(receipt) == "table" and not receipt.selling and not receipt.rewarded
            and not receipt.storing and not receipt.upgrading then return receipt end
    end

    --- Finds a paid station in range belonging to the target's current owner. Server only.
    ---@param ent Entity # Equipment receiving the effect.
    ---@param class string # Station class in the shop catalog.
    ---@param planned? table # Stations allocated power in this grid pass, or nil to use current power.
    ---@return BWMachine? source # One matching station or nil when the equipment is outside coverage.
    function MODULE:CoveringMachine(ent, class, planned)
        local stations = self.State[class]
        if not stations or not next(stations) then return end
        local owner = BW.Loader.Modules.ownership:GetObjectOwner(ent)
        if not IsValid(owner) then return end
        local pos = ent:GetPos()
        for station in pairs(stations) do
            if IsValid(station) and (planned and planned[station] or not planned and station:IsPowered())
                and pos:DistToSqr(station:GetPos()) <= station:GetMachineRange() ^ 2
                and station:MachineOwner() == owner then return station end
        end
    end

    --- Traces the player's aim or verifies a context click from the current eye position. Server only.
    ---@param ply Player # Living player requesting a sale or upgrade.
    ---@param args string[] # Empty for aim or the clicked index, three coordinates and, for sales, the quote checksum.
    ---@param property string # Server-selected Sandbox property name for a context request.
    ---@return Entity? target # First entity in reach, or nil on malformed, blocked or mismatched clicks.
    function MODULE:EquipmentTarget(ply, args, property)
        local eye, distance = ply:EyePos(), BW.Config.Shop.Distance
        local direction = ply:GetAimVector()
        if #args > 0 then
            if #args ~= (property == "bw_sell" and 5 or 4) then return end
            local x, y, z = tonumber(args[2]), tonumber(args[3]), tonumber(args[4])
            if not x or not y or not z then return end
            local dx, dy, dz = x - eye.x, y - eye.y, z - eye.z
            local length = math.sqrt(dx * dx + dy * dy + dz * dz)
            if not (length > 0 and length <= distance + 1) then return end
            direction = Vector(dx / length, dy / length, dz / length)
        end

        -- The cursor can move while the menu is open. Never fall back to a different object.
        local hit = util.TraceLine({
            start = eye, endpos = eye + direction * distance, filter = ply, mask = MASK_SOLID
        })
        if not hit or not hit.Hit or hit.StartSolid then return end
        local ent = hit.Entity
        if not ent or not IsValid(ent) then return end
        if #args > 0 and (tostring(ent:EntIndex()) ~= args[1]
            or not gamemode.Call("CanProperty", ply, property, ent)) then return end
        return ent
    end
end

--- Updates the cached names of BaseWars equipment on language changes. Client only. Returns nothing.
function MODULE:RefreshLabels()
    for _, group in ipairs(BW.Config.Shop.Categories) do
        for _, item in ipairs(group.Items) do
            if item.Class and item.Class:sub(1, 3) == "bw_" then
                local stored = scripted_ents.GetStored(item.Class)
                local name = BW.Config.Text.Shop.Items[item.ID]
                if name and stored and (stored.t.Author == MODULE.Author or stored.t.Base == "bw_booster_base") then
                    stored.t.PrintName = name
                    language.Add(item.Class, name)
                end
            end
        end
    end
end

--- Resolves jar subclasses after entity registration and on Lua refresh. Shared.
---@return table<string, BWBooster> products # Live class definitions keyed by their matching shop ID.
function MODULE:BoosterDefinitions()
    local products = {}
    for _, group in ipairs(BW.Config.Shop.Categories) do
        for _, item in ipairs(group.Items) do
            local stored = item.Class and scripted_ents.GetStored(item.Class)
            local def = stored and stored.t
            if def and def.Base == "bw_booster_base" then
                assert(item.ID == item.Class and def.BoosterDuration > 0 and def.BoosterDuration < math.huge
                    and BW.Config.Palette[def.BoosterColor] and def.BoosterIcon and def.PrintName,
                    "Invalid booster " .. item.ID)
                products[item.ID] = def
            end
        end
    end
    return products
end

--- Separates the exact charge from its short label on cards and receipts. Shared.
---@param item BWShopItem # Catalog entry with a whole price in currency units.
---@param ply? Player # Intended reader of the price on the server. Omit for local UI or English server output.
---@return number|string? price # Exact positive integer, or nil for an invalid price.
---@return string? amount # Formatted amount without currency, or nil for an invalid price.
function MODULE:GetPrice(item, ply)
    local price = big.Normalize(item.Price)
    if not price or big.Compare(price, 0) <= 0 then return nil, nil end
    if type(price) == "number" and price < 10000 then
        return price, string.Comma(price, BW.Config.Economy.Separator)
    end
    return price, big.Compact(price, nil, ply)
end

--- Checks the two locks independently so both unmet requirements can be shown. Shared.
---@param item BWShopItem # Product from the local catalog.
---@param level integer? # Current profile level, or nil while waiting for synchronization.
---@param group string # Buyer's active role ID from BW.RoleID.
---@return boolean levelLocked # True when the required level has not been reached.
---@return boolean roleLocked # True for an unmet role or a broken or cyclic parent chain.
function MODULE:GetLocks(item, level, group)
    local levelLocked = item.Level ~= nil and (level or 0) < item.Level
    if not item.Role then return levelLocked, false end

    local admin = BW.Loader.Modules.admin
    --- The client receives the same role IDs and parent links as the server.
    ---@cast admin { Roles?: table<string, table> }, +nil
    local roles, matched = admin and admin.Roles or BW.Config.Roles, false
    local parents = BW.Config.Shop.RoleParents
    -- Require a valid path to the root even when the requested role matches before a cycle.
    for _ in pairs(roles) do
        local role = roles[group]
        if not role then return levelLocked, true end
        matched = matched or group == item.Role
        local parent = parents[group] or role.Inherits
        if not parent then return levelLocked, not matched end
        group = parent
    end
    return levelLocked, true
end

--- Explains the unmet requirements shown on a locked card. Shared.
---@param item BWShopItem # Locked product from the current catalog.
---@param levelLocked boolean # True if the buyer has not reached the minimum level.
---@param roleLocked boolean # True if the buyer lacks the required role.
---@param ply? Player # Intended reader on the server. Defaults to English there and the local language on clients.
---@return string message # Localized reason for a purchase rejected by at least one lock.
function MODULE:LockMessage(item, levelLocked, roleLocked, ply)
    local text = BW.TextFor(ply).Shop
    local template = levelLocked and text.NeedLevel or text.NeedRole
    if levelLocked and roleLocked then template = text.NeedBoth end
    return string.Interpolate(template, {
        item = text.Items[item.ID], level = item.Level, role = text.Roles[item.Role] or item.Role
    })
end
