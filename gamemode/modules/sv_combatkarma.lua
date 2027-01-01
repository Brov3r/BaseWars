---@class BWCombatKarma : BWModule # Applies signed kill rewards through the existing profile store.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Combat Karma"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "database", "raids", "bounties" }

local db, factions, raids, ownership, bounties, defense

local function defending(ply, other, now)
    local attackers = defense[ply]
    return attackers and (attackers[other] or 0) > now
end

local function recordHit(_, victim, info, taken)
    if not taken or not IsValid(victim) or not victim:IsPlayer() or not victim:Alive()
        or victim:Health() <= 0 or info:GetDamage() <= 0 then return end
    local seconds = BW.Config.Reputation.SelfDefenseSeconds
    if seconds <= 0 then return end
    local ply = factions:DamagePlayer(info:GetAttacker())
    if not IsValid(ply) or ply == victim or not ply:Alive() then return end
    if raids:Opponents(ply, ownership:GetKey(victim)) then return end

    -- Return fire extends the same fight without giving the initiator a defense claim.
    local now = CurTime()
    if defending(ply, victim, now) then
        defense[ply][victim] = now + seconds
        return
    end
    defense[victim] = defense[victim] or {}
    defense[victim][ply] = now + seconds
end

local function forget(_, ply)
    defense[ply] = nil
    for _, attackers in pairs(defense) do attackers[ply] = nil end
end

local function award(ply, delta, reason)
    if not IsValid(ply) or delta == 0 then return end
    local current, err = db:GetPlayerData(ply, "Karma")
    if not current then
        BW.Log.error("[Combat Karma]", ply, err)
        return
    end
    local bounds = BW.Config.Database.Tables.Profile.Fields.Karma
    local updated = math.Clamp(current + delta, bounds.Min, bounds.Max)
    if updated == current then return end
    local ok, failure = db:SetPlayerData(ply, "Karma", updated, reason)
    if not ok then BW.Log.error("[Combat Karma]", ply, failure) end
end

--- Resolve the killing blow before the victim's death can end the raid. Server only. Returns nothing.
function MODULE:Init()
    local modules = BW.Loader.Modules
    db, factions, raids, ownership = modules.database, modules.factionmanager, modules.raids, modules.ownership
    bounties = modules.bounties
    self.State.defense = self.State.defense or {}
    defense = self.State.defense
    self:Hook("PostEntityTakeDamage", recordHit)
    self:Hook("PlayerSpawn", forget)
    self:Hook("PlayerDisconnected", forget)
    self:Hook("DoPlayerDeath", function(mod, victim, attacker)
        local ply = factions:DamagePlayer(attacker)
        local protected = defending(ply, victim, CurTime())
        forget(mod, victim)
        if not ply or not IsValid(ply) or ply == victim then return end
        if bounties:HandleKill(ply, victim) then return end
        local cfg = BW.Config.CombatKarma
        if raids:Opponents(ply, ownership:GetKey(victim)) then
            award(ply, cfg.Opponent, "Raid opponent killed")
        elseif protected and BW.Config.Reputation.SelfDefenseSeconds > 0 then
            ply:Notify(BW.NotifyType.Info, string.Interpolate(BW.TextFor(ply).Reputation.Defended, {
                target = victim:Nick()
            }))
        else
            award(ply, cfg.Other, "Non-opponent killed")
        end
    end)
    self:Hook("OnNPCKilled", function(_, npc, attacker)
        if not IsValid(npc) or not npc:IsNPC() then return end
        award(factions:DamagePlayer(attacker), BW.Config.CombatKarma.NPC, "NPC killed")
    end)
end
