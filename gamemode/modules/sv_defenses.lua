---@class BWDefenses : BWModule # Resolves defensive targeting, incoming damage and temporary equipment visibility.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Base Defenses"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "shop", "ownership", "propprotection", "raids", "factionmanager" }

local cloaked = {}
-- Other visitors cannot shield one another from an area effect.
local emitter
local sight = { mask = MASK_SOLID, output = {}, filter = function(ent)
    return ent ~= emitter and not ent:IsPlayer()
end }

--- Checks current friendship and raid sides before each hostile pulse. Server only.
---@param owner Player # Current equipment owner or grenade thrower.
---@param ply Player # Candidate visitor.
---@return boolean hostile # False for allies, noncombatants and unrelated raid participants.
function MODULE:Hostile(owner, ply)
    if not IsValid(owner) or not IsValid(ply) or owner == ply or not ply:IsPlayer() or not ply:Alive()
        or ply:Team() == TEAM_SPECTATOR or ply:GetObserverMode() ~= OBS_MODE_NONE or owner:IsFactionMember(ply)
        or BW.IsHidden(ply) or BW.IsJailed(ply) or ply:GetNoDraw() or ply:GetNWBool("BW_IsInvis")
        or ply:HasGodMode() then return false end
    local modules = BW.Loader.Modules
    local rules, raids = modules.propprotection, modules.raids
    local key, visitor = modules.ownership:GetKey(owner), modules.ownership:GetKey(ply)
    if not key or not visitor then return false end
    local grants = rules.Grants[key]
    if BW.Config.PropProtection.Enabled and not grants or grants and bit.band(grants[visitor] or 0, rules.Friend) ~= 0 then
        return false
    end
    if raids:Active(key) or raids:Active(visitor) then return raids:Opponents(owner, visitor) end
    return true
end

--- Combines spherical reach with an unobstructed line to the victim. Server only.
---@param source Entity # Emitter excluded from the trace.
---@param ply Player # Living candidate.
---@param radius number # Effective range in Source units.
---@return number? distance # Distance in units, nil outside the radius or behind cover.
function MODULE:Reach(source, ply, radius)
    local origin, point = source:WorldSpaceCenter(), ply:WorldSpaceCenter()
    local distance = origin:DistToSqr(point)
    if distance > radius * radius then return end
    sight.start, sight.endpos, emitter = origin, point, source.gasEmitter or source
    local hit = util.TraceLine(sight) or sight.output
    emitter = nil
    if not hit.StartSolid and not hit.AllSolid and (not hit.Hit or hit.Entity == ply) then return math.sqrt(distance) end
end

--- Releases a stationary cloud shared by traps and thrown grenades. Server only.
---@param owner Player # Player responsible for this cloud.
---@param source Entity # Live trap or projectile at the release point.
---@return boolean released # False if the owner or location is invalid or spawning failed.
function MODULE:ReleaseGas(owner, source)
    if not IsValid(owner) or not IsValid(source) then return false end
    local pos = source:WorldSpaceCenter()
    if not util.IsInWorld(pos) then return false end
    local cloud = ents.Create("bw_gas_cloud")
    if not IsValid(cloud) then return false end
    cloud:SetPos(pos)
    cloud:SetCreator(owner)
    if source:GetClass() == "bw_gas_trap" then cloud.gasEmitter = source end
    cloud:Spawn()
    return IsValid(cloud) and not cloud:IsMarkedForDeletion()
end

--- Routes one confirmed hit through the usual damage and resistance system. Server only. Returns nothing.
---@param owner Player # Attacker credited with this effect.
---@param source Entity # Device or cloud delivering damage.
---@param ply Player # Player checked by the device or exposed to an active gas cloud.
---@param amount number # Base HP to apply before modifiers.
---@param kind integer # Source damage type for the effect.
function MODULE:Damage(owner, source, ply, amount, kind)
    if amount <= 0 or not IsValid(source) or not IsValid(owner) then return end
    local info = DamageInfo()
    info:SetAttacker(owner)
    info:SetInflictor(source)
    info:SetDamageType(kind)
    info:SetDamagePosition(ply:WorldSpaceCenter())
    info:SetDamage(amount)
    ply:TakeDamageInfo(info)
end

--- Applies at most one dome after ordinary resistance and raid checks. Server only.
---@param target Entity # Player, prop or piece of equipment receiving the hit.
---@param info CTakeDamageInfo # Hit with its original attacker and inflictor.
---@param damage number # Remaining HP before the shield.
---@return number remaining # Unabsorbed HP, unchanged for internal hits and environmental hazards.
function MODULE:Absorb(target, info, damage)
    local modules = BW.Loader.Modules
    local shields = modules.shop.State.bw_shield_generator
    if not shields or not next(shields) or damage <= 0 then return damage end
    local person = target:IsPlayer()
    if not person and not (target.IsBWElectric or target.IsBWStorage or modules.propprotection:IsProp(target)) then return damage end
    local attacker, source = info:GetAttacker(), info:GetInflictor()
    if not IsValid(attacker) or not attacker:IsPlayer() or attacker == target
        or not modules.factionmanager:CanDamage(attacker, target) then return damage end
    if not IsValid(source) or source:IsWorld() or source:IsWeapon() then source = attacker end
    local origin, point = source:WorldSpaceCenter(), target:WorldSpaceCenter()
    local recipient = person and target or modules.ownership:GetObjectOwner(target)
    if not IsValid(recipient) then return damage end
    for shield in pairs(shields) do
        if IsValid(shield) and shield:IsPowered() and not shield:IsPlayerHolding() then
            local center, limit = shield:WorldSpaceCenter(), shield:GetMachineRange() ^ 2
            if center:DistToSqr(point) <= limit and center:DistToSqr(origin) > limit then
                local owner = shield:MachineOwner()
                if owner and (owner == recipient or person and owner:IsFactionMember(recipient)) then
                    return shield:Intercept(damage, person)
                end
            end
        end
    end
    return damage
end

local function refreshCloaks()
    local modules, now = BW.Loader.Modules, {}
    local devices = modules.shop.State.bw_cloaking_device
    if devices then
        for source in pairs(devices) do
            local owner = IsValid(source) and source:IsPowered() and source:MachineOwner()
            if owner then
                local center, radius = source:GetPos(), source:GetMachineRange()
                for _, ent in ipairs(ents.FindInSphere(center, radius)) do
                    if IsValid(ent) and (ent.IsBWElectric or ent.IsBWStorage)
                        and center:DistToSqr(ent:GetPos()) <= radius * radius
                        and modules.ownership:GetObjectOwner(ent) == owner then
                        now[ent] = owner
                        if cloaked[ent] ~= owner then
                            ent:SetNWEntity("bw_CloakOwner", owner)
                            ent:SetNWFloat("bw_Opacity", source.Machine.Opacity)
                        end
                    end
                end
            end
        end
    end
    for ent in pairs(cloaked) do
        if not now[ent] and IsValid(ent) then ent:SetNWEntity("bw_CloakOwner", NULL) end
    end
    cloaked = now
end

--- Samples active cloaks without scanning unrelated world entities. Server only. Returns nothing.
function MODULE:Init()
    self:Timer("Cloaks", 1, 0, refreshCloaks)
end

--- Restores visibility when the feature unloads. Server only. Returns nothing.
function MODULE:Shutdown()
    for ent in pairs(cloaked) do
        if IsValid(ent) then ent:SetNWEntity("bw_CloakOwner", NULL) end
    end
    cloaked = {}
end
