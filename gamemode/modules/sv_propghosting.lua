---@class BWPropGhosting : BWModule # Prevents Physics Gun assemblies from pushing players or other props.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Prop Ghosting"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "propprotection" }

---@type BWPropProtection # Existing ownership and Physics Gun permissions for each linked prop.
local rules
local groups, byProp, byPlayer = {}, {}, {}
local checkTimer
local riders = setmetatable({}, { __mode = "k" })

-- NoCollide links do not transmit motion. Following them would let one prop affect
-- unrelated structures, including props deliberately placed inside each other.
local function assembly(ply, root)
    local queue, seen, members = { root }, { [root] = true }, {}
    for _, ent in ipairs(queue) do
        if rules:IsProtectedObject(ent) then
            -- A faded door must finish restoring its own collisions before pickup.
            if ent.BWFaded then return end
            local current = byProp[ent]
            if current and current.holder then return end
            if ent ~= root and ent:IsPlayerHolding() then return end
            if not rules:CanTouch(ply, ent, rules.Physgun) then return end
            members[ent] = true
        end

        for _, link in ipairs(constraint.GetTable(ent)) do
            if link.Type ~= "NoCollide" then
                for _, endpoint in pairs(link.Entity) do
                    local other = endpoint.Entity
                    if IsValid(other) and not other:IsWorld() and not seen[other] then
                        seen[other] = true
                        queue[#queue + 1] = other
                    end
                end
            end
        end
    end
    -- Remember the support before the gun wakes the prop or breaks the ground contact.
    local group = { root = root, holder = ply, members = members }
    for _, rider in player.Iterator() do
        if IsValid(rider) and rider:Alive() and members[rider:GetGroundEntity()] then
            group.riders = group.riders or {}
            group.riders[rider] = rider:GetPos().z
        end
    end
    return group
end

-- Sandbox may still veto a request. Only OnPhysgunPickup can commit this snapshot.
local candidate
local function canPickUp(_, ply, ent)
    candidate = nil
    if not BW.Config.PropProtection.Enabled or not rules:IsProtectedObject(ent) then return end
    if byPlayer[ply] or ent:IsPlayerHolding() then return false end
    candidate = assembly(ply, ent)
    if not candidate then return false end
end

local function ghost(ent, saved)
    local color = saved.color
    ent:SetCollisionGroup(COLLISION_GROUP_WORLD)
    local phys = ent:GetPhysicsObject()
    if IsValid(phys) then phys:RecheckCollisionFilter() end
    ent:SetRenderMode(RENDERMODE_TRANSCOLOR)
    ent:SetColor(Color(color.r, color.g, color.b, math.min(color.a, BW.Config.PropProtection.GhostAlpha)))
end

local function restore(ent, saved)
    if not IsValid(ent) then return end
    ent:SetCollisionGroup(saved.collision)
    ent:SetRenderMode(saved.mode)
    ent:SetColor(saved.color)
end

local function detach(group, ent)
    group.members[ent], byProp[ent] = nil, nil
    if not next(group.members) then groups[group] = nil end
end

local function pickUp(_, ply, root)
    if not BW.Config.PropProtection.Enabled or not rules:IsProtectedObject(root) then return end
    local group = candidate
    candidate = nil
    if not group or group.root ~= root or group.holder ~= ply then group = assembly(ply, root) end
    if not group then
        if IsValid(ply) then ply:DropObject(root) end
        return
    end

    if group.riders then
        for rider, height in pairs(group.riders) do
            if IsValid(rider) then
                rider:SetGroundEntity(NULL)
                riders[rider] = { height = height, untilTick = engine.TickCount() + 2 }
            end
        end
        group.riders = nil
    end

    if not next(groups) then timer.UnPause(checkTimer) end
    groups[group], byPlayer[ply] = true, group
    for ent in pairs(group.members) do
        local previous = byProp[ent]
        local saved
        if previous then
            -- Re-grabbing during the delay must not save the temporary appearance as the original.
            saved = previous.members[ent]
            detach(previous, ent)
        else
            saved = { color = ent:GetColor(), mode = ent:GetRenderMode(), collision = ent:GetCollisionGroup() }
            ghost(ent, saved)
        end
        group.members[ent], byProp[ent] = saved, group
    end

    -- A blocked assembly must still be movable as a unit. Leave pre-existing anchors frozen.
    for ent, saved in pairs(group.members) do
        if ent ~= root and IsValid(saved.frozen) then
            saved.frozen:EnableMotion(true)
            saved.frozen:Wake()
        end
        saved.frozen = nil
    end
end

-- Source can still apply an impulse queued by the old ground contact during movement.
-- Limit only the upward component until that contact clears or a different floor takes over.
local function preventLift(_, ply, move)
    local contact = riders[ply]
    if not contact then return end
    if engine.TickCount() > contact.untilTick or not IsValid(ply) or not ply:Alive()
        or ply:GetMoveType() ~= MOVETYPE_WALK or ply:WaterLevel() >= 2 then
        riders[ply] = nil
        return
    end
    if ply:OnGround() then
        if not byProp[ply:GetGroundEntity()] then
            riders[ply] = nil
            return
        end
        ply:SetGroundEntity(NULL)
    end
    local velocity = move:GetVelocity()
    if velocity.z <= 0 then return end
    velocity.z = 0
    move:SetVelocity(velocity)
    local pos = move:GetOrigin()
    if pos.z > contact.height then
        pos.z = contact.height
        move:SetOrigin(pos)
    end
end

local function preventMove(_, _, ent)
    if byProp[ent] then return false end
end

local function canTool(_, _, trace, mode, tool, button)
    local group = byProp[trace.Entity]
    if group and (mode == "colour" or (mode == "nocollide" and button == 2)) then return false end
    if mode ~= "weld" and mode ~= "axis" then return end
    -- Right-click welding uses a third click anywhere and unfreezes the first endpoint.
    -- Left-click axis alignment also moves a previously selected prop.
    local first = tool and tool.GetEnt and byProp[tool:GetEnt(1)]
    local second = tool and tool.GetEnt and byProp[tool:GetEnt(2)]
    if (group and group.holder) or (first and first.holder) or (second and second.holder) then return false end
    if mode == "weld" and button == 2 and (group or first or second) then return false end
    if mode == "axis" and button == 1 and (group or first) then return false end
end

local function freeze(ent)
    if not rules:CanFreeze(ent) then return end
    local phys = ent:GetPhysicsObject()
    if not IsValid(phys) or not phys:IsMotionEnabled() then return end
    -- Discard the throw before freezing so it cannot resume on a later unfreeze.
    phys:SetVelocityInstantaneous(vector_origin)
    phys:SetAngleVelocityInstantaneous(vector_origin)
    phys:EnableMotion(false)
    return phys
end

local function release(group)
    local ply = group.holder
    if not ply then return end
    byPlayer[ply], group.holder, group.root = nil, nil, nil
    group.readyAt = CurTime() + BW.Config.PropProtection.GhostDelay
    for ent, saved in pairs(group.members) do
        saved.frozen = freeze(ent)
        if saved.frozen and IsValid(ply) then ply:AddFrozenPhysicsObject(ent, saved.frozen) end
    end
end

local function drop(_, ply, ent)
    local group = byPlayer[ply]
    if group and (not ent or ent == group.root) then release(group) end
end

local function removed(_, ent)
    local group = byProp[ent]
    if not group then return end
    detach(group, ent)
    if ent == group.root then release(group) end
end

local function obstructs(group, other)
    -- World-only props and panels cannot obstruct a return to normal collision.
    if not other:IsPlayer() and not byProp[other] and other:GetCollisionGroup() == COLLISION_GROUP_WORLD then return false end
    if not other:IsPlayer() then return other:IsSolid() and rules:IsProtectedObject(other) end
    --- A seated player overlaps their own vehicle by design and must not keep it transparent.
    ---@cast other Player
    return other:Alive() and not group.members[other:GetVehicle()]
end

-- A stationary TraceEntity ignores rotation. Narrow the spatial query with oriented
-- bounds instead, allowing flush faces but never shrinking the player's movement hull.
local inset = Vector(0.1, 0.1, 0.1)
local function blocked(group, ent)
    local low, high = ent:WorldSpaceAABB()
    local pos, angles = ent:GetPos(), ent:GetAngles()
    local mins, maxs = ent:GetCollisionBounds()
    for _, other in ipairs(ents.FindInBox(low, high)) do
        if IsValid(other) and not group.members[other] and obstructs(group, other) then
            local isPlayer = other:IsPlayer()
            local min, max = other:GetCollisionBounds()
            if not isPlayer then min, max = min + inset, max - inset end
            if util.IsOBBIntersectingOBB(pos, angles, mins, maxs,
                other:GetPos(), isPlayer and angle_zero or other:GetAngles(), min, max, 0) then
                return true
            end
        end
    end
    return false
end

--- Checks if a Physics Gun assembly still owns this prop's appearance and collisions. Server only.
---@param ent Entity # Prop that a tool wants to change.
---@return boolean ghosted # True during pickup, the release delay or a blocked restoration.
function MODULE:IsGhosted(ent)
    return byProp[ent] ~= nil
end

local function tryRestore(group)
    -- A single obstructed part should not force repeated spatial queries for the entire build.
    local last = group.blocked
    if group.members[last] and group.members[last].collision ~= COLLISION_GROUP_WORLD
        and IsValid(last) and blocked(group, last) then return end
    for ent, saved in pairs(group.members) do
        if ent ~= last and saved.collision ~= COLLISION_GROUP_WORLD and IsValid(ent) and blocked(group, ent) then
            group.blocked = ent
            return
        end
    end
    -- Restore only after the entire assembly has passed the same check.
    for ent, saved in pairs(group.members) do
        byProp[ent] = nil
        -- An external tool may have enabled motion while collisions were suppressed.
        freeze(ent)
        restore(ent, saved)
    end
    groups[group] = nil
end

--- Finishes a released prop's temporary ghost before a tool captures its state. Server only.
---@param ent Entity # Valid physical prop authorized by CanTool.
---@return boolean ready # False while the assembly is still being held.
function MODULE:PrepareTool(ent)
    local group = byProp[ent]
    if not group then return true end
    if group.holder then return false end
    -- Tools may intentionally overlap props. Leave unrelated parts on the normal release path.
    local saved = group.members[ent]
    detach(group, ent)
    restore(ent, saved)
    return true
end

local function checkHold(group)
    local ply, root = group.holder, group.root
    if not IsValid(ply) or not IsValid(root) or not root:IsPlayerHolding() then return release(group) end
    for ent in pairs(group.members) do
        if not rules:CanTouch(ply, ent, rules.Physgun) then
            ply:DropObject(root)
            return release(group)
        end
    end
end

local function checkGroups()
    local now = CurTime()
    for group in pairs(groups) do
        if group.holder then
            checkHold(group)
        elseif now >= group.readyAt then
            tryRestore(group)
        end
    end
    if not next(groups) then timer.Pause(checkTimer) end
end

--- Resumes held assemblies and their original release deadlines after refresh. Server only. Returns nothing.
function MODULE:Init()
    rules = assert(BW.Loader.Modules.propprotection)
    groups, byProp, byPlayer = self.State, {}, {}
    for group in pairs(groups) do
        if group.holder then byPlayer[group.holder] = group end
        for ent, saved in pairs(group.members) do
            if IsValid(ent) then
                byProp[ent] = group
                ghost(ent, saved)
            end
        end
    end
    checkTimer = self:Timer("Check", 0.25, 0, checkGroups)
    if not next(groups) then timer.Pause(checkTimer) end

    -- Sandbox has finished placing the model. Shop items use a separate freeze policy.
    self:Hook("PlayerSpawnedProp", function(_, ply, _, ent)
        if not IsValid(ply) or not rules:IsProp(ent) or ent:CreatedByMap() then return end
        local phys = freeze(ent)
        if phys then ply:AddFrozenPhysicsObject(ent, phys) end
    end)
    self:Hook("PhysgunPickup", canPickUp)
    self:Hook("OnPhysgunPickup", pickUp)
    self:Hook("FinishMove", preventLift)
    self:Hook("PhysgunDrop", drop)
    self:Hook("PlayerFrozeObject", drop)
    self:Hook("PostPlayerDeath", drop)
    self:Hook("PlayerDisconnected", drop)
    self:Hook("EntityRemoved", removed)

    -- Both targeted and double-reload unfreezes bypass the normal Physics Gun pickup safeguards.
    self:Hook("CanPlayerUnfreeze", function(_, _, ent)
        if byProp[ent] or (BW.Config.PropProtection.Enabled and rules:IsProtectedObject(ent) and rules:CanFreeze(ent)) then
            return false
        end
    end)

    -- Other Sandbox controls cannot bypass the wait or put momentum back into a frozen prop.
    self:Hook("GravGunPickupAllowed", preventMove)
    self:Hook("GravGunPunt", preventMove)
    self:Hook("AllowPlayerPickup", preventMove)
    self:Hook("CanDrive", preventMove)
    self:Hook("CanTool", canTool)
    self:Hook("CanProperty", function(_, _, property, ent)
        if property == "collision" and byProp[ent] then return false end
    end)
end

--- Restores the original rendering and collision groups on unload. Server only. Returns nothing.
function MODULE:Shutdown()
    candidate = nil
    for group in pairs(groups) do
        for ent, saved in pairs(group.members) do restore(ent, saved) end
    end
end
