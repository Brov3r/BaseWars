if SERVER then AddCSLuaFile() end

local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_machine_base"
ENT.PrintName = BW.Config.Text.Entities.Electric
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true

local base = baseclass.Get(ENT.Base)
local function endpoint(post)
    return post:WorldSpaceCenter() + post:GetUp() * 10
end

if CLIENT then
    local cable = Material("cable/blue_elec")
    local glow = Material("sprites/light_glow02_add")
    local icon = Material("icon16/link.png", "smooth")

    --- Extend culling bounds to cover the longest upgraded fence. Client only. Returns nothing.
    function ENT:Initialize()
        if not self.Machine or not self.Machine.Radius then return end
        local levels = BW.Config.Equipment.Levels
        local reach = self.Machine.Radius * levels[#levels].Radius / 100 + 50
        local box = Vector(reach, reach, reach)
        self:SetRenderBounds(-box, box)
    end

    --- Shows whether a powered partner exists even outside the local PVS. Client only.
    ---@param row BWInfoRow # Readout cache for this pad or post.
    ---@return string label # Name of the paired equipment.
    ---@return IMaterial symbol # Link icon next to the name.
    function ENT:GetBWInfo(row)
        local text = BW.Config.Text.Machines
        row.value = self:GetNWBool("bw_Linked") and self:IsPowered()
            and (self:GetClass() == "bw_player_teleporter" and text.Travel or text.Linked) or text.Unlinked
        return self.PrintName, icon
    end

    --- Draws one beam per clear fence and distinguishes the two kinds of pad. Client only. Returns nothing.
    ---@param flags number # Model flags from the engine.
    function ENT:Draw(flags)
        base.Draw(self, flags)
        if not self:IsPowered() or not self:GetNWBool("bw_Linked") then return end
        local palette = BW.Config.Palette
        if self.Machine.Radius then
            local partner = self:GetNWEntity("bw_Post")
            if not IsValid(partner) or not partner:IsPowered() then return end
            render.SetMaterial(cable)
            render.DrawBeam(endpoint(self), endpoint(partner), 4, 0, 1, palette.Cyan)
        else
            render.SetMaterial(glow)
            render.DrawSprite(self:WorldSpaceCenter() + self:GetUp() * 5, 48, 48,
                self.Machine.Cooldown and palette.Cyan or palette.Amber)
        end
    end
    return
end

--- Give each pad type a distinct casing even before both ends receive power. Server only. Returns nothing.
function ENT:Initialize()
    base.Initialize(self)
    if not IsValid(self) or self:IsMarkedForDeletion() then return end
    if self:GetClass() == "bw_item_teleporter" then
        self.arrivals = {}
        self:SetColor(BW.Config.Palette.Amber)
    elseif self:GetClass() == "bw_player_teleporter" then
        self:SetColor(BW.Config.Palette.Cyan)
    end
end

local function pair(ent)
    if not ent:IsPowered() or ent:IsPlayerHolding() then return end
    local owner = ent:MachineOwner()
    if not owner then return end
    local partner
    for other in pairs(BW.Loader.Modules.shop.State[ent:GetClass()]) do
        if other ~= ent and IsValid(other) and other:MachineOwner() == owner then
            -- Do not route items unpredictably if ownership was transferred beyond the shop cap.
            if partner or not other:IsPowered() or other:IsPlayerHolding() then return end
            partner = other
        end
    end
    return partner, owner
end

local function link(ent, connected)
    if ent:GetNWBool("bw_Linked") ~= connected then ent:SetNWBool("bw_Linked", connected) end
end

local hull = { filter = {}, output = {} }
local function landing(pad, cargo)
    if pad:GetUp().z < 0.95 then return end
    local low, top = pad:WorldSpaceAABB()
    local pos = (low + top) * 0.5
    local passenger = cargo:IsPlayer()
    if passenger then
        hull.mins, hull.maxs = cargo:GetHull()
    else
        local a, b = cargo:WorldSpaceAABB()
        hull.mins, hull.maxs = a - cargo:GetPos(), b - cargo:GetPos()
    end
    pos.z = top.z + 2 - hull.mins.z
    local jail = BW.Loader.Modules.adminjail
    if not util.IsInWorld(pos) or jail and jail:Blocks(pos) then return end
    -- Align the bottom of the cargo hull with the pad, even for tall cases with a centered origin.
    hull.start, hull.endpos = pos - vector_up * 2, pos
    hull.filter[1], hull.filter[2] = cargo, pad
    hull.mask = passenger and MASK_PLAYERSOLID or MASK_SOLID
    local hit = util.TraceHull(hull) or hull.output
    hull.filter[1], hull.filter[2] = nil, nil
    if not hit.Hit and not hit.StartSolid and not hit.AllSolid then return pos end
end

--- Public pads allow either raid side. Other paired equipment has no use action. Server only.
---@param ply Player # Living player pressing use near the entrance.
---@return boolean allowed # False for prisoners, spectators, frozen players and passengers in vehicles.
function ENT:CanUse(ply)
    return self:GetClass() == "bw_player_teleporter" and not BW.IsJailed(ply) and not ply:IsFrozen()
        and not ply:InVehicle() and ply:GetObserverMode() == OBS_MODE_NONE and ply:Team() ~= TEAM_SPECTATOR
        and self:NearestPoint(ply:EyePos()):DistToSqr(ply:EyePos()) <= BW.Config.Shop.Distance ^ 2 and ply:Visible(self)
end

--- Moves one passenger after verifying both pads and the full standing hull. Server only. Returns nothing.
---@param ply Player # Authorized passenger, including non-owners.
function ENT:OnUse(ply)
    local now, text = CurTime(), BW.TextFor(ply).Machines
    if now < (ply.BWPadRequest or 0) then return end
    ply.BWPadRequest = now + 0.4
    local wait = (ply.BWPadReady or 0) - now
    if wait > 0 then return ply:Notify(BW.NotifyType.Info, string.Interpolate(text.Cooldown, { seconds = math.ceil(wait) })) end
    local other = pair(self)
    if not other then return ply:Notify(BW.NotifyType.Error, text.Unlinked) end
    local pos = landing(other, ply)
    if not pos then return ply:Notify(BW.NotifyType.Error, text.ExitBlocked) end
    local rank = math.min(self:GetUpgradeLevel(), other:GetUpgradeLevel())
    ply.BWPadReady = now + self.Machine.Cooldown - (rank - 1) * 0.25
    ply:SetPos(pos)
    ply:SetLocalVelocity(vector_origin)
    other:EmitSound("ambient/machines/teleport3.wav", 65, 110, 0.3)
end

local margin = Vector(3, 3, 6)
local function touching(pad, item)
    local bottom, top = pad:GetCollisionBounds()
    local a, b = item:GetCollisionBounds()
    return util.IsOBBIntersectingOBB(pad:GetPos(), pad:GetAngles(), bottom - margin, top + margin,
        item:GetPos(), item:GetAngles(), a, b, 0)
end

local function eligible(item, owner)
    if not IsValid(item) or item:IsMarkedForDeletion() or item.collecting or item:IsPlayerHolding()
        or IsValid(item:GetParent()) then return false end
    local class = item:GetClass()
    if class == "spawned_money" or class == "spawned_weapon" then return true end
    local modules = BW.Loader.Modules
    return item.Supply and modules.shop:ActiveReceipt(item) and modules.ownership:GetObjectOwner(item) == owner
end

local function transport(pad, other, owner)
    local low, high = pad:WorldSpaceAABB()
    for _, item in ipairs(ents.FindInBox(low - margin, high + margin)) do
        if eligible(item, owner) and not IsValid(item.BWExitPad) and touching(pad, item) then
            local phys, pos = item:GetPhysicsObject(), landing(other, item)
            if pos and IsValid(phys) and phys:IsMotionEnabled() then
                -- Keep the original pickup, including its receipt, provenance and ammunition.
                item.BWExitPad = other
                other.arrivals[item] = true
                item:SetPos(pos)
                phys:SetVelocity(vector_origin)
                phys:Wake()
                other:EmitSound("buttons/blip2.wav", 58, 110, 0.3)
                return
            end
        end
    end
end

local first, second
local sight = { mask = MASK_SOLID, output = {}, filter = function(ent)
    return ent ~= first and ent ~= second and not ent:IsPlayer()
end }

local function fence(post, other, owner, now)
    if not other or post:GetCreationID() > other:GetCreationID() then
        if not other then link(post, false) end
        if IsValid(post:GetNWEntity("bw_Post")) then post:SetNWEntity("bw_Post", NULL) end
        return
    end
    local a, b = endpoint(post), endpoint(other)
    sight.start, sight.endpos, first, second = a, b, post, other
    local hit = util.TraceLine(sight) or sight.output
    first, second = nil, nil
    local clear = a:DistToSqr(b) <= math.min(post:GetMachineRange(), other:GetMachineRange()) ^ 2
        and not (hit.Hit or hit.StartSolid or hit.AllSolid)
    link(post, clear)
    link(other, clear)
    if post:GetNWEntity("bw_Post") ~= other then post:SetNWEntity("bw_Post", other) end
    local defenses = BW.Loader.Modules.defenses
    if not clear or not defenses then return end
    for _, ply in player.Iterator() do
        if (ply.BWNextShock or 0) <= now and util.IntersectRayWithOBB(a, b - a, ply:GetPos(), angle_zero,
            ply:OBBMins(), ply:OBBMaxs()) and defenses:Hostile(owner, ply) then
            ply.BWNextShock = now + post.Machine.Cooldown
            post:EmitSound("ambient/energy/zap1.wav", 62, 105, 0.45)
            defenses:Damage(owner, post, ply, post.Machine.Damage, DMG_SHOCK)
        end
    end
end

--- Keep item latches until departure, including during outages. Sample fences faster than the grid. Server only.
---@return boolean scheduled # True uses the next contact or power deadline.
function ENT:Think()
    local now = CurTime()
    local tick = now >= (self.nextPowerAt or 0)
    if tick then
        base.Think(self)
        if not IsValid(self) or self:IsMarkedForDeletion() then return true end
        self.nextPowerAt = now + 1
    end
    if self.arrivals then
        for item in pairs(self.arrivals) do
            if not IsValid(item) or not touching(self, item) then
                if IsValid(item) then item.BWExitPad = nil end
                self.arrivals[item] = nil
            end
        end
    end
    if self:GetClass() == "bw_tesla_fence" then
        local other, owner = pair(self)
        fence(self, other, owner, now)
    elseif tick then
        local other, owner = pair(self)
        link(self, other ~= nil)
        if other and self:GetClass() == "bw_item_teleporter" then transport(self, other, owner) end
    end
    local fast = self.arrivals and next(self.arrivals) or self.Machine.Radius and self:IsPowered()
    self:NextThink(fast and math.min(self.nextPowerAt, now + 0.1) or self.nextPowerAt)
    return true
end
