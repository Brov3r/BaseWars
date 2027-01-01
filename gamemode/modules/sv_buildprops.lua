---@class BWBuildProps : BWModule # Prop placement and tool actions.
local MODULE = MODULE
MODULE.Name = "Building Props"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "propghosting", "spawnrestrictions", "notify" }

local protection, ghosting, ownership, worldLinks

--- Accepts movable and frozen props without stealing a held assembly. Server only.
---@param ent Entity # Candidate physical prop, never equipment or map scenery.
---@return boolean ready # False for an invalid, parented or held target.
function MODULE:Prepare(ent)
    if not protection:IsProp(ent) or ent:CreatedByMap() or ent:IsMarkedForDeletion() or not ent:IsSolid()
        or ent:IsPlayerHolding() or IsValid(ent:GetParent()) or not IsValid(ent:GetPhysicsObject()) then return false end
    return ghosting:PrepareTool(ent)
end

local function inReach(ply, ent, pos, angles)
    local center = LocalToWorld(ent:OBBCenter(), angle_zero, pos, angles)
    return ply:GetShootPos():DistToSqr(center) <= 512 * 512
end

local function stack(tool, trace, single)
    local ply, ent = tool:GetOwner(), trace.Entity
    local model = ent:GetModel()
    if ent:GetModelScale() ~= 1 or not util.IsValidProp(model)
        or not gamemode.Call("PlayerSpawnObject", ply, model) then return false end
    local step, count = tool:StackLayout(ent, trace.HitNormal)
    if single then count = 1 end
    local pos, angles = ent:GetPos(), ent:GetAngles()
    local copies = {}
    for i = 1, count do
        local dest = pos + step * i
        if not inReach(ply, ent, dest, angles) then break end
        -- MakeProp runs PlayerSpawnProp and PlayerSpawnedProp for every copy.
        -- Never duplicate constraints, entity modifiers, door bindings or health.
        local copy = MakeProp(ply, dest, angles, model, nil, { Skin = ent:GetSkin() })
        if not copy or not IsValid(copy) then break end
        local phys = copy:GetPhysicsObject()
        if not IsValid(phys) or ownership:GetObjectOwner(copy) ~= ply then
            copy:Remove()
            break
        end
        -- Sandbox can replace a malformed physics mesh after PlayerSpawnedProp.
        if phys:IsMotionEnabled() then
            phys:EnableMotion(false)
            ply:AddFrozenPhysicsObject(copy, phys)
        end
        copy:SetRenderMode(ent:GetRenderMode())
        copy:SetColor(ent:GetColor())
        copy:SetMaterial(ent:GetMaterial())
        ply:AddCleanup("props", copy)
        copies[#copies + 1] = copy
    end
    if #copies == 0 then return false end
    undo.Create(tool.Mode)
    undo.SetPlayer(ply)
    for _, copy in ipairs(copies) do undo.AddEntity(copy) end
    undo.Finish(tool.Name)
    return true
end

local function adjust(tool, ent, trace, rotate, secondary)
    local normal = trace.HitNormal
    if tool:ReadNumber("axes", 0, 1) == 1 then normal = tool.BuildAxis(ent, normal, 0) end
    local sign = secondary and -1 or 1
    if tool:GetOwner():KeyDown(IN_SPEED) then sign = -sign end
    local pos, angles = ent:GetPos(), ent:GetAngles()
    if rotate then
        angles:RotateAroundAxis(normal, sign * tool:ReadNumber("rotation", 0.1, 180))
        -- Models with an offset origin must rotate around their center.
        local offset = LocalToWorld(ent:OBBCenter(), angle_zero, vector_origin, angles)
        pos = ent:WorldSpaceCenter() - offset
    else
        pos = pos - normal * (sign * tool:ReadNumber("distance", 0.1, 32))
    end
    return pos, angles
end

local function snap(tool, ent, trace, anchor)
    -- Reconstruct the picked face even if the prop moved between clicks.
    local source = (ent:LocalToWorld(anchor.normal) - ent:GetPos()):GetNormalized()
    local target = -trace.HitNormal
    local angles, cross = ent:GetAngles(), source:Cross(target)
    local dot = math.Clamp(source:Dot(target), -1, 1)
    if cross:LengthSqr() > 0.00000001 then
        angles:RotateAroundAxis(cross:GetNormalized(), math.deg(math.acos(dot)))
    elseif dot < 0 then
        -- Opposite normals have no unique rotation axis. Keep upright walls upright.
        local up = math.abs(source.z) > 0.99 and ent:GetForward() or vector_up
        if math.abs(up:Dot(source)) > 0.99 then up = ent:GetUp() end
        angles:RotateAroundAxis((up - source * up:Dot(source)):GetNormalized(), 180)
    end
    local offset = LocalToWorld(anchor.point, angle_zero, vector_origin, angles)
    return trace.HitPos + trace.HitNormal * tool:ReadNumber("offset", 0, 64) - offset, angles
end

local function precision(tool, trace, secondary)
    local ply, ent = tool:GetOwner(), trace.Entity
    local action = math.floor(tool:ReadNumber("action", 0, 2))
    local anchor = tool.BWAnchor
    if action ~= 2 then
        tool.BWAnchor, anchor = nil, nil
    elseif secondary or anchor and (anchor.owner ~= ply or CurTime() > anchor.expires) then
        tool.BWAnchor = nil
        return false
    elseif anchor then
        if ent == anchor.ent or not trace.HitWorld and not protection:IsProp(ent) then return false end
        ent = anchor.ent
        -- CanTool covered the destination. Recheck the original prop at commit time too.
        if not IsValid(ent) or not protection:CanTouch(ply, ent, protection.Toolgun, tool.Mode)
            or ply:GetShootPos():DistToSqr(ent:WorldSpaceCenter()) > 512 * 512 or not ply:Visible(ent) then
            tool.BWAnchor = nil
            return false
        end
    end
    if not MODULE:Prepare(ent) then return false end
    -- The world collision pair does not attach the prop to anything.
    local link = worldLinks[ent]
    local hasWorldLink = type(link) ~= "number" and IsValid(link)
    if ent:IsConstrained() and (not hasWorldLink or #constraint.GetTable(ent) > 1) then return false end
    if action == 2 and not anchor then
        tool.BWAnchor = {
            ent = ent, owner = ply, expires = CurTime() + 20,
            point = ent:WorldToLocal(trace.HitPos), normal = ent:WorldToLocal(ent:GetPos() + trace.HitNormal)
        }
        ply:Notify(BW.NotifyType.Info, BW.TextFor(ply).BuildTools.Selected)
        return true
    end
    local pos, angles
    if anchor then
        pos, angles = snap(tool, ent, trace, anchor)
    else
        pos, angles = adjust(tool, ent, trace, action == 1, secondary)
    end
    if not inReach(ply, ent, pos, angles) then return false end
    tool.BWAnchor = nil
    local phys = ent:GetPhysicsObject()
    if tool:ReadNumber("freeze", 0, 1) == 1 and phys:IsMotionEnabled() then
        phys:SetVelocityInstantaneous(vector_origin)
        phys:SetAngleVelocityInstantaneous(vector_origin)
        phys:EnableMotion(false)
        ply:AddFrozenPhysicsObject(ent, phys)
    end
    ent:SetAngles(angles)
    ent:SetPos(pos)
    if phys:IsMotionEnabled() then phys:Wake() end
    return true
end

local function collision(ply, ent, restore)
    local link, t = worldLinks[ent], BW.TextFor(ply).BuildTools
    -- Before Lua refresh the old tool stored the original collision group here.
    -- Only restore that group when the player explicitly revisits the prop.
    if type(link) == "number" then
        if ent:GetCollisionGroup() == COLLISION_GROUP_WORLD then
            ent:SetCollisionGroup(link)
            ent:GetPhysicsObject():RecheckCollisionFilter()
        end
        worldLinks[ent], link = nil, nil
        if restore then return true end
    end
    if restore then
        if not link or not IsValid(link) then return false end
        link:Remove()
        worldLinks[ent] = nil
    else
        if IsValid(link) or not ply:CheckLimit("constraints") then return false end
        -- Disable only this pair. Removing it restores world collision without touching other links.
        link = constraint.NoCollide(ent, game.GetWorld(), 0, 0, true)
        if not IsValid(link) then return false end
        worldLinks[ent] = link
        ply:AddCount("constraints", link)
        ply:AddCleanup("nocollide", link)
    end
    local phys = ent:GetPhysicsObject()
    phys:RecheckCollisionFilter()
    if phys:IsMotionEnabled() then phys:Wake() end
    ply:Notify(BW.NotifyType.Success, restore and t.CollisionRestored or t.IgnoreMap)
    return true
end

--- Applies the selected prop operation after the Tool Gun's CanTool checks. Server only.
---@param tool table # Equipped Sandbox tool with bounded numeric controls.
---@param trace TraceResult # Server hit used to select the prop and surface normal.
---@param secondary? boolean # True for right click, omitted for left click.
---@return boolean applied # False when the prop, requested transform or spawn is unavailable.
function MODULE:Apply(tool, trace, secondary)
    local ply, ent = tool:GetOwner(), trace.Entity
    if tool.Mode == "bw_precision" then return precision(tool, trace, secondary) end
    if not ent or not self:Prepare(ent) then return false end
    if tool.Mode == "bw_stacker" then return stack(tool, trace, secondary) end
    return collision(ply, ent, secondary)
end

--- Retains only this tool's collision pairs across refreshes. Server only. Returns nothing.
function MODULE:Init()
    local modules = BW.Loader.Modules
    protection, ghosting, ownership = modules.propprotection, modules.propghosting, modules.ownership
    worldLinks = self.State
    self:Hook("EntityRemoved", function(_, ent) worldLinks[ent] = nil end)
end
