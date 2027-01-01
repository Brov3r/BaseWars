if SERVER then AddCSLuaFile() end

local ENT = ENT

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = BW.Config.Text.Shop.Items.bw_weapon_gas_grenade
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.DoNotDuplicate = true
ENT.PhysgunDisabled = true
ENT.GravgunDisabled = true
ENT.GrabDisabled = true

ENT.RenderGroup = RENDERGROUP_TRANSLUCENT

--- Replicate only the expiry so late arrivals see the correct fade. Shared. Returns nothing.
function ENT:SetupDataTables()
    self:NetworkVar("Float", 0, "Expires")
end

if CLIENT then
    local smoke = Material("particle/particle_smokegrenade")
    local color = BW.Config.Palette.GasCloud
    local tint = Color(color.r, color.g, color.b, color.a)
    local trace = { mask = MASK_SOLID_BRUSHONLY, output = {} }

    --- Prepare stationary smoke centers once, clipping their spread at walls. Client only. Returns nothing.
    function ENT:Initialize()
        local radius = BW.Config.Gas.Radius
        local box = Vector(radius, radius, radius)
        self:SetRenderBounds(-box, box)
        local pos = self:GetPos()
        self.puffs = { pos }
        for i = 1, 16 do
            local angle = i * 2.4
            local distance = radius * (0.25 + 0.45 * i / 16)
            trace.start = pos
            trace.endpos = pos + Vector(math.sin(angle) * distance, math.cos(angle) * distance, (i % 5) * 13)
            local hit = util.TraceLine(trace) or trace.output
            if not hit.Hit then self.puffs[#self.puffs + 1] = trace.endpos end
        end
    end

    --- Fade and gently lift the smoke without allocating particles each frame. Client only. Returns nothing.
    function ENT:DrawTranslucent()
        local now, cfg = CurTime(), BW.Config.Gas
        local left = self:GetExpires() - now
        if not self.puffs or left <= 0 then return end
        local color = BW.Config.Palette.GasCloud
        tint.r, tint.g, tint.b = color.r, color.g, color.b
        tint.a = color.a * math.Clamp(math.min(left, (cfg.Duration - left) * 2), 0, 1)
        render.SetMaterial(smoke)
        for i, point in ipairs(self.puffs) do
            local size = cfg.Radius * (0.84 + 0.13 * math.sin(now * 1.6 + i))
            render.DrawSprite(point + vector_up * (12 + 8 * math.sin(now + i)), size, size, tint)
        end
    end
    return
end

--- A non-solid emitter has no contact or pickup behavior. Server only. Returns nothing.
function ENT:Initialize()
    self:SetModel("models/weapons/w_eq_smokegrenade_thrown.mdl")
    self:SetMoveType(MOVETYPE_NONE)
    self:SetSolid(SOLID_NONE)
    self:DrawShadow(false)
    self:SetExpires(CurTime() + BW.Config.Gas.Duration)
    self.nextPulse = CurTime()
    self:EmitSound("weapons/smokegrenade/sg_explode.wav", 65, 110, 0.45)
    self:NextThink(self.nextPulse)
end

--- Once released, the cloud affects all exposed players regardless of the trigger's targeting rules. Server only.
---@return boolean scheduled # True keeps the next pulse or the exact expiry.
function ENT:Think()
    local now, owner = CurTime(), self:GetCreator()
    if now >= self:GetExpires() or not IsValid(owner) then self:Remove() return true end
    local defenses, cfg = BW.Loader.Modules.defenses, BW.Config.Gas
    if not defenses then self:Remove() return true end
    if now >= self.nextPulse then
        self.nextPulse = self.nextPulse + 1
        if not IsValid(self.gasEmitter) then self.gasEmitter = nil end
        for _, ply in player.Iterator() do
            if ply:Alive() and ply:Team() ~= TEAM_SPECTATOR and ply:GetObserverMode() == OBS_MODE_NONE
                and not BW.IsHidden(ply) and not BW.IsJailed(ply) and not ply:HasGodMode()
                and defenses:Reach(self, ply, cfg.Radius) then
                defenses:Damage(owner, self, ply, cfg.Damage, DMG_NERVEGAS)
            end
        end
    end
    self:NextThink(math.min(self:GetExpires(), self.nextPulse))
    return true
end
