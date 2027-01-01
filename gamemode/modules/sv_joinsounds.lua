---@class BWJoinSounds : BWModule # Broadcasts a single sound for each configured role on connection.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Role Join Sounds"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "admin" }

local admin, pending, sounds

local function register(mod, id, role)
    local path = string.Trim(tostring(role.JoinSound or ""))
    if path == "" then return end

    local volume = math.Clamp(tonumber(role.JoinSoundVolume) or 0.6, 0, 1)
    if volume == 0 then return end

    local extension = path:sub(-4):lower()
    if (extension ~= ".wav" and extension ~= ".mp3") or not file.Exists("sound/" .. path, "GAME") then
        BW.Log.warn("[JoinSounds]", "Invalid or missing sound for role", id, path)
        return
    end

    sounds[id] = { path = path, volume = volume }
    if mod.State.registered[path] then return end
    resource.AddFile("sound/" .. path)
    mod.State.registered[path] = true
end

local function configure(mod)
    sounds = {}
    -- Read the exact config entry so a missing sound never falls back to the parent role.
    for id, role in pairs(BW.Config.Roles) do register(mod, id, role) end
end

local function ready(_, ply, cmd)
    if not pending[ply] or cmd:IsForced() or not IsValid(ply) or not ply:IsFullyAuthenticated() then return end
    -- RoleID falls back to user until the assignment has loaded.
    if BW.Config.Admin.Enabled and not admin.Accounts[ply] then return end

    pending[ply] = nil
    local cue = sounds[BW.RoleID(ply)]
    if not cue then return end

    -- A world sound at level zero reaches everyone even outside the joining player's audible area.
    local recipients = RecipientFilter()
    recipients:AddAllPlayers()
    EmitSound(cue.path, vector_origin, 0, CHAN_AUTO, cue.volume, 0, 0, 100, 1, recipients)
end

--- Waits for the joining client's first real command and its server-side role. Server only. Returns nothing.
function MODULE:Init()
    admin = BW.Loader.Modules.admin
    self.State.registered = self.State.registered or {}
    self.State.pending = self.State.pending or {}
    pending = self.State.pending
    configure(self)
    self:Hook("OnReloaded", configure)
    self:Hook("PlayerInitialSpawn", function(_, ply)
        if IsValid(ply) and not ply:IsBot() and next(sounds) then pending[ply] = true end
    end)
    self:Hook("StartCommand", ready)
    self:Hook("PlayerDisconnected", function(_, ply) pending[ply] = nil end)
end
