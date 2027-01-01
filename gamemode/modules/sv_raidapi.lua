--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Raid Addon API"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "raidscanner" }

--- Server only. BW.RaidStarted(snapshot) and BW.RaidEnded(snapshot) receive independent copies.
--- BW.PlayerScanned(operator, target, blocked, reward, eligible) omits both readings when blocked.
--- These are notifications. Listeners should return nothing.
---@class BWRaidSnapshot # Public copy of one raid. Editing it has no effect on server state.
---@field ID integer # Unique raid number for this map session.
---@field Attackers table<string, string> # Account keys mapped to display names at declaration.
---@field Defenders table<string, string> # Opposing account keys and names, including solo players.
---@field AttackerName string # Attacking faction label or solo player's name.
---@field DefenderName string # Defending faction label or solo player's name.
---@field Support table<string, number> # Remaining personal seconds by attacker. Missing or zero means inactive.
---@field Remaining number # Seconds until the maximum duration, or zero in BW.RaidEnded.
---@field Destroyed number|string # Exact equipment value destroyed by attackers, in whole currency units.
---@field Total number|string # Exact defending investment including later purchases and upgrades.
---@field AttackersWon? boolean # Only set in BW.RaidEnded. False for a successful defense.

---@class BWRaidAPI # Server-side access to raid rules, available while the module is active.
local api = {}
local raids, scanner, ownership, factions

--- Tests original participant membership even after respawn. Server only.
---@param ply Player # Player to test.
---@return boolean active # False outside a raid or for an invalid player.
function api.InRaid(ply)
    return raids:InRaid(ply)
end

--- Reads a copy of the active raid and its progress. Server only.
---@param ply Player # Either attacker or defender.
---@return BWRaidSnapshot? snapshot # Nil for a nonparticipant or an invalid player.
function api.GetRaid(ply)
    local raid = raids:Active(ownership:GetKey(ply))
    if raid then return raids:Snapshot(raid) end
end

--- Compares the participants' locked sides. Server only.
---@param first Player # Acting player.
---@param second Player # Potential enemy.
---@return boolean opponents # False unless both players are on opposite sides in the same raid.
function api.AreOpponents(first, second)
    return raids:Opponents(first, ownership:GetKey(second))
end

--- Checks BaseWars faction and raid damage permission without applying damage. Server only.
---@param ply Player # Responsible attacker.
---@param target Entity # Player or property receiving damage.
---@return boolean allowed # False for invalid inputs or protected targets. Other game restrictions still apply.
function api.CanDamage(ply, target)
    return ownership:GetKey(ply) ~= nil and IsValid(target) and factions:CanDamage(ply, target)
end

--- Checks the current side's post-raid recovery time. Server only.
---@param ply Player # Solo player or member of a faction.
---@return number seconds # Whole seconds remaining, zero when ready, fighting or invalid.
function api.GetCooldown(ply)
    if not ownership:GetKey(ply) then return 0 end
    return math.max(0, math.ceil(raids:Side(ply).rest - CurTime()))
end

--- Runs the physical radar checks and consumes the shared cooldown on a valid attempt. Server only.
---@param ply Player # Operator standing near a powered friendly radar.
---@param target Player # Enemy to scan.
---@return boolean success # False if rejected or intercepted by anti-scan.
---@return string? problem # Localized reason for failure, nil on success.
function api.Scan(ply, target)
    local problem = scanner:Act(ply, target, false)
    return problem == nil, problem
end

--- Revalidates the private report, balance, rank and current equipment before declaration. Server only.
---@param ply Player # Solo player, leader or officer initiating a raid.
---@param target Player # Previously scanned player on the defending side.
---@return boolean success # False if the server would reject the same F4 request.
---@return string? problem # Localized rejection reason or nil after declaration.
function api.StartRaid(ply, target)
    local problem = scanner:Act(ply, target, true)
    return problem == nil, problem
end

--- Publish only after all gameplay dependencies are active. Server only. Returns nothing.
function MODULE:Init()
    local modules = BW.Loader.Modules
    raids, scanner = modules.raids, modules.raidscanner
    ownership, factions = modules.ownership, modules.factionmanager
    BW.Raids = api
end

--- Release the public binding on refresh. Server only. Returns nothing.
function MODULE:Shutdown()
    if BW.Raids == api then BW.Raids = nil end
end
