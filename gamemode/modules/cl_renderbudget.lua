---@class BWRenderBudget : BWModule # Shared client visibility and sampling rules for camera-facing labels.
---@field Values table<string, integer> # Live graphics preferences, updated in place by the settings page.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "3D Interface"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "graphics" }

local cfg, values
local frame, aimedPlayer, used, checks
local sight = { mask = MASK_VISIBLE, output = {} }
---@type BWGraphics # Invalidates cached measurements when local preferences change.
local graphics

--- Shares the graphics module's live values without polling client convars. Client only. Returns nothing.
function MODULE:Init()
    graphics = assert(BW.Loader.Modules.graphics)
    cfg, values = BW.Config.Graphics.Interface, graphics.Values
    self.Values = values
end

--- Rejects labels behind or outside the view before measuring text. Client only.
---@param pos Vector # World-space center of the billboard in the current 3D context.
---@return boolean visible # True inside the viewport with a small margin for partially visible text.
function MODULE:OnScreen(pos)
    local point = pos:ToScreen()
    if not point.visible then return false end
    local w, h = ScrW(), ScrH()
    return point.x >= -w * 0.06 and point.x <= w * 1.06 and point.y >= -h * 0.06 and point.y <= h * 1.06
end

--- Checks access to a player label before copying a bone transform. Client only.
---@param viewer Player # Local viewer used for the cached aim trace.
---@param ply Player # Nearby player already checked for visibility and team preferences.
---@param tag table # Label cache, shared by any additional render passes.
---@return boolean eligible # False when the frame's secondary label allowance is exhausted.
---@return boolean aimed # True for the player under the crosshair, who has a reserved slot.
function MODULE:NameSlot(viewer, ply, tag)
    local now = FrameNumber()
    if frame ~= now then
        frame, used, checks = now, 0, 0
        local hit = viewer:GetEyeTrace().Entity
        aimedPlayer = nil
        if hit and IsValid(hit) and hit:IsPlayer() and hit ~= viewer then
            --- The eye trace can also hit props and the world.
            ---@cast hit Player
            if hit:Alive() and not hit:IsDormant() and not BW.IsHidden(hit) and not hit:GetNoDraw()
                and not hit:GetNWBool("BW_IsInvis") and EyePos():DistToSqr(hit:GetPos()) < values.NameRange * values.NameRange then
                aimedPlayer = hit
            end
        end
    end
    if ply == aimedPlayer then return true, true end
    local limit = cfg.Limits[values.Density + 1]
    return limit == 0 or tag.counted == frame or used < limit - (aimedPlayer and 1 or 0), false
end

local function clear(viewer, ent, pos)
    sight.filter, sight.start, sight.endpos = viewer, EyePos(), pos
    local hit = util.TraceLine(sight) or sight.output
    return not hit.StartSolid and not hit.AllSolid and (not hit.Hit or hit.Entity == ent)
end

--- Spreads secondary player visibility checks across frames. Client only.
---@param viewer Player # Viewer ignored by the line of sight check.
---@param ply Player # Player whose post-draw hook is active.
---@param tag table # Cache of the last result and next trace deadline.
---@param pos Vector # Position above the player's head.
---@param aimed boolean # True when the current eye trace already identified this player.
---@return boolean visible # False for blocked or off-screen labels. The engine depth test remains enabled.
function MODULE:ShowName(viewer, ply, tag, pos, aimed)
    if not self:OnScreen(pos) then return false end
    if aimed then return true end
    local now = RealTime()
    -- Untested names still use depth testing. Do not spend one trace per player per frame.
    if checks < 3 and (not tag.nextSight or now >= tag.nextSight) then
        checks = checks + 1
        tag.nextSight = now + 0.15
        tag.blocked = not clear(viewer, ply, pos)
    end
    if tag.blocked then return false end
    if tag.counted ~= frame then
        tag.counted, used = frame, used + 1
    end
    return true
end

--- Revalidates old object targets before drawing a depth-independent label. Client only.
---@param viewer Player # Local viewer, ignored by the camera trace.
---@param ent Entity # Object visible during the grace period or a crossfade.
---@param tag table # Per-object visibility cache.
---@param pos Vector # World-space anchor for the object label.
---@return number? distance # Squared distance to the nearest surface, nil when occluded or out of range.
function MODULE:Retained(viewer, ent, tag, pos)
    local origin = viewer:GetShootPos()
    local distance = origin:DistToSqr(ent:NearestPoint(origin))
    if distance > values.InfoRange * values.InfoRange then return end
    if not tag.nextSight or tag.updated >= tag.nextSight
        or tag.camera:DistToSqr(EyePos()) > 64 or tag.anchor:DistToSqr(pos) > 64 then
        tag.camera, tag.anchor = EyePos(), pos
        tag.nextSight = tag.updated + 0.1
        tag.blocked = not clear(viewer, ent, pos)
    end
    if not tag.blocked then return distance end
end

--- Selects information density without suppressing core identification. Client only.
---@param squared number # Squared distance to the player or object's visible surface.
---@param range number # Effective maximum distance in Source units.
---@param aimed boolean # Whether this subject is the current crosshair target.
---@return integer level # Zero for the basic line, one for intermediate detail, two with optional data.
function MODULE:Detail(squared, range, aimed)
    local extra = values.Extras
    if extra == 3 or (extra > 0 and aimed) or (extra == 2 and squared <= range * range * 0.25) then return 2 end
    if aimed or squared <= range * range * 0.64 then return 1 end
    return 0
end

--- Refreshes data on a fixed clock while leaving motion and drawing frame-synchronous. Client only.
---@param tag table # One subject's persistent display cache.
---@param detail integer # Requested level of detail for the current frame.
---@return boolean due # True on first display, a changed layout or a completed sample interval.
function MODULE:Due(tag, detail)
    local now = RealTime()
    if tag.revision == graphics.Revision and tag.detail == detail and now < tag.nextRead then return false end
    tag.revision, tag.detail = graphics.Revision, detail
    tag.nextRead = now + 1 / cfg.Rates[values.Rate + 1]
    return true
end
