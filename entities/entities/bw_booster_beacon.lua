if SERVER then AddCSLuaFile() end

---@class BWBoosterBeacon : BWBooster # Every 2 s, give visible faction allies within 250 units 3 armor.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_booster_base"
ENT.PrintName = BW.Config.Text.Shop.Items.bw_booster_beacon
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.BoosterIcon = "icon16/group.png"
ENT.BoosterColor = "Cyan"
ENT.BoosterDuration = 30

if CLIENT then return end

ENT.BoosterModifiers = {
    { Stat = "BeaconArmor", Add = 3 }
}

ENT.BoosterInterval = 2

--- Repairs only visible nearby faction members, never the carrier. Server only. Returns nothing.
---@param ply BWFactionPlayer # Beacon carrier.
---@param effects BWEffects # Source of the armor points granted per pulse.
function ENT.BoosterTick(ply, effects)
    local faction = ply:GetFaction()
    if not faction or BW.IsJailed(ply) then return end
    local origin, amount = ply:GetPos(), effects:GetValue(ply, "BeaconArmor", 0)
    if amount <= 0 then return end
    for uid in pairs(faction.Members) do
        local ally = Player(uid)
        if IsValid(ally) and ally ~= ply and ally:Alive() and not BW.IsJailed(ally)
            and ally:Armor() < ally:GetMaxArmor() and origin:DistToSqr(ally:GetPos()) <= 250 ^ 2 and ply:Visible(ally) then
            ally:SetArmor(math.min(ally:GetMaxArmor(), ally:Armor() + amount))
        end
    end
end
