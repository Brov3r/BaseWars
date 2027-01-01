---@class BWSpawnPoint : BWModule # Reserves a personal powered pad for one ordinary death.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Spawn Pads"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "shop", "ownership", "notify" }

---@type BWShop # Only confirmed shop purchases can become personal spawn points.
local shop
---@type BWOwnership # Resolves the current owner even after a transfer.
local ownership
local markers = {}
local up = Vector(0, 0, 1)

local function floorAt(feet, filter)
    local hit = util.TraceLine({
        start = feet + up, endpos = feet - up * 2, filter = filter, mask = MASK_PLAYERSOLID
    })
    if hit.HitWorld and not hit.StartSolid and not hit.AllSolid and hit.HitNormal.z >= 0.999 then
        return hit.HitPos
    end
end

local function available(pad, ply)
    if not IsValid(pad) or pad:IsMarkedForDeletion() or pad:Health() <= 0 or not pad:IsPowered()
        or ownership:GetObjectOwner(pad) ~= ply or pad:IsPlayerHolding() or pad:GetForward().z < 0.999 then return false end
    local phys = pad:GetPhysicsObject()
    if not IsValid(phys) or phys:IsMotionEnabled() then return false end
    local mins = pad:GetModelBounds()
    return floorAt(pad:GetPos() + up * mins.x, pad) ~= nil
end

local function position(pad, ply, start)
    local pos = pad:GetPos()
    local _, top = pad:WorldSpaceAABB()
    pos.z = top.z + 2
    local jail = BW.Loader.Modules.adminjail
    if not util.IsInWorld(pos) or (jail and jail:Blocks(pos)) then return end
    local mins, maxs = ply:GetHull()
    local hit = util.TraceHull({
        start = start or pos, endpos = pos, mins = mins, maxs = maxs, filter = { ply, pad }, mask = MASK_PLAYERSOLID
    })
    if not hit.Hit and not hit.StartSolid and not hit.AllSolid then return pos end
end

--- Installs a stationary clock at the buyer's feet before the shop takes payment. Server only.
---@param ply Player # Living buyer whose standing hull must fit above the clock.
---@param pad Entity # Provisional shop entity with its model set, removed by the shop on failure.
---@return Vector? landing # Safe feet position after payment, or nil if the installation is invalid.
function MODULE:Place(ply, pad)
    if ply:GetMoveType() ~= MOVETYPE_WALK or not ply:OnGround() or ply:GetGroundEntity() ~= game.GetWorld()
        or ply:IsFrozen() or BW.IsJailed(ply) then return end
    local feet = ply:GetPos()
    local floor = floorAt(feet, ply)
    if not floor then return end

    -- Local +X is the clock face, so local min X becomes the underside when laid flat.
    local mins = pad:GetModelBounds()
    pad:SetAngles(Angle(-90, ply:EyeAngles().y, 0))
    pad:SetPos(floor - up * mins.x)
    pad:Spawn()
    if not IsValid(pad) or pad:IsMarkedForDeletion() then return end
    local phys = pad:GetPhysicsObject()
    if not IsValid(phys) then return end
    phys:EnableMotion(false)
    pad:SetMoveType(MOVETYPE_NONE)
    return position(pad, ply, feet + up * 0.1)
end

--- Selects a powered pad before the death report is sent. Server only.
---@param ply Player # Victim without a pending resurrection booster.
---@param delay number # Normal map respawn delay in seconds.
---@return number seconds # Reduced delay for the owner's pad, otherwise the original delay.
function MODULE:Plan(ply, delay)
    self.State[ply] = nil
    local pads = shop.State.bw_spawnpoint
    if not pads or ply:Team() == TEAM_SPECTATOR or BW.IsJailed(ply) then return delay end
    for pad, receipt in pairs(pads) do
        if type(receipt) == "table" and not receipt.selling and available(pad, ply) and position(pad, ply) then
            local step = BW.Config.Equipment.Levels[pad:GetUpgradeLevel()]
            self.State[ply] = { pad = pad, normal = CurTime() + delay }
            return math.max(0, delay - step.RespawnReduction)
        end
    end
    return delay
end

local function respawn(mod, ply)
    local request = mod.State[ply]
    if not request or not IsValid(ply) or not ply.NextSpawnTime or CurTime() < ply.NextSpawnTime then return end
    mod.State[ply] = nil
    if ply:Alive() or ply:Team() == TEAM_SPECTATOR or BW.IsJailed(ply) then return end

    -- A sale, power loss, transfer or blocked pad must not grant an early map respawn.
    local pad = request.pad
    local pos = available(pad, ply) and position(pad, ply)
    local marker = pos and ents.Create("info_target")
    if not pos or not marker or not IsValid(marker) then
        if request.normal > CurTime() then
            ply.NextSpawnTime = request.normal
            ply:Notify(BW.NotifyType.Info, string.Interpolate(BW.TextFor(ply).Equipment.LostSpawn, {
                seconds = math.ceil(request.normal - CurTime())
            }))
        end
        return
    end

    -- PlayerSelectSpawn takes an entity origin. The pad's own origin is inside its physics hull.
    marker:SetPos(pos)
    marker:SetAngles(Angle(0, pad:GetAngles().y, 0))
    marker:Spawn()
    markers[ply] = marker
    ply:Spawn()
    markers[ply] = nil
    if IsValid(marker) then marker:Remove() end
    return false
end

local function clear(mod, ply)
    mod.State[ply] = nil
end

--- Keeps normal spawn selection for joins, map transitions and other respawns. Server only. Returns nothing.
function MODULE:Init()
    shop = assert(BW.Loader.Modules.shop)
    ownership = assert(BW.Loader.Modules.ownership)
    self:Hook("PlayerDeathThink", respawn)
    self:Hook("PlayerSelectSpawn", function(_, ply, transition)
        if not transition and IsValid(markers[ply]) then return markers[ply] end
    end)
    self:Hook("PlayerSpawn", clear)
    self:Hook("PlayerDisconnected", clear)
end
