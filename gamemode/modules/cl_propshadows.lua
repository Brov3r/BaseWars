---@class BWPropShadows : BWModule # Local shadow overrides limited to networked physics props.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Prop Shadows"
MODULE.Author = "Brov3r"

local classes = { prop_physics = true, prop_physics_multiplayer = true, prop_physics_override = true }
local props, indices, suppressed = {}, {}, {}
local cursor, mode, radius, timerID = 1, 0, 0, nil

local function track(_, ent)
    if mode == 0 or indices[ent] or not IsValid(ent) or not classes[ent:GetClass()] then return end
    props[#props + 1] = ent
    indices[ent] = #props
end

local function forget(_, ent)
    local index = indices[ent]
    if not index then return end
    local last = props[#props]
    props[index], indices[last] = last, index
    props[#props], indices[ent], suppressed[ent] = nil, nil, nil
end

local function restore(ent)
    -- Only undo changes made here. Props already marked EF_NOSHADOW are left alone.
    if suppressed[ent] and IsValid(ent) then ent:DrawShadow(true) end
    suppressed[ent] = nil
end

local function update()
    local ply = LocalPlayer()
    if not IsValid(ply) or #props == 0 then return end
    local origin = ply:EyePos()
    -- Bound work on dense maps and revisit props after they re-enter the visibility set.
    for _ = 1, math.min(128, math.ceil(#props / 5)) do
        if cursor > #props then cursor = 1 end
        local ent = props[cursor]
        if not IsValid(ent) then
            forget(nil, ent)
        else
            cursor = cursor + 1
            if not ent:IsDormant() then
                if mode == 3 or origin:DistToSqr(ent:GetPos()) > radius then
                    if not ent:IsEffectActive(EF_NOSHADOW) then
                        ent:DrawShadow(false)
                        suppressed[ent] = true
                    end
                elseif suppressed[ent] then
                    restore(ent)
                end
            end
        end
    end
end

--- Changes the local distance budget and restores affected shadows when disabled. Client only. Returns nothing.
---@param value integer # Zero preserves the map, one and two limit distance, three hides physical prop shadows.
function MODULE:SetMode(value)
    if mode == value then return end
    mode = value
    if mode == 0 then
        if timerID then timer.Remove(timerID) end
        timerID = nil
        for ent in pairs(suppressed) do restore(ent) end
        props, indices, cursor = {}, {}, 1
        return
    end
    local cfg = BW.Config.Graphics
    local distance = mode == 1 and cfg.MediumShadows or cfg.NearShadows
    radius = distance * distance
    if timerID then return end
    for _, ent in ipairs(ents.FindByClass("prop_physics*")) do track(self, ent) end
    timerID = self:Timer("Distance", 0.1, 0, update)
end

--- Tracks new and removed props without a per-frame entity scan. Client only. Returns nothing.
function MODULE:Init()
    self:Hook("NetworkEntityCreated", track)
    self:Hook("EntityRemoved", forget)
end

--- Restores the state owned by this module before reload. Client only. Returns nothing.
function MODULE:Shutdown()
    self:SetMode(0)
end
