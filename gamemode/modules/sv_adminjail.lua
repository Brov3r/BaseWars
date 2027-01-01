---@class BWAdminJail : BWModule # Server confinement and restricted zones.
---@field Active table<Player, table> # Confinement records for jailed players.
local MODULE = MODULE
MODULE.Name = "Jail Sentences"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "admin" }

local active, spawning
local bars = "models/props_building_details/storefront_template001a_bars.mdl"
-- A single 62 by 104 grille forms each horizontal face. Its local X axis is the surface normal.
local panels = {
    { Vector(0, 0, -1.5), Angle(90, 90, 0) },
    { Vector(0, 0, 104), Angle(90, 90, 0) }
}
for sign = -1, 1, 2 do
    panels[#panels + 1] = { Vector(0, sign * 52, 52), Angle(0, 90, 0) }
    -- Stagger the overlapping side grilles by their thickness to avoid coplanar faces.
    panels[#panels + 1] = { Vector(sign * 31, -21, 52), angle_zero }
    panels[#panels + 1] = { Vector(sign * 28.5, 21, 52), angle_zero }
end
local mins, maxs = Vector(-33, -54, -3), Vector(33, 54, 106)

local function occupied(ply, origin)
    for _, ent in ipairs(ents.FindInBox(origin + mins, origin + maxs)) do
        if ent.BWJailPanel or ent ~= ply and ent:IsPlayer() and ent:Alive() then return true end
    end
    return false
end

local function dismantle(row)
    for i, ent in pairs(row.parts) do
        if IsValid(ent) then ent:Remove() end
        row.parts[i] = nil
    end
end

-- Rebuild missing panels after map cleanup. Never leave a partial cell on an edict or physics failure.
local function assemble(row)
    for i, part in ipairs(panels) do
        if not IsValid(row.parts[i]) then
            local ent = ents.Create("prop_physics_override")
            if not IsValid(ent) then return false end
            row.parts[i] = ent
            ent.BWJailPanel, ent.PhysgunDisabled, ent.DoNotDuplicate = true, true, true
            ent:SetModel(bars)
            ent:SetAngles(part[2])
            ent:SetPos(row.origin + part[1])
            ent:Spawn()
            if not IsValid(ent) then return false end
            local phys = ent:GetPhysicsObject()
            if not IsValid(phys) then return false end
            phys:EnableMotion(false)
        end
    end
    return true
end

--- Checks a standing player's hull against cells before a teleport or free flight. Server only.
---@param pos Vector # Proposed foot position in world coordinates.
---@return boolean blocked # True when the hull would enter a cell.
function MODULE:Blocks(pos)
    for _, row in pairs(active) do
        local origin = row.origin
        if math.abs(pos.x - origin.x) < maxs.x + 16 and math.abs(pos.y - origin.y) < maxs.y + 16
            and pos.z > origin.z + mins.z - 72 and pos.z < origin.z + maxs.z then return true end
    end
    return false
end

local function publish(ply, sentence)
    if not IsValid(ply) then return end
    if sentence then ply:SetNWVector("bw_JailOrigin", sentence.origin) end
    ply:SetNWBool("bw_Jailed", sentence ~= nil)
    local gateway = BW.Loader.Modules.adminnet
    if gateway then gateway:Sync(ply) end
end

--- Starts or updates a sentence for this connection only. Server only.
---@param target Player # Living player authorized by the command's immunity checks.
---@param seconds integer # Duration in seconds, zero until release or disconnect.
---@return boolean changed # False for an unavailable target.
---@return string? problem # Text.Admin key for placement conflicts, absent on success or invalid player state.
function MODULE:Confine(target, seconds)
    local account = BW.Loader.Modules.admin.Accounts[target]
    if not account or account.owner or not target:Alive() or target:InVehicle() or target:IsFrozen() then return false end
    local movement = target:GetMoveType()
    if movement ~= MOVETYPE_WALK and movement ~= MOVETYPE_NOCLIP then return false end
    local expires = seconds > 0 and RealTime() + seconds or 0
    if active[target] then
        active[target].expires = expires
        return true
    end
    local row = { expires = expires, origin = target:GetPos(), parts = {} }
    if occupied(target, row.origin) then return false, "CellOccupied" end
    if not assemble(row) then
        dismantle(row)
        BW.Log.error("[Jail]", "Could not create a solid cell for", target)
        return false
    end
    active[target] = row
    if movement == MOVETYPE_NOCLIP then target:SetMoveType(MOVETYPE_WALK) end
    target:DropObject()
    target:SetLocalVelocity(vector_origin)
    publish(target, active[target])
    return true
end

--- Cancels a sentence and restores available commands. Server only.
---@param target Player # Online player authorized by the command's immunity checks.
---@return boolean changed # False if the player was already free.
function MODULE:Release(target)
    if not active[target] then return false end
    dismantle(active[target])
    active[target] = nil
    publish(target)
    return true
end

local function deny(_, ply)
    if active[ply] then return false end
end

--- Keeps the cell through death and Lua refresh, never across connections. Server only. Returns nothing.
function MODULE:Init()
    active, spawning = self.State.active or {}, {}
    self.Active, self.State.active = active, active
    if not BW.Config.Admin.Enabled then
        table.Empty(active)
        return
    end
    for ply, sentence in pairs(active) do
        if IsValid(ply) and assemble(sentence) then publish(ply, sentence) else self:Release(ply) end
    end
    self:Hook("FinishMove", function(mod, ply, mv)
        if not next(active) or ply:GetMoveType() ~= MOVETYPE_NOCLIP then return end
        if mod:Blocks(mv:GetOrigin()) then
            mv:SetOrigin(ply:GetPos())
            mv:SetVelocity(vector_origin)
        end
    end)
    self:Hook("PlayerSpawn", function(mod, ply)
        if not active[ply] then return end
        -- Sandbox places the player and grants the normal loadout after the spawn hook.
        spawning[ply] = true
        mod:Timer("Spawn." .. ply:EntIndex(), 0, 1, function()
            spawning[ply] = nil
            if not IsValid(ply) or not active[ply] then return end
            ply:SetPos(active[ply].origin)
            ply:SetLocalVelocity(vector_origin)
        end)
    end)
    self:Hook("PostPlayerDeath", function(mod, ply)
        if not active[ply] then return end
        mod:Timer("Respawn." .. ply:EntIndex(), 0.1, 1, function()
            if IsValid(ply) and active[ply] and not ply:Alive() then ply:Spawn() end
        end)
    end)
    self:Hook("PlayerDisconnected", function(_, ply)
        if active[ply] then dismantle(active[ply]) end
        active[ply], spawning[ply] = nil, nil
    end)
    self:Timer("Sentences", 0.25, 0, function(mod)
        --- Timer callbacks receive the module that registered them.
        ---@cast mod BWAdminJail
        local now = RealTime()
        for ply, row in pairs(active) do
            if not IsValid(ply) or row.expires > 0 and row.expires <= now then
                mod:Release(ply)
            elseif not assemble(row) then
                mod:Release(ply)
                BW.Log.error("[Jail]", "Could not restore a solid cell for", ply)
            end
        end
    end)
    self:Hook("EntityTakeDamage", function(_, target, info)
        if target.BWJailPanel or active[target] or active[info:GetAttacker()] then return true end
    end)
    self:Hook("PlayerCanPickupWeapon", function(_, ply)
        if active[ply] and not spawning[ply] then return false end
    end)
    for _, event in ipairs({ "PlayerUse", "PlayerCanPickupItem", "CanPlayerSuicide", "CanPlayerEnterVehicle",
        "AllowPlayerPickup", "GravGunPickupAllowed", "GravGunPunt", "CanProperty", "CanDrive", "CanPlayerUnfreeze" }) do
        self:Hook(event, deny)
    end
end

--- Removes the physical panels and networked flags during shutdown. Server only. Returns nothing.
function MODULE:Shutdown()
    for ply, row in pairs(active) do
        dismantle(row)
        if IsValid(ply) then ply:SetNWBool("bw_Jailed", false) end
    end
end
