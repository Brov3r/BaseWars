---@class BWBoosterPlayer : Player # Player with the shared notification method installed.
---@field Notify fun(self: BWBoosterPlayer, id: integer, text: string, duration?: number) # Shows a private card for the specified seconds or the default duration.

---@class BWBoosters : BWModule # Tracks dose callbacks and delegates all timed grants to the effect store.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Boosters"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "effects", "effectdamage", "spawnprotection", "notify", "shop", "factions" }

---@type BWEffects # Authoritative rules and deadlines, independent of skill grants.
local effects
---@type BWSpawnProtection # Ends protection for the consumer even when another player bought the jar.
local protection
---@type BWShop # Resolves the same entity classes used for the booster cards.
local shop
local players, pending, channel
local definitions, catalog = {}, {}
local brewable = {}

-- Only the changed dose travels to the consumer. Natural expiration uses the same game clock.
local function sync(ply, class, expires)
    if ply:IsBot() then return end
    net.Start(channel)
    net.WriteString(class or "")
    if class then net.WriteFloat(expires) end
    net.Send(ply)
end

local function stop(ply, dose, reloading)
    local def = dose.def
    if def.BoosterStop then def.BoosterStop(ply, dose, reloading == true) end
end

local function clear(ply, remove, disconnected)
    local doses = players[ply]
    if not doses then return end
    players[ply] = nil
    for class, dose in pairs(doses) do
        stop(ply, dose)
        if remove and effects:Get(ply, class) == class then effects:Remove(ply, class) end
    end
    if not disconnected and IsValid(ply) then sync(ply) end
end

local function pulse(ply, dose, now)
    local def = dose.def
    if not def.BoosterTick or (dose.nextTick or 0) > now then return end
    dose.nextTick = now + def.BoosterInterval
    def.BoosterTick(ply, effects, dose)
end

local function finish(ply, doses, class, triggered)
    local dose = doses[class]
    doses[class] = nil
    stop(ply, dose)
    if dose.expires > CurTime() then sync(ply, class, 0) end
    local text = BW.TextFor(ply).Boosters
    ply:Notify(BW.NotifyType.Info, string.Interpolate(triggered and text.Triggered or text.Expired, {
        item = BW.TextFor(ply).Shop.Items[class] or dose.def.PrintName
    }))
end

-- Check the effect store before counting slots so a dose expiring on this tick cannot cause an overdose.
local function update(ply, doses, now)
    local count = 0
    for class, dose in pairs(doses) do
        local live = effects:Get(ply, class) == class
        if live and dose.def.BoosterValid and not dose.def.BoosterValid(dose) then
            effects:Remove(ply, class)
            live = false
        end
        if not live then
            finish(ply, doses, class, false)
        else
            count = count + 1
            pulse(ply, dose, now)
        end
    end
    return count
end

-- Entity registration can finish after the gamemode starts. Read definitions only at startup or refresh.
local function register()
    local rules, classes = {}, shop:BoosterDefinitions()
    -- A role or model can change on refresh without any change to the effect definitions.
    brewable = {}
    for _, category in ipairs(BW.Config.Shop.Categories) do
        for _, item in ipairs(category.Items) do
            if classes[item.ID] then brewable[#brewable + 1] = item end
        end
    end
    local changed = false
    for class, def in pairs(classes) do
        rules[class] = assert(def.BoosterModifiers, "Missing modifiers for " .. class)
        if def.BoosterTick then assert(def.BoosterInterval and def.BoosterInterval > 0, "Invalid interval for " .. class) end
        if catalog[class] ~= rules[class] or definitions[class] ~= def then changed = true end
    end
    for class in pairs(catalog) do
        if not rules[class] then changed = true end
    end
    if not changed then return end
    if next(catalog) then effects:SetCatalog(catalog, false) end
    if next(rules) then effects:SetCatalog(rules, true) end
    catalog, definitions = rules, classes
    for _, doses in pairs(players) do
        for class, dose in pairs(doses) do
            if classes[class] then dose.def = classes[class] end
        end
    end
end

--- Chooses uniformly among eligible registered boosters without allocating a temporary pool. Server only.
---@param ply Player # Authenticated player placing the order.
---@return BWShopItem? item # One unlocked jar, or nil if no recipe is available.
function MODULE:RollBooster(ply)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    local level, role = ply:GetLevel(), BW.RoleID(ply)
    if not level then return end
    local count, result = 0, nil
    for _, item in ipairs(brewable) do
        local locked, restricted = shop:GetLocks(item, level, role)
        if not locked and not restricted then
            count = count + 1
            if math.random(count) == 1 then result = item end
        end
    end
    return result
end

--- Consumes a reserved shop or factory jar. Server only.
---@param ply Player # Living player allowed to use the jar by bw_booster_base.
---@param class string # Entity class supplied by the paid jar, never by a client message.
---@return boolean consumed # True for a new dose, renewal or fatal overdose. False leaves the jar intact.
function MODULE:Consume(ply, class)
    if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() then return false end
    --- Consumers have the private notification method installed.
    ---@cast ply BWBoosterPlayer
    local def, text = definitions[class], BW.TextFor(ply).Boosters
    if not def or not effects:IsReady(ply) then
        ply:Notify(BW.NotifyType.Error, text.Unavailable)
        return false
    end
    local now, doses = CurTime(), players[ply] or {}
    local count = update(ply, doses, now)
    local dose, limit = doses[class], BW.Config.Boosters.MaxActive
    if not dose and count >= limit then
        -- Revoke Resurrection before Kill enters the ordinary death and drop hooks.
        clear(ply, true)
        protection:EndProtection(ply)
        ply:Kill()
        if IsValid(ply) then ply:Notify(BW.NotifyType.Error, text.Overdose, 5) end
        return true
    end
    local duration = def.BoosterDuration
    if not duration then return false end
    local applied, err = effects:Apply(ply, class, { Duration = duration })
    if not applied then
        BW.Log.error("[Boosters]", class, err)
        ply:Notify(BW.NotifyType.Error, text.Unavailable)
        return false
    end
    local message = dose and text.Renewed or text.Used
    local warn = not dose and count + 1 == limit
    if not dose then
        dose = { def = def }
        if def.BoosterStart and not def.BoosterStart(ply, dose) then
            effects:Remove(ply, class)
            ply:Notify(BW.NotifyType.Error, text.Unavailable)
            return false
        end
    end
    protection:EndProtection(ply)
    dose.expires = now + duration
    doses[class], players[ply] = dose, doses
    pulse(ply, dose, now)
    sync(ply, class, dose.expires)
    ply:Notify(BW.NotifyType.Success, string.Interpolate(message, { item = BW.TextFor(ply).Shop.Items[class] or def.PrintName, seconds = duration }))
    if warn then ply:Notify(BW.NotifyType.Warning, string.Interpolate(text.Limit, { count = limit }), 5) end
    return true
end

--- Relocates a live player only to an unobstructed server-recorded position. Server only.
---@param ply Player # Consumer returning on foot.
---@param pos Vector # Saved foot position in world units.
---@param angles Angle # Eye angles captured with the position.
---@return boolean moved # False for restricted states, active jail cells or blocked destinations.
function MODULE:ReturnTo(ply, pos, angles)
    if not IsValid(ply) or not ply:Alive() or ply:IsFrozen() or ply:InVehicle() or BW.IsJailed(ply)
        or ply:GetMoveType() ~= MOVETYPE_WALK or ply:GetObserverMode() ~= OBS_MODE_NONE
        or ply:Team() == TEAM_SPECTATOR or not util.IsInWorld(pos) then return false end
    local jail = BW.Loader.Modules.adminjail
    --- Jail geometry is optional when administration is unavailable.
    ---@cast jail { Blocks: fun(self: table, point: Vector): boolean }, +nil
    if jail and jail:Blocks(pos) then return false end
    local mins, maxs = ply:GetHull()
    local hit = util.TraceHull({
        start = pos, endpos = pos, mins = mins, maxs = maxs, filter = ply, mask = MASK_PLAYERSOLID
    })
    if hit.Hit or hit.StartSolid or hit.AllSolid then return false end
    ply:SetLocalVelocity(vector_origin)
    ply:SetPos(pos)
    ply:SetEyeAngles(angles)
    return true
end

--- Resolves active movement grants before applying input. Server only.
---@param ply Player # Player being simulated by SetupMove.
---@return number? jump # Extra jump strength multiplier, nil without a live dose.
---@return table? dash # Per-dose tap and cooldown state, nil without a live dash.
function MODULE:Movement(ply)
    local doses = players[ply]
    if not doses then return nil, nil end
    local jump = doses.bw_booster_double_jump and effects:GetValue(ply, "BoosterJump", 0)
    local dash = doses.bw_booster_dash
    if dash and not effects:HasAbility(ply, "Dash") then dash = nil end
    return jump and jump > 0 and jump or nil, dash
end

--- Resolves the death screen delay before ordinary death clears the timed grants. Server only.
---@param ply Player # Victim of a normal death.
---@return number? delay # Seconds to automatic revival, nil for normal manual respawn.
---@return number? health # Health to restore, nil when there is no eligible dose.
function MODULE:Revival(ply)
    local dose = players[ply] and players[ply].bw_booster_resurrection
    if not dose or BW.IsJailed(ply) or ply:Team() == TEAM_SPECTATOR then return end
    local runtime = BW.Loader.Modules.skillstate
    local build = runtime and runtime.State[ply]
    if build and build.life.savedAt == CurTime() then return end
    local health = effects:GetValue(ply, "ReviveHealth", 0)
    if health > 0 then return dose.def.ReviveDelay, health end
end

local function death(mod, ply)
    local delay, health = mod:Revival(ply)
    if not delay then return end
    pending[ply] = {
        at = CurTime() + delay, health = health, angles = ply:EyeAngles(), pos = ply:GetPos() + vector_up * 5
    }
end

local function respawn(_, ply)
    local request = pending[ply]
    if not request then return end
    if not IsValid(ply) or ply:Alive() or BW.IsJailed(ply) or ply:Team() == TEAM_SPECTATOR then
        pending[ply] = nil
        return
    end
    if CurTime() < request.at then return false end
    pending[ply] = nil
    local def = definitions.bw_booster_resurrection
    if not def then return end
    def.Revive(ply, request, MODULE)
    return false
end

local function trigger(ply, doses, class, ability, context, provider)
    local dose = doses[class]
    if not dose or not effects:HasAbility(ply, ability) then return end
    if not dose.def.Trigger(ply, context, provider) then return end
    effects:Remove(ply, class)
    finish(ply, doses, class, true)
    if not next(doses) then players[ply] = nil end
end

local function reveal(ply, doses)
    if not doses or not doses.bw_booster_invis then return end
    effects:Remove(ply, "bw_booster_invis")
    finish(ply, doses, "bw_booster_invis", false)
    if not next(doses) then players[ply] = nil end
end

local function press(mod, ply, key)
    if key == IN_ATTACK or key == IN_ATTACK2 then reveal(ply, players[ply]) end
    if key ~= IN_RELOAD then return end
    local doses = players[ply]
    if not doses or not IsValid(ply) or not ply:Alive() or ply:IsFrozen() or ply:InVehicle()
        or BW.IsJailed(ply) or ply:GetObserverMode() ~= OBS_MODE_NONE then return end
    local anchor = doses.bw_booster_anchor
    if anchor and anchor.expires > CurTime() and ply:KeyDown(IN_DUCK) then
        -- KeyPress runs inside movement prediction. Recheck the same dose outside that command before moving.
        mod:Timer("Anchor." .. ply:EntIndex(), 0, 1, function()
            if not IsValid(ply) or players[ply] ~= doses or doses.bw_booster_anchor ~= anchor then return end
            trigger(ply, doses, "bw_booster_anchor", "Anchor", anchor, mod)
        end)
    else
        trigger(ply, doses, "bw_booster_magazine", "InstantReload")
    end
end

local function step(_, ply, _, _, _, _, recipients)
    local doses = players[ply]
    if not doses or not doses.bw_booster_quiet or not effects:HasAbility(ply, "SilentSteps") then return end
    -- Keep other footstep listeners, including achievement counters, running on the server.
    if recipients then recipients:RemoveAllPlayers() else return true end
end

-- Health lost excludes overkill, armor, blocked hits and damage to equipment.
local before = setmetatable({}, { __mode = "k" })
local function beforeHit(_, target, info)
    if not IsValid(target) or not (target:IsPlayer() or target:IsNPC()) then return end
    local attacker = info:GetAttacker()
    local doses = players[attacker]
    before[target] = nil
    local victim = players[target]
    if victim and (victim.bw_booster_anchor or victim.bw_booster_evacuation) then
        local incoming = victim.bw_booster_anchor or victim.bw_booster_evacuation
        incoming.health, incoming.armor = target:Health(), target:Armor()
    end
    local source = info:GetInflictor()
    if IsValid(source) and source.IsBWTurret then return end
    if doses and doses.bw_booster_vampire and attacker ~= target and IsValid(attacker)
        and attacker:Alive() and not attacker:IsFactionMember(target) then before[target] = target:Health() end
end

local function afterHit(_, target, info, taken)
    local hp = before[target]
    before[target] = nil
    if not taken or not IsValid(target) then return end
    local victim = players[target]
    if info:GetDamage() > 0 then reveal(target, victim) end
    local incoming = victim and (victim.bw_booster_anchor or victim.bw_booster_evacuation)
    if incoming and incoming.health and target:Alive() and (target:Health() < incoming.health or target:Armor() < incoming.armor) then
        if victim.bw_booster_anchor then victim.bw_booster_anchor.blocked = CurTime() + 5 end
        trigger(target, victim, "bw_booster_evacuation", "Evacuation", incoming.health, effects)
    end
    if not hp then return end
    local ply = info:GetAttacker()
    if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() or ply:Health() >= ply:GetMaxHealth() then return end
    local dose = players[ply] and players[ply].bw_booster_vampire
    if not dose then return end
    local now = CurTime()
    if now >= (dose.healAt or 0) then dose.healAt, dose.healed = now + 1, 0 end
    local lost = hp - math.max(0, target:Health())
    if lost <= 0 then return end
    local credit = (dose.fraction or 0) + lost * effects:GetValue(ply, "LifeSteal", 0)
    dose.fraction = credit - math.floor(credit)
    local amount = math.min(math.floor(credit), 5 - dose.healed, ply:GetMaxHealth() - ply:Health())
    if amount <= 0 then return end
    dose.healed = dose.healed + amount
    ply:SetHealth(ply:Health() + amount)
end

local function tick()
    local now = CurTime()
    for ply, doses in pairs(players) do
        if not IsValid(ply) then
            clear(ply, false, true)
        elseif ply:Alive() and doses.bw_booster_invis and (ply:KeyDown(IN_ATTACK) or ply:KeyDown(IN_ATTACK2)) then
            reveal(ply, doses)
        elseif ply:Alive() and update(ply, doses, now) == 0 then
            players[ply] = nil
        end
    end
end

--- Restores timed callbacks and binds the current set of physical products. Server only. Returns nothing.
function MODULE:Init()
    effects = assert(BW.Loader.Modules.effects)
    protection = assert(BW.Loader.Modules.spawnprotection)
    shop = assert(BW.Loader.Modules.shop)
    channel = BW.Config.Boosters.Message
    util.AddNetworkString(channel)
    players, pending = self.State.players or {}, self.State.pending or {}
    self.State.players, self.State.pending = players, pending
    register()
    self:Hook("InitPostEntity", register)
    self:Hook("OnReloaded", register)
    self:Hook("EntityTakeDamage", beforeHit)
    self:Hook("PostEntityTakeDamage", afterHit)
    self:Hook("KeyPress", press)
    self:Hook("PlayerFootstep", step)
    self:Hook("PlayerDeath", death)
    self:Hook("PlayerDeathThink", respawn)
    self:Hook("PostPlayerDeath", function(_, ply) clear(ply, false) end)
    self:Hook("PlayerSpawn", function(_, ply)
        pending[ply] = nil
        clear(ply, true)
    end)
    self:Hook("PlayerDisconnected", function(_, ply)
        pending[ply] = nil
        clear(ply, false, true)
    end)
    self:Timer("Update", 0.2, 0, tick)
end

--- Release temporary appearance changes without extending grants on reload. Server only. Returns nothing.
function MODULE:Shutdown()
    if not players then return end
    for ply, doses in pairs(players) do
        for _, dose in pairs(doses) do stop(ply, dose, true) end
    end
    if next(catalog) then effects:SetCatalog(catalog, false) end
    catalog, definitions = {}, {}
    brewable = {}
end
