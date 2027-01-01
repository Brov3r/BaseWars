---@class BWAdminVanish : BWModule # Visibility of hidden staff to each viewer.
local MODULE = MODULE
MODULE.Name = "Staff Visibility"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "admin" }
local active = {}
local admin
MODULE.Active = active

local function transmit(ent, viewers, blocked)
    if not IsValid(ent) then return end
    for viewer in pairs(viewers) do
        if IsValid(viewer) then ent:SetPreventTransmit(viewer, blocked) end
    end
end

-- Children have independent transmit flags. A dropped weapon must become visible again.
local function attachments(ply, state)
    local current = {}
    local function collect(parent)
        for _, child in ipairs(parent:GetChildren()) do
            if IsValid(child) and not child:IsPlayer() and not current[child] then
                current[child] = true
                if not state.children[child] then transmit(child, state.blocked, true) end
                collect(child)
            end
        end
    end
    collect(ply)
    for ent in pairs(state.children) do
        if not current[ent] then transmit(ent, state.blocked, false) end
    end
    state.children = current
end

--- Updates transmission on join or permission change and supplies the client roster filter. Server only.
---@param viewer Player # Human receiving a private capability snapshot.
---@return table ids # User IDs of vanished staff, including translucent staff for authorized viewers.
function MODULE:ForViewer(viewer)
    local ids = {}
    for ply, state in pairs(active) do
        if IsValid(ply) then
            local block = BW.IsHidden(ply, viewer)
            if block ~= (state.blocked[viewer] == true) then
                state.blocked[viewer] = block or nil
                ply:SetPreventTransmit(viewer, block)
                for child in pairs(state.children) do
                    if IsValid(child) then child:SetPreventTransmit(viewer, block) end
                end
            end
            ids[#ids + 1] = ply:UserID()
        end
    end
    return ids
end

local function publish()
    local gateway = BW.Loader.Modules.adminnet
    if not gateway then return end
    for _, viewer in ipairs(player.GetHumans()) do gateway:Visibility(viewer, MODULE:ForViewer(viewer)) end
end

local function reveal(ply, silent)
    local state = active[ply]
    if not state then return end
    active[ply] = nil
    transmit(ply, state.blocked, false)
    for child in pairs(state.children) do transmit(child, state.blocked, false) end
    if not silent then publish() end
end

--- Toggles invisibility or refreshes a timed session without granting other privileges. Server only.
---@param ply Player # Authorized caller, never the console.
---@param seconds integer # Positive seconds until visible, zero toggles an indefinite session.
---@return string|false message # Private confirmation, or false for an unavailable player.
function MODULE.Toggle(ply, seconds)
    if active[ply] and seconds == 0 then reveal(ply) return BW.TextFor(ply).Admin.Visible end
    if not ply:Alive() or ply:InVehicle() or BW.IsJailed(ply) then return false end
    if not active[ply] then
        active[ply] = { blocked = {}, children = {} }
        if ply:FlashlightIsOn() then ply:Flashlight(false) end
        attachments(ply, active[ply])
        publish()
    end
    active[ply].expires = seconds > 0 and RealTime() + seconds or 0
    return BW.TextFor(ply).Admin.Vanished
end

--- Applies per-recipient visibility until expiry, death, confinement or loss of access. Server only. Returns nothing.
function MODULE:Init()
    if not BW.Config.Admin.Enabled then return end
    admin = BW.Loader.Modules.admin
    self:Hook("PlayerInitialSpawn", function(mod, ply)
        if not ply:IsBot() then mod:ForViewer(ply) end
    end)
    self:Hook("PlayerDisconnected", function(_, ply)
        for _, state in pairs(active) do state.blocked[ply] = nil end
        reveal(ply)
    end)
    self:Hook("PlayerDeath", function(_, ply) reveal(ply) end)
    self:Hook("PlayerFootstep", function(_, ply) if active[ply] then return true end end)
    self:Hook("PlayerSwitchFlashlight", function(_, ply, on) if on and active[ply] then return false end end)
    self:Hook("WeaponEquip", function(_, _, ply)
        if active[ply] then attachments(ply, active[ply]) end
    end)
    self:Timer("Visibility", 0.5, 0, function()
        for ply, state in pairs(active) do
            if not IsValid(ply) or state.expires > 0 and RealTime() >= state.expires
                or not admin:Can(ply, "cmd.vanish") or BW.IsJailed(ply) then
                reveal(ply)
                if IsValid(ply) then ply:ChatPrint(BW.TextFor(ply).Admin.Visible) end
            else
                attachments(ply, state)
            end
        end
    end)
end

--- Restores children and player transmission before a reload. Server only. Returns nothing.
function MODULE:Shutdown()
    for ply in pairs(active) do reveal(ply, true) end
end
