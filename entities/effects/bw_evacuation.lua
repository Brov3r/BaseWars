---@class BWEvacuationSmoke : EFFECT # A single local particle burst at the point where evacuation triggered.
local EFFECT = EFFECT

--- Release the emitter immediately so particles fade independently. Client only. Returns nothing.
---@param data CEffectData # Origin supplied by the server on a confirmed low-health hit.
function EFFECT:Init(data)
    local pos = data:GetOrigin()
    local emitter = ParticleEmitter(pos)
    if not emitter then return end
    local color = BW.Config.Palette.Gray400
    for i = 1, 24 do
        local particle = emitter:Add("particle/particle_smokegrenade", pos + VectorRand() * 20)
        if particle then
            particle:SetVelocity(VectorRand() * 72 + vector_up * 14)
            particle:SetAirResistance(65)
            particle:SetDieTime(math.Rand(2.5, 3.2))
            particle:SetStartAlpha(230)
            particle:SetEndAlpha(0)
            particle:SetStartSize(25)
            particle:SetEndSize(80)
            particle:SetColor(color.r, color.g, color.b)
            particle:SetRoll(math.Rand(0, math.pi * 2))
            particle:SetRollDelta(math.Rand(-0.4, 0.4))
        end
    end
    emitter:Finish()
end

--- No further simulation is required. Client only.
---@return boolean retain # Always false to release the effect after the initial burst.
function EFFECT:Think() return false end

--- The particle system handles drawing. Client only. Returns nothing.
function EFFECT:Render() end
