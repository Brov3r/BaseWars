if SERVER then AddCSLuaFile() end

---@class BWBoosterAssault : BWBooster # Deal 25% more damage to enemy props and equipment.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_booster_base"
ENT.PrintName = BW.Config.Text.Shop.Items.bw_booster_assault
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.BoosterIcon = "icon16/bricks.png"
ENT.BoosterColor = "DarkOrange"
ENT.BoosterDuration = 40

if CLIENT then return end

ENT.BoosterModifiers = {
    {
        Stat = "DamageDealt", Multiply = 1.15,
        When = function(ply, target)
            local buildings = BW.Loader.Modules.skillbuild
            --- The skill module owns the same hostility checks used by breach attacks.
            ---@cast buildings BWSkillBuild, +nil
            return buildings ~= nil and IsValid(target) and buildings:IsEnemyBuilding(ply, target)
        end
    }
}
