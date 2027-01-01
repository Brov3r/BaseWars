---@class BWPromoCodes : BWModule # Validates promo rewards and processes player claims and admin requests.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Promo Codes"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "database", "progression", "ownership", "pickups", "admin", "admincommands" }

---@type BWDatabase # Transaction owner for promo claims and profile credits.
local db
---@type BWPickups # Finds a clear position before granting a physical reward.
local pickups
---@type BWOwnership # Registers the recipient as the owner of a newly issued object.
local ownership
local admin, commands
local pageSize = 8
local items = {}

-- Only authorized groups supply class IDs. Track new objects for rollback.
function items.Entity(ply, class, issued)
    local text = BW.TextFor(ply).Rewards
    local pos = pickups:GetDropPosition(ply)
    if not pos then return false, text.NoSpace end
    local ent = ents.Create(class)
    if not IsValid(ent) or ent:IsPlayer() or ent:IsWorld() then return false, text.NoItem end
    issued[#issued + 1] = ent
    if ent:IsWeapon() then return false, text.NoItem end
    ent:SetPos(pos)
    ent:SetCreator(ply)
    ent:Spawn()
    if not IsValid(ent) or ent:IsMarkedForDeletion() or not ownership:SetObjectOwner(ent, ply) then
        return false, text.NoItem
    end
    return true
end

function items.Weapon(ply, class, issued)
    local text = BW.TextFor(ply).Rewards
    if not class:match("^weapon_") and not weapons.GetStored(class) then return false, text.NoItem end
    if ply:HasWeapon(class) then return false, text.HasWeapon end
    -- Do not credit reserve ammo that could survive a failed SQLite commit.
    local weapon = ply:Give(class, true)
    if not IsValid(weapon) then return false, text.NoItem end
    issued[#issued + 1] = weapon
    if not weapon:IsWeapon() or not ply:HasWeapon(class) then return false, text.NoItem end
    return true
end

local function number(value, min, max)
    if type(value) == "string" and not value:match("^%d+$") then return end
    local n = tonumber(value)
    if n and n % 1 == 0 and n >= min and n <= max then return n end
end

-- Verify stored types too, since the configured set of reward handlers can change.
local function rewards(ply, input)
    local text = BW.TextFor(ply).Rewards
    if type(input) ~= "table" then return nil, text.Manage.Invalid end
    local result, credits, known, duration = {}, {}, {}, 0
    for _, spec in ipairs(BW.Config.Rewards.PromoCodes.Types) do
        local id = spec.ID
        local raw = input[id]
        known[id] = true
        if raw ~= nil and raw ~= "" then
            if spec.Disabled then return nil, text.Manage.Invalid end
            if spec.Field then
                local n = number(raw, 0, spec.Max)
                if not n then return nil, text.Manage.Invalid end
                if id == "Coins" and n > 0 and not (BW.Config.Cosmetics.Enabled and BW.Config.Cosmetics.Shop.Enabled) then
                    return nil, text.Unavailable
                end
                if n > 0 then result[id], credits[spec.Field] = n, n end
            elseif id == "Role" then
                if type(raw) ~= "string" or not admin.Roles or not admin.Roles[raw] then return nil, text.Manage.InvalidRole end
                result.Role = raw
            elseif id == "RoleDuration" then
                if type(raw) ~= "string" or #raw > 64 or raw:find("%c") then return nil, BW.TextFor(ply).Admin.InvalidTime end
                duration = commands:ParseDuration(raw)
                if not duration then return nil, BW.TextFor(ply).Admin.InvalidTime end
                if duration > 0 then result.RoleDuration = raw:match("^%d+$") and tonumber(raw) .. "m" or raw end
            elseif items[id] and type(raw) == "string" and #raw <= 64 and raw:match("^[%w_][%w_%.%-]*$") then
                result[id] = raw
            else
                return nil, text.Manage.Invalid
            end
        end
    end
    for id in pairs(input) do
        if not known[id] then return nil, text.Manage.Invalid end
    end
    if duration > 0 and not result.Role then return nil, text.Manage.MissingRole end
    if not next(result) then return nil, text.Manage.Missing end
    return result, nil, credits, duration
end

local function describe(ply, values)
    local text, economy = BW.TextFor(ply).Rewards, BW.Config.Economy
    local parts = {}
    for _, spec in ipairs(BW.Config.Rewards.PromoCodes.Types) do
        local value = values[spec.ID]
        if value and spec.ID ~= "RoleDuration" then
            if spec.Field then value = string.Comma(value, economy.Separator) end
            if spec.Field == "Money" then
                value = string.Interpolate(BW.TextFor(ply).HUD.Balance, { currency = economy.Currency, amount = value })
            elseif spec.ID == "Role" then
                value = string.Interpolate(text.RoleGrant, {
                    role = value, duration = values.RoleDuration or BW.TextFor(ply).Admin.Forever
                })
            end
            parts[#parts + 1] = string.Interpolate(spec.Field and text.Reward or text.Item, {
                label = text[spec.ID], value = value
            })
        end
    end
    return table.concat(parts, text.Separator)
end

local function redeem(ply, code)
    local text, id = BW.TextFor(ply).Rewards, ply:SteamID64()
    local rows = db:Query("SELECT * FROM bw_promos WHERE code = ?", { code })
    if not rows then return false, text.Failure end
    local promo = rows[1]
    if not promo or promo.active ~= 1 then return false, text.Unknown end
    if promo.expires > 0 and promo.expires <= os.time() then return false, text.Expired end
    if promo.cap > 0 and promo.used >= promo.cap then return false, text.Full end
    local values, _, credits, duration = rewards(ply, util.JSONToTable(promo.rewards))
    if not values or not credits then return false, text.Unknown end
    if credits.Karma then
        local current = db:GetPlayerData(ply, "Karma")
        if not current or current + credits.Karma > BW.Config.Database.Tables.Profile.Fields.Karma.Max then
            return false, text.KarmaFull
        end
    end

    local issued, rejection, publishRole = {}, nil, nil
    local function claim(store)
        if not store:Query([[UPDATE bw_promos SET used = used + 1 WHERE code = ? AND active = 1
            AND (expires = 0 OR expires > ?) AND (cap = 0 OR used < cap)]], { code, os.time() }) then return false end
        if store:QueryValue("SELECT changes()") ~= 1 then return false end
        if not store:Query("INSERT OR IGNORE INTO bw_promo_claims (code, player) VALUES (?, ?)", { code, id }) then
            return false
        end
        if not store:Query([[UPDATE bw_promo_claims SET uses = uses + 1, last_used = ?
            WHERE code = ? AND player = ? AND uses < ?]], { os.time(), code, id, promo.per_player }) then return false end
        if store:QueryValue("SELECT changes()") ~= 1 then
            rejection = text.Used
            return false
        end
        if values.Role then
            publishRole, rejection = admin:StagePromoRole(promo.creator, ply, values.Role, duration)
            if not publishRole then return false end
        end
        for _, spec in ipairs(BW.Config.Rewards.PromoCodes.Types) do
            if items[spec.ID] and values[spec.ID] then
                if not ply:Alive() or ply:InVehicle() or ply:GetObserverMode() ~= OBS_MODE_NONE then
                    rejection = text.NoSpace
                    return false
                end
                local given, issue = items[spec.ID](ply, values[spec.ID], issued)
                if not given then
                    rejection = issue
                    return false
                end
            end
        end
        return true
    end
    local ok, err
    if next(credits) then
        ok, err = db:GrantRewards({ [id] = credits }, "Promo " .. code, claim)
    else
        ok, err = db:Transaction(claim)
    end
    if not ok then
        for _, ent in ipairs(issued) do
            if IsValid(ent) then ent:Remove() end
        end
        if not rejection then BW.Log.error("[Promo Codes]", "Claim failed", code, err) end
        return false, rejection or text.Failure
    end
    if publishRole then publishRole() end
    local achievements = BW.Loader.Modules.achievements
    if achievements then achievements:Record(ply, "promo") end
    return true, string.Interpolate(text.Success, { rewards = describe(ply, values) })
end

local function list(ply, page, message)
    local rows = db:Query([[SELECT code, rewards, cap, per_player, used, expires, active, created FROM bw_promos
        ORDER BY rowid DESC LIMIT ? OFFSET ?]], { pageSize + 1, (page - 1) * pageSize })
    if not rows then return false, BW.TextFor(ply).Rewards.Failure end
    local more = #rows > pageSize
    rows[pageSize + 1] = nil
    for _, row in ipairs(rows) do
        row.rewards = describe(ply, util.JSONToTable(row.rewards) or {})
        row.expired = row.expires > 0 and row.expires <= os.time()
    end
    return true, message or "", { rows = rows, page = page, more = more }
end

local function deleteCode(ply, code, created, page)
    local text = BW.TextFor(ply).Rewards
    if not created or not page then return false, text.Manage.Invalid end
    local stale = false
    local ok = db:Transaction(function(store)
        -- Reject a confirmation left open while another admin replaced the code.
        if not store:Query("DELETE FROM bw_promos WHERE code = ? AND created = ?", { code, created }) then
            return false
        end
        if store:QueryValue("SELECT changes()") ~= 1 then
            stale = true
            return false
        end
        return store:Query("DELETE FROM bw_promo_claims WHERE code = ?", { code }) ~= nil
    end)
    if not ok then return false, stale and text.Manage.Changed or text.Failure end
    if page > 1 then
        local total = db:QueryValue("SELECT count(*) FROM bw_promos")
        page = math.Clamp(page, 1, math.max(1, math.ceil((total or 0) / pageSize)))
    end
    return list(ply, page, text.Manage.Deleted)
end

local function manage(ply, action, args)
    local cfg, text = BW.Config.Rewards.PromoCodes, BW.TextFor(ply).Rewards
    local labels, code = text.Manage, args[1]
    if action == "list" then
        local page = number(args[1], 1, 1000000)
        if not page then return false, labels.Invalid end
        return list(ply, page)
    elseif action == "delete" then
        return deleteCode(ply, code, number(args[2], 1, 9007199254740991), number(args[3], 1, 1000000))
    end
    ---@type number? # The first page after creation, or a validated page for edits. Invalid input yields nil.
    local page = 1
    if action == "state" then
        page = number(args[3], 1, 1000000)
        local active = number(args[2], 0, 1)
        if not page or not active then return false, labels.Invalid end
        if not db:Query("UPDATE bw_promos SET active = ? WHERE code = ?", { active, code }) then
            return false, text.Failure
        end
    else
        local cap = number(args[2], 0, cfg.MaxUses)
        local per = number(args[3], 1, cfg.MaxUses)
        local hours = number(args[4], 0, cfg.MaxHours)
        local keep = action == "edit" and args[4] == ""
        if not cap or not per or (not keep and not hours) then return false, labels.Invalid end
        local expires = hours and hours > 0 and os.time() + hours * 3600 or 0
        if action == "create" then
            local raw = {}
            for i, spec in ipairs(cfg.Types) do raw[spec.ID] = args[i + 4] end
            local values, issue = rewards(ply, raw)
            if not values then return false, issue or labels.Invalid end
            if values.Role and not admin:CanIssuePromoRole(ply:SteamID64(), values.Role) then
                return false, labels.InvalidRole
            end
            local json = util.TableToJSON(values)
            if not json or not db:Query([[INSERT OR IGNORE INTO bw_promos
                (code, rewards, cap, per_player, expires, creator, created) VALUES (?, ?, ?, ?, ?, ?, ?)]],
                { code, json, cap, per, expires, ply:SteamID64(), os.time() }) then return false, text.Failure end
        elseif action == "edit" then
            page = number(args[5], 1, 1000000)
            if not page then return false, labels.Invalid end
            if not db:Query([[UPDATE bw_promos SET cap = ?, per_player = ?,
                expires = CASE WHEN ? = 1 THEN expires ELSE ? END WHERE code = ?]],
                { cap, per, keep and 1 or 0, expires, code }) then return false, text.Failure end
        else
            return false, labels.Invalid
        end
    end
    if db:QueryValue("SELECT changes()") ~= 1 then
        return false, action == "create" and labels.Duplicate or labels.Invalid
    end
    return list(ply, page, labels.Saved)
end

--- Redeems a code or processes a protected administration request. Server only.
---@param ply Player # Authenticated human making the request.
---@param action string # Validated action name from the F4 transport.
---@param args string[] # Bounded form values in the order defined by the action.
---@return boolean success # True for a committed change or authorized list request.
---@return string message # Localized feedback, empty for an unmodified list.
---@return table? data # One page of codes for an authorized manager, otherwise nil.
function MODULE:Request(ply, action, args)
    if not BW.Config.Rewards.PromoCodes.Enabled then return false, BW.TextFor(ply).Rewards.Unavailable end
    if action == "redeem" then return redeem(ply, args[1]) end
    if not BW.Config.Rewards.PromoCodes.CanManage(ply) then return false, BW.TextFor(ply).Rewards.Denied end
    return manage(ply, action, args)
end

--- Keeps code definitions separate from per-player usage history. Server only. Returns nothing.
function MODULE:Init()
    db = assert(BW.Loader.Modules.database)
    pickups = assert(BW.Loader.Modules.pickups)
    ownership = assert(BW.Loader.Modules.ownership)
    admin = assert(BW.Loader.Modules.admin)
    commands = assert(BW.Loader.Modules.admincommands)
    assert(db:Transaction(function(store)
        assert(store:Query([[CREATE TABLE IF NOT EXISTS bw_promos (
            code TEXT PRIMARY KEY NOT NULL, rewards TEXT NOT NULL, cap INTEGER NOT NULL,
            per_player INTEGER NOT NULL, expires INTEGER NOT NULL, active INTEGER NOT NULL DEFAULT 1,
            used INTEGER NOT NULL DEFAULT 0, creator TEXT NOT NULL, created INTEGER NOT NULL)]]))
        assert(store:Query([[CREATE TABLE IF NOT EXISTS bw_promo_claims (
            code TEXT NOT NULL, player TEXT NOT NULL, uses INTEGER NOT NULL DEFAULT 0,
            last_used INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (code, player))]]))
    end))
end
