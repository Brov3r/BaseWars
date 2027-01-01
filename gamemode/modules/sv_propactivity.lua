---@class BWPropActivity : BWModule # Tracks physical props and recent building activity for server diagnostics.
---@field Active integer # Awake props with motion enabled at the most recent physics sample.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Prop Activity"
MODULE.Author = "Brov3r"
-- Follow the same configuration reloads as the performance command.
MODULE.Dependencies = { "ownership", "propprotection", "commands" }
MODULE.Active = 0

---@type BWOwnership # Resolves the current online owner, including purchases and CPPI transfers.
local ownership
---@type BWPropProtection # Uses the same physical prop classes as the administrative prop tools.
local protection
local pending, props, totals

local function measure(mod)
    -- OnEntityCreated can fire before the class and physics body are ready.
    for ent in pairs(pending) do
        if protection:IsProp(ent) then props[ent] = false end
        pending[ent] = nil
    end
    local active = 0
    for ent in pairs(props) do
        if IsValid(ent) and not ent:IsMarkedForDeletion() then
            local phys = ent:GetPhysicsObject()
            local awake = IsValid(phys) and phys:IsMotionEnabled() and not phys:IsAsleep()
            props[ent] = awake
            if awake then active = active + 1 end
        else
            props[ent] = nil
        end
    end
    mod.Active, totals = active, nil
end

-- Only resolve ownership when staff request the table. Share one pass across concurrent viewers.
local function countOwners()
    local counts = {}
    for ent, awake in pairs(props) do
        local owner = ownership:GetObjectOwner(ent)
        if owner and IsValid(owner) then
            local row = counts[owner]
            if not row then
                row = { props = 0, active = 0 }
                counts[owner] = row
            end
            row.props = row.props + 1
            if awake then row.active = row.active + 1 end
        end
    end
    return counts
end

--- Records an actual spawn or an anti-spam rejection. Server only. Returns nothing.
---@param ply Player # Player responsible for this Sandbox action.
---@param denied boolean # True for a rejected action, false after a successful spawn.
function MODULE:Record(ply, denied)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    local history = self.State[ply]
    if not history then
        history = {}
        self.State[ply] = history
    end
    local second = math.floor(SysTime())
    local slot = second % 60 + 1
    local sample = history[slot]
    if not sample then
        sample = {}
        history[slot] = sample
    end
    if sample.second ~= second then
        sample.second, sample.spawn, sample.blocked = second, 0, 0
    end
    if denied then sample.blocked = sample.blocked + 1 else sample.spawn = sample.spawn + 1 end
end

--- Returns a private report row for a visible player. Server only.
---@param ply Player # Online player already checked against the viewer's visibility permissions.
---@param second integer # Current whole second from SysTime, shared by every row in the report.
---@return table? row # Owned prop counts and activity in the last 60 one-second buckets, or nil if all are zero.
function MODULE:Read(ply, second)
    totals = totals or countOwners()
    local owned, history = totals[ply], self.State[ply]
    local spawn, blocked = 0, 0
    if history then
        for _, sample in pairs(history) do
            if second - sample.second < 60 then
                spawn, blocked = spawn + sample.spawn, blocked + sample.blocked
            end
        end
    end
    if not owned and spawn == 0 and blocked == 0 then return end
    return {
        id = ply:UserID(), props = owned and owned.props or 0, active = owned and owned.active or 0,
        spawn = spawn, blocked = blocked
    }
end

--- Seeds existing props once and samples only tracked objects outside Tick. Server only. Returns nothing.
function MODULE:Init()
    if not BW.Config.AntiLag.Enabled then return end
    ownership = assert(BW.Loader.Modules.ownership)
    protection = assert(BW.Loader.Modules.propprotection)
    pending, props = {}, {}
    for _, ent in ipairs(ents.FindByClass("prop_physics*")) do pending[ent] = true end
    measure(self)
    self:Hook("OnEntityCreated", function(_, ent) pending[ent] = true end)
    self:Hook("EntityRemoved", function(_, ent) pending[ent], props[ent] = nil, nil end)
    self:Hook("PlayerDisconnected", function(mod, ply) mod.State[ply] = nil end)
    self:Timer("Measure", 1, 0, measure)
end
