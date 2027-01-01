--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "World Bounds"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "shop", "refunds", "pickups", "ownership", "propprotection" }

local tracked, pending
local caseHalf = Vector(16, 16, 12)
local down = Vector(0, 0, 32768)
local directions = {}
for x = -1, 1 do
    for y = -1, 1 do
        for z = -1, 1 do
            if x ~= 0 or y ~= 0 or z ~= 0 then
                local offset = Vector(x, y, z)
                directions[#directions + 1] = { offset = offset, unit = offset:GetNormalized() }
            end
        end
    end
end

-- A model's center can enter a brush while part of the object is still on the map.
local function outside(ent)
    if util.IsInWorld(ent:GetPos()) then return false end
    local low, high = ent:WorldSpaceAABB()
    for i = 0, 7 do
        local corner = Vector(bit.band(i, 1) == 0 and low.x or high.x,
            bit.band(i, 2) == 0 and low.y or high.y, bit.band(i, 4) == 0 and low.z or high.z)
        if util.IsInWorld(corner) then return false end
    end
    return true
end

-- PointContents samples the map itself, so a prop covering a pickup cannot trigger recovery.
local wallMask = bit.bor(CONTENTS_SOLID, CONTENTS_WINDOW, CONTENTS_GRATE, CONTENTS_TRANSLUCENT)
local function wallContents(pos)
    return bit.band(util.PointContents(pos), wallMask)
end

-- Empty space beyond the BSP can also have solid contents. Require an actual wall
-- before switching from the usual out-of-world recovery to a local exit search.
local function insideBrush(ent, center)
    local hit = util.TraceLine({ start = center, endpos = center, mask = CONTENTS_SOLID, filter = ent })
    return hit.StartSolid and not hit.HitNonWorld
end

local function buried(ent, center)
    local low, high = ent:GetCollisionBounds()
    local mid, half = (low + high) * 0.5, (high - low) * 0.5
    local trace = { start = center, mask = CONTENTS_SOLID, filter = ent, output = {} }
    -- Test the rotated corners, edge midpoints and face centers. A gap between brushes
    -- can expose the pickup even when the center and the endpoints are all solid.
    for _, direction in ipairs(directions) do
        local d = direction.offset
        trace.endpos = ent:LocalToWorld(mid + Vector(half.x * d.x, half.y * d.y, half.z * d.z))
        if wallContents(trace.endpos) ~= CONTENTS_SOLID then return false end
        local hit = util.TraceLine(trace) or trace.output
        if not hit.AllSolid then return false end
    end
    return true
end

local function freeSpace(ent, pos, half)
    if not util.IsInWorld(pos) then return false end
    local space = util.TraceHull({
        start = pos, endpos = pos, mins = -half, maxs = half, filter = ent, mask = MASK_SOLID
    })
    return not space.Hit and not space.StartSolid and not space.AllSolid
end

local function nearestExit(ent, center, half)
    local trace = { start = center, mins = -half, maxs = half, filter = ent, mask = MASK_SOLID_BRUSHONLY, output = {} }
    local best, distance = nil, 1024
    for _, direction in ipairs(directions) do
        trace.endpos = center + direction.unit * distance
        local hit = util.TraceHull(trace) or trace.output
        if hit.StartSolid and not hit.AllSolid and (hit.FractionLeftSolid or 0) > 0 then
            -- The swept hull already includes the full pickup. Leave one unit of clearance.
            local length = distance * hit.FractionLeftSolid + 1
            local pos = center + direction.unit * length
            if length < distance and freeSpace(ent, pos, half) then
                best, distance = pos, length
            end
        end
    end
    if not best then return end
    -- On angled walls the shortest way out is perpendicular to the surface.
    trace.start, trace.endpos = best, center
    local back = util.TraceHull(trace) or trace.output
    if back.HitWorld and not back.StartSolid then
        local length = (back.HitPos - center):Dot(back.HitNormal) + 1
        if length > 0 and length < distance then
            local pos = center + back.HitNormal * length
            if freeSpace(ent, pos, half) then return pos end
        end
    end
    return best
end

-- Find solid map ground first, then reject destinations occupied by players or props.
local function landing(ent, start, half)
    if not util.IsInWorld(start) then return end
    local hit = util.TraceHull({
        start = start, endpos = start - down, mins = -half, maxs = half, mask = MASK_SOLID_BRUSHONLY
    })
    if not hit.HitWorld or hit.HitSky or hit.StartSolid or hit.AllSolid or hit.HitNormal.z < 0.7 then return end
    local pos = hit.HitPos + vector_up * 2
    if freeSpace(ent, pos, half) then return pos end
end

local function recoverPosition(ent, center, last, wall)
    local half = caseHalf
    if ent.IsBWWorldPickup then
        local low, high = ent:WorldSpaceAABB()
        half = (high - low) * 0.5
        if wall then return nearestExit(ent, center, half) end
    end
    -- Prefer the floor directly above the loss. A sideways exit may have no map above it.
    for height = 64, 1024, 64 do
        local pos = landing(ent, center + vector_up * height, half)
        if pos then return pos end
    end
    if last then
        local pos = landing(ent, last + vector_up * 24, half)
        if pos then return pos end
    end
    for _, spawn in ipairs(GAMEMODE.SpawnPoints or ents.FindByClass("info_player_start")) do
        if IsValid(spawn) then
            local pos = landing(ent, spawn:GetPos() + vector_up * 40, half)
            if pos then return pos end
        end
    end
end

local function recoverPickup(ent, center, last, wall)
    if ent.collecting then return end
    local pos = recoverPosition(ent, center, last, wall)
    if not pos then return end
    -- Keep the original pickup and its exact contents, including ammunition and loot credit.
    ent:ForcePlayerDrop()
    if not IsValid(ent) or ent:IsMarkedForDeletion() then return end
    ent.BWStorageExit = CurTime() + 1
    ent:SetPos(pos + (ent:GetPos() - center))
    local phys = ent:GetPhysicsObject()
    if IsValid(phys) then
        phys:SetVelocityInstantaneous(vector_origin)
        phys:SetAngleVelocityInstantaneous(vector_origin)
        phys:Wake()
    end
end

local function purchase(ent)
    -- A purchased prop's catalog ID need not match its physical class.
    for id, active in pairs(BW.Loader.Modules.shop.State) do
        local receipt = active[ent]
        if type(receipt) == "table" then return id, receipt end
    end
end

local function sellOrRemove(ent, center, last)
    local modules = BW.Loader.Modules
    local owner, key = modules.ownership:GetObjectOwner(ent)
    local id, receipt = purchase(ent)
    if not receipt then
        -- Ordinary Sandbox props have no receipt. Leave unowned scenery alone.
        if key or ent.IsBWBase then ent:Remove() end
        return
    end
    if receipt.selling or receipt.storing or receipt.upgrading or receipt.rewarded then return end
    local drops
    if receipt.cases and #receipt.cases > 0 then
        local pos = recoverPosition(ent, center, last)
        if not pos then return end
        receipt.storing = true
        drops = modules.pickups:PrepareCases(pos, receipt.cases)
        receipt.storing = nil
        if not drops then return end
    end
    if not IsValid(ent) or ent:IsMarkedForDeletion() or modules.shop.State[id][ent] ~= receipt
        or not modules.refunds:AutoSell(ent, receipt, owner, id) then
        if drops then modules.pickups:FinishCases(drops, true) end
        return
    end
    if IsValid(ent) and not ent:IsMarkedForDeletion() then ent:Remove() end
    if drops then modules.pickups:FinishCases(drops) end
end

local function check(ent, record)
    local center = ent:WorldSpaceCenter()
    if center == record.last then
        record.retry = nil
        return
    end
    local contents = ent.IsBWWorldPickup and wallContents(center) or 0
    -- Glass and grates can block physics without concealing the pickup.
    if contents ~= 0 and contents ~= CONTENTS_SOLID then
        record.retry = nil
        return
    end
    local wall = contents == CONTENTS_SOLID and insideBrush(ent, center)
    if not wall and util.IsInWorld(center) then
        record.last, record.retry = center, nil
        return
    end
    if record.retry and CurTime() < record.retry then return end
    if wall then
        if ent.collecting or ent:IsPlayerHolding() or not buried(ent, center) then
            record.retry = nil
            return
        end
    elseif not outside(ent) then
        record.retry = nil
        return
    end
    -- Require two consecutive misses so transient physics penetration cannot trigger a sale.
    if not record.retry then
        record.retry = 0
        return
    end
    -- Back off if payment fails or all safe landing spots are blocked.
    record.retry = CurTime() + 5
    if ent.IsBWWorldPickup then
        recoverPickup(ent, center, record.last, wall)
    else
        sellOrRemove(ent, center, record.last)
    end
end

local function sample()
    local rules = BW.Loader.Modules.propprotection
    -- OnEntityCreated can fire before the scripted class and map origin are available.
    for ent in pairs(pending) do
        if IsValid(ent) and not ent:CreatedByMap() and not ent.BWJailPanel
            and (ent.IsBWWorldPickup or ent.IsBWBase or rules:IsProp(ent)) then
            tracked[ent] = tracked[ent] or {}
        end
        pending[ent] = nil
    end
    for ent, record in pairs(tracked) do
        if IsValid(ent) and not ent:IsMarkedForDeletion() then
            check(ent, record)
        else
            tracked[ent] = nil
        end
    end
end

--- Seeds existing objects once and preserves last known positions across refreshes. Server only. Returns nothing.
function MODULE:Init()
    tracked, pending = self.State, {}
    for _, ent in ents.Iterator() do pending[ent] = true end
    self:Hook("OnEntityCreated", function(_, ent) pending[ent] = true end)
    self:Hook("EntityRemoved", function(_, ent) pending[ent], tracked[ent] = nil, nil end)
    self:Timer("Check", 0.5, 0, sample)
end
