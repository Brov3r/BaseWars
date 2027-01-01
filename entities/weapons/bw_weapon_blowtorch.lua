if SERVER then AddCSLuaFile() end

---@class BWBlowtorch : SWEP # Handheld tool for damaging or repairing props.
---@field GetTorchProp fun(self: BWBlowtorch): Entity # Current target prop.
---@field SetTorchProp fun(self: BWBlowtorch, value: Entity) # Publishes the current prop or clears the target.
---@field GetTorchPropHealth fun(self: BWBlowtorch): integer # Last observed target health.
---@field SetTorchPropHealth fun(self: BWBlowtorch, value: integer) # Publishes the current target health in hit points.
---@field GetTorchPropTime fun(self: BWBlowtorch): number # Time of the last target sample in seconds.
---@field SetTorchPropTime fun(self: BWBlowtorch, value: number) # Records the target sample time in game seconds.
local SWEP = SWEP

SWEP.Base = "weapon_base"
SWEP.PrintName = BW.Config.Text.Shop.Items.bw_weapon_blowtorch
SWEP.Instructions = string.Interpolate(BW.Config.Text.Weapons.Blowtorch, {
    currency = BW.Config.Economy.Currency, cost = BW.Config.Blowtorch.RepairCost
})
SWEP.Author = "Brov3r"
SWEP.Spawnable = true
SWEP.Category = BW.Config.Text.Weapons.Category
SWEP.DisableDuplicator = true
SWEP.IconOverride = "icon16/wrench.png"
SWEP.ViewModel = "models/weapons/c_irifle.mdl"
SWEP.WorldModel = "models/weapons/w_irifle.mdl"
SWEP.UseHands = true
SWEP.Slot = 5
SWEP.SlotPos = 2
SWEP.AutoSwitchTo = false
SWEP.DrawAmmo = false

SWEP.Primary.ClipSize = -1
SWEP.Primary.DefaultClip = -1
SWEP.Primary.Automatic = true
SWEP.Primary.Ammo = "none"

SWEP.Secondary.ClipSize = -1
SWEP.Secondary.DefaultClip = -1
SWEP.Secondary.Automatic = true
SWEP.Secondary.Ammo = "none"

local weldingLoop = "ambient/levels/outland/ol11_welding_loop.wav"

--- Keeps the last successful prop pulse on the active weapon. Shared. Returns nothing.
function SWEP:SetupDataTables()
    self:NetworkVar("Entity", 0, "TorchProp")
    self:NetworkVar("Int", 0, "TorchPropHealth")
    self:NetworkVar("Float", 0, "TorchPropTime")
end

--- Matches the stock rifle's two-handed grip. Shared. Returns nothing.
function SWEP:Initialize()
    self:SetHoldType("ar2")
end

--- Plays the rifle draw sequence when the torch is selected. Shared.
---@return boolean deployed # True lets the engine finish switching to the torch.
function SWEP:Deploy()
    self:SendWeaponAnim(ACT_VM_DRAW)
    return true
end

-- The torch has no magazine for weapon_base to reload.
function SWEP:Reload() end

local function canOperate(weapon, ply)
    return IsValid(ply) and ply:IsPlayer() and ply:Alive() and ply:GetActiveWeapon() == weapon
        and not ply:IsFrozen() and not ply:InVehicle() and ply:GetObserverMode() == OBS_MODE_NONE
        and ply:Team() ~= TEAM_SPECTATOR and not BW.IsJailed(ply) and not BW.IsBuildBanned(ply)
end

local function stopWelding(weapon)
    if not weapon.weldingSound then return end
    weapon.weldingSound:Stop()
    weapon.weldingSound = nil
end

--- Follows both buttons independently of hit detection and the damage cooldown. Shared. Returns nothing.
function SWEP:Think()
    if CLIENT and not IsFirstTimePredicted() then return end
    local ply = self:GetOwner()
    --- Only a player passing canOperate can reach input or sound handling.
    ---@cast ply Player
    if (CLIENT and ply ~= LocalPlayer()) or not canOperate(self, ply)
        or not (ply:KeyDown(IN_ATTACK) or ply:KeyDown(IN_ATTACK2)) then
        stopWelding(self)
        return
    end
    if self.weldingSound then return end

    -- The owner hears the predicted loop immediately. Only nearby listeners need a server copy.
    local listeners
    if SERVER then
        listeners = RecipientFilter()
        listeners:AddPAS(ply:GetPos())
        listeners:RemovePlayer(ply)
    end
    self.weldingSound = CreateSound(self, weldingLoop, listeners)
    self.weldingSound:SetSoundLevel(65)
    self.weldingSound:PlayEx(0.7, 100)
end

--- Stop before the weapon loses its active Think callback. Shared.
---@param nextWeapon Entity # Weapon the player is switching to.
---@return boolean allowed # True lets the engine complete the switch.
function SWEP:Holster(nextWeapon)
    stopWelding(self)
    return true
end

-- Drops, removal and Lua refresh can bypass Holster.
SWEP.OnDrop = stopWelding
SWEP.OwnerChanged = stopWelding
SWEP.OnRemove = stopWelding
SWEP.OnReloaded = stopWelding

local function repair(weapon, ply, ent, settings)
    local missing = ent:GetMaxHealth() - ent:Health()
    if missing <= 0 or settings.RepairCost <= 0 then return false end
    local rules = BW.Loader.Modules.propprotection
    if not rules or not rules:CanTouch(ply, ent, rules.Toolgun, "weld") then return false end

    local amount = math.min(settings.Repair, missing)
    local balance = ply:GetMoney()
    if not balance then return false end
    -- Decimal strings represent balances above Lua's safe integer range and cover a full pulse.
    if type(balance) == "number" then amount = math.min(amount, math.floor(balance / settings.RepairCost)) end
    if amount <= 0 then
        if (weapon.nextFundsNotice or 0) <= CurTime() then
            weapon.nextFundsNotice = CurTime() + 3
            ply:Notify(BW.NotifyType.Error, BW.TextFor(ply).Commands.InsufficientFunds)
        end
        return false
    end
    local paid, err = ply:RemoveMoney(amount * settings.RepairCost, "Blowtorch repair")
    if not paid then
        BW.Log.warn("[Blowtorch]", "Repair debit rejected for", ply, err)
        return false
    end
    ent:SetHealth(ent:Health() + amount)
    return true
end

local function cut(weapon, ply, ent, trace, damage)
    local health = ent:Health()
    local info = DamageInfo()
    info:SetAttacker(ply)
    info:SetInflictor(weapon)
    info:SetWeapon(weapon)
    info:SetDamageType(DMG_SLASH)
    info:SetDamagePosition(trace.HitPos)
    info:SetDamage(damage)
    -- Native props, scripted props and equipment all pass through the faction damage veto.
    ent:TakeDamageInfo(info)
    return not IsValid(ent) or ent:IsMarkedForDeletion() or ent:Health() < health
end

local function pulse(weapon, repairing)
    local settings = BW.Config.Blowtorch
    local now, previous = CurTime(), weapon:GetNextPrimaryFire()
    -- Carry only tick rounding across held pulses. Idle time must never grant catch-up hits.
    local late = now - previous
    if late < 0 or late >= math.min(engine.TickInterval(), settings.Interval) then previous = now end
    local ready = previous + settings.Interval
    weapon:SetNextPrimaryFire(ready)
    weapon:SetNextSecondaryFire(ready)

    local ply = weapon:GetOwner()
    if not canOperate(weapon, ply) then return end
    weapon:SendWeaponAnim(ACT_VM_PRIMARYATTACK)
    if CLIENT then return end

    local trace = ply:GetEyeTraceNoCursor()
    if not trace.Hit or trace.StartSolid or ply:GetShootPos():DistToSqr(trace.HitPos) > settings.Range ^ 2 then return end
    local ent = trace.Entity
    if not IsValid(ent) or ent:IsMarkedForDeletion() or ent:CreatedByMap() or ent.BWJailPanel
        or ent:Health() <= 0 or ent:GetMaxHealth() <= 0 then return end

    local modules = BW.Loader.Modules
    local props = modules.prophealth
    if not ent.IsBWBase and (ent:GetClass() ~= "prop_physics" or not props
        or not (ent:IsScripted() or props.State[ent])) then return end
    if not modules.ownership or not modules.factionmanager then return end
    local _, ownerKey = modules.ownership:GetObjectOwner(ent)
    if not ownerKey then return end

    if repairing then
        if not repair(weapon, ply, ent, settings) then return end
    elseif not cut(weapon, ply, ent, trace, settings.Damage) then
        return
    end

    -- Resting props can reach the client several hits late. Report actual HP even between sparks.
    -- Weapons that predate a Lua refresh may still have the old data table.
    if weapon.SetTorchProp and IsValid(ent) and not ent.IsBWBase and not ent:IsMarkedForDeletion() then
        weapon:SetTorchProp(ent)
        weapon:SetTorchPropHealth(ent:Health())
        weapon:SetTorchPropTime(now)
    end

    -- Let the short spark finish between pulses, but acknowledge a new target or mode immediately.
    if weapon.sparkTarget == ent and weapon.sparkRepair == repairing and now < weapon.nextSpark then return end
    weapon.sparkTarget, weapon.sparkRepair, weapon.nextSpark = ent, repairing, now + 0.18
    local sparks = EffectData()
    sparks:SetOrigin(trace.HitPos)
    sparks:SetNormal(trace.HitNormal)
    sparks:SetMagnitude(2)
    sparks:SetScale(1)
    sparks:SetRadius(2)
    util.Effect("MetalSparks", sparks, true, true)

    local tracer = EffectData()
    tracer:SetOrigin(trace.HitPos)
    tracer:SetStart(ply:GetShootPos())
    tracer:SetEntity(weapon)
    tracer:SetAttachment(1)
    util.Effect("ToolTracer", tracer, true, true)
end

--- Cuts the first reachable structure under the crosshair. Shared. Returns nothing.
function SWEP:PrimaryAttack()
    pulse(self, false)
end

--- Pays for a single repair pulse on authorized property. Shared. Returns nothing.
function SWEP:SecondaryAttack()
    pulse(self, true)
end
