if SERVER then AddCSLuaFile() return end

---@class BWScanPulse : EFFECT # Short-lived scan rings centered on the target player.
local EFFECT = EFFECT
local ring = Material("effects/select_ring")
local low, high = Vector(-112, -112, -80), Vector(112, 112, 80)
local down = Vector(0, 0, -1)

--- Bind the pulses to the scanned player without transmitting positions every frame. Client only. Returns nothing.
---@param data CEffectData # Confirmed scan target and initial center.
function EFFECT:Init(data)
    self.target, self.started = data:GetEntity(), CurTime()
    self:SetPos(data:GetOrigin())
    self:SetRenderBounds(low, high)
    local tint = BW.Config.Palette.Cyan
    self.tint = Color(tint.r, tint.g, tint.b)
end

--- Follow the visible target for two seconds. Client only.
---@return boolean active # False when the player disappears or the last wave has faded.
function EFFECT:Think()
    if not IsValid(self.target) or self.target:IsDormant() or CurTime() - self.started >= 2 then return false end
    self:SetPos(self.target:WorldSpaceCenter())
    return true
end

--- Draw expanding rings from both sides of their plane. Client only. Returns nothing.
function EFFECT:Render()
    render.SetMaterial(ring)
    local elapsed = CurTime() - self.started
    for i = 0, 2 do
        local phase = (elapsed - i * 0.4) / 1.2
        if phase >= 0 and phase < 1 then
            local pos = self:GetPos() + vector_up * (phase * 52 - 24)
            local size = 28 + phase * 188
            self.tint.a = math.floor(230 * (1 - phase))
            render.DrawQuadEasy(pos, vector_up, size, size, self.tint, 0)
            render.DrawQuadEasy(pos, down, size, size, self.tint, 0)
        end
    end
end
