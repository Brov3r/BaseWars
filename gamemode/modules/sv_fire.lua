---@class BWFire : BWModule # Server damage and propagation from burning BaseWars structures.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Building Fires"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "factionmanager" }

---@type BWFactionManager # Applies the same friendly fire policy to ignition as to structural hits.
local factions
local sight = { mask = MASK_SOLID, output = {} }
local margin = Vector()

local function building(ent)
    return ent.IsBWBase and not ent.Supply and not ent.IsBWBooster and not ent.BWJailPanel and ent:Health() > 0
end

-- Native flames can also apply radial damage. Only their direct hit should reach the building.
local function blockSplash(_, target, info)
    if not info:IsDamageType(DMG_BURN) then return end
    local flame = info:GetInflictor()
    if not IsValid(flame) or flame:GetClass() ~= "entityflame" then return end
    local parent = flame:GetParent()
    if IsValid(parent) and parent.IsBWBase and target ~= parent then return true end
end

local function exposed(source, other, radius)
    if radius <= 0 then return end
    -- Test the near faces so large generators have the same clearance as small devices.
    local start = source:NearestPoint(other:WorldSpaceCenter())
    local point = other:NearestPoint(start)
    start = source:NearestPoint(point)
    if start:DistToSqr(point) > radius * radius then return end
    sight.start, sight.endpos, sight.filter = start, point, source
    local hit = util.TraceLine(sight) or sight.output
    if hit.Entity == other or not (hit.Hit or hit.StartSolid or hit.AllSolid) then return point end
end

local function burnPlayer(source, ply, attacker, settings)
    if settings.PlayerDamage <= 0 or not ply:Alive() or ply:GetObserverMode() ~= OBS_MODE_NONE then return end
    local point = exposed(source, ply, settings.PlayerRadius)
    if not point then return end
    local damage = DamageInfo()
    damage:SetDamageType(DMG_BURN)
    damage:SetDamage(settings.PlayerDamage)
    damage:SetDamagePosition(point)
    damage:SetAttacker(IsValid(attacker) and attacker or game.GetWorld())
    damage:SetInflictor(source)
    ply:TakeDamageInfo(damage)
end

--- Runs on the source's one-second water check. Server only. Returns nothing.
---@param source BWBaseEntity # Living, dry entity currently on fire.
function MODULE:Pulse(source)
    if not building(source) or source:IsMarkedForDeletion() then return end
    local settings, attacker = BW.Config.Fire, source.BWIgniter
    local range = math.max(settings.PlayerRadius, settings.SpreadRadius)
    margin.x, margin.y, margin.z = range, range, range
    local low, high = source:WorldSpaceAABB()
    for _, other in ipairs(ents.FindInBox(low - margin, high + margin)) do
        if other ~= source and IsValid(other) and not other:IsMarkedForDeletion() then
            if other:IsPlayer() then
                burnPlayer(source, other, attacker, settings)
                if not IsValid(source) or source:IsMarkedForDeletion() or not source:IsOnFire() then return end
            elseif building(other) and not other:IsOnFire() and settings.SpreadChance > 0
                and (not attacker or not IsValid(attacker) or factions:CanDamage(attacker, other))
                and exposed(source, other, settings.SpreadRadius) and math.random(100) <= settings.SpreadChance then
                --- The building predicate only admits burnable BaseWars equipment.
                ---@cast other BWBaseEntity
                other:StartBurning(attacker)
            end
        end
    end
end

--- Replaces only the splash from equipment flames with the configured exposure rules. Server only. Returns nothing.
function MODULE:Init()
    factions = assert(BW.Loader.Modules.factionmanager)
    self:Hook("EntityTakeDamage", blockSplash)
end
