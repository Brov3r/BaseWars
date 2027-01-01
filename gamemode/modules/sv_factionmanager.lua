---@class BWFactionManager : BWModule # Authoritative membership, invitations and reconnect reservations for this map.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Faction Manager"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "factions", "notify", "commands", "ownership", "requeststats" }

local receiver

---@type BWFactions # Current public registry used to publish changes after server validation.
local registry
local state, settings, text
local waiting, online, repair = {}, {}, {}

local function identity(ply)
    if ply:IsBot() then return "bot:" .. ply:UserID() end
    if not ply:IsFullyAuthenticated() then return end
    local id = ply:SteamID64()
    if id and #id == 17 and id:match("^[1-9]%d+$") then return id end
end

local function notice(ply, message, values, category)
    if not IsValid(ply) or ply:IsBot() then return end
    message = BW.Translate(message, ply)
    if values then
        local fields = values
        if values.rank or values.players then
            -- Announcements share their arguments across readers. Only resolve configured labels.
            fields = {}
            for key, value in pairs(values) do
                if key == "rank" or key == "players" or key == "objects" then
                    value = BW.Translate(value, ply)
                end
                fields[key] = value
            end
        end
        message = string.Interpolate(message, fields)
    end
    ply:Notify(category or BW.NotifyType.Info, message)
end

local function announce(group, message, values)
    for _, seat in ipairs(group.seats) do notice(seat.ply, message, values) end
end

local function expectedTeam(ply)
    local seat = online[ply]
    return seat and seat.group.id or settings.CitizenTeam
end

-- PlayerJoinTeam in the base gamemode kills a living player. Only change the native team ID here.
local function assignTeam(ply)
    if not IsValid(ply) then return end
    repair[ply] = nil
    if ply:Team() == TEAM_SPECTATOR then return end
    local id = expectedTeam(ply)
    if ply:Team() ~= id then ply:SetTeam(id) end
end

-- Keep the private group and its account keys out of both the public API and the wire format.
local function publish(group)
    local members, reserved = {}, 0
    for _, seat in ipairs(group.seats) do
        if IsValid(seat.ply) then
            members[seat.ply:UserID()] = seat.rank
        else
            reserved = reserved + 1
        end
    end
    registry:Publish(group.id, {
        ID = group.id, Name = group.name, Tag = group.tag, Shade = group.shade,
        Locked = group.digest ~= nil, PlayerDamage = group.players, ObjectDamage = group.objects,
        Reserved = reserved, Members = members
    })
    for _, seat in ipairs(group.seats) do assignTeam(seat.ply) end
end

local function disband(group)
    for _, seat in ipairs(group.seats) do
        state.seats[seat.key] = nil
        if seat.ply then
            online[seat.ply] = nil
            assignTeam(seat.ply)
        end
    end
    state.groups[group.id] = nil
    registry:Publish(group.id)
end

local function announceRank(seat)
    announce(seat.group, text.RankChanged, { player = seat.ply:Nick(), rank = text.Ranks[seat.rank] })
end

-- Seats stay in join order. Prefer the longest-serving online officer, then the oldest member.
local function reconcile(group)
    local leader, successor
    for _, seat in ipairs(group.seats) do
        if seat.rank == "leader" then leader = seat end
        if IsValid(seat.ply) and (not successor or (successor.rank == "member" and seat.rank == "officer")) then
            successor = seat
        end
    end
    if not successor then return disband(group) end
    if not leader then
        successor.rank = "leader"
        announceRank(successor)
    end
    publish(group)
end

local function removeSeat(seat)
    local group = seat.group
    state.seats[seat.key] = nil
    if seat.ply then online[seat.ply] = nil end
    for i, current in ipairs(group.seats) do
        if current == seat then
            table.remove(group.seats, i)
            break
        end
    end
end

local function expireSeats(group, now)
    local changed = false
    for i = #group.seats, 1, -1 do
        local seat = group.seats[i]
        if seat.expires and now >= seat.expires then
            removeSeat(seat)
            changed = true
        end
    end
    if changed then reconcile(group) end
end

-- Deadlines use real time so changing game speed cannot extend a password invitation.
local function expire()
    local now = RealTime()
    for key, untilTime in pairs(state.cooldowns) do
        if now >= untilTime then state.cooldowns[key] = nil end
    end
    for _, group in pairs(state.groups) do
        for key, deadline in pairs(group.invites) do
            if now >= deadline then group.invites[key] = nil end
        end
        expireSeats(group, now)
    end
end

-- Normalize on the server so a distant ally's custom maximum is never inferred from a dormant entity.
local function barValue(value, maximum)
    return math.Round(math.Clamp(value / math.max(1, maximum), 0, 1) * 1000)
end

-- Each recipient gets only other players. New seats need a baseline even if nobody took damage.
local function sendVitals(group)
    local active, changed = 0, 0
    for _, seat in ipairs(group.seats) do
        local ply = seat.ply
        if IsValid(ply) then
            active = active + 1
            local alive = ply:Alive()
            local hp = alive and barValue(ply:Health(), ply:GetMaxHealth()) or 0
            local armor = alive and barValue(ply:Armor(), ply:GetMaxArmor()) or 0
            seat.fresh = seat.hp == nil
            seat.changed = seat.hp ~= hp or seat.armor ~= armor
            seat.hp, seat.armor = hp, armor
            if seat.changed then changed = changed + 1 end
        end
    end
    if active < 2 or changed == 0 then return end

    for _, target in ipairs(group.seats) do
        local count = target.fresh and active - 1 or changed - (target.changed and 1 or 0)
        if count > 0 and not target.bot and IsValid(target.ply) then
            net.Start(settings.VitalsMessage)
            net.WriteUInt(group.id, 32)
            net.WriteUInt(count, 8)
            for _, seat in ipairs(group.seats) do
                if seat ~= target and (target.fresh or seat.changed) and IsValid(seat.ply) then
                    net.WriteUInt(seat.ply:UserID(), 16)
                    net.WriteUInt(seat.hp, 10)
                    net.WriteUInt(seat.armor, 10)
                end
            end
            net.Send(target.ply)
        end
    end
end

local function updateVitals()
    if not BW.Config.HUD.Enabled or not BW.Config.Factions.Enabled then return end
    for _, group in pairs(state.groups) do
        if #group.seats > 1 then sendVitals(group) end
    end
end

local function disconnect(_, ply)
    waiting[ply], repair[ply] = nil, nil
    local seat = online[ply]
    if not seat then return end
    online[ply] = nil
    seat.ply, seat.hp = nil, nil
    if seat.bot or settings.DisconnectGracePeriod <= 0 then
        removeSeat(seat)
    else
        seat.expires = RealTime() + settings.DisconnectGracePeriod
    end
    reconcile(seat.group)
end

local function ready(_, ply, cmd)
    if repair[ply] then assignTeam(ply) end
    if not waiting[ply] or cmd:IsForced() then return end
    local key = identity(ply)
    if not key then return end
    waiting[ply] = nil
    local seat = state.seats[key]
    if seat and seat.expires then
        if RealTime() >= seat.expires then
            removeSeat(seat)
            reconcile(seat.group)
        else
            seat.ply, seat.expires = ply, nil
            online[ply] = seat
            publish(seat.group)
            notice(ply, text.Restored, { name = seat.group.name })
        end
    end
    assignTeam(ply)
    if not ply:IsBot() then registry:Sync(ply) end
end

local function occupy(group, key, ply, rank)
    local seat = { key = key, ply = ply, group = group, rank = rank, bot = ply:IsBot() }
    group.seats[#group.seats + 1] = seat
    state.seats[key], online[ply] = seat, seat
    -- Admission consumes invitations, including any from other groups.
    for _, other in pairs(state.groups) do other.invites[key] = nil end
    publish(group)
end

-- Lua's byte-oriented lower() does not fold Cyrillic names.
local function fold(value)
    return (value:lower():gsub("\208[\129\144-\175]", function(letter)
        local code = utf8.codepoint(letter)
        return utf8.char(code == 1025 and 1105 or code + 32)
    end))
end

local function label(value, field, except)
    if field == "tag" and (not value or value == "-") then return "" end
    if not value or value:find('[%c<>"%[%]{}]') or value:find("\226\128[\139-\143\170-\174]") then return end
    value = string.Trim(value):gsub(" +", " ")
    local size = utf8.len(value)
    if not size then return end
    if field == "tag" then
        if size < settings.MinTagLength or size > settings.MaxTagLength or value:find("%s") then return end
    elseif size < settings.MinNameLength or size > settings.MaxNameLength then
        return
    end
    local key = fold(value)
    if field == "name" and key == fold(BW.Config.Text.Factions.Citizen) then return end
    for _, group in pairs(state.groups) do
        if group ~= except and fold(group[field]) == key then return end
    end
    return value
end

local function validPassword(value)
    return #value >= settings.MinPasswordBytes and #value <= settings.MaxPasswordBytes
        and not value:find("%c") and value:find("%S") ~= nil
end

local function digest(id, value)
    return util.SHA256(id .. ":" .. value)
end

-- SetTeam uses a signed 16-bit value. Skip special teams, Citizen and addon registrations.
local function nextTeamID()
    for offset = 1, 32767 do
        local id = (state.lastID + offset - 1) % 32767 + 1
        if not team.Valid(id) then return id end
    end
end

-- Validate the whole form before mutating any field or publishing a roster change.
local function save(ply, key, args, current)
    local name = label(args[2], "name", current)
    if not name then return text.InvalidName, { min = settings.MinNameLength, max = settings.MaxNameLength } end
    local tag = label(args[3], "tag", current)
    if not tag then return text.InvalidTag, { min = settings.MinTagLength, max = settings.MaxTagLength } end
    if args[4] and not validPassword(args[4]) then
        return text.InvalidPassword, { min = settings.MinPasswordBytes, max = settings.MaxPasswordBytes }
    end
    local shade
    if args[5] then
        shade = registry:NormalizeShade(args[5])
        if not shade then return text.Menu.BadColor end
    end
    if current then
        current.name, current.tag, current.shade = name, tag, shade or current.shade
        if args[4] then current.digest = digest(current.id, args[4]) end
        publish(current)
        notice(ply, text.Updated, { name = name }, BW.NotifyType.Success)
        return
    end
    local id = nextTeamID()
    if not id then return text.Unavailable end
    state.lastID = id
    local group = {
        id = id, name = name, tag = tag,
        -- Pick once on the server so joins, reconnects and reloads keep the same color.
        shade = shade or string.format("#%06X", math.random(0, 0xFFFFFF)),
        players = settings.FriendlyFire.Players, objects = settings.FriendlyFire.Objects,
        digest = args[4] and digest(id, args[4]), seats = {}, invites = {}
    }
    state.groups[group.id] = group
    occupy(group, key, ply, "leader")
    local achievements = BW.Loader.Modules.achievements
    if achievements then achievements:Record(ply, "founded") end
    notice(ply, text.Created, { name = name, id = group.id }, BW.NotifyType.Success)
end

local function join(ply, key, args)
    local group = state.groups[tonumber(args[2]:match("^%d+$"))]
    if not group then return text.NotFound end
    local now = RealTime()
    expireSeats(group, now)
    if #group.seats >= settings.MaxMembers then return text.Full end
    if group.digest and (group.invites[key] or 0) <= now then
        if not args[3] or not validPassword(args[3]) or digest(group.id, args[3]) ~= group.digest then
            return text.Locked, { id = group.id }
        end
    end
    occupy(group, key, ply, "member")
    local achievements = BW.Loader.Modules.achievements
    if achievements then
        achievements:Record(ply, "joined")
        if not ply:IsBot() then
            for _, seat in ipairs(group.seats) do
                if seat.rank == "leader" and IsValid(seat.ply) then achievements:Record(seat.ply, "recruits") end
            end
        end
    end
    announce(group, text.Joined, { player = ply:Nick(), name = group.name })
end

local function target(value)
    if value:match("^%d+$") then
        local id = tonumber(value)
        if id and id <= 32766 then return Player(id) end
        return
    end
    if not utf8.len(value) then return end
    local match, key = nil, fold(value)
    for _, ply in ipairs(player.GetAll()) do
        if fold(ply:Nick()) == key then
            if match then return end
            match = ply
        end
    end
    return match
end

local function invite(seat, other)
    if not seat.ply:HasFactionPermission("Invite") then return text.Denied end
    local group, key = seat.group, identity(other)
    if not key or state.seats[key] then return text.UnavailablePlayer end
    if #group.seats >= settings.MaxMembers then return text.Full end
    local now = RealTime()
    if (group.invites[key] or 0) > now then return text.InvitePending end
    group.invites[key] = now + settings.InviteLifetime
    notice(other, text.Invited, {
        player = seat.ply:Nick(), name = group.name, id = group.id, seconds = settings.InviteLifetime
    })
    notice(seat.ply, text.InviteSent, { player = other:Nick() })
end

local function depart(seat, kicked)
    local group, ply = seat.group, seat.ply
    state.cooldowns[seat.key] = RealTime() + settings.RejoinCooldown
    removeSeat(seat)
    assignTeam(ply)
    notice(ply, kicked and text.KickedSelf or text.LeftSelf, { name = group.name })
    announce(group, kicked and text.Kicked or text.Left, { player = ply:Nick(), name = group.name })
    reconcile(group)
end

local function manage(seat, action, value)
    local other = target(value)
    if not IsValid(other) or other == seat.ply then return text.InvalidPlayer end
    if action == "invite" then return invite(seat, other) end
    local member = online[other]
    if not member or member.group ~= seat.group then return text.InvalidPlayer end

    if action == "kick" then
        if not seat.ply:HasFactionPermission("Kick") or member.rank == "leader" then return text.Denied end
        if seat.rank ~= "leader" and member.rank ~= "member" then return text.Denied end
        return depart(member, true)
    end
    if seat.rank ~= "leader" then return text.Denied end
    if action == "transfer" then
        seat.rank, member.rank = "officer", "leader"
    elseif action == "promote" and member.rank == "member" then
        member.rank = "officer"
    elseif action == "demote" and member.rank == "officer" then
        member.rank = "member"
    else
        return text.Denied
    end
    publish(seat.group)
    announceRank(member)
end

local function channel(value)
    if not value or not value:match("^%d%d?%d?$") then return end
    local number = tonumber(value)
    if number <= 255 then return number end
end

-- Keep a single string for the roster, whether the leader used RGB, hex or a palette name.
local function factionShade(value, green, blue)
    if green then
        local r, g, b = channel(value), channel(green), channel(blue)
        if r and g and b then return string.format("#%02X%02X%02X", r, g, b) end
        return
    end

    return registry:NormalizeShade(value)
end

local function configure(seat, args)
    if seat.rank ~= "leader" then return text.Denied end
    local action, value, option = args[1], args[2], args[3]
    local group = seat.group
    if action == "disband" then
        state.cooldowns[seat.key] = RealTime() + settings.RejoinCooldown
        announce(group, text.Disbanded, { name = group.name })
        return disband(group)
    elseif action == "rename" then
        local name = label(value, "name", group)
        if not name then return text.InvalidName, { min = settings.MinNameLength, max = settings.MaxNameLength } end
        group.name = name
    elseif action == "tag" then
        local tag = label(value, "tag", group)
        if not tag then return text.InvalidTag, { min = settings.MinTagLength, max = settings.MaxTagLength } end
        group.tag = tag
    elseif action == "color" then
        local shade = factionShade(value, option, args[4])
        if not shade then return text.Shades end
        group.shade = shade
    elseif action == "password" then
        if not validPassword(value) then
            return text.InvalidPassword, { min = settings.MinPasswordBytes, max = settings.MaxPasswordBytes }
        end
        group.digest = digest(group.id, value)
    elseif action == "open" then
        group.digest = nil
    elseif action == "damage" then
        if value ~= "players" and value ~= "objects" then return text.Usage end
        if option ~= "on" and option ~= "off" then return text.Usage end
        group[value] = option == "on"
        publish(group)
        announce(group, text.Damage, {
            name = group.name, players = group.players and text.On or text.Off, objects = group.objects and text.On or text.Off
        })
        return
    else
        return text.Usage
    end
    publish(group)
    notice(seat.ply, text.Updated, { name = group.name }, BW.NotifyType.Success)
end

--- Applies one validated command to the sender's own seat. Server only.
---@param ply Player # Authenticated sender supplied by the command dispatcher.
---@param args string[] # Validated action and arguments. Only F4 forms may supply a fifth color field.
---@return string? errorText # Localized rejection template, nil when the action succeeded.
---@return table? values # Named replacements for the rejection template, absent for plain messages.
function MODULE:Execute(ply, args)
    if not settings.Enabled then return text.Unavailable end
    local key = identity(ply)
    if not key or waiting[ply] then return text.NotReady end
    local action = args[1]
    if action == "join" or action == "create" then
        if state.seats[key] then return text.AlreadyMember end
        local remaining = (state.cooldowns[key] or 0) - RealTime()
        if remaining > 0 then return text.Cooldown, { seconds = math.ceil(remaining) } end
        if action == "join" then return join(ply, key, args) end
        return save(ply, key, args)
    end

    local seat = online[ply]
    if not seat or seat.key ~= key then return text.NoFaction end
    local raids = BW.Loader.Modules.raids
    if raids and (action == "leave" and raids:Active(key)
        or action == "disband" and raids:Active(seat.group.id)) then
        return BW.TextKeys.Raids.Restricted
    end
    if action == "edit" then
        if seat.rank ~= "leader" then return text.Denied end
        return save(ply, key, args, seat.group)
    end
    if action == "leave" then return depart(seat, false) end
    if action == "invite" or action == "kick" or action == "promote" or action == "demote" or action == "transfer" then
        return manage(seat, action, args[2])
    end
    return configure(seat, args)
end

--- Returns the owner's faction even during a brief disconnect. Server only.
---@param key string # Server-verified account key recorded when the object was spawned.
---@return BWFaction? group # Current public faction, or nil after removal or reservation expiry.
function MODULE:OwnerFaction(key)
    local seat = state.seats[key]
    if not seat or (seat.expires and RealTime() >= seat.expires) then return end
    return registry.Groups[seat.group.id]
end

-- The menu sends one known action and a fixed number of strings. Never interpret a console line.
local fields = {
    create = 4, edit = 4, join = 2, invite = 1, kick = 1, promote = 1, demote = 1, transfer = 1,
    leave = 0, disband = 0, open = 0, damage = 2
}

local function reply(ply, id, problem)
    net.Start(settings.ActionMessage)
    net.WriteUInt(id, 16)
    net.WriteString(problem and BW.Translate(problem, ply) or "")
    net.Send(ply)
end

local function receiveAction(bits, ply)
    if not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() then return "denied" end
    if bits < 40 or bits % 8 ~= 0 or bits > BW.Config.Commands.MaxBytes * 8 then return "invalid" end
    local id = net.ReadUInt(16)
    local commands = BW.Loader.Modules.commands
    --- The command registry owns the shared cooldown for chat, console and F4.
    ---@cast commands BWCommands
    local allowed, reason, outcome = commands:Claim(ply, "faction")
    if not allowed then
        if reason then reply(ply, id, reason) end
        return outcome
    end

    local context, action = net.ReadUInt(16), net.ReadString()
    local count = fields[action]
    if not count then
        reply(ply, id, text.Denied)
        return "invalid"
    end
    -- Do not apply a delayed management click to a different faction after a membership change.
    local seat = online[ply]
    if context ~= (seat and seat.group.id or 0) then return reply(ply, id, text.Unavailable) end
    local bytes, args = 5 + #action, { action }
    for i = 1, count do
        if bytes >= bits / 8 then return "invalid" end
        local value = net.ReadString()
        bytes = bytes + #value + 1
        args[i + 1] = value
    end
    if bits ~= bytes * 8 then return "invalid" end

    if action == "create" or action == "edit" then
        if args[3] == "" then args[3] = nil end
        if args[4] == "" then args[4] = nil end
        if args[5] == "" then args[5] = nil end
        if args[5] and not args[5]:match("^#%x%x%x%x%x%x$") then return reply(ply, id, text.Menu.BadColor) end
    elseif action == "join" then
        if not args[2]:match("^%d+$") then return reply(ply, id, text.NotFound) end
        if args[3] == "" then args[3] = nil end
    elseif action == "invite" or action == "kick" or action == "promote" or action == "demote" or action == "transfer" then
        -- A stale user ID must never fall back to matching a player by nickname.
        if not args[2]:match("^%d+$") then return reply(ply, id, text.InvalidPlayer) end
    end

    local problem, values = MODULE:Execute(ply, args)
    if problem == text.Locked then problem = text.Menu.InvalidJoin end
    if problem == text.InvalidTag then problem = text.Menu.InvalidTag end
    if problem and values then problem = string.Interpolate(BW.Translate(problem, ply), values) end
    reply(ply, id, problem)
end

---@type BWOwnership # Shared authority for online and disconnected property owners.
local ownership

local function isPlayer(ent)
    return IsValid(ent) and ent:IsPlayer()
end

local function faction(ply)
    if not isPlayer(ply) then return end
    --- The shared registry installs this reader while the rules are active.
    ---@cast ply BWFactionPlayer
    return ply:GetFaction()
end

-- Citizens share a native team, but only confirmed faction members have a private chat.
local function teamChat(_, message, teamOnly, listener, speaker)
    if BW.IsHidden(speaker, listener) then return false end
    if not teamOnly or not BW.Config.Factions.Enabled then return end
    local group = faction(speaker)
    return group ~= nil and group == faction(listener) and speaker:Team() == group.ID and listener:Team() == group.ID
end

--- Finds the online owner of a spawned object without crediting its last physics attacker. Server only.
---@param ent Entity # Object whose current ownership takes precedence over its spawn record.
---@return Player? owner # Current player owner, or nil when the object or its owner is unavailable.
function MODULE:GetObjectOwner(ent)
    local owner = ownership:GetObjectOwner(ent)
    return owner
end

--- Resolves the responsible player for damage rules and equipment rewards. Server only.
---@param ent Entity # Attacker from a server damage event, including vehicles and projectiles.
---@return Player? attacker # Player, driver, physics attacker or owner, nil for environmental damage.
function MODULE:DamagePlayer(ent)
    if not IsValid(ent) or ent:IsWorld() then return end
    if ent:IsPlayer() then
        --- A direct player attack requires no owner resolution.
        ---@cast ent Player
        return ent
    end
    if ent:IsVehicle() then
        --- Vehicle damage can be attributed to its driver.
        ---@cast ent Vehicle
        local driver = ent:GetDriver()
        if isPlayer(driver) then
            --- isPlayer checks validity and the engine player flag.
            ---@cast driver Player
            return driver
        end
    end
    local attacker = ent:GetPhysicsAttacker()
    if isPlayer(attacker) then return attacker end
    local controller = ent:GetOwner()
    if isPlayer(controller) then
        --- isPlayer checks validity and the engine player flag.
        ---@cast controller Player
        return controller
    end
    return self:GetObjectOwner(ent)
end

-- A burning structure may report the attached flame instead of the player who set it alight.
local function protect(_, target, damage)
    if not IsValid(target) or target:IsWorld() then return end
    local attacker = MODULE:DamagePlayer(damage:GetAttacker())
    local source = damage:GetInflictor()
    -- Released gas can hurt allies. Leave spawn protection, masks and other damage hooks in control.
    if target:IsPlayer() and IsValid(source) and source:GetClass() == "bw_gas_cloud"
        and damage:IsDamageType(DMG_NERVEGAS) then return end
    if target.IsBWBase and IsValid(source) and source:GetClass() == "entityflame" and source:GetParent() == target then
        attacker = IsValid(target.BWIgniter) and target.BWIgniter or nil
    end
    if attacker and not MODULE:CanDamage(attacker, target) then return true end
end

--- Shares faction damage policy with CPPI without constructing a damage event. Server only.
---@param attacker Player # Responsible player, including the driver or physics attacker.
---@param target Entity # Player or object receiving the damage.
---@return boolean allowed # False when faction or raid rules protect the target.
function MODULE:CanDamage(attacker, target)
    if not target:IsPlayer() and not target:IsWorld() then
        local modules = BW.Loader.Modules
        local props = modules.propprotection
        if target.IsBWBase or props and props:IsProp(target) then
            local _, key = ownership:GetObjectOwner(target)
            if key then
                if key == ownership:GetKey(attacker) then return not (modules.raids and modules.raids:Active(key)) end
                -- A live jammer can attack outside a raid. Allow counterfire only during that charge.
                if target:GetClass() == "bw_turret_jammer" then
                    --- The jammer inherits its activation deadline from the raid device base.
                    ---@cast target BWRaidDevice
                    if target.deadline and CurTime() < target.deadline and modules.raids and not modules.raids:Active(key) then
                        local actor, group = ownership:GetKey(attacker), faction(attacker)
                        return actor ~= nil and not modules.raids:Active(actor) and (not group or self:OwnerFaction(key) ~= group)
                    end
                end
                return modules.raids ~= nil and modules.raids:Opponents(attacker, key)
            end
        end
    end
    if not BW.Config.Factions.Enabled or attacker == target then return true end
    local group = faction(attacker)
    if not group then return true end

    if target:IsPlayer() then
        return group.PlayerDamage or faction(target) ~= group
    end
    if group.ObjectDamage then return true end
    local owner, key = ownership:GetObjectOwner(target)
    if owner then return owner == attacker or faction(owner) ~= group end
    return not key or self:OwnerFaction(key) ~= group
end

--- Rebuilds the public roster from private, map-local state after a reload. Server only. Returns nothing.
function MODULE:Init()
    ownership = assert(BW.Loader.Modules.ownership)
    local public = assert(BW.Loader.Modules.factions)
    --- The loader restarts this module when the shared faction registry changes.
    ---@cast public BWFactions
    registry = public
    settings, text = BW.Config.Factions, BW.TextKeys.Factions
    assert(settings.MaxMembers >= 1 and settings.MaxMembers <= 255 and settings.MaxMembers % 1 == 0, "Invalid faction size")
    assert(settings.InviteLifetime > 0 and settings.DisconnectGracePeriod >= 0 and settings.RejoinCooldown >= 0,
        "Invalid faction timing")
    assert(settings.MinPasswordBytes > 0, "Invalid faction password length")

    state = self.State
    state.lastID = state.lastID or 0
    state.groups = state.groups or {}
    state.seats = state.seats or {}
    state.cooldowns = state.cooldowns or {}
    state.waiting = state.waiting or {}
    waiting, online, repair = state.waiting, {}, {}
    util.AddNetworkString(settings.ActionMessage)
    util.AddNetworkString(settings.VitalsMessage)
    ---@type BWRequestStats # Counts faction forms independently of outgoing roster updates.
    local stats = assert(BW.Loader.Modules.requeststats)
    receiver = stats:Watch(settings.ActionMessage, receiveAction)
    net.Receive(settings.ActionMessage, receiver)
    registry:Publish(0)
    self:Hook("PlayerCanSeePlayersChat", teamChat)
    self:Hook("EntityTakeDamage", protect)
    if not settings.Enabled then return end
    for _, group in pairs(state.groups) do
        for _, seat in ipairs(group.seats) do
            seat.hp = nil
            if IsValid(seat.ply) then
                online[seat.ply] = seat
            elseif not seat.expires then
                seat.ply, seat.expires = nil, RealTime()
            end
        end
        reconcile(group)
    end
    expire()
    for _, ply in ipairs(player.GetAll()) do
        local key = identity(ply)
        if not online[ply] and (not key or state.seats[key]) then waiting[ply] = true end
        assignTeam(ply)
    end
    self:Hook("PlayerInitialSpawn", function(_, ply) waiting[ply] = true end)
    self:Hook("PlayerSpawn", function(_, ply) assignTeam(ply) end)
    -- SetTeam cannot be called recursively inside PlayerChangedTeam. Correct external changes next tick.
    self:Hook("PlayerChangedTeam", function(_, ply, _, id)
        if id ~= TEAM_SPECTATOR and id ~= expectedTeam(ply) then repair[ply] = true end
    end)
    self:Hook("StartCommand", ready)
    self:Hook("PlayerDisconnected", disconnect)
    self:Timer("Expire", 1, 0, expire)
    self:Timer("Vitals", 0.25, 0, updateVitals)
end

--- Releases the action receiver while keeping map-local seats on refresh. Server only. Returns nothing.
function MODULE:Shutdown()
    if not settings then return end
    local key = settings.ActionMessage:lower()
    if net.Receivers[key] == receiver then net.Receivers[key] = nil end
end
