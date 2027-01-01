-- BaseWars configuration
-- Find a bracketed code, then press F3 to jump from this index to its section.
--
-- Settings (BW.Config)
-- [HLP] Shop helpers                Item constructors and shared model scale
-- [S01] Server and loading          Debug, Loader, ServerLogs, AntiLag
-- [S02] Administration              Admin, Roles, Commands
-- [S03] Maps and players            MapCleanup, MapZones, Movement, Loadout, SpawnProtection
-- [S04] Building and props          SpawnMenu, CPPI, PropProtection, PropPhysics, FadingDoor, Blowtorch
-- [S05] Economy and leveling        Economy, Progression, Skills, Rewards
-- [S06] Achievements
-- [S07] Factions and raids          Factions, Raids, RaidPulse, CombatKarma, Reputation
-- [S08] Equipment and production    Equipment, Printing, Computer, WeaponFactory, BoosterFactory
-- [S09] Combat and consumables      Fire, C4, Gas, Supplies, Boosters, Effects
-- [S10] Shop catalog                Shop
-- [S11] Player appearance           WorkshopModels, Cosmetics
-- [S12] Communication               ChatBox, VoiceChat, Media, PlayerConnections, Adverts, Links
-- [S13] Menus and HUD               Menu, EscapeMenu, Scoreboard, HUD, DeathScreen, NameTag, EntityInfo,
--                                   EntityHalo, ThirdPerson, Notify
-- [S14] Graphics and theme          Graphics, Fonts, Palette, Colors
-- [S15] Data storage                Database
-- [NET] Network counters            AntiLag.Network.Channels
--
-- Shop categories (BW.Config.Shop.Categories)
-- [Q01] Generators                 [Q02] Printers                   [Q03] Base equipment
-- [Q04] Machines and logistics     [Q05] Defenses and traps         [Q06] Raid devices
-- [Q07] Turrets                    [Q08] Weapons                    [Q09] Supplies and boosters
--
-- Player-facing text (BW.Config.Text)
-- [T01] Server and loading          AntiLag
-- [T02] Administration              Admin, Commands
-- [T03] Maps and players            MapZones
-- [T04] Building and props          SpawnMenu, BuildTools, PropProtection
-- [T05] Economy and leveling        Numbers, Payday, MoneyLost, Donations, LevelUp, Skills, Rewards
-- [T06] Achievements
-- [T07] Factions and raids          Factions, Raids, Reputation
-- [T08] Equipment and production    Equipment, Entities, Storage, Printer, Machines, Computer, WeaponFactory,
--                                   BoosterFactory
-- [T09] Combat and consumables      Weapons, Supplies, Boosters
-- [T10] Shop catalog                Shop
-- [T11] Player appearance           WorkshopModels, Cosmetics
-- [T12] Communication               ChatBox, Media, PlayerConnections, Adverts, Links
-- [T13] Menus and HUD               Menu, Dashboard, EscapeMenu, Scoreboard, HUD, EntityInfo, KillFeed,
--                                   DeathScreen, Notify
-- [T14] Graphics and theme          Graphics

-- #region [HLP] Shop helpers
-- Use the entity class as the shop ID, paid receipt key and timed effect source.
local function booster(class, price, level)
    return {
        ID = class, Class = class, Model = "models/props_lab/jar01b.mdl",
        Price = price, Level = level, Limit = 5, FreezeOnPurchase = false
    }
end

-- Unpowered raid devices carry one charge. The remaining machines use the normal grid and upgrades.
local function machine(id, model, price, level, watts, health, limit, settings)
    local class = "bw_" .. id
    return {
        ID = class, Class = class, Model = "models/" .. model .. ".mdl", Price = price, Level = level,
        InitialHealth = health, PowerUsage = watts, Limit = limit, Machine = settings
    }
end

local antiScanScale = 1.45

-- The helmet model ships without a physics mesh. Other supplies use their own collision models.
local function supply(id, model, price, level, scale)
    local class = "bw_supply_" .. id
    return {
        ID = class, Class = class, Model = "models/" .. model .. ".mdl", Price = price, Level = level,
        Supply = id, ModelScale = scale, BoxPhysics = id == "helmet", FreezeOnPurchase = false
    }
end

-- Both the shop and the scripted entity use the same model and electrical ratings.
local function generator(id, model, price, level, watts, radius, health, role)
    local class = "bw_generator_" .. id
    return {
        ID = class, Class = class, Model = "models/" .. model .. ".mdl",
        Price = price, Level = level, Role = role,
        PowerOutput = watts, PowerRadius = radius, InitialHealth = health
    }
end

-- Quote each of the five equipment levels from the original ratings, without compounding rounding.
local stackPercent = { 100, 108, 120, 136, 156 }
local function printer(id, price, level, health, watts, amount, seconds, color, material, role)
    local class = "bw_printer_" .. id
    local levels = {}
    for i = 0, 4 do
        local factor = 100 - i * 5
        --- Each upgrade uses the stack schedule and cuts time and power by 5% of base.
        levels[i + 1] = {
            Amount = math.floor(amount * stackPercent[i + 1] / 100 + 0.5),
            Seconds = math.max(1, math.floor(seconds * factor / 100 + 0.5)),
            Watts = math.max(1, math.floor(watts * factor / 100 + 0.5))
        }
    end
    return {
        ID = class, Class = class, Model = "models/props_c17/consolebox03a.mdl",
        Price = price, Level = level, Role = role, InitialHealth = health, PowerUsage = watts,
        Limit = id == "copper" and 1 or nil,
        --- Both the shop preview and the physical printer use this finish and these production rates.
        Printer = { Color = color, Material = material, Levels = levels, Lucky = id == "lucky" }
    }
end

-- Interpolate the five upgrade steps between the catalog ratings. Round damage down so the AR2
-- keeps its original 8/8/9/9/10 progression and round deadlines to hundredths of a second.
local function turret(id, price, level, limit, model, first, last, role)
    local class = "bw_turret_" .. id
    local levels = {}
    for i = 0, 4 do
        local t = i / 4
        levels[i + 1] = {
            Range = first.Range + (last.Range - first.Range) * t,
            Damage = math.floor(first.Damage + (last.Damage - first.Damage) * t),
            LockTime = math.floor((first.LockTime + (last.LockTime - first.LockTime) * t) * 100 + 0.5) / 100,
            Interval = math.floor((first.Interval + (last.Interval - first.Interval) * t) * 100 + 0.5) / 100,
            Cost = type(first.Cost) == "number" and first.Cost or first.Cost[i + 1]
        }
    end
    return {
        ID = class, Class = class, Model = "models/props_c17/trappropeller_engine.mdl",
        Price = price, Level = level, Role = role, Limit = limit,
        PowerUsage = 25, InitialHealth = 250,
        --- The shop previews the weapon while physics and placement always use the same engine.
        Turret = { Kind = id, Model = "models/" .. model .. ".mdl", Capacity = 100, Levels = levels }
    }
end
-- #endregion

-- The localization loader derives the phrase key from the path of each marked field.
local localized = true

BW.Config = {
    -- #region [S01] Server and loading
    --- Enables local file checks on the listen server and its host client.
    --- When disabled, the loader relies on GMod's Auto Refresh events.
    Debug = true,

    --- Controls which scripts load automatically after the config and logger are ready.
    Loader = {
        --- Paths are relative to the gamemode directory. List folders before their consumers.
        --- Use first = { "sh_base.lua", "cl_theme.lua" } to run selected files in order.
        --- Folders with modules = true load last and start modules in dependency order.
        Folders = {
            { path = "vgui",     first = { "cl_menu.lua" } }, -- Load shared page controls before their consumers.
            { path = "commands", owner = "commands" },
            { path = "commands/admin", owner = "admincommands" },
            { path = "modules",  modules = true }
        }
    },

    --- Writes successful player actions to the server console through BW.Log, independently of database history.
    ServerLogs = {
        ShopPurchases = true, -- Include the catalog ID and the exact price after payment.
        PropSpawns = false    -- Include the model and position of each Sandbox prop, including duplicates.
    },

    --- Measure server load and protect construction without changing existing property.
    AntiLag = {
        Enabled = true,
        Message = "bw_Performance", -- Private server-to-admin snapshots requested through the command router.
        RefreshInterval = 3, -- Seconds while the tab is visible. Zero switches to manual refresh. Respects the command cooldown.

        --- Observe inbound BaseWars requests without changing any handler's permissions or rate limits.
        Network = {
            Enabled = true,
            FloodPerSecond = 40, -- At least this many non-service messages in each of three consecutive seconds.
            Invalid = 10, -- Malformed messages in the last five completed seconds.
            Commands = 30, -- Registered command attempts in five seconds, including F4 forms.
            Limited = 20, -- Requests rejected by an existing rate limit in five seconds.
            CriticalMultiplier = 3, -- A multiple of the corresponding warning threshold.
            NoticeInterval = 30 -- Minimum seconds between staff alerts about the same player.
        },

        --- Compare completed ticks with the engine target once per real second.
        --- Thresholds descend from warning to critical. A single stall counts as one sample.
        Monitor = {
            Warmup = 5, -- Seconds to skip after map initialization, cleanup or Lua refresh.
            WarningRatio = 0.95,
            HighRatio = 0.80,
            CriticalRatio = 0.60,
            TriggerSamples = 3, -- Consecutive samples below each threshold before escalating.
            RecoverySamples = 10 -- Consecutive samples above a threshold before relaxing its limit.
        },

        --- Limit each player's Sandbox requests in a rolling second. Shop purchases keep their own checks.
        Spawn = {
            Enabled = true,
            NoticeInterval = 5, -- Seconds between private warnings across all four budgets.
            HighScale = 0.5, -- Fractions of the regular rates, rounded down with a minimum of one.
            CriticalScale = 0.25,
            --- Props have a separate allowance. Ragdolls, effects, vehicles, NPCs, SWEPs and SENTs share Entities.
            --- Constraints cover weld, axis and no-collide. Tools cover buttons, lamps, lights, cameras and duplication.
            PerSecond = { Props = 5, Entities = 3, Constraints = 8, Tools = 5 }
        },

        --- Use the shared map clock for client cleanup. Set either interval to zero to disable it.
        Cleanup = {
            DecalInterval = 300, -- Seconds between clearing temporary decals.
            SoundInterval = 900 -- Seconds between sound resets. This also cuts off ordinary playing sounds.
        }
    },
    -- #endregion

    -- #region [S02] Administration
    --- Disable Enabled to return all group decisions to GMod and stop enforcing BaseWars bans.
    Admin = {
        Enabled = true,
        Menu = true, -- Hide only the F4 category when false.
        SyncUserGroup = true, -- Mirror the single active role into GMod. Disable for external group managers.
        Autocomplete = true,
        MaxTargets = 16, -- Limit explicit #ID lists. The * selector resolves everyone on the server.
        MaxDuration = 315360000, -- Seconds. A year is 365 days. Bare numbers still mean minutes.
        --- Client display callbacks keyed by command Column. Declare the matching title in Text.Admin.Columns.
        PlayerColumns = {},
        --- Announce successful staff actions. Audience is all, staff or actor. Hidden names never leave the server.
        Announcements = {
            Enabled = true, Audience = "all", HideActor = false, HideTarget = false,
            --- Palette keys for both player names, the action phrase and validated command arguments.
            Colors = { Player = "Teal", Action = "Gray100", Argument = "Amber" },
            --- Set a command to false to suppress it independently of admin audit logging.
            Commands = { noclip = false, spectate = false, unspectate = false, who = false, warnings = false, announce = false }
        },
        Message = "bw_Admin",
        --- SteamID64 keys set to true have the same protected access as the listen host.
        Owners = {},
        --- Grant registered permissions to additional staff roles by default, independently of the role tree.
        --- Explicit permission overrides in F4 take priority. No role metadata or shop access is shared here.
        DefaultGrants = {
            --- Include both administrators in default moderation permissions.
            moderator = { admin = true, superadmin = true },
            --- Include superadmins in default administrative permissions.
            admin = { superadmin = true }
        },
        --- Control player pickup independently of prop protection and command-based freezing.
        Physgun = { Enabled = true, Freeze = true, Range = 1500 },
        --- Limit polls to one at a time. MaxOptions accepts 2–6 custom answers, excluding the question.
        Votes = { Seconds = 60, DefaultBanSeconds = 3600, MaxOptions = 6 },
        --- Limit one-shot game view requests per subject across all staff. Disable with Commands.screenshot.Enabled.
        Screenshot = {
            Message = "bw_AdminScreenshot",
            TargetCooldown = 60, -- Seconds before another request for the same player.
            Quality = 65 -- JPEG quality from 1 to 100. Oversized frames are rejected.
        },
        --- Batch frequent events and discard the oldest rows by age and approximate row budget.
        Logs = {
            RetentionDays = 7, MaxRows = 150000, BatchSize = 250, FlushSeconds = 2,
            --- Disable categories here to stop collecting them, including public chat.
            Categories = {
                admin = true, connections = true, kills = true, damage = true, chat = true,
                money = true, purchases = true, props = true, reports = true
            }
        },
        --- Restrict the give command and role loadouts to reviewed weapon classes.
        Weapons = {
            "weapon_pistol", "weapon_357", "weapon_smg1", "weapon_ar2", "weapon_shotgun",
            "weapon_crossbow", "weapon_crowbar", "weapon_stunstick", "weapon_physgun", "gmod_tool"
        },
        --- Add commands/admin/sv_<name>.lua returning a factory like sv_heal.lua, then add Text.Admin.Help[name].
        --- Use Console = true in the definition only if the handler accepts a server console or RCON caller.
        --- Text.Admin.Actions[name] is optional. User commands and definitions with Announce = false stay silent.
        --- Use Enabled, Provider (module ID), Suggest, Aliases, Multi, Column or Cooldown per canonical command.
        --- Multi accepts comma-separated #IDs in the first player argument, including in chat.
        Commands = {}
    },

    --- BaseWars resolves inherited fields before applying individual role overrides. Immunity protects peers.
    --- With administration disabled, keys match GetUserGroup. Shop.RoleParents overrides Inherits for purchases.
    --- PrefixIcon sets the chat and scoreboard badge using a built-in Silk path such as "icon16/star.png".
    --- Missing badges fall back to the user role. The scoreboard gives bots a computer icon.
    --- Prefix is optional chat text. PrefixColor accepts Color(255, 160, 70) or a key in Palette, then Colors.Menu.
    --- Nicknames use the team color regardless of the role.
    --- JoinSound plays once for everyone when a human with this exact role joins. Omit it or use "" for silence.
    --- Join sounds are not inherited. Use a non-looping WAV or MP3 relative to sound/, e.g. "basewars/arrival.mp3"
    --- for content/sound/basewars/arrival.mp3. JoinSoundVolume ranges from 0 to 1 and defaults to 0.6.
    --- ExtraWeapons adds classes to Loadout.Weapons on spawn, e.g. { "weapon_pistol" }.
    --- SpawnMenu overrides individual defaults, e.g. Tabs = { spawnlists = true, props = false } or
    --- Tools = { light = true, remover = false }. Set either list to true for all or false for none.
    --- DeathDrops overrides Economy.DeathDrops. Set Weapons or Money to false to disable that
    --- pickup, or use MoneyPercent = 15 to drop 15% above the protected balance. Respawn equipment is unchanged.
    --- Payday multiplies Money, Karma and Exp independently. Use 0 to disable a reward,
    --- 0.2 for one fifth, 1 for the base amount or 1.2 for 20% extra. Fractional karma
    --- gives a proportional chance of receiving one extra point.
    Roles = {
        --- Regular players use the standard loadout, death drops and rewards.
        ["user"] = {
            Immunity = 0,
            JoinSound = "",
            PrefixIcon = "icon16/user.png",
            Prefix = localized,
            PrefixColor = "Gray300",
            ExtraWeapons = {},
            DeathDrops = {}
        },

        --- VIPs keep the minimum coin bonus without accelerating cash or XP.
        ["vip"] = {
            Immunity = 10,
            Inherits = "user",
            JoinSound = "",
            PrefixIcon = "icon16/star.png",
            Prefix = localized,
            PrefixColor = "Gold",
            ExtraWeapons = {},
            DeathDrops = {},
            Payday = { Money = 1, Karma = 1, Exp = 1 }
        },

        --- Moderators inherit VIP shop access and payday bonuses unless overridden.
        ["moderator"] = {
            Immunity = 40,
            Prefix = localized,
            Inherits = "vip",
            JoinSound = "",
            PrefixIcon = "icon16/user_green.png"
        },

        --- Admins start with regular player benefits and their own administrative permissions.
        ["admin"] = {
            Immunity = 70,
            Prefix = localized,
            Inherits = "user",
            JoinSound = "buttons/combine_button7.wav",
            JoinSoundVolume = 0.6,
            PrefixIcon = "icon16/user_red.png",
            --- Keep the BaseWars tabs and add the stock Sandbox prop browser.
            SpawnMenu = {
                --- Allow physical props outside the curated list without unlocking other Sandbox categories.
                Tabs = { spawnlists = true }
            }
        },

        --- Superadmins independently inherit regular player benefits and can receive extra tools.
        ["superadmin"] = {
            Immunity = 100,
            Inherits = "user",
            JoinSound = "garrysmod/content_downloaded.wav",
            JoinSoundVolume = 0.6,
            PrefixIcon = "icon16/shield.png",
            Prefix = localized,
            PrefixColor = Color(150, 225, 60),
            ExtraWeapons = {},
            --- Keep the BaseWars tabs and add the stock Sandbox prop browser.
            SpawnMenu = {
                --- Allow physical props outside the curated list without unlocking other Sandbox categories.
                Tabs = { spawnlists = true },
                --- Grant or deny individual Tool Gun modes for this role.
                Tools = {}
            },
            DeathDrops = {}
        }
    },

    --- Each commands/sv_name.lua or commands/cl_name.lua returns a function(ply, args, fromChat).
    --- The same name is available in chat and the player's console. Use server files for gameplay.
    Commands = {
        ChatPrefix = "/",
        ConsolePrefix = "bw_",
        Message = "bw_ClientCommand", -- Server to the sender only, for client commands typed in chat.
        MinInterval = 0.1,            -- Minimum seconds between attempts across all commands per player.
        Cooldown = 0.5,               -- Seconds per player and command, shared across aliases and inputs.
        MaxBytes = 512,               -- Maximum argument length in bytes, including spaces and quotes.
        MaxArgs = 16,                 -- Maximum number of arguments accepted by any command.

        --- Valid duration tokens shown in chat. Players can also type a custom duration.
        DurationSuggestions = { "10m", "30m", "1h", "1d", "1w" },

        --- Optional settings by filename without its realm prefix. Omitted entries use the defaults.
        --- Aliases = { "tp" } adds both /tp and bw_tp. Roles = { "vip", "superadmin" } limits
        --- access to exact group names. Cooldown = 0 keeps only MinInterval. Use MinArgs and MaxArgs to
        --- restrict the argument count, e.g. MinArgs = 1, MaxArgs = 1 for exactly one argument.
        --- F4 uses Argument for a single field, otherwise a full argument line unless MaxArgs is zero.
        --- File commands keep their own feedback and never broadcast admin announcements.
        Options = {
            --- Accept only the catalog ID. Chat and Q menu purchases share the same cooldown.
            buy = { Cooldown = 0.5, MinArgs = 1, MaxArgs = 1, Argument = "product" },
            --- The C menu passes the clicked target, three coordinates and a quote checksum through the console.
            sell = { Cooldown = 0.5, MaxArgs = 0, ConsoleArgs = 5 },
            --- Chat and F4 always open an offer. Only the dialog sends its one-time ID through the console.
            sellall = { Cooldown = 0.1, MaxArgs = 0, ConsoleArgs = 1 },
            --- Upgrades only need the target and coordinates. Chat and F4 still take no arguments.
            upgrade = { Cooldown = 0.5, MaxArgs = 0, ConsoleArgs = 4 },
            --- Chat and F4 request a quote. Only the dialog returns a single offer ID.
            upgradeall = { Cooldown = 0.1, MaxArgs = 0, ConsoleArgs = 1 },
            --- One limit covers every faction action, including password attempts.
            faction = { Cooldown = 1, MaxArgs = 4 },
            --- Local outline preference, independent of the leader's settings.
            factionhalo = { MaxArgs = 0 },
            --- Free Workshop selection is reserved for administrators. Other players use their inventory.
            playermodel = {
                Cooldown = 1, MinArgs = 1, MaxArgs = 2,
                --- Gate chat, console and direct selection requests on the same active roles.
                Roles = { "admin", "superadmin" }
            },
            --- Match the camera's key debounce and reject extra input.
            thirdperson = { Cooldown = 0.15, MaxArgs = 0 },
            --- Drop only the currently held weapon. Never accept a class from the client.
            drop = { Cooldown = 1, MaxArgs = 0 },
            --- Require one explicit recipient and a positive whole amount for each coin transfer.
            givecoins = { Cooldown = 2, MinArgs = 2, MaxArgs = 2 },
            --- Transfer one unequipped item, or purchase a new copy only with the explicit buy argument.
            giftitem = { Cooldown = 2, MinArgs = 2, MaxArgs = 3 },
            --- Limit world pickups and immediate balance writes. Economy.MaxDropAmount caps each stack.
            dropmoney = { Cooldown = 2, MinArgs = 1, MaxArgs = 1, Argument = "number" }
        }
    },
    -- #endregion

    -- #region [S03] Maps and players
    --- Remove matching map entities at startup and after a map cleanup. Ignore objects spawned by players.
    MapCleanup = {
        Enabled = true,
        --- Use exact class names. Some maps also use func_door for lifts and gates.
        Classes = {
            func_door = true,
            func_door_rotating = true,
            prop_door_rotating = true,
            prop_physics = true,
            prop_physics_multiplayer = true,
            prop_physics_override = true
        },
        --- Lowercase map names can override individual classes or disable cleanup with Enabled = false.
        --- Numeric MapCreationIDs take priority over classes. True removes an entity and false keeps it.
        Maps = {
            -- gm_example = { Classes = { func_door = false }, MapCreationIDs = { [1300] = true, [1301] = false } }
        }
    },

    --- Warn players outside the safe height range and deal world damage based on the distance beyond it.
    MapZones = {
        Enabled = true,
        Interval = 1,    -- Seconds between damage checks.
        BaseDamage = 5,  -- Damage immediately outside either boundary.
        StepSize = 50,   -- Source units per full step beyond the boundary.
        StepDamage = 5,  -- Additional damage per full step.
        --- Show gas at MinZ using Colors.MapGas. These settings only affect the client visuals.
        Gas = {
            Enabled = true,
            DrawDistance = 2500, -- Vertical distance in Source units at which the surface fades out completely.
            TileSize = 1280,     -- Source units per repeat of the cloud texture.
            Speed = 16,          -- Horizontal drift in Source units per second.
            SurfaceAlpha = 190,  -- Opacity of the main cloud layer from 0 to 255.
            OverlayAlpha = 85,   -- Maximum screen tint from 0 to 255.
            FadeDepth = 100      -- Source units below MinZ for the tint to reach full strength.
        },
        --- Use lowercase map names. Unlisted maps have no limits. Omit either boundary to leave that side open.
        Maps = {
            --- Both endpoints are safe. Set DrawGas to false to keep damage and warnings without gas.
            rp_bangclaw = { MinZ = -450, MaxZ = 1500, DrawGas = true }
        }
    },

    --- Sets the player's pace and jump strength without changing map gravity.
    Movement = {
        --- Maximum speeds in Source units per second. SlowWalk uses +walk and Run uses +speed.
        Speeds = {
            SlowWalk = 125,
            Walk = 150,
            Run = 250,
            Ladder = 125
        },

        --- Crouched movement scales with walking speed. Transition times are in seconds.
        Crouch = {
            SpeedMultiplier = 0.5,
            DuckTime = 0.25,
            StandTime = 0.3
        },

        --- Initial upward velocity in Source units per second.
        JumpPower = 160,

        --- Hold jump to jump again on landing. Automatic jumps add no speed boost.
        BunnyHop = true,

        --- Landing damage scales with impact energy above SafeSpeed. Both speeds are in
        --- Source units per second. Faster impacts can exceed ReferenceDamage.
        FallDamage = {
            Enabled = true,
            SafeSpeed = 300,      -- Landings at or below this speed are harmless.
            ReferenceSpeed = 700, -- Must exceed SafeSpeed.
            ReferenceDamage = 75, -- Damage at ReferenceSpeed on solid ground.
            FloaterScale = 0.5    -- Damage multiplier for objects floating in water.
        }
    },

    --- Replaces the sandbox weapon set on normal spawns. Roles may grant additional weapons.
    Loadout = {
        Active = "hands", -- Selected for every role. Falls back to the first available weapon.

        --- Weapon class names in grant order. This list is shared by all players.
        Weapons = {
            "hands",
            "weapon_fists",
            "weapon_physgun",
            "weapon_physcannon",
            "gmod_camera",
            "gmod_tool"
        }
    },

    --- Blocks incoming damage after spawn. Each enabled condition also excludes players
    --- who already meet it at spawn. Spectators never receive protection.
    SpawnProtection = {
        Enabled = true,
        Duration = 0, -- Maximum seconds from spawn. Zero keeps protection until a condition ends it or the player dies.
        Material = "models/props_combine/com_shield001a", -- Empty string hides the effect without disabling protection.
        EndOnWeapon = true,   -- Ignore the initial loadout, including role weapons.
        EndOnFaction = true,  -- End protection on joining a faction.
        EndOnPurchase = true  -- Includes live shop items acquired through ownership transfers.
    },
    -- #endregion

    -- #region [S04] Building and props
    --- Limit the Q menu and its corresponding Sandbox actions.
    --- These defaults also apply to the listen host and groups missing from Roles.
    SpawnMenu = {
        --- Exact GetUserGroup names that can see the Sandbox Admin category under Utilities.
        --- Showing the category does not grant server permissions for Sandbox commands.
        AdminGroups = {
            superadmin = true,
            admin = true
        },

        --- Only tabs registered through the BaseWars API are visible by default. Roles can override each ID.
        --- props shows only PropModels. spawnlists opens Sandbox and allows any physical prop, including via console.
        --- Other stock tabs are weapons, entities, npcs, vehicles, postprocess, saves and dupes.
        --- Loading a dupe also requires the duplicator tool.
        --- Spawnlists contain non-prop models too. Enable ragdolls and effects separately if needed.
        Tabs = {},

        --- Allowed Props tab models in display order. Use lowercase paths with forward slashes.
        --- Health is the starting and maximum HP of each new copy. Omit it to use PropPhysics.DefaultHealth.
        --- Add Destructible = false or true to override the global setting for just that model.
        --- An empty list blocks all physical props for roles without access to Sandbox spawnlists.
        PropModels = {
            { Model = "models/props_borealis/borealis_door001a.mdl", Health = 190 },
            { Model = "models/props_borealis/bluebarrel001.mdl", Health = 65 },
            { Model = "models/props_building_details/storefront_template001a_bars.mdl" },
            { Model = "models/props_c17/oildrum001.mdl", Health = 115 },
            { Model = "models/props_c17/concrete_barrier001a.mdl", Health = 300 },
            { Model = "models/props_c17/display_cooler01a.mdl", Health = 120 },
            { Model = "models/props_c17/fence01a.mdl", Health = 110 },
            { Model = "models/props_c17/fence03a.mdl", Health = 135 },
            { Model = "models/props_c17/handrail04_medium.mdl", Health = 95 },
            { Model = "models/props_c17/door01_left.mdl", Health = 85 },
            { Model = "models/props_doors/door03_slotted_left.mdl", Health = 90 },
            { Model = "models/props_c17/door03_left.mdl", Health = 100 },
            { Model = "models/props_c17/furniturebathtub001a.mdl", Health = 175 },
            { Model = "models/props_c17/furniturecouch001a.mdl", Health = 70 },
            { Model = "models/props_c17/furniturecouch002a.mdl", Health = 80 },
            { Model = "models/props_c17/furnitureshelf001b.mdl", Health = 75 },
            { Model = "models/props_c17/furnitureshelf001a.mdl", Health = 60 },
            { Model = "models/props_c17/furniturewashingmachine001a.mdl", Health = 145 },
            { Model = "models/props/cs_militia/dryer.mdl", Health = 130 },
            { Model = "models/props_c17/furniturefridge001a.mdl", Health = 165 },
            { Model = "models/props_c17/furniturestove001a.mdl", Health = 155 },
            { Model = "models/props_c17/gravestone_coffinpiece001a.mdl", Health = 185 },
            { Model = "models/props_c17/gravestone_coffinpiece002a.mdl", Health = 170 },
            { Model = "models/props_junk/plasticcrate01a.mdl", Health = 40 },
            { Model = "models/props_combine/combine_barricade_short02a.mdl", Health = 280 },
            { Model = "models/props_c17/furniturechair001a.mdl", Health = 45 },
            { Model = "models/props_c17/furnituretable002a.mdl", Health = 55 },
            { Model = "models/props_interiors/vendingmachinesoda01a.mdl", Health = 195 },
            { Model = "models/props_interiors/vendingmachinesoda01a_door.mdl", Health = 105 },
            { Model = "models/props_lab/blastdoor001a.mdl", Health = 330 },
            { Model = "models/props_lab/blastdoor001c.mdl", Health = 350 },
            { Model = "models/props_lab/blastdoor001b.mdl", Health = 340 },
            { Model = "models/props_wasteland/kitchen_counter001c.mdl", Health = 125 },
            { Model = "models/props_wasteland/kitchen_counter001a.mdl", Health = 140 },
            { Model = "models/props_wasteland/kitchen_shelf001a.mdl", Health = 150 },
            { Model = "models/props_c17/gravestone002a.mdl", Health = 205 },
            { Model = "models/props_phx/construct/metal_plate1.mdl", Health = 160 },
            { Model = "models/props_phx/construct/metal_plate1x2.mdl", Health = 210 },
            { Model = "models/props_phx/construct/metal_plate2x2.mdl", Health = 260 },
            { Model = "models/props_phx/construct/metal_plate2x4.mdl", Health = 315 },
            { Model = "models/props_phx/construct/metal_plate1_tri.mdl", Health = 112 },
            { Model = "models/props_phx/construct/metal_plate2x2_tri.mdl", Health = 215 },
            { Model = "models/props_phx/construct/glass/glass_plate1x1.mdl", Health = 25 },
            { Model = "models/props_phx/construct/windows/window1x1.mdl", Health = 50 },
            { Model = "models/props_phx/construct/metal_wire1x2.mdl", Health = 78 },
            { Model = "models/props_phx/construct/metal_angle360.mdl", Health = 225 },
            { Model = "models/props_phx/construct/metal_dome360.mdl", Health = 250 },
            { Model = "models/props_phx/construct/metal_tube.mdl", Health = 142 },
            { Model = "models/props_phx/construct/metal_tubex2.mdl", Health = 200 },
            { Model = "models/hunter/blocks/cube025x025x025.mdl", Health = 52 },
            { Model = "models/hunter/blocks/cube025x150x025.mdl", Health = 98 },
            { Model = "models/hunter/blocks/cube025x2x025.mdl", Health = 118 },
            { Model = "models/hunter/blocks/cube025x4x025.mdl", Health = 180 },
            { Model = "models/hunter/blocks/cube1x1x1.mdl", Health = 270 },
            { Model = "models/hunter/blocks/cube1x2x1.mdl", Health = 310 },
            { Model = "models/hunter/plates/plate05x1.mdl", Health = 88 },
            { Model = "models/hunter/plates/plate05x2.mdl", Health = 138 },
            { Model = "models/hunter/plates/plate1x4.mdl", Health = 240 },
            { Model = "models/hunter/triangles/1x05x1.mdl", Health = 128 },
            { Model = "models/hunter/misc/stair1x1.mdl", Health = 220 },
            { Model = "models/mechanics/solid_steel/i_beam_4.mdl", Health = 245 },
            { Model = "models/mechanics/solid_steel/steel_beam45_3.mdl", Health = 230 },
            { Model = "models/mechanics/solid_steel/steel_beam45_8.mdl", Health = 295 },
            { Model = "models/mechanics/solid_steel/step_beam_32.mdl", Health = 168 },
            { Model = "models/mechanics/solid_steel/sheetmetal_box90_4.mdl", Health = 265 }
        },

        --- Global switches for built-in modes. F4 server overrides take priority until reset.
        --- A disabled mode cannot be re-enabled by a role's Tools grants.
        BuildTools = {
            bw_fadingdoor = true,
            bw_keypad = true,
            bw_stacker = true,
            bw_precision = true,
            bw_nocollideworld = true,
            bw_3d2dtext = true
        },

        --- Use lowercase Tool Gun modes as passed to gmod_tool, including modes from addons.
        Tools = {
            weld = true,
            axis = true,
            nocollide = true,
            button = true,
            lamp = true,
            remover = true,
            camera = true,
            material = true,
            colour = true
        }
    },

    --- Exposes BaseWars ownership and permission checks to CPPI addons independently of PropProtection.
    --- The built-in adapter never replaces an existing provider.
    CPPI = {
        Enabled = true,
        UseExternal = true -- Use another provider when the adapter is inactive. Without one, use server ownership.
    },

    --- Protects physical objects and adds the permission list to Q > Utilities.
    --- Turning this off keeps the existing Tool Gun, faction and combat ownership checks.
    PropProtection = {
        Enabled = true,
        Message = "bw_PropProtection",
        DisconnectGracePeriod = 300, -- Seconds before abandoned property is removed. Money and weapon cases stay.
        GhostAlpha = 100, -- Maximum opacity from 0 to 255 while moving props with the Physics Gun.
        GhostDelay = 3, -- Seconds after release before an unobstructed assembly can become solid again.

        --- Exact GetUserGroup names allowed to view and edit GLOBAL, WORLD and DISCONNECTED.
        --- Add another trusted role with its exact name, e.g. moderator = true.
        AdminGroups = {
            superadmin = true,
            admin = false
        }
    },

    --- Controls damage to physical props independently of ownership permissions.
    --- Listed models can override Destructible in SpawnMenu.PropModels. Health is set at spawn.
    PropPhysics = {
        Destructible = true,
        DefaultHealth = 100, -- Positive whole HP for models without an explicit value, including shop products.
        FullDamageWeapon = "bw_weapon_blowtorch", -- Weapon class exempt from bullet and club resistance. Empty disables the exception.
        DamageChance = 0.2, -- Probability that a bullet, pellet, club or slash hit passes resistance.
        HitDamage = 1 -- Base HP lost on a resisted hit before fractional skill bonuses.
    },

    --- Server-approved resources for the open state. Index zero keeps the original material or mutes a cue.
    FadingDoor = {
        --- Materials are applied temporarily and restored from each individual prop when it closes.
        Materials = {
            "models/props_c17/frostedglass_01a", "models/props_lab/tank_glass001",
            "models/props_combine/com_shield001a", "models/props_combine/stasisshield_sheet"
        },
        --- Opening cues correspond to the styles in Text.BuildTools.DoorSounds.
        OpenSounds = {
            "doors/door_metal_medium_open1.wav", "doors/door_metal_large_open1.wav",
            "doors/latchunlocked1.wav", "buttons/button14.wav"
        },
        --- Closing cues play only when collisions have actually been restored.
        CloseSounds = {
            "doors/door_metal_medium_close1.wav", "doors/door_metal_large_close2.wav",
            "doors/door_latch3.wav", "buttons/button19.wav"
        }
    },

    --- Both blowtorch modes share the same reach and cooldown. Only restored HP costs money.
    Blowtorch = {
        Range = 100, -- Maximum distance from the player's eyes to the surface in Source units.
        Interval = 0.1, -- Seconds between pulses, including when switching modes.
        Damage = 2, -- Base damage per pulse before structural modifiers.
        Repair = 1, -- Maximum whole HP restored per pulse.
        RepairCost = 1 -- Positive whole currency units charged per restored HP.
    },
    -- #endregion

    -- #region [S05] Economy and leveling
    --- Defines currency formatting, loot on death and periodic rewards.
    Economy = {
        Currency = "$",          -- Prefix shown before the amount.
        Separator = " ",         -- Thousands separator for full amounts.
        MaxDropAmount = 1000000, -- Maximum whole units per voluntary drop. Death drops are independent.

        --- Each non-loadout weapon gets its own case. Money drops use only the excess
        --- above MinBalance, up to the per-death cap. Pickups remain until collected or the map changes.
        DeathDrops = {
            Weapons = true,
            Money = true,
            MinBalance = 5000,
            MaxLoss = 25000,
            MoneyPercent = 10 -- 0 to 100 with up to two decimal places. Round the payout down.
        },

        --- Active players share one payday. Lower balances shift only the
        --- cash range upward. Configure individual group bonuses in Roles.
        Payday = {
            Interval = 300,        -- Seconds between server-wide payouts.
            --- Roll whole cosmetic coins per player. Unlisted roles use the default inclusive range.
            --- Set both limits to zero to pause coins for a role without changing its other rewards.
            Coins = {
                Min = 1, Max = 10,
                --- Override the range by active BaseWars role ID, including custom roles.
                Roles = {
                    --- Give VIPs a higher guaranteed reward.
                    vip = { Min = 2, Max = 10 },
                    --- Increase the minimum for moderators.
                    moderator = { Min = 3, Max = 10 },
                    --- Give administrators their own minimum.
                    admin = { Min = 4, Max = 10 },
                    --- Keep the owner bonus within the same ceiling.
                    superadmin = { Min = 5, Max = 10 }
                }
            },
            Min = 100,             -- Lowest possible base payment, inclusive.
            Max = 500,             -- Highest possible base payment, inclusive.
            HalfBalance = 1000000, -- Balance where the random range is centered between Min and Max.
            RandomFraction = 0.2,  -- Fraction of Max minus Min used as the random range width.
            Karma = 1,             -- Points per payout, capped by the profile's Karma.Max.

            --- Flat awards keep the contribution of active play meaningful at high levels.
            Exp = {
                Min = 1050, Max = 1250
            }
        }
    },

    --- Defines level costs and server awards. The profile's Level field sets the playable range.
    Progression = {
        --- Limit caps each account's XP per category in a window starting with its first reward.
        --- Repeat delays are in seconds and survive selling, reconnecting and Lua refresh on this map.
        Rewards = {
            Window = 60, EconomyLimit = 200, LongWindow = 600, CombatLimit = 1200, ActionLimit = 3000,
            --- Award at least one XP per paid item, up to Max. RepeatDelay applies to the same catalog ID.
            Purchase = { PerXP = 50, Max = 40, Limit = 40, RepeatDelay = 300 },
            --- Count only freshly printed cash and other players' death drops. Delay repeat loot per victim.
            Pickup = { PerXP = 2, Max = 150, Limit = 200, RepeatDelay = 120 },
            --- Count paid levels equally for individual upgrades and batches.
            Upgrade = { XP = 10, Limit = 40 },
            --- Opposing raid property shares one limit, including props destroyed by a single blast.
            Destruction = { Equipment = 80, Prop = 15, Limit = 160 },
            --- RepeatDelay applies per victim. All bots share a single cooldown for each killer.
            Kill = { Player = 120, Bot = 0, Limit = 240, RepeatDelay = 120 },
            RaidWin = 500 -- Once per participating winner who dealt direct damage during the raid.
        },

        --- Returns the experience needed for one transition. Shared.
        ---@param nextLevel integer # Target level, e.g. 2 when advancing from level 1.
        ---@return integer required # Experience within the current level, excluding earlier levels.
        MaxExp = function(nextLevel)
            if nextLevel <= 450 then return 1000 + 2 * nextLevel end
            return 1900 + 20 * (nextLevel - 450)
        end
    },

    --- Server-authoritative F4 skill purchases. A full reset refunds all spent points together.
    Skills = {
        Message = "bw_Skills",
        TechniqueMessage = "bw_Techniques",
        Revision = 4, -- Increase after a global balance change to grant one full refund to existing builds.
        ResetBase = 5000, -- Whole currency units charged once per full reset.
        ResetPerPoint = 50, -- Additional currency units per refunded skill point.
        BranchBase = 1000, -- Fixed price for refunding one branch.
        BranchPerPoint = 40, -- Price per point in that branch.
        FreeThrough = 79, -- Inclusive level limit for unlimited free refunds.
        CombatLock = 30, -- Seconds before changing a loadout or resetting skills after combat.
        Slots = 3, -- Number of learned techniques that can run together.
        Masteries = 2, -- Number of equipped techniques that can use rank three together.
        --- Maximum factors for skill bonuses, excluding outside effects and flat shield absorption.
        Limits = {
            RunSpeed = 1.30, JumpPower = 1.35, Health = 150,
            PlayerDamage = 1.40, StructureDamage = 2, IncomingPlayerDamage = 0.65
        },
        RecoveryDelay = 15, -- Seconds out of combat before recovery starts without First Aid.
        MinRecoveryDelay = 11, -- Earliest recovery tick in seconds, even with faster recovery.
        ArmorRecoveryCap = 25 -- Armor restored up to this limit before Reserve.
    },

    --- Hide disabled F4 tabs and reject their requests on the server. Disable both to hide the category.
    Rewards = {
        Message = "bw_Rewards",

        --- Count only the invited player's online seconds after they enter a code.
        --- RequiredSeconds is fixed at activation. Both payouts use the amounts at completion.
        --- Set an individual amount to zero to omit it. Coin payouts follow the cosmetic shop switch.
        Referrals = {
            Enabled = true,
            RequiredSeconds = 3600,
            InviterMoney = 5000,
            InviterCoins = 50,
            InviterExp = 1000,
            GuestMoney = 5000,
            GuestCoins = 50,
            GuestExp = 1000
        },

        --- Limits apply to new promo codes and edits. Redemption is available to every player.
        PromoCodes = {
            Enabled = true,
            MaxUses = 1000000,
            MaxHours = 87600,

            --- Fallback GetUserGroup names when BaseWars administration is disabled.
            --- Only grant this to trusted groups. They can issue currency, weapon and entity classes.
            AdminGroups = {
                superadmin = true,
                admin = false
            },

            --- Checks the same management policy for F4 navigation and incoming requests. Shared.
            ---@param ply Player # Player whose current permissions determine access.
            ---@return boolean allowed # True with promo.manage or access through the fallback groups.
            CanManage = function(ply)
                return IsValid(ply) and BW.HasAccess(ply, "promo.manage",
                    BW.Config.Rewards.PromoCodes.AdminGroups[ply:GetUserGroup()] == true)
            end,

            --- Ordered admin fields. IDs also identify rewards stored in SQLite.
            --- Field credits use the profile API. Item handlers are registered in sv_promocodes.lua.
            Types = {
                --- Credit the exact balance in whole currency units.
                { ID = "Money", Max = 5000, Field = "Money" },
                --- Credit whole cosmetic coins while the cosmetic shop is enabled.
                { ID = "Coins", Max = 50, Field = "Coins" },
                --- Apply progression and level-ups together with the claim.
                { ID = "Exp", Max = 1000, Field = "Exp" },
                --- Reject the claim if the full reward would exceed the player's cap.
                { ID = "Karma", Max = 100, Field = "Karma" },
                --- Enter a weapon class to give once for the current life.
                { ID = "Weapon" },
                --- Enter a standalone entity class to spawn near the player.
                { ID = "Entity" },
                --- Recheck the creator's assignment rights at redemption, including custom roles.
                { ID = "Role" },
                --- Use admin duration syntax from redemption. Blank or zero grants a permanent role.
                { ID = "RoleDuration" }
            }
        }
    },
    -- #endregion

    -- #region [S06] Achievements
    --- Automatic payouts use the server clock. Saved admin overrides take precedence until reset.
    --- Settings.Enabled pauses tracking and hides the category while keeping the staff editor available.
    Achievements = {
        Enabled = true, -- Hard switch. Set false to disable the feature even with saved staff overrides.
        Message = "bw_Achievements",
        --- Choose the active sections, local reset hour, fixed UTC offset and personal draw size.
        --- Cycle may be 1–31. Unlisted calendar days use DefaultDay until edited.
        Settings = {
            Enabled = true, Lifetime = true, Daily = true, Login = true, Notify = true,
            ResetHour = 0, Offset = 3, Count = 3, Cycle = 7, ResetOnMiss = true, KillCooldown = 120
        },
        --- Fallback money, XP and coins for extra calendar days.
        DefaultDay = { 200, 75, 3 },
        --- Each day contains money, XP and coins in that order. Zero omits a currency.
        Days = {
            { 150, 50, 2 }, { 200, 75, 3 }, { 300, 100, 4 }, { 400, 150, 5 },
            { 500, 200, 6 }, { 750, 250, 8 }, { 1200, 400, 12 }
        },
        --- Limit each daily condition to a short solo activity. Building conditions require access to props.
        Objectives = {
            --- Limit sprinting to two minutes per goal.
            dash = { Max = 120 },
            --- Limit regular walking to two minutes per goal.
            walk = { Max = 120 },
            --- Cap time spent moving while crouched.
            crouch = { Max = 90 },
            --- Bound backwards movement in seconds.
            back = { Max = 90 },
            --- Bound lateral movement in seconds.
            side = { Max = 90 },
            --- Count only landings on solid ground.
            jump = { Max = 30 },
            --- Bound distinct models to keep per-player storage small.
            models = { Max = 6, Building = true },
            --- Limit the number of low-health props needed.
            light = { Max = 10, Building = true },
            --- Limit the number of reinforced construction pieces needed.
            heavy = { Max = 10, Building = true },
            --- Allow repeated moves of a single owned prop.
            move = { Max = 8, Building = true },
            --- Allow repeated lifts of a single owned prop.
            raise = { Max = 8, Building = true },
            --- Allow repeated freezes of the same prop.
            freeze = { Max = 8, Building = true }
        },
        --- A task requires both conditions in any order. Each variant specifies the first goal, second goal,
        --- money, XP and coins. The draw rotates through movement, building and mixed tasks without repeating a pair.
        Missions = {
            --- Combine dash and crouch goals with independent thresholds.
            pace = {
                First = "dash", Second = "crouch",
                { 20, 10, 200, 150, 4 }, { 30, 15, 300, 225, 6 }, { 40, 20, 400, 300, 8 }
            },
            --- Combine walk and back goals with independent thresholds.
            returntrip = {
                First = "walk", Second = "back",
                { 25, 10, 200, 150, 4 }, { 38, 15, 300, 225, 6 }, { 50, 20, 400, 300, 8 }
            },
            --- Combine side and jump goals with independent thresholds.
            footwork = {
                First = "side", Second = "jump",
                { 15, 4, 200, 150, 4 }, { 23, 6, 300, 225, 6 }, { 30, 8, 400, 300, 8 }
            },
            --- Combine dash and back goals with independent thresholds.
            intervals = {
                First = "dash", Second = "back",
                { 25, 12, 200, 150, 4 }, { 38, 18, 300, 225, 6 }, { 50, 24, 400, 300, 8 }
            },
            --- Combine walk and jump goals with independent thresholds.
            trail = {
                First = "walk", Second = "jump",
                { 20, 6, 200, 150, 4 }, { 30, 9, 300, 225, 6 }, { 40, 12, 400, 300, 8 }
            },
            --- Combine crouch and side goals with independent thresholds.
            stealth = {
                First = "crouch", Second = "side",
                { 15, 15, 200, 150, 4 }, { 23, 23, 300, 225, 6 }, { 30, 30, 400, 300, 8 }
            },
            --- Combine models and freeze goals with independent thresholds.
            blueprint = {
                First = "models", Second = "freeze",
                { 3, 2, 200, 150, 4 }, { 5, 3, 300, 225, 6 }, { 6, 4, 400, 300, 8 }
            },
            --- Combine raise and move goals with independent thresholds.
            crane = {
                First = "raise", Second = "move",
                { 2, 3, 200, 150, 4 }, { 3, 5, 300, 225, 6 }, { 4, 6, 400, 300, 8 }
            },
            --- Combine light and heavy goals with independent thresholds.
            balance = {
                First = "light", Second = "heavy",
                { 3, 2, 200, 150, 4 }, { 5, 3, 300, 225, 6 }, { 6, 4, 400, 300, 8 }
            },
            --- Combine move and freeze goals with independent thresholds.
            install = {
                First = "move", Second = "freeze",
                { 3, 3, 200, 150, 4 }, { 5, 5, 300, 225, 6 }, { 6, 6, 400, 300, 8 }
            },
            --- Combine models and move goals with independent thresholds.
            remodel = {
                First = "models", Second = "move",
                { 3, 2, 200, 150, 4 }, { 5, 3, 300, 225, 6 }, { 6, 4, 400, 300, 8 }
            },
            --- Combine heavy and raise goals with independent thresholds.
            wall = {
                First = "heavy", Second = "raise",
                { 3, 2, 200, 150, 4 }, { 5, 3, 300, 225, 6 }, { 6, 4, 400, 300, 8 }
            },
            --- Combine walk and models goals with independent thresholds.
            recon = {
                First = "walk", Second = "models",
                { 25, 3, 200, 150, 4 }, { 38, 5, 300, 225, 6 }, { 50, 6, 400, 300, 8 }
            },
            --- Combine back and light goals with independent thresholds.
            retreat = {
                First = "back", Second = "light",
                { 15, 3, 200, 150, 4 }, { 23, 5, 300, 225, 6 }, { 30, 6, 400, 300, 8 }
            },
            --- Combine side and heavy goals with independent thresholds.
            fort = {
                First = "side", Second = "heavy",
                { 20, 2, 200, 150, 4 }, { 30, 3, 300, 225, 6 }, { 40, 4, 400, 300, 8 }
            },
            --- Combine dash and freeze goals with independent thresholds.
            anchor = {
                First = "dash", Second = "freeze",
                { 25, 3, 200, 150, 4 }, { 38, 5, 300, 225, 6 }, { 50, 6, 400, 300, 8 }
            },
            --- Combine crouch and move goals with independent thresholds.
            tunnel = {
                First = "crouch", Second = "move",
                { 15, 3, 200, 150, 4 }, { 23, 5, 300, 225, 6 }, { 30, 6, 400, 300, 8 }
            },
            --- Combine jump and raise goals with independent thresholds.
            tower = {
                First = "jump", Second = "raise",
                { 5, 2, 200, 150, 4 }, { 8, 3, 300, 225, 6 }, { 10, 4, 400, 300, 8 }
            }
        },
        --- Each tuple is target, money, XP, coins. Append tiers to keep their saved IDs stable.
        --- Optional tuple fields are Enabled = false and ID = "stable_key" (unique within the activity).
        --- Use built-in Silk icon names without the path or extension.
        Tracks = {
            --- Online minutes exclude time before activation and any disabled intervals.
            minutes = {
                Icon = "time",
                { 10, 50, 20, 1 }, { 60, 125, 40, 2 }, { 180, 225, 65, 3 }, { 600, 425, 140, 5 },
                { 1440, 875, 300, 7 }, { 6000, 1750, 600, 13 }, { 15000, 3500, 1200, 26 }, { 60000, 8750, 2000, 51 }
            },
            --- Count each server day once even across reconnects.
            visits = {
                Icon = "calendar",
                { 2, 50, 25, 1 }, { 5, 125, 40, 1 }, { 10, 225, 70, 2 }, { 20, 425, 145, 4 },
                { 30, 875, 305, 6 }, { 60, 1750, 605, 13 }, { 100, 3500, 1205, 25 }, { 365, 8750, 2000, 50 }
            },
            --- Cumulative daily completions cannot themselves be daily objectives.
            tasks = {
                Icon = "accept",
                { 1, 150, 45, 1 }, { 5, 275, 75, 2 }, { 15, 500, 125, 4 }, { 30, 875, 260, 8 },
                { 75, 1775, 550, 12 }, { 150, 3525, 1090, 25 }, { 300, 7025, 2000, 50 }, { 600, 10000, 2000, 60 }
            },
            --- Count levels gained through XP instead of the absolute profile level.
            levels = {
                Icon = "star",
                { 4, 150, 100, 2 }, { 19, 300, 200, 4 }, { 49, 500, 400, 8 }, { 99, 1000, 600, 12 },
                { 199, 2000, 800, 18 }, { 449, 5000, 1000, 30 }, { 699, 8000, 1500, 45 }, { 999, 12000, 2000, 60 }
            },
            --- Track the highest number of ranks held at once after a successful purchase.
            skills = {
                Icon = "book_open",
                { 1, 125, 60, 1 }, { 5, 275, 95, 2 }, { 12, 525, 150, 4 }, { 25, 950, 300, 8 },
                { 50, 2000, 620, 12 }, { 80, 4000, 1220, 25 }, { 120, 8000, 2000, 50 }
            },
            --- Count the number of periodic salary payouts.
            paydays = {
                Icon = "money",
                { 1, 50, 20, 1 }, { 5, 125, 40, 1 }, { 15, 225, 65, 2 }, { 50, 425, 140, 4 },
                { 100, 875, 300, 6 }, { 300, 1750, 600, 13 }, { 1000, 3500, 1200, 25 }, { 3000, 8750, 2000, 50 }
            },
            --- Cash from regular salary excludes trades and other rewards.
            salary = {
                Icon = "coins",
                { 500, 75, 25, 1 }, { 2000, 150, 40, 2 }, { 10000, 250, 70, 3 }, { 50000, 450, 145, 5 },
                { 150000, 900, 305, 7 }, { 500000, 1775, 605, 13 }, { 1000000, 3525, 1205, 26 }
            },
            --- Count shop receipts after placement and payment.
            purchases = {
                Icon = "cart_add",
                { 1, 25, 20, 0 }, { 5, 25, 35, 1 }, { 20, 150, 55, 1 }, { 60, 250, 115, 3 },
                { 150, 525, 245, 4 }, { 500, 1025, 485, 9 }, { 1500, 2025, 965, 18 }
            },
            --- Sum the original shop prices in whole currency units.
            spending = {
                Icon = "basket",
                { 1000, 25, 20, 0 }, { 5000, 75, 35, 1 }, { 20000, 125, 60, 1 }, { 100000, 250, 120, 3 },
                { 500000, 500, 245, 4 }, { 1000000, 1000, 485, 9 }, { 5000000, 2000, 965, 18 }
            },
            --- Count sales after the server commits the refund.
            sales = {
                Icon = "cart_remove",
                { 1, 0, 25, 1 }, { 5, 0, 40, 1 }, { 15, 125, 60, 2 }, { 50, 250, 120, 3 },
                { 150, 500, 250, 5 }, { 500, 1000, 490, 9 }
            },
            --- Count allowed prop spawns, excluding denied attempts.
            props = {
                Icon = "bricks",
                { 5, 75, 25, 1 }, { 25, 150, 45, 1 }, { 100, 275, 80, 3 }, { 250, 500, 170, 6 },
                { 500, 1025, 360, 8 }, { 1500, 2025, 720, 18 }, { 5000, 4025, 1440, 35 }, { 15000, 10000, 2000, 60 }
            },
            --- Count applied prop reinforcements from building skills.
            reinforced = {
                Icon = "shield",
                { 1, 100, 25, 1 }, { 5, 175, 50, 1 }, { 15, 300, 80, 3 }, { 50, 500, 170, 6 },
                { 150, 1025, 365, 8 }, { 500, 2025, 725, 18 }
            },
            --- Count effective field repairs in HP.
            repairs = {
                Icon = "wrench",
                { 25, 5, 30, 1 }, { 100, 15, 50, 2 }, { 500, 80, 85, 4 }, { 2000, 300, 175, 6 },
                { 5000, 600, 365, 9 }, { 25000, 2000, 725, 18 }
            },
            --- Count HP actually removed from hostile structures.
            siege = {
                Icon = "bomb",
                { 100, 125, 55, 1 }, { 500, 275, 90, 2 }, { 2000, 500, 145, 4 }, { 10000, 925, 295, 8 },
                { 50000, 1900, 615, 12 }, { 250000, 3775, 1215, 25 }, { 1000000, 7525, 2000, 50 }
            },
            --- Count destroyed hostile structures.
            breaches = {
                Icon = "brick_delete",
                { 1, 150, 60, 1 }, { 5, 300, 95, 2 }, { 25, 525, 150, 4 }, { 100, 950, 300, 8 },
                { 500, 1925, 620, 12 }, { 1500, 3800, 1220, 25 }
            },
            --- Enemy player kills share the anti-farming cooldown.
            kills = {
                Icon = "user_delete",
                { 1, 175, 40, 2 }, { 5, 325, 75, 3 }, { 15, 550, 130, 5 }, { 50, 950, 280, 9 },
                { 100, 1925, 600, 13 }, { 300, 3800, 1200, 26 }, { 1000, 7550, 2000, 51 }, { 3000, 10000, 2000, 60 }
            },
            --- Count lethal melee hits against enemy players.
            melee = {
                Icon = "cut",
                { 1, 125, 45, 1 }, { 3, 275, 80, 2 }, { 10, 500, 135, 4 }, { 25, 900, 285, 8 },
                { 100, 1875, 605, 12 }, { 300, 3750, 1205, 25 }
            },
            --- Count distant enemy kills at 900 Source units or more.
            range = {
                Icon = "zoom",
                { 1, 125, 50, 1 }, { 3, 275, 85, 2 }, { 10, 500, 140, 4 }, { 25, 925, 290, 8 },
                { 100, 1900, 610, 12 }, { 300, 3775, 1210, 25 }
            },
            --- Reward the first accepted membership.
            joined = {
                Icon = "group_add",
                { 1, 150, 50, 2 }
            },
            --- Reward the first new faction created.
            founded = {
                Icon = "flag_blue",
                { 1, 150, 55, 1 }
            },
            --- Count purchases made with cosmetic coins.
            cosmetics = {
                Icon = "palette",
                { 1, 25, 15, 0 }, { 3, 75, 30, 1 }, { 5, 125, 50, 1 }, { 10, 250, 110, 3 },
                { 20, 500, 240, 4 }, { 40, 1000, 480, 9 }, { 60, 2000, 960, 18 }
            },
            --- Footsteps are reported by server movement on foot.
            steps = {
                Icon = "map",
                { 250, 50, 15, 1 }, { 1000, 75, 30, 2 }, { 5000, 175, 60, 3 }, { 20000, 325, 110, 5 },
                { 100000, 600, 210, 8 }, { 500000, 1200, 360, 13 }
            },
            --- Count footsteps taken at running speed with sprint held.
            sprint = {
                Icon = "lightning",
                { 100, 50, 20, 1 }, { 500, 100, 35, 1 }, { 2500, 200, 65, 2 }, { 10000, 325, 110, 4 },
                { 50000, 600, 215, 7 }, { 250000, 1200, 365, 13 }
            },
            --- Count only dry landings at jump speed, excluding vehicles and noclip.
            landings = {
                Icon = "arrow_down",
                { 10, 50, 20, 1 }, { 50, 100, 35, 1 }, { 250, 200, 65, 2 }, { 1000, 350, 115, 4 },
                { 5000, 625, 215, 7 }, { 25000, 1225, 365, 13 }
            },
            --- Count paydays as a member of a player faction.
            squad = {
                Icon = "group",
                { 1, 50, 20, 1 }, { 10, 100, 35, 2 }, { 30, 175, 60, 2 }, { 100, 300, 100, 4 },
                { 300, 550, 185, 6 }, { 1000, 1075, 310, 10 }
            },
            --- Reward a leader when another human joins the faction.
            recruits = {
                Icon = "user_add",
                { 1, 75, 40, 1 }, { 3, 150, 65, 2 }, { 10, 325, 110, 3 }, { 25, 550, 180, 6 },
                { 50, 1050, 335, 10 }
            },
            --- Count purchases of scripted shop entities.
            equipment = {
                Icon = "server",
                { 1, 0, 10, 0 }, { 5, 0, 20, 1 }, { 20, 100, 40, 1 }, { 60, 175, 70, 2 },
                { 150, 300, 140, 4 }, { 500, 600, 240, 6 }
            },
            --- Count voluntary sales at full health.
            mint = {
                Icon = "box",
                { 1, 0, 10, 1 }, { 5, 0, 20, 1 }, { 25, 100, 40, 1 }, { 75, 175, 75, 2 },
                { 200, 300, 140, 4 }, { 600, 600, 240, 7 }
            },
            --- Count collected cash stacks left by another human on death.
            cashloot = {
                Icon = "money_add",
                { 1, 125, 35, 1 }, { 3, 200, 60, 2 }, { 10, 400, 110, 3 }, { 30, 650, 190, 6 },
                { 100, 1175, 360, 10 }, { 300, 2300, 610, 18 }
            },
            --- Only cases dropped by other humans count.
            cases = {
                Icon = "briefcase",
                { 1, 75, 40, 1 }, { 3, 150, 65, 2 }, { 10, 350, 115, 3 }, { 30, 600, 195, 6 },
                { 100, 1125, 365, 10 }
            },
            --- Track the most fully ranked skills held at once, including techniques.
            mastered = {
                Icon = "rosette",
                { 1, 100, 45, 2 }, { 3, 175, 70, 3 }, { 6, 375, 120, 4 }, { 12, 650, 200, 7 },
                { 24, 1225, 370, 11 }, { 36, 2425, 620, 19 }
            },
            --- Track the most points invested at once across all branches.
            points = {
                Icon = "book",
                { 5, 125, 25, 1 }, { 20, 200, 50, 2 }, { 75, 400, 100, 3 }, { 200, 675, 180, 6 },
                { 450, 1250, 350, 10 }, { 900, 2450, 600, 18 }
            },
            --- Count damage from explosions to hostile structures.
            blast = {
                Icon = "bomb",
                { 100, 125, 30, 1 }, { 500, 200, 55, 2 }, { 2000, 400, 105, 3 }, { 10000, 650, 185, 6 },
                { 50000, 1175, 355, 10 }, { 200000, 2300, 605, 18 }
            },
            --- Count destroyed electrical equipment owned by opponents.
            blackout = {
                Icon = "plugin_delete",
                { 1, 75, 35, 2 }, { 3, 150, 60, 3 }, { 10, 350, 110, 4 }, { 30, 600, 190, 7 },
                { 100, 1125, 360, 11 }, { 300, 2250, 610, 19 }
            },
            --- Count equipment HP restored for other faction members.
            support = {
                Icon = "heart_add",
                { 10, 1, 40, 1 }, { 50, 6, 65, 2 }, { 250, 30, 115, 3 }, { 1000, 112, 195, 6 },
                { 5000, 600, 365, 10 }
            },
            --- Require a confirmed bullet kill with a head hit in the same tick.
            headshots = {
                Icon = "award_star_silver_1",
                { 1, 125, 45, 1 }, { 5, 200, 70, 2 }, { 15, 375, 120, 3 }, { 50, 650, 200, 6 },
                { 150, 1175, 370, 10 }, { 500, 2300, 620, 18 }
            },
            --- Count kills from bullets or shotgun pellets.
            ballistic = {
                Icon = "bullet_black",
                { 1, 125, 25, 2 }, { 10, 200, 50, 3 }, { 30, 400, 100, 4 }, { 100, 650, 180, 7 },
                { 300, 1175, 350, 11 }, { 1000, 2300, 600, 19 }
            },
            --- Count explosive kills against enemy players.
            explosive = {
                Icon = "asterisk_orange",
                { 1, 75, 30, 1 }, { 5, 150, 55, 2 }, { 15, 350, 105, 3 }, { 50, 600, 185, 6 },
                { 150, 1125, 355, 10 }, { 500, 2250, 605, 18 }
            },
            --- Require a surviving attacker at or below one quarter of max health.
            clutch = {
                Icon = "heart",
                { 1, 100, 35, 1 }, { 3, 175, 60, 2 }, { 10, 350, 110, 3 }, { 25, 625, 190, 6 },
                { 100, 1150, 360, 10 }, { 300, 2275, 610, 18 }
            },
            --- Remember the previous eligible killer only for this connection.
            revenge = {
                Icon = "arrow_undo",
                { 1, 125, 40, 2 }, { 3, 200, 65, 3 }, { 10, 375, 115, 4 }, { 30, 650, 195, 7 },
                { 100, 1175, 365, 11 }, { 300, 2300, 615, 19 }
            },
            --- Count committed sales of unequipped cosmetic items.
            cosales = {
                Icon = "tag_blue",
                { 1, 25, 20, 0 }, { 3, 50, 30, 1 }, { 10, 100, 50, 1 }, { 25, 175, 80, 2 },
                { 50, 325, 150, 4 }
            },
            --- Introduce the cosmetic equipment controls.
            outfit = {
                Icon = "user_suit",
                { 1, 25, 10, 0 }
            },
            --- Introduce the saved cosmetic fit editor.
            tailor = {
                Icon = "pencil",
                { 1, 25, 10, 1 }
            },
            --- Count codes redeemed successfully, excluding rejected attempts.
            promo = {
                Icon = "key",
                { 1, 25, 15, 0 }, { 3, 50, 25, 1 }, { 5, 100, 45, 1 }, { 10, 175, 75, 2 },
                { 25, 300, 145, 4 }
            },
            --- Count fully completed personal daily sets once per day.
            sets = {
                Icon = "calendar_view_day",
                { 1, 125, 35, 1 }, { 3, 200, 60, 2 }, { 7, 375, 105, 3 }, { 14, 625, 175, 6 },
                { 30, 1100, 330, 10 }, { 60, 2150, 555, 18 }, { 100, 5300, 1365, 30 }, { 365, 10000, 2000, 60 }
            },
            --- Count completed login cycles of the configured length.
            cycles = {
                Icon = "date",
                { 1, 25, 25, 1 }, { 2, 75, 35, 2 }, { 4, 150, 60, 2 }, { 8, 275, 100, 4 },
                { 12, 525, 185, 6 }, { 26, 1050, 310, 10 }, { 52, 2625, 760, 16 }
            },
            --- Count only new purchases for a different account.
            gifts = {
                Icon = "heart",
                { 1, 25, 20, 1 }, { 3, 75, 30, 1 }, { 5, 125, 55, 2 }, { 10, 250, 115, 3 },
                { 20, 500, 240, 5 }, { 50, 1000, 480, 9 }
            }
        }
    },
    -- #endregion

    -- #region [S07] Factions and raids
    --- Map-local groups with free creation. Reserved seats count toward MaxMembers.
    Factions = {
        Enabled = true,
        Message = "bw_Factions",               -- Public roster updates from the server only.
        ActionMessage = "bw_FactionAction",    -- F4 actions and private results, separate from public roster updates.
        VitalsMessage = "bw_FactionVitals",    -- Server-only updates to other members of the same faction.
        CitizenTeam = 1000,                    -- Native team for unaffiliated players, separate from GMod's special teams.
        MaxMembers = 5,                        -- Includes the leader. Valid range is 1 to 255.
        InviteLifetime = 60,                   -- Seconds before a private invitation expires.
        DisconnectGracePeriod = 120,           -- Seconds to reclaim a seat while someone is still online.
        RejoinCooldown = 30,                   -- Seconds before joining or creating after leaving, being kicked or disbanding as leader.
        MinNameLength = 3,
        MaxNameLength = 24,                    -- UTF-8 characters.
        MinTagLength = 2,
        MaxTagLength = 5,                      -- Optional UTF-8 tag, without brackets.
        MinPasswordBytes = 1,
        MaxPasswordBytes = 64,
        DefaultColor = "Gray50",               -- Citizen only. Use a palette key or #RRGGBB. An unspecified faction color is chosen at random.
        HighlightByDefault = false,            -- Initial personal preference before the user changes it.
        AllyNametags = true,                   -- Show ally labels by default when NameTag is enabled.
        HighlightThroughWalls = true,          -- Initial outline visibility through walls when highlighting is on.
        AlliesOnHUD = true,                    -- Initial personal HUD preference. Independent of ally outlines.

        --- The leader can change either rule independently for this faction.
        FriendlyFire = { Players = false, Objects = false },

        --- Recruitment rights by rank. Only leaders manage settings, ranks and succession.
        Permissions = {
            --- Leaders can also remove officers.
            leader = { Invite = true, Kick = true },
            --- Officers may remove ordinary members only.
            officer = { Invite = true, Kick = true },
            --- Ordinary members have no recruitment privileges by default.
            member = { Invite = false, Kick = false }
        }
    },

    --- Server timings in seconds for each side. Radar range is measured from the operator's eyes in Source units.
    Raids = {
        ActionMessage = "bw_RaidAction", StateMessage = "bw_RaidState",
        Duration = 600, Cooldown = 600, AttackersPerDefender = 2, Inactivity = 90,
        ScanCooldown = 60, ScanLifetime = 180, RadarRange = 128
    },

    --- One-way snapshots of defending equipment are sent only to the attacking roster.
    RaidPulse = { Channel = "bw_RaidPulse" },

    --- Signed reputation changes per kill, clamped to the existing profile limits.
    CombatKarma = { Opponent = 3, Other = -3, NPC = 1 },

    --- Compute benefits from the public profile value. CombatKarma still controls ordinary kills.
    Reputation = {
        SelfDefenseSeconds = 20, -- Time since the last damaging hit between the two players. Zero disables protection.

        --- Highest minimum first, inclusive. Payday scales cash after role bonuses. DropDelta adds
        --- percentage points to the role or economy death rate. A disabled or zero drop stays disabled.
        Levels = {
            --- Reward the highest reputation with the largest cash bonus and smallest loss.
            { ID = "Hero",      Min = 80,   Payday = 1.20, DropDelta = -5 },
            --- Reduce the loss for players with sustained positive karma.
            { ID = "Respected", Min = 50,   Payday = 1.10, DropDelta = -3 },
            --- Start granting benefits above the neutral range.
            { ID = "Trusted",   Min = 20,   Payday = 1.05, DropDelta = -1 },
            --- Keep the original economy settings around zero.
            { ID = "Neutral",   Min = -19,  Payday = 1,    DropDelta = 0 },
            --- Apply a small penalty before the default wanted threshold.
            { ID = "Offender",  Min = -49,  Payday = 0.95, DropDelta = 1 },
            --- Increase the cost of death for criminals.
            { ID = "Criminal",  Min = -79,  Payday = 0.90, DropDelta = 3 },
            --- Apply the maximum penalty down to the profile minimum.
            { ID = "Outlaw",    Min = -100, Payday = 0.80, DropDelta = 5 }
        },

        --- Wanted kills replace ordinary kill awards. Ineligible hunters receive no reward or penalty.
        Wanted = {
            Enabled = true,
            Icon = "icon16/exclamation.png", -- Silk badge in the HUD and above wanted players.
            AllowBotTargets = false, -- Enable only for local testing. Bots can never collect rewards.
            BlockFriends = true, -- Check BaseWars prop protection friendship in either direction.
            BlockFaction = true,
            TargetCooldown = 600, -- Seconds before anyone can claim another bounty on the same account.
            PairCooldown = 1800, -- Seconds between rewards for the same two accounts, in either direction.

            --- Lowest maximum first, inclusive. The last maximum sets the wanted threshold.
            --- Money is paid in whole units and karma cannot exceed the profile cap.
            Rewards = {
                --- Reserve the largest payout for the profile minimum.
                { Max = -100, Money = 12000, Karma = 10 },
                --- Raise the bounty when the target becomes an outlaw.
                { Max = -80,  Money = 8000, Karma = 7 },
                --- Increase the incentive halfway through the criminal range.
                { Max = -65,  Money = 4000, Karma = 5 },
                --- Start the automatic wanted status at this threshold.
                { Max = -50,  Money = 2000,  Karma = 3 }
            }
        }
    },
    -- #endregion

    -- #region [S08] Equipment and production
    --- Shared equipment upgrade effects. A purchase starts at level one.
    Equipment = {
        BinMessage = "bw_WeaponBin", -- Private case list and the player's one-time selection.
        MedicalCooldown = 5, -- Seconds between successful treatments on the same station.
        --- A purchase checks the model level separately from the required level of each upgrade.
        PrinterLevels = { 1, 25, 120, 600, 1000 },
        --- General equipment can be improved sooner to support the rising power demand.
        DeviceLevels = { 1, 10, 50, 175, 350 },
        --- Each entry unlocks one more owned printer, independent of the model.
        PrinterSlots = { 1, 20, 120, 700 },
        TurretLimit = 4,
        DurabilityPerUpgrade = 10, -- Each paid level adds this percentage of the original maximum HP.
        TransferMultiplier = 1.5, -- Grid transfers per second. Generator capacity and device demand stay fixed.
        --- Cost, Output and Radius are percentages of the base price, rated watts and initial range.
        --- ChargeBonus caps extra charging as a percentage of the device's normal rate, using spare watts.
        --- Timings are in seconds. Cases limits the number of weapons in a bin.
        Levels = {
            --- New devices use their rated output and medical stations only restore HP.
            { Cost = 0, Output = 100, Radius = 100, DefenseRadius = 100, ChargeBonus = 0, RespawnReduction = 0, Health = 15, Armor = 0, AmmoCooldown = 6, Cases = 3 },
            --- The first upgrade increases storage and improves powered devices.
            { Cost = 10, Output = 110, Radius = 115, DefenseRadius = 105, ChargeBonus = 5, RespawnReduction = 1, Health = 20, Armor = 0, AmmoCooldown = 5, Cases = 5 },
            --- Mid-level stations supply more health and ammunition per minute.
            { Cost = 20, Output = 125, Radius = 130, DefenseRadius = 110, ChargeBonus = 10, RespawnReduction = 2, Health = 25, Armor = 5, AmmoCooldown = 4, Cases = 8 },
            --- Improve armor and shorten powered respawns by three seconds.
            { Cost = 30, Output = 145, Radius = 145, DefenseRadius = 115, ChargeBonus = 15, RespawnReduction = 3, Health = 30, Armor = 10, AmmoCooldown = 3, Cases = 12 },
            --- The final upgrade grants the most armor and the shortest supply cooldown.
            { Cost = 40, Output = 170, Radius = 160, DefenseRadius = 120, ChargeBonus = 20, RespawnReduction = 4, Health = 35, Armor = 15, AmmoCooldown = 2, Cases = 16 }
        }
    },

    --- Printers start full and consume one sheet per successful cash drop. Heat is a percentage.
    --- Idle cooling applies per second without power, paper or a clear outlet. Fire rolls once per hot payout.
    Printing = {
        Capacity = 10, Heat = 10, IdleCooling = 2, FireChance = 10,
        --- Each cumulative upper bound in a roll from 1 to 100 maps to a payout multiplier.
        Lucky = { [40] = 0, [80] = 1, [95] = 2, [99] = 5, [100] = 10 }
    },

    --- The same private channel carries session updates and validated owner requests.
    Computer = { Channel = "bw_BaseComputer", Distance = 120 },

    --- One paid order per powered factory. The installed level sets the duration when the order starts.
    WeaponFactory = {
        Message = "bw_WeaponFactory",
        TimeReductionPerUpgrade = 10, -- Percent of the original duration saved per upgrade, rounded up to at least one second.
        --- Preview overrides by weapon class. Leave a SWEP unlisted to use its own WorldModel.
        Models = {
            weapon_pistol = "models/weapons/w_pistol.mdl",
            weapon_357 = "models/weapons/w_357.mdl",
            weapon_smg1 = "models/weapons/w_smg1.mdl",
            weapon_shotgun = "models/weapons/w_shotgun.mdl",
            weapon_ar2 = "models/weapons/w_irifle.mdl"
        },
        --- Menu order for registered weapons. Price is in whole currency units, Seconds counts powered time
        --- and Ammo adds primary reserve rounds to the public case. Use zero for a weapon without reserve.
        Recipes = {
            --- A new player can afford the sidearm, a factory and one Atlas generator with the starting wallet.
            { Class = "weapon_pistol", Price = 1000, Seconds = 10, Ammo = 36 },
            --- A revolver with two reloads.
            { Class = "weapon_357", Price = 4000, Seconds = 15, Ammo = 12 },
            --- A submachine gun with two spare magazines.
            { Class = "weapon_smg1", Price = 7500, Seconds = 20, Ammo = 90 },
            --- A shotgun with twelve spare shells.
            { Class = "weapon_shotgun", Price = 12000, Seconds = 25, Ammo = 12 },
            --- A pulse rifle with two spare magazines.
            { Class = "weapon_ar2", Price = 15000, Seconds = 30, Ammo = 60 },
            --- Each case supplies one gas charge at a discount from the level-gated shop order.
            { Class = "bw_weapon_gas_grenade", Price = 450, Seconds = 10, Ammo = 1 },
            --- One C4 charge per order, including when the buyer already carries the weapon.
            { Class = "bw_weapon_c4", Price = 3000, Seconds = 30, Ammo = 1 }
        }
    },

    --- Charge a fixed fee for a uniform draw among boosters unlocked by the ordering player.
    BoosterFactory = {
        Price = 18000, -- Whole currency units charged to the player pressing use.
        Seconds = 20, -- Powered seconds at level one.
        TimeReductionPerUpgrade = 10, -- Percent of the base time saved per upgrade on new orders.
        JarLifetime = 120 -- Seconds after ejection until the public jar disappears without a payout.
    },
    -- #endregion

    -- #region [S09] Combat and consumables
    --- Defaults copied into each server-created NextBot. Nothing spawns automatically.
    NPC = {
        Model = "models/combine_soldier.mdl", Health = 100,
        Group = "hostile", HostilePlayers = true, AutoEngage = true, ResponsePriority = 50,

        --- Use Source units and seconds. Stalled paths fail without teleporting through player builds.
        Movement = {
            Speed = 165, Tolerance = 32, Repath = 0.6, GoalDelta = 48, StallTime = 2,
            IdleActivity = ACT_IDLE_SMG1, MoveActivity = ACT_RUN_RIFLE
        },

        --- Vision uses a full cone in degrees. Sound ranges are capped per listener and reduced by cover.
        Senses = {
            Interval = 0.2, Sight = 1500, FOV = 110, EyeHeight = 62,
            Hearing = 1800, Footstep = 420, Gunshot = 1800, Occlusion = 0.45,
            SeenMemory = 7, HeardMemory = 4
        },

        --- A guard defends its spawn or Post. A patrol follows Points. Distances use Source units,
        --- speeds use units per second and delays use seconds. Idle leaves the order queue free.
        Behavior = {
            Mode = "idle", GuardRadius = 800, PursuitExtra = 160, LimitPatrol = false,
            PatrolMode = "loop", PatrolSpeed = 110, PatrolWait = 1.5,
            ScanInterval = 1.2, ReturnSpeed = 165, RetryDelay = 2,
            InvestigateNoise = true, InvestigateWait = 1.2,
            SearchDuration = 6, SearchRadius = 160, SearchPoints = 3, SearchWait = 0.6
        },

        --- The default weapon uses hitscan bursts. Timings are seconds and spread is a cone slope.
        Combat = {
            WeaponModel = "models/weapons/w_smg1.mdl", Sound = "Weapon_SMG1.Single",
            Range = 900, Damage = 7, Spread = 0.035, Reaction = 0.35,
            Burst = 3, Interval = 0.12, Pause = 0.75, Magazine = 24, Reload = 2,
            FireActivity = ACT_GESTURE_RANGE_ATTACK_SMG1, ReloadActivity = ACT_GESTURE_RELOAD_SMG1
        }
    },

    --- Burning structures check nearby players and buildings once per second, measured between surfaces.
    Fire = {
        PlayerDamage = 10, -- Base burn damage per exposed player before normal damage modifiers.
        PlayerRadius = 8, -- Maximum gap in Source units for player damage.
        SpreadRadius = 32, -- Maximum gap in Source units between buildings.
        SpreadChance = 20 -- Percentage chance per exposed neighbor per second.
    },

    --- Single-use Sandbox charges share the same blast settings for players and structures.
    C4 = {
        Ammo = "bw_c4_charge", -- Dedicated reserve shared by loose C4 pickups and dropped cases.
        Range = 100, -- Maximum placement distance in Source units.
        Damage = 250, -- Base damage at the center before modifiers and faction checks.
        Radius = 240, -- Blast radius in Source units.
        --- Timer choices in seconds, starting with the default on a fresh weapon.
        Timers = { 10, 20, 30, 5 }
    },

    --- Both traps and grenades use the same cloud lifetime, radius and damage per second.
    Gas = { Ammo = "bw_gas_charge", Fuse = 2, Duration = 8, Radius = 180, Damage = 5, Speed = 850 },

    --- Cap each pickup at the player's current maximum. Protection applies through the last hit.
    Supplies = {
        AutoSellTime = 30, -- Seconds before unused supplies are sold at the current owner's resale rate.
        Health = 50,
        Armor = 50,
        AntiScanDelay = 120,
        RepairHealth = 200,
        RepairDelay = 10,
        HelmetHits = 3,
        HelmetReduction = 35 -- Percentage of headshot damage prevented.
    },

    --- Only the consumer receives effect deadlines. Buying a jar does not reserve it for the buyer.
    Boosters = {
        Message = "bw_Boosters",
        AutoSellTime = 30, -- Seconds until an unused jar is sold at the owner's normal shop rate.
        MaxActive = 3 -- A different type above this limit is fatal. Reusing the same type refreshes it.
    },

    --- Maps stable effect IDs to modifier lists. Only the server grants effects. SQLite keeps
    --- the ID, so editing a definition also updates existing grants. Missing IDs stay inactive.
    --- Each stat uses (base + sum of Add) * product of Multiply across all matching sources.
    --- MoveSpeed covers SlowWalkSpeed, WalkSpeed, RunSpeed and LadderClimbSpeed. Each can also
    --- be modified separately, as can JumpPower and CrouchedWalkSpeed. Custom stats need no registration.
    --- DamageDealt filters the victim and DamageTaken filters the attacker. Targets accepts Player,
    --- Self, NPC, NextBot, Prop, Vehicle, World, Entity (other objects) and exact entity class names.
    --- Omit Targets for all. An optional server predicate When(owner, other, context) can narrow
    --- any modifier. Damage passes CTakeDamageInfo as context. Use Refresh after movement conditions change.
    --- Apply without Duration saves a permanent grant. Timed grants end on death unless KeepOnDeath is true.
    --- Source defaults to the effect ID. Reuse a source to replace it or use distinct sources to stack.
    ---@type table<string, BWEffectModifier[]> # Per-effect rules consumed by the server's effects module.
    Effects = {
        --- A triggered evacuation keeps the speed burst for three seconds even on the last tick of its dose.
        bw_evacuation_sprint = {
            --- Scale ordinary movement without accelerating ladders.
            { Stat = "WalkSpeed", Multiply = 1.25 },
            --- Sprint uses the same multiplier independently of the player's learned skills.
            { Stat = "RunSpeed", Multiply = 1.25 }
        },
        -- Example definitions for effects:Apply(ply, "runner") and effects:Apply(ply, "chill", { Duration = 5 }).
        -- runner = {
        --     { Stat = "RunSpeed", Add = 25 },
        --     { Stat = "ExtraJumps", Add = 1 }
        -- },
        -- chill = {
        --     { Stat = "MoveSpeed", Multiply = 0.8 },
        --     { Stat = "DamageDealt", Multiply = 0.9, Targets = { Player = true, NPC = true } }
        -- }
    },
    -- #endregion

    -- #region [S10] Shop catalog
    --- Physical products for the Q menu. SpawnMenu.Tabs.shop controls purchase access too.
    Shop = {
        Distance = 128, -- Maximum reach in Source units for purchases and individual sales.
        SellAllMessage = "bw_SellAll", -- Private offer sent only to the requesting seller.
        SellAllLifetime = 30, -- Seconds before a pending offer expires.
        UpgradeAllMessage = "bw_UpgradeAll", -- Private count and exact total for the requesting player.
        UpgradeAllRadius = 256, -- Source units from the player's position to the closest equipment surface.
        UpgradeAllLifetime = 30, -- Seconds to confirm before a fresh quote is required.
        FreezeOnPurchase = true, -- Vehicles and equipment with FreezeDisabled always stay mobile.
        RefundsEnabled = true, -- Cover new purchases and automatic refunds. Pending payouts wait while disabled.
        DestructionPercent = 25, -- Enemy reward from the purchase and paid upgrades, excluding bank deposits.

        --- Percent of the price including paid upgrades returned at full health by the seller's current role.
        --- Unlisted roles use the user rate. Damage reduces the refund before rounding down to whole units.
        SellPercent = { user = 50, vip = 50, moderator = 50, admin = 50, superadmin = 50 },

        --- Each role can buy items available to its shop parent and all preceding roles.
        --- Unlisted roles follow their normal Inherits field. This only affects purchases.
        RoleParents = {
            vip = "user",
            moderator = "vip",
            admin = "moderator",
            superadmin = "admin"
        },

        --- Silk icons for the sidebar, keyed by the group IDs in Text.Shop.Groups.
        GroupIcons = {
            generators = "lightning", printers = "printer", base = "house",
            defense = "shield", combat = "gun", supplies = "package"
        },

        --- Sections keep their list order. Items appear cheapest first, with ties in list order.
        --- IDs must be unique across the shop.
        --- Group assigns a section to a sidebar entry. The first occurrence sets the entry's position.
        --- Prices are positive whole currency units. Quote values above 9007199254740991 for exact arithmetic.
        --- Level and Role are inclusive minimums. Limit caps live copies per owner for that ID.
        --- Class selects a scripted entity. Omit it for prop_physics. Both use the matching Sandbox limit.
        --- Set FreezeOnPurchase on an item to override the shop default for that product.
        --- Generator arguments are ID suffix, model without models/ or .mdl, price, minimum level,
        --- output in watts, radius in Source units, starting HP and optional minimum role.
        --- Printer arguments are ID suffix, price, minimum level, starting HP, watts, cash per stack,
        --- powered seconds per cycle, palette key, model material and optional minimum role.
        --- Turret arguments are ID suffix, price, minimum level, per-model limit, weapon model,
        --- starting and fully upgraded ratings, and optional minimum role.
        Categories = {
            -- #region [Q01] Generators
            --- Industrial units introduce the first generators at the starting level.
            {
                ID = "generators_1", Group = "generators",
                --- Ordered by increasing output and decreasing model size. All models unlock by player level.
                Items = {
                    generator("atlas", "props_lab/hev_machine", 1000, 1, 25, 256, 150),
                    generator("diesel", "props_vehicles/generatortrailer01", 1500, 1, 40, 272, 175),
                    generator("grid", "props_silo/transformer", 2100, 6, 55, 288, 200),
                    generator("forge", "props_silo/processor", 2700, 12, 75, 304, 225),
                    generator("dynamo", "props_lab/generatorconsole", 3500, 20, 100, 320, 250),
                    generator("relay", "props_combine/combine_interface001", 4250, 30, 125, 336, 275),
                    generator("turbine", "xqm/jetenginemedium", 5100, 40, 150, 352, 300),
                    generator("cyclone", "props_combine/combine_mortar01b", 6000, 52, 180, 368, 325)
                }
            },
            --- Compact generators cover larger rooms from level 52.
            {
                ID = "generators_2", Group = "generators",
                --- Ordered by increasing output and decreasing model size. All models unlock by player level.
                Items = {
                    generator("volt", "props_c17/substation_transformer01d", 7200, 66, 220, 384, 350),
                    generator("arc", "props_combine/breenconsole", 8500, 80, 265, 400, 375),
                    generator("flux", "props_lab/powerbox01a", 10000, 95, 320, 416, 400),
                    generator("solar", "props_combine/combine_light001a", 12000, 115, 390, 432, 425),
                    generator("rotor", "vehicle/vehicle_engine_block", 14500, 140, 475, 448, 450),
                    generator("vortex", "props_c17/trappropeller_engine", 17000, 165, 570, 464, 475),
                    generator("coil", "props_c17/utilityconducter001", 20000, 190, 680, 480, 500),
                    generator("plasma", "props_lab/incubatorplug", 24000, 220, 825, 496, 515)
                }
            },
            --- Miniature generators supply the highest loads from level 250.
            {
                ID = "generators_3", Group = "generators",
                --- Ordered by increasing output and decreasing model size. All models unlock by player level.
                Items = {
                    generator("ion", "maxofs2d/thruster_projector", 28000, 250, 1000, 512, 525),
                    generator("orbit", "maxofs2d/hover_rings", 33000, 290, 1200, 528, 540),
                    generator("pulse", "maxofs2d/hover_basic", 39000, 330, 1450, 544, 550),
                    generator("quasar", "maxofs2d/hover_classic", 46000, 390, 1750, 560, 565),
                    generator("photon", "props_combine/combinebutton", 54000, 500, 2100, 576, 575),
                    generator("nova", "props_lab/powerbox02c", 63000, 620, 2500, 592, 590),
                    generator("quantum", "props_lab/tpplug", 75000, 780, 3000, 608, 600),
                    generator("nano", "items/battery", 90000, 930, 3600, 624, 625)
                }
            },
            -- #endregion

            -- #region [Q02] Printers
            --- Tier 1 printers offer a range of cycle times and power demands.
            {
                ID = "printers_1", Group = "printers",
                --- Alternative models trade power demand and cycle time against price.
                Items = {
                    printer("copper", 1000, 1, 150, 20, 40, 30, "Orange", "models/props_c17/consolebox03a"),
                    printer("lucky", 2300, 24, 200, 30, 60, 30, "LightGreen", "phoenix_storms/wire/pcb_green"),
                    printer("tin", 1400, 6, 160, 22, 45, 30, "Gray200", "phoenix_storms/metal_plate"),
                    printer("iron", 1800, 12, 170, 25, 42, 25, "Gray400", "phoenix_storms/grey_steel"),
                    printer("zinc", 2200, 19, 180, 28, 57, 30, "LightSky", "models/props_pipes/guttermetal01a"),
                    printer("brass", 2650, 28, 190, 30, 52, 25, "Amber", "phoenix_storms/metalset_1-2"),
                    printer("cobalt", 3200, 37, 200, 32, 56, 24, "Blue", "phoenix_storms/blue_steel"),
                    printer("nickel", 3800, 48, 210, 35, 77, 30, "LightGreen", "phoenix_storms/metalbox"),
                    printer("bronze", 4500, 61, 220, 38, 76, 27, "LightOrange", "phoenix_storms/metal"),
                    printer("steel", 5200, 75, 230, 40, 74, 24, "Gray300", "phoenix_storms/metalbox2"),
                    printer("silver", 2450, 24, 200, 30, 60, 30, "Gray100", "phoenix_storms/simplymetallic1"),
                    printer("gold", 3600, 43, 220, 35, 62, 25, "Yellow", "phoenix_storms/white_brushes"),
                    printer("titanium", 5300, 75, 250, 42, 61, 20, "LightBlue", "phoenix_storms/pack2/panel")
                }
            },
            --- Tier 2 printers offer a range of cycle times and power demands.
            {
                ID = "printers_2", Group = "printers",
                --- Alternative models trade power demand and cycle time against price.
                Items = {
                    printer("jade", 6200, 90, 260, 50, 100, 30, "Green", "hunter/myplastic"),
                    printer("topaz", 7100, 104, 270, 55, 101, 28, "LightAmber", "phoenix_storms/indenttiles_1-2"),
                    printer("quartz", 8200, 121, 280, 60, 94, 24, "LightPink", "phoenix_storms/plastic"),
                    printer("coral", 9400, 139, 290, 70, 127, 30, "Rose", "phoenix_storms/tiles2"),
                    printer("beryl", 10800, 155, 300, 80, 124, 27, "LightLime", "phoenix_storms/indenttiles2"),
                    printer("opal", 12400, 172, 310, 90, 118, 24, "LightCyan", "phoenix_storms/mat/mat_phx_plastic"),
                    printer("amethyst", 14500, 192, 320, 100, 160, 30, "Violet", "phoenix_storms/mat/mat_phx_plastic2"),
                    printer("garnet", 17000, 212, 330, 110, 156, 27, "Red", "phoenix_storms/red"),
                    printer("sapphire", 20000, 235, 340, 125, 150, 24, "Sky", "phoenix_storms/bluemetal"),
                    printer("ruby", 11600, 164, 310, 85, 143, 30, "LightRed", "phoenix_storms/wire/pcb_red"),
                    printer("emerald", 15750, 203, 330, 105, 139, 25, "LightTeal", "phoenix_storms/wire/pcb_green"),
                    printer("diamond", 20750, 235, 360, 135, 124, 20, "White", "phoenix_storms/chrome")
                }
            },
            --- Tier 3 printers offer a range of cycle times and power demands.
            {
                ID = "printers_3", Group = "printers",
                --- Alternative models trade power demand and cycle time against price.
                Items = {
                    printer("lunar", 23500, 255, 370, 150, 202, 30, "Cyan", "phoenix_storms/wire/pcb_blue"),
                    printer("comet", 27000, 276, 385, 175, 203, 28, "LightYellow", "phoenix_storms/future_vents"),
                    printer("pulsar", 31500, 298, 400, 200, 188, 24, "Purple", "phoenix_storms/mat/mat_phx_carbonfiber"),
                    printer("zenith", 36500, 321, 415, 230, 253, 30, "Indigo", "phoenix_storms/mat/mat_phx_carbonfiber2"),
                    printer("aurora", 42500, 345, 430, 260, 246, 27, "Teal", "phoenix_storms/mat/mat_phx_metallic"),
                    printer("eclipse", 48500, 370, 450, 300, 235, 24, "LightViolet", "phoenix_storms/mat/mat_phx_metallic2"),
                    printer("nebula", 56500, 396, 470, 340, 318, 30, "Pink", "phoenix_storms/simplymetallic2"),
                    printer("altair", 66000, 423, 490, 390, 309, 27, "Lime", "phoenix_storms/pack2/metalbox2"),
                    printer("cosmos", 78000, 450, 510, 450, 360, 24, "LightIndigo", "phoenix_storms/spheremappy"),
                    printer("vega", 45500, 358, 440, 280, 283, 30, "LightRose", "phoenix_storms/white"),
                    printer("solstice", 64000, 418, 480, 370, 281, 25, "LightPurple", "phoenix_storms/pack2/chrome"),
                    printer("infinity", 73000, 450, 550, 500, 291, 20, "Gray50", "models/debug/debugwhite3")
                }
            },
            -- #endregion

            -- #region [Q03] Base equipment
            --- All players can buy powered stations and standalone storage.
            {
                ID = "equipment", Group = "base",
                --- PowerUsage is the continuous draw in watts, independent of level and use.
                Items = {
                    --- A single live pad follows its current owner across transfers.
                    {
                        ID = "bw_spawnpoint", Class = "bw_spawnpoint", Model = "models/props_trainstation/trainstation_clock001.mdl",
                        Price = 1800, Level = 10, Limit = 1, PowerUsage = 15, InitialHealth = 250
                    },
                    --- One powered console per owner supports every nearby faction member.
                    {
                        ID = "bw_radar", Class = "bw_radar", Model = "models/props_combine/combine_interface003.mdl",
                        Price = 3000, Level = 20, Limit = 1, PowerUsage = 15, InitialHealth = 250
                    },
                    --- The medical station shares one cooldown across all users.
                    {
                        ID = "bw_dispenser_health", Class = "bw_dispenser_health", Model = "models/props_combine/health_charger001.mdl",
                        Price = 1600, Level = 1, PowerUsage = 15, InitialHealth = 200, Dispenser = "health"
                    },
                    --- The ammo crate supplies reserve rounds without reloading the weapon.
                    {
                        ID = "bw_dispenser_ammo", Class = "bw_dispenser_ammo", Model = "models/items/ammocrate_smg1.mdl",
                        Price = 1200, Level = 1, PowerUsage = 10, InitialHealth = 180, Dispenser = "ammo"
                    },
                    --- One active order occupies the factory until its case clears the front tray.
                    {
                        ID = "bw_weapon_factory", Class = "bw_weapon_factory", Model = "models/props_wasteland/laundry_washer003.mdl",
                        Price = 3000, Level = 1, PowerUsage = 25, InitialHealth = 300
                    },
                    --- One prepaid random booster leaves through the vending machine's front slot.
                    {
                        ID = "bw_booster_factory", Class = "bw_booster_factory", Model = "models/props_interiors/vendingmachinesoda01a.mdl",
                        Price = 6000, Level = 115, PowerUsage = 25, InitialHealth = 300
                    },
                    --- Stores one weapon and its reserve ammunition per case.
                    {
                        ID = "bw_trashcan", Class = "bw_trashcan", Model = "models/props_junk/trashbin01a.mdl",
                        Price = 1000, Level = 1, InitialHealth = 200, Storage = "cases"
                    },
                    --- Keeps physical cash covered by the owner's shop refund until withdrawal.
                    {
                        ID = "bw_bank", Class = "bw_bank", Model = "models/props_c17/cashregister01a.mdl",
                        Price = 2000, Level = 1, InitialHealth = 300, Storage = "cash"
                    },
                    --- Voluntary cash only. The owner can collect without an Access Lock.
                    {
                        ID = "bw_donation_box", Class = "bw_donation_box", Model = "models/props_junk/cardboard_box002a.mdl",
                        Price = 500, Level = 1, Limit = 1, InitialHealth = 150, Storage = "cash"
                    },
                    --- One public audio source per buyer, independent of the power grid.
                    {
                        ID = "bw_radio", Class = "bw_radio", Model = "models/props_lab/citizenradio.mdl",
                        Price = 750, Level = 1, Limit = 1, InitialHealth = 150, Media = "radio"
                    },
                    --- The display is aligned to the recessed face of the stock PHX screen.
                    {
                        ID = "bw_tv", Class = "bw_tv", Model = "models/props_phx/rt_screen.mdl",
                        Price = 1500, Level = 1, Limit = 1, InitialHealth = 200, Media = "tv", BWInfoHeight = 50
                    }
                }
            },
            -- #endregion

            -- #region [Q04] Machines and logistics
            --- Powered automation uses the owner's property. Each radius scales with the equipment level.
            {
                ID = "machines", Group = "base",
                --- Prices, minimum levels, continuous watts, initial HP and per-owner limits precede each device's settings.
                Items = {
                    --- One sheet goes to the least stocked printer after each powered interval in seconds.
                    machine("paper_press", "props_lab/plotter", 1000, 1, 5, 180, 4, { Radius = 256, Interval = 5 }),
                    --- Both the destination bank and the loose printer cash must be within this many units.
                    machine("money_collector", "props_lab/reciever01b", 6500, 95, 25, 250, 3, { Radius = 256 }),
                    --- Only the highest speed bonus applies. Cooling removes heat points each second.
                    machine("printer_cooler", "props_c17/furnitureradiator001a", 1250, 1, 10, 250, 4,
                        { Radius = 256, Cooling = 5, Bonus = 10, Step = 2 }),
                    --- Cost is per restored HP. Rates are HP per second and Cap is a percentage of maximum HP.
                    machine("repair_station", "props_lab/partsbin01", 8000, 125, 35, 250, 2,
                        { Radius = 192, Cost = 1, Rate = 5, CombatTime = 10, CombatRate = 1, Cap = 50 }),
                    --- One extinguisher restores all charges. Only successful extinguishes consume a charge.
                    machine("fire_sprinkler", "props/cs_assault/firehydrant", 1500, 1, 10, 180, 4,
                        { Radius = 192, Charges = 5 }),
                    --- Beam length is measured in Source units. Cooldown limits repeated notifications in seconds.
                    machine("laser_alarm", "props/cs_office/projector", 800, 1, 5, 120, 6,
                        { Radius = 512, Directional = true, Cooldown = 5 }),
                    --- Physical cash is rounded down to whole units from the accepted item's base price.
                    machine("recycler", "props_c17/furniturewashingmachine001a", 2500, 35, 20, 220, 2, { Percent = 30 })
                }
            },
            --- Control stations and independent pairs of powered transport pads.
            {
                ID = "logistics", Group = "base",
                --- Limits apply per owner. The two types of pad never link to each other.
                Items = {
                    --- Additional percentage points of printer speed apply once within reach.
                    machine("overclock_station", "props_lab/harddrive01", 18000, 550, 50, 240, 4,
                        { Base = "bw_machine_base", Radius = 256, Speed = 22 }),
                    --- Multiple terminals let the owner operate equipment at either base.
                    machine("base_computer", "props/cs_office/computer", 3500, 45, 20, 220, 2, {}),
                    --- Forward and upward velocities use Source units per second in the pad's facing direction.
                    machine("launch_pad", "hunter/plates/plate1x1", 2000, 38, 20, 200, 4,
                        { Base = "bw_step_base", Directional = true, Forward = 540, Lift = 290, Cooldown = 1 }),
                    --- The receiver waits for a clear landing before accepting another item.
                    machine("item_teleporter", "props_phx/construct/metal_plate1", 6500, 120, 50, 250, 2,
                        { Base = "bw_pair_base" }),
                    --- Cooldown follows the passenger across all public pads.
                    machine("player_teleporter", "props_phx/construct/metal_plate1", 9500, 225, 100, 300, 2,
                        { Base = "bw_pair_base", Cooldown = 5 })
                }
            },
            -- #endregion

            -- #region [Q05] Defenses and traps
            --- Area defenses respect friendship, faction membership and active raid sides.
            {
                ID = "defenses", Group = "defense",
                --- Radii are in Source units, cooldowns and durations in seconds.
                Items = {
                    --- The shorter reach of the two posts limits the beam.
                    machine("tesla_fence", "props_combine/combine_light002a", 3500, 65, 40, 250, 2,
                        { Base = "bw_pair_base", Radius = 512, Damage = 18, Cooldown = 1 }),
                    --- Protection is the percentage absorbed for players. Recharge restores HP each second.
                    machine("shield_generator", "props_combine/combine_emitter01", 30000, 215, 150, 500, 1,
                        { Radius = 256, Capacity = 800, Step = 100, Protection = 35, Delay = 12, Recharge = 40 }),
                    --- Acceleration toward the trap in units per second per pulse.
                    machine("gravity_trap", "props_combine/combine_mine01", 6000, 100, 60, 200, 2,
                        { Base = "bw_trap_base", Radius = 180, Pull = 120, Cooldown = 0.3 }),
                    --- A single flash affects all visible intruders in range.
                    machine("flash_trap", "props/cs_militia/spotlight", 1750, 35, 10, 120, 3,
                        { Base = "bw_trap_base", Radius = 144, Duration = 1.5, Cooldown = 15 }),
                    --- Each affected player shares the rearm window across nearby disarm traps.
                    machine("disarm_trap", "props_combine/combinebutton", 6500, 125, 25, 180, 3,
                        { Base = "bw_trap_base", Radius = 128, Duration = 2, Cooldown = 15 }),
                    --- Contact with the top plate catches one enemy without preventing fire.
                    machine("bear_trap", "mechanics/gears/gear16x6", 1000, 6, 5, 120, 5,
                        { Base = "bw_step_base", Duration = 2, Cooldown = 15 }),
                    --- Upgrades increase detection range only up to the edge of the gas cloud.
                    machine("gas_trap", "props_junk/propane_tank001a", 4000, 60, 25, 160, 3,
                        { Base = "bw_trap_base", Radius = 110, Cooldown = 30 }),
                    --- Only the owner's turrets benefit from jammer suppression.
                    machine("anti_jammer", "props_lab/reciever01c", 8500, 85, 50, 250, 2,
                        { Base = "bw_machine_base", Radius = 256 }),
                    --- Opacity is the fraction of normal visibility for outsiders.
                    machine("cloaking_device", "props_lab/mobileprojector", 14000, 200, 80, 250, 2,
                        { Base = "bw_machine_base", Radius = 192, Opacity = 0.30 }),
                    --- The displayed amount has no monetary value and cannot be banked.
                    machine("fake_money", "props/cs_assault/money", 650, 12, nil, 30, 5,
                        { Base = "bw_fake_money_base", Radius = 140, Damage = 50, Amount = 500 })
                }
            },
            -- #endregion

            -- #region [Q06] Raid devices
            --- Single-use devices consume their receipt on activation and run independently of generators.
            {
                ID = "raid_devices", Group = "combat",
                --- Each buyer can have one of each device. Duration is measured in seconds after activation.
                Items = {
                    --- Suppress hostile turrets inside the radius without draining their batteries.
                    machine("turret_jammer", "props_lab/citizenradio", 3000, 85, nil, 100, 1, { Radius = 300, Duration = 15 }),
                    --- Drain caps the temporary reduction of one opposing generator in watts.
                    machine("power_leech", "props_c17/utilityconnecter006c", 2500, 80, nil, 120, 1,
                        { Radius = 192, Duration = 30, Drain = 100 }),
                    --- The fuse is the window for counterfire before power is cut for Duration seconds.
                    machine("emp_bomb", "combine_helicopter/helicopter_bomb01", 4500, 125, nil, 100, 1,
                        { RaidOnly = true, Radius = 300, Fuse = 3, Duration = 10 }),
                    --- Each second reduces charge on the original generator without damaging its casing.
                    machine("shield_disruptor", "props_combine/combine_interface001a", 6000, 215, nil, 150, 1,
                        { RaidOnly = true, Radius = 400, Disrupt = 100, Duration = 15 }),
                    --- A single scan samples positions once, including equipment outside the attacker's PVS.
                    machine("raid_scanner", "props_combine/combine_smallmonitor001", 1500, 20, nil, 100, 1,
                        { RaidOnly = true, Radius = 600, Duration = 10 }),
                    --- Apply damage once per second to the original prop directly in front of the drill.
                    machine("breach_drill", "xqm/jetengine", 2500, 20, nil, 150, 1,
                        { Radius = 96, Directional = true, Duration = 30, Damage = 15 })
                }
            },
            -- #endregion

            -- #region [Q07] Turrets
            --- Entry turrets offer sustained fire, rapid fire and bursts.
            {
                ID = "turrets", Group = "defense",
                --- Each entry gives the first and last ratings in Source units, damage and seconds.
                --- Shot costs in joules are listed in upgrade order.
                Items = {
                    turret("basic", 2800, 6, 4, "weapons/w_irifle",
                        --- Starting basic ratings and battery cost before upgrades.
                        {
                            Range = 800, Damage = 8, LockTime = 0.60, Interval = 0.20,
                            --- Battery cost per shot at each installed rank in joules.
                            Cost = { 5, 5, 4, 4, 4 }
                        },
                        --- Maximum basic range and damage, with the shortest acquisition and shot times.
                        { Range = 1000, Damage = 10, LockTime = 0.20, Interval = 0.17 }),
                    turret("smg", 3500, 25, 4, "weapons/w_smg1",
                        --- Starting smg ratings and battery cost before upgrades.
                        {
                            Range = 600, Damage = 5, LockTime = 0.40, Interval = 0.10,
                            --- Battery cost per shot at each installed rank in joules.
                            Cost = { 5, 5, 4, 4, 3 }
                        },
                        --- Maximum smg range and damage, with the shortest acquisition and shot times.
                        { Range = 800, Damage = 6, LockTime = 0.20, Interval = 0.09 }),
                    turret("burst", 3500, 25, 4, "weapons/w_pistol",
                        --- Starting burst ratings and battery cost before upgrades.
                        {
                            Range = 750, Damage = 11, LockTime = 0.40, Interval = 0.10,
                            --- Battery cost per shot at each installed rank in joules.
                            Cost = { 6, 6, 5, 5, 4 }
                        },
                        --- Maximum burst range and damage, with the shortest acquisition and shot times.
                        { Range = 950, Damage = 14, LockTime = 0.20, Interval = 0.08 })
                }
            },
            --- Heavy turrets offer range falloff and splash damage.
            {
                ID = "turrets_2", Group = "defense",
                --- Each entry gives the first and last ratings in Source units, damage and seconds.
                --- Shot costs in joules are listed in upgrade order.
                Items = {
                    turret("shotgun", 5500, 75, 2, "weapons/w_shotgun",
                        --- Starting shotgun ratings and battery cost before upgrades.
                        {
                            Range = 450, Damage = 40, LockTime = 0.40, Interval = 0.70,
                            --- Battery cost per shot at each installed rank in joules.
                            Cost = { 12, 12, 11, 11, 10 }
                        },
                        --- Maximum shotgun range and damage, with the shortest acquisition and shot times.
                        { Range = 550, Damage = 48, LockTime = 0.20, Interval = 0.62 }),
                    turret("magnum", 6500, 105, 2, "weapons/w_357",
                        --- Starting magnum ratings and battery cost before upgrades.
                        {
                            Range = 950, Damage = 45, LockTime = 0.70, Interval = 0.90,
                            --- Battery cost per shot at each installed rank in joules.
                            Cost = { 15, 15, 14, 14, 13 }
                        },
                        --- Maximum magnum range and damage, with the shortest acquisition and shot times.
                        { Range = 1150, Damage = 53, LockTime = 0.30, Interval = 0.80 }),
                    turret("plasma", 7000, 105, 2, "weapons/w_physics",
                        --- Starting plasma ratings and battery cost before upgrades.
                        {
                            Range = 700, Damage = 30, LockTime = 0.60, Interval = 0.80,
                            --- Battery cost per shot at each installed rank in joules.
                            Cost = { 16, 16, 15, 15, 14 }
                        },
                        --- Maximum plasma range and damage, with the shortest acquisition and shot times.
                        { Range = 900, Damage = 38, LockTime = 0.30, Interval = 0.72 })
                }
            },
            --- Advanced turrets add long range, wall penetration and a focus beam.
            {
                ID = "turrets_3", Group = "defense",
                --- Each entry gives the first and last ratings in Source units, damage and seconds.
                --- Shot costs in joules are listed in upgrade order.
                Items = {
                    turret("crossbow", 9500, 155, 1, "weapons/w_crossbow",
                        --- Starting crossbow ratings and battery cost before upgrades.
                        {
                            Range = 1400, Damage = 75, LockTime = 1.20, Interval = 1.50,
                            --- Battery cost per shot at each installed rank in joules.
                            Cost = { 24, 24, 23, 23, 22 }
                        },
                        --- Maximum crossbow range and damage, with the shortest acquisition and shot times.
                        { Range = 1800, Damage = 88, LockTime = 0.80, Interval = 1.36 }),
                    turret("tesla", 10000, 175, 1, "props_c17/utilityconnecter006b",
                        --- Starting tesla ratings and battery cost before upgrades.
                        {
                            Range = 300, Damage = 15, LockTime = 0.60, Interval = 0.75,
                            --- Battery cost per shot at each installed rank in joules.
                            Cost = { 15, 15, 14, 14, 13 }
                        },
                        --- Maximum tesla range and damage, with the shortest acquisition and shot times.
                        { Range = 400, Damage = 18, LockTime = 0.40, Interval = 0.66 }),
                    turret("beam", 11500, 185, 1, "props_lab/tpplug",
                        --- Starting beam ratings and battery cost before upgrades.
                        {
                            Range = 850, Damage = 5, LockTime = 0.60, Interval = 0.15,
                            --- Battery cost per shot at each installed rank in joules.
                            Cost = { 5, 5, 5, 4, 4 }
                        },
                        --- Maximum beam range and damage, with the shortest acquisition and shot times.
                        { Range = 1050, Damage = 6, LockTime = 0.20, Interval = 0.15 })
                }
            },
            -- #endregion

            -- #region [Q08] Weapons
            --- Weapon cases are public pickups. The server packs the catalog weapon class and reserve ammunition.
            {
                ID = "weapons", Group = "combat",
                --- Place the physical case using its own bounds and preview the weapon on the card.
                Items = {
                    --- Immediate sidearm orders carry the same reserve as the cheaper factory recipe.
                    {
                        ID = "weapon_pistol", Class = "spawned_weapon", Model = "models/weapons/w_suitcase_passenger.mdl",
                        Price = 1500, Level = 1, Ammo = 36, FreezeOnPurchase = false
                    },
                    --- The direct revolver price includes delivery without factory power or production time.
                    {
                        ID = "weapon_357", Class = "spawned_weapon", Model = "models/weapons/w_suitcase_passenger.mdl",
                        Price = 6000, Level = 1, Ammo = 12, FreezeOnPurchase = false
                    },
                    --- One charge per paid case, including repeat purchases with the weapon equipped.
                    {
                        ID = "bw_weapon_gas_grenade", Class = "spawned_weapon", Model = "models/weapons/w_suitcase_passenger.mdl",
                        Price = 650, Level = 12, Ammo = 1, FreezeOnPurchase = false
                    },
                    --- One reusable blowtorch with no ammunition or ownership restriction on pickup.
                    {
                        ID = "bw_weapon_blowtorch", Class = "spawned_weapon", Model = "models/weapons/w_suitcase_passenger.mdl",
                        Price = 1500, Level = 1, FreezeOnPurchase = false
                    }
                }
            },
            -- #endregion

            -- #region [Q09] Supplies and boosters
            --- Portable supplies work without power and disappear only after a successful use.
            {
                ID = "supplies", Group = "supplies",
                --- Supply action, mounted model path without prefix or extension, and price per item.
                Items = {
                    supply("ammo", "items/boxmrounds", 100, 1),
                    supply("medkit", "items/healthkit", 200, 1),
                    supply("armor", "items/battery", 350, 1),
                    supply("helmet", "nova/w_headgear", 750, 10),
                    supply("antiscan", "alyx_emptool_prop", 1000, 6, antiScanScale),
                    supply("repair", "props_c17/tools_wrench01a", 300, 1),
                    supply("extinguisher", "props/cs_office/fire_extinguisher", 100, 1),
                    supply("lock", "props_lab/keypad", 250, 1)
                }
            },
            --- Add a bw_booster_base subclass, its name and hint in Text, then list the class here.
            {
                ID = "boosters", Group = "supplies",
                --- Each jar has a direct price and a minimum level for purchase or production.
                Items = {
                    booster("bw_booster_double_jump", 14000, 38),
                    booster("bw_booster_regeneration", 10000, 10),
                    booster("bw_booster_speed", 15000, 15),
                    booster("bw_booster_painkiller", 45000, 85),
                    booster("bw_booster_rage", 40000, 85),
                    booster("bw_booster_nofall", 6000, 8),
                    booster("bw_booster_gasmask", 5000, 1),
                    booster("bw_booster_vampire", 35000, 95),
                    booster("bw_booster_armor_regen", 18000, 55),
                    booster("bw_booster_quiet", 12500, 35),
                    booster("bw_booster_assault", 30000, 60),
                    booster("bw_booster_repair", 7500, 15),
                    booster("bw_booster_magazine", 9000, 42),
                    booster("bw_booster_invis", 75000, 170),
                    booster("bw_booster_resurrection", 100000, 210),
                    booster("bw_booster_beacon", 25000, 100),
                    booster("bw_booster_anchor", 55000, 140),
                    booster("bw_booster_hologram", 16000, 50),
                    booster("bw_booster_evacuation", 50000, 148),
                    booster("bw_booster_dash", 32000, 118)
                }
            }
            -- #endregion
        }
    },
    -- #endregion

    -- #region [S11] Player appearance
    --- Allow visual player model replacements without installing content on the server.
    WorkshopModels = {
        Enabled = true,
        Message = "bw_WorkshopModels",
        Cooldown = 15, -- Minimum seconds between different Workshop items per player.
        MaxBytes = 64 * 1024 * 1024, -- Limit both advertised and unpacked item size.
        SessionBytes = 512 * 1024 * 1024, -- Bound client downloads across unique items per session.
        --- Set a decimal Workshop ID string to true to reject that item on both realms.
        Blocked = {}
    },

    --- Stores up to three distinct cosmetics per player and slot. Disabling cosmetics, a slot or an item
    --- hides the selection without deleting it. Keep IDs stable across edits and restarts.
    Cosmetics = {
        Enabled = true,
        MaxDist = 1500, -- Client draw distance in Source units. Zero hides all cosmetics.

        --- Limit player adjustments relative to the configured default on each local axis.
        --- Position uses quarter units up to +/-30, rotation uses whole degrees from 0 to 360.
        --- Size is a whole percentage of the model's Scale or the trail's Width.
        --- Length scales the path retained in motion. Lifetime scales the fade time once stopped.
        --- Each percentage pair uses 1 <= Min <= 100 <= Max <= 255. Set both to 100 to lock that slider.
        Fit = {
            OffsetLimit = 30, RotationLimit = 360, SizeMin = 50, SizeMax = 150,
            LengthMin = 50, LengthMax = 200, LifetimeMin = 50, LifetimeMax = 150
        },

        --- Disable the F4 shop, inventory and coin payouts without disturbing existing purchases or outfits.
        Shop = {
            Enabled = true,
            Message = "bw_CosmeticShop", -- Private requests and replies for the active F4 page.
            ModelPrice = 2000, -- Coins per individual Workshop model. The same card can be used again.
            --- Return a whole percentage of the current catalog price, rounded down to whole coins.
            --- Set a role to 0 to disable resale. Unlisted roles use the user rate. Maximum is 100.
            SellPercent = { user = 50, vip = 50, moderator = 50, admin = 50, superadmin = 50 }
        },

        --- Add a lowercase slot ID here to support another body point without changing SQLite.
        --- Use Origin for a stable point at the player's feet, oriented by yaw only.
        --- Otherwise use Attachment first if present, then Bone as a fallback. Missing anchors hide the slot.
        --- Optional Offset (Vector in Source units) and Angles (Angle in degrees) are anchor-local.
        Slots = {
            --- Follow head movement independently of the face slot.
            head = { Enabled = true, Bone = "ValveBiped.Bip01_Head1" },
            --- Prefer the model's eye alignment when available.
            face = { Enabled = true, Attachment = "eyes", Bone = "ValveBiped.Bip01_Head1" },
            --- Anchor front accessories to the upper torso.
            chest = { Enabled = true, Bone = "ValveBiped.Bip01_Spine2" },
            --- Allow a separate selection on the back of the torso.
            back = { Enabled = true, Bone = "ValveBiped.Bip01_Spine2" },
            --- Follow the left shoulder without inheriting elbow motion.
            left_shoulder = { Enabled = true, Bone = "ValveBiped.Bip01_L_Clavicle" },
            --- Follow the right shoulder independently of the left.
            right_shoulder = { Enabled = true, Bone = "ValveBiped.Bip01_R_Clavicle" },
            --- Track the animated left hand.
            left_hand = { Enabled = true, Bone = "ValveBiped.Bip01_L_Hand" },
            --- Track the animated right hand.
            right_hand = { Enabled = true, Bone = "ValveBiped.Bip01_R_Hand" },
            --- Keep waist accessories aligned with the hips.
            waist = { Enabled = true, Bone = "ValveBiped.Bip01_Pelvis" },
            --- Start between the feet, just above the floor so footsteps never swing the ribbon sideways.
            trail = { Enabled = true, Origin = true, Offset = Vector(0, 0, 3) },
            --- Follow the left foot through the walk cycle.
            left_foot = { Enabled = true, Bone = "ValveBiped.Bip01_L_Foot" },
            --- Follow the right foot through the walk cycle.
            right_foot = { Enabled = true, Bone = "ValveBiped.Bip01_R_Foot" }
        },

        --- Map stable item IDs to visual definitions. IDs use lowercase letters, digits, _ or - (1-64 bytes).
        --- Each definition requires Slot and exactly one of Model (model path) or Trail (material path).
        --- Optional Offset and Angles are relative to the slot. Enabled defaults to true.
        --- Models accept Scale (default 1). Trails accept Width (8 units), Lifetime (0.5 seconds)
        --- and Color (a Palette key, default White). Any slot can carry either visual type.
        --- A personal RGB tint multiplies the model texture or replaces the trail RGB. Reset restores
        --- the original texture or current palette color. Players cannot change opacity.
        --- Server modules depend on "cosmetics" and call Equip(ply, itemID) after checking ownership.
        --- GetLayer(ply, itemID) returns the occupied or first free key (head, head:2 or head:3).
        --- Use Unequip(ply, key) to clear a selection and GetEquipped(ply, key) to read it.
        --- To sell a custom model or trail, copy a definition under a unique ID, set a positive
        --- whole Price in coins and add its name to Text.Cosmetics.Items. Omit Price for non-shop items.
        --- Trails group together, head models appear under Hats and other models under Accessories.
        --- Addon assets use the same paths as built-in content. Mount the addon for all players first.
        Items = {
            --- Example addon hat. Add custom_hat to Text.Cosmetics.Items before enabling the listing.
            -- custom_hat = {
            --     Price = 400, Slot = "head", Model = "models/my_addon/hat.mdl",
            --     Offset = Vector(5, 0, 0), Angles = Angle(90, 0, 0), Scale = 0.9
            -- },
            --- Example trail. Add custom_trail to Text.Cosmetics.Items and use a mounted beam material.
            -- custom_trail = {
            --     Price = 600, Slot = "trail", Trail = "my_addon/ribbon",
            --     Offset = Vector(0, 0, -2), Width = 8, Lifetime = 0.6, Color = "Cyan"
            -- },

            --- Fit the hat to the head bone of your player model using the local offset and rotation.
            top_hat = {
                Enabled = true, Price = 250, Slot = "head",
                Model = "models/player/items/humans/top_hat.mdl",
                Offset = Vector(-0.78, -1.46, 0), -- Local X, Y and Z in Source units.
                Angles = Angle(90, 10, 0),        -- Pitch, yaw and roll in degrees.
                Scale = 1                         -- 1 keeps the original size.
            },
            --- Use the same human head alignment as the top hat.
            graduation_cap = {
                Price = 350, Slot = "head", Model = "models/player/items/humans/graduation_cap.mdl",
                Offset = Vector(-0.78, -1.46, 0), Angles = Angle(90, 10, 0)
            },
            --- Lift the brim above the hairline.
            chef_hat = {
                Price = 450, Slot = "head", Model = "models/chefhat.mdl",
                Offset = Vector(5, -0.5, 0), Angles = Angle(90, 10, 0)
            },
            --- Scale the prop down to the width of a hat.
            traffic_cone = {
                Price = 250, Slot = "head", Model = "models/props_junk/trafficcone001a.mdl",
                Offset = Vector(12, 0.6, 0), Angles = Angle(90, 10, 0), Scale = 0.55
            },
            --- Invert the bucket so the open rim rests above the eyes.
            bucket_helm = {
                Price = 250, Slot = "head", Model = "models/props_junk/metalbucket01a.mdl",
                Offset = Vector(8.5, 0.5, 0), Angles = Angle(90, 10, 180), Scale = 0.63
            },
            --- Keep the wider edge of the shade at the hairline.
            lamp_hat = {
                Price = 350, Slot = "head", Model = "models/props_c17/lampshade001a.mdl",
                Offset = Vector(9, 0.6, 0), Angles = Angle(90, 10, 0), Scale = 0.8
            },
            --- Center the ring horizontally on the crown.
            donut_hat = {
                Price = 450, Slot = "head", Model = "models/noesis/donut.mdl",
                Offset = Vector(8, 0.4, 0), Angles = Angle(90, 10, 0), Scale = 0.68
            },
            --- Sink the lower curve just into the top of the hair.
            melon_hat = {
                Price = 600, Slot = "head", Model = "models/props_junk/watermelon01.mdl",
                Offset = Vector(10.5, 0.9, 0), Angles = Angle(90, 10, 0), Scale = 0.72
            },
            --- Keep the pot upright relative to the reference head pose.
            cactus_hat = {
                Price = 900, Slot = "head", Model = "models/props_lab/cactus.mdl",
                Offset = Vector(10, 0.9, 0), Angles = Angle(90, 10, 0), Scale = 0.75
            },
            --- Align the helmet opening with the face and leave room for the ears.
            patrol_helmet = {
                Price = 1100, Slot = "head", Model = "models/barneyhelmet.mdl",
                Offset = Vector(2.6, -0.5, 0), Angles = Angle(0, -80, -90), Scale = 1.08
            },
            --- Align the mask's vertical axis with the head bone. No coin price or saved selection.
            combat_helmet = {
                Slot = "head", Model = "models/nova/w_headgear.mdl",
                Angles = Angle(-90, 0, -90)
            },
            --- Mount the jammer vertically on the wearer's front-left hip with the illuminated face out.
            combat_antiscan = {
                Slot = "waist", Model = "models/alyx_emptool_prop.mdl",
                Offset = Vector(4.6, 0.6, 5), Angles = Angle(0, 90, 12), Scale = antiScanScale
            },
            --- Sink the bottom of the carton slightly into the hair.
            takeout_hat = {
                Price = 35, Slot = "head", Model = "models/props_junk/garbage_takeoutcarton001a.mdl",
                Offset = Vector(10.8, 0.2, 0), Angles = Angle(90, 10, 0), Scale = 0.8
            },
            --- Center the bowl so the handle sticks out to the side.
            pan_hat = {
                Price = 60, Slot = "head", Model = "models/props_c17/metalpot002a.mdl",
                Offset = Vector(7.4, -0.4, 3.2), Angles = Angle(90, 10, 180), Scale = 0.7
            },
            --- The pivot is at the narrow end of the inverted pot.
            clay_hat = {
                Price = 90, Slot = "head", Model = "models/props_junk/terracotta01.mdl",
                Offset = Vector(12.4, 0.8, -0.5), Angles = Angle(90, 10, 180), Scale = 0.59
            },
            --- Keep the paint tin above eye level.
            paint_hat = {
                Price = 125, Slot = "head", Model = "models/props_junk/metal_paintcan001a.mdl",
                Offset = Vector(9.4, 0, 0), Angles = Angle(90, 10, 180), Scale = 0.81
            },
            --- Leave both handles visible above the ears.
            pot_helm = {
                Price = 125, Slot = "head", Model = "models/props_c17/metalpot001a.mdl",
                Offset = Vector(8.9, 0.4, 0), Angles = Angle(90, 10, 180), Scale = 0.69
            },
            --- Compensate for the handle shifting the mug's center.
            coffee_hat = {
                Price = 180, Slot = "head", Model = "models/props_junk/garbage_coffeemug001a.mdl",
                Offset = Vector(11, 0.2, -1.3), Angles = Angle(0, -80, -90), Scale = 1.45
            },
            --- Reduce the shipping crate to the width of the head.
            crate_hat = {
                Price = 180, Slot = "head", Model = "models/props_junk/wood_crate001a.mdl",
                Offset = Vector(9.8, 0.2, 0), Angles = Angle(90, 10, 0), Scale = 0.24
            },
            --- Nest the rounded base in the hair.
            egg_hat = {
                Price = 450, Slot = "head", Model = "models/props_phx/misc/egg.mdl",
                Offset = Vector(6.3, -0.5, 0), Angles = Angle(90, 10, 0), Scale = 1.55
            },
            --- Turn the bun across the forehead.
            hotdog_hat = {
                Price = 450, Slot = "head", Model = "models/food/hotdog.mdl",
                Offset = Vector(6.8, -0.4, 0), Angles = Angle(0, -80, -90), Scale = 0.95
            },
            --- Balance the ball on the crown.
            soccer_hat = {
                Price = 450, Slot = "head", Model = "models/props_phx/misc/soccerball.mdl",
                Offset = Vector(10.8, 0.1, 0), Angles = Angle(90, 10, 0), Scale = 0.45
            },
            --- Keep the bottom bun level with the hairline.
            burger_hat = {
                Price = 450, Slot = "head", Model = "models/food/burger.mdl",
                Offset = Vector(6.6, -0.4, 0), Angles = Angle(90, 10, 0), Scale = 1.45
            },
            --- Lift the blades clear of the hair while keeping the hub seated.
            propeller_hat = {
                Price = 600, Slot = "head", Model = "models/props_phx/misc/propeller3x_small.mdl",
                Offset = Vector(7.2, -0.6, 0), Angles = Angle(90, 10, 0), Scale = 0.145
            },
            --- Rest the globe's stand on the crown.
            globe_hat = {
                Price = 600, Slot = "head", Model = "models/props_combine/breenglobe.mdl",
                Offset = Vector(11.4, 0.2, 0), Angles = Angle(90, 10, 0), Scale = 0.52
            },
            --- Aim the shade forward and keep the base level.
            desk_lamp_hat = {
                Price = 750, Slot = "head", Model = "models/props_lab/desklamp01.mdl",
                Offset = Vector(11.5, 0.4, 0), Angles = Angle(0, -80, -90), Scale = 0.55
            },
            --- Face the lights forward and bury the lower bracket in the hair.
            signal_hat = {
                Price = 750, Slot = "head", Model = "models/props_c17/traffic_light001a.mdl",
                Offset = Vector(12.6, 0.5, 0), Angles = Angle(0, -80, -90), Scale = 0.31
            },
            --- Use the flat chess base as the brim.
            king_hat = {
                Price = 900, Slot = "head", Model = "models/props_phx/games/chess/black_king.mdl",
                Offset = Vector(6.8, -0.4, 0), Angles = Angle(90, 10, 0), Scale = 0.24
            },
            --- Enclose the head in the CRT casing with the screen facing out.
            monitor_helm = {
                Price = 900, Slot = "head", Model = "models/props_lab/monitor01b.mdl",
                Offset = Vector(2.8, -1, 0), Angles = Angle(0, -80, -90), Scale = 1.03
            },
            --- Leave a visible gap between the gear and the hair.
            gear_halo = {
                Price = 1100, Slot = "head", Model = "models/mechanics/gears2/gear_36t1.mdl",
                Offset = Vector(10.3, 0.1, 0), Angles = Angle(90, 10, 0), Scale = 0.15
            },
            --- Use the helmet's native head pivot and correct its local roll.
            metro_helm = {
                Price = 1350, Slot = "head", Model = "models/nova/w_headgear.mdl",
                Angles = Angle(0, 0, -90)
            },
            --- Raise the claws at the sides without exposing the crown.
            headcrab_hat = {
                Price = 1350, Slot = "head", Model = "models/nova/w_headcrab.mdl",
                Offset = Vector(1.4, 0, 0), Angles = Angle(0, 0, -90), Scale = 0.86
            },

            --- Clip the cell vertically to the left side of the belt.
            power_cell = {
                Price = 250, Slot = "waist", Model = "models/items/battery.mdl",
                Offset = Vector(6.7, -3, 2), Angles = Angle(-90, 0, -90), Scale = 0.62
            },
            --- Mount the camera at the front of the upper torso.
            chest_camera = {
                Price = 350, Slot = "chest", Model = "models/maxofs2d/camera.mdl",
                Offset = Vector(0, 6.5, 0), Angles = Angle(90, 0, 0), Scale = 0.75
            },
            --- Face the dial outward like a pendant.
            clock_medallion = {
                Price = 450, Slot = "chest", Model = "models/props_c17/clock01.mdl",
                Offset = Vector(3, 5, 0), Angles = Angle(90, 90, 0), Scale = 0.43
            },
            --- Balance the small balloon animal on the outer left shoulder.
            balloon_dog = {
                Price = 450, Slot = "left_shoulder", Model = "models/balloons/balloon_dog.mdl",
                Offset = Vector(5.5, 2.3, 0), Angles = Angle(-90, -74, 0), Scale = 0.38
            },
            --- Seat the doll on the left shoulder near the end of the clavicle.
            hula_doll = {
                Price = 600, Slot = "left_shoulder", Model = "models/props_lab/huladoll.mdl",
                Offset = Vector(5, 2, 0), Angles = Angle(0, 16, -90), Scale = 1.3
            },
            --- Perch the bird on the opposite shoulder from the doll.
            shoulder_crow = {
                Price = 750, Slot = "right_shoulder", Model = "models/crow.mdl",
                Offset = Vector(5.5, 2.4, 0), Angles = Angle(90, 106, 0), Scale = 0.55
            },
            --- Strap the broad side of the case against the back.
            case_pack = {
                Price = 600, Slot = "back", Model = "models/props_c17/briefcase001a.mdl",
                Offset = Vector(0, -7, 0), Angles = Angle(90, 0, 0), Scale = 0.82
            },
            --- Keep the blade parallel to the back as a flat decoration.
            saw_pack = {
                Price = 900, Slot = "back", Model = "models/props_junk/sawblade001a.mdl",
                Offset = Vector(1, -5.8, 0), Angles = Angle(90, -90, 0), Scale = 0.56
            },
            --- Turn the radio face outward on the upper back.
            field_radio = {
                Price = 1100, Slot = "back", Model = "models/props_lab/citizenradio.mdl",
                Offset = Vector(-3, 0, -7), Angles = Angle(90, 0, 0), Scale = 0.48
            },
            --- Lower the anchor to center the star between the shoulder blades.
            star_pack = {
                Price = 1350, Slot = "back", Model = "models/balloons/balloon_star.mdl",
                Offset = Vector(-3, -6.5, 0), Angles = Angle(0, -89, -90), Scale = 0.58
            },

            --- Align the sensor bar with the eyes and clear the bridge of the nose.
            sensor_visor = {
                Price = 600, Slot = "face", Model = "models/maxofs2d/motion_sensor.mdl",
                Offset = Vector(2, 0, -1.6), Angles = Angle(0, 180, 0), Scale = 0.36
            },
            --- Recess the pivot behind the eyes so only the faceplate projects forward.
            patrol_mask = {
                Price = 900, Slot = "face", Model = "models/barneyhelmet_faceplate.mdl",
                Offset = Vector(-3.1, 0.2, -1), Angles = Angle(0, 90, 0), Scale = 1.1
            },
            --- Turn the shackle upright and keep the wide side against the chest.
            lock_charm = {
                Price = 60, Slot = "chest", Model = "models/props_wasteland/prison_padlock001a.mdl",
                Offset = Vector(3.8, 8.2, 0), Angles = Angle(0, 90, 90), Scale = 0.45
            },
            --- Keep the keys visible on the left breast.
            keypad_badge = {
                Price = 350, Slot = "chest", Model = "models/props_lab/keypad.mdl",
                Offset = Vector(4.4, 8.3, 3.3), Angles = Angle(-90, 180, 0), Scale = 0.48
            },
            --- Center the lid on the sternum despite the kit's off-center pivot.
            medic_badge = {
                Price = 450, Slot = "chest", Model = "models/items/healthkit.mdl",
                Offset = Vector(3.7, 7.7, -1.85), Angles = Angle(-90, -90, 0), Scale = 0.35
            },
            --- Let the heart rise from its knot over the left breast.
            heart_badge = {
                Price = 600, Slot = "chest", Model = "models/balloons/balloon_classicheart.mdl",
                Offset = Vector(1.5, 8.6, 3), Angles = Angle(0, 90, 90), Scale = 0.31
            },
            --- Reduce the large logo to a lapel pin.
            gmod_badge = {
                Price = 900, Slot = "chest", Model = "models/maxofs2d/logo_gmod_b.mdl",
                Offset = Vector(4.5, 8.4, -3.3), Angles = Angle(-90, 180, 0), Scale = 0.035
            },

            --- Hang the can upright on the right hip.
            soda_belt = {
                Price = 35, Slot = "waist", Model = "models/props_junk/popcan01a.mdl",
                Offset = Vector(-6.9, -0.6, 2.1), Angles = Angle(0, 180, 90), Scale = 0.85
            },
            --- Let the handle hang below the left side of the belt.
            wrench_belt = {
                Price = 125, Slot = "waist", Model = "models/props_c17/tools_wrench01a.mdl",
                Offset = Vector(7, -2.3, 1), Angles = Angle(90, 0, 0), Scale = 0.55
            },
            --- Keep the flat tool against the right hip.
            pliers_belt = {
                Price = 350, Slot = "waist", Model = "models/props_c17/tools_pliers01a.mdl",
                Offset = Vector(-6.8, -2, 0), Angles = Angle(-90, 0, 0), Scale = 0.48
            },
            --- Raise the vial cap above the belt line.
            vial_belt = {
                Price = 450, Slot = "waist", Model = "models/healthvial.mdl",
                Offset = Vector(6.9, -4, 2.5), Angles = Angle(0, 180, 90), Scale = 0.7
            },
            --- Tuck the narrow side of the box against the hip.
            shell_belt = {
                Price = 450, Slot = "waist", Model = "models/items/boxbuckshot.mdl",
                Offset = Vector(-6.7, -4, -1.5), Angles = Angle(0, 180, 90), Scale = 0.55
            },

            --- Perch the pigeon near the outside of the left clavicle.
            shoulder_pigeon = {
                Price = 180, Slot = "left_shoulder", Model = "models/pigeon.mdl",
                Offset = Vector(5.7, 1.9, 0.7), Angles = Angle(0, 16, -90), Scale = 0.5
            },
            --- Keep the horse facing forward on the right shoulder.
            shoulder_knight = {
                Price = 600, Slot = "right_shoulder", Model = "models/props_phx/games/chess/white_knight.mdl",
                Offset = Vector(5.2, 1.8, -0.8), Angles = Angle(0, -164, 90), Scale = 0.25
            },
            --- Shrink the wingspan to leave room beside the head.
            shoulder_gull = {
                Price = 600, Slot = "right_shoulder", Model = "models/seagull.mdl",
                Offset = Vector(5.8, 1.9, -0.6), Angles = Angle(0, -164, 90), Scale = 0.35
            },
            --- Sit the doll facing forward with its feet over the collar.
            shoulder_pal = {
                Price = 750, Slot = "left_shoulder", Model = "models/maxofs2d/companion_doll.mdl",
                Offset = Vector(5.7, 1.8, 0.5), Angles = Angle(-90, -74, 0), Scale = 0.31
            },
            --- Leave a gap below the hoverball so it floats above the shoulder.
            shoulder_orb = {
                Price = 750, Slot = "right_shoulder", Model = "models/dav0r/hoverball.mdl",
                Offset = Vector(5.1, 6, -0.6), Angles = Angle(0, -164, 90), Scale = 0.55
            },
            --- Float the scanner above the clavicle with the lens facing forward.
            shoulder_scanner = {
                Price = 1100, Slot = "left_shoulder", Model = "models/combine_scanner.mdl",
                Offset = Vector(5.1, 6.6, 1.5), Angles = Angle(0, 16, -90), Scale = 0.26
            },

            --- Keep the flat sign clear of the shoulder blades.
            sign_pack = {
                Price = 350, Slot = "back", Model = "models/props_c17/streetsign001c.mdl",
                Offset = Vector(0, -4.6, 0), Angles = Angle(-90, 180, 0), Scale = 0.78
            },
            --- Rest the recessed rim against the back with the tread facing out.
            tire_pack = {
                Price = 450, Slot = "back", Model = "models/props_phx/chrome_tire.mdl",
                Offset = Vector(0, -3.1, 0), Angles = Angle(90, -90, 0), Scale = 0.54
            },
            --- Angle the keys across the back like a shoulder strap.
            keyboard_pack = {
                Price = 450, Slot = "back", Model = "models/props_c17/computer01_keyboard.mdl",
                Offset = Vector(1, -4, 0), Angles = Angle(60, 0, 90), Scale = 0.86
            },
            --- Keep the tank vertical with the valve below the neck.
            tank_pack = {
                Price = 600, Slot = "back", Model = "models/props_junk/propane_tank001a.mdl",
                Offset = Vector(0, -5.7, 0), Angles = Angle(90, 0, 0), Scale = 0.62
            },
            --- Keep the handle above the case and the corners inside the arms.
            luggage_pack = {
                Price = 750, Slot = "back", Model = "models/props_c17/suitcase001a.mdl",
                Offset = Vector(-0.5, -6.5, 0), Angles = Angle(90, 0, 0), Scale = 0.65
            },
            --- Place the engraved face behind the wearer.
            stone_pack = {
                Price = 750, Slot = "back", Model = "models/props_c17/gravestone003a.mdl",
                Offset = Vector(-1, -4.6, 0), Angles = Angle(0, -90, -90), Scale = 0.48
            },
            --- Carry the board on a diagonal with its deck facing out.
            board_pack = {
                Price = 1100, Slot = "back", Model = "models/xqm/hoverboard.mdl",
                Offset = Vector(0, -4.5, 0), Angles = Angle(72, 0, 90), Scale = 0.26
            },
            --- The jetpack hangs from a pivot above the nozzles.
            jet_pack = {
                Price = 1350, Slot = "back", Model = "models/thrusters/jetpack.mdl",
                Offset = Vector(9, -6.3, 0.5), Angles = Angle(90, 0, 0), Scale = 0.97
            },

            --- Mount the button on the back of the left wrist.
            wrist_button = {
                Price = 125, Slot = "left_hand", Model = "models/maxofs2d/button_02.mdl",
                Offset = Vector(-1.2, 1.4, 0), Angles = Angle(0, 0, -90), Scale = 0.24
            },
            --- Run the hollow hub along the forearm to form a cuff.
            wrist_cuff = {
                Price = 350, Slot = "right_hand", Model = "models/props_phx/wheels/magnetic_large.mdl",
                Offset = Vector(-1.6, 0, 0), Angles = Angle(90, 0, 0), Scale = 0.095
            },
            --- Place the wheel on the outside of the left heel.
            left_skate = {
                Price = 90, Slot = "left_foot", Model = "models/props_phx/smallwheel.mdl",
                Offset = Vector(0, 2.2, 2.2), Scale = 0.25
            },
            --- Mirror the axle so the right wheel also faces outward.
            right_skate = {
                Price = 90, Slot = "right_foot", Model = "models/props_phx/smallwheel.mdl",
                Offset = Vector(0, 2.2, -2.2), Angles = Angle(0, 0, 180), Scale = 0.25
            },

            --- Move the trail origin relative to the feet and tune how quickly the tail fades.
            plasma_trail = {
                Enabled = true, Price = 250, Slot = "trail",
                Trail = "trails/plasma", -- Material path without materials/ or .vmt.
                Offset = Vector(0, 0, 0),
                Width = 10,              -- Starting width in Source units.
                Lifetime = 1.15,         -- Base seconds for both moving history and stationary fade at 100%.
                Color = "Cyan"           -- Key in BW.Config.Palette.
            },
            --- Keep the narrow laser close to the runner.
            laser_trail = { Price = 250, Slot = "trail", Trail = "trails/laser", Width = 6, Lifetime = 0.75, Color = "Red" },
            --- Tint the electric arcs violet.
            electric_trail = { Price = 250, Slot = "trail", Trail = "trails/electric", Width = 14, Lifetime = 1.2, Color = "Purple" },
            --- Leave a long amber smoke ribbon.
            smoke_trail = { Price = 450, Slot = "trail", Trail = "trails/smoke", Width = 16, Lifetime = 1.65, Color = "Amber" },
            --- Preserve the heart texture's original colors.
            love_trail = { Price = 750, Slot = "trail", Trail = "trails/love", Width = 12, Lifetime = 1.5 },
            --- Give the mint trail a broad silhouette.
            mint_trail = { Price = 1350, Slot = "trail", Trail = "trails/physbeam", Width = 12, Lifetime = 1.35, Color = "Teal" },
            --- Preserve the stock printed ribbon's colors.
            comic_trail = { Price = 250, Slot = "trail", Trail = "trails/lol", Width = 13, Lifetime = 1 },
            --- Use a narrow warm tracer with a short tail.
            comet_trail = { Price = 350, Slot = "trail", Trail = "effects/laser_tracer", Width = 9, Lifetime = 0.85, Color = "Orange" },
            --- Stretch the crystal pattern into a wider blue ribbon.
            crystal_trail = { Price = 750, Slot = "trail", Trail = "cable/crystal_beam1", Width = 15, Lifetime = 1.3, Color = "Sky" },
            --- Let the Citadel beam linger behind the runner.
            citadel_trail = { Price = 1350, Slot = "trail", Trail = "effects/laser_citadel1", Width = 16, Lifetime = 1.8, Color = "Violet" },
            --- Keep the bright spark short so it stays near the heel.
            spark_trail = { Price = 35, Slot = "trail", Trail = "effects/spark_inflator", Width = 9, Lifetime = 0.65, Color = "Yellow" },
            --- Keep the dense snow texture narrow.
            snow_trail = { Price = 60, Slot = "trail", Trail = "particle/snow", Width = 8, Lifetime = 0.95, Color = "LightSky" },
            --- Let the tool gun tracer stretch along the path.
            tool_trail = { Price = 90, Slot = "trail", Trail = "effects/tool_tracer", Width = 11, Lifetime = 1.1, Color = "Blue" },
            --- Keep the original warm highlights on the embers.
            ember_trail = { Price = 125, Slot = "trail", Trail = "effects/fire_embers3", Width = 14, Lifetime = 0.9 },
            --- Stretch the soft rain streak into a thin line.
            rain_trail = { Price = 125, Slot = "trail", Trail = "particle/rain", Width = 10, Lifetime = 1.4, Color = "Sky" },
            --- Widen the ribbon to keep the bubble outline visible.
            bubble_trail = { Price = 180, Slot = "trail", Trail = "effects/bubble", Width = 18, Lifetime = 0.8, Color = "Pink" },
            --- Let the light taper away from the runner.
            lamp_trail = { Price = 180, Slot = "trail", Trail = "effects/lamp_beam", Width = 16, Lifetime = 1.25, Color = "LightAmber" },
            --- Use the slime texture's yellow highlights under the green tint.
            slime_trail = { Price = 450, Slot = "trail", Trail = "effects/slime1", Width = 15, Lifetime = 1.55, Color = "Lime" },
            --- Keep the pulse compact so its bright core stays visible.
            circuit_trail = { Price = 450, Slot = "trail", Trail = "effects/stunstick", Width = 14, Lifetime = 0.85, Color = "Indigo" },
            --- Give the foamy edges room to spread across the ground.
            wake_trail = { Price = 450, Slot = "trail", Trail = "effects/splashwake1", Width = 20, Lifetime = 1.45, Color = "LightTeal" },
            --- Use the uneven edges of the stream for a dark ink stroke.
            ink_trail = { Price = 600, Slot = "trail", Trail = "effects/bloodstream", Width = 13, Lifetime = 1.3, Color = "DarkPurple" },
            --- Keep the pointed flame close to the feet.
            flare_trail = { Price = 600, Slot = "trail", Trail = "particles/flamelet3", Width = 15, Lifetime = 1.05, Color = "Orange" },
            --- Keep the center narrow to limit the bright area.
            dust_trail = { Price = 600, Slot = "trail", Trail = "particle/sparkles", Width = 11, Lifetime = 1.6, Color = "LightViolet" },
            --- Separate the two sides of the wave with a wide ribbon.
            ripple_trail = {
                Price = 750, Slot = "trail", Trail = "particle/particle_ring_wave_additive",
                Width = 19, Lifetime = 1.2, Color = "Cyan"
            },
            --- Let the dark smoke linger after the wearer stops.
            fog_trail = { Price = 750, Slot = "trail", Trail = "particles/smokey", Width = 18, Lifetime = 1.85, Color = "Gray700" },
            --- Keep the droplets bright against dark floors.
            drop_trail = {
                Price = 900, Slot = "trail", Trail = "particle/water/waterdrop_001a",
                Width = 13, Lifetime = 1.15, Color = "Gray100"
            },
            --- Keep the blue core's original color.
            pulse_trail = { Price = 900, Slot = "trail", Trail = "effects/rollerglow", Width = 17, Lifetime = 1.35 },
            --- Spread the broken wave pattern over a longer path.
            rift_trail = {
                Price = 1100, Slot = "trail", Trail = "particle/particle_ring_wave_8",
                Width = 20, Lifetime = 1.65, Color = "Rose"
            },
            --- Give the fine noise a broad silhouette.
            mist_trail = {
                Price = 1100, Slot = "trail", Trail = "particle/particle_noisesphere",
                Width = 19, Lifetime = 1.7, Color = "Green"
            },
            --- Leave a wide fire cloud behind the runner.
            inferno_trail = { Price = 1350, Slot = "trail", Trail = "effects/fire_cloud1", Width = 18, Lifetime = 1.9, Color = "Red" }
        }
    },
    -- #endregion

    -- #region [S12] Communication
    --- Short messages use native chat. Longer messages go through the same server command and visibility hooks.
    ChatBox = {
        Enabled = true,                   -- Disable to leave input and display to GMod or another chat addon.
        Message = "bw_Chat",              -- One long message per request and per filtered delivery.
        TypingMessage = "bw_ChatTyping",  -- Only the open or closed state of the custom chat window.
        MaxLength = 500,                  -- UTF-8 characters per line of input, including emoji shortcodes (1 to 2048).
        LongMessageInterval = 1,          -- Minimum seconds between long messages from one player.
        ServerIcon = "icon16/information.png", -- Silk badge for system messages and chat.AddText.
        Width = 560,                      -- Panel width in pixels at 1080p, limited by available screen space.
        Lines = 14,                       -- Maximum visible lines, including wrapped text. Shorter screens fit fewer rows.
        History = 100,                    -- Recent messages retained locally for scrolling.
        DisplayTime = 10,                 -- Seconds before a message starts fading while chat is closed.
        FadeTime = 1,                     -- Seconds to fade away. Zero hides expired messages immediately.
        MentionSound = "buttons/blip1.wav", -- Local cue for incoming @mentions. An empty path disables it.
        MentionCooldown = 3,              -- Minimum seconds between cues. Highlighting is never throttled.

        --- Shortcodes such as :smile: map to built-in Silk names without the icon16/ path or extension.
        --- Unknown shortcodes stay literal in the message.
        Emojis = {
            smile = "emoticon_smile",
            grin = "emoticon_grin",
            happy = "emoticon_happy",
            wink = "emoticon_wink",
            sad = "emoticon_unhappy",
            wow = "emoticon_surprised",
            tongue = "emoticon_tongue",
            evil = "emoticon_evilgrin",
            cute = "emoticon_waii",
            heart = "heart",
            up = "thumb_up",
            down = "thumb_down",
            star = "star",
            yes = "accept",
            no = "cross",
            cake = "cake",
            drink = "drink",
            music = "music",
            money = "money",
            coins = "coins",
            bomb = "bomb",
            power = "lightning",
            shield = "shield",
            alert = "exclamation",
            fire = "fire",
            gun = "gun",
            printer = "printer",
            ruby = "ruby",
            medal = "medal_gold_1",
            award = "award_star_gold_1",
            home = "house",
            brick = "brick",
            build = "bricks",
            wrench = "wrench",
            lock = "lock",
            key = "key",
            box = "package",
            shop = "cart",
            team = "group",
            flag = "flag_red",
            eye = "eye",
            stop = "stop",
            help = "help",
            bell = "bell",
            time = "hourglass",
            idea = "lightbulb",
            magic = "wand",
            bug = "bug",
            monkey = "monkey",
            penguin = "tux",
            coffee = "cup",
            pill = "pill",
            game = "controller",
            ball = "sport_soccer",
            eightball = "sport_8ball",
            car = "car",
            truck = "lorry",
            camera = "camera",
            map = "map",
            sun = "weather_sun",
            snow = "weather_snow",
            rain = "weather_rain",
            storm = "weather_lightning",
            rainbow = "rainbow"
        }
    },

    --- Limit voice chat by distance across all factions. Disabling proximity also hides the listener list.
    VoiceChat = {
        Enabled = true,       -- Set to false to leave voice rules to GMod or addons.
        MaxDist = 500,        -- Inclusive radius in Source units. Zero or less silences everyone.
        Spatial = true,       -- Use directional 3D audio with distance attenuation inside the radius.
        MaxListenerNames = 5, -- Nearest players including bots shown before +N. Zero hides the list without affecting voice.
        CustomCards = true,   -- Replace the stock speaker cards independently of proximity while the HUD is enabled.
        MaxSpeakerCards = 5   -- Most recent speakers shown on the right before +N. Minimum one card.
    },

    --- Limit playback to nearby clients. The server validates every change before publishing it.
    Media = {
        Channel = "bw_Media", Radius = 800, -- Maximum listening and viewing distance in Source units.
        Cooldown = 3, -- Seconds between new sources on one device. Stopping is always allowed.
        --- Exact HTTPS hosts for seekable audio and video files. Avoid user-controlled redirects.
        Hosts = { "files.catbox.moe", "cdn.discordapp.com", "raw.githubusercontent.com" },
        --- Only these HTTPS hosts can supply live radio, including links pasted manually.
        --- Clients connect directly to the broadcaster. Keep file hosts separate from stream hosts.
        StreamHosts = { "nashe1.hostingradio.ru", "hermitage.hostingradio.ru", "radio.plaza.one", "streams.fluxfm.de" },
        --- One-click radio presets in display order. Use direct MP3 streams from StreamHosts, not playlists.
        --- Label refers to Text.Media.Stations. An empty list hides the station picker.
        Stations = {
            --- Russian rock from Moscow.
            { Label = "Nashe", URL = "https://nashe1.hostingradio.ru/nashe-128.mp3" },
            --- Jazz from Saint Petersburg.
            { Label = "Hermitage", URL = "https://hermitage.hostingradio.ru/hermitage128.mp3" },
            --- Nightwave's extensionless MP3 stream.
            { Label = "Nightwave", URL = "https://radio.plaza.one/mp3" },
            --- FluxFM's downtempo channel.
            { Label = "ChillHop", URL = "https://streams.fluxfm.de/Chillhop/mp3-128/streams.fluxfm.de/" },
            --- FluxFM's classic hip-hop channel.
            { Label = "HipHop", URL = "https://streams.fluxfm.de/boomfmclassics/mp3-128/streams.fluxfm.de/" },
            --- FluxFM's techno channel.
            { Label = "Techno", URL = "https://streams.fluxfm.de/technoug/mp3-128/streams.fluxfm.de/" }
        }
    },

    --- Replace native join/leave lines independently of scheduled adverts and the custom chat window.
    PlayerConnections = {
        Enabled = true,  -- Disable to restore the game's own messages.
        ShowBots = true -- Hide both announcements for bots when false.
    },

    --- Schedule public chat adverts from Text.Adverts on the shared game clock.
    Adverts = {
        Enabled = true,
        Interval = 180 -- Game seconds between messages. Players joining mid-interval wait for the next one.
    },

    --- Chat and the Escape menu display these shortcuts in order. Label refers to Text.Links.
    --- Use an HTTP or HTTPS URL. Leave it empty to dim the button or set Enabled to false to hide it in both places.
    Links = {
        --- Main community website.
        { Enabled = true, Label = "Website", Icon = "icon16/world_link.png", URL = "https://github.com/Brov3r/BaseWars" },
        --- Discord invite for this server.
        { Enabled = true, Label = "Discord", Icon = "icon16/comments.png",   URL = "" },
        --- Page where players can support the server.
        { Enabled = true, Label = "Donate",  Icon = "icon16/coins.png",      URL = "" }
    },
    -- #endregion

    -- #region [S13] Menus and HUD
    --- Shared menu controls and audio feedback. The shop also uses SuccessSound after payment.
    --- Sound paths are relative to sound/. Set any path to "" to mute that cue.
    Menu = {
        Key = KEY_F4, -- KEY_NONE disables the shortcut.
        ClickSound = "garrysmod/ui_click.wav",
        SuccessSound = "buttons/button9.wav",
        ErrorSound = "buttons/button10.wav"
    },

    --- Replace the pause menu during normal play. Shift+Escape still opens the native menu.
    EscapeMenu = {
        Enabled = true,   -- Set to false to restore Garry's Mod's Escape menu.
        TurnTime = 0.55,  -- Seconds per full camera swing, both on opening and on return. Zero is instant.
        Distance = 116    -- Preferred distance in Source units before collision checks.
    },

    --- Set Enabled to false to leave Tab to another scoreboard or the stock gamemode.
    Scoreboard = {
        Enabled = true
    },

    --- Controls the local player's status, ammunition and faction readouts.
    HUD = {
        Enabled = true,  -- Set to false for an external HUD. BaseWars will leave stock HUD visibility alone.
        AnimTime = 0.18, -- Smoothing time in seconds. Zero applies changes instantly.
        LowAmmo = 5,     -- Highlight the remaining rounds at or below this count.
        Margin = 20,     -- Distance from the screen edges at 1080p.

        --- Show occupied weapon slots above the crosshair. The client's hud_fastswitch controls confirmation.
        --- Sound paths are relative to sound/. Leave either path empty to mute that cue.
        WeaponSelector = {
            Enabled = true,     -- Disable to leave slot keys and wheel selection to GMod.
            Duration = 2.5,     -- Seconds to confirm a choice after the last input.
            FastDuration = 0.8, -- Seconds to show the result of an immediate switch.
            SoundVolume = 0.45, -- Local volume for both cues, from 0 to 1.
            MoveSound = "garrysmod/ui_hover.wav",   -- Highlighting a different weapon.
            SelectSound = "garrysmod/ui_click.wav"  -- Confirming a choice or switching immediately.
        },

        --- Show one card per death in the upper right, including NPC and environmental deaths.
        KillFeed = {
            Enabled = true,  -- Disable to restore the stock GMod feed.
            MaxVisible = 5,  -- Between 1 and 8 cards, reduced if the screen is too short.
            MaxQueued = 64,  -- Waiting events only (1 to 256). Ignore new arrivals when full.
            Duration = 10    -- Seconds on screen, excluding time in the queue. Clients can override hud_deathnotice_time.
        },

        --- Sizes in pixels at 1080p. The HUD scales both corners together on other screens.
        Dimensions = {
            Avatar = 92,
            AvatarExpWidth = 8,
            HealthBarW = 212,
            HealthBarH = 14,
            ArmorBarW = 212,
            ArmorBarH = 8,
            AllyRowW = 180,
            AllyRowH = 48,
            IconSize = 16
        }
    },

    --- The server sets the earliest manual respawn time and sends one private report per normal death.
    DeathScreen = {
        Message = "bw_DeathScreen",
        RespawnDelay = 8, -- Seconds before attack or jump can respawn the player. Zero allows immediate input.

        --- Keep weapon projectiles on the shooter's card and resolve their weapon names in both death displays.
        ProjectileWeapons = {
            bw_c4 = "bw_weapon_c4",
            crossbow_bolt = "weapon_crossbow",
            rpg_missile = "weapon_rpg",
            rpg_rocket = "weapon_rpg",
            npc_grenade_frag = "weapon_frag",
            prop_combine_ball = "weapon_ar2",
            grenade_ar2 = "weapon_smg1",
            npc_satchel = "weapon_slam",
            npc_tripmine = "weapon_slam"
        }
    },

    --- Replaces the stock target ID with overhead labels independently of HUD.Enabled.
    NameTag = {
        Enabled = true, -- Set to false to leave target identification to GMod or another addon.
        MaxDist = 500,  -- Maximum viewing distance in Source units.
        FadeDist = 150, -- Fade across the last part of MaxDist. Zero gives a hard cutoff.
        FadeSpeed = 10, -- Higher values follow distance changes faster. Zero disables smoothing.
        Scale = 0.15    -- Source units per pixel on the 3D2D canvas.
    },

    --- Show a camera-facing label at the object's center or above small objects.
    --- Widths and heights are measured in pixels on the 3D2D canvas.
    EntityInfo = {
        Enabled = true,
        MaxDist = 350,         -- Maximum reach to the visible surface in Source units.
        Scale = 0.12,          -- Source units per pixel on the 3D2D canvas.
        BarWidth = 210,        -- Shared width for the owner and health readouts.
        BarHeight = 5,         -- Thickness of the bar below the text.
        NickWidth = 85,        -- Space for the nickname beside health.
        SoloNickWidth = 120,   -- Space for the nickname when health is absent.
        HoldTime = 2,          -- Seconds to keep the last target visible until another object is selected.
        FadeTime = 2 / 3       -- Seconds for a full transition at the original rate of 1.5 per second.
    },

    --- Outline the visible object under the crosshair independently of the Entity Info label.
    EntityHalo = {
        Enabled = true, -- Disable for all players regardless of their 3D Interface preference.
        MaxDist = 350,  -- Maximum distance to the targeted surface in Source units.
        Blur = 1.5,     -- Horizontal and vertical blur strength. Color comes from Colors.EntityHalo.
        FadeTime = 0.2, -- Seconds for a full fade in or out at full motion. Zero switches instantly.
        --- Match literal class prefixes. Use an empty list to allow only explicit classes.
        Prefixes = { "bw_" },
        --- Exact class names override the prefixes. For example, set spawned_money = true.
        Classes = {}
    },

    --- Shoulder camera settings. Distances and offsets are in Source units.
    ThirdPerson = {
        Enabled = true,          -- Allow the camera and both ways of toggling it.
        DefaultActive = true,    -- Start in third person until the player chooses a view.
        ToggleKey = KEY_LALT,    -- Use KEY_NONE to allow only the bw_thirdperson command.
        Distance = 50,           -- Distance behind the eyes before collision checks.
        ShoulderOffset = 20,     -- Positive moves right, negative moves left.
        HeightOffset = 0,        -- Positive moves up relative to the view.
        CollisionRadius = 6,     -- Half the width of the camera's collision box.
        CollisionPadding = 6,    -- Extra clearance from walls along the camera path.
        SmoothSpeed = 14,        -- Speed of the return after an obstruction. Zero returns instantly.
        DrawViewerDistance = 24, -- Hide the local model when the camera gets closer than this.

        --- Project the player's aim onto the offset view. Disabling this leaves the
        --- crosshair to other addons. The stock crosshair stays hidden in third person.
        Crosshair = {
            Enabled = true,
            Range = 10000, -- Maximum aim trace length in Source units.
            Size = 5,      -- Half the length of each line in pixels.
            Alpha = 100    -- Opacity of the white crosshair, from 0 to 255.
        }
    },

    --- Limits server messages and controls the client notification stack above the ammo HUD.
    Notify = {
        Message = "bw_Notify",               -- Server to recipient only.
        DefaultDuration = 5,                 -- Seconds on screen, excluding time spent waiting.
        MaxDuration = 30,                    -- Seconds, from 0.75 to 60.
        MaxTextLength = 512,                 -- UTF-8 characters per message, up to 2048.
        MaxVisible = 5,                      -- Fewer cards appear when the screen is too short.
        MaxQueued = 64,                      -- New messages are dropped when the waiting list is full.
        MaxWidth = 450,                      -- Card width in pixels, including the icon and padding.
        MaxLines = 6,                        -- Maximum body lines per card.
        Margin = 16,                         -- Clearance from the screen edges and the ammo readout.
        Spacing = 8,                         -- Vertical gap between cards in pixels.
        SlideSpeed = 12,                     -- Higher values move cards into position faster.
        Opacity = 0.88,                      -- Background opacity from 0 to 1.
        Sound = "",                          -- Path relative to sound/. An empty path is silent.
        ErrorSound = "buttons/button10.wav", -- Sandbox plays its own sounds.
        Log = true                           -- Echo accepted notices to the recipient's console.
    },
    -- #endregion

    -- #region [S14] Graphics and theme
    --- Local rendering preferences are independent of administrative diagnostics and server load.
    Graphics = {
        MinDistance = 3200, -- Minimum selectable viewing distance in Source units.
        MaxDistance = 16000,
        FogMargin = 200, -- Reach full density this far before the clipping plane.
        Transition = 0.45, -- Seconds to blend distance changes within a custom view.
        FogColor = Color(186, 200, 214), -- Fallback when no painted sky or map override is available.
        MediumShadows = 1500,
        NearShadows = 600,
        NearHalo = 1200,
        --- Optional lowercase map keys can set MinDistance, FogColor or AllowFog = false.
        Maps = {},
        --- Local 3D label settings follow the graphics profile at the same index until changed separately.
        Interface = {
            --- Data samples per second, independent of text rendering and camera movement.
            Rates = { 5, 10, 20, 30 },
            --- Concurrent player tags by density choice. Zero leaves all visible tags eligible.
            Limits = { 0, 16, 8, 4 },
            --- Maximum number of previous object labels retained alongside the current target.
            Fading = { 3, 2, 1, 0 },
            --- Each row uses zero-based menu choices and distances measured in Source units.
            Profiles = {
                --- Full preserves the original ranges, level, karma and equipment details.
                { NameRange = 500, InfoRange = 350, EntityHalo = 1, Extras = 3, Density = 0, Outline = 3, Icons = 2, Motion = 3, Rate = 3 },
                --- Medium limits extra information to close or targeted subjects.
                { NameRange = 400, InfoRange = 300, EntityHalo = 1, Extras = 2, Density = 1, Outline = 2, Icons = 2, Motion = 2, Rate = 2 },
                --- Low keeps a single text shadow and only the health icon.
                { NameRange = 300, InfoRange = 250, EntityHalo = 1, Extras = 1, Density = 2, Outline = 1, Icons = 1, Motion = 1, Rate = 1 },
                --- Minimal keeps basic identification and health without decorative passes.
                { NameRange = 200, InfoRange = 150, EntityHalo = 0, Extras = 0, Density = 3, Outline = 0, Icons = 0, Motion = 0, Rate = 0 }
            }
        },
        --- Modes 0/1/2 use the map, fog alone or fog with a distance cap. Distances use Source units.
        Profiles = {
            --- Keep the original map, prop shadows, UI effects and the configured cosmetic range.
            { Mode = 0, Distance = 8000, Start = 5000, Shadows = 0, Cosmetics = 1500, Blur = 2, Halo = 0, Effects = 2 },
            --- Retain longer sight lines with lighter menus and fewer distant details.
            { Mode = 2, Distance = 8000, Start = 5000, Shadows = 1, Cosmetics = 1000, Blur = 1, Halo = 0, Effects = 1 },
            --- Reduce nearby visual work as well as limiting the distant world.
            { Mode = 2, Distance = 5000, Start = 3000, Shadows = 2, Cosmetics = 500, Blur = 0, Halo = 1, Effects = 0 },
            --- Use the shortest permitted preset with optional detail disabled.
            { Mode = 2, Distance = 3200, Start = 1800, Shadows = 3, Cosmetics = 0, Blur = 0, Halo = 2, Effects = 0 }
        }
    },

    --- The server distributes the same font file that clients use for interface text.
    Fonts = {
        --- A single family keeps the status and ammunition readouts consistent.
        HUD = {
            Family = "Inter",
            File = "resource/fonts/Inter.ttf",

            --- Limit the number of registered sizes while supporting small screens through 4K.
            Scales = { 0.75 * 1.15 ^ 2, 1, 1.25, 1.5, 2 }, -- Two 15% increases for the 720p layout.

            --- Base font heights in pixels at 1080p and the weight of each readout.
            Styles = {
                --- Account balance above the bars.
                Money = { Size = 24, Weight = 900 },
                --- Level and karma beside their icons.
                Stats = { Size = 18, Weight = 900 },
                --- Faction name below the nickname on a speaker card.
                VoiceDetail = { Size = 15, Weight = 500 },
                --- Compact slot keys, weapon names and ammunition in the selector.
                Weapon = { Size = 15, Weight = 500 },
                --- Distinguish participants from the smaller cause of death on each kill feed card.
                KillName = { Size = 15, Weight = 600 },
                KillCause = { Size = 13, Weight = 500 },
                --- Rounds currently available to fire.
                Ammo = { Size = 28, Weight = 900 },
                --- Smaller reserve count below the magazine.
                AmmoReserve = { Size = 18, Weight = 400 }
            }
        },

        --- Use one typeface for both the passive feed and the editable chat history.
        ChatBox = {
            Family = "Inter",
            File = "resource/fonts/Inter.ttf",

            --- Keep text readable on smaller screens and increase it through 4K.
            Scales = { 0.9, 1, 1.25, 1.5, 2 },

            --- Distinguish sender information from message text and secondary controls.
            Styles = {
                --- Message body and text entry.
                Body = { Size = 18, Weight = 500 },
                --- Sender names, role prefixes and faction tags.
                Name = { Size = 18, Weight = 750 },
                --- Compact message text used by saved chat presets.
                SmallBody = { Size = 16, Weight = 500 },
                --- Compact sender and mention labels.
                SmallName = { Size = 16, Weight = 750 },
                --- Large message text used by saved chat presets.
                LargeBody = { Size = 20, Weight = 500 },
                --- Large sender and mention labels.
                LargeName = { Size = 20, Weight = 750 },
                --- Channel selector and history hints.
                Detail = { Size = 15, Weight = 600 }
            }
        },

        --- Overhead labels use a single font size per line because the 3D camera scales the entire tag.
        NameTag = {
            Family = "Inter",
            File = "resource/fonts/Inter.ttf",

            --- Use NameTag.Scale to resize the label in world space.
            Scales = { 1 },

            --- Keep the nickname prominent above the team and profile statistics.
            Styles = {
                --- Player nickname centered above the team name.
                Nick = { Size = 28, Weight = 900 },
                --- Team name in the team's own color.
                Team = { Size = 20, Weight = 300 },
                --- Level and karma beside their icons.
                Stats = { Size = 14, Weight = 900 },
                --- Compact owner and durability readouts on world objects.
                EntityInfo = { Size = 14, Weight = 900 }
            }
        },

        --- Use the scoreboard's light Inter styles for the F4 navigation, lists and forms.
        Menu = {
            Family = "Inter",
            File = "resource/fonts/Inter.ttf",

            --- Leave room for both columns on narrow screens and scale controls up through 4K.
            Scales = { 0.6, 0.75, 0.85, 1, 1.25, 1.5, 2 },

            --- Text hierarchy shared by sidebar navigation, lists and forms.
            Styles = {
                --- Main form heading.
                Title = { Size = 25, Weight = 300 },
                --- List titles and section headings.
                Name = { Size = 21, Weight = 400 },
                --- Sidebar labels and regular action buttons.
                Label = { Size = 18, Weight = 400 },
                --- Compact actions and roster filters.
                ButtonSmall = { Size = 17, Weight = 400 },
                --- Keep the single-character creation action sharp at every menu scale.
                Symbol = { Size = 36, Weight = 500 },
                --- Editable values, player names and main actions.
                Body = { Size = 19, Weight = 400 },
                --- Counters, filters and secondary details.
                Small = { Size = 16, Weight = 400 },
                --- Secondary details below list entries.
                Detail = { Size = 15, Weight = 400 }
            }
        },

        --- Scale the Tab roster independently of the F4 menu.
        Scoreboard = {
            Family = "Inter",
            File = "resource/fonts/Inter.ttf",

            --- Keep the columns legible on small screens and match the row height on larger displays.
            Scales = { 0.7, 0.85, 1, 1.25, 1.5, 2 },

            --- Use a light heading above the more compact roster and player actions.
            Styles = {
                --- Server name above the column headings.
                Title = { Size = 38, Weight = 300 },
                --- Column headings, row values and player count.
                Body = { Size = 19, Weight = 400 },
                --- Public profile details and actions below the selected row.
                Detail = { Size = 16, Weight = 400 }
            }
        },

        --- Notification cards use a bold heading above a lighter, multiline message.
        Notify = {
            Family = "Inter",
            File = "resource/fonts/Inter.ttf",

            --- Keep the original card dimensions and type sizes on small screens.
            Scales = { 1 },

            --- The card layout uses the measured height of each text role.
            Styles = {
                --- Identifies the kind of notification beside the icon.
                Title = { Size = 20, Weight = 700 },
                --- Leaves room for several lines of body text.
                Body = { Size = 18, Weight = 300 }
            }
        }
    },

    --- Use these named shades when a design calls for a specific color.
    --- For standard UI elements and messages, use the matching role in Colors.
    Palette = {
        Transparent = Color(0, 0, 0, 0),
        Black = Color(0, 0, 0),
        White = Color(255, 255, 255),

        -- Higher numbers give darker grays.
        Gray50 = Color(247, 249, 252),
        Gray100 = Color(235, 239, 245),
        Gray200 = Color(213, 221, 233),
        Gray300 = Color(187, 199, 215),
        Gray400 = Color(158, 173, 194),
        Gray500 = Color(115, 132, 156),
        Gray600 = Color(82, 98, 122),
        Gray700 = Color(55, 67, 87),
        Gray800 = Color(35, 44, 60),
        Gray900 = Color(22, 29, 42),
        Gray950 = Color(12, 17, 26),

        DarkRed = Color(167, 47, 57),
        Red = Color(255, 107, 107),
        LightRed = Color(255, 186, 186),

        DarkOrange = Color(176, 76, 24),
        Orange = Color(255, 151, 77),
        LightOrange = Color(255, 207, 165),

        DarkAmber = Color(162, 99, 13),
        Amber = Color(255, 196, 89),
        LightAmber = Color(255, 226, 167),

        DarkYellow = Color(150, 124, 16),
        Yellow = Color(255, 223, 87),
        LightYellow = Color(255, 241, 168),

        DarkLime = Color(89, 128, 28),
        Lime = Color(176, 224, 87),
        LightLime = Color(219, 246, 165),

        DarkGreen = Color(33, 134, 84),
        Green = Color(99, 222, 154),
        LightGreen = Color(174, 245, 204),

        DarkTeal = Color(20, 125, 115),
        Teal = Color(66, 211, 188),
        LightTeal = Color(156, 240, 225),

        DarkCyan = Color(15, 123, 146),
        Cyan = Color(67, 221, 238),
        Dome = Color(67, 221, 238, 36),
        GasCloud = Color(166, 192, 68, 105),
        LightCyan = Color(166, 244, 250),

        DarkSky = Color(25, 117, 170),
        Sky = Color(104, 210, 255),
        LightSky = Color(182, 234, 255),

        DarkBlue = Color(39, 84, 180),
        Blue = Color(92, 155, 255),
        LightBlue = Color(169, 205, 255),

        DarkIndigo = Color(66, 64, 164),
        Indigo = Color(132, 139, 255),
        LightIndigo = Color(196, 201, 255),

        DarkViolet = Color(101, 64, 171),
        Violet = Color(189, 159, 255),
        LightViolet = Color(224, 211, 255),

        DarkPurple = Color(128, 54, 166),
        Purple = Color(211, 134, 255),
        LightPurple = Color(236, 199, 255),

        DarkPink = Color(172, 49, 116),
        Pink = Color(249, 123, 193),
        LightPink = Color(255, 193, 229),

        DarkRose = Color(175, 45, 80),
        Rose = Color(255, 108, 146),
        LightRose = Color(255, 182, 202)
    },

    --- Choose colors by purpose so the theme can change without editing individual panels.
    --- Menu, Scoreboard, EscapeMenu, ChatBox and Shop reuse these roles in [S14] Menu colors below.
    Colors = {
        -- Panel surfaces, text and interactive elements.
        Background = Color(12, 17, 26),
        Surface = Color(22, 29, 42),
        SurfaceHover = Color(35, 44, 60),
        Border = Color(55, 67, 87),
        Text = Color(235, 239, 245),
        TextMuted = Color(158, 173, 194),
        TextDisabled = Color(115, 132, 156),
        Accent = Color(104, 210, 255),
        MapGas = Color(185, 230, 76),        -- Shared tint for the lower hazard surface and screen overlay.
        EntityHalo = Color(62, 126, 153),    -- Subdued blue for additive outlines on targeted objects.
        AllyRow = Color(22, 29, 42, 210),    -- Keep teammate names readable against bright maps.
        VoicePanel = Color(12, 17, 26, 228), -- Background for speaker cards on the right.

        -- Status colors for in-game notifications and other UI feedback.
        Debug = Color(189, 159, 255),
        Info = Color(104, 210, 255),
        Success = Color(99, 222, 154),
        Warning = Color(255, 196, 89),
        Error = Color(255, 107, 107),

        --- Share a distinct readable color for each reputation level across player displays.
        Reputation = {
            Hero = Color(80, 242, 170), Respected = Color(116, 225, 133), Trusted = Color(175, 227, 151),
            Neutral = Color(230, 235, 242), Offender = Color(255, 189, 98),
            Criminal = Color(255, 133, 101), Outlaw = Color(255, 86, 108)
        },

        --- Use translucent graphite cards and a subtle inset behind the highlighted weapon.
        WeaponSelector = {
            Panel = Color(14, 18, 24, 218),
            Highlight = Color(255, 255, 255, 14)
        },

        --- Contrast the cause of death against the card. Personal events use Accent and Error.
        KillFeed = {
            Panel = Color(17, 22, 30, 226),
            Cause = Color(34, 43, 55, 240)
        },

        --- BW.Log uses these colors for console output independently of the UI theme.
        Log = {
            -- Shared formatting for the timestamp, separators and message body.
            Time = Color(158, 173, 194),
            Separator = Color(115, 132, 156),
            Text = Color(235, 239, 245),

            -- Uppercase keys match the level labels printed by BW.Log.
            DEBUG = Color(189, 159, 255),
            INFO = Color(104, 210, 255),
            SUCCESS = Color(99, 222, 154),
            WARN = Color(255, 196, 89),
            ERROR = Color(255, 107, 107)
        }
    },
    -- #endregion

    -- #region [S15] Data storage
    --- Controls local SQLite storage, automatic saves and client updates.
    Database = {
        SaveInterval = 30,       -- Seconds between saves of changed profiles.
        RetryInterval = 5,       -- Seconds between retries for pending player loads.
        SlowQueryThreshold = 10, -- Milliseconds before a warning. Zero logs every query.

        --- Methods generated when a field omits Methods. An explicit list replaces these defaults.
        DefaultMethods = { "Get", "Set" },

        --- Sends changed fields from the server at most once per interval, in seconds.
        Sync = {
            Message = "bw_PlayerData",
            Interval = 0.1,
            MaxValueBytes = 8192 -- Maximum length of a synchronized TEXT or BigInt value.
        },

        --- Controls audit cleanup. Set RetentionDays to zero to keep all history.
        History = {
            RetentionDays = 30,
            CleanupInterval = 15, -- Seconds between cleanup batches.
            BatchSize = 1000,     -- Maximum number of expired records per batch.
            ReasonBytes = 128     -- Maximum length of a custom audit reason.
        },

        --- Defines the physical tables and the fields exposed to game code.
        --- Each key in Profile.Fields names the stored column and, by default, the method suffix.
        ---
        --- Required field settings
        ---   Type     "INTEGER" for safe whole numbers, "REAL" for fractions, "TEXT" for strings,
        ---            "BOOLEAN" for true or false, or "BigInt" for exact large integers.
        ---   Default  Initial value for new profiles and Reset. Use quoted decimal digits for
        ---            BigInt defaults beyond the safe integer range to preserve every digit.
        ---
        --- Optional field settings
        ---   MethodSuffix  Overrides the method suffix to avoid conflicts with existing player methods.
        ---   Min, Max  Inclusive numeric bounds. Omit either to leave that side unbounded.
        ---   Methods   Uses DefaultMethods if omitted. Use {} to expose no player methods.
        ---             All types support "Get", "Set" and "Reset".
        ---             Numeric types also support "Add", "Remove" and "Has".
        ---             "Transfer" requires INTEGER or BigInt. "Toggle" requires BOOLEAN.
        ---   Sync      false (default) keeps values on the server. "private" sends them to the
        ---             owner and "public" to everyone. Clients only get enabled Get and Has methods.
        ---   Timestamp  For INTEGER fields with Default = 0, "first" records the first observed
        ---              login and "last" records each login and logout in Unix seconds.
        ---              Omit this option for fields that game code updates manually.
        ---   History   false (default) disables auditing. "full" records every change.
        ---             "aggregated" combines consecutive matching credits between saves.
        Tables = {
            --- Binds persistent profiles to a Lua metatable. Bots use temporary profiles.
            Profile = {
                Name = "bw_players",
                Metatable = "Player",

                --- The identity method returns the exact text key used for online and offline access.
                Key = {
                    Column = "steamid64",
                    Method = "SteamID64",
                    Pattern = "^[1-9]%d+$",
                    Length = 17
                },

                --- Add a named entry to create its column and selected methods at startup.
                Fields = {
                    --- Stores the player's whole currency balance.
                    Money = {
                        Type = "BigInt",
                        Default = 5000,
                        Min = 0,
                        Methods = { "Get", "Set", "Add", "Remove", "Has", "Transfer" },
                        Sync = "private",
                        History = "aggregated"
                    },

                    --- Private whole coins for permanent cosmetic purchases and direct player transfers.
                    Coins = {
                        Type = "INTEGER", Default = 0, Min = 0,
                        --- Allow staff to set balances on the server while clients only receive their own balance.
                        Methods = { "Get", "Set", "Add", "Remove", "Transfer" },
                        Sync = "private", History = "aggregated"
                    },

                    --- Public reputation shown on name tags. Penalties can take the score below zero.
                    Karma = {
                        Type = "INTEGER",
                        Default = 0,
                        Min = -100,
                        Max = 100,
                        Methods = { "Get", "Set", "Add", "Remove" },
                        Sync = "public"
                    },

                    --- Stores experience points for progression and unlock checks.
                    Exp = {
                        Type = "INTEGER",
                        Default = 0,
                        Min = 0,
                        Methods = { "Get", "Set", "Add", "Remove", "Has" },
                        Sync = "private"
                    },

                    --- Show the current level on name tags while keeping exact experience private.
                    Level = {
                        Type = "INTEGER",
                        Default = 1,
                        Min = 1,
                        Max = 1000,
                        Methods = { "Get", "Set", "Add", "Remove", "Has" },
                        Sync = "public"
                    },

                    --- Public lifetime player kills, separate from the current session's frags.
                    Kills = {
                        Type = "INTEGER",
                        Default = 0,
                        Min = 0,
                        MethodSuffix = "TotalKills",
                        Methods = { "Get", "Set", "Add" },
                        Sync = "public"
                    },

                    --- Keeps lifetime deaths separate from GMod's AddDeaths and SetDeaths methods.
                    Deaths = {
                        Type = "INTEGER",
                        Default = 0,
                        Min = 0,
                        MethodSuffix = "TotalDeaths",
                        Methods = { "Get", "Set", "Add" },
                        Sync = "public"
                    },

                    --- Public time on this server in whole seconds, updated at saves and disconnects.
                    PlayTime = {
                        Type = "INTEGER",
                        Default = 0,
                        Min = 0,
                        Methods = { "Get", "Set", "Add" },
                        Sync = "public"
                    },

                    --- The scoreboard shows the first recorded login date for each profile.
                    FirstJoin = {
                        Type = "INTEGER",
                        Default = 0,
                        Min = 0,
                        Timestamp = "first",
                        Methods = { "Get" },
                        Sync = "public"
                    },

                    --- Records the latest session boundary, including a normal server shutdown.
                    LastSeen = {
                        Type = "INTEGER",
                        Default = 0,
                        Min = 0,
                        Timestamp = "last",
                        Methods = { "Get" },
                        Sync = "private"
                    }
                }
            },

            --- Stores changes in the same transaction as the affected profiles.
            History = {
                Name = "bw_history",

                --- Maps audit attributes to physical columns. Transfers share the same operation ID.
                Columns = {
                    ID = "id",
                    Operation = "operation_id",
                    Owner = "steamid64",
                    Field = "field",
                    Before = "old_value",
                    After = "new_value",
                    Reason = "reason",
                    Actor = "actor",
                    Time = "created_at",
                    Count = "count"
                }
            }
        }
    },
    -- #endregion

    --- Mark a field as localized to use its lowercase path in resource/localization/<code>/basewars.properties.
    --- For example, Weapons.C4.Countdown uses basewars.weapons.c4.countdown. Use #basewars.name to reuse a key.
    --- A literal string overrides every language. Preserve named placeholders when translating.
    --- Console diagnostics, audit reasons and internal identifiers stay in code.
    Text = {
        --- Names shown for BaseWars NextBots in the entity list and death notices.
        NPC = { Name = localized },

        -- #region [T01] Server and loading
        --- Private server diagnostics and feedback when the server tightens building limits.
        AntiLag = {
            Title = localized,
            Heading = localized,
            Unavailable = localized,
            WarmingUp = localized,
            Overload = localized,
            Limited = localized,
            --- These labels identify the shared player budget that rejected a building action.
            Actions = {
                Props = localized, Entities = localized, Constraints = localized, Tools = localized
            },
            Summary = localized,
            Activity = localized,
            Snapshot = localized,
            Clock = localized,
            Ticks = localized,
            Physics = localized,
            NoSample = "—",
            Spawns = localized,
            Blocked = localized,
            Target = localized,
            Objects = localized,
            Runtime = localized,
            Network = localized,
            Sample = localized,
            Minutes = localized,
            Now = localized,
            --- These views share the same private snapshot and keep their selection across updates.
            Views = { localized, localized, localized, localized },
            --- Describe the time window or ordering of each Performance view.
            Ranges = { localized, localized, localized, "" },
            Previous = localized,
            Next = localized,
            Page = localized,
            --- Player activity is ranked by awake props first, then recent building activity.
            Players = {
                --- The two action columns cover the last minute, independently of prop ownership.
                Columns = { "#", localized, localized, localized, localized, localized },
                Unknown = localized,
                Empty = localized,
                Note = localized
            },
            --- Network graphs and per-player counters cover only BaseWars application payloads.
            Traffic = {
                --- An event keeps its highest severity until the triggering activity subsides.
                Types = { localized, localized, localized, localized },
                --- Flood uses a sustained per-second rate. All other thresholds use five-second totals.
                Units = { localized, localized, localized, localized },
                Alert = localized,
                Peak = localized,
                Charts = localized,
                Ranking = localized,
                Back = localized,
                Requests = localized,
                Bytes = localized,
                Rejected = localized,
                Sample = localized,
                --- The list shows five-second averages and one-minute peaks for the busiest players.
                Columns = { localized, localized, localized, localized, localized, localized },
                Empty = localized,
                Note = localized,
                --- Service traffic and command attempts are identified separately in each player's detail view.
                Detail = {
                    --- Per-player channel totals include all messages in the last completed minute.
                    Columns = { localized, localized, localized },
                    Refresh = localized,
                    Commands = localized,
                    Note = localized
                }
            },
            --- Incident rows combine continuous server load and per-player network alerts.
            Incidents = {
                --- Show local start time, elapsed time and the worst readings within each event.
                Columns = { localized, localized, localized, localized, localized, localized },
                Server = localized,
                Physics = localized,
                Minimum = localized,
                Timestamp = localized,
                Duration = localized,
                Open = localized, Closed = localized,
                Empty = localized,
                Note = localized
            },
            --- These names also label the colored bands in the server tick graph.
            Levels = { localized, localized, localized, localized }
        },
        -- #endregion

        -- #region [T02] Administration
        --- Labels and feedback shared by the admin pages, command registry and server checks.
        Admin = {
            --- Localize the original chat badges without changing custom role prefixes saved by staff.
            Prefixes = {
                user = localized, vip = localized,
                moderator = localized, admin = localized,
                superadmin = localized
            },
            Title = localized, Roles = localized, Settings = localized, Commands = localized, Logs = localized,
            Saved = localized, Denied = localized,
            Search = localized, Refresh = localized, Apply = localized, Reset = localized, Save = localized,
            Create = localized, Assign = localized, Revoke = localized, RoleID = localized,
            Choose = localized, ChooseRole = localized, RolePlayer = localized,
            Blank = localized, RoleHelp = localized,
            Grant = localized, Deny = localized, Default = localized, Granted = localized, Blocked = localized,
            On = localized, Off = localized, Run = localized, Range = localized, Select = localized,
            Confirm = localized, Cancel = localized, Prompt = localized,
            Duration = localized, Timed = localized,
            Permanent = localized, InvalidTime = localized,
            Profile = localized, Members = localized, Tree = localized, Inheritance = localized,
            Appearance = localized, Income = localized, Loadout = localized,
            Sandbox = localized, NoParent = localized, System = localized,
            AccessHelp = localized,
            NoMembers = localized, NewRoleHint = localized,
            MembersHint = localized,
            CurrentRole = localized, RoleTitle = localized, NewMember = localized,
            Players = localized, CommandList = localized, FilterLabel = localized, Sort = localized, Period = localized,
            ServerOptions = localized, Audit = localized, Details = localized,
            PermissionStatus = localized, SearchPermissions = localized,
            Times = localized, RoleChange = localized,
            ChangedRole = localized, ChangedSetting = localized,
            Pickup = localized, Locked = localized, Released = localized,
            FrozenProps = localized, RemovedProps = localized,
            PropInfo = localized,
            PropOwner = localized, BuildBlocked = localized,
            BuildRestored = localized,
            Vanished = localized,
            Visible = localized,
            ViewHint = localized, Chase = localized, Eyes = localized,
            HistoryRange = localized, HistoryMenu = localized,
            Everyone = localized, AllSelected = localized, Staff = localized, Anonymous = localized,
            OptionalPlayer = localized, DefaultSelf = localized,
            OptionalDuration = localized, NoExpiry = localized,
            TimeLimit = localized, Jailed = localized,
            CellOccupied = localized,
            --- Private game view notifications, audit outcomes and controls in the screenshot viewer.
            Screenshot = {
                Requested = localized,
                Captured = localized,
                Busy = localized,
                Cooldown = localized,
                Human = localized,
                Failed = localized,
                Timeout = localized,
                Cancelled = localized,
                Delivered = localized,
                Title = localized, Details = localized,
                Date = localized, Fit = localized, Zoom = localized,
                In = localized, Out = localized, Hint = localized
            },
            ConsoleName = localized,
            Action = localized, GlobalAction = localized,
            MoreTargets = localized, OfflineTarget = localized,
            Minutes = localized, ReasonSuffix = localized,
            --- Describe completed staff actions. Named fields are colored independently of their position.
            --- Only successful targets are included. Free-form reasons are omitted when names are hidden.
            Actions = {
                kick = localized,
                ban = localized,
                banid = localized,
                unban = localized,
                warn = localized,
                unwarn = localized,
                warnings = localized,
                mute = localized,
                unmute = localized,
                buildban = localized,
                unbuildban = localized,
                gag = localized,
                ungag = localized,
                silence = localized,
                unsilence = localized,
                announce = localized,
                ["goto"] = localized,
                bring = localized,
                send = localized,
                ["return"] = localized,
                teleport = localized,
                freeze = localized, unfreeze = localized,
                jail = localized, unjail = localized,
                slay = localized, respawn = localized,
                spectate = localized, unspectate = localized,
                god = localized,
                ungod = localized,
                noclip = localized,
                hp = localized,
                armor = localized,
                heal = localized, strip = localized,
                give = localized,
                setmoney = localized,
                addmoney = localized,
                takemoney = localized,
                setcoins = localized,
                addcoins = localized,
                takecoins = localized,
                setlevel = localized,
                addexp = localized,
                setkarma = localized,
                cleanupprops = localized,
                freezeprops = localized,
                remove = localized,
                setrole = localized,
                removerole = localized,
                temprole = localized,
                who = localized,
                changemap = localized,
                restartmap = localized,
                cleanup = localized
            },
            PlayerSearch = localized, Clear = localized, Offline = localized,
            Selection = localized, Batch = localized,
            Limit = localized, Destination = localized, Target = localized,
            PlayerDetails = localized, Alive = localized, Dead = localized,
            --- Command-specific columns display only data already visible to the client.
            Columns = { name = localized, steam = localized, role = localized, health = localized,
                armor = localized, life = localized, level = localized, ping = localized, weapon = localized },
            All = localized, Newest = localized, Oldest = localized, Actor = localized,
            Category = localized, Hours = localized, Filter = localized,
            Page = localized, Prev = localized, Next = localized, Copied = localized,
            Parties = localized, LogRow = localized,
            Loading = localized, Timeout = localized,
            Native = localized, Mode = localized, UnsafeGroup = localized,
            Invalid = localized,
            InvalidRole = localized,
            NoTarget = localized,
            Failed = localized,
            Usage = localized,
            Notice = localized, Identity = localized,
            Report = localized,
            ReportDuplicate = localized,
            ReportFull = localized,
            ReportTaken = localized,
            ReportMissing = localized,
            ReportClaim = localized,
            ReportBlocked = localized,
            ReportMove = localized,
            VoteBusy = localized, VoteEmpty = localized,
            VoteInvalid = localized,
            VoteLimit = localized,
            --- HUD controls and public tallies for polls and binding staff votes.
            Votes = {
                Title = localized, Time = localized, Hint = localized, Key = localized,
                Pick = localized, Voted = localized, Watching = localized,
                Yes = localized, No = localized, Options = localized, OptionHint = localized,
                OptionalReason = localized, Reason = localized, DefaultBan = localized,
                Started = localized, Map = localized,
                Kick = localized, Ban = localized,
                Mute = localized, Gag = localized,
                Count = localized, Summary = localized,
                Winner = localized, Tie = localized, Empty = localized,
                Passed = localized, Failed = localized, Cancelled = localized,
                Unavailable = localized,
                Required = localized, Result = localized
            },
            --- Queue labels, private updates and audit entries for the current map's reports.
            Reports = {
                Title = localized, Queue = localized, Empty = localized,
                Reporter = localized, Target = localized, Reason = localized, Offline = localized,
                Open = localized, Mine = localized, Owner = localized,
                Number = localized, Date = localized, Claim = localized, Release = localized,
                Goto = localized, Bring = localized, Both = localized, Return = localized,
                History = localized, Watch = localized, Resolve = localized, Outcome = localized,
                Hint = localized, Actions = localized,
                Confirm = localized,
                ReturnHint = localized,
                Submitted = localized,
                Accepted = localized, Released = localized,
                Closed = localized, Moved = localized,
                Event = localized, Created = localized,
                Row = localized,
                Identity = localized, Search = localized, Back = localized,
                Position = localized, Online = localized, Stop = localized
            },
            Banned = localized, Forever = localized,
            Warning = localized, WarningRow = localized, Empty = localized,
            Muted = localized, Playtime = localized,
            CommandHint = localized, List = localized,
            LogPermission = localized, World = localized,
            --- Friendly titles for the allowlisted ConVars and live BaseWars settings.
            Options = {
                sv_gravity = localized, sv_friction = localized, sv_maxvelocity = localized,
                sv_alltalk = localized, sbox_maxprops = localized, sbox_maxragdolls = localized,
                sbox_maxvehicles = localized, sbox_maxnpcs = localized, sbox_maxsents = localized,
                sbox_noclip = localized, sbox_godmode = localized, sbox_playershurtplayers = localized,
                voice = localized, radius = localized, spatial = localized,
                protection = localized, duration = localized, weapon = localized,
                purchase = localized, faction = localized,
                refunds = localized,
                money = localized, weapons = localized, percent = localized,
                balance = localized, maxdrop = localized, karma = localized,
                minimum = localized, maximum = localized, bunnyhop = localized,
                fall = localized, damage = localized, jump = localized,
                walk = localized, run = localized, slow = localized, ladder = localized
            },
            --- Categories also form the list of separately assignable log permissions.
            Categories = {
                admin = localized, connections = localized, kills = localized, damage = localized,
                chat = localized, money = localized, purchases = localized, props = localized, reports = localized
            },
            --- The server stores one readable detail per event, grouping rapid hits by attacker and victim.
            Events = {
                Join = localized, Leave = localized, Buy = localized, Balance = localized,
                Damage = localized, Prop = localized
            },
            --- Argument labels are shared by command usage hints and generated F4 forms.
            Args = {
                target = localized, any = localized, self = localized, other = localized,
                account = localized, steam = localized, duration = localized,
                number = localized, reason = localized, text = localized, role = localized,
                weapon = localized, map = localized, warning = localized,
                view = localized, ticket = localized,
                poll = localized,
                product = localized, arguments = localized
            },
            --- Short descriptions accompany each registered command in F4 and chat completion.
            Help = {
                buy = localized, sell = localized,
                sellall = localized,
                upgrade = localized,
                upgradeall = localized,
                faction = localized, dropmoney = localized,
                givecoins = localized, giftitem = localized,
                kick = localized, ban = localized, banid = localized, unban = localized,
                warn = localized, unwarn = localized, warnings = localized,
                mute = localized, unmute = localized, gag = localized, ungag = localized,
                silence = localized, unsilence = localized,
                adminchat = localized, announce = localized,
                ["goto"] = localized, bring = localized, send = localized,
                ["return"] = localized, teleport = localized,
                freeze = localized, unfreeze = localized, jail = localized,
                unjail = localized, slay = localized, respawn = localized,
                spectate = localized, unspectate = localized,
                propinfo = localized,
                performance = localized,
                history = localized,
                reports = localized, claim = localized, resolve = localized,
                vote = localized, votemap = localized, votekick = localized,
                voteban = localized, votemute = localized, votegag = localized,
                vanish = localized,
                buildban = localized, unbuildban = localized,
                screenshot = localized,
                god = localized, ungod = localized, noclip = localized,
                hp = localized, armor = localized, heal = localized, strip = localized,
                give = localized, setmoney = localized, addmoney = localized,
                takemoney = localized, setlevel = localized, addexp = localized, setkarma = localized,
                setcoins = localized, addcoins = localized, takecoins = localized,
                cleanupprops = localized, freezeprops = localized, remove = localized,
                setrole = localized, removerole = localized, temprole = localized,
                who = localized, changemap = localized,
                restartmap = localized, cleanup = localized,
                stopsound = localized, help = localized, report = localized,
                staff = localized, pm = localized, playtime = localized, id = localized
            },
            --- These keys also define the role form's wire order after alphabetical sorting.
            Fields = {
                parent = localized, immunity = localized, prefix = localized,
                color = localized, icon = localized,
                Money = localized, Exp = localized, Karma = localized,
                dropMoney = localized, dropWeapons = localized, percent = localized,
                weapons = localized,
                Tabs = localized, Tools = localized, permissions = localized
            },
            --- Permission titles explain sensitive privileges outside the command list.
            Permissions = {
                ["roles.edit"] = localized, ["roles.assign"] = localized,
                ["immunity.bypass"] = localized,
                ["vanish.see"] = localized,
                ["server.edit"] = localized, ["physgun.move"] = localized,
                ["physgun.freeze"] = localized, ["props.manage"] = localized,
                ["props.cleanup"] = localized, ["promo.manage"] = localized,
                ["reports.read"] = localized, ["actions.read"] = localized
            }
        },

        --- Private feedback for rejected commands. Internal errors stay in the console.
        Commands = {
            Denied = localized,
            Arguments = localized,
            Cooldown = localized,
            Failed = localized,
            CannotDrop = localized,
            NoSpace = localized,
            DropWeapon = localized,
            DropAmount = localized,
            InsufficientFunds = localized
        },
        -- #endregion

        -- #region [T03] Maps and players
        --- Warn the local player once when crossing either safe height limit.
        MapZones = {
            Below = localized,
            Above = localized
        },
        -- #endregion

        -- #region [T04] Building and props
        --- Titles and two-line model tooltips for the BaseWars creation tabs in the Q menu.
        SpawnMenu = {
            Props = localized,
            Shop = localized,
            PropHealth = localized,
            PropIndestructible = localized
        },

        --- Tool Gun hints, Q menu controls and server setting titles for built-in building tools.
        BuildTools = {
            Setting = localized, Key = localized, Seconds = localized,
            AutoClose = localized, OpenMaterial = localized, OpenAlpha = localized,
            OpenSound = localized, CloseSound = localized,
            --- Material names follow the server-approved open appearances, with zero retaining the original.
            DoorMaterials = { [0] = localized, localized, localized, localized, localized },
            --- Both sound selectors use the same style order. Zero mutes just that action.
            DoorSounds = { [0] = localized, localized, localized, localized, localized },
            Copies = localized, Gap = localized, Direction = localized, Face = localized,
            Local = localized, Distance = localized, Rotation = localized,
            Action = localized, Offset = localized, Freeze = localized,
            --- Precision uses opposite mouse buttons for incremental adjustments and a two-click snap.
            Actions = { [0] = localized, localized, localized },
            Selected = localized,
            Line = localized, Text = localized, Size = localized, Color = localized,
            CollisionRestored = localized, IgnoreMap = localized,
            --- Local directions for the Stacker selector, in model coordinates.
            Directions = { localized, localized, localized, localized, localized, localized },
            --- HUD instructions use the same action keys as Sandbox tool modes.
            Modes = {
                --- Bind a prop to its owner's key and matching access panels.
                bw_fadingdoor = {
                    name = localized, desc = localized,
                    left = localized, right = localized,
                    help = localized
                },
                --- Only the Q menu sets a PIN. Physical panels accept access attempts.
                bw_keypad = {
                    name = localized, desc = localized,
                    left = localized, right = localized,
                    help = localized
                },
                --- Copy adjacent props using the selected model axis or surface normal.
                bw_stacker = {
                    name = localized, desc = localized,
                    left = localized, right = localized,
                    help = localized
                },
                --- Positive and negative steps support fine adjustments without a physics gun.
                bw_precision = {
                    name = localized, desc = localized,
                    left = localized, right = localized,
                    help = localized
                },
                --- Disable only the collision pair between the target prop and world geometry.
                bw_nocollideworld = {
                    name = localized, desc = localized,
                    left = localized, right = localized,
                    help = localized
                },
                --- Place and edit individually styled text lines on a prop or map surface.
                bw_3d2dtext = {
                    name = localized, desc = localized,
                    left = localized, right = localized,
                    help = localized
                }
            },
            --- Keypad display, physical button labels and inline Q menu feedback.
            Panel = {
                Ready = localized, Offline = localized, Wait = localized,
                Accepted = localized, Rejected = localized, Hold = localized, Fingerprint = localized,
                FriendAccess = localized,
                FriendHint = localized,
                HideInput = localized, InputHint = localized,
                Hint = localized,
                Clear = localized, Enter = localized, Mask = "*", NoDoor = localized,
                --- Printed digits in button order, with zero between Clear and Enter.
                Digits = { "1", "2", "3", "4", "5", "6", "7", "8", "9", [11] = "0" }
            }
        },

        --- Labels, permission hints and confirmation prompts in the Utilities prop protection panel.
        PropProtection = {
            Category = localized,
            Option = localized,
            Name = localized,
            Global = localized,
            World = localized,
            Disconnected = localized,
            GlobalHint = localized,
            WorldHint = localized,
            DisconnectedHint = localized,
            Friend = localized,
            LockFriends = localized,
            LockFaction = localized,
            LockHint = localized,
            Physgun = localized,
            Hands = localized,
            Gravgun = localized,
            Toolgun = localized,
            Intro = localized,
            Groups = localized,
            Hint = localized,
            AdminHint = localized,
            CopyName = localized,
            CopyID = localized,
            Admin = localized,
            Freeze = localized,
            Remove = localized,
            Cleanup = localized,
            ConfirmPlayer = localized,
            ConfirmCleanup = localized,
            Confirm = localized,
            Cancel = localized,
            Frozen = localized,
            Removed = localized,
            Failed = localized
        },
        -- #endregion

        -- #region [T05] Economy and leveling
        --- Shared short numbers on shop cards and equipment labels. Billing always uses the exact value.
        Numbers = {
            Compact = localized,
            Measurement = localized,
            Fraction = localized,
            Exponent = localized,
            --- Short scales starting with thousands. Larger amounts use scientific notation.
            Suffixes = { localized, localized, localized, localized }
        },

        --- Reorder the four bracketed rewards freely. Zero amounts hide their entire block.
        --- The last separator also joins the two remaining rewards when one is hidden.
        Payday = localized,

        --- Private warning after a death pickup has been funded by the player's balance.
        MoneyLost = localized,

        --- The sign shows the available balance and the leading donor over this box's lifetime.
        Donations = {
            Leader = localized, First = localized,
            Hint = localized,
            Collected = localized,
            Failed = localized
        },

        --- A single experience award can cross several levels. Show only the final level.
        LevelUp = localized,

        --- F4 skill navigation, rank details and private purchase feedback.
        Skills = {
            Title = localized, Level = localized, Available = localized, Spent = localized,
            Points = localized, Invested = localized,
            Rank = localized, Price = localized, Mastered = localized,
            Current = localized, Next = localized, First = localized,
            Requires = localized, Requirement = localized, Unlocked = localized,
            Learn = localized, Upgrade = localized, Locked = localized,
            Missing = localized, Reset = localized, Cancel = localized,
            ResetTitle = localized, Refund = localized,
            Pay = localized, ResetCost = localized,
            ResetAmount = localized, NoCost = localized,
            CompareResets = localized,
            Loading = localized, Pending = localized, Retry = localized,
            Learned = localized, Cleared = localized,
            Empty = localized, Funds = localized,
            State = localized,
            Wait = localized, Timeout = localized,
            Changed = localized,
            Unavailable = localized,
            Failed = localized,

            BranchReset = localized, BranchTitle = localized, Free = localized,
            BranchRefund = localized,
            BranchCleared = localized, LockedCombat = localized,
            FreeRevision = localized,
            Swapped = localized, Full = localized,
            Equip = localized, Unequip = localized, EnableMastery = localized, DisableMastery = localized,
            Slots = localized,
            Ready = localized, Inactive = localized, Active = localized, Mastery = localized,
            Countdown = localized, Remaining = localized, Stacks = localized,
            Shield = localized, InBranch = localized,
            PassiveCost = localized, Suspended = localized,
            OverBudget = localized,
            KillRule = localized,
            Technique = localized, Techniques = localized, Mechanics = localized,
            Joined = localized, Status = localized, SlotLabel = localized,
            Passive = localized, SlotHint = localized,
            Cooldown = localized, PassiveRank = localized,
            MasteryPath = localized, Capped = localized,
            LimitWarning = localized,
            Limits = localized,
            --- The build summary shows only learned skills and groups effects with matching conditions.
            Summary = {
                Open = localized, Back = localized, Title = localized,
                Empty = localized, Hint = localized,
                Bonus = localized, Penalty = localized, Stacking = localized,
                Positive = localized, Negative = localized, Percent = localized, Seconds = localized,
                Source = localized, Scope = localized,
                Base = localized, WithSkills = localized, Change = localized, Arrow = "→",
                MovementTitle = localized, DamageTitle = localized,

                --- Filter labels and section headings distinguish outgoing and incoming changes.
                Sections = {
                    All = localized, Movement = localized, Vitals = localized, Abilities = localized,
                    Techniques = localized, Mechanics = localized,
                    DamageDealt = localized, DamageTaken = localized
                },

                --- Stat labels specify the units and timing of non-damage bonuses.
                Stats = {
                    RunSpeed = localized, WalkSpeed = localized, SlowWalkSpeed = localized,
                    CrouchedWalkSpeed = localized, LadderClimbSpeed = localized, JumpPower = localized,
                    SpawnHealth = localized, SpawnArmor = localized,
                    MaxArmor = localized, RecoveryHaste = localized,
                    HealthRegen = localized, SecondWind = localized,
                    ArmorRegen = localized, ArmorReserve = localized,
                    KillHealth = localized, MeleeKillHealth = localized,
                    MeleeKillArmor = localized
                },

                --- The other participant is the victim for dealt damage and the attacker for taken damage.
                Targets = {
                    Any = localized, Players = localized, Self = localized, Props = localized,
                    Equipment = localized, Monsters = localized
                },

                --- Each key corresponds to a shared damage predicate in the skill catalog.
                Conditions = {
                    Always = localized, Shock = localized, Blast = localized,
                    Melee = localized, Fall = localized, Crush = localized, Fire = localized,
                    Toxic = localized, Drown = localized, Adjacent = localized,
                    Close = localized, Far = localized, Distant = localized,
                    Crouching = localized, Concealed = localized,
                    Critical = localized, Wounded = localized, Large = localized,
                    Weak = localized, Equipment = localized, Electric = localized,
                    Damaged = localized, ArmoredBullet = localized,
                    FarBullet = localized, Plated = localized, Sunder = localized,
                    Healthy = localized, BloodRush = localized,
                    FastBullet = localized, Steady = localized
                }
            },

            --- Branch titles on the skill tree navigation strip.
            Branches = {
                bulwark = localized, assault = localized, scout = localized, raider = localized,
                ranger = localized, survival = localized, brawler = localized, engineer = localized
            },

            --- Stable node IDs keep translated names separate from saved grants.
            Names = {
                vitality = localized, plating = localized, reinforced = localized, heavyweight = localized,
                tolerance = localized, steel_core = localized, last_reserve = localized, fortress = localized,
                advance = localized, point_blank = localized, charge = localized, last_mag = localized,
                evasion = localized, combat_rush = localized, adrenaline = localized, overdrive = localized,
                quick_step = localized, sprinter = localized, spring = localized, parkour = localized,
                roll = localized, escape = localized, stride = localized, double_jump = localized,
                demolition = localized, sabotage = localized, shrapnel = localized, demolition_expert = localized,
                emp = localized, breach_signal = localized, blast_suit = localized, weakness = localized,
                long_shot = localized, steady_aim = localized, cover = localized, first_blood = localized,
                head_refill = localized, piercer = localized, relocation = localized, mark = localized,
                recovery = localized, first_aid = localized, second_chance = localized, field_repair = localized,
                adaptation = localized, reserve = localized, field_medicine = localized, emergency = localized,
                heavy_hand = localized, guard = localized, counter = localized, thick_skin = localized,
                lunge = localized, executioner = localized, vampire = localized, combo = localized,
                service = localized, insulated = localized, economy = localized, battery = localized,
                reinforce = localized, failsafe = localized, grounding = localized, repair = localized
            },

            --- Passive descriptions display the cumulative value. Technique ranks add behavior in order.
            Descriptions = {
                vitality = localized,
                plating = localized,
                reinforced = localized,
                heavyweight = localized,
                tolerance = localized,
                steel_core = localized,
                last_reserve = localized,
                --- Each rank describes the additional behavior of fortress.
                fortress = {
                    localized,
                    localized,
                    localized
                },
                advance = localized,
                point_blank = localized,
                charge = localized,
                last_mag = localized,
                evasion = localized,
                combat_rush = localized,
                adrenaline = localized,
                --- Each rank describes the additional behavior of overdrive.
                overdrive = {
                    localized,
                    localized,
                    localized
                },
                quick_step = localized,
                sprinter = localized,
                spring = localized,
                parkour = localized,
                roll = localized,
                escape = localized,
                stride = localized,
                --- Each rank describes the additional behavior of double jump.
                double_jump = {
                    localized,
                    localized,
                    localized
                },
                demolition = localized,
                sabotage = localized,
                shrapnel = localized,
                demolition_expert = localized,
                emp = localized,
                breach_signal = localized,
                blast_suit = localized,
                --- Each rank describes the additional behavior of weakness.
                weakness = {
                    localized,
                    localized,
                    localized
                },
                long_shot = localized,
                steady_aim = localized,
                cover = localized,
                first_blood = localized,
                head_refill = localized,
                piercer = localized,
                relocation = localized,
                --- Each rank describes the additional behavior of mark.
                mark = {
                    localized,
                    localized,
                    localized
                },
                recovery = localized,
                first_aid = localized,
                second_chance = localized,
                field_repair = localized,
                adaptation = localized,
                reserve = localized,
                field_medicine = localized,
                --- Each rank describes the additional behavior of emergency.
                emergency = {
                    localized,
                    localized,
                    localized
                },
                heavy_hand = localized,
                guard = localized,
                counter = localized,
                thick_skin = localized,
                lunge = localized,
                executioner = localized,
                vampire = localized,
                --- Each rank describes the additional behavior of combo.
                combo = {
                    localized,
                    localized,
                    localized
                },
                service = localized,
                insulated = localized,
                economy = localized,
                battery = localized,
                reinforce = localized,
                failsafe = localized,
                grounding = localized,
                --- Each rank describes the additional behavior of repair.
                repair = {
                    localized,
                    localized,
                    localized
                }
            }
        },

        --- F4 code redemption, referral progress and private server responses.
        Rewards = {
            Category = localized,
            Promo = localized,
            Referral = localized,
            Admin = localized,
            Redeem = localized,
            Apply = localized,
            Refresh = localized,
            Enter = localized,
            PromoHint = localized,
            Format = localized,
            Unavailable = localized,
            Denied = localized,
            NotReady = localized,
            Failure = localized,
            Wait = localized,
            Timeout = localized,
            Unknown = localized,
            Expired = localized,
            Full = localized,
            Used = localized,
            NoSpace = localized,
            HasWeapon = localized,
            NoItem = localized,
            KarmaFull = localized,
            RoleDenied = localized,
            RoleConflict = localized,
            RoleGrant = localized,
            Success = localized,
            Reward = localized,
            Item = localized,
            Separator = "   /   ",
            Money = localized,
            Coins = localized,
            Exp = localized,
            Karma = localized,
            Weapon = localized,
            Entity = localized,
            Role = localized,
            RoleDuration = localized,
            NoRole = localized,
            NotAvailable = localized,

            --- The inviter and invited player can have different payout amounts.
            Invite = {
                Own = localized,
                Copy = localized,
                Copied = localized,
                Stats = localized,
                Hint = localized,
                Inviter = localized,
                Guest = localized,
                Experience = localized,
                Enter = localized,
                Rule = localized,
                Self = localized,
                Already = localized,
                Linked = localized,
                Progress = localized,
                Paid = localized,
                Payout = localized
            },

            --- Administration controls for issuing codes and changing their availability.
            Manage = {
                New = localized,
                Code = localized,
                Create = localized,
                Save = localized,
                Cancel = localized,
                Edit = localized,
                Enable = localized,
                Disable = localized,
                Delete = localized,
                ConfirmDelete = localized,
                DeleteWarning = localized,
                KeepRewards = localized,
                Deleted = localized,
                Changed = localized,
                Total = localized,
                PerPlayer = localized,
                Hours = localized,
                Unchanged = localized,
                Rewards = localized,
                Usage = localized,
                Unlimited = localized,
                Active = localized,
                Disabled = localized,
                Expired = localized,
                Full = localized,
                Until = localized,
                Date = localized,
                Empty = localized,
                Previous = localized,
                Next = localized,
                Page = localized,
                Duplicate = localized,
                Invalid = localized,
                InvalidRole = localized,
                MissingRole = localized,
                Missing = localized,
                Saved = localized,
                Fixed = localized
            }
        },
        -- #endregion

        -- #region [T06] Achievements
        --- Localizes the achievement collection, personal daily goals and login calendar.
        Achievements = {
            Category = localized, Lifetime = localized, Daily = localized, Login = localized,
            Progress = localized, Count = localized, Day = localized,
            Streak = localized, Cycle = localized, Today = localized,
            Next = localized, Earned = localized, Upcoming = localized, Active = localized,
            Previous = localized, Page = localized,
            Reset = localized, NextDay = localized,
            Personal = localized,
            Automatic = localized, Empty = localized,
            Restart = localized,
            Resume = localized,
            All = localized,
            Unlocked = localized, Award = localized, Bonus = localized,
            Loading = localized, Disabled = localized,
            Movement = localized, Building = localized, Mixed = localized,
            Pair = localized, TaskTitle = localized,
            DailyHint = localized,
            --- Describe the independent conditions used by personal daily tasks.
            Objectives = {
                dash = localized,
                walk = localized,
                crouch = localized,
                back = localized,
                side = localized,
                jump = localized,
                models = localized,
                light = localized,
                heavy = localized,
                move = localized,
                raise = localized,
                freeze = localized
            },
            --- Daily mission titles are independent of permanent milestone tracks.
            Missions = {
                pace = localized,
                returntrip = localized,
                footwork = localized,
                intervals = localized,
                trail = localized,
                stealth = localized,
                blueprint = localized,
                crane = localized,
                balance = localized,
                install = localized,
                remodel = localized,
                wall = localized,
                recon = localized,
                retreat = localized,
                fort = localized,
                anchor = localized,
                tunnel = localized,
                tower = localized
            },
            --- Names and objectives also identify the available actions in the staff editor.
            Actions = {
                --- Time counts only while the system is enabled.
                minutes = { Name = localized, Goal = localized },
                --- Count distinct days regardless of gaps between visits.
                visits = { Name = localized, Goal = localized },
                --- Count completed daily tasks across calendar days.
                tasks = { Name = localized, Goal = localized },
                --- Only levels earned through experience qualify.
                levels = { Name = localized, Goal = localized },
                --- Only newly learned ranks in the same build contribute to the record.
                skills = { Name = localized, Goal = localized },
                --- Count actual periodic payouts.
                paydays = { Name = localized, Goal = localized },
                --- Only money earned from regular pay counts.
                salary = { Name = localized, Goal = localized },
                --- Count paid shop orders, excluding gifts and transfers.
                purchases = { Name = localized, Goal = localized },
                --- Count the original cost of confirmed purchases.
                spending = { Name = localized, Goal = localized },
                --- Count settled shop refunds from voluntary sales.
                sales = { Name = localized, Goal = localized },
                --- Count successful Sandbox prop spawns.
                props = { Name = localized, Goal = localized },
                --- Count successful uses of structural reinforcement.
                reinforced = { Name = localized, Goal = localized },
                --- Count equipment HP restored through field repairs.
                repairs = { Name = localized, Goal = localized },
                --- Only damage to hostile property qualifies.
                siege = { Name = localized, Goal = localized },
                --- Count lethal structural hits separately from total damage.
                breaches = { Name = localized, Goal = localized },
                --- Only verified kills against other players qualify.
                kills = { Name = localized, Goal = localized },
                --- Count only fatal club or blade hits.
                melee = { Name = localized, Goal = localized },
                --- Distance is measured on the server at the time of the kill.
                range = { Name = localized, Goal = localized },
                --- Count joining a faction independently from creating one.
                joined = { Name = localized, Goal = localized },
                --- Count the first successful creation, excluding renames.
                founded = { Name = localized, Goal = localized },
                --- Count coin purchases, including items bought for others.
                cosmetics = { Name = localized, Goal = localized },
                --- Footsteps are reported by server movement on foot.
                steps = { Name = localized, Goal = localized },
                --- Count footsteps taken at running speed with sprint held.
                sprint = { Name = localized, Goal = localized },
                --- Count only dry landings at jump speed, excluding vehicles and noclip.
                landings = { Name = localized, Goal = localized },
                --- Count paydays as a member of a player faction.
                squad = { Name = localized, Goal = localized },
                --- Reward a leader when another human joins the faction.
                recruits = { Name = localized, Goal = localized },
                --- Count purchases of scripted shop entities.
                equipment = { Name = localized, Goal = localized },
                --- Count voluntary sales at full health.
                mint = { Name = localized, Goal = localized },
                --- Count collected cash stacks left by another human on death.
                cashloot = { Name = localized, Goal = localized },
                --- Only cases dropped by other humans count.
                cases = { Name = localized, Goal = localized },
                --- Count final ranks acquired while tracking was enabled.
                mastered = { Name = localized, Goal = localized },
                --- Refunded points must exceed the previous record to count again.
                points = { Name = localized, Goal = localized },
                --- Count damage from explosions to hostile structures.
                blast = { Name = localized, Goal = localized },
                --- Count destroyed electrical equipment owned by opponents.
                blackout = { Name = localized, Goal = localized },
                --- Count equipment HP restored for other faction members.
                support = { Name = localized, Goal = localized },
                --- Require a confirmed bullet kill with a head hit in the same tick.
                headshots = { Name = localized, Goal = localized },
                --- Count kills from bullets or shotgun pellets.
                ballistic = { Name = localized, Goal = localized },
                --- Count explosive kills against enemy players.
                explosive = { Name = localized, Goal = localized },
                --- Require a surviving attacker at or below one quarter of max health.
                clutch = { Name = localized, Goal = localized },
                --- Remember the previous eligible killer only for this connection.
                revenge = { Name = localized, Goal = localized },
                --- Count committed sales of unequipped cosmetic items.
                cosales = { Name = localized, Goal = localized },
                --- Introduce the cosmetic equipment controls.
                outfit = { Name = localized, Goal = localized },
                --- Introduce the saved cosmetic fit editor.
                tailor = { Name = localized, Goal = localized },
                --- Count codes redeemed successfully, excluding rejected attempts.
                promo = { Name = localized, Goal = localized },
                --- Count fully completed personal daily sets once per day.
                sets = { Name = localized, Goal = localized },
                --- Count completed login cycles of the configured length.
                cycles = { Name = localized, Goal = localized },
                --- Transferring an existing item does not count.
                gifts = { Name = localized, Goal = localized }
            },
            --- Labels for the server-authorized catalog editor and its audit messages.
            Editor = {
                Settings = localized, Enabled = localized, Cycle = localized,
                ResetHour = localized, Offset = localized, Count = localized,
                ResetOnMiss = localized, Notify = localized,
                KillCooldown = localized,
                New = localized, Edit = localized, Save = localized, Action = localized, Target = localized,
                Title = localized, Status = localized, Default = localized, Custom = localized,
                Invalid = localized,
                Conflict = localized, Pool = localized,
                Limits = localized,
                Changed = localized, NewTitle = localized, Login = localized,
                First = localized, Second = localized, TaskLimits = localized,
                Objective = localized
            }
        },
        -- #endregion

        -- #region [T07] Factions and raids
        --- Faction commands, private invitations, membership events and local visibility settings.
        Factions = {
            Citizen = localized, -- Reserved label for players without a faction. It grants no membership.
            Usage =
            localized,
            Help =
            localized,
            Console = localized,
            ConsoleOnly = localized,
            Unavailable = localized,
            NotReady = localized,
            AlreadyMember = localized,
            NoFaction = localized,
            NotFound = localized,
            NoFactions = localized,
            Denied = localized,
            InvalidName = localized,
            InvalidTag = localized,
            InvalidPassword = localized,
            Locked =
            localized,
            Full = localized,
            Cooldown = localized,
            InvalidPlayer = localized,
            UnavailablePlayer = localized,
            InviteSent = localized,
            InvitePending = localized,
            Invited = localized,
            Created = localized,
            Joined = localized,
            Left = localized,
            LeftSelf = localized,
            Kicked = localized,
            KickedSelf = localized,
            Disbanded = localized,
            Restored = localized,
            RankChanged = localized,
            Updated = localized,
            Damage = localized,
            On = localized,
            Off = localized,
            Open = localized,
            Protected = localized,
            Shades = localized,
            Listing = localized,
            Member = localized,
            Reserved = localized,
            Tagged = localized,
            HaloHelp = localized,
            NametagsHelp = localized,
            ThroughWallsHelp = localized,
            AlliesHelp = localized,
            Halo = localized,

            --- F4 navigation, roster controls, management actions and feedback for the local player.
            Menu = {
                Category = localized,
                All = localized,
                Mine = localized,
                Own = localized,
                LeaveShort = localized,
                Personal = localized,
                Citizens = localized,
                FilterAll = localized,
                FilterFree = localized,
                Search = localized,
                NoMatches = localized,
                CreateSymbol = "+",
                Showing = localized,
                NoPlayers = localized,
                CitizenHint = localized,
                Leader = localized,
                PublicAccess = localized,
                PrivateAccess = localized,
                Offline = localized,
                Current = localized,
                Capacity = localized,
                Unlimited = localized,
                PlayerInfo = localized,
                Roster = localized,
                Members = localized,
                Summary = localized,
                Settings = localized,
                SettingsHint = localized,
                NewPassword = localized,
                PlayerHint = localized,
                Profile = localized,
                CopyID = localized,
                Copied = localized,
                Reserved = localized,
                Join = localized,
                Full = localized,
                Joined = localized,
                LeaveFirst = localized,
                JoinHint = localized,
                Password = localized,
                InvalidJoin = localized,
                InvalidTag = localized,
                Invite = localized,
                Kick = localized,
                Promote = localized,
                Demote = localized,
                Transfer = localized,
                Leave = localized,
                Disband = localized,
                Confirm = localized,
                Save = localized,
                Unlock = localized,
                Players = localized,
                Objects = localized,
                Highlight = localized,
                Nametags = localized,
                ThroughWalls = localized,
                Allies = localized,
                Toggle = localized,
                Yes = localized,
                No = localized,
                PendingAction = localized,
                LeaderOnly = localized,

                --- Confirm changes that affect another player or cannot be undone.
                Confirmations = {
                    kick = localized,
                    transfer = localized,
                    leave = localized,
                    disband = localized,
                    open = localized
                },

                --- Shared creation and editing controls. Blank passwords preserve existing access during edits.
                Title = localized,
                Details = localized,
                Subtitle = localized,
                Name = localized,
                TagHint = localized,
                Color = localized,
                Random = localized,
                Hex = localized,
                Open = localized,
                Protected = localized,
                PasswordHint = localized,
                Show = localized,
                Hide = localized,
                Cancel = localized,
                Submit = localized,
                BadColor = localized,
                Timeout = localized
            },

            --- Display names for internal rank keys used in the roster and change notices.
            Ranks = { leader = localized, officer = localized, member = localized }
        },

        --- Explain raid eligibility, private radar reports and the changing objective in F4.
        Raids = {
            Category = localized, Scanner = localized, Intel = localized, Active = localized,
            Range = localized,
            Protected = localized, Exposed = localized,
            Equipped = localized,
            Blocked = localized,
            Jammed = localized,
            Revealed = localized,
            Report = localized,
            Invalid = localized,
            Unavailable = localized,
            NoRadar = localized,
            Busy = localized,
            Resting = localized,
            Cooling = localized,
            Expired = localized,
            Copper = localized,
            Balance = localized,
            Rank = localized,
            Restricted = localized,
            Started = localized,
            ChatStart = localized,
            ChatWin = localized,
            ChatDefense = localized,
            ChatEarnings = localized,
            End = localized, ConfirmEnd = localized, Cancel = localized,
            EndDenied = localized,
            EndHint = localized,
            ConfirmWin = localized,
            ConfirmLoss = localized,
            Rule = localized,
            Out = localized,
            Support = localized,
            Inactive = localized,
            Dead = localized,
            Won = localized,
            Lost = localized,
            Search = localized, Scan = localized, Start = localized,
            Ready = localized, Recharge = localized, Recovery = localized,
            Time = localized, Threshold = localized, Refresh = localized,
            Solo = localized, Empty = localized,
            NoReports = localized,
            ReportsHint = localized,
            Profit = localized, Valid = localized,
            Sizes = localized,
            NoRaid = localized, Attack = localized, Defense = localized,
            Remaining = localized, Battle = localized,
            Objective = localized,
            Progress = localized,
            Limits = localized
        },

        --- Use the same titles in the personal profile, the roster and private status notices.
        Reputation = {
            --- Each key matches a reputation level ID and its entry in Colors.Reputation.
            Titles = {
                Hero = localized, Respected = localized, Trusted = localized, Neutral = localized,
                Offender = localized, Criminal = localized, Outlaw = localized
            },
            Status = localized,
            Wanted = localized,
            Listed = localized,
            Cleared = localized,
            Paid = localized,
            Ineligible = localized,
            Cooldown = localized,
            Unavailable = localized,
            Defended = localized
        },
        -- #endregion

        -- #region [T08] Equipment and production
        --- Equipment context actions and private feedback for personal respawns and owner upgrades.
        Equipment = {
            Sell = localized,
            --- Confirm the exact payout for the selected item before sending a context sale.
            Sale = {
                Title = localized,
                Prompt = localized,
                Confirm = localized,
                Cancel = localized
            },
            --- One confirmation covers the next level of every eligible device in reach.
            UpgradeAll = {
                Title = localized,
                Prompt = localized,
                Confirm = localized,
                Empty = localized,
                Changed = localized,
                Failed = localized,
                Done = localized
            },
            Ground = localized,
            LostSpawn = localized,
            Target = localized,
            Required = localized,
            Maximum = localized,
            Failed = localized,
            Upgraded = localized
        },

        --- World object names and feedback shown when items are collected.
        Entities = {
            Base = localized,
            Electric = localized,
            PropPhysics = localized,
            Money = localized,
            MoneyPickup = localized,
            WeaponCase = localized
        },

        --- Public storage displays, case selection and private withdrawal feedback.
        Storage = {
            Cash = localized,
            Balance = localized,
            Cases = localized,
            Capacity = localized,
            Menu = localized,
            Rounds = localized,
            Take = localized,
            Empty = localized,
            Changed = localized,
            Failed = localized,
            Withdrawn = localized
        },

        --- Show the next physical payout and remaining powered time above the printer.
        Printer = {
            Lucky = localized,
            Working = localized,
            Paused = localized,
            Blocked = localized,
            Empty = localized,
            Burning = localized,
            Stock = localized,
            Heat = localized,
            Cooled = localized
        },

        --- Machine labels show effective range, remaining consumables and private activation feedback.
        Machines = {
            Unlinked = localized,
            Linked = localized,
            Travel = localized,
            ExitBlocked = localized,
            Cooldown = localized,
            Shield = localized,
            InvalidLeech = localized,
            InvalidShield = localized,
            Disarmed = localized,
            Caught = localized,
            Armed = localized,
            Launch = localized,
            Pulse = localized,
            Scanned = localized,
            EMP = localized,
            Range = localized,
            Cool = localized,
            Water = localized,
            NoBank = localized,
            NoFunds = localized,
            Alarm = localized,
            FactionAlarm = localized,
            Ready = localized,
            Active = localized,
            Jammed = localized,
            InvalidDrill = localized,
            AttackOnly = localized,
            Failed = localized
        },

        --- The private terminal shows an owner's equipment and current production estimates.
        Computer = {
            Title = localized,
            Summary = localized,
            Device = localized, Health = localized, Power = localized, Status = localized,
            Production = localized, Off = localized, Enable = localized, Disable = localized, Close = localized,
            Name = localized, HP = localized, Watts = localized, Generator = localized,
            Printer = localized
        },

        --- Order details, operating states and feedback for the factory menu and equipment label.
        WeaponFactory = {
            Ready = localized,
            Duration = localized,
            Reserve = localized,
            Craft = localized,
            Terms = localized,
            Powered = localized,
            PowerRequired = localized,
            Ordering = localized,
            Started = localized,
            Busy = localized,
            NoPower = localized,
            Working = localized,
            Paused = localized,
            Blocked = localized,
            Unavailable = localized
        },

        --- Display the order price and time before payment for a level-eligible booster.
        BoosterFactory = {
            Ready = localized,
            Odds = localized,
            Brewing = localized,
            Started = localized,
            Unavailable = localized
        },
        -- #endregion

        -- #region [T09] Combat and consumables
        --- Sandbox weapon grouping, operating instructions and HUD labels.
        Weapons = {
            Hands = "#basewars.hands",
            Category = localized,
            GasGrenade = localized,
            Blowtorch = localized,
            --- Sandbox weapon name, controls and countdown on the planted charge.
            C4 = {
                Name = localized,
                Instructions = localized,
                Controls = localized,
                Countdown = localized,
                InvalidSurface = localized
            },
            Ammo = localized,
            HandsGlyph = "C" -- Icon in the creditslogo font. Keep this glyph when translating.
        },

        --- Explain when a one-use supply is consumed and how long a helmet lasts.
        Supplies = {
            Equipped = localized,
            Broken = localized,
            Tooltip = localized,
            Purchased = localized,
            --- Append instructions to the shop price and requirements for each supply.
            Hints = {
                ammo = localized,
                medkit = localized,
                armor = localized,
                helmet = localized,
                antiscan = localized,
                repair = localized,
                extinguisher = localized,
                lock = localized
            }
        },

        --- Explain public pickup, private effect changes and the risk of taking a new type at the limit.
        Boosters = {
            Base = localized,
            Tooltip = localized,
            Purchased = localized,
            Sold = localized,
            Used = localized,
            Renewed = localized,
            Expired = localized,
            Limit = localized,
            Overdose = localized,
            Revived = localized,
            Hologram = localized,
            Triggered = localized,
            AnchorBlocked = localized,
            AnchorHurt = localized,
            Unavailable = localized,

            --- Shop hints describe each effect and the controls for active abilities.
            Descriptions = {
                bw_booster_double_jump = localized,
                bw_booster_regeneration = localized,
                bw_booster_speed = localized,
                bw_booster_painkiller = localized,
                bw_booster_rage = localized,
                bw_booster_nofall = localized,
                bw_booster_gasmask = localized,
                bw_booster_vampire = localized,
                bw_booster_armor_regen = localized,
                bw_booster_quiet = localized,
                bw_booster_assault = localized,
                bw_booster_repair = localized,
                bw_booster_magazine = localized,
                bw_booster_beacon = localized,
                bw_booster_anchor = localized,
                bw_booster_hologram = localized,
                bw_booster_evacuation = localized,
                bw_booster_invis = localized,
                bw_booster_resurrection = localized,
                bw_booster_dash = localized
            }
        },
        -- #endregion

        -- #region [T10] Shop catalog
        --- Catalog navigation, card captions and private purchase feedback for the Q menu shop.
        Shop = {
            AllItems = localized,
            Search = localized,
            ClearSearch = localized,
            NoResults = localized,
            Price = localized,
            Level = localized,
            Role = localized,
            Requirements = localized,
            NeedLevel = localized,
            NeedRole = localized,
            NeedBoth = localized,
            LimitReached = localized,
            Tooltip = localized,
            UpgradeTooltip = localized,
            TooltipPrice = localized,
            TooltipRole = localized,
            TooltipLimit = localized,
            WeaponReserve = localized,
            WeaponTooltip = localized,
            WeaponPurchased = localized,
            GeneratorTooltip = localized,
            ConsumerTooltip = localized,
            PrinterTooltip = localized,
            DeviceTooltip = localized,
            LuckyTooltip = localized,
            --- Machine cards describe placement, ownership and the effect of one paid activation.
            MachineHints = {
                bw_overclock_station = localized,
                bw_base_computer = localized,
                bw_item_teleporter = localized,
                bw_player_teleporter = localized,
                bw_tesla_fence = localized,
                bw_shield_generator = localized,
                bw_gravity_trap = localized,
                bw_flash_trap = localized,
                bw_disarm_trap = localized,
                bw_bear_trap = localized,
                bw_launch_pad = localized,
                bw_emp_bomb = localized,
                bw_shield_disruptor = localized,
                bw_raid_scanner = localized,
                bw_gas_trap = localized,
                bw_anti_jammer = localized,
                bw_cloaking_device = localized,
                bw_power_leech = localized,
                bw_fake_money = localized,
                bw_paper_press = localized,
                bw_money_collector = localized,
                bw_printer_cooler = localized,
                bw_repair_station = localized,
                bw_fire_sprinkler = localized,
                bw_laser_alarm = localized,
                bw_recycler = localized,
                bw_turret_jammer = localized,
                bw_breach_drill = localized
            },
            TurretHint = localized,
            --- These devices need no generator. Explain who can use them and what they accept.
            StandaloneHints = {
                bw_donation_box = localized,
                bw_radio = localized,
                bw_tv = localized
            },
            --- Public containers accept physical drops and never draw power.
            StorageHints = {
                cases = localized,
                cash = localized
            },
            --- Explain public access and the benefit of upgrading each powered device.
            ConsumerHints = {
                bw_radar = localized,
                bw_spawnpoint = localized,
                bw_turret_basic = localized,
                bw_turret_smg = localized,
                bw_turret_burst = localized,
                bw_turret_shotgun = localized,
                bw_turret_magnum = localized,
                bw_turret_plasma = localized,
                bw_turret_crossbow = localized,
                bw_turret_tesla = localized,
                bw_turret_beam = localized,
                bw_dispenser_health = localized,
                bw_weapon_factory = localized,
                bw_booster_factory = localized,
                bw_dispenser_ammo = localized
            },
            Unavailable = localized,
            NoSpace = localized,
            Purchased = localized,
            SellTarget = localized,
            SellTooLow = localized,
            SellFailed = localized,
            SellChanged = localized,
            --- One private offer covers every eligible purchase on the map.
            SellAll = {
                Title = localized,
                Prompt = localized,
                WithCases = localized,
                Confirm = localized,
                Empty = localized,
                Changed = localized,
                Failed = localized,
                Sold = localized
            },
            Sold = localized,
            OutOfWorld = localized,
            Destroyed = localized,
            Refunded = localized,

            --- Full minimum role names for tooltips and purchase errors.
            Roles = {
                user = localized, vip = localized, moderator = localized, admin = localized, superadmin = localized
            },

            --- Shorten only the role names that would crowd a model preview.
            CardRoles = { moderator = localized, superadmin = localized },

            --- Each sidebar choice shows all catalog sections assigned to that group.
            Groups = {
                generators = localized, printers = localized, base = localized,
                defense = localized, combat = localized, supplies = localized
            },

            --- Headings above the product grids preserve the individual sections and tiers.
            Categories = {
                generators_1 = localized,
                generators_2 = localized,
                generators_3 = localized,
                printers_1 = localized,
                printers_2 = localized,
                printers_3 = localized,
                equipment = localized,
                machines = localized,
                logistics = localized,
                defenses = localized,
                raid_devices = localized,
                turrets = localized,
                turrets_2 = localized,
                turrets_3 = localized,
                weapons = localized,
                supplies = localized,
                boosters = localized
            },

            --- Short product names for cards and purchase confirmations.
            Items = {
                bw_generator_atlas = localized,
                bw_generator_diesel = localized,
                bw_generator_grid = localized,
                bw_generator_forge = localized,
                bw_generator_dynamo = localized,
                bw_generator_relay = localized,
                bw_generator_turbine = localized,
                bw_generator_cyclone = localized,
                bw_generator_volt = localized,
                bw_generator_arc = localized,
                bw_generator_flux = localized,
                bw_generator_solar = localized,
                bw_generator_rotor = localized,
                bw_generator_vortex = localized,
                bw_generator_coil = localized,
                bw_generator_plasma = localized,
                bw_generator_ion = localized,
                bw_generator_orbit = localized,
                bw_generator_pulse = localized,
                bw_generator_quasar = localized,
                bw_generator_photon = localized,
                bw_generator_nova = localized,
                bw_generator_quantum = localized,
                bw_generator_nano = localized,
                bw_printer_copper = localized,
                bw_printer_lucky = localized,
                bw_overclock_station = localized,
                bw_base_computer = localized,
                bw_item_teleporter = localized,
                bw_player_teleporter = localized,
                bw_tesla_fence = localized,
                bw_shield_generator = localized,
                bw_gravity_trap = localized,
                bw_flash_trap = localized,
                bw_disarm_trap = localized,
                bw_bear_trap = localized,
                bw_launch_pad = localized,
                bw_emp_bomb = localized,
                bw_shield_disruptor = localized,
                bw_raid_scanner = localized,
                bw_gas_trap = localized,
                bw_anti_jammer = localized,
                bw_cloaking_device = localized,
                bw_power_leech = localized,
                bw_fake_money = localized,
                weapon_pistol = localized,
                weapon_357 = localized,
                bw_weapon_gas_grenade = localized,
                bw_printer_tin = localized,
                bw_printer_iron = localized,
                bw_printer_zinc = localized,
                bw_printer_brass = localized,
                bw_printer_cobalt = localized,
                bw_printer_nickel = localized,
                bw_printer_bronze = localized,
                bw_printer_steel = localized,
                bw_printer_silver = localized,
                bw_printer_gold = localized,
                bw_printer_titanium = localized,
                bw_printer_jade = localized,
                bw_printer_topaz = localized,
                bw_printer_quartz = localized,
                bw_printer_coral = localized,
                bw_printer_beryl = localized,
                bw_printer_opal = localized,
                bw_printer_amethyst = localized,
                bw_printer_garnet = localized,
                bw_printer_sapphire = localized,
                bw_printer_ruby = localized,
                bw_printer_emerald = localized,
                bw_printer_diamond = localized,
                bw_printer_lunar = localized,
                bw_printer_comet = localized,
                bw_printer_pulsar = localized,
                bw_printer_zenith = localized,
                bw_printer_aurora = localized,
                bw_printer_eclipse = localized,
                bw_printer_nebula = localized,
                bw_printer_altair = localized,
                bw_printer_cosmos = localized,
                bw_printer_vega = localized,
                bw_printer_solstice = localized,
                bw_printer_infinity = localized,
                bw_spawnpoint = localized,
                bw_radar = localized,
                bw_turret_basic = localized,
                bw_turret_smg = localized,
                bw_turret_burst = localized,
                bw_turret_shotgun = localized,
                bw_turret_magnum = localized,
                bw_turret_plasma = localized,
                bw_turret_crossbow = localized,
                bw_turret_tesla = localized,
                bw_turret_beam = localized,
                bw_dispenser_health = localized,
                bw_dispenser_ammo = localized,
                bw_weapon_factory = localized,
                bw_booster_factory = localized,
                bw_trashcan = localized,
                bw_bank = localized,
                bw_donation_box = localized,
                bw_radio = localized,
                bw_tv = localized,
                bw_paper_press = localized,
                bw_money_collector = localized,
                bw_printer_cooler = localized,
                bw_repair_station = localized,
                bw_fire_sprinkler = localized,
                bw_laser_alarm = localized,
                bw_recycler = localized,
                bw_turret_jammer = localized,
                bw_breach_drill = localized,
                bw_weapon_blowtorch = localized,
                bw_supply_ammo = localized,
                bw_supply_medkit = localized,
                bw_supply_armor = localized,
                bw_supply_helmet = localized,
                bw_supply_antiscan = localized,
                bw_supply_repair = localized,
                bw_supply_extinguisher = localized,
                bw_supply_lock = localized,
                bw_booster_double_jump = localized,
                bw_booster_regeneration = localized,
                bw_booster_speed = localized,
                bw_booster_painkiller = localized,
                bw_booster_rage = localized,
                bw_booster_nofall = localized,
                bw_booster_gasmask = localized,
                bw_booster_vampire = localized,
                bw_booster_armor_regen = localized,
                bw_booster_quiet = localized,
                bw_booster_assault = localized,
                bw_booster_repair = localized,
                bw_booster_magazine = localized,
                bw_booster_beacon = localized,
                bw_booster_anchor = localized,
                bw_booster_hologram = localized,
                bw_booster_evacuation = localized,
                bw_booster_invis = localized,
                bw_booster_resurrection = localized,
                bw_booster_dash = localized
            }
        },
        -- #endregion

        -- #region [T11] Player appearance
        --- Feedback for Workshop lookups and the numbered model list in the local console.
        WorkshopModels = {
            unavailable = localized,
            wrongtype = localized,
            banned = localized,
            unsupported = localized,
            cooldown = localized,
            oversized = localized,
            download = localized,
            archive = localized,
            empty = localized,
            invalid = localized,
            limited = localized,
            listed = localized,
            entry = localized
        },

        --- Labels and purchase feedback for the two F4 cosmetic pages.
        Cosmetics = {
            Category = localized, Shop = localized, Inventory = localized,
            Catalog = localized, Owned = localized, Equipped = localized,
            Filter = localized, Price = localized, LowFirst = localized, HighFirst = localized,
            --- Filter both the catalog and inventory by the visual type and body slot.
            Categories = { all = localized, hats = localized, accessories = localized, trails = localized, models = localized },
            --- Guide one Workshop purchase from a link to a specific player model and its permanent receipt.
            Workshop = {
                Card = localized, Source = localized, Link = localized,
                Prompt = localized,
                Check = localized, Checking = localized, Preview = localized,
                Hint = localized,
                Label = localized, Details = localized,
                Number = localized, Previous = localized, Next = localized,
                Confirm = localized,
                Title = localized, Buy = localized, Cancel = localized,
                Bought = localized, Retry = localized
            },
            Balance = localized, Single = localized,
            Preview = localized, Current = localized, Rotate = localized,
            TryOn = localized, Reset = localized,
            Buy = localized, Equip = localized, Unequip = localized,
            Full = localized, Adjust = localized, Saved = localized,
            --- Label transforms, trail settings and the RGB picker in the fitting room.
            Fit = {
                Position = localized, Rotation = localized, Distance = localized, Angle = localized,
                Percent = localized, Width = localized,
                TrailPosition = localized, Trail = localized, LifetimeValue = localized,
                LengthHint = localized,
                LifetimeHint = localized,
                Color = localized, ResetColor = localized, Back = localized,
                ResetParameter = localized,
                Hex = localized, DefaultHex = localized,
                Save = localized, Reset = localized, Cancel = localized, Less = "−", More = "+",
                --- Match the saved fields. The RGB picker handles field 8 separately.
                Axes = { localized, localized, localized, localized, localized, localized, localized, [9] = localized, [10] = localized }
            },
            Missing = localized, Bought = localized,
            Empty = localized, Browse = localized, NoItems = localized,
            Loading = localized, Pending = localized, Retry = localized,
            Changed = localized, Wait = localized,
            Unavailable = localized,
            Failed = localized, Timeout = localized,
            State = localized,
            NotOwned = localized, Duplicate = localized,
            Funds = localized,
            ItemHint = localized, Recipient = localized,
            Amount = localized, RemoveFirst = localized,
            RecipientOwns = localized,
            CoinsSent = localized, CoinsReceived = localized,
            GiftSent = localized, GiftReceived = localized,
            GiftBought = localized,
            --- Confirm the payout before selling an unequipped item back to the shop.
            Sale = {
                Hint = localized, Offer = localized, Title = localized,
                Prompt = localized,
                Confirm = localized, Cancel = localized, Sold = localized
            },
            --- Guide the sender from the F4 balance through amount entry and final confirmation.
            Transfer = {
                Title = localized, Choose = localized, Next = localized,
                Amount = localized,
                Retry = localized,
                Confirm = localized,
                Send = localized, Cancel = localized
            },
            --- Identify the online recipient and confirm a permanent transfer from either F4 tab.
            Gift = {
                Hint = localized, Choose = localized, Player = localized,
                BuyHint = localized, Buy = localized, Own = localized,
                BuyPrompt = localized,
                BuyTitle = localized, BuySend = localized,
                Empty = localized, Gone = localized,
                Title = localized, Prompt = localized,
                Send = localized, Cancel = localized
            },

            --- Use the same keys as Cosmetics.Slots for the location shown on each card.
            Slots = {
                head = localized, face = localized, chest = localized, back = localized, waist = localized, trail = localized,
                left_shoulder = localized, right_shoulder = localized, left_hand = localized,
                right_hand = localized, left_foot = localized, right_foot = localized
            },

            --- Match each shop item ID to a name that can be translated without changing ownership.
            Items = {
                top_hat = localized, graduation_cap = localized, chef_hat = localized,
                traffic_cone = localized, bucket_helm = localized, lamp_hat = localized,
                donut_hat = localized, melon_hat = localized, cactus_hat = localized,
                patrol_helmet = localized,
                takeout_hat = localized, pan_hat = localized, clay_hat = localized,
                paint_hat = localized, pot_helm = localized, coffee_hat = localized,
                crate_hat = localized, egg_hat = localized, hotdog_hat = localized,
                soccer_hat = localized, burger_hat = localized, propeller_hat = localized,
                globe_hat = localized, desk_lamp_hat = localized, signal_hat = localized,
                king_hat = localized, monitor_helm = localized, gear_halo = localized,
                metro_helm = localized, headcrab_hat = localized,
                hula_doll = localized, field_radio = localized, power_cell = localized,
                chest_camera = localized, clock_medallion = localized, balloon_dog = localized,
                shoulder_crow = localized, case_pack = localized, saw_pack = localized, star_pack = localized,
                sensor_visor = localized, patrol_mask = localized, lock_charm = localized,
                keypad_badge = localized, medic_badge = localized, heart_badge = localized,
                gmod_badge = localized, soda_belt = localized, wrench_belt = localized,
                pliers_belt = localized, vial_belt = localized, shell_belt = localized,
                shoulder_pigeon = localized, shoulder_knight = localized, shoulder_gull = localized,
                shoulder_pal = localized, shoulder_orb = localized,
                shoulder_scanner = localized, sign_pack = localized, tire_pack = localized,
                keyboard_pack = localized, tank_pack = localized, luggage_pack = localized,
                stone_pack = localized, board_pack = localized, jet_pack = localized,
                wrist_button = localized, wrist_cuff = localized, left_skate = localized,
                right_skate = localized,
                plasma_trail = localized, laser_trail = localized, electric_trail = localized,
                smoke_trail = localized, love_trail = localized, mint_trail = localized,
                comic_trail = localized, comet_trail = localized, crystal_trail = localized,
                citadel_trail = localized,
                spark_trail = localized, snow_trail = localized, tool_trail = localized,
                ember_trail = localized, rain_trail = localized, bubble_trail = localized,
                lamp_trail = localized, slime_trail = localized, circuit_trail = localized,
                wake_trail = localized, ink_trail = localized, flare_trail = localized,
                dust_trail = localized, ripple_trail = localized, fog_trail = localized,
                drop_trail = localized, pulse_trail = localized, rift_trail = localized,
                mist_trail = localized, inferno_trail = localized
            }
        },
        -- #endregion

        -- #region [T12] Communication
        --- Channel names, message labels and controls in the client chat box.
        ChatBox = {
            Global = localized,
            Faction = localized,
            Team = localized,
            Private = localized,
            Dead = localized,
            Prefix = localized,
            FactionTag = localized,
            Speaker = localized,
            Placeholder = localized,
            Length = localized,
            TooLong = localized,
            SlowDown = localized,
            Emoji = localized,
            Picker = localized,
            Send = localized,
            CopyHint = localized,
            CopyHintShort = localized,
            Copied = localized,
            Latest = localized,
            LinkUnavailable = localized,
            Mention = localized,
            MentionCode = localized,
            ArgumentHint = localized,
            --- Extra labels for chat-only faction arguments. Other commands use Text.Admin.Args.
            ArgumentNames = {
                recipient = localized, cosmetic = localized,
                action = localized, factionID = localized, factionName = localized,
                tag = localized, shade = localized, green = localized,
                blue = localized, damageGroup = localized, toggle = localized
            },
            TimeFormat = localized,
            TimeSeparator = localized,

            --- Local preferences and units shown in the chat settings window.
            Settings = {
                Title = localized,
                Width = localized,
                Height = localized,
                PositionX = localized,
                PositionY = localized,
                Lines = localized,
                FontSize = localized,
                Weight = localized,
                Spacing = localized,
                DisplayTime = localized,
                Opacity = localized,
                Timestamps = localized,
                Animation = localized,
                Sound = localized,
                Suggestions = localized,
                Pixels = localized,
                Seconds = localized,
                Percent = localized,
                Reset = localized,
                Apply = localized
            },

            --- Command hints use the canonical names in Commands.Options, including for aliases.
            Commands = {
                buy = localized,
                sell = localized,
                sellall = localized,
                upgrade = localized,
                upgradeall = localized,
                drop = localized,
                dropmoney = localized,
                givecoins = localized,
                giftitem = localized,
                faction = localized,
                factionhalo = localized,
                playermodel = localized,
                thirdperson = localized
            }
        },

        --- Local controls and playback feedback for shared radios and television screens.
        Media = {
            Play = localized, Stop = localized, Off = localized, Loading = localized, Playing = localized, Ended = localized,
            Radio = localized,
            Live = localized,
            Favorites = localized,
            RadioHint = localized,
            RadioHosts = localized,
            --- Names and genres shown on the radio's one-click preset buttons.
            Stations = {
                --- Label for the Moscow rock broadcast.
                Nashe = { Name = localized, Genre = localized },
                --- Label for the Saint Petersburg jazz broadcast.
                Hermitage = { Name = localized, Genre = localized },
                --- Label for the Nightwave stream.
                Nightwave = { Name = localized, Genre = localized },
                --- Label for FluxFM's laid-back beats.
                ChillHop = { Name = localized, Genre = localized },
                --- Label for FluxFM's hip-hop selection.
                HipHop = { Name = localized, Genre = localized },
                --- Label for FluxFM's electronic club music.
                Techno = { Name = localized, Genre = localized }
            },
            TV = localized,
            YouTube = localized,
            BrowseHint = localized,
            ChooseVideo = localized,
            PlayOnTV = localized,
            Back = localized,
            Hosts = localized,
            Invalid = localized,
            Failed = localized,
            Blocked = localized,
            YouTubeError = localized,
            WatchLoading = localized,
            WatchInput = localized,
            WatchTitle = localized,
            WatchHint = localized,
            MissingReferrer = localized,
            DirectHint = localized,
            Expired = localized,
            Wait = localized,
            Volume = localized,
            Disabled = localized, Controls = localized
        },

        --- Use the same <#RRGGBB> tags as adverts. Event fields are inserted literally after color parsing.
        --- Both messages accept {name} and {steamid}. Only Leave receives {reason}.
        PlayerConnections = {
            Join = localized,
            Leave = localized,
            UnknownPlayer = localized,
            UnknownID = localized,
            UnknownReason = localized,
            BotID = localized
        },

        --- One random chat advert per interval. Leave the list empty to pause adverts.
        --- Each line starts in white with no automatic prefix. Use <#RRGGBB> to change color and <#FFFFFF> to restore white.
        Adverts = {
            localized,
            localized,
            localized
        },

        --- Shared chat tooltips and Escape menu captions for the shortcuts in BW.Config.Links.
        Links = {
            Website = localized,
            Discord = localized,
            Donate = localized
        },
        -- #endregion

        -- #region [T13] Menus and HUD
        --- Shared F4 window labels used by every registered section.
        Menu = {
            Heading = localized,
            Close = localized,
            Settings = localized
        },

        --- The F4 landing page combines the current server's status with the local player's profile.
        Dashboard = {
            Title = localized,
            Map = localized,
            Online = localized,
            Ping = localized,
            Population = localized,
            OnlineLabel = localized,
            Unaffiliated = localized,
            Others = localized,
            Share = localized,
            ActiveFactions = localized,
            AverageLevel = localized,
            Level = localized,
            Experience = localized,
            MaxLevel = localized,
            Profile = localized,
            Group = localized,
            Karma = localized,
            Joined = localized,
            Stats = localized,
            Time = localized,
            Duration = localized,
            Kills = localized,
            Deaths = localized
        },

        --- Actions and labels on the in-world Escape menu.
        EscapeMenu = {
            Heading = localized, -- Use the server name, custom text or both.
            Resume = localized,
            Shortcut = localized,
            Settings = localized,
            Exit = localized
        },

        --- Tab scoreboard headings, public profile details and local player actions.
        Scoreboard = {
            Title = localized,
            Name = localized,
            Faction = localized,
            Level = localized,
            Karma = localized,
            Kills = localized,
            Deaths = localized,
            Ping = localized,
            Bot = localized,
            FirstJoin = localized,
            DateFormat = localized,
            PlayTime = localized,
            TotalKills = localized,
            TotalDeaths = localized,
            FactionRole = localized,
            NoRank = localized,
            ServerGroup = localized,
            Mute = localized,
            Unmute = localized,
            Copied = localized,
            Players = localized
        },

        --- HUD readouts and voice range labels. Currency and digit grouping come from Economy.
        HUD = {
            Loading = "...",
            Balance = localized,
            BalanceGain = localized,
            BalanceLoss = localized,
            ExperienceGain = localized,
            CompactAmount = localized,
            AmmoReserve = localized,
            VoiceRange = localized,
            VoiceEmpty = localized,
            VoiceMore = localized,
            UnknownSpeaker = localized
        },

        --- Identify unowned objects and keep the last owner's status visible beside a shortened name.
        EntityInfo = {
            Owner = localized,
            World = localized,
            Offline = localized,
            Health = localized,
            AutoSale = localized,
            SaleTime = localized,
            ExpiresIn = localized,
            AccessLock = localized,
            TurretEnabled = localized,
            TurretDisabled = localized,

            --- Show power and price beside the status and stars. Use a level label only when icons are hidden.
            Electric = {
                Idle = localized,
                Generator = localized,
                Powered = localized,
                Battery = localized,
                Waiting = localized,
                Level = localized,
                Upgrade = localized,
                WithCharge = localized,
                Radius = localized,
                ChargeBonus = localized,
                Used = localized,
                Free = localized,
                --- Power units correspond to successive factors of one thousand, starting at watts.
                Units = { [0] = localized, localized, localized, localized, localized, localized, localized, localized, localized, localized, localized }
            }
        },

        --- Localized labels for the player, missing names and deaths without an attacker.
        KillFeed = {
            You = localized,
            Suicide = localized,
            Environment = localized,
            Unknown = localized
        },

        --- Death card headings, combat totals and manual respawn prompts. The game names NPCs and weapons.
        DeathScreen = {
            KilledBy = localized,
            Died = localized,
            Suicide = localized,
            Environment = localized,
            Unknown = localized,
            Dealt = localized,
            Received = localized,
            Waiting = localized,
            Ready = localized
        },

        --- Card headings by BW.NotifyType and the suffix for text that does not fit.
        Notify = {
            Info = localized,
            Error = localized,
            Success = localized,
            Warning = localized,
            Hint = localized,
            Ellipsis = "..."
        },
        -- #endregion

        -- #region [T14] Graphics and theme
        --- Local graphics controls apply immediately and never change another player's view.
        Graphics = {
            Title = localized,
            Local = localized,
            Custom = localized,
            Reset = localized,
            Decals = localized,
            Sounds = localized,
            SoundHint = localized,
            --- Preset cards use the same order as the four graphics profiles.
            Profiles = { localized, localized, localized, localized },
            --- Short summaries distinguish the most visible change in each preset.
            Summaries = { localized, localized, localized, localized },
            --- These presets can be selected independently of the world rendering profile.
            Interface = {
                Title = localized, Range = localized, Details = localized,
                Match = localized,
                Note = localized,
                --- Label detail levels correspond to the four graphics presets in order.
                Profiles = { localized, localized, localized, localized },
                --- Show the associated graphics profile on each interface preset card.
                Summaries = { localized, localized, localized, localized },
                Level = localized, Karma = localized
            },
            World = localized,
            Details = localized,
            --- These captions also describe the archived client preferences in the console.
            Fields = {
                Mode = localized, Distance = localized, Start = localized,
                Shadows = localized, Cosmetics = localized, Blur = localized,
                Halo = localized, Effects = localized,
                NameRange = localized, InfoRange = localized, EntityHalo = localized,
                Extras = localized,
                Density = localized, Outline = localized, Icons = localized,
                Motion = localized, Rate = localized
            },
            --- Each row follows the numeric choices used by the local graphics controls.
            Choices = {
                --- Original fog, fog without clipping, or fog masking a closer far plane.
                Mode = { localized, localized, localized },
                --- Shadow presets affect only physical props and never hide the models.
                Shadows = { localized, localized, localized, localized },
                --- Blur applies to F4 and the scoreboard.
                Blur = { localized, localized, localized },
                --- Limits only apply when the player has opted into the faction highlight.
                Halo = { localized, localized, localized },
                --- Lower levels skip optional post-processing and idle preview animation.
                Effects = { localized, localized, localized },
                --- Adjust the brightness of the targeted object's outline independently of ally outlines.
                EntityHalo = { localized, localized, localized },
                --- Control when extra player stats and equipment rows are read.
                Extras = { localized, localized, localized, localized },
                --- Maximum simultaneous player tags, reserving priority for the aimed player.
                Density = { localized, "16", "8", "4" },
                --- Reduce the amount of text overdraw for player labels.
                Outline = { localized, localized, localized, localized },
                --- Keep only the health icon when optional icons are suppressed.
                Icons = { localized, localized, localized },
                --- Shorten fades and numeric transitions independently of refresh timing.
                Motion = { localized, localized, localized, localized },
                --- Data sampling choices leave camera tracking at the render frame rate.
                Rate = { localized, localized, localized, localized }
            },
            --- Tooltips explain which local visual effects each control changes.
            Help = {
                Mode = localized,
                Distance = localized,
                Start = localized,
                Shadows = localized,
                Cosmetics = localized,
                Blur = localized,
                Halo = localized,
                Effects = localized,
                NameRange = localized,
                InfoRange = localized,
                EntityHalo = localized,
                Extras = localized,
                Density = localized,
                Outline = localized,
                Icons = localized,
                Motion = localized,
                Rate = localized
            },
            Units = localized,
            Off = localized,
            MapView = localized,
            Locked = localized,
            FogOnly = localized,
            Limited = localized,
            Drag = localized
        }
        -- #endregion
    }
}

-- #region [S14] Menu colors
-- Resolve shared roles after constructing the config so every panel uses the current theme on reload.
local colors, palette = BW.Config.Colors, BW.Config.Palette

-- Keep blue text legible by mixing only a small fraction of the accent into dark selections.
local function accentSurface(amount)
    local base, accent = colors.Background, colors.Accent
    return Color(math.Round(Lerp(amount, base.r, accent.r)), math.Round(Lerp(amount, base.g, accent.g)),
        math.Round(Lerp(amount, base.b, accent.b)))
end

--- Share the F4 theme with equipment panels, media controls and administrative tools.
colors.Menu = {
    Background = colors.Background,
    Header = Color(16, 22, 33),
    Toolbar = colors.Surface,
    Border = colors.Border,
    RowBorder = Color(43, 54, 72),
    Row = colors.Surface,
    Hover = colors.SurfaceHover,
    Selected = accentSurface(0.20),
    OwnFaction = accentSurface(0.10),
    OwnFactionHover = accentSurface(0.16),
    LeaderBadge = Color(70, 53, 30),
    OfficerBadge = Color(27, 51, 84),
    MemberBadge = accentSurface(0.13),
    Active = palette.LightSky,
    Field = colors.Background,
    Sidebar = colors.SurfaceHover,
    Control = Color(44, 56, 76),
    Muted = colors.TextMuted,
    Accent = colors.Accent,
    Red = colors.Error,
    Gold = colors.Warning,
    Grip = colors.TextDisabled,
    Danger = Color(90, 35, 40),
    DangerHover = Color(115, 44, 51)
}

--- Tint the blurred map behind Tab while keeping individual rows and actions distinct.
colors.Scoreboard = {
    Backdrop = ColorAlpha(colors.Background, 148),
    Row = ColorAlpha(colors.Background, 179),
    Hover = ColorAlpha(colors.SurfaceHover, 220),
    Selected = ColorAlpha(colors.Menu.Selected, 225),
    Details = ColorAlpha(colors.Surface, 210),
    Accent = colors.Accent
}

--- Keep the world visible through the pause menu and highlight the targeted action.
colors.EscapeMenu = {
    Backdrop = ColorAlpha(colors.Background, 48),
    Header = ColorAlpha(colors.Background, 236),
    Row = ColorAlpha(colors.Surface, 210),
    Hover = ColorAlpha(colors.Menu.Selected, 234)
}

--- Chat surfaces appear only while typing. The passive feed uses a text shadow instead.
colors.ChatBox = {
    Panel = ColorAlpha(colors.Background, 224),
    Input = ColorAlpha(colors.SurfaceHover, 244),
    Hover = ColorAlpha(colors.Border, 160),
    Mention = Color(255, 209, 111),
    Message = Color(245, 246, 248)
}

--- Keep model previews visible against the light Derma categories and preserve price status tints.
colors.Shop = {
    Card = palette.Gray400,
    Outline = palette.Gray600,
    Hover = ColorAlpha(palette.White, 55),
    LockedAlpha = 45, -- A light gray veil keeps locked previews recognizable.
    TintAlpha = 110, -- Tint the card only when the level and role requirements are met.
    PriceAlpha = 112 -- Blend the status color over a dark base to contrast with white prices.
}
-- #endregion

-- #region [NET] Network counters
--- Stable wire order for per-channel counters. Use the actual configured names on both realms.
BW.Config.AntiLag.Network.Channels = {
    BW.Config.Admin.Message, BW.Config.Skills.Message, BW.Config.Rewards.Message,
    BW.Config.Factions.ActionMessage, BW.Config.PropProtection.Message, BW.Config.Cosmetics.Shop.Message,
    BW.Config.ChatBox.Message, BW.Config.ChatBox.TypingMessage, BW.Config.Admin.Screenshot.Message,
    BW.Config.Equipment.BinMessage, BW.Config.Raids.ActionMessage
}
-- #endregion

-- Resolve labels before weapons, entities and modules cache them.
BW.TextKeys = BW.Config.Text
if SERVER then AddCSLuaFile("sh_localization.lua") end
include("sh_localization.lua")

-- Keep the role editor's default values stable on the server. Clients resolve the badge when drawing chat.
for id, role in pairs(BW.Config.Roles) do
    if role.Prefix == localized then
        role.Prefix = SERVER and BW.Config.Text.Admin.Prefixes[id] or BW.TextKeys.Admin.Prefixes[id]
    end
end
