if SERVER then AddCSLuaFile() end

---@class BWFactoryOrder : BWStoredCase # One prepaid case bound to its factory until ejection or destruction.
---@field firstSecond? number # Earliest server time to count a full second, absent while payment is pending.

---@class BWWeaponFactory : BWDispenser # Public powered station with the dispenser's range and Access Lock checks.
---@field BWFactoryOrder? BWFactoryOrder # Server reservation, absent while the factory is idle.
---@field GetCraftClass fun(self: BWWeaponFactory): string # Weapon in production, empty when idle.
---@field SetCraftClass fun(self: BWWeaponFactory, class: string) # Publishes the paid weapon or clears the finished order.
---@field GetCraftDuration fun(self: BWWeaponFactory): integer # Powered seconds quoted at the start of this order.
---@field SetCraftDuration fun(self: BWWeaponFactory, seconds: integer) # Sets the progress bar length in seconds.
---@field GetCraftRemaining fun(self: BWWeaponFactory): integer # Powered seconds left, zero while awaiting ejection.
---@field SetCraftRemaining fun(self: BWWeaponFactory, seconds: integer) # Publishes a change in remaining work.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_dispenser_base"
ENT.PrintName = BW.Config.Text.Shop.Items.bw_weapon_factory
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true

---@type BWElectric # The electrical base owns the power supply and reserve slots.
local electric = baseclass.Get("bw_electric")

--- Keep production visible to nearby players, including late arrivals. Shared. Returns nothing.
function ENT:SetupDataTables()
    electric.SetupDataTables(self)
    self:NetworkVar("String", 0, "CraftClass")
    self:NetworkVar("Int", 1, "CraftDuration")
    self:NetworkVar("Int", 2, "CraftRemaining")
end

if CLIENT then
    local cog = Material("icon16/cog.png", "smooth")

    --- Show the same remaining work on the machine and in its menu. Client only.
    ---@param row BWInfoRow # Per-factory text cache, reused between samples.
    ---@param info BWEntityInfo # Resolves case names with the same translations as the weapon bin.
    ---@return string label # Weapon being crafted or the idle use prompt.
    ---@return IMaterial icon # Factory status icon.
    ---@return number? fill # Fraction completed, nil while idle.
    function ENT:GetBWInfo(row, info)
        local text = BW.Config.Text.WeaponFactory
        local class, powered = self:GetCraftClass(), self:IsPowered()
        if class == "" then
            row.class, row.value = nil, nil
            return powered and text.Ready or text.NoPower, cog
        end
        local seconds = self:GetCraftRemaining()
        if row.class ~= class or row.seconds ~= seconds or row.powered ~= powered or row.config ~= BW.Config then
            row.class, row.seconds, row.powered, row.config = class, seconds, powered, BW.Config
            row.name = info:WeaponName(class)
            row.value = powered and seconds == 0 and text.Blocked
                or string.Interpolate(powered and text.Working or text.Paused, row)
        end
        return row.name, cog, 1 - seconds / math.max(1, self:GetCraftDuration())
    end
    return
end

--- Open a private recipe list after the inherited dispenser access check. Server only. Returns nothing.
---@param ply BWShopBuyer # Living player who pressed use within reach of the factory.
function ENT:OnUse(ply)
    local factory = BW.Loader.Modules.weaponfactory
    if factory then factory:Open(ply, self) end
end

-- The washer's lip spans local X -33 to 1 at Y 29. Roll the case flat with its handle at the opening.
local outlet = Vector(-16, 25, 14.5)
local flat = Angle(0, 0, 90)
local clearance = { mask = MASK_SOLID, collisiongroup = COLLISION_GROUP_WEAPON, output = {} }

-- TraceHull is axis-aligned. Project the flat case onto each world axis even when the washer is tilted.
local function extent(x, y, z)
    return math.abs(x) * 13 + math.abs(y) * 9.5 + math.abs(z) * 4.25
end

---@param ent BWWeaponFactory # Station whose orientation determines the ejection path.
local function eject(ent, order)
    local pickups = BW.Loader.Modules.pickups
    if not pickups then return end
    local origin = ent:LocalToWorld(outlet)
    local across, outward, up = ent:GetForward(), -ent:GetRight(), ent:GetUp()
    local half = Vector(extent(across.x, outward.x, up.x), extent(across.y, outward.y, up.y),
        extent(across.z, outward.z, up.z))
    clearance.mins, clearance.maxs, clearance.filter = -half, half, ent
    clearance.start, clearance.endpos = origin - outward * 25, origin + outward * 10
    local hit = util.TraceHull(clearance) or clearance.output
    if hit.Hit or hit.StartSolid or hit.AllSolid or not util.IsInWorld(clearance.endpos) then return end

    local drop = pickups:PrepareDrop(origin, order)
    if not drop then return end
    if not IsValid(ent) or ent:IsMarkedForDeletion() or ent:Health() <= 0 or ent.BWFactoryOrder ~= order then
        drop:Remove()
        return
    end
    drop:SetAngles(ent:LocalToWorldAngles(flat))
    drop:GetPhysicsObject():SetVelocity(outward * 85 + up * 16)
    ent.BWFactoryOrder = nil
    ent:SetCraftClass("")
    drop.collecting = nil
end

--- Count only powered seconds and keep a finished case until the outlet is clear. Server only. Returns nothing.
function ENT:OnPoweredTick()
    local order = self.BWFactoryOrder
    if not order or not order.firstSecond or CurTime() < order.firstSecond then return end
    local seconds = self:GetCraftRemaining()
    if seconds > 0 then
        seconds = seconds - 1
        self:SetCraftRemaining(seconds)
    end
    if seconds == 0 then eject(self, order) end
end
