---@class BWShopItem # One physical product in a configured shop category.
---@field ID string # Unique command argument and key in Text.Shop.Items.
---@field Class? string # Scripted entity class selected by the server catalog. Omit for prop_physics.
---@field Model string # Mounted physics model used for both the preview and placement.
---@field Price integer|string # Positive whole currency units, using decimal strings beyond Lua's safe range.
---@field Level? integer # Minimum player level, omitted for unrestricted levels.
---@field Role? string # Minimum group in the role hierarchy, omitted for unrestricted groups.
---@field Limit? integer # Maximum live copies of this product per owner. Omit for no product-specific cap.
---@field FreezeOnPurchase? boolean # Freeze eligible purchases on delivery. Omit to use the shop default.

---@class BWShop : BWModule # Shares purchase requirements between the Q menu and server commands.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Shop"
MODULE.Author = "Brov3r"
MODULE.Dependencies = SERVER and { "database", "ownership", "spawnrestrictions", "bigint", "refunds" } or { "playerdata", "bigint" }

---@type BWBigInt # Preserves decimal price strings across the two realms.
local big

--- Binds the exact arithmetic used by catalog prices. Shared. Returns nothing.
function MODULE:Init()
    big = assert(BW.Loader.Modules.bigint)
end

--- Separates the exact charge from its short label on cards and receipts. Shared.
---@param item BWShopItem # Catalog entry with a whole price in currency units.
---@return number|string? price # Exact positive integer, or nil for an invalid price.
---@return string? amount # Formatted amount without currency, or nil for an invalid price.
function MODULE:GetPrice(item)
    local price = big.Normalize(item.Price)
    if not price or big.Compare(price, 0) <= 0 then return nil, nil end
    if type(price) == "number" and price < 10000 then
        return price, string.Comma(price, BW.Config.Economy.Separator)
    end
    local digits = big.Decimal(price)

    -- Round only the leading digits. Carry 999.5K into 1M without converting the full balance.
    local text = BW.Config.Text.Shop
    local exponent = #digits - 1
    local lead = math.floor((tonumber(digits:sub(1, 4)) + 5) / 10)
    if lead == 1000 then lead, exponent = 100, exponent + 1 end
    local suffix = text.Suffixes[math.floor(exponent / 3)]
    local split = suffix and exponent % 3 + 1 or 1
    local head = tostring(lead)
    local amount = head:sub(1, split)
    local fraction = head:sub(split + 1):gsub("0+$", "")
    if fraction ~= "" then
        amount = string.Interpolate(text.Fraction, { whole = amount, fraction = fraction })
    end
    return price, string.Interpolate(suffix and text.Compact or text.Exponent, {
        amount = amount, suffix = suffix, exponent = exponent
    })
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
---@return string message # Localized reason for a purchase rejected by at least one lock.
function MODULE:LockMessage(item, levelLocked, roleLocked)
    local text = BW.Config.Text.Shop
    local template = levelLocked and text.NeedLevel or text.NeedRole
    if levelLocked and roleLocked then template = text.NeedBoth end
    return string.Interpolate(template, {
        item = text.Items[item.ID], level = item.Level, role = text.Roles[item.Role] or item.Role
    })
end
