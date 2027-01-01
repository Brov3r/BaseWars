local log = assert(BW.Log, "BW.Log must be initialized before the loader")
local realm = SERVER and "sv" or "cl"
local tag = SERVER and "[Loader/SV]" or "[Loader/CL]"
local directory = engine.ActiveGamemode() .. "/gamemode/"

-- Keep the registry and resource owners alive when the loader itself is refreshed.
--- Named services are available after their dependencies initialize in the matching realm.
---@class BWModuleRegistry # Typed lookups within the dynamic module registry.
---@field achievementcatalog BWAchievementCatalog # Server catalog of validated goals, personal draw options and calendar days.
---@field achievementdefs BWAchievementDefs # Shared catalog rules and localized achievement descriptions.
---@field achievements BWAchievements # Server-owned counters, daily assignments and automatic reward settlement.
---@field actionxp BWActionXP # Awards server-confirmed gameplay experience through the existing profile.
---@field activitylog BWActivityLog # Reports confirmed purchases and Sandbox prop spawns to the server console.
---@field admin BWServerAdmin|BWClientAdmin # Server authority or client access cache for the current realm.
---@field adminactions BWAdminActions # Server handlers for privileged player actions.
---@field admincommands BWAdminCommands # Command definitions and argument validation.
---@field adminjail BWAdminJail # Server confinement and restricted zones.
---@field adminlogs BWAdminLogs # Server audit records and log categories.
---@field adminmoderation BWAdminModeration # Communication and account penalties.
---@field adminnet BWAdminNet # Private administration replies and notifications.
---@field adminphysgun BWAdminPhysgun # Staff pickup permissions and player freezes.
---@field adminreports BWAdminReports # Server handling of support tickets.
---@field adminscreenshot BWAdminScreenshot # Capture requests and private HUD scheduling.
---@field adminsettings BWAdminSettings # Server-owned gameplay settings.
---@field adminvanish BWAdminVanish # Visibility of hidden staff to each viewer.
---@field adminvote BWAdminVotePanel # Client ballot controls.
---@field adminvotes BWAdminVotes # Server voting and ballot eligibility.
---@field bigint BWBigInt # Exact integer operations for player fields on both realms.
---@field boosters BWBoosters|BWClientBoosters # Server effect catalog or client booster display in the active realm.
---@field bounties BWBounties # Pays wanted kills once per target and account pair on the current map.
---@field buildpanels BWBuildPanels # Placement and editing of signs and keypads.
---@field buildprops BWBuildProps # Prop placement and tool actions.
---@field cashmerge BWCashMerge # Combines nearby public cash pickups on the server.
---@field chat BWChat # Carries chat lines that would be truncated by native say commands.
---@field chatbox BWChatModule # Routes native chat into a client-only history without changing server delivery.
---@field chatcompletion BWChatCompletion # Resolves arguments for commands already visible to the local player.
---@field chatformat BWChatFormat # Parses trusted color tags in configured chat announcements.
---@field chatmentions BWChatMentions # Resolves chat mentions against the players currently on this client.
---@field chatsettings BWChatSettings # Archived local overrides for chat appearance and input helpers.
---@field chattyping BWChatTyping # Synchronizes custom chat visibility for the player model's typing gesture.
---@field commands BWCommands # Routes chat and console input to one handler per command file.
---@field cosmetics BWCosmetics # Server-managed body slots and their client-visible selections.
---@field cosmeticshop BWCosmeticShop # Authorizes private purchases, sales, outfit changes and player gifts.
---@field cppi BWCPPI # Adapts the BaseWars owner and permission checks to CPPI 1.3.
---@field database BWDatabase # Server owner of player profiles, SQLite transactions and their audit records.
---@field effectdamage BWEffectDamage # Applies player effects once per hit, including resisted BaseWars props.
---@field effects BWEffects # Server authority for permanent and timed player effects.
---@field electricinfo BWElectricInfo # Client power and upgrade labels.
---@field basecomputer BWBaseComputer # Server sessions for physical equipment terminals.
---@field defenses BWDefenses # Server combat checks shared by area devices and gas grenades.
---@field trapeffects BWTrapEffects # Predicted movement and weapon restrictions from traps.
---@field raidpulse BWRaidPulse # Server-side EMP and private equipment scan pulses during a raid.
---@field entityinfo BWEntityInfo # Camera-facing owner labels and optional status rows for targeted objects.
---@field escapemenu BWEscapeMenu # Owns the client pause popup and its temporary orbit camera.
---@field factionmanager BWFactionManager # Authoritative membership, invitations and reconnect reservations for this map.
---@field factions BWFactions # Public faction snapshots shared by the authoritative server and read-only clients.
---@field fadingdoors BWFadingDoors # Key bindings and temporary door opening.
---@field fire BWFire # Server damage and propagation from burning BaseWars structures.
---@field graphics BWGraphics # Personal graphics settings for BaseWars cameras, menus and optional effects.
---@field helmet BWHelmet # Tracks temporary head protection separately from saved cosmetics.
---@field hud BWHUD # Draws the local profile, vitals and active weapon's ammunition.
---@field killfeed BWKillFeed # Displays player, NPC and world deaths as individual HUD cards.
---@field loadout BWLoadout # Grants the shared spawn weapons and the player's group additions.
---@field mapzones BWMapZones # Shares height boundaries between server damage and local hazard feedback.
---@field media BWMedia # Validates direct and embedded links and authorizes playback controls on the server.
---@field menu BWMenuModule # Client-owned section registry and keyboard shortcuts for the common menu.
---@field modelinventory BWModelInventory # Owns durable Workshop receipts and the single worn player model per account.
---@field movement BWMovement # Handles predicted jumps, server movement settings and landing damage.
---@field notify BWNotify # Delivers private messages and manages the local notification stack.
---@field npc BWNextBots # Server factory and sound dispatch for active BaseWars NextBots.
---@field ownership BWOwnership # Tracks the server identity behind each spawned object independently of factions.
---@field pickups BWPickups # Creates funded cash pickups and individual weapon cases on the server.
---@field playback BWPlayback # Client playback and television rendering for nearby equipment.
---@field playerconnections BWPlayerConnections # Replaces native join and leave lines with configured chat announcements.
---@field playerdata BWPlayerData # Read-only client cache for fields sent by the server.
---@field playtime BWPlayTime # Credits online seconds to the active player profile.
---@field promocodes BWPromoCodes # Validates promo rewards and processes player claims and admin requests.
---@field propactivity BWPropActivity # Tracks physical props and recent building activity for server diagnostics.
---@field propghosting BWPropGhosting # Prevents Physics Gun assemblies from pushing players or other props.
---@field prophealth BWPropHealth # Shares model settings between spawn restrictions, previews and server damage.
---@field proppermissions BWPropPermissions|BWPropMenu # Server prop permissions or client sharing menu in the current realm.
---@field propprotection BWPropProtection # Permission bits and server policy shared by Sandbox, CPPI and the Q menu.
---@field propshadows BWPropShadows # Local shadow overrides limited to networked physics props.
---@field raids BWRaids # Server authority for combat between two fixed rosters and their property.
---@field raidscanner BWRaidScanner # Private faction intelligence and validated requests from F4 or addons.
---@field referrals BWReferrals # Tracks invitation progress and awards both participants on completion.
---@field refunds BWRefunds # Tracks paid shop items and settles lost property once per receipt.
---@field renderbudget BWRenderBudget # Shared client visibility and sampling rules for camera-facing labels.
---@field reputation BWReputation # Resolves public reputation rules identically for server rewards and client displays.
---@field requeststats BWRequestStats # Bounded server-side counters for incoming BaseWars traffic.
---@field shop BWShop # Shares purchase requirements between the Q menu and server commands.
---@field skillbuild BWSkillBuild # Structural attacks, reinforcement and paid field repairs.
---@field skillcombat BWSkillCombat # Player attacks, movement triggers and short-lived offensive effects.
---@field skilldefense BWSkillDefense # Resolves conditional defenses and post-hit recovery.
---@field skillmove BWSkillMove # Predicted air jumps and private technique status for F4.
---@field skillstate BWSkillState # Authoritative learned ranks, equipped techniques and persistent timers.
---@field skilltree BWSkillTree # Shared catalog, prerequisite graph and point calculations.
---@field skillvitals BWSkillVitals # Resolves spawn bonuses, out-of-combat recovery and kill rewards.
---@field spawnmenu BWSpawnMenu # Filters Sandbox creation tabs, search results and Tool Gun entries.
---@field spawnpoint BWSpawnPoint # Reserves a personal powered pad for one ordinary death.
---@field spawnprotection BWSpawnProtection # Blocks damage for eligible lives until the configured time or an exit condition.
---@field spawnrestrictions BWSpawnRestrictions # Shares role permissions between the Q menu and Sandbox action checks.
---@field thirdview BWThirdView # Owns the local shoulder camera, its controls and the projected crosshair.
---@field upgrades BWUpgrades # Common pricing and payment for targeted and nearby upgrades.
---@field weaponbin BWWeaponBin # Binds each one-time menu to its source and original case objects.
---@field weaponfactory BWFactoryServer # Authorizes private recipe selections and reserves one paid order per factory.
---@field workshopmodels BWWorkshopModels # Shares verified player models and coordinates client downloads.

---@class BWLoader # Persistent state shared by all autoloaded folders in this realm.
---@field Files table<string, BWLoaderFile> # Discovered scripts keyed by path relative to the gamemode directory.
---@field Modules BWModuleRegistry # Active modules keyed by filename ID without the realm prefix or extension.
---@field Fonts table<string, table[]> # Client font names grouped by configuration key and display scale.
---@field fontCache table<string, boolean> # Registered resource paths on the server or font names on the client.
---@field fontConfig? table # Last font configuration processed in this realm, absent before startup.
---@field localizationCache? table<string, boolean> # Translation paths already registered for download. Absent on the client.
---@field order BWModule[] # Active modules in startup order for reverse shutdown.
---@field generation integer # Last activation number assigned to a module in this realm.
---@field base table # Shared methods retained by existing module instances across refreshes.
---@field started? boolean # True after the initial scan has finished. Unset before startup.
local loader = BW.Loader or { Files = {}, Modules = {}, order = {}, generation = 0, base = {} }
BW.Loader = loader
local active = loader.Modules
loader.Fonts = loader.Fonts or {}
loader.fontCache = loader.fontCache or {}

--- Reuses identical faces across UI groups, display scales and applied chat settings. Client only.
---@param spec table # Configured font group with a Windows family name and a mounted font file.
---@param weight number # Configured stroke weight.
---@param size number # Font height in pixels.
---@return string name # Registered surface font name for this combination.
function loader.RegisterFont(spec, weight, size)
    local family = system.IsWindows() and spec.Family or spec.File:match("[^/]+$")
    local name = "BW." .. family .. "." .. weight .. "." .. size
    if not loader.fontCache[name] then
        surface.CreateFont(name, {
            font = family, size = size, weight = weight,
            extended = true, antialias = true
        })
        loader.fontCache[name] = true
    end
    return name
end

--- Distributes font files and resolves client text styles before any panel or module loads. Returns nothing.
local function loadFonts()
    local cache, groups = loader.fontCache, {}
    for group, spec in pairs(BW.Config.Fonts) do
        if SERVER then
            if not cache[spec.File] then
                resource.AddFile(spec.File)
                cache[spec.File] = true
            end
        else
            local styles = {}
            for i, scale in ipairs(spec.Scales) do
                ---@type table<string, string|number> # Numeric scale and registered font names by text role.
                local style = { Scale = scale }
                for role, face in pairs(spec.Styles) do
                    local size = math.max(8, math.floor(face.Size * scale + 0.5))
                    style[role] = loader.RegisterFont(spec, face.Weight, size)
                end
                styles[i] = style
            end
            groups[group] = styles
        end
    end
    loader.Fonts = groups
end

--- Registers only BaseWars translations from the shared localization directory. Server only. Returns nothing.
local function loadLocalization()
    local root = "resource/localization/"
    local _, locales = file.Find(root .. "*", "GAME")
    loader.localizationCache = loader.localizationCache or {}
    BW.LocaleFiles = {}

    for _, locale in ipairs(locales or {}) do
        local path = root .. locale .. "/basewars.properties"
        if file.Exists(path, "GAME") then
            BW.LocaleFiles[locale:lower()] = path
            if not loader.localizationCache[path] then
                resource.AddFile(path)
                loader.localizationCache[path] = true
            end
        end
    end
end

---@class BWModule # One module instance in the current realm, managed by the BaseWars loader.
---@field ID string # Registry key derived from the filename without its realm prefix or extension.
---@field File string # Source path relative to the gamemode directory.
---@field Name string # Required display name for startup logs. Must contain a non-whitespace character.
---@field Author string # Required author credit for startup logs. Must contain a non-whitespace character.
---@field Dependencies string[] # Required module IDs in this realm. Defaults to an empty list.
---@field State table # Mutable data retained when the same file reloads. Initially empty.
---@field Init? fun(self: BWModule) # Runs after dependencies start. Omit for modules with no startup work.
---@field Shutdown? fun(self: BWModule) # Releases custom resources before cleanup, including after a failed Init.
---@field _generation integer # Activation number used to distinguish timers across restarts.
---@field _hooks? table<string, string> # Active hook identifiers by event name. Cleared on shutdown.
---@field _timers? table<string, boolean> # Set of owned engine timer IDs. Cleared on shutdown.
local Module = loader.base
Module.__index = Module

--- Registers one handler per event until shutdown. Shared. Returns nothing.
---@param event string # Hook event name. Registering the same event again replaces its handler.
---@param callback function # Receives the module and event arguments. Its return values pass through to GMod.
function Module:Hook(event, callback)
    assert(self._hooks, "Register hooks in Init or later")
    assert(type(callback) == "function", "Expected a hook callback")

    local id = "BW.Module." .. self.ID .. "." .. event
    self._hooks[event] = id
    hook.Add(event, id, function(...)
        return callback(self, ...)
    end)
end

--- Creates a named timer owned by this module. Shared.
---@param name string # Timer name scoped to this module and activation.
---@param delay number # Time in seconds between callbacks.
---@param repetitions integer # Number of callbacks to run. Zero repeats until removal.
---@param callback fun(module: BWModule) # Receives the owning module on each tick of this timer.
---@return string id # Unique engine identifier accepted by timer.Remove and timer.Exists.
function Module:Timer(name, delay, repetitions, callback)
    local timers = assert(self._timers, "Create timers in Init or later")
    assert(type(callback) == "function", "Expected a timer callback")

    -- GMod defers timer removal, so a replacement needs a different ID.
    local id = "BW.Module." .. self.ID .. "." .. self._generation .. "." .. name
    timers[id] = true
    timer.Create(id, delay, repetitions, function()
        if self._timers ~= timers then return end
        -- A one-shot callback can immediately schedule its successor under the same name.
        if repetitions == 1 then timers[id] = nil end
        callback(self)
    end)

    return id
end

---@param filename string # Source filename to include in error logs.
---@param phase string # Lifecycle step being executed.
---@param callback function # Module code to execute with error reporting.
---@param ... any # Arguments forwarded to the callback.
---@return boolean ok # True if the callback completed without raising a Lua error.
---@return any ... # Callback results on success, or the error handler's result on failure.
local function run(filename, phase, callback, ...)
    return xpcall(callback, function(err)
        log.error(tag, filename, phase, tostring(err))
    end, ...)
end

--- Stops the module even if custom cleanup raises an error. Returns nothing.
---@param mod BWModule # Active or partially initialized module whose resources must be released.
local function stop(mod)
    if mod.Shutdown then run(mod.File, "Shutdown", mod.Shutdown, mod) end
    for event, id in pairs(mod._hooks) do hook.Remove(event, id) end
    for id in pairs(mod._timers) do timer.Remove(id) end
    mod._hooks, mod._timers = nil, nil
    active[mod.ID] = nil
end

---@param mod BWModule # Validated module awaiting activation in this realm.
---@return boolean started # False if a dependency is inactive or Init raised an error.
local function start(mod)
    for _, dependency in ipairs(mod.Dependencies) do
        if not active[dependency] then
            log.warn(tag, mod.File, "skipped, inactive dependency:", dependency)
            return false
        end
    end

    loader.generation = loader.generation + 1
    mod._generation = loader.generation
    mod._hooks, mod._timers = {}, {}
    active[mod.ID] = mod

    if mod.Init and not run(mod.File, "Init", mod.Init, mod) then
        stop(mod)
        return false
    end

    return true
end

local environment = { __index = _G }

---@class BWLoaderFile # Cached information for one discovered Lua file.
---@field file string # Path relative to the gamemode directory, including the folder.
---@field id string # Filename stem used to resolve dependencies.
---@field prefix string # Realm prefix without its trailing underscore.
---@field isModule boolean # True for module definitions with a managed lifecycle.
---@field owner? string # Module that consumes this folder's handlers, absent for standalone scripts.
---@field handler? function # Last successfully compiled handler, absent outside its execution realm.
---@field config? table # Configuration used to bind this handler, absent before discovery.
---@field stamp? number # Last observed file modification time in Unix seconds.
---@field signature? string|number # Source checksum, or the timestamp when the source cannot be read.
---@field module? BWModule # Last valid definition, retained if the next definition fails.
---@field elapsed number # Seconds spent loading this file during the current scan.

---@param entry BWLoaderFile # Source record whose previous definition may hold persistent state.
---@return BWModule? module # Validated definition, or nil after an ordinary script runs.
local function execute(entry)
    local chunk = CompileFile(directory .. entry.file)
    assert(type(chunk) == "function", "Compilation failed")

    if entry.owner then
        local handler = chunk()
        assert(type(handler) == "function", "Expected a file returning a handler function")
        entry.handler = handler
        return
    end
    if not entry.isModule then
        chunk()
        return
    end

    -- A private environment supports "local MODULE = MODULE" without touching _G.
    local mod = setmetatable({ Dependencies = {} }, Module)
    setfenv(chunk, setmetatable({ MODULE = mod }, environment))
    chunk()

    assert(type(mod.Name) == "string" and mod.Name:find("%S"), "MODULE.Name must be a non-blank string")
    assert(type(mod.Author) == "string" and mod.Author:find("%S"), "MODULE.Author must be a non-blank string")
    assert(mod.Init == nil or type(mod.Init) == "function", "Invalid Init")
    assert(mod.Shutdown == nil or type(mod.Shutdown) == "function", "Invalid Shutdown")
    assert(type(mod.Dependencies) == "table", "Dependencies must be an array of module IDs")

    local count = 0
    for _ in pairs(mod.Dependencies) do count = count + 1 end
    for i = 1, count do
        local id = mod.Dependencies[i]
        assert(type(id) == "string" and id:match("^[a-z0-9_%-]+$"), "Invalid dependency at index " .. i)
    end

    mod.ID, mod.File = entry.id, entry.file
    mod.State = entry.module and entry.module.State or {}
    return mod
end

---@param entry BWLoaderFile # Cached source record to compare with the current file.
---@param force boolean # Check the contents even when the timestamp is unchanged.
---@param now number # Current Unix time in seconds, shared across this scan.
---@return boolean changed # True when a new source revision was seen, including a failed edit.
local function update(entry, force, now)
    local path = directory .. entry.file
    local stamp = file.Time(path, "LUA")
    entry.elapsed = 0
    -- Timestamps have second precision. Recheck recent saves and native refreshes.
    if not force and stamp == entry.stamp and stamp < now - 1 then return false end

    entry.stamp = stamp
    local source = file.Read(path, "LUA")
    local signature = source and util.CRC(source) or stamp
    if entry.signature == signature then return false end
    entry.signature = signature

    local started = SysTime()
    local ok, mod = run(entry.file, "Load", execute, entry)
    if not ok then
        if entry.module then
            log.warn(tag, entry.file, "keeping the previous definition")
        end
        return true
    end

    entry.module = mod
    entry.elapsed = SysTime() - started
    if not entry.isModule then
        log.debug(tag, string.format("Loaded %s in %.3f ms", entry.file, entry.elapsed * 1000))
    end

    return true
end

---@class BWLoaderFolder # One directory scanned directly under the gamemode root.
---@field path string # Lowercase directory path relative to gamemode/.
---@field first? string[] # Filenames to execute in order before the rest of the folder. Defaults to no priorities.
---@field modules? boolean # True enables the module lifecycle. Ordinary scripts are the default.
---@field owner? string # Restart this module when a handler is added, edited, removed or reconfigured.

---@param folder BWLoaderFolder # Folder descriptor determining the execution mode.
---@param filename string # Filename including its realm prefix.
---@return BWLoaderFile entry # Cached record for this file, including its realm and execution mode.
local function discover(folder, filename)
    local path = folder.path .. "/" .. filename
    local entry = loader.Files[path]
    if entry then return entry end

    local prefix, id = filename:match("^([a-z][a-z])_([a-z0-9_%-]+)%.lua$")
    entry = { file = path, id = id, prefix = prefix, isModule = folder.modules == true, elapsed = 0 }
    entry.owner = folder.owner
    loader.Files[path] = entry
    if SERVER and (prefix == "cl" or prefix == "sh") then
        AddCSLuaFile(directory .. path)
    elseif prefix ~= "cl" and prefix ~= "sh" and prefix ~= "sv" then
        log.warn(tag, "Ignoring invalid filename:", path)
    end
    return entry
end

---@param force boolean # Check contents even for files with unchanged timestamps.
---@return string[] modules # Relative paths of module definitions visible in this realm.
---@return boolean changed # True when the loader must apply new or removed files.
---@return table<string, boolean> dirty # Modules whose handler registrations need rebuilding.
local function scan(force)
    local now = os.time()
    ---@type BWLoaderFolder[] # Current folder order and priorities, including configuration edits.
    local folders = BW.Config.Loader.Folders
    local seen, modules, dirty = {}, {}, {}
    local changed = not loader.started

    --- Registers a visible script for this scan. Returns nothing.
    ---@param entry BWLoaderFile # File whose realm determines whether it should execute.
    local function process(entry)
        if seen[entry.file] then return end
        seen[entry.file] = true
        -- The server needs client handler names for routing, but never executes their files.
        if entry.owner and entry.config ~= BW.Config then
            entry.config = BW.Config
            dirty[entry.owner] = true
        end
        if entry.prefix ~= "sh" and entry.prefix ~= realm then return end
        if entry.isModule then modules[#modules + 1] = entry.file end
        if update(entry, force, now) then
            changed = true
            if entry.owner then dirty[entry.owner] = true end
        end
    end

    --- Applies explicit priorities before the usual shared and realm-specific groups. Returns nothing.
    ---@param folder BWLoaderFolder # Directory selected for this phase of the scan.
    local function scanFolder(folder)
        local files = file.Find(directory .. folder.path .. "/*.lua", "LUA") or {}
        if folder.first then
            local available = {}
            for _, filename in ipairs(files) do available[filename] = true end
            for _, filename in ipairs(folder.first) do
                if available[filename] then process(discover(folder, filename)) end
            end
        end

        local specific = {}
        for _, filename in ipairs(files) do
            local entry = discover(folder, filename)
            if entry.prefix == realm then
                specific[#specific + 1] = entry
            else
                process(entry)
            end
        end
        for _, entry in ipairs(specific) do process(entry) end
    end

    -- Module definitions can already reference scripts from every ordinary folder.
    for _, folder in ipairs(folders) do
        if not folder.modules then scanFolder(folder) end
    end
    for _, folder in ipairs(folders) do
        if folder.modules then scanFolder(folder) end
    end

    for path, entry in pairs(loader.Files) do
        if not seen[path] then
            loader.Files[path] = nil
            if entry.owner then dirty[entry.owner] = true end
            if entry.module then changed = true end
        end
    end

    return modules, changed or next(dirty) ~= nil, dirty
end

---@param files string[] # Module paths in deterministic folder and filename order.
---@param dirty table<string, boolean> # Handler owners that must restart even when their module file is unchanged.
---@return BWLoaderFile[] order # Valid definitions ordered with dependencies before their consumers.
---@return table<string, boolean> keep # IDs mapped to true can remain active without restarting.
---@return integer total # Number of files in this realm, including invalid or blocked definitions.
local function resolve(files, dirty)
    local candidates, ids = {}, {}
    for _, path in ipairs(files) do
        local entry = loader.Files[path]
        local id = entry.id
        ids[#ids + 1] = id
        if candidates[id] == nil then
            candidates[id] = entry
        elseif candidates[id] then
            log.error(tag, "Duplicate ID", id, "in", candidates[id].file, "and", path)
            candidates[id] = false
        end
    end

    local order, keep, valid = {}, {}, {}
    local stack, visiting = {}, {}

    ---@param id string # Module ID to resolve together with its transitive dependencies.
    ---@return boolean ready # True if the module and its dependencies can be started in this realm.
    local function visit(id)
        if valid[id] ~= nil then return valid[id] end
        local entry = candidates[id]
        if not entry or not entry.module then return false end

        if visiting[id] then
            local cycle = table.concat(stack, " -> ", visiting[id])
            log.error(tag, "Dependency cycle:", cycle .. " -> " .. id)
            return false
        end

        stack[#stack + 1] = id
        visiting[id] = #stack

        local mod = entry.module
        local unchanged = active[id] == mod and not dirty[id]
        local ready = true
        for _, dependency in ipairs(mod.Dependencies) do
            if not visit(dependency) then
                if candidates[dependency] == nil then
                    log.error(tag, string.format(
                        "Cannot start %s. Missing dependency '%s'. Check %s_%s.lua or sh_%s.lua in the module folders.",
                        mod.File, dependency, realm, dependency, dependency))
                else
                    log.warn(tag, mod.File, "blocked by:", dependency)
                end
                ready = false
                break
            end
            if not keep[dependency] then unchanged = false end
        end

        stack[#stack] = nil
        visiting[id] = nil
        valid[id] = ready
        if ready then
            keep[id] = unchanged
            order[#order + 1] = entry
        end
        return ready
    end

    for _, id in ipairs(ids) do visit(id) end
    return order, keep, #ids
end

--- Stops dependents before their dependencies. Returns nothing.
---@param keep table<string, boolean> # IDs to leave running during reverse-order shutdown.
local function unload(keep)
    for i = #loader.order, 1, -1 do
        local mod = loader.order[i]
        if not keep[mod.ID] then
            stop(mod)
            log.debug(tag, "Stopped", mod.File)
        end
    end
    loader.order = {}
end

--- Applies the current set of module definitions in dependency order.
---@param force boolean # Request a content check after startup or a native Auto Refresh event.
---@return boolean changed # True when the scan required a reload, false on an unchanged pass.
local function refresh(force)
    local started = SysTime()
    if SERVER and force then
        run("sh_loader.lua", "Localization", loadLocalization)
    end
    if loader.fontConfig ~= BW.Config.Fonts then
        loader.fontConfig = BW.Config.Fonts
        run("sh_config.lua", "Fonts", loadFonts)
    end
    local files, changed, dirty = scan(force)
    if not changed then return false end

    local order, keep, total = resolve(files, dirty)
    unload(keep)

    local initialized = 0
    for _, entry in ipairs(order) do
        local mod = entry.module
        local begin = SysTime()
        if mod and (keep[mod.ID] or start(mod)) then
            loader.order[#loader.order + 1] = mod
            if not keep[mod.ID] then
                local elapsed = (SysTime() - begin + entry.elapsed) * 1000
                log.success(tag, string.format("Started %s by %s (%s) in %.3f ms",
                    mod.Name, mod.Author, mod.File, elapsed))
                initialized = initialized + 1
            end
        end
    end

    local count = #loader.order
    local action = loader.started and "Refresh" or "Load"
    loader.started = true
    log.info(tag, string.format("%s: %d active, %d started, %d skipped in %.3f ms",
        action, count, initialized, total - count, (SysTime() - started) * 1000))
    return true
end

local watchID = "BW.Loader.Watch"
local refreshID = "BW.Loader.Refresh"

--- Cancels both pending and periodic file checks. Returns nothing.
local function stopWatching()
    timer.Remove(watchID)
    timer.Remove(refreshID)
    if CLIENT then hook.Remove("InitPostEntity", watchID) end
end

--- Starts the debug watcher on the listen host only. Returns nothing.
local function watchLocalFiles()
    if not BW.Config.Debug then return end
    if SERVER then
        if game.IsDedicated() then return end
    else
        local ply = LocalPlayer()
        if not IsValid(ply) or not ply:IsListenServerHost() then return end
    end

    -- Keep checking recent saves at one-second resolution. Native refreshes restart this
    -- window immediately, even when the fallback poll for dynamic files has backed off.
    local quiet, skip = 0, 0
    timer.Create(watchID, 1, 0, function()
        if not BW.Config.Debug then
            stopWatching()
            return
        end
        if skip > 0 then
            skip = skip - 1
            return
        end
        if refresh(false) then
            quiet = 0
        else
            quiet = quiet + 1
            if quiet >= 5 then skip = 3 end
        end
    end)
end

--- Applies the current debug setting after a configuration reload. Returns nothing.
local function configureWatch()
    if not BW.Config.Debug then
        stopWatching()
        return
    end
    if CLIENT then hook.Add("InitPostEntity", watchID, watchLocalFiles) end
    watchLocalFiles()
end

hook.Add("OnReloaded", refreshID, function()
    configureWatch()
    if not BW.Config.Debug then
        refresh(true)
        return
    end

    -- One save can trigger several OnReloaded calls.
    timer.Create(refreshID, 0.1, 1, function()
        if BW.Config.Debug then refresh(true) end
    end)
end)

hook.Add("ShutDown", "BW.Loader.Unload", function()
    stopWatching()
    unload({})
end)

refresh(true)
configureWatch()
