---@class BWEffectDamage : BWModule # Applies player effects once per hit, including resisted BaseWars props.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Effect Damage"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "effects", "prophealth" }

---@type BWEffects # Active grants indexed by player and stat.
local effects
---@type BWPropHealth # Identifies native props routed through the BaseWars damage handler.
local props

--- Resolves outgoing bonuses before the victim's defenses. Server only.
---@param target Entity # Entity receiving this hit.
---@param info CTakeDamageInfo # Original event available to conditional modifiers.
---@param damage number # Positive damage after any prop resistance.
---@return number amount # Nonnegative damage. A suppressed hit cannot gain damage from a later bonus.
function MODULE:Resolve(target, info, damage)
    -- Secondary structural damage already includes all modifiers of the original hit.
    if info:GetDamageCustom() == 47802 and not target:IsPlayer() then return damage end
    local attacker = info:GetAttacker()
    local modules = BW.Loader.Modules
    local players = modules.skillstate
    local state = players and players.State[target]
    if state and state.life.repaying then return damage end
    local shield = modules.spawnprotection
    --- Keep damage modifiers active for hits that bypass the spawn shield.
    ---@cast shield BWSpawnProtection, +nil
    if shield and shield:BlocksDamage(target, info) then return damage end
    -- Turrets credit their owner for kills but use their installed weapon ratings.
    local source = info:GetInflictor()
    if IsValid(attacker) and attacker:IsPlayer() and not (IsValid(source) and source.IsBWTurret) then
        --- Only player attackers have an effect session for outgoing damage.
        ---@cast attacker Player
        local factor
        local combat, buildings, protection = modules.skillcombat, modules.skillbuild, modules.propprotection
        --- Mechanics may be briefly unavailable during a module reload.
        ---@cast combat BWSkillCombat, +nil
        --- Building skills apply only to destructible property.
        ---@cast buildings BWSkillBuild, +nil
        --- Prop classification is provided by the effect store dependency.
        ---@cast protection BWPropProtection
        --- The target may be a BaseWars device.
        ---@cast target BWSkillObject
        if target:IsPlayer() and combat then
            --- IsPlayer narrows the target to a player before applying PvP mechanics.
            ---@cast target Player
            factor = combat:Attack(attacker, target, info)
        elseif buildings and (target.IsBWBase or protection:IsProp(target)) then
            factor = buildings:Attack(attacker, target, info)
        end
        damage = effects:GetValue(attacker, "DamageDealt", damage, target, info, factor)
    end
    if damage <= 0 then return 0 end
    if target:IsPlayer() then
        --- Incoming modifiers belong to the receiving player.
        ---@cast target Player
        local defense = modules.skilldefense
        --- Damage resolution remains available while defense skills reload.
        ---@cast defense BWSkillDefense, +nil
        local factor = defense and defense:Factor(target, info)
        damage = effects:GetValue(target, "DamageTaken", damage, attacker, info, factor)
        if defense then damage = defense:Absorb(target, info, damage) end
    end
    if modules.defenses then damage = modules.defenses:Absorb(target, info, damage) end
    return math.max(0, damage)
end

--- Adjusts the existing event without overriding vetoes from spawn protection or factions. Server only. Returns nothing.
function MODULE:Init()
    effects = assert(BW.Loader.Modules.effects)
    props = assert(BW.Loader.Modules.prophealth)
    self:Hook("EntityTakeDamage", function(mod, target, info)
        if not IsValid(target) or target:IsWorld() then return end
        -- The stock fists leave DamageInfo generic. Classify them before either prop or player handling.
        local inflictor = info:GetInflictor()
        if IsValid(inflictor) and inflictor:GetClass() == "weapon_fists" then info:SetDamageType(DMG_CLUB) end
        -- Both routes use prop_physics:OnTakeDamage, which can replace the original hit with fixed damage.
        if props.State[target] or (target:GetClass() == "prop_physics" and target:IsScripted()) then return end
        local damage = info:GetDamage()
        if damage <= 0 then return end
        local amount = mod:Resolve(target, info, damage)
        if amount ~= damage then info:SetDamage(amount) end
    end)
end
