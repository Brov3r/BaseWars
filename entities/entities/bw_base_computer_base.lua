if SERVER then AddCSLuaFile() end

local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_machine_base"
ENT.PrintName = BW.Config.Text.Entities.Electric
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true

if CLIENT then return end

--- Opens the authenticated equipment view from a physical use press. Server only. Returns nothing.
---@param ply Player # Player at the console, rechecked by the session handler.
function ENT:OnUse(ply)
    local computer = BW.Loader.Modules.basecomputer
    if computer then computer:Open(ply, self) end
end
