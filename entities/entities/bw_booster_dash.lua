if SERVER then AddCSLuaFile() end

---@class BWBoosterDash : BWBooster # Provides a predicted double-tap sprint burst.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_booster_base"
ENT.PrintName = BW.Config.Text.Shop.Items.bw_booster_dash
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.BoosterIcon = "icon16/lightning_go.png"
ENT.BoosterColor = "Orange"
ENT.BoosterDuration = 45

--- Dash along the view yaw and retain vertical speed on both prediction passes. Shared. Returns nothing.
---@param ply Player # Living player simulating this command.
---@param mv CMoveData # Movement state before engine simulation.
---@param command integer # Command number used to replay a predicted dash only once per simulation.
---@param dose table # Tap and cooldown state retained when the player renews the dose.
function ENT.Dash(ply, mv, command, dose)
    if not mv:KeyPressed(IN_SPEED) then return end
    local now = CurTime()
    local replay = CLIENT and dose.dashed == command
    if not replay then
        if dose.pressed == command or (dose.ready or 0) > now then return end
        dose.pressed = command
        if not dose.tap or now - dose.tap > 0.3 then
            dose.tap = now
            return
        end
        dose.tap, dose.ready, dose.dashed = nil, now + 6, command
        dose.force = ply:OnGround() and 3000 or 1500
    end
    local yaw = math.rad(mv:GetMoveAngles().y)
    local velocity = mv:GetVelocity()
    velocity.x, velocity.y = math.cos(yaw) * dose.force, math.sin(yaw) * dose.force
    if ply:OnGround() then ply:SetGroundEntity(NULL) end
    mv:SetVelocity(velocity)
    if SERVER then
        local fx = EffectData()
        fx:SetOrigin(ply:GetPos())
        fx:SetEntity(ply)
        fx:SetScale(5)
        util.Effect("ManhackSparks", fx)
        ply:EmitSound("ambient/wind/wind_snippet2.wav", 75, 150)
    end
end

if CLIENT then return end

ENT.BoosterModifiers = {
    { Stat = "Dash", Add = 1 }
}
