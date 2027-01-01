if SERVER then
    AddCSLuaFile()
end

---@class BWPhysicsProp : ENT # A physical prop with independent server health and model-specific resistance.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "base_gmodentity"
ENT.PrintName = BW.Config.Text.Entities.PropPhysics
ENT.Author = "Brov3r"
ENT.Spawnable = false

if CLIENT then
    --- Draws the prop with its current material and color. Client only. Returns nothing.
    function ENT:Draw()
        self:DrawModel()
    end
    return
end

--- Initializes physics and the starting health for this copy. Server only. Returns nothing.
function ENT:Initialize()
    local model = self:GetModel()
    if not model or not util.IsValidModel(model) then
        self:SetModel("models/props_junk/wood_crate001a.mdl")
    end

    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    local phys = self:GetPhysicsObject()
    if not IsValid(phys) then
        BW.Log.warn("[Prop Physics]", "No physics object for", self:GetModel())
        self:Remove()
        return
    end

    local props = BW.Loader.Modules.prophealth
    --- The loader binds the model catalog before Sandbox spawns props.
    ---@cast props BWPropHealth
    props:Setup(self)
    phys:Wake()
end

local function bypassesResistance(info, class)
    if class == "" then return false end
    local attacker = info:GetAttacker()
    if not IsValid(attacker) or not attacker:IsPlayer() then return false end

    -- A weapon switch after firing must not change an identified hit.
    local weapon = info:GetWeapon()
    if not IsValid(weapon) then
        weapon = info:GetInflictor()
        if not IsValid(weapon) or weapon == attacker then
            --- Only a player can supply the fallback active weapon.
            ---@cast attacker Player
            weapon = attacker:GetActiveWeapon()
        end
    end
    return IsValid(weapon) and weapon:GetClass() == class
end

--- Breaks the depleted prop once and releases its Sandbox and shop limits. Server only. Returns nothing.
---@param info CTakeDamageInfo # Lethal hit whose force determines the direction of the fragments.
function ENT:Destruct(info)
    if self:IsMarkedForDeletion() then return end
    local xp = BW.Loader.Modules.actionxp
    if xp then xp:Destroyed(self, info:GetAttacker()) end
    local effect = EffectData()
    effect:SetOrigin(self:GetPos())
    util.Effect("Explosion", effect, true, true)
    self:GibBreakServer(info:GetDamageForce())
    self:Remove()
end

--- Applies the same resistance to scripted and native Sandbox props. Server only.
---@param info CTakeDamageInfo # Incoming hit after the damage hooks have had a chance to veto it.
---@return integer applied # HP actually removed, or zero for blocked, empty or already lethal hits.
function ENT:OnTakeDamage(info)
    local health, damage = self:Health(), info:GetDamage()
    if health <= 0 or damage <= 0 or self:IsMarkedForDeletion() then return 0 end

    local props = BW.Loader.Modules.prophealth
    --- Resolve live damage rules without resetting a damaged prop on Lua refresh.
    ---@cast props BWPropHealth
    local _, destructible = props:Settings(self:GetModel())
    if not destructible then return 0 end

    local settings = BW.Config.PropPhysics
    if (info:IsDamageType(DMG_BULLET) or info:IsDamageType(DMG_BUCKSHOT)
        or info:IsDamageType(DMG_CLUB) or info:IsDamageType(DMG_SLASH))
        and not bypassesResistance(info, settings.FullDamageWeapon) then
        local chance = settings.DamageChance
        if chance <= 0 or (chance < 1 and math.random() >= chance) then return 0 end
        damage = settings.HitDamage
        if damage <= 0 then return 0 end
    end

    -- Apply outgoing modifiers to the resisted hit before rounding to whole HP.
    local effects = BW.Loader.Modules.effectdamage
    --- Props can still take normal damage while the optional effect module is reloading.
    ---@cast effects BWEffectDamage, +nil
    if effects then
        damage = effects:Resolve(self, info, damage)
        if damage <= 0 then return 0 end
    end

    local skills = BW.Loader.Modules.skillbuild
    --- Structural triggers are optional during module refresh.
    ---@cast skills BWSkillBuild, +nil
    local applied = math.min(health, skills and skills:WholeDamage(self, damage) or math.ceil(damage))
    if applied == 0 then return 0 end
    self:SetHealth(health - applied)
    if skills then skills:Damaged(self, info, applied) end
    if applied == health then ENT.Destruct(self, info) end
    return applied
end
