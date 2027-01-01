if SERVER then AddCSLuaFile() end

---@class BWRadar : BWElectric # Powered scan console with a clientside dish.
local ENT = ENT
ENT.Type = "anim"
ENT.Base = "bw_electric"
ENT.PrintName = BW.Config.Text.Shop.Items.bw_radar
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true

if SERVER then return end

-- The rear ledge sits above the sloping screen. Recess the foot plate into its casing.
local mount = Vector(-14, 2.2, 43.7)
local scale = 0.84
local sweep = Angle(0, 0, 0)
local low, high = Vector(-44, -44, -1), Vector(44, 44, 122)

--- The visual dish shares its console's lifetime, ownership and hitbox. Client only. Returns nothing.
function ENT:Initialize()
    self:SetRenderBounds(low, high)
end

--- Sweep the dish only while the console has power. Client only. Returns nothing.
---@param flags number # Engine studio flags for the console and dish.
function ENT:Draw(flags)
    self:DrawEquipment(flags)
    if not IsValid(self.dish) then
        self.dish = ClientsideModel("models/props_rooftop/roof_dish001.mdl", RENDERGROUP_OPAQUE)
        if not IsValid(self.dish) then return end
        self.dish:SetNoDraw(true)
        self.dish:SetModelScale(scale, 0)
    end
    sweep.y = self:IsPowered() and math.sin(CurTime() * 0.7) * 22 or 0
    local angles = self:LocalToWorldAngles(sweep)
    -- The mast runs through local X = 5, so rotating about the model origin would move the foot.
    self.dish:SetPos(self:LocalToWorld(mount) - angles:Forward() * (5 * scale))
    self.dish:SetAngles(angles)
    self.dish:SetupBones()
    self:DrawEquipment(flags, self.dish)
end

--- Release the local attachment when the console leaves the client. Client only. Returns nothing.
function ENT:OnRemove()
    if IsValid(self.dish) then self.dish:Remove() end
end
