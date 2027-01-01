---@class BWOwnership : BWModule # Tracks the server identity behind each spawned object independently of factions.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Ownership"
MODULE.Author = "Brov3r"

local owners, online, keys, deadlines, timers
local publicDrops = { spawned_money = true, spawned_weapon = true }

local function isPlayer(ply)
    return isentity(ply) and IsValid(ply) and ply:IsPlayer()
end

local function legacyID(ply)
    -- CPPI 1.3 exposes UniqueID to addons. Access decisions always use GetKey instead.
    return tostring(ply:UniqueID())
end

local function adapterInstalled()
    local adapter = BW.Loader.Modules.cppi
    --- The adapter starts after ownership and may yield to another provider.
    ---@cast adapter BWCPPI, +nil
    return adapter and adapter.Installed
end

---@class BWExternalProp : Entity # An entity optionally served by an external CPPI provider.
---@field CPPIGetOwner? fun(self: BWExternalProp): Player? # Optional external lookup when built-in CPPI is disabled.
---@field CPPISetOwner? fun(self: BWExternalProp, ply: Player?): boolean? # External assignment, with false indicating a veto.

--- Looks up the live owner when another provider handles this entity. Server only.
---@param ent BWExternalProp # Valid entity whose CPPI methods may be provided by an addon.
---@return Player? owner # Online owner, or nil if unavailable or already disconnecting.
---@return boolean available # True when an external lookup was performed, including for unowned entities.
local function externalOwner(ent)
    -- Calling our own CPPIGetOwner here would recurse into GetObjectOwner.
    if not BW.Config.CPPI.UseExternal or adapterInstalled() or not ent.CPPIGetOwner then return nil, false end
    local owner = ent:CPPIGetOwner()
    if isPlayer(owner) and keys[owner] ~= false then return owner, true end
    return nil, true
end

local function expire(key)
    deadlines[key], timers[key] = nil, nil
    if not BW.Config.PropProtection.Enabled or isPlayer(online[key]) then return end
    local refunds = BW.Loader.Modules.refunds
    --- Ownership also runs before the shop starts.
    ---@cast refunds BWRefunds, +nil
    for ent, record in pairs(owners) do
        if record and record.key == key and IsValid(ent) and not ent:IsMarkedForDeletion()
            and not ent:CreatedByMap() and not publicDrops[ent:GetClass()]
            and not (ent:IsWeapon() and isPlayer(ent:GetOwner()))
            and not externalOwner(ent) then
            if refunds then refunds:Abandon(ent, key) end
            ent:Remove()
        end
    end
end

local function schedule(mod, key)
    -- Do not let a disconnect remove the objective before combat ends.
    local raids = BW.Loader.Modules.raids
    local raid = raids and raids:Active(key)
    if raid then deadlines[key] = math.max(deadlines[key], RealTime() + raid.deadline - CurTime()) end
    local remaining = deadlines[key] - RealTime()
    if remaining <= 0 then expire(key) return end
    timers[key] = mod:Timer("Cleanup." .. key, remaining, 1, function()
        if deadlines[key] then schedule(mod, key) end
    end)
end

-- Store the final nickname on surviving objects so late joiners see it too.
local function setOfflineName(key, name)
    for ent, record in pairs(owners) do
        if record and record.key == key and IsValid(ent) and ent:GetNWString("bw_OfflineOwner", "") ~= name then
            ent:SetNWString("bw_OfflineOwner", name)
        end
    end
end

local function disconnect(mod, ply)
    local key = keys[ply]
    keys[ply] = false
    if not key or online[key] ~= ply then return end
    online[key] = nil
    if BW.Config.EntityInfo.Enabled then setOfflineName(key, ply:Nick()) end
    if not BW.Config.PropProtection.Enabled then return end
    local refunds = BW.Loader.Modules.refunds
    --- Capture the connection before a zero-length grace period can remove its property.
    ---@cast refunds BWRefunds, +nil
    if refunds then refunds:Depart(ply, key) end
    deadlines[key] = RealTime() + BW.Config.PropProtection.DisconnectGracePeriod
    schedule(mod, key)
    local protection = BW.Loader.Modules.propprotection
    --- Revalidate held props only after the owner has switched to the disconnected state.
    ---@cast protection BWPropProtection
    if protection then protection:RecheckHolds() end
end

--- Resolves an authenticated account or a map-local bot without rounding a SteamID64. Server only.
---@param ply Player # Player whose connection is being checked.
---@return string? key # Account key, or nil while the player is invalid or unauthenticated.
function MODULE:GetKey(ply)
    if not isPlayer(ply) or keys[ply] == false then return end
    if keys[ply] then return keys[ply] end
    local key
    if ply:IsBot() then
        key = "bot:" .. ply:UserID()
    elseif ply:IsFullyAuthenticated() then
        key = ply:SteamID64()
        if not key or #key ~= 17 or not key:match("^[1-9]%d+$") then return end
    else
        return
    end
    -- Unprotected objects also survive disconnects, but never receive a cleanup deadline.
    if deadlines[key] or not BW.Config.PropProtection.Enabled then setOfflineName(key, "") end
    if deadlines[key] then
        if timers[key] then timer.Remove(timers[key]) end
        -- A hibernating server may wake up with an overdue game timer.
        if RealTime() >= deadlines[key] then expire(key) end
        deadlines[key], timers[key] = nil, nil
    end
    keys[ply], online[key] = key, ply
    return key
end

local function publishOwner(ent, key)
    local refunds = BW.Loader.Modules.refunds
    --- Internal and external CPPI transfers both pass through this function.
    ---@cast refunds BWRefunds, +nil
    if refunds then refunds:Transfer(ent, key) end
    local modules = BW.Loader.Modules
    if key and modules.raids and modules.shop then
        local active = modules.shop.State[ent:GetClass()]
        if active and type(active[ent]) == "table" then modules.raids:Track(ent, active[ent], key) end
    end
    -- A transfer must never carry the previous owner's last nickname with it.
    if ent:GetNWString("bw_OfflineOwner", "") ~= "" then ent:SetNWString("bw_OfflineOwner", "") end
    if adapterInstalled() or BW.Config.EntityInfo.Enabled then
        ent:SetNWString("bw_PropOwner", key or "")
    end
end

--- Records a spawn, purchase or transfer without changing Source collision ownership. Server only.
---@param ent Entity # Spawned object. Players and map entities cannot be reassigned.
---@param ply? Player # New owner. Pass nil to clear ownership even if the original creator is still online.
---@param assignExternal? boolean # True for purchases requiring confirmation from an available external provider. Other spawns only record local ownership.
---@return boolean assigned # False for an invalid object, an unverified owner or a CPPI veto.
function MODULE:SetObjectOwner(ent, ply, assignExternal)
    if not IsValid(ent) or ent:IsWorld() or ent:IsPlayer() or ent:CreatedByMap() then return false end
    if publicDrops[ent:GetClass()] and ply ~= nil then return false end
    local key = ply ~= nil and self:GetKey(ply) or nil
    if ply ~= nil and not key then return false end
    local previous = owners[ent]
    if previous and previous.key == key and not assignExternal then return true end
    local shop = BW.Loader.Modules.shop
    if key and shop and shop.products and not shop:CanReceive(ply, ent) then return false end
    local uid = key and legacyID(ply) or nil
    local builtin, external = adapterInstalled(), false
    --- Only the selected external provider can confirm an external purchase.
    ---@cast ent BWExternalProp
    if builtin then
        if hook.Run("CPPIAssignOwnership", ply, ent, uid) == false then
            -- A veto must also suppress automatic attribution through GetCreator.
            if previous == nil then owners[ent] = false end
            return false
        end
        if not IsValid(ent) or (key and not isPlayer(ply)) then return false end
    elseif assignExternal and BW.Config.CPPI.UseExternal and (ent.CPPISetOwner or ent.CPPIGetOwner) then
        if not ent.CPPISetOwner or not ent.CPPIGetOwner then return false end
        if ent:CPPISetOwner(ply) == false or not IsValid(ent) or ent:IsMarkedForDeletion()
            or ent:CPPIGetOwner() ~= ply then return false end
        external = true
    end
    if previous then ent:ForcePlayerDrop() end
    owners[ent] = key and { key = key, uid = uid, external = external } or false
    publishOwner(ent, key)
    if previous ~= nil and ply and not builtin and not external then
        local protection = BW.Loader.Modules.spawnprotection
        --- Internal transfers emit no CPPI event for protected buyers.
        ---@cast protection BWSpawnProtection, +nil
        if protection then protection:OnTransfer(ply, ent) end
    end
    return true
end

--- Resolves ownership without crediting a physics attacker or a temporary holder. Server only.
---@param ent Entity # Object to look up. Map objects and cleared ownership belong to the world.
---@return Player? owner # Online owner, or nil for world property and disconnected owners.
---@return string? key # Verified account or bot key, retained across disconnects. Nil for world property.
---@return string? uid # Legacy CPPI identifier, or nil when the object has no player owner.
function MODULE:GetObjectOwner(ent)
    if not IsValid(ent) or ent:IsWorld() or ent:IsPlayer() or ent:CreatedByMap() then return end
    if publicDrops[ent:GetClass()] then return end
    local record = owners[ent]
    --- External providers can add optional ownership methods to any valid object.
    ---@cast ent BWExternalProp
    local external, available = externalOwner(ent)
    if external then
        local key, uid = self:GetKey(external), legacyID(external)
        -- Retain confirmed transfers for disconnect cleanup and fallback if the provider goes away.
        if record ~= nil and key and (not record or not record.external or record.key ~= key) then
            owners[ent] = { key = key, uid = uid, external = true }
            publishOwner(ent, key)
        end
        return external, key, uid
    end
    if record then
        local owner = online[record.key]
        -- An explicit external release must not give the original buyer access again.
        if available and record.external and isPlayer(owner) then
            owners[ent] = false
            publishOwner(ent, nil)
            return
        end
        if not isPlayer(owner) then owner = nil end
        return owner, record.key, record.uid
    end
    if record == false then return end
    if not BW.Config.PropProtection.Enabled then
        local owner = ent:GetOwner()
        if isPlayer(owner) then
            --- The Source owner is usable only after the player check.
            ---@cast owner Player
            return owner, self:GetKey(owner), legacyID(owner)
        end
    end
    -- Tool-created entities can be used before their deferred creator check.
    local creator = ent:GetCreator()
    if isPlayer(creator) then return creator, self:GetKey(creator), legacyID(creator) end
end

--- Keeps owner keys available while either client feature needs them. Server only. Returns nothing.
---@param enabled boolean # True while the built-in CPPI adapter is active.
function MODULE:Publish(enabled)
    enabled = enabled or BW.Config.EntityInfo.Enabled
    if self.State.published == enabled then return end
    self.State.published = enabled
    for ent, record in pairs(owners) do
        if record and IsValid(ent) then ent:SetNWString("bw_PropOwner", enabled and record.key or "") end
    end
end

local function configureCleanup()
    if BW.Config.PropProtection.Enabled then return end
    for key in pairs(deadlines) do
        if timers[key] then timer.Remove(timers[key]) end
        timers[key], deadlines[key] = nil, nil
    end
end

local function spawned(mod, ply, ent)
    if owners[ent] == nil and isPlayer(ply) then mod:SetObjectOwner(ent, ply) end
end

local function spawnedModel(mod, ply, _, ent)
    spawned(mod, ply, ent)
end

local function captureCreator(mod, ent)
    if not IsValid(ent) or ent:IsPlayer() or ent:CreatedByMap() then return end
    if publicDrops[ent:GetClass()] then
        -- Lua refresh can leave older pickups with a previously published player identity.
        if owners[ent] then
            owners[ent] = nil
            publishOwner(ent, nil)
        end
        return
    end
    if owners[ent] ~= nil then return end
    spawned(mod, ent:GetCreator(), ent)
end

--- Captures Sandbox spawns immediately and batches tool-created objects until SetCreator runs. Server only. Returns nothing.
function MODULE:Init()
    self.State.owners = self.State.owners or setmetatable({}, { __mode = "k" })
    self.State.deadlines = self.State.deadlines or {}
    deadlines, timers = self.State.deadlines, {}
    if self.State.published == nil then self.State.published = false end
    configureCleanup()
    self:Hook("OnReloaded", configureCleanup)
    owners, online, keys = self.State.owners, {}, setmetatable({}, { __mode = "k" })
    for _, ply in ipairs(player.GetAll()) do self:GetKey(ply) end
    for key in pairs(deadlines) do schedule(self, key) end
    self:Hook("PlayerInitialSpawn", function(mod, ply) mod:GetKey(ply) end)
    self:Hook("StartCommand", function(mod, ply)
        if not keys[ply] then mod:GetKey(ply) end
    end)
    self:Hook("PlayerDisconnected", disconnect)
    self:Hook("PlayerSpawnedProp", spawnedModel)
    self:Hook("PlayerSpawnedRagdoll", spawnedModel)
    self:Hook("PlayerSpawnedEffect", spawnedModel)
    self:Hook("PlayerSpawnedSENT", spawned)
    self:Hook("PlayerSpawnedVehicle", spawned)
    self:Hook("PlayerSpawnedNPC", spawned)
    self:Hook("PlayerSpawnedSWEP", spawned)

    local pending = {}
    self:Hook("OnEntityCreated", function(mod, ent)
        pending[#pending + 1] = ent
        if #pending > 1 then return end
        mod:Timer("Creators", 0, 1, function()
            local batch = pending
            pending = {}
            for _, object in ipairs(batch) do captureCreator(mod, object) end
        end)
    end)
    for _, ent in ents.Iterator() do captureCreator(self, ent) end
end
