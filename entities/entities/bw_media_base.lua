if SERVER then AddCSLuaFile() end

---@class BWMediaDevice : BWBaseEntity # Public radio or television with optional Access Lock controls.
---@field Media "radio"|"tv" # Device type assigned by the shop catalog.
---@field GetMediaURL fun(self: BWMediaDevice): string # Current validated source or an empty string when stopped.
---@field SetMediaURL fun(self: BWMediaDevice, url: string) # Publishes a validated URL of at most 511 bytes.
---@field GetMediaStart fun(self: BWMediaDevice): number # Server game time in seconds when playback began.
---@field SetMediaStart fun(self: BWMediaDevice, time: number) # Sets the common timeline origin in game seconds.
---@field nextSource? number # Earliest real time in seconds for the next playback request.
local ENT = ENT
-- baseclass.Get also assigns ENT.Base while a scripted entity is being registered.
local storage = SERVER and baseclass.Get("bw_storage_base")

ENT.Type = "anim"
ENT.Base = "bw_base"
ENT.PrintName = BW.Config.Text.Entities.Base
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true

--- Replicates the source and timeline to new viewers through normal entity transmission. Shared. Returns nothing.
function ENT:SetupDataTables()
    self:NetworkVar("String", 0, "MediaURL")
    self:NetworkVar("Float", 0, "MediaStart")
end

if SERVER then
    --- Uses the same distance, visibility and Access Lock checks as public storage. Server only.
    ---@param ply Player # Player opening or submitting the device controls.
    ---@return boolean allowed # False outside reach, behind walls, while restricted or without lock permission.
    function ENT:CanUse(ply)
        return storage ~= nil and storage.CanUse(self, ply)
    end

    --- Opens one private control session for the player pressing E. Server only. Returns nothing.
    ---@param ply Player # Nearby player verified by the base equipment use handler.
    function ENT:OnUse(ply)
        local media = BW.Loader.Modules.media
        if media then media:Open(ply, self) end
    end
    return
end

local radio = Material("icon16/sound.png", "smooth")
local television = Material("icon16/television.png", "smooth")

--- Reports the local playback state even when a link fails on just one client. Client only.
---@param row BWInfoRow # Reused status row for this device.
---@return string label # Display name of the purchased device.
---@return IMaterial icon # Silk icon for the type of media.
function ENT:GetBWInfo(row)
    local playback = BW.Loader.Modules.playback
    row.value = playback and playback:Status(self) or BW.Config.Text.Media.Off
    return self.PrintName, self.Media == "tv" and television or radio
end

--- Draws the normal equipment casing and the television's inset screen. Client only. Returns nothing.
---@param flags number # Studio flags passed to the normal equipment draw call.
function ENT:Draw(flags)
    self:DrawEquipment(flags)
    local playback = BW.Loader.Modules.playback
    if self.Media == "tv" and playback then playback:DrawScreen(self) end
end
