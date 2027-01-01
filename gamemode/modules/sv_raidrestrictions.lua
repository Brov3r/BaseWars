--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Raid Restrictions"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "raids" }

local raids, ownership
local wrapped = {}
local guns = { weapon_physgun = true, weapon_physcannon = true }

local function restricted(_, ply)
    if raids:InRaid(ply) then return false end
end

local function protected(ent)
    if not IsValid(ent) then return false end
    local _, key = ownership:GetObjectOwner(ent)
    return raids:Active(key) ~= nil
end

local function undo(_, ply, record)
    if raids:InRaid(ply) then return false end
    for _, ent in pairs(record.Entities or {}) do
        if protected(ent) then return false end
    end
end

-- Sandbox cleanup removes entities directly without CanTool, CanUndo or CanProperty.
local function guardCleanup(name)
    local commands = concommand.GetTable()
    local original = commands[name]
    if not original then return end
    local function guarded(ply, command, args, raw)
        if IsValid(ply) then
            if raids:InRaid(ply) then return end
            if name == "gmod_cleanup" and next(raids.State.active) then
                local lists = cleanup.GetList()[ply:UniqueID()]
                for category, entities in pairs(lists or {}) do
                    if not args[1] or args[1] == category then
                        for _, ent in pairs(entities) do
                            if protected(ent) then return end
                        end
                    end
                end
            end
        end
        return original(ply, command, args, raw)
    end
    wrapped[name] = { original = original, guarded = guarded }
    commands[name] = guarded
end

--- Blocks direct Sandbox commands as well as gameplay actions. Server only. Returns nothing.
function MODULE:Init()
    raids, ownership = BW.Loader.Modules.raids, BW.Loader.Modules.ownership
    self:Hook("PlayerSpawnObject", restricted)
    self:Hook("PlayerSpawnProp", restricted)
    self:Hook("CanUndo", undo)
    self:Hook("CanTool", function(_, ply, trace, mode)
        if mode == "remover" and (raids:InRaid(ply) or protected(trace.Entity)) then return false end
    end)
    self:Hook("CanProperty", function(_, ply, property, ent)
        if (property == "remover" or property == "bw_sell") and (raids:InRaid(ply) or protected(ent)) then
            return false
        end
    end)
    self:Hook("GravGunPickupAllowed", restricted)
    self:Hook("CanPlayerUnfreeze", restricted)
    self:Hook("PlayerSwitchWeapon", function(_, ply, _, weapon)
        if IsValid(weapon) and guns[weapon:GetClass()] and raids:InRaid(ply) then return true end
    end)
    self:Hook("StartCommand", function(_, ply, cmd)
        if not next(raids.State.active) then return end
        local weapon = ply:GetActiveWeapon()
        if not IsValid(weapon) or not guns[weapon:GetClass()] or not raids:InRaid(ply) then return end
        cmd:RemoveKey(IN_ATTACK)
        cmd:RemoveKey(IN_ATTACK2)
        cmd:RemoveKey(IN_RELOAD)
    end)
    guardCleanup("gmod_cleanup")
    guardCleanup("gmod_admin_cleanup")
end

--- Restore only the handlers still owned by this activation. Server only. Returns nothing.
function MODULE:Shutdown()
    local commands = concommand.GetTable()
    for name, binding in pairs(wrapped) do
        if commands[name] == binding.guarded then commands[name] = binding.original end
    end
    wrapped = {}
end
