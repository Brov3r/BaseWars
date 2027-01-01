if SERVER then
    AddCSLuaFile()
end

---@class BWBaseEntity : ENT # Physical BaseWars equipment with server-owned health and interactions.
---@field Model string # Model path with a physics mesh, used at spawn.
---@field InitialHealth integer # Positive starting and maximum HP for each new instance.
---@field WaterDamage integer # HP lost per second at any water depth. Zero disables water damage.
---@field GrabDisabled boolean # True blocks lifting with the use key without blocking OnUse.
---@field GravgunDisabled boolean # True blocks both Gravity Gun pickup and punt.
---@field PhysgunDisabled boolean # True blocks Physics Gun manipulation even for the owner.
---@field FreezeDisabled boolean # True keeps physics movable on purchase, after pickup and on manual Physics Gun freeze attempts.
---@field inWater? boolean # Server immersion sample shared with derived classes after the first Think.
---@field OnDestroyed? fun(self: BWBaseEntity, info: CTakeDamageInfo) # Server only. Optionally handles the lethal hit before automatic removal.
---@field OnUse? fun(self: BWBaseEntity, ply: Player) # Server only. Handles one permitted key press. Omit for passive equipment.
---@field OnInteract? fun(self: BWBaseEntity, other: Entity) # Server only. Handles an allowed contact once when it begins. Omit to disable the trigger.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = BW.Config.Text.Entities.Base
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.DoNotDuplicate = true
ENT.IsBWBase = true

ENT.Model = "models/props_junk/wood_crate001a.mdl"
ENT.InitialHealth = 100
ENT.WaterDamage = 10
ENT.GrabDisabled = true
ENT.GravgunDisabled = true
ENT.PhysgunDisabled = false
ENT.FreezeDisabled = false

-- base_anim already draws the model on the client.
if CLIENT then return end

--- Initializes physics and durability from the derived class. Server only. Returns nothing.
function ENT:Initialize()
    self:SetModel(self.Model)
    if not self:PhysicsInit(SOLID_VPHYSICS) then
        BW.Log.warn("[bw_base]", self:GetClass(), "No physics mesh for", self.Model)
        self:Remove()
        return
    end

    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetMaxHealth(self.InitialHealth)
    self:SetHealth(self.InitialHealth)
    self:SetUseType(SIMPLE_USE)
    if self.OnInteract then self:SetTrigger(true) end
    self:NextThink(CurTime() + 1)
    self:PhysWake()
end

--- Applies the final hit after faction protection and player effects. Server only.
---@param info CTakeDamageInfo # Damage event passed through the server damage hooks.
---@return integer applied # HP lost, or zero for an empty hit or an already destroyed entity.
function ENT:OnTakeDamage(info)
    local health, damage = self:Health(), info:GetDamage()
    if health <= 0 or damage <= 0 or self:IsMarkedForDeletion() then return 0 end

    local skills = BW.Loader.Modules.skillbuild
    --- Structural triggers are optional during module refresh.
    ---@cast skills BWSkillBuild, +nil
    local applied = math.min(health, skills and skills:WholeDamage(self, damage) or math.ceil(damage))
    if applied == 0 then return 0 end
    self:SetHealth(health - applied)
    if skills then skills:Damaged(self, info, applied) end
    if applied == health then
        if self.OnDestroyed then self:OnDestroyed(info) end
        if IsValid(self) and not self:IsMarkedForDeletion() then self:Remove() end
    end
    return applied
end

local function isInWater(ent)
    if ent:WaterLevel() > 0 then return true end

    -- Check the bottom of the casing even when the physics object's origin is still dry.
    local bottom, top = ent:WorldSpaceAABB()
    bottom.x = (bottom.x + top.x) * 0.5
    bottom.y = (bottom.y + top.y) * 0.5
    bottom.z = bottom.z + 0.1
    return bit.band(util.PointContents(bottom), CONTENTS_WATER) ~= 0
end

--- Samples immersion once per second, including when physics is asleep. Server only.
---@return boolean scheduled # True keeps the next check on the one-second schedule.
function ENT:Think()
    self:NextThink(CurTime() + 1)
    self.inWater = isInWater(self)
    if self.WaterDamage <= 0 or not self.inWater then return true end

    -- Attribute environmental damage to the world, independent of the last physics attacker.
    local world, info = game.GetWorld(), DamageInfo()
    info:SetAttacker(world)
    info:SetInflictor(world)
    info:SetDamageType(DMG_DROWN)
    info:SetDamage(self.WaterDamage)
    self:TakeDamageInfo(info)
    return true
end

--- Override to change who may use this equipment. Server only.
---@param ply Player # Living player pressing the use key.
---@return boolean allowed # True only for the authenticated owner by default.
function ENT:CanUse(ply)
    local protection = BW.Loader.Modules.propprotection
    --- Reuse the owner-only check without granting use through physics permissions.
    ---@cast protection BWPropProtection, +nil
    return protection ~= nil and protection:CanEdit(ply, self)
end

--- Dispatches one key press to the derived class. Server only. Returns nothing.
---@param activator Entity # Entity responsible for the use input.
function ENT:Use(activator)
    if not self.OnUse or self:Health() <= 0 or self:IsMarkedForDeletion() then return end
    if not IsValid(activator) or not activator:IsPlayer() then return end
    --- Only player activators can pass the life and access checks.
    ---@cast activator Player
    if not activator:Alive() or not self:CanUse(activator) then return end
    local runtime = BW.Loader.Modules.skillstate
    local session = runtime and runtime.State[activator]
    if session and session.v.repair and activator:KeyDown(IN_DUCK) then return end
    self:OnUse(activator)
end

--- Override to change which contacts this equipment accepts. Server only.
---@param other Entity # Valid non-player object touching this entity.
---@return boolean allowed # True by default for a shared owner key, including during disconnect grace.
function ENT:CanInteract(other)
    local ownership = BW.Loader.Modules.ownership
    --- Resolve the active ownership module after Lua refresh.
    ---@cast ownership BWOwnership, +nil
    if not ownership then return false end
    local _, key = ownership:GetObjectOwner(self)
    if not key then return false end
    local _, otherKey = ownership:GetObjectOwner(other)
    return key == otherKey
end

--- Dispatches only the start of contact so resting objects do not repeat actions. Server only. Returns nothing.
---@param other Entity # Object entering this entity's trigger.
function ENT:StartTouch(other)
    if not self.OnInteract or self:Health() <= 0 or self:IsMarkedForDeletion() then return end
    if not IsValid(other) or other == self or other:IsWorld() or other:IsPlayer() or other:IsMarkedForDeletion() then return end
    if self:CanInteract(other) then self:OnInteract(other) end
end
