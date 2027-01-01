if SERVER then AddCSLuaFile() end

---@class BWBoosterHologram : BWBooster # Leave a decoy at your position. The first hit destroys it.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_booster_base"
ENT.PrintName = BW.Config.Text.Shop.Items.bw_booster_hologram
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.BoosterIcon = "icon16/user_gray.png"
ENT.BoosterColor = "Violet"
ENT.BoosterDuration = 12

if CLIENT then return end

ENT.BoosterModifiers = {
    { Stat = "Hologram", Add = 1 }
}

--- Leaves a stationary snapshot of the server model without giving it ownership rights. Server only.
---@param ply Player # Source of the model, pose and clothing.
---@param dose table # Holds the single decoy for cleanup or renewal.
---@return boolean created # False when the engine could not create the decoy.
function ENT.BoosterStart(ply, dose)
    local model = ply:GetModel()
    if not model or model == "" then return false end
    local copy = ents.Create("bw_hologram")
    if not IsValid(copy) then return false end
    --- Capture the activation point before processing the rest of the movement command.
    ---@cast copy BWHologram
    local view = ply:EyeAngles()
    copy.origin, copy.facing = ply:GetPos(), Angle(0, view.y, 0)
    copy.pose, copy.phase, copy.dose = ply:GetSequence(), ply:GetCycle(), dose
    copy:SetModel(model)
    copy:SetPos(copy.origin)
    copy:Spawn()
    if not IsValid(copy) or copy:IsMarkedForDeletion() then return false end
    copy:Activate()
    copy:CaptureAppearance(ply, view.p)
    copy:SetCollisionBounds(ply:GetHull())
    dose.copy = copy
    return true
end

--- Retire the dose when its projection disappears. Server only.
---@param dose table # Projection created on first use.
---@return boolean valid # False after a hit or map cleanup.
function ENT.BoosterValid(dose)
    return IsValid(dose.copy) and not dose.copy:IsMarkedForDeletion()
end

--- Removes the projection unless the same dose will resume after refresh. Server only. Returns nothing.
---@param _ Player # Consumer, possibly already disconnected.
---@param dose table # Current decoy reference.
---@param reloading boolean # True while reloading Lua with the original deadline.
function ENT.BoosterStop(_, dose, reloading)
    if not reloading and IsValid(dose.copy) then dose.copy:Remove() end
end
