if SERVER then AddCSLuaFile() end

---@class BWBoosterEvacuation : BWBooster # Dropping below 20 HP triggers smoke and 60% extra speed for 3 s, once.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_booster_base"
ENT.PrintName = BW.Config.Text.Shop.Items.bw_booster_evacuation
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.BoosterIcon = "icon16/weather_clouds.png"
ENT.BoosterColor = "LightTeal"
ENT.BoosterDuration = 60

if CLIENT then return end

ENT.BoosterModifiers = {
    { Stat = "Evacuation", Add = 1 }
}

--- Converts a nonlethal hit across the health threshold into a short escape burst. Server only.
---@param ply Player # Surviving consumer.
---@param previous number # Health immediately before the confirmed hit.
---@param effects BWEffects # Applies the independent three-second speed grant.
---@return boolean fired # False if the hit did not cross the threshold or the grant failed.
function ENT.Trigger(ply, previous, effects)
    if previous < 20 or ply:Health() >= 20 or ply:Health() <= 0 then return false end
    local ok, err = effects:Apply(ply, "bw_evacuation_sprint", { Duration = 3 })
    if not ok then
        BW.Log.error("[Boosters]", "Evacuation", err)
        return false
    end
    local fx = EffectData()
    fx:SetOrigin(ply:WorldSpaceCenter())
    util.Effect("bw_evacuation", fx, true, true)
    return true
end
