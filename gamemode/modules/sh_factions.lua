---@class BWFactions : BWModule # Public faction snapshots shared by the authoritative server and read-only clients.
---@field Groups table<integer, BWFaction> # Current factions by map-local ID, replaced on a full snapshot.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Factions"
MODULE.Author = "Brov3r"
MODULE.Dependencies = CLIENT and { "menu" } or {}

---@class BWFactionSnapshot # Public fields serialized for one faction, excluding all private records.
---@field ID integer # Native team ID assigned to this faction for the current map.
---@field Name string # Display name without a tag.
---@field Tag string # Optional short label, empty if unset.
---@field Shade string # Palette name or a custom RGB color in #RRGGBB notation.
---@field Locked boolean # True when an uninvited player needs a password.
---@field PlayerDamage boolean # True when members can damage other members.
---@field ObjectDamage boolean # True when members can damage each other's property.
---@field Reserved integer # Occupied seats held for disconnected players.
---@field Members table<integer, string> # Online user IDs mapped to rank keys, independent of entity visibility.

---@class BWAllyVitals # Server readings for an online teammate, available only to their own faction.
---@field Health number # Fraction of maximum health from zero to one, zero while dead.
---@field Armor number # Fraction of maximum armor from zero to one, zero while dead.

---@class BWFaction : BWFactionSnapshot # Public read-only snapshot with locally resolved presentation data.
---@field Label string # Formatted tag and name for the roster and overhead labels.
---@field Color Color # Resolved color shared by the native team, overhead label and faction menu.
---@field Vitals? table<integer, BWAllyVitals> # Client-only readings keyed by user ID until either player leaves.
local Faction = {}
Faction.__index = Faction

--- Resolves members currently known to the engine. Shared.
---@return Player[] players # Connected players, excluding reserved seats and unresolved entities.
function Faction:GetOnlineMembers()
    local players = {}
    for id in pairs(self.Members) do
        local ply = Player(id)
        if IsValid(ply) then players[#players + 1] = ply end
    end
    return players
end

--- Resolves the current leader without retaining player entities. Shared.
---@return Player? leader # Online leader, or nil during reconnect grace or before the entity exists.
function Faction:GetLeader()
    for id, rank in pairs(self.Members) do
        if rank == "leader" then
            local ply = Player(id)
            if IsValid(ply) then return ply end
            return
        end
    end
end

local channel, meta
local native = {}
---@type table<integer, BWFaction> # Constant-time lookup by current connection ID on both realms.
local byUser = {}

---@class BWFactionPlayer : Player # Player methods installed only while the faction module is active.
local methods = {}

--- Looks up current membership without accessing SQLite. Shared.
---@return BWFaction? faction # Latest public view, or nil for an unaffiliated player.
function methods:GetFaction()
    if IsValid(self) and BW.Config.Factions.Enabled then return byUser[self:UserID()] end
end

--- Reads the display name without treating unaffiliated players as allies. Shared.
---@return string name # Plain faction name or the configured citizen label outside a faction.
function methods:GetFactionName()
    local group = self:GetFaction()
    return group and group.Name or BW.Config.Text.Factions.Citizen
end

--- Reads the temporary faction identifier. Shared.
---@return integer? id # Positive ID, or nil outside a faction.
function methods:GetFactionID()
    local group = self:GetFaction()
    return group and group.ID
end

--- Checks membership independently of the player's sandbox team. Shared.
---@return boolean joined # True only for a currently affiliated player.
function methods:InFaction()
    return self:GetFaction() ~= nil
end

--- Looks up the current rank. Shared.
---@return string? rank # Internal rank key, or nil outside a faction.
function methods:GetFactionRank()
    local group = self:GetFaction()
    return group and group.Members[self:UserID()]
end

--- Checks whether another player belongs to the same faction. Shared.
---@param other Player # Player to compare with the caller.
---@return boolean allied # False for invalid players and two unaffiliated players.
function methods:IsFactionMember(other)
    local group = self:GetFaction()
    return group ~= nil and IsValid(other) and other:IsPlayer() and group.Members[other:UserID()] ~= nil
end

--- Tests a recruitment permission. Server actions always recheck permissions. Shared.
---@param permission string # Permission key from Factions.Permissions, such as Invite or Kick.
---@return boolean allowed # False for unknown actions, ranks and unaffiliated players.
function methods:HasFactionPermission(permission)
    local rights = BW.Config.Factions.Permissions[self:GetFactionRank()]
    return rights ~= nil and rights[permission] == true
end

-- GMod exposes the live team registry. Never replace or release a team installed by another addon.
local function registerTeam(id, name, color)
    local teams = team.GetAllTeams()
    if teams[id] and teams[id] ~= native[id] then
        BW.Log.warn("[Factions]", "Native team ID already in use", id)
        return
    end
    if not teams[id] then
        team.SetUp(id, name, color, false)
        native[id] = teams[id]
    else
        native[id].Name, native[id].Color = name, color
    end
end

local function releaseTeam(id)
    local teams = team.GetAllTeams()
    if native[id] and teams[id] == native[id] then teams[id] = nil end
    native[id] = nil
end

--- Normalizes configured and player-selected colors consistently on both realms. Shared.
---@param value string # Palette name or six hexadecimal digits with an optional leading hash.
---@return string? shade # Canonical opaque palette key or #RRGGBB, or nil for an invalid color.
function MODULE:NormalizeShade(value)
    if type(value) ~= "string" then return end
    local hex = value:match("^#?(%x%x%x%x%x%x)$")
    if hex then return "#" .. hex:upper() end
    local key = value:lower()
    for name, color in pairs(BW.Config.Palette) do
        if color.a == 255 and name:lower() == key then return name end
    end
end

-- Resolve a custom color once per change, outside the label and outline draw hooks.
local function resolveColor(shade, previous)
    if BW.Config.Palette[shade] then return BW.Config.Palette[shade] end
    if previous and previous.Shade == shade then return previous.Color end
    local r, g, b = shade:match("^#(%x%x)(%x%x)(%x%x)$")
    if not r then return BW.Config.Colors.Accent end
    local red, green, blue = tonumber(r, 16), tonumber(g, 16), tonumber(b, 16)
    if not red or not green or not blue then return BW.Config.Colors.Accent end
    return Color(red, green, blue)
end

-- Each delta replaces at most one small roster. A reset discards stale IDs after a full refresh.
local function groupLabel(group)
    if group.Tag == "" then return group.Name end
    return string.Interpolate(BW.Config.Text.Factions.Tagged, { name = group.Name, tag = group.Tag })
end

local function apply(id, group)
    if id == 0 then
        for oldID in pairs(MODULE.Groups) do releaseTeam(oldID) end
        byUser, MODULE.Groups = {}, {}
        MODULE.State.groups = MODULE.Groups
        return
    end
    local previous = MODULE.Groups[id]
    if previous then
        for uid in pairs(previous.Members) do
            if byUser[uid] == previous then byUser[uid] = nil end
        end
    end
    MODULE.Groups[id] = group
    if not group then return releaseTeam(id) end
    setmetatable(group, Faction)
    -- Roster updates replace the public snapshot, but unchanged allies receive no new vitals.
    if CLIENT and previous and previous.Vitals then
        local ply = LocalPlayer()
        if IsValid(ply) and group.Members[ply:UserID()] then
            group.Vitals = previous.Vitals
            for uid in pairs(group.Vitals) do
                if not group.Members[uid] then group.Vitals[uid] = nil end
            end
        end
    end
    group.Color = resolveColor(group.Shade, previous)
    registerTeam(id, group.Name, group.Color)
    group.Label = groupLabel(group)
    for uid in pairs(group.Members) do byUser[uid] = group end
end

local ranks = { member = 0, officer = 1, leader = 2 }
local names = { [0] = "member", [1] = "officer", [2] = "leader" }

-- A full row has a 32-bit team ID, four flags, two byte counts and three terminated strings.
local function rowBits(group, members)
    return 52 + (#group.Name + #group.Tag + #group.Shade + 3) * 8 + members * 18
end

if SERVER then
    -- Explicit fields keep passwords, account IDs, invites and reconnect deadlines private.
    local function write(id, group, members)
        net.WriteUInt(id, 32)
        net.WriteBool(group ~= nil)
        if group then
            net.WriteString(group.Name)
            net.WriteString(group.Tag)
            net.WriteString(group.Shade)
            net.WriteBool(group.Locked)
            net.WriteBool(group.PlayerDamage)
            net.WriteBool(group.ObjectDamage)
            net.WriteUInt(group.Reserved, 8)
            net.WriteUInt(members, 8)
            for uid, rank in pairs(group.Members) do
                net.WriteUInt(uid, 16)
                net.WriteUInt(ranks[rank], 2)
            end
        end
    end

    --- Publishes a new public snapshot of one changed faction. Server only. Returns nothing.
    ---@param id integer # Faction ID, or zero to clear the registry before rebuilding it.
    ---@param group? BWFactionSnapshot # Fresh public data, omitted on deletion or reset.
    function MODULE:Publish(id, group)
        apply(id, group)
        net.Start(channel)
        write(id, group, group and table.Count(group.Members))
        net.Broadcast()
    end

    --- Rebuilds one joining client's cache after the first real user command. Server only. Returns nothing.
    ---@param ply Player # Authenticated player ready to receive the roster.
    function MODULE:Sync(ply)
        net.Start(channel)
        write(0)
        local bits = 33
        for id, group in pairs(self.Groups) do
            local members = table.Count(group.Members)
            local size = rowBits(group, members)
            if bits + size > 65500 * 8 then
                -- Only the first chunk clears the previous registry.
                net.Send(ply)
                net.Start(channel)
                bits = 0
            end
            write(id, group, members)
            bits = bits + size
        end
        net.Send(ply)
    end
end

local receive, drawAllies, highlight, throughWalls
local vitalsChannel, receiveVitals
local actionChannel, receiveResult, registerSections
---@type BWMenuModule? # Client registry while the faction sections are registered.
local navigation
---@type BWFactionMenu? # Current faction page, absent until a faction section opens.
local menu
if CLIENT then
    local function submit(panel, action, ...)
        local id = ((MODULE.State.sequence or 0) + 1) % 65536
        MODULE.State.sequence = id
        panel.Request = id
        net.Start(actionChannel)
        net.WriteUInt(id, 16)
        net.WriteUInt(panel.Context, 16)
        net.WriteString(action)
        for i = 1, select("#", ...) do
            local value = select(i, ...)
            net.WriteString(value)
        end
        net.SendToServer()
    end

    receiveResult = function()
        local id, problem = net.ReadUInt(16), net.ReadString()
        -- A late reply cannot affect the next window or a different pending action.
        if menu and IsValid(menu) and menu.Request == id then menu:Result(problem) end
    end

    local function available()
        return BW.Config.Factions.Enabled
    end

    local function activate(page, window, id)
        --- Both registered entries share one faction page so the browser keeps its expanded rows.
        ---@cast page BWFactionMenu
        menu = page
        page.OnSubmit = submit
        page:Activate(window, id == "factions.manage")
    end

    registerSections = function()
        local owner = assert(BW.Loader.Modules.menu)
        --- The client dependency supplies the F4 registry before faction initialization.
        ---@cast owner BWMenuModule
        navigation = owner
        local text = BW.TextKeys.Factions.Menu
        owner:RegisterCategory("factions", {
            Label = text.Category, Icon = "icon16/group.png", Order = 100, Enabled = available,
            Tabs = {
                { ID = "factions", Label = text.All, Icon = "icon16/application_view_list.png",
                    Panel = "BWFactionMenu", Open = activate },
                { ID = "factions.manage", Label = text.Mine, Icon = "icon16/group_gear.png",
                    Panel = "BWFactionMenu", Open = activate }
            }
        })
    end

    local function readRow(bits)
        local id = net.ReadUInt(32)
        if not net.ReadBool() then
            apply(id)
            return 33
        end
        if bits < 76 then return end
        local group = { ID = id, Members = {} }
        group.Name = net.ReadString()
        group.Tag = net.ReadString()
        group.Shade = net.ReadString()
        group.Locked = net.ReadBool()
        group.PlayerDamage = net.ReadBool()
        group.ObjectDamage = net.ReadBool()
        group.Reserved = net.ReadUInt(8)
        local members = net.ReadUInt(8)
        local size = rowBits(group, members)
        if size > bits then return end
        for _ = 1, members do
            local uid = net.ReadUInt(16)
            group.Members[uid] = names[net.ReadUInt(2)]
        end
        apply(id, group)
        return size
    end

    receive = function(bits)
        -- A full snapshot can contain many deltas. Rebuild only once before the next frame.
        if menu and IsValid(menu) then menu.Dirty = true end
        while bits >= 33 do
            local size = readRow(bits)
            if not size then return end
            bits = bits - size
        end
    end

    receiveVitals = function()
        local id = net.ReadUInt(32)
        local ply = LocalPlayer()
        local group = methods.GetFaction(ply)
        if not group or group.ID ~= id then return end
        local ownID = ply:UserID()
        local readings = group.Vitals or {}
        group.Vitals = readings
        for _ = 1, net.ReadUInt(8) do
            local uid = net.ReadUInt(16)
            local health, armor = net.ReadUInt(10) / 1000, net.ReadUInt(10) / 1000
            if uid ~= ownID and group.Members[uid] then
                local entry = readings[uid] or {}
                entry.Health, entry.Armor = health, armor
                readings[uid] = entry
            end
        end
    end

    local allies = {}
    drawAllies = function()
        if not highlight:GetBool() then return end
        local mode = BW.Graphics and BW.Graphics.Values.Halo or 0
        if mode == 2 then return end
        local ply = LocalPlayer()
        if not IsValid(ply) or not ply:Alive() then return end
        local group = methods.GetFaction(ply)
        if not group then return end
        local origin = mode == 1 and EyePos()
        local range = BW.Config.Graphics.NearHalo
        local count = 0
        for uid in pairs(group.Members) do
            local ally = Player(uid)
            if IsValid(ally) and ally ~= ply and ally:Alive() and not ally:IsDormant() and not BW.IsHidden(ally)
                and not ally:GetNoDraw() and not ally:GetNWBool("BW_IsInvis")
                and (not origin or origin:DistToSqr(ally:GetPos()) <= range * range) then
                count = count + 1
                allies[count] = ally
            end
        end
        for i = #allies, count + 1, -1 do allies[i] = nil end
        if count > 0 then halo.Add(allies, BW.Config.Palette.Green, 2, 2, 1, true, throughWalls:GetBool()) end
    end
end

--- Refreshes the native team name and formatted roster labels. Client only. Returns nothing.
function MODULE:RefreshLabels()
    local text = BW.Config.Text.Factions
    local citizen = native[BW.Config.Factions.CitizenTeam]
    if citizen then citizen.Name = text.Citizen end
    for _, group in pairs(self.Groups) do group.Label = groupLabel(group) end
end

--- Restores the public lookup and binds the one-way roster channel. Shared. Returns nothing.
function MODULE:Init()
    channel = BW.Config.Factions.Message
    local citizen = BW.Config.Factions.CitizenTeam
    assert(citizen >= 1 and citizen <= 32767 and citizen % 1 == 0
        and citizen ~= TEAM_UNASSIGNED and citizen ~= TEAM_SPECTATOR, "Invalid CitizenTeam")
    if BW.Config.Factions.Enabled then
        assert(not team.Valid(citizen), "CitizenTeam is already registered")
        local shade = assert(self:NormalizeShade(BW.Config.Factions.DefaultColor), "Invalid Factions.DefaultColor")
        registerTeam(citizen, BW.Config.Text.Factions.Citizen, resolveColor(shade))
    end
    self.Groups = self.State.groups or {}
    self.State.groups = self.Groups
    byUser = {}
    for id, group in pairs(self.Groups) do apply(id, group) end
    meta = assert(FindMetaTable("Player"))
    for name, fn in pairs(methods) do
        assert(meta[name] == nil, "Player method already exists: " .. name)
        meta[name] = fn
    end
    if SERVER then
        util.AddNetworkString(channel)
    else
        net.Receive(channel, receive)
        actionChannel = BW.Config.Factions.ActionMessage
        net.Receive(actionChannel, receiveResult)
        vitalsChannel = BW.Config.Factions.VitalsMessage
        net.Receive(vitalsChannel, receiveVitals)
        registerSections()
        local settings, text = BW.Config.Factions, BW.Config.Text.Factions
        local function preference(name, default, help)
            return CreateClientConVar(name, default and "1" or "0", true, false, help, 0, 1)
        end
        highlight = preference("bw_faction_highlight", settings.HighlightByDefault, text.HaloHelp)
        throughWalls = preference("bw_faction_through_walls", settings.HighlightThroughWalls, text.ThroughWallsHelp)
        preference("bw_faction_nametags", settings.AllyNametags, text.NametagsHelp)
        preference("bw_faction_hud", settings.AlliesOnHUD, text.AlliesHelp)
        self:Hook("PreDrawHalos", drawAllies)
    end
end

--- Releases owned bindings while keeping the latest public snapshot for reload. Shared. Returns nothing.
function MODULE:Shutdown()
    for id in pairs(native) do releaseTeam(id) end
    for name, fn in pairs(methods) do
        if meta and meta[name] == fn then meta[name] = nil end
    end
    if navigation then
        navigation:UnregisterCategory("factions")
        navigation = nil
    end
    menu = nil
    if CLIENT and vitalsChannel and net.Receivers[vitalsChannel:lower()] == receiveVitals then
        net.Receivers[vitalsChannel:lower()] = nil
    end
    if CLIENT and actionChannel and net.Receivers[actionChannel:lower()] == receiveResult then
        net.Receivers[actionChannel:lower()] = nil
    end
    if CLIENT and channel and net.Receivers[channel:lower()] == receive then
        net.Receivers[channel:lower()] = nil
    end
end
