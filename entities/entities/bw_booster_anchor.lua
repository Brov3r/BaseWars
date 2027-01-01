if SERVER then AddCSLuaFile() end

---@class BWBoosterAnchor : BWBooster # Crouch and press reload to return once. Taking damage blocks return for 5 s.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_booster_base"
ENT.PrintName = BW.Config.Text.Shop.Items.bw_booster_anchor
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.BoosterIcon = "icon16/anchor.png"
ENT.BoosterColor = "Indigo"
ENT.BoosterDuration = 20

if CLIENT then return end

ENT.BoosterModifiers = {
    { Stat = "Anchor", Add = 1 }
}

--- Record the server position once. A renewed dose keeps the same destination. Server only.
---@param ply Player # Living consumer.
---@param dose table # Per-dose destination and last incoming hit.
---@return boolean ready # False when the player is not on foot in the world.
function ENT.BoosterStart(ply, dose)
    if ply:GetMoveType() ~= MOVETYPE_WALK or not util.IsInWorld(ply:GetPos()) then return false end
    dose.pos, dose.angles = ply:GetPos(), ply:EyeAngles()
    return true
end

--- Attempt a single safe return while crouching. Server only.
---@param ply BWBoosterPlayer # Player who pressed reload while holding crouch.
---@param dose table # Server-recorded anchor point and lock deadline.
---@param boosters BWBoosters # Shared destination checks for returns and resurrection.
---@return boolean used # False when blocked, allowing another attempt within the original lifetime.
function ENT.Trigger(ply, dose, boosters)
    local text, now = BW.TextFor(ply).Boosters, CurTime()
    if (dose.notice or 0) > now then return false end
    dose.notice = now + 0.5
    if (dose.blocked or 0) > now then
        ply:Notify(BW.NotifyType.Warning, string.Interpolate(text.AnchorHurt, { seconds = math.ceil(dose.blocked - now) }))
        return false
    end
    if boosters:ReturnTo(ply, dose.pos, dose.angles) then return true end
    ply:Notify(BW.NotifyType.Warning, text.AnchorBlocked)
    return false
end
