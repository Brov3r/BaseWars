if SERVER then AddCSLuaFile() end

---@class BWBoosterResurrection : BWBooster # Restores the consumer once after an ordinary death.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_booster_base"
ENT.PrintName = BW.Config.Text.Shop.Items.bw_booster_resurrection
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.BoosterIcon = "icon16/arrow_refresh.png"
ENT.BoosterColor = "Amber"
ENT.BoosterDuration = 45

if CLIENT then return end

ENT.BoosterModifiers = {
    { Stat = "ReviveHealth", Add = 30 }
}

ENT.ReviveDelay = 1

--- Uses the usual spawn when the death position is obstructed. Server only. Returns nothing.
---@param ply BWBoosterPlayer # Dead player whose pending revival is still valid.
---@param pending table # Death position, view angles and health captured before the effects expired.
---@param boosters BWBoosters # Validates the destination after the normal spawn.
function ENT.Revive(ply, pending, boosters)
    ply:Spawn()
    if not IsValid(ply) or not ply:Alive() then return end
    boosters:ReturnTo(ply, pending.pos, pending.angles)
    ply:SetHealth(math.min(ply:GetMaxHealth(), pending.health))
    ---@type BWSpawnProtection # Ends normal protection immediately for the revived player.
    local protection = assert(BW.Loader.Modules.spawnprotection)
    protection:EndProtection(ply)
    ply:Notify(BW.NotifyType.Info, string.Interpolate(BW.TextFor(ply).Boosters.Revived, { health = ply:Health() }))
end
