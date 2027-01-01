if SERVER then
    AddCSLuaFile()
end

---@class BWBaseEntity : ENT # Physical BaseWars equipment with server-owned health and interactions.
---@field GetUpgradeLevel? fun(self: BWBaseEntity): integer # Current level when this device supports upgrades.
---@field Model string # Model path used for rendering and collision at spawn.
---@field BoxPhysics? boolean # Use a box matching the model bounds instead of a built-in physics mesh.
---@field InitialHealth integer # Positive starting and maximum HP for each new instance.
---@field AutoSellTime number # Seconds from creation until automatic resale. Zero keeps equipment permanently.
---@field WaterDamage integer # HP lost per second at any water depth. Zero disables water damage.
---@field IgnitionThreshold number # Fraction of maximum HP that triggers fire on a downward crossing. Zero disables it.
---@field GrabDisabled boolean # True blocks lifting with the use key without blocking OnUse.
---@field GravgunDisabled boolean # True blocks both Gravity Gun pickup and punt.
---@field PhysgunDisabled boolean # True blocks Physics Gun manipulation even for the owner.
---@field FreezeDisabled boolean # True keeps physics movable on purchase, after pickup and on manual Physics Gun freeze attempts.
---@field inWater? boolean # Server immersion sample shared with derived classes after the first Think.
---@field BWIgniter? Player # Player who started this fire or its chain, cleared on extinguishing.
---@field BWFireTick? integer # Ignition tick, used to prevent multiple generations of spread in one tick.
---@field SellAt? number # Server deadline in game seconds, absent for permanent equipment.
---@field OnDestroyed? fun(self: BWBaseEntity, info: CTakeDamageInfo) # Server only. Optionally handles the lethal hit before automatic removal.
---@field OnUse? fun(self: BWBaseEntity, ply: Player) # Server only. Handles one permitted key press. Omit for passive equipment.
---@field OnInteract? fun(self: BWBaseEntity, other: Entity) # Server only. Handles an allowed contact once when it begins. Omit to disable the trigger.
---@field GetBWInfo? fun(self: BWBaseEntity, row: BWInfoRow, info: BWEntityInfo): string?, IMaterial?, number? # Client only. Set row.value or row.color and return a label, optional icon and optional fill from 0 to 1. Nil label hides the row.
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
ENT.AutoSellTime = 0
ENT.WaterDamage = 10
ENT.IgnitionThreshold = 0.25
ENT.GrabDisabled = true
ENT.GravgunDisabled = true
ENT.PhysgunDisabled = false
ENT.FreezeDisabled = false

if CLIENT then
    --- Renders the casing or a mounted part with viewer-specific cloak opacity. Client only. Returns nothing.
    ---@param flags number # Studio flags passed by the current draw call.
    ---@param part? Entity # Optional attachment, otherwise the equipment itself.
    function ENT:DrawEquipment(flags, part)
        local model = part or self
        local owner = self:GetNWEntity("bw_CloakOwner")
        local ply = LocalPlayer()
        if not IsValid(owner) or not IsValid(ply) or owner == ply or ply:IsFactionMember(owner) then
            model:DrawModel(flags)
            return
        end
        local blend = render.GetBlend()
        render.SetBlend(blend * self:GetNWFloat("bw_Opacity", 1))
        model:DrawModel(flags)
        render.SetBlend(blend)
    end

    --- Tints only the model's current draw pass, preserving the jar's own color. Client only. Returns nothing.
    ---@param flags number # Studio rendering flags forwarded from the engine.
    function ENT:Draw(flags)
        local deadline = self:GetNWFloat("bw_SellAt", 0)
        local info = deadline > 0 and BW.Loader.Modules.entityinfo
        local pulse = info and info.AutoSalePulse and info:AutoSalePulse(deadline) or 0
        if pulse <= 0 then
            self:DrawEquipment(flags)
            return
        end

        -- Boost red so the warning remains visible on blue and green jars.
        local r, g, b = render.GetColorModulation()
        local red = BW.Config.Palette.Red
        render.SetColorModulation(Lerp(pulse, r, 2 * red.r / 255),
            Lerp(pulse, g, red.g / 255), Lerp(pulse, b, red.b / 255))
        self:DrawEquipment(flags)
        render.SetColorModulation(r, g, b)
    end
    return
end

--- Publishes the original sale deadline on spawn or shop refresh. Server only. Returns nothing.
function ENT:SetupAutoSale()
    if not self.SellAt then
        if self.AutoSellTime <= 0 then return end
        self.SellAt = self:GetCreationTime() + self.AutoSellTime
    end
    -- Replicate the deadline once so late viewers see the same remaining time.
    if self:GetNWFloat("bw_SellAt", 0) == 0 then self:SetNWFloat("bw_SellAt", self.SellAt) end
end

--- Initializes physics and durability from the derived class. Server only. Returns nothing.
function ENT:Initialize()
    self:SetModel(self.Model)
    local initialized
    if self.BoxPhysics then
        local mins, maxs = self:GetModelBounds()
        initialized = self:PhysicsInitBox(mins, maxs)
        if initialized then
            -- Eye traces on both realms need the rotated box. The model has no VPhysics mesh.
            self:SetSolid(SOLID_OBB)
            self:SetCollisionBounds(mins, maxs)
        end
    else
        initialized = self:PhysicsInit(SOLID_VPHYSICS)
    end
    if not initialized then
        BW.Log.warn("[bw_base]", self:GetClass(), "No physics mesh for", self.Model)
        self:Remove()
        return
    end

    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetMaxHealth(self.InitialHealth)
    self:SetHealth(self.InitialHealth)
    self:SetUseType(SIMPLE_USE)
    if self.OnInteract then
        self:SetTrigger(true)
        -- Solid physics bodies can come to rest just short of intersecting.
        self:UseTriggerBounds(true, 2)
    end
    self:SetupAutoSale()
    local nextCheck = CurTime() + 1
    self:NextThink(self.SellAt and math.min(self.SellAt, nextCheck) or nextCheck)
    self:PhysWake()
end

--- Starts a persistent fire on living, dry equipment. Server only.
---@param igniter? Player # Player responsible for this fire, omitted for environmental ignition.
---@return boolean started # False if wet, destroyed, already burning or the engine refused ignition.
function ENT:StartBurning(igniter)
    if self:Health() <= 0 or self:IsMarkedForDeletion() or self:IsOnFire()
        or self.inWater or self:WaterLevel() > 0 then return false end
    -- Let the engine deliver the burn damage. Use a finite lifetime longer than a map session.
    self.BWIgniter = igniter and IsValid(igniter) and igniter:IsPlayer() and igniter or nil
    self.BWFireTick = engine.TickCount()
    self:Ignite(2147483647, 0)
    if self:IsOnFire() then return true end
    self.BWIgniter, self.BWFireTick = nil, nil
    return false
end

--- Stops both the flame and its damage without changing durability. Server only.
---@return boolean stopped # False if there was no fire or the engine could not extinguish it.
function ENT:StopBurning()
    if not self:IsOnFire() then return false end
    self:Extinguish()
    if self:IsOnFire() then return false end
    self.BWIgniter, self.BWFireTick = nil, nil
    return true
end

--- Applies the final hit after faction protection and player effects. Server only.
---@param info CTakeDamageInfo # Damage event passed through the server damage hooks.
---@return integer applied # HP lost, or zero for an empty hit or an already destroyed entity.
function ENT:OnTakeDamage(info)
    local health, damage = self:Health(), info:GetDamage()
    if health <= 0 or damage <= 0 or self:IsMarkedForDeletion() then return 0 end

    local modules = BW.Loader.Modules
    local skills = modules.skillbuild
    --- Structural triggers are optional during module refresh.
    ---@cast skills BWSkillBuild, +nil
    local applied = math.min(health, skills and skills:WholeDamage(self, damage) or math.ceil(damage))
    if applied == 0 then return 0 end
    if applied == health and IsValid(self.BWIgniter) then
        -- Source reports the attached flame as the attacker. Keep its original player for the
        -- lethal event, including the destruction blast. A direct finishing shot still wins.
        local attacker, source = info:GetAttacker(), info:GetInflictor()
        local attached = IsValid(source) and source:GetClass() == "entityflame" and source:GetParent() == self
        local burn = info:IsDamageType(DMG_BURN) or info:IsDamageType(DMG_SLOWBURN)
        if attached or (burn and not (IsValid(attacker) and attacker:IsPlayer())) then
            info:SetAttacker(self.BWIgniter)
        end
    end
    self:SetHealth(health - applied)
    if skills then skills:Damaged(self, info, applied) end
    if applied == health then
        local attacker = info:GetAttacker()
        if modules.actionxp then modules.actionxp:Destroyed(self, attacker) end
        if self.OnDestroyed then self:OnDestroyed(info) end
        if IsValid(self) and modules.refunds then modules.refunds:RewardDestruction(self, attacker) end
        if IsValid(self) and not self:IsMarkedForDeletion() then self:Remove() end
    else
        -- Crossing the threshold re-arms only after repairs, so extinguishing at low HP lasts.
        local threshold = self:GetMaxHealth() * self.IgnitionThreshold
        if health > threshold and health - applied <= threshold then
            local factions = modules.factionmanager
            self:StartBurning(factions and factions:DamagePlayer(info:GetAttacker()))
        end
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

--- Settles an expiring shop item once, retrying failed payments without reopening use. Server only.
---@return boolean scheduled # True keeps the next deadline, including any pending retry.
function ENT:CheckAutoSale()
    if self:IsMarkedForDeletion() then return true end
    if CurTime() < self.SellAt then
        self:NextThink(self.SellAt)
        return true
    end
    local modules = BW.Loader.Modules
    local refunds, ownership = modules.refunds, modules.ownership
    --- A sale must wait for the journal to finish reloading.
    ---@cast refunds BWRefunds, +nil
    --- Resolve the owner at expiry to account for transfers.
    ---@cast ownership BWOwnership, +nil
    local active = modules.shop and modules.shop.State[self:GetClass()]
    local receipt = active and active[self]
    if modules.shop and not receipt then
        self:Remove()
    elseif receipt and not receipt.selling and refunds and ownership
        and refunds:AutoSell(self, receipt, (ownership:GetObjectOwner(self))) then
        if IsValid(self) and not self:IsMarkedForDeletion() then self:Remove() end
    else
        self:NextThink(CurTime() + 5)
    end
    return true
end

--- Samples immersion once per second, including when physics is asleep. Server only.
---@return boolean scheduled # True keeps the next check on the one-second schedule.
function ENT:Think()
    local now = CurTime()
    if self.SellAt and now >= self.SellAt then return self:CheckAutoSale() end
    self:NextThink(self.SellAt and math.min(self.SellAt, now + 1) or now + 1)
    self.inWater = isInWater(self)
    if self.inWater then
        self:StopBurning()
    elseif not self:IsOnFire() then
        -- The engine and other tools can extinguish a fire without calling StopBurning.
        self.BWIgniter, self.BWFireTick = nil, nil
    elseif self.BWFireTick ~= engine.TickCount() then
        local fire = BW.Loader.Modules.fire
        if fire then fire:Pulse(self) end
    end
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

--- Checks a physical lock independently of the equipment's usual range and state checks. Server only.
---@param ply Player # Player pressing use or confirming a withdrawal.
---@return boolean allowed # True without a lock, or when the current owner permits this player.
function ENT:CheckAccessLock(ply)
    if not self:GetNWBool("bw_AccessLock", false) then return true end
    local protection = BW.Loader.Modules.propprotection
    return protection ~= nil and protection:CanUseLocked(ply, self)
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
    -- An owner must be able to restore a generator even if the entire base lost power.
    if self.IsBWElectric and self:GetNWBool("bw_Offline", false) then
        if IsValid(activator) and activator:IsPlayer() and activator:Alive() and not BW.IsJailed(activator)
            and not BW.IsBuildBanned(activator) and activator:GetObserverMode() == OBS_MODE_NONE
            and self:NearestPoint(activator:EyePos()):DistToSqr(activator:EyePos()) <= BW.Config.Computer.Distance ^ 2
            and activator:Visible(self) and BW.Loader.Modules.shop:ActiveReceipt(self)
            and BW.Loader.Modules.ownership:GetObjectOwner(self) == activator then
            self:SetNWBool("bw_Offline", false)
        end
        return
    end
    if not self.OnUse or self:Health() <= 0 or self:IsMarkedForDeletion() then return end
    if not IsValid(activator) or not activator:IsPlayer() then return end
    --- Only player activators can pass the life and access checks.
    ---@cast activator Player
    if not activator:Alive() or not self:CanUse(activator) then return end
    local buildings = BW.Loader.Modules.skillbuild
    --- Both learned and temporary repairs reserve crouch-use.
    ---@cast buildings BWSkillBuild, +nil
    if buildings and activator:KeyDown(IN_DUCK) and buildings:RepairRank(activator) then return end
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
