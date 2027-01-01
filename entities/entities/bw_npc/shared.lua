if SERVER then AddCSLuaFile() end

---@class BWNPC : NextBot # Server-controlled actor with independent settings, tasks and sensory memory.
---@field Settings table # Instance copy of BW.Config.NPC with class and spawn overrides applied.
---@field Profile? table # Optional defaults supplied by a derived entity before initialization.
---@field TaskTypes table<string, BWTaskSpec> # Named actions available to this class and its descendants.
---@field Focus? Entity # Highest-scoring remembered actor, absent without an eligible contact.
---@field Listeners table<BWNPC, boolean> # Live server actors registered with the hearing service.
---@field loco CLuaLocomotion # Locomotion controller supplied by the NextBot engine.
---@field Route PathFollower # Follow path reused between orders.
---@field Contacts table<Entity, BWContact> # Observations keyed by actor, local to this bot.
---@field Tasks BWNPCTask[] # Unfinished jobs in submission order, including paused and active jobs.
---@field CurrentTask? BWNPCTask # Running job, absent when idle or between jobs.
---@field Response? BWNPCTask # Automatic reaction while a contact still warrants attention.
---@field Duty? BWNPCTask # Background guard or patrol order, absent while unassigned.
local ENT = ENT

ENT.Type = "nextbot"
ENT.Base = "base_nextbot"
ENT.PrintName = BW.Config.Text.NPC.Name
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.IsBWNPC = true

if CLIENT then return end

include("sv_tasks.lua")
include("sv_movement.lua")
include("sv_senses.lua")
include("sv_duty.lua")
include("sv_search.lua")
include("sv_combat.lua")

local disabled = GetConVar("ai_disabled")

local function applyProfile(settings, profile)
    if not profile then return end
    -- Routes replace inherited waypoints, including the tail of a longer class route.
    if type(profile.Behavior) == "table" and profile.Behavior.Points ~= nil then
        settings.Behavior.Points = {}
    end
    table.Merge(settings, profile)
end

--- Prepares a fresh actor before its first behaviour update. Server only. Returns nothing.
function ENT:Initialize()
    local service = BW.Loader.Modules.npc
    if not service then
        BW.Log.error("[NextBots]", "Cannot initialize without the npc module")
        self:Remove()
        return
    end

    local settings = table.Copy(BW.Config.NPC)
    applyProfile(settings, self.Profile)
    applyProfile(settings, self.BWOverrides)
    self.Settings, self.BWOverrides = settings, nil
    self:SetModel(settings.Model)
    self:SetMaxHealth(settings.Health)
    self:SetHealth(settings.Health)
    self.Tasks, self.Contacts = {}, {}
    self:InitMovement()
    self:InitSenses()
    local assigned, reason = self:SetBehavior(settings.Behavior)
    if not assigned then
        BW.Log.error("[NextBots]", "Invalid behavior", reason)
        self:Remove()
        return
    end
    self:InitCombat()
    self.Listeners = service.State
    service:SetListener(self, true)
end

--- Checks whether perception and decisions can run. Server only.
---@return boolean enabled # False while disabled, dead or leaving the world.
function ENT:AIEnabled()
    return not self.Stopping and self:Health() > 0 and not self:IsMarkedForDeletion()
        and not (disabled and disabled:GetBool())
end

--- Uses the base NextBot coroutine. Individual tasks take one non-blocking step per update. Server only. Returns nothing.
function ENT:RunBehaviour()
    while true do
        if self:AIEnabled() then
            local now = CurTime()
            if now >= self.NextSense then self:UpdateSenses(now) end
            self:StepTasks(now)
        else
            if self.Moving then self:StopMoving() end
            if self.CurrentTask then self.CurrentTask.LastStep = CurTime() end
        end
        coroutine.yield()
    end
end

--- Detaches the listener and finishes pending jobs on cleanup or death. Server only. Returns nothing.
function ENT:OnRemove()
    self.Stopping = true
    local service = BW.Loader.Modules.npc
    if service and service.State == self.Listeners then
        service:SetListener(self, false)
    elseif self.Listeners then
        self.Listeners[self] = nil
    end
    if self.Tasks then self:ClearTasks("removed") end
end
