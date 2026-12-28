---@class BWPlayTime : BWModule # Credits online seconds to the active player profile.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Play Time"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "database" }

---@type BWDatabase # The dependency stays active until the last time update has finished.
local database

local function credit(self, ply, now, id)
    -- LastSeen is the login timestamp until the database closes this session.
    -- A reload of this module alone must not count the time since login twice.
    local target = IsValid(ply) and ply or id
    local since = self.State[ply] or database:GetPlayerData(target, "LastSeen")
    if not since or since <= 0 or now <= since then return end

    local ok, err = database:AddPlayerData(target, "PlayTime", now - since)
    if not ok then
        BW.Log.error("[Play Time]", target, err)
        return
    end
    self.State[ply] = now
end

local function checkpoint(self)
    local now = os.time()
    for _, ply in player.Iterator() do
        if IsValid(ply) then credit(self, ply, now) end
    end
end

--- Batches time updates and credits the remainder before a profile disconnects. Server only. Returns nothing.
function MODULE:Init()
    local store = BW.Loader.Modules.database
    --- The loader has already installed the server profile methods.
    ---@cast store BWDatabase
    database = store
    self:Timer("Checkpoint", BW.Config.Database.SaveInterval, 0, checkpoint)
    self:Hook("BW.ProfileDetaching", function(mod, ply, id)
        credit(mod, ply, os.time(), id)
        mod.State[ply] = nil
    end)
end

--- The listen host can shut down without a disconnect. Dependencies stop last. Server only. Returns nothing.
function MODULE:Shutdown()
    checkpoint(self)
end
