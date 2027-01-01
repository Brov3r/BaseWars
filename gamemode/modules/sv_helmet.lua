---@class BWHelmet : BWModule # Tracks temporary head protection separately from saved cosmetics.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Combat Helmet"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "notify" }

local function clear(mod, ply)
    if not mod.State[ply] then return end
    mod.State[ply] = nil
    if IsValid(ply) then ply:SetNW2Int("bw_HelmetHits", 0) end
end

--- Equips a paid helmet for the current life. Server only.
---@param ply Player # Living player authorized to use the pickup.
---@return boolean equipped # False for an invalid wearer or when another helmet is still active.
function MODULE:Equip(ply)
    if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() or self.State[ply] then return false end
    local settings = BW.Config.Supplies
    self.State[ply] = { hits = settings.HelmetHits, scale = 1 - settings.HelmetReduction / 100 }
    ply:SetNW2Int("bw_HelmetHits", settings.HelmetHits)
    ply:Notify(BW.NotifyType.Success, string.Interpolate(BW.TextFor(ply).Supplies.Equipped, {
        hits = settings.HelmetHits, percent = settings.HelmetReduction
    }))
    return true
end

local function scale(mod, ply, group, info)
    local helmet = mod.State[ply]
    if not helmet or group ~= HITGROUP_HEAD or info:GetDamage() <= 0 then return end
    -- Several pellet traces can reach the same player before Source applies their combined damage.
    local tick, attacker = engine.TickCount(), info:GetAttacker()
    if helmet.tick ~= tick or helmet.attacker ~= attacker then
        helmet.tick, helmet.attacker, helmet.pending = tick, attacker, 0
    end
    if helmet.pending >= helmet.hits then return end
    helmet.pending = helmet.pending + 1
    info:ScaleDamage(helmet.scale)
end

local function commit(mod, ply, info, taken)
    local helmet = mod.State[ply]
    if not helmet or not helmet.pending or helmet.tick ~= engine.TickCount()
        or helmet.attacker ~= info:GetAttacker() then return end
    if not info:IsBulletDamage() and not info:IsDamageType(DMG_BUCKSHOT) then return end
    local count = helmet.pending
    helmet.pending, helmet.tick, helmet.attacker = nil, nil, nil
    -- Spawn protection, friendly fire and other vetoes must not spend durability.
    if not taken or info:GetDamage() <= 0 then return end
    helmet.hits = helmet.hits - count
    if helmet.hits > 0 then
        ply:SetNW2Int("bw_HelmetHits", helmet.hits)
        return
    end
    clear(mod, ply)
    if IsValid(ply) and ply:Alive() then ply:Notify(BW.NotifyType.Warning, BW.TextFor(ply).Supplies.Broken) end
end

--- Keeps active helmets across Lua refresh and clears them between lives. Server only. Returns nothing.
function MODULE:Init()
    for ply, helmet in pairs(self.State) do
        if IsValid(ply) and ply:Alive() then
            ply:SetNW2Int("bw_HelmetHits", helmet.hits)
        else
            clear(self, ply)
        end
    end
    self:Hook("ScalePlayerDamage", scale)
    self:Hook("PostEntityTakeDamage", commit)
    self:Hook("PostPlayerDeath", clear)
    self:Hook("PlayerSpawn", clear)
    self:Hook("PlayerDisconnected", clear)
end
