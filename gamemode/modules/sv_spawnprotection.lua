---@class BWSpawnProtection : BWModule # Blocks damage for eligible lives until the configured time or an exit condition.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Spawn Protection"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "factions", "loadout", "shop", "ownership" }

local settings
---@type BWLoadout # Tracks the weapons actually granted to each player at spawn.
local loadout
---@type BWShop # Tracks live paid products by catalog ID, including items without a purchase limit.
local shop
---@type BWOwnership # Resolves returning buyers and the current owner of each live product.
local ownership

local function hasPurchases(ply)
    if not settings.EndOnPurchase then return false end
    for _, active in pairs(shop.State) do
        for ent in pairs(active) do
            if IsValid(ent) and not ent:IsMarkedForDeletion() and ownership:GetObjectOwner(ent) == ply then
                return true
            end
        end
    end
    return false
end

local function restoreMaterial(ply, shield)
    -- Leave a newer override from another system intact.
    if shield.material and IsValid(ply) and ply:GetMaterial() == shield.material then
        ply:SetMaterial(shield.previous)
    end
    shield.material, shield.previous = nil, nil
end

local function clear(mod, ply)
    local shield = mod.State[ply]
    if not shield then return end
    mod.State[ply] = nil
    restoreMaterial(ply, shield)
end

-- Check damage directly too, even if the player has stopped sending commands.
local function protectedLife(mod, ply)
    local shield = mod.State[ply]
    if not shield then return end
    if not settings.Enabled or (settings.Duration > 0 and CurTime() - shield.started >= settings.Duration) then
        return clear(mod, ply)
    end
    return shield
end

--- Checks the current hit without ending protection when a map zone deals damage. Server only.
---@param target Entity # Entity receiving the hit. Only protected players have a shield.
---@param info CTakeDamageInfo # Incoming event carrying the damage source and custom marker.
---@return boolean blocked # True for protected hits, false for zone damage or an inactive shield.
function MODULE:BlocksDamage(target, info)
    if not protectedLife(self, target) then return false end
    local zones = BW.Loader.Modules.mapzones
    --- Map zones can be absent while the loader replaces the module.
    ---@cast zones BWMapZones, +nil
    if not zones or info:GetDamageCustom() ~= zones.DamageCustom then return true end
    local world = game.GetWorld()
    return info:GetAttacker() ~= world or info:GetInflictor() ~= world
end

--- Applies the purchase rule only after the shop has committed payment. Server only. Returns nothing.
---@param ply Player # Buyer whose successful purchase has been registered by the shop.
function MODULE:OnPurchase(ply)
    if settings.EndOnPurchase then clear(self, ply) end
end

--- Ends the shield when a booster is used or revives a player. Server only. Returns nothing.
---@param ply Player # Consumer, independently of who paid for the jar.
function MODULE:EndProtection(ply)
    clear(self, ply)
end

--- Schedules a check after a local or CPPI transfer, since CPPI hooks can still veto it. Server only. Returns nothing.
---@param ply? Player # Proposed owner, or nil when ownership is cleared.
---@param ent Entity # Object being transferred. Only live, paid shop products count.
function MODULE:OnTransfer(ply, ent)
    local shield = self.State[ply]
    if not shield or not settings.EndOnPurchase then return end
    for _, active in pairs(shop.State) do
        if active[ent] then
            shield.checkOwner = true
            return
        end
    end
end

local function excluded(ply, team)
    return team == TEAM_SPECTATOR or (settings.EndOnFaction and ply:InFaction())
end

local function onSpawn(mod, ply)
    if not IsValid(ply) then return end
    clear(mod, ply)
    if not settings.Enabled or excluded(ply, ply:Team()) then return end
    local checkOwner = settings.EndOnPurchase and not ownership:GetKey(ply)
    if hasPurchases(ply) then return end
    mod.State[ply] = { spawning = true, checkOwner = checkOwner, started = CurTime() }
end

local function applyShield(mod, ply, shield)
    if not IsValid(ply) or not ply:Alive() or excluded(ply, ply:Team()) then
        return clear(mod, ply)
    end

    if settings.EndOnWeapon then
        for _, weapon in ipairs(ply:GetWeapons()) do
            if IsValid(weapon) and not loadout:IsSpawnWeapon(ply, weapon:GetClass()) then
                return clear(mod, ply)
            end
        end
    end

    shield.spawning = nil
    if shield.material == settings.Material then return end
    if shield.material and ply:GetMaterial() ~= shield.material then return end
    restoreMaterial(ply, shield)
    if settings.Material ~= "" then
        shield.previous, shield.material = ply:GetMaterial(), settings.Material
        ply:SetMaterial(shield.material)
    end
end

local function configure(mod)
    settings = BW.Config.SpawnProtection
    for ply, shield in pairs(mod.State) do
        -- Lives carried over from before timed protection have no spawn timestamp.
        shield.started = shield.started or CurTime()
        if not IsValid(ply) or not protectedLife(mod, ply) or hasPurchases(ply) then
            clear(mod, ply)
        else
            shield.checkOwner = settings.EndOnPurchase and not ownership:GetKey(ply)
            applyShield(mod, ply, shield)
        end
    end
end

--- Blocks incoming damage only for the current protected life. Server only. Returns nothing.
function MODULE:Init()
    loadout = assert(BW.Loader.Modules.loadout)
    shop = assert(BW.Loader.Modules.shop)
    ownership = assert(BW.Loader.Modules.ownership)
    configure(self)
    self:Hook("OnReloaded", function(mod)
        if settings ~= BW.Config.SpawnProtection then configure(mod) end
    end)

    self:Hook("PlayerSpawn", onSpawn)
    self:Hook("CPPIAssignOwnership", self.OnTransfer)
    self:Hook("StartCommand", function(mod, ply)
        local shield = protectedLife(mod, ply)
        if not shield then return end
        -- Fists are part of the spawn kit, so drawing them is safe but throwing a punch ends protection.
        if settings.EndOnWeapon and (ply:KeyDown(IN_ATTACK) or ply:KeyDown(IN_ATTACK2)) then
            local weapon = ply:GetActiveWeapon()
            if IsValid(weapon) and weapon:GetClass() == "weapon_fists" then return clear(mod, ply) end
        end
        if not shield.checkOwner or not ownership:GetKey(ply) then return end
        shield.checkOwner = nil
        if hasPurchases(ply) then clear(mod, ply) end
    end)
    -- Sandbox calls PlayerSetModel after PlayerLoadout. WeaponEquip fires inside Give,
    -- before the loadout can record the grant, so check the finished inventory once.
    self:Hook("PlayerSetModel", function(mod, ply)
        local shield = mod.State[ply]
        if shield and shield.spawning then applyShield(mod, ply, shield) end
    end)
    self:Hook("WeaponEquip", function(mod, _, ply)
        local shield = mod.State[ply]
        if shield and not shield.spawning and settings.EndOnWeapon then clear(mod, ply) end
    end)
    self:Hook("PlayerChangedTeam", function(mod, ply, _, id)
        -- The faction manager publishes membership before changing the native team.
        if mod.State[ply] and excluded(ply, id) then clear(mod, ply) end
    end)
    self:Hook("EntityTakeDamage", function(mod, target, info)
        if mod:BlocksDamage(target, info) then return true end
    end)
    self:Hook("PostPlayerDeath", clear)
    self:Hook("PlayerDisconnected", clear)
end

--- Releases material overrides while retaining protected lives for Lua refresh. Server only. Returns nothing.
function MODULE:Shutdown()
    for ply, shield in pairs(self.State) do restoreMaterial(ply, shield) end
end
