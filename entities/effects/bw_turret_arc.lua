if SERVER then AddCSLuaFile() return end

---@class BWTurretArc : EFFECT # Short depth-tested lightning strike between a coil and a confirmed hit.
---@field points Vector[] # Segments generated once so the arc stays connected as it fades.
---@field expires number # Client game time when the arc can be released.
local EFFECT = EFFECT
local beam = Material("effects/laser1")
local glow = Material("sprites/light_glow02_add")
local lifetime = 0.16

--- Build a jagged path with fixed endpoints and bounds covering both sides of a wall. Client only. Returns nothing.
---@param data CEffectData # Start is the firing coil, origin is the victim's center at discharge.
function EFFECT:Init(data)
    local start, finish = data:GetStart(), data:GetOrigin()
    local delta = finish - start
    local distance = start:Distance(finish)
    local segments = math.Clamp(math.ceil(distance / 20), 3, 24)
    local jitter = math.min(9, distance * 0.08)
    local points = { start }
    for i = 1, segments - 1 do
        points[i + 1] = start + delta * (i / segments) + VectorRand() * jitter
    end
    points[segments + 1] = finish
    self.points, self.expires = points, CurTime() + lifetime
    self:SetPos(start + delta * 0.5)
    local extent = Vector(math.abs(delta.x), math.abs(delta.y), math.abs(delta.z)) * 0.5
    self:SetRenderBounds(-extent, extent, Vector(16, 16, 16))
end

--- Release the effect after the last flash. Client only.
---@return boolean active # False when the discharge has faded.
function EFFECT:Think()
    return CurTime() < self.expires
end

--- Draw a white core and a blue halo with normal depth testing. Client only. Returns nothing.
function EFFECT:Render()
    local fade = (self.expires - CurTime()) / lifetime
    if fade <= 0 then return end
    local points, colors = self.points, BW.Config.Palette
    render.SetMaterial(beam)
    for i = 2, #points do
        render.DrawBeam(points[i - 1], points[i], 7 * fade, 0, 1, colors.Blue)
        render.DrawBeam(points[i - 1], points[i], 2 * fade, 0, 1, colors.White)
    end
    render.SetMaterial(glow)
    render.DrawSprite(points[1], 16 * fade, 16 * fade, colors.Cyan)
    render.DrawSprite(points[#points], 24 * fade, 24 * fade, colors.LightCyan)
end
