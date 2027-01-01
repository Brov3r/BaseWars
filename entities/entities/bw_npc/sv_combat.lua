--- Combat methods for BaseWars NextBots.
---@type BWNPC
local ENT = ENT

-- A spread miss must never bypass player protection or authorize a raid on nearby property.
local blocked = { damage = false }
local function hit(attacker, trace)
    if not IsValid(attacker) or not attacker.IsBWNPC or not attacker:CanTarget(trace.Entity) then return blocked end
end

local handName = "ValveBiped.Bip01_R_Hand"

local function attachWeapon(bot, gun)
    gun:SetMoveType(MOVETYPE_NONE)
    gun:AddEffects(EF_PARENT_ANIMATES)
    local hand = bot:LookupBone(handName)
    local grip = gun:LookupBone(handName)
    local canFollow = hand and bot:GetBoneParent(hand) >= 0 and bot:BoneHasFlag(hand, BONE_USED_BY_VERTEX_LOD0)
    local matrix = canFollow and grip and gun:GetBoneMatrix(grip)
    if matrix then
        -- Stock world models have an offset grip. Measure it once before parenting changes the bone transform.
        local pos, ang = WorldToLocal(gun:GetPos(), gun:GetAngles(), matrix:GetTranslation(), matrix:GetAngles())
        gun:FollowBone(bot, hand)
        gun:SetLocalPos(pos)
        gun:SetLocalAngles(ang)
        return
    end

    -- Some custom weapons only expose their model origin, or lack a server-side bone matrix at spawn.
    local attachment = bot:LookupAttachment("anim_attachment_RH")
    if attachment > 0 then
        gun:SetParent(bot, attachment)
    elseif canFollow then
        gun:FollowBone(bot, hand)
    else
        gun:SetParent(bot)
        gun:AddEffects(EF_BONEMERGE)
    end
    gun:SetLocalPos(vector_origin)
    gun:SetLocalAngles(angle_zero)
end

--- Configures the default magazine and optional cosmetic weapon. Server only. Returns nothing.
function ENT:InitCombat()
    local cfg = self.Settings.Combat
    self.Rounds, self.BurstLeft, self.NextShot = cfg.Magazine, cfg.Burst, 0
    self.Shot = { Attacker = self, Callback = hit, Tracer = 1, Spread = Vector(cfg.Spread, cfg.Spread, 0) }
    if not cfg.WeaponModel then return end
    local gun = ents.Create("prop_dynamic")
    if not IsValid(gun) then
        BW.Log.warn("[NextBots]", "Could not create weapon model", cfg.WeaponModel)
        return
    end
    gun:SetModel(cfg.WeaponModel)
    gun:SetPos(self:GetPos())
    gun:Spawn()
    if not IsValid(gun) or gun:IsMarkedForDeletion() then return end
    gun:SetNotSolid(true)
    attachWeapon(self, gun)
    self:DeleteOnRemove(gun)
    self.WeaponModel = gun
end

--- Fires one round. Override for a different attack while keeping target validation and timing. Server only. Returns nothing.
---@param actor Entity # Hostile target with a fresh clear sight line.
---@param origin Vector # World position used for the shot's visibility test.
function ENT:PerformAttack(actor, origin)
    local cfg, shot = self.Settings.Combat, self.Shot
    shot.Src, shot.Dir = origin, (actor:WorldSpaceCenter() - origin):GetNormalized()
    shot.Distance, shot.Damage = cfg.Range, cfg.Damage
    if cfg.FireActivity then self:AddGesture(cfg.FireActivity) end
    if cfg.Sound then self:EmitSound(cfg.Sound) end
    self:FireBullets(shot)
end

--- Attempts one aimed attack with a fresh trace. Pauses and magazine state survive task switches. Server only.
---@param actor Entity # Intended hostile actor.
---@return boolean fired # False during cooldown, through cover, beyond range or against a protected actor.
function ENT:TryAttack(actor)
    local cfg, now = self.Settings.Combat, CurTime()
    if not self:AIEnabled() or now < self.NextShot or not self:CanSee(actor) then return false end
    if self.Response and self.CurrentTask == self.Response and not self:IsInTerritory(actor:GetPos(), true) then
        return false
    end
    local origin = self:SightOrigin()
    if origin:DistToSqr(actor:WorldSpaceCenter()) > cfg.Range ^ 2 then return false end

    if self.Rounds == 0 then self.Rounds = cfg.Magazine end
    self.Rounds, self.BurstLeft = self.Rounds - 1, self.BurstLeft - 1
    self.NextShot = now + cfg.Interval
    if self.Rounds == 0 then
        self.NextShot, self.BurstLeft = now + cfg.Reload, cfg.Burst
    elseif self.BurstLeft == 0 then
        self.NextShot, self.BurstLeft = now + cfg.Pause, cfg.Burst
    end
    self:PerformAttack(actor, origin)
    if IsValid(self) and self.Rounds == 0 and cfg.ReloadActivity then self:AddGesture(cfg.ReloadActivity) end
    return true
end

local function engage(bot, job, now)
    local contact = bot:GetContact(job.Data.Target)
    if not contact then return true, "lost_contact" end
    local actor, pos = contact.Actor, contact.Position
    if job.Contact ~= contact then
        job.Contact, job.Aim, job.SearchUntil = contact, nil, nil
        bot:StopMoving()
    end
    local cfg = bot.Settings.Combat
    if contact.Visible and bot:SightOrigin():DistToSqr(contact.AimPoint) <= cfg.Range ^ 2 then
        bot:StopMoving()
        job.SearchUntil = nil
        bot.loco:FaceTowards(pos)
        if job.Aim ~= actor then
            job.Aim, job.ReadyAt = actor, now + cfg.Reaction
        end
        if now >= job.ReadyAt then bot:TryAttack(actor) end
        return
    end

    job.Aim = nil
    bot.loco:FaceTowards(pos)
    local arrived, reason = bot:StepMove(pos)
    if arrived == false then
        contact.RetryAt = now + bot.Settings.Movement.StallTime
        return false, reason
    end
    if arrived and not contact.Visible then
        -- Allow a scan after turning toward a nearby noise before dismissing it.
        if not job.SearchUntil then job.SearchUntil = now + bot.Settings.Senses.Interval * 2 end
        if now >= job.SearchUntil then
            bot:Forget(actor)
            return true, "searched"
        end
    else
        job.SearchUntil = nil
    end
end

ENT.TaskTypes.engage = { Name = "engage", Step = engage }

--- Selects a task before threat scoring so an ineligible contact cannot eclipse an intruder. Server only.
---@param contact BWContact # Current evidence, including only the last known location of an unseen actor.
---@return string? name # Reaction task name, or nil when the order or territory excludes this evidence.
function ENT:ResponseTask(contact)
    local cfg = self.Settings.Behavior
    local pursuing = self.Response and self.Response.Data.Target == contact.Actor
    if not self:IsInTerritory(contact.Position, pursuing) then return end
    if contact.Visible then return "engage" end
    if contact.SeenAt then
        if cfg.SearchDuration > 0 then return "search" end
    elseif cfg.InvestigateNoise then
        return "investigate"
    end
end

--- Keeps a single interruptible reaction to the best contact. Override to change automatic decisions. Server only. Returns nothing.
function ENT:UpdateResponse()
    local contact = self:GetContact()
    local name = self.Settings.AutoEngage and contact and self:ResponseTask(contact)
    if not name then
        if self.Response then self:CancelTask(self.Response, "stand_down") end
        return
    end
    if self.Response then
        if self.Response.Spec.Name == name and self.Response.Data.Target == contact.Actor then return end
        self:CancelTask(self.Response, "new_evidence")
    end
    self.Response = self:QueueTask(name, { Target = contact.Actor }, self.Settings.ResponsePriority)
end
