DeriveGamemode("sandbox")

GM.Name = "BaseWars"
GM.Version = "1.0.0"
GM.Author = "Brov3r"
GM.Website = "https://github.com/Brov3r/BaseWars"

BW = BW or {}

--- Builds matching profile field indices on both realms, independent of Lua table order. Shared.
---@return string[] keys # Synchronized field names indexed from one. Index zero ends a player's row.
---@return number layout # Checksum of the field names, types and visibility for detecting mismatched configurations.
---@return integer width # Number of bits used for each field index, including the row terminator.
function BW.ProfileSyncLayout()
    local fields = BW.Config.Database.Tables.Profile.Fields
    local keys, spec = {}, {}
    for key, field in pairs(fields) do
        if field.Sync then keys[#keys + 1] = key end
    end
    table.sort(keys)
    for i, key in ipairs(keys) do
        local field = fields[key]
        spec[i] = key .. ":" .. field.Type .. ":" .. field.Sync
    end
    return keys, tonumber(util.CRC(table.concat(spec, ","))), #keys <= 255 and 8 or 16
end

--- Limits custom poll choices to the range supported by the ballot receiver. Shared.
---@return integer limit # Maximum number of answers, clamped to two through six.
function BW.VoteOptionLimit()
    return math.Clamp(math.floor(tonumber(BW.Config.Admin.Votes.MaxOptions) or 6), 2, 6)
end

--- Checks if a vanished administrator should be absent from a viewer's world and player lists. Shared.
---@param ply Player # Player being displayed or selected.
---@param viewer? Player|table # Server-side recipient or console. Clients always use LocalPlayer.
---@return boolean hidden # False for the subject, authorized staff or a visible subject.
function BW.IsHidden(ply, viewer)
    if not BW.Config.Admin.Enabled or not IsValid(ply) or not ply:IsPlayer() then return false end
    local modules = BW.Loader.Modules
    if CLIENT then
        local admin = modules.admin
        return admin ~= nil and admin.Hidden ~= nil and admin.Hidden[ply:UserID()] == true
    end
    local service = modules.adminvanish
    return service ~= nil and service.Active[ply] ~= nil and viewer ~= ply
        and (not viewer or not modules.admin:Can(viewer, "vanish.see"))
end

--- Reads the server-issued building restriction for Sandbox and shop checks. Shared.
---@param ply Player # Player attempting to spawn or manipulate an object.
---@return boolean restricted # True during a building ban on this connection.
function BW.IsBuildBanned(ply)
    return BW.Config.Admin.Enabled and IsValid(ply) and ply:GetNWBool("bw_BuildBan", false)
end

--- Checks authoritative confinement on the server and its predicted copy on clients. Shared.
---@param ply Player # Player about to use a feature or move.
---@return boolean jailed # False outside a current jail sentence or when administration is disabled.
function BW.IsJailed(ply)
    if not BW.Config.Admin.Enabled or not IsValid(ply) or not ply:IsPlayer() then return false end
    if CLIENT then return ply:GetNWBool("bw_Jailed", false) end
    local jail = BW.Loader.Modules.adminjail
    return jail ~= nil and jail.Active[ply] ~= nil
end

--- Resolves the BaseWars role without replacing any Player metatable methods. Shared.
---@param ply Player # Valid player whose public role is needed.
---@return string id # BaseWars ID, or the external group when administration is disabled.
function BW.RoleID(ply)
    if not BW.Config.Admin.Enabled then return ply:GetUserGroup() end
    local admin = BW.Loader.Modules.admin
    if SERVER then
        --- Only the server resolves a role from the private account cache.
        ---@cast admin BWServerAdmin
        return admin and admin:RoleID(ply) or "user"
    end
    return ply:GetNWString("bw_Role", "user")
end

--- Reads inherited gameplay or presentation fields. Shared.
---@param id string # Role ID from BW.RoleID.
---@return table? role # Resolved role, or nil for an unknown external group.
function BW.Role(id)
    local admin = BW.Loader.Modules.admin
    if admin and admin.Roles and admin.Roles[id] then return admin.Roles[id] end
    return BW.Config.Roles[id]
end

--- Checks BaseWars access or the original policy when another admin system is in charge. Shared.
---@param ply Player # Authenticated player on the server, local player on clients.
---@param permission string # Registered permission key.
---@param fallback boolean # External group policy used only with the module disabled.
---@return boolean allowed # False before the role or permission has loaded.
function BW.HasAccess(ply, permission, fallback)
    if not BW.Config.Admin.Enabled then return fallback == true end
    local admin = BW.Loader.Modules.admin
    return admin ~= nil and admin:Can(ply, permission) == true
end

--- Builds the referral payout and its matching F4 and notification text. Shared.
---@param recipient "Inviter"|"Guest" # Participant whose configured amounts apply.
---@param ply? Player # Intended reader on the server. Defaults to English there and the local language on clients.
---@return table<string, integer> credits # Positive profile credits, excluding disabled rewards.
---@return string summary # Localized list of the credits for this participant.
function BW.ReferralReward(recipient, ply)
    local cfg, economy, shop = BW.Config.Rewards.Referrals, BW.Config.Economy, BW.Config.Cosmetics
    local text, credits, parts = BW.TextFor(ply), {}, {}
    local money, coins, exp = cfg[recipient .. "Money"], cfg[recipient .. "Coins"], cfg[recipient .. "Exp"]
    if money > 0 then
        credits.Money = money
        parts[#parts + 1] = string.Interpolate(text.HUD.Balance, {
            currency = economy.Currency, amount = string.Comma(money, economy.Separator)
        })
    end
    if coins > 0 and shop.Enabled and shop.Shop.Enabled then
        credits.Coins = coins
        parts[#parts + 1] = BW.Loader.Modules.cosmetics:FormatCoins(coins, ply)
    end
    if exp > 0 then
        credits.Exp = exp
        parts[#parts + 1] = string.Interpolate(text.Rewards.Invite.Experience, {
            amount = string.Comma(exp, economy.Separator)
        })
    end
    return credits, table.concat(parts, text.Rewards.Separator)
end
