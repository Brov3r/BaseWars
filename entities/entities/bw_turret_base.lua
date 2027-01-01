if SERVER then AddCSLuaFile() end

---@class BWTurretLevel # Firing characteristics for one paid equipment level.
---@field Range number # Maximum distance from the mount to a player's center in Source units.
---@field Damage number # Base bullet damage before player effects and armor.
---@field LockTime number # Seconds of visibility required before the first shot.
---@field Interval number # Seconds between shots, excluding the pause after a pistol burst.
---@field Cost integer # Joules spent per shot, at least one.

---@class BWTurretSettings # Shared shop and combat ratings for a turret.
---@field Kind string # Weapon profile used for targeting, firing and client model placement.
---@field Model string # Mounted weapon or Tesla coil model, also used for the shop preview.
---@field Capacity integer # Maximum stored charge in joules.
---@field Levels BWTurretLevel[] # Firing settings indexed by the installed equipment level.

---@class BWTurret : BWElectric # Powered defense with a server-selected target and mounted weapon.
---@field Turret BWTurretSettings # Ratings supplied by the registered shop class.
---@field GetTurretTarget fun(self: BWTurret): Entity # Tracked player or NULL while idle.
---@field SetTurretTarget fun(self: BWTurret, target: Entity) # Server setter for the target visible to nearby clients.
---@field lockOwner? Player # Owner at acquisition. A transfer requires a new lock.
---@field teslaTarget? Player # Server-only lock so coils do not reveal a player behind walls.
---@field nextShotAt? number # Server time in seconds of the next shot while tracking.
---@field cooldownUntil? number # Earliest next shot even after a target change or rapid power switch.
---@field shotsOnTarget? integer # Shots since the current lock, used for bursts and beam damage.
---@field nextPowerAt? number # Next one-second update of the electrical base.
---@field barrel? number # Signed lateral offset of the next barrel in Source units.
---@field rifle? CSEnt # One client model reused for paired weapons.
---@field mount? CSEnt # Fixed client mount joining the rifles to the engine.
---@field aim? Angle # Smoothed client orientation of the rifles.
---@field lastDraw? number # Last client game time in seconds used to update aim.
---@field retryAt? number # Earliest client time to retry a failed model allocation.
---@field laserBounds? boolean # True while the client render bounds include the tracked player.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_electric"
ENT.PrintName = BW.Config.Text.Shop.Items.bw_turret_basic
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.RenderGroup = RENDERGROUP_BOTH
ENT.IsBWTurret = true

---@type BWElectric # Call the electrical implementation even when the shop registers another subclass.
local base = baseclass.Get(ENT.Base)
local pivot = Vector(0, -2.5, 23)
local spacing = 6.5
local ARMED, FIRING, STANDBY, LOCKING = 0, 1, 2, 3

-- Idle world models point along either local X axis. Place the visible muzzle on the server trace.
local function gun(length, x, y, z, sound, single)
    return {
        length = length, side = single and 0 or spacing, sound = sound,
        offset = Vector(length - math.abs(x), x < 0 and y or -y, -z),
        rotation = Angle(0, x < 0 and 180 or 0, 0)
    }
end

local mounts = {
    basic = gun(29, -12.63, -0.24, 4.31, "weapons/ar2/fire1.wav"),
    smg = gun(14, 7.77, 1.52, 2.17, "weapons/smg1/smg1_fire1.wav"),
    burst = gun(9, -5.76, 0.19, 0.60, "weapons/pistol/pistol_fire2.wav"),
    shotgun = gun(22, -15.05, 0.09, 0.96, "weapons/shotgun/shotgun_fire6.wav"),
    magnum = gun(15, 13.82, 0.23, 3.1, "weapons/357/357_fire2.wav"),
    plasma = gun(29, 28.64, 0.38, 2.55, "weapons/physcannon/superphys_launch1.wav", true),
    crossbow = gun(29, 27.91, 2.09, 3.68, "weapons/crossbow/fire1.wav", true),
    beam = gun(15, 12.08, 0, 0, "ambient/energy/zap5.wav", true),
    tesla = { offset = Vector(0, 0, 6), rotation = Angle(), side = spacing, scale = 0.52, sound = "ambient/energy/zap1.wav" }
}

--- Replicate target changes so clients can track motion without per-frame aim messages. Shared. Returns nothing.
function ENT:SetupDataTables()
    base.SetupDataTables(self)
    self:NetworkVar("Entity", 0, "TurretTarget")
end

--- Use the last affordable round even when the remaining charge is below one second of grid draw. Shared.
---@return integer joules # Energy needed for one shot at the installed level.
function ENT:GetActionCost()
    return self.Turret.Levels[self:GetUpgradeLevel()].Cost
end

local sight = { mask = MASK_SHOT, output = {} }

local function trace(ent, start, finish)
    sight.start, sight.endpos, sight.filter = start, finish, ent
    return util.TraceLine(sight) or sight.output
end

if CLIENT then
    local mins, maxs = Vector(-34, -36, -18), Vector(34, 34, 56)
    local low, high, padding = Vector(), Vector(), Vector(40, 40, 60)
    local laser = Material("effects/laser1")
    local glow = Material("sprites/light_glow02_add")
    local playIcon = Material("icon16/control_play.png", "smooth")
    local pauseIcon = Material("icon16/control_pause.png", "smooth")
    local mountScale = 0.55

    local function targetPoint(ent)
        if not ent.Turret or ent.Turret.Kind == "tesla" then return end
        local target = ent:GetTurretTarget()
        if IsValid(target) and not target:IsDormant() and ent:GetNWInt("bw_TurretMode", ARMED) ~= STANDBY then
            return target:WorldSpaceCenter()
        end
    end

    local function indicatorColor(ent)
        local palette = BW.Config.Palette
        local mode = ent:GetNWInt("bw_TurretMode", ARMED)
        if mode == STANDBY or not ent.Turret or ent:GetStoredEnergy() < ent:GetActionCost() or not ent:IsPowered() then
            return palette.Gray950
        end
        if mode == FIRING then return palette.Red end
        if mode == LOCKING then return palette.Yellow end
        return palette.Green
    end

    local function part(path, scale)
        local model = ClientsideModel(path, RENDERGROUP_OPAQUE)
        if not model or not IsValid(model) then
            BW.Log.warn("[Turret] Cannot create model", path)
            return
        end
        model:SetNoDraw(true)
        if scale then model:SetModelScale(scale, 0) end
        return model
    end

    local function drawPart(ent, model, position, angles, flags)
        model:SetPos(position)
        model:SetAngles(angles)
        model:SetupBones()
        ent:DrawEquipment(flags, model)
    end

    --- Include the upper assembly even when the engine is just outside the view. Client only. Returns nothing.
    function ENT:Initialize()
        self:SetRenderBounds(mins, maxs)
    end

    --- Show the owner's targeting switch separately from grid status and charge. Client only.
    ---@param row BWInfoRow # Per-turret row that holds the switch label color.
    ---@return string text # Whether the owner has enabled targeting, even if the battery is empty.
    ---@return IMaterial icon # Play or pause icon for the current switch position.
    function ENT:GetBWInfo(row)
        if self:GetNWBool("bw_Jammed", false) then
            row.color = BW.Config.Colors.Warning
            return BW.Config.Text.Machines.Jammed, pauseIcon
        end
        local enabled = self:GetNWInt("bw_TurretMode", ARMED) ~= STANDBY
        local text = BW.Config.Text.EntityInfo
        row.color = enabled and BW.Config.Colors.Success or BW.Config.Colors.Warning
        return enabled and text.TurretEnabled or text.TurretDisabled, enabled and playIcon or pauseIcon
    end

    --- Keep the beam visible when the tracked player is on screen but the base is outside the view. Client only.
    ---@return boolean scheduled # True keeps bounds updates at ten per second.
    function ENT:Think()
        local point = targetPoint(self)
        if point then
            local p = self:WorldToLocal(point)
            low:SetUnpacked(math.min(0, p.x), math.min(0, p.y), math.min(0, p.z))
            high:SetUnpacked(math.max(0, p.x), math.max(0, p.y), math.max(0, p.z))
            self:SetRenderBounds(low, high, padding)
            self.laserBounds = true
        elseif self.laserBounds then
            self:SetRenderBounds(mins, maxs)
            self.laserBounds = nil
        end
        self:SetNextClientThink(CurTime() + 0.1)
        return true
    end

    --- Swivel toward the synchronized target without adding physics or networking extra entities. Client only. Returns nothing.
    ---@param flags number # Studio flags passed to the base and each attached part.
    function ENT:Draw(flags)
        base.Draw(self, flags)
        local now = CurTime()
        if not self.Turret or self.retryAt and now < self.retryAt then return end
        local weapon = mounts[self.Turret.Kind or "basic"]
        if not IsValid(self.rifle) then
            self.rifle = part(self.Turret.Model or "models/weapons/w_irifle.mdl", weapon.scale)
        end
        if not IsValid(self.mount) then self.mount = part("models/props_combine/combine_mine01.mdl", mountScale) end
        if not IsValid(self.rifle) or not IsValid(self.mount) then
            self.retryAt = now + 2
            return
        end

        local origin, point = self:LocalToWorld(pivot), targetPoint(self)
        local baseAngles = self:GetAngles()
        local facing = point and (point - origin):Angle() or baseAngles
        local elapsed = now - (self.lastDraw or now)
        local aim = self.Turret.Kind == "tesla" and baseAngles
            or LerpAngle(1 - math.exp(-24 * elapsed), self.aim or facing, facing)
        self.aim, self.lastDraw = aim, now
        drawPart(self, self.mount, origin - self:GetUp() * 10, baseAngles, flags)

        local center, angles = LocalToWorld(weapon.offset, weapon.rotation, origin, aim)
        if weapon.side == 0 then
            drawPart(self, self.rifle, center, angles, flags)
            return
        end
        local offset = aim:Right() * weapon.side
        drawPart(self, self.rifle, center + offset, angles, flags)
        drawPart(self, self.rifle, center - offset, angles, flags)
    end

    --- Light the mount and sweep the laser with the barrels, clipping it to cover. Client only. Returns nothing.
    function ENT:DrawTranslucent()
        if not self.aim or not IsValid(self.mount) then return end
        -- Every mine skin has a green disc at local Z 9.71. Recess the lens so only its cap covers the disc.
        local up = self:GetUp()
        local lens = self.mount:GetPos() + up * (7.5 * mountScale)
        local color = indicatorColor(self)
        render.SetColorMaterial()
        render.DrawSphere(lens, 5.1 * mountScale, 16, 10, color)
        if color ~= BW.Config.Palette.Gray950 then
            render.SetMaterial(glow)
            render.DrawSprite(lens + up * (5.1 * mountScale), 7, 7, color)
        end

        local point = targetPoint(self)
        if not point then return end
        local origin = self:LocalToWorld(pivot)
        local direction = self.aim:Forward()
        local hit = trace(self, origin, origin + direction * origin:Distance(point))
        if hit.StartSolid or hit.AllSolid then return end

        local focused = self.Turret.Kind == "beam" and self:GetNWInt("bw_TurretMode", ARMED) == FIRING
        local tint = focused and BW.Config.Palette.Cyan or BW.Config.Palette.Red
        if focused then origin = origin + direction * math.min(mounts.beam.length, origin:Distance(hit.HitPos)) end
        render.SetMaterial(laser)
        render.DrawBeam(origin, hit.HitPos, focused and 5 or 1.5, 0, 1, tint)
        render.SetMaterial(glow)
        render.DrawSprite(origin, 5, 5, tint)
        render.DrawSprite(hit.HitPos - direction, 6, 6, tint)
    end

    --- Release both manual models when the engine entity leaves the client. Client only. Returns nothing.
    function ENT:OnRemove()
        if IsValid(self.rifle) then self.rifle:Remove() end
        if IsValid(self.mount) then self.mount:Remove() end
        self.rifle, self.mount = nil, nil
    end
    return
end

-- Check the whole barrel as well as the shot. A muzzle poking through a wall cannot fire.
local function shotPath(ent, origin, muzzle, target, point)
    local barrel = trace(ent, origin, muzzle)
    if barrel.StartSolid or barrel.AllSolid then return end
    if barrel.Entity == target then return origin, barrel.HitPos end
    if barrel.Hit then return end
    local hit = trace(ent, muzzle, point)
    if not hit.StartSolid and not hit.AllSolid and hit.Entity == target then return muzzle, hit.HitPos end
end

-- Every victim, including secondary hits, must pass the same ownership and player checks.
local function hostile(owner, grants, ply, origin, limit)
    if not IsValid(ply) or ply == owner or not ply:IsPlayer() then return end
    local point = ply:WorldSpaceCenter()
    local distance = point:DistToSqr(origin)
    if distance > limit or not ply:Alive() or ply:Team() == TEAM_SPECTATOR
        or ply:GetObserverMode() ~= OBS_MODE_NONE or owner:IsFactionMember(ply) then return end

    local modules = BW.Loader.Modules
    local ownership, rules = modules.ownership, modules.propprotection
    --- Resolve the current account before reading a private grant.
    ---@cast ownership BWOwnership
    --- Only the owner's outgoing friend bit exempts a player.
    ---@cast rules BWPropProtection
    local key = ownership:GetKey(ply)
    if not key or grants and bit.band(grants[key] or 0, rules.Friend) ~= 0 then return end
    -- Spawn protection handles the damage event after the turret has spent its charge.
    if BW.IsHidden(ply) or BW.IsJailed(ply) or ply:GetNoDraw() or ply:GetNWBool("BW_IsInvis")
        or ply:HasGodMode() then return end
    return distance, point
end

local function visible(ent, origin, ply, point)
    local line = trace(ent, origin, point)
    return not line.StartSolid and not line.AllSolid and line.Entity == ply
end

local function aimAt(ent, ply, origin, point)
    if ent.Turret.Kind == "tesla" then return origin, point, ent.barrel or spacing end
    if not visible(ent, origin, ply, point) then return end
    local aim = (point - origin):Angle()
    local weapon = mounts[ent.Turret.Kind or "basic"]
    local tip = origin + aim:Forward() * weapon.length
    local side = ent.barrel or weapon.side
    local offset = aim:Right() * side
    local muzzle, hit = shotPath(ent, origin, tip + offset, ply, point)
    if not muzzle and side ~= 0 then
        muzzle, hit = shotPath(ent, origin, tip - offset, ply, point)
        side = -side
    end
    if muzzle then return muzzle, hit, side end
end

local function track(ent, step, current)
    local modules = BW.Loader.Modules
    local ownership, rules = modules.ownership, modules.propprotection
    --- Ownership can be unavailable during a module reload.
    ---@cast ownership BWOwnership, +nil
    --- Hold fire until the server can verify friendships.
    ---@cast rules BWPropProtection, +nil
    if not ownership or not rules or not modules.factions or ent:IsPlayerHolding() then return end
    local owner, key = ownership:GetObjectOwner(ent)
    if not owner or not IsValid(owner) or not key or BW.IsJailed(owner) then return end
    -- Never interpret a pending permission snapshot as an empty friend list.
    local grants = rules.Grants[key]
    if BW.Config.PropProtection.Enabled and not grants then return end
    local origin = ent:LocalToWorld(pivot)
    local limit = step.Range * step.Range
    local mounted = ent.Turret.Kind == "tesla"
    local target, muzzle, hit, side
    -- Slot zero tests the lock first without modifying the shared player array.
    local _, players = player.Iterator()
    for i = 0, #players do
        local ply = i == 0 and current or players[i]
        if i == 0 or ply ~= current then
            local distance, point = hostile(owner, grants, ply, origin, limit)
            if distance then
                -- Idle turrets need no mount trace. A blocked mount excludes every candidate.
                if not mounted then
                    local mount = trace(ent, ent:WorldSpaceCenter(), origin)
                    if mount.Hit or mount.StartSolid or mount.AllSolid then return end
                    mounted = true
                end
                local start, finish, barrel = aimAt(ent, ply, origin, point)
                if start then
                    if i == 0 then return owner, ply, start, finish, barrel, grants end
                    limit, target, muzzle, hit, side = distance, ply, start, finish, barrel
                end
            end
        end
    end
    if target then return owner, target, muzzle, hit, side, grants end
end

-- Apply only the verified hit and keep the normal damage hooks, including spawn protection.
local function damage(ent, owner, target, hit, amount, damageType)
    local info = DamageInfo()
    info:SetAttacker(owner)
    info:SetInflictor(ent)
    info:SetDamageType(damageType)
    info:SetDamage(amount)
    info:SetDamagePosition(hit)
    target:TakeDamageInfo(info)
end

local function shock(ent, owner, target, origin, side, amount)
    local hit = target:WorldSpaceCenter()
    local effect = EffectData()
    effect:SetStart(origin + ent:GetUp() * 19 + ent:GetRight() * side)
    effect:SetOrigin(hit)
    util.Effect("bw_turret_arc", effect, true, true)
    damage(ent, owner, target, hit, amount, DMG_SHOCK)
end

local function discharge(ent, step, owner, grants, target, origin, side)
    -- Keep the primary lock and the two nearest other enemies without sorting the player list.
    local second, third
    local near, far = step.Range * step.Range, step.Range * step.Range
    for _, ply in player.Iterator() do
        if ply ~= target then
            local distance = hostile(owner, grants, ply, origin, far)
            if distance and distance <= near then
                third, far, second, near = second, near, ply, distance
            elseif distance then
                third, far = ply, distance
            end
        end
    end
    shock(ent, owner, target, origin, side, step.Damage)
    if not second or not IsValid(ent) or ent:IsMarkedForDeletion() or not IsValid(owner) then return end
    if hostile(owner, grants, second, origin, near) then shock(ent, owner, second, origin, -side, step.Damage) end
    if not third or not IsValid(ent) or ent:IsMarkedForDeletion() or not IsValid(owner) then return end
    if hostile(owner, grants, third, origin, far) then shock(ent, owner, third, origin, side, step.Damage) end
end

local function splash(ent, step, owner, grants, target, hit)
    local origin = ent:LocalToWorld(pivot)
    for _, ply in player.Iterator() do
        if ply ~= target then
            local _, point = hostile(owner, grants, ply, hit, 100 * 100)
            -- A corner between the impact and a visible bystander also blocks the splash.
            if point and point:DistToSqr(origin) <= step.Range * step.Range
                and visible(ent, origin, ply, point) and visible(target, hit, ply, point) then
                damage(ent, owner, ply, point, step.Damage / 2, DMG_ENERGYBEAM)
                if not IsValid(ent) or ent:IsMarkedForDeletion() or not IsValid(owner) then return end
            end
        end
    end
end

local function fire(ent, step, owner, target, muzzle, hit, side, grants)
    local kind = ent.Turret.Kind or "basic"
    ent.barrel = -side
    ent:SetStoredEnergy(ent:GetStoredEnergy() - step.Cost)
    ent:EmitSound(mounts[kind].sound, 80, 100, 0.75)
    if kind == "tesla" then return discharge(ent, step, owner, grants, target, muzzle, side) end
    if kind == "beam" then
        local amount = step.Damage + math.min(step.Damage, ent.shotsOnTarget - 1)
        return damage(ent, owner, target, hit, amount, DMG_ENERGYBEAM)
    end

    local effect = EffectData()
    effect:SetOrigin(muzzle)
    effect:SetAngles((hit - muzzle):Angle())
    effect:SetFlags(0)
    if kind ~= "crossbow" and kind ~= "plasma" then util.Effect("MuzzleFlash", effect, true, true) end
    effect:SetStart(muzzle)
    effect:SetOrigin(hit)
    effect:SetScale(5000)
    util.Effect(kind == "crossbow" and "GaussTracer" or "AR2Tracer", effect, true, true)

    local amount, damageType = step.Damage, DMG_BULLET
    if kind == "shotgun" then
        local fraction = ent:LocalToWorld(pivot):Distance(target:WorldSpaceCenter()) / step.Range
        amount = math.floor(amount * (1 - math.max(0, fraction - 0.5)) + 0.5)
        damageType = DMG_BUCKSHOT
    elseif kind == "plasma" then
        effect:SetNormal((muzzle - hit):GetNormalized())
        effect:SetRadius(100)
        util.Effect("AR2Explosion", effect, true, true)
        damageType = DMG_ENERGYBEAM
    end
    damage(ent, owner, target, hit, amount, damageType)
    if kind == "plasma" and IsValid(ent) and not ent:IsMarkedForDeletion() and IsValid(owner) and IsValid(target) then
        splash(ent, step, owner, grants, target, hit)
    end
end

local function clearTarget(ent, mode)
    if IsValid(ent:GetTurretTarget()) then ent:SetTurretTarget(NULL) end
    ent.lockOwner, ent.nextShotAt, ent.teslaTarget, ent.shotsOnTarget = nil, nil, nil, nil
    if ent:GetNWInt("bw_TurretMode", ARMED) ~= mode then ent:SetNWInt("bw_TurretMode", mode) end
end

--- Turrets remain owner-only until a lock enables the owner's sharing preferences. Server only.
---@param ply Player # Player trying to switch the turret on or off.
---@return boolean allowed # True for the owner or an authorized user within reach of a locked turret.
function ENT:CanUse(ply)
    if not self:GetNWBool("bw_AccessLock", false) then return base.CanUse(self, ply) end
    if not self:CheckAccessLock(ply) or BW.IsBuildBanned(ply) or ply:IsFrozen() or ply:InVehicle()
        or ply:Team() == TEAM_SPECTATOR or ply:GetObserverMode() ~= OBS_MODE_NONE
        or self:Health() <= 0 or self:IsMarkedForDeletion() then return false end
    local eye = ply:EyePos()
    return self:NearestPoint(eye):DistToSqr(eye) <= BW.Config.Shop.Distance ^ 2 and ply:Visible(self)
end

--- Toggle tracking without interrupting the electrical base's charging cycle. Server only. Returns nothing.
---@param ply Player # Living player authorized by the turret's use check.
function ENT:OnUse(ply)
    local resume = self:GetNWInt("bw_TurretMode", ARMED) == STANDBY
    clearTarget(self, resume and ARMED or STANDBY)
    if resume then self:NextThink(CurTime()) end
end

local function jammed(ent, now)
    local shop = BW.Loader.Modules.shop
    local devices = shop and shop.State.bw_turret_jammer
    if not devices then return false end
    for device in pairs(devices) do
        if IsValid(device) and device:CanJam(ent, now) then
            return not shop:CoveringMachine(ent, "bw_anti_jammer")
        end
    end
    return false
end

--- Schedule targeting independently of grid transfers and the one-second water and fire checks. Server only.
---@return boolean scheduled # True keeps the next server check on the selected deadline.
function ENT:Think()
    local now = CurTime()
    local powerAt = self.nextPowerAt or now
    if now >= powerAt then
        base.Think(self)
        if not IsValid(self) or self:IsMarkedForDeletion() then return true end
        powerAt = now + 1
        self.nextPowerAt = powerAt
    end

    local mode = self:GetNWInt("bw_TurretMode", ARMED)
    local blocked = mode ~= STANDBY and jammed(self, now)
    if self:GetNWBool("bw_Jammed", false) ~= blocked then self:SetNWBool("bw_Jammed", blocked) end
    if mode == STANDBY or blocked then
        if blocked then clearTarget(self, ARMED) end
        self:NextThink(powerAt)
        return true
    end

    local step = self.Turret and self.Turret.Levels[self:GetUpgradeLevel()]
    local current = self.teslaTarget or self:GetTurretTarget()
    local owner, target, muzzle, hit, side, grants
    local ready = step and self:Health() > 0 and self:GetStoredEnergy() >= step.Cost and self:IsPowered()
    if ready then
        owner, target, muzzle, hit, side, grants = track(self, step, current)
    end
    if not target then
        clearTarget(self, ARMED)
        self:NextThink(ready and math.min(powerAt, now + 0.2) or powerAt)
        return true
    end

    local shotAt = self.nextShotAt
    if target ~= current or owner ~= self.lockOwner or not shotAt then
        if self.Turret.Kind == "tesla" then self.teslaTarget = target else self:SetTurretTarget(target) end
        if mode ~= LOCKING then self:SetNWInt("bw_TurretMode", LOCKING) end
        self.lockOwner, self.shotsOnTarget = owner, 0
        shotAt = math.max(now + step.LockTime, self.cooldownUntil or 0)
    elseif now >= shotAt then
        self.shotsOnTarget = (self.shotsOnTarget or 0) + 1
        local pause = self.Turret.Kind == "burst" and self.shotsOnTarget % 3 == 0
        -- Carry sub-tick rounding forward without firing a burst after server lag.
        shotAt = math.max(shotAt, now - engine.TickInterval()) + (pause and 0.5 or step.Interval)
        self.cooldownUntil = shotAt
        if mode ~= FIRING then self:SetNWInt("bw_TurretMode", FIRING) end
        fire(self, step, owner, target, muzzle, hit, side, grants)
        if not IsValid(self) or self:IsMarkedForDeletion() then return true end
    end
    self.nextShotAt = shotAt
    self:NextThink(math.min(powerAt, shotAt, now + 0.1))
    return true
end
