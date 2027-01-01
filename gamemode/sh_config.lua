BW.Config = {
    --- Enables local file checks on the listen server and its host client.
    --- When disabled, the loader relies on GMod's Auto Refresh events.
    Debug = true,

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

    --- Writes successful player actions to the server console through BW.Log, independently of database history.
    ServerLogs = {
        ShopPurchases = true, -- Include the catalog ID and the exact price after payment.
        PropSpawns = false    -- Include the model and position of each Sandbox prop, including duplicates.
    },

    --- Player-facing text. Translate the values and preserve the named placeholders.
    --- Console diagnostics, audit reasons and internal identifiers stay in code.
    Text = {
        --- Labels and feedback shared by the admin pages, command registry and server checks.
        Admin = {
            Title = "Administration", Roles = "Roles", Settings = "Server", Commands = "Commands", Logs = "Logs",
            Saved = "Changes saved.", Denied = "Insufficient access or protected target.",
            Search = "Search", Refresh = "Refresh", Apply = "Apply", Reset = "Reset", Save = "Save role",
            Create = "New role", Assign = "Assign", Revoke = "Revoke", RoleID = "Role ID",
            Choose = "Select player", ChooseRole = "Select role", RolePlayer = "{name} · {role}",
            Blank = "Blank fields inherit from the parent.", RoleHelp = "Use +name or -name, * for all, - for none.",
            Grant = "Allow", Deny = "Deny", Default = "Inherit", Granted = "Allowed", Blocked = "Denied",
            On = "On", Off = "Off", Run = "Run command", Range = "{min} – {max}", Select = "Select",
            Confirm = "Confirm", Cancel = "Cancel", Prompt = "Run {command} {args}?",
            Duration = "1y  1w  1d  1h  1m  1s", Timed = "Duration (e.g. 1h 30m)",
            Permanent = "Blank or 0 = permanent", InvalidTime = "Use 1y, 1w, 1d, 1h, 1m or 1s. Combine units as 1h 30m.",
            Profile = "General", Members = "Members", Tree = "Role hierarchy", Inheritance = "Inheritance",
            Appearance = "Appearance", Income = "Payday multipliers", Loadout = "Weapons and drops",
            Sandbox = "Sandbox access", NoParent = "Root role", System = "General access",
            AccessHelp = "Choose whether to inherit, grant or block each permission.",
            NoMembers = "No online players have this role.", NewRoleHint = "Enter a unique lowercase role ID.",
            MembersHint = "Choose a player or paste their SteamID64. Leave the duration empty for a permanent role.",
            CurrentRole = "Members · {role}", RoleTitle = "Role · {id}", NewMember = "Assign role",
            Players = "Players", CommandList = "Commands", FilterLabel = "Event type", Sort = "Sort by", Period = "Period",
            ServerOptions = "Server settings", Audit = "Event log", Details = "Details",
            PermissionStatus = "Saved access · {status}", SearchPermissions = "Filter by permission or command",
            Times = "{seconds} seconds", RoleChange = "Role {before} → {after} · {duration}",
            ChangedRole = "Updated role {role}", ChangedSetting = "{option} · {before} → {after}",
            Pickup = "Physgun pickup", Locked = "Physgun freeze", Released = "Physgun unfreeze",
            FrozenProps = "Frozen props · {count}", RemovedProps = "Removed props · {count}",
            PropInfo = "#{index} · {class} · {model} · HP {hp}/{max} · Owner {owner}",
            PropOwner = "{name} [{id}]", BuildBlocked = "Building and tools are disabled for you.",
            BuildRestored = "You can build and use tools again.",
            Vanished = "You are hidden. Staff with permission can still see you.",
            Visible = "You are visible again.",
            ViewHint = "[chase | eyes]", Chase = "Third person", Eyes = "First person",
            HistoryRange = "Blank = full retained history", HistoryMenu = "History requires the F4 administration menu and log access.",
            Everyone = "Everyone (*)", AllSelected = "All eligible players", Staff = "Staff", Anonymous = "A player",
            OptionalPlayer = "[player, defaults to you]", DefaultSelf = "No selection · applies to you",
            OptionalDuration = "[duration]", NoExpiry = "Optional · blank or 0 for no timer",
            TimeLimit = " for {duration}", Jailed = "This action is unavailable while jailed.",
            CellOccupied = "Another player or cage is too close. Leave space around the target and try again.",
            --- Private game view notifications, audit outcomes and controls in the screenshot viewer.
            Screenshot = {
                Requested = "Requesting a game view from {player}…",
                Captured = "An administrator captured your game view, including the HUD.",
                Busy = "A screenshot transfer is already in progress for one of these players.",
                Cooldown = "Another snapshot of this player is available in {seconds}s.",
                Human = "Only connected human players can provide a game view.",
                Failed = "Game view unavailable or the image exceeded the transfer limit.",
                Timeout = "The screenshot request timed out.",
                Cancelled = "The screenshot request was cancelled.",
                Delivered = "Game view sent to the requesting administrator.",
                Title = "Game view · {player}", Details = "{steam}   ·   {time}   ·   {width} × {height}",
                Date = "%Y-%m-%d %H:%M:%S", Fit = "Fit", Zoom = "{percent}%",
                In = "Zoom in", Out = "Zoom out", Hint = "Scroll to zoom · Drag to pan"
            },
            ConsoleName = "Console",
            Action = "{actor} used {command} on {target}.", GlobalAction = "{actor} used {command}.",
            MoreTargets = "{names} +{count}", OfflineTarget = "An offline player",
            Minutes = "{minutes}m", ReasonSuffix = " · {reason}",
            --- Describe completed staff actions. Named fields are colored independently of their position.
            --- Only successful targets are included. Free-form reasons are omitted when names are hidden.
            Actions = {
                kick = "{actor} kicked {target}{reason}.",
                ban = "{actor} banned {target} · {duration}{reason}.",
                banid = "{actor} banned {target} · {duration}{reason}.",
                unban = "{actor} unbanned {target}.",
                warn = "{actor} warned {target}{reason}.",
                unwarn = "{actor} removed warning #{warning} from {target}.",
                warnings = "{actor} checked warnings for {target}.",
                mute = "{actor} muted {target} in chat{timeLimit}.",
                unmute = "{actor} restored chat for {target}.",
                buildban = "{actor} restricted building for {target}{timeLimit}.",
                unbuildban = "{actor} restored building for {target}.",
                gag = "{actor} muted {target} in voice chat{timeLimit}.",
                ungag = "{actor} restored voice chat for {target}.",
                silence = "{actor} silenced {target}{timeLimit}.",
                unsilence = "{actor} restored text and voice chat for {target}.",
                announce = "{actor} posted a server announcement.",
                ["goto"] = "{actor} teleported to {target}.",
                bring = "{actor} brought {target} to their location.",
                send = "{actor} teleported {target} to {other}.",
                ["return"] = "{actor} returned {target} to their previous location.",
                teleport = "{actor} teleported {target}.",
                freeze = "{actor} froze {target}{timeLimit}.", unfreeze = "{actor} unfroze {target}.",
                jail = "{actor} jailed {target}{timeLimit}.", unjail = "{actor} released {target}.",
                slay = "{actor} slew {target}.", respawn = "{actor} respawned {target}.",
                spectate = "{actor} started spectating {target}{timeLimit}.", unspectate = "{actor} stopped spectating.",
                god = "{actor} enabled invulnerability for {target}{timeLimit}.",
                ungod = "{actor} disabled invulnerability for {target}.",
                noclip = "{actor} toggled noclip{timeLimit}.",
                hp = "{actor} set health for {target} to {number}.",
                armor = "{actor} set armor for {target} to {number}.",
                heal = "{actor} healed {target}.", strip = "{actor} disarmed {target}.",
                give = "{actor} gave {weapon} to {target}.",
                setmoney = "{actor} set the balance of {target} to {money}.",
                addmoney = "{actor} gave {money} to {target}.",
                takemoney = "{actor} took {money} from {target}.",
                setcoins = "{actor} set {target}'s coin balance to {number}.",
                addcoins = "{actor} increased {target}'s coin balance by {number}.",
                takecoins = "{actor} reduced {target}'s coin balance by {number}.",
                setlevel = "{actor} set the level of {target} to {number}.",
                addexp = "{actor} gave {number} XP to {target}.",
                setkarma = "{actor} set karma for {target} to {number}.",
                cleanupprops = "{actor} removed props owned by {target}.",
                freezeprops = "{actor} froze props owned by {target}.",
                remove = "{actor} removed a prop.",
                setrole = "{actor} assigned the {role} role to {target}{timeLimit}.",
                removerole = "{actor} restored the default role for {target}.",
                temprole = "{actor} assigned the {role} role to {target} for {duration}.",
                who = "{actor} checked the role of {target}.",
                changemap = "{actor} changed the map to {map}.",
                restartmap = "{actor} restarted the map.",
                cleanup = "{actor} removed props left by disconnected players."
            },
            PlayerSearch = "Name, SteamID or role", Clear = "Clear", Offline = "Offline SteamID64",
            Selection = "{count} / {max} selected", Batch = "{command} · {done} of {total} completed · {skipped} skipped",
            Limit = "Select at most {max} players.", Destination = "Destination", Target = "Target",
            PlayerDetails = "{name} · {steam} · {steam64} · {role}", Alive = "Alive", Dead = "Dead",
            --- Command-specific columns display only data already visible to the client.
            Columns = { name = "Nickname", steam = "SteamID", role = "Role", health = "HP",
                armor = "Armor", life = "Status", level = "Level", ping = "Ping", weapon = "Weapon" },
            All = "All categories", Newest = "Newest first", Oldest = "Oldest first", Actor = "By player",
            Category = "By category", Hours = "{hours} h", Filter = "Name, SteamID64 or event",
            Page = "Page {page} / {pages}   ·   Records {total}", Prev = "Previous", Next = "Next", Copied = "Log entry copied.",
            Parties = "{actor} → {target}", LogRow = "{time} · {category} · {parties} · {detail}",
            Loading = "Loading…", Timeout = "No response. Refresh and try again.",
            Native = "Garry's Mod", Mode = "BaseWars", UnsafeGroup = "Native admin groups also grant Sandbox privileges.",
            Invalid = "Invalid input, expired selection or unavailable action.",
            InvalidRole = "Check the role ID, parent, immunity, overrides and permissions.",
            NoTarget = "Select one player by name, #ID or SteamID64.",
            Failed = "The action failed. Check the server log.",
            Usage = "Usage: {usage}",
            Notice = "{player} · {message}", Identity = "{player} · #{id} · {steam} · {role}",
            Report = "Report #{id} from {player} about {target} · {reason}",
            ReportDuplicate = "You already have an open report about this player.",
            ReportFull = "The report queue is full. Contact a staff member.",
            ReportTaken = "Another staff member is handling this report.",
            ReportMissing = "This report is no longer open.",
            ReportClaim = "Claim the report before taking action.",
            ReportBlocked = "Some players could not be returned. Check their positions, restrictions and your permissions.",
            ReportMove = "No eligible players could be moved. Check the destination and player state.",
            VoteBusy = "A vote is already running.", VoteEmpty = "No eligible voters are connected.",
            VoteInvalid = "Enter a question and at least two unique choices separated by | (up to 40 bytes each). Leave choices blank for Yes / No.",
            VoteLimit = "Too many vote options. Remove extra choices and try again.",
            --- HUD controls and public tallies for polls and binding staff votes.
            Votes = {
                Title = "Server vote", Time = "{seconds}s", Hint = "Open {key} to vote", Key = "C",
                Pick = "Choose one option", Voted = "Vote recorded", Watching = "Voting already in progress",
                Yes = "Yes", No = "No", Options = "Options · {count} / {max}", OptionHint = "Option 1 | Option 2 | …   (blank for Yes / No)",
                OptionalReason = "[reason]", Reason = "By player vote", DefaultBan = "Blank = {seconds}s",
                Started = "Vote started · {question}", Map = "Change the map to {map}?",
                Kick = "Kick {player}?", Ban = "Ban {player} · {duration}?",
                Mute = "Mute {player} in chat · {duration}?", Gag = "Mute {player} in voice · {duration}?",
                Count = "{choice} ({count})", Summary = "Vote · {question} · {cast}/{total} voted",
                Winner = "Winner · {choice}", Tie = "Tie · no winner", Empty = "No votes received",
                Passed = "Vote passed", Failed = "No absolute majority", Cancelled = "Vote cancelled",
                Unavailable = "Vote passed but the action is no longer available.",
                Required = "{count} yes votes required", Result = "{outcome} · {counts}"
            },
            --- Queue labels, private updates and audit entries for the current map's reports.
            Reports = {
                Title = "Reports", Queue = "Open reports · {count}", Empty = "No open reports.",
                Reporter = "Reported by", Target = "Reported player", Reason = "Reason", Offline = "Offline",
                Open = "Unassigned", Mine = "Assigned to you", Owner = "Assigned to {name}",
                Number = "#{id}   ·   {time}", Date = "%d.%m %H:%M", Claim = "Claim report", Release = "Release",
                Goto = "Go to", Bring = "Bring", Both = "Bring both", Return = "Return all ({count})",
                History = "History", Watch = "First person", Resolve = "Close report", Outcome = "Resolution",
                Hint = "Describe the outcome for the reporter", Actions = "Quick actions",
                Confirm = "Close report #{id} and send the resolution to the reporter?",
                ReturnHint = "Return the players you moved before closing the report.",
                Submitted = "Report #{id} submitted. Staff have been notified.",
                Accepted = "Report #{id} is now being handled.", Released = "Report #{id} is back in the queue.",
                Closed = "Report #{id} closed · {reason}", Moved = "Report #{id} · Moved {count} of {total}",
                Event = "Report #{id} · {action}", Created = "Report #{id} · {reason}",
                Row = "#{id} · {player} → {target} · {status} · {reason}",
                Identity = "{name} · {key}", Search = "ID, player or reason", Back = "Back to reports",
                Position = "{role} · {status}", Online = "Online", Stop = "Stop watching"
            },
            Banned = "Banned until {untilDate} · {reason}", Forever = "permanent",
            Warning = "Warning · {reason}", WarningRow = "#{id} · {reason}", Empty = "No matching records.",
            Muted = "Your chat is muted.", Playtime = "Playtime · {minutes} min",
            CommandHint = "{args}   {description}", List = "Available commands · {commands}",
            LogPermission = "View log · {category}", World = "World",
            --- Friendly titles for the allowlisted ConVars and live BaseWars settings.
            Options = {
                sv_gravity = "Gravity", sv_friction = "Ground friction", sv_maxvelocity = "Maximum velocity",
                sv_alltalk = "Global voice chat", sbox_maxprops = "Props per player", sbox_maxragdolls = "Ragdoll limit",
                sbox_maxvehicles = "Vehicle limit", sbox_maxnpcs = "NPC limit", sbox_maxsents = "Entity limit",
                sbox_noclip = "Allow noclip", sbox_godmode = "Global invulnerability", sbox_playershurtplayers = "PvP",
                voice = "Proximity voice", radius = "Voice radius", spatial = "Directional voice",
                protection = "Spawn protection", duration = "Protection time (s)", weapon = "End protection on weapon pickup",
                purchase = "End protection on purchase", faction = "End protection on joining a faction",
                refunds = "Automatic shop refunds",
                money = "Drop money on death", weapons = "Drop weapons on death", percent = "Default drop (%)",
                balance = "Minimum balance for drops", maxdrop = "Maximum drop amount", karma = "Payday karma",
                minimum = "Minimum payday", maximum = "Maximum payday", bunnyhop = "Automatic jumping",
                fall = "Fall damage", damage = "Fall damage at reference speed", jump = "Jump power",
                walk = "Walk speed", run = "Run speed", slow = "Slow walk speed", ladder = "Ladder speed"
            },
            --- Categories also form the list of separately assignable log permissions.
            Categories = {
                admin = "Administration", connections = "Connections", kills = "Kills", damage = "Damage",
                chat = "Public chat", money = "Balances", purchases = "Purchases", props = "Props", reports = "Reports"
            },
            --- The server stores one readable detail per event, grouping rapid hits by attacker and victim.
            Events = {
                Join = "Connected", Leave = "Disconnected", Buy = "{item} · {price}", Balance = "{before} → {after}",
                Damage = "{weapon} · {damage} damage · {hits} hit(s)", Prop = "{model} · {position}"
            },
            --- Argument labels are shared by command usage hints and generated F4 forms.
            Args = {
                target = "player", any = "player", self = "player or ^", other = "destination",
                account = "player or SteamID64", steam = "SteamID64", duration = "duration",
                number = "amount", reason = "reason", text = "message", role = "role",
                weapon = "weapon class", map = "map", warning = "warning ID",
                view = "Camera", ticket = "report ID",
                poll = "Question | Option 1 | Option 2",
                product = "catalog ID", arguments = "Arguments (use quotes around names with spaces)"
            },
            --- Short descriptions accompany each registered command in F4 and chat completion.
            Help = {
                buy = "Buy a catalog item", sell = "Sell the equipment you are aiming at",
                faction = "Manage your faction", dropmoney = "Drop cash",
                givecoins = "Send coins to another player", giftitem = "Give your cosmetic or buy one as a gift",
                kick = "Disconnect a player", ban = "Ban a player", banid = "Ban by SteamID64", unban = "Revoke a ban",
                warn = "Issue a warning", unwarn = "Remove a warning", warnings = "Show recent warnings",
                mute = "Mute text", unmute = "Restore text", gag = "Mute voice", ungag = "Restore voice",
                silence = "Mute voice and text", unsilence = "Restore voice and text",
                adminchat = "Send a staff message", announce = "Broadcast a message",
                ["goto"] = "Go to a player", bring = "Bring a player", send = "Send to another player",
                ["return"] = "Return to the previous position", teleport = "Teleport to your aim point",
                freeze = "Freeze in place", unfreeze = "Release a frozen player", jail = "Lock a player in a cage",
                unjail = "Release from confinement", slay = "Kill a player", respawn = "Respawn a player",
                spectate = "Follow a player in third or first person", unspectate = "Stop spectating",
                propinfo = "Inspect the object under your crosshair",
                performance = "View server performance and spawn history",
                history = "Open a player's history in the event log",
                reports = "Open the report queue", claim = "Claim an open report", resolve = "Close a report with a resolution",
                vote = "Start a poll", votemap = "Vote to change the map", votekick = "Vote to kick a player",
                voteban = "Vote to ban a player", votemute = "Vote to mute text chat", votegag = "Vote to mute voice chat",
                vanish = "Toggle invisibility or set its duration",
                buildban = "Disable building and tools", unbuildban = "Restore building and tools",
                screenshot = "Request a snapshot of a player's game view and HUD",
                god = "Enable invulnerability", ungod = "Disable invulnerability", noclip = "Toggle free movement",
                hp = "Set health", armor = "Set armor", heal = "Restore health", strip = "Remove weapons",
                give = "Give an allowed weapon", setmoney = "Set balance", addmoney = "Credit money",
                takemoney = "Debit money", setlevel = "Set level", addexp = "Give experience", setkarma = "Set karma",
                setcoins = "Set coin balance", addcoins = "Add coins", takecoins = "Take coins",
                cleanupprops = "Remove player props", freezeprops = "Freeze player props", remove = "Remove aimed prop",
                setrole = "Assign role", removerole = "Restore user role", temprole = "Assign temporary role",
                who = "Inspect player role and ID", changemap = "Change to an installed map",
                restartmap = "Restart current map", cleanup = "Clean up disconnected players' props",
                stopsound = "Stop local sounds", help = "List permitted commands", report = "Report a player",
                staff = "List online staff", pm = "Send a private message", playtime = "Show your playtime", id = "Show your ID"
            },
            --- These keys also define the role form's wire order after alphabetical sorting.
            Fields = {
                parent = "Parent role", immunity = "Immunity (0–999)", prefix = "Chat prefix",
                color = "Prefix color", icon = "Silk icon (icon16/name.png)",
                Money = "Payday · money multiplier", Exp = "Payday · XP multiplier", Karma = "Payday · karma multiplier",
                dropMoney = "Drop money", dropWeapons = "Drop weapons", percent = "Money dropped (%)",
                weapons = "Extra weapons (space separated, - for none)",
                Tabs = "Spawn tabs (+shop -props)", Tools = "Tools (+light -remover)", permissions = "Permissions"
            },
            --- Permission titles explain sensitive privileges outside the command list.
            Permissions = {
                ["roles.edit"] = "Create and edit roles", ["roles.assign"] = "Assign roles",
                ["immunity.bypass"] = "Bypass role immunity (except server owners)",
                ["vanish.see"] = "See hidden staff as translucent players",
                ["server.edit"] = "Change server settings", ["physgun.move"] = "Move players",
                ["physgun.freeze"] = "Freeze players with the Physics Gun", ["props.manage"] = "Manage prop permissions",
                ["props.cleanup"] = "Manage player props", ["promo.manage"] = "Manage promo codes",
                ["reports.read"] = "Receive and view reports", ["actions.read"] = "Receive staff action announcements"
            }
        },
        --- HUD readouts and voice range labels. Currency and digit grouping come from Economy.
        HUD = {
            Loading = "...",
            Balance = "{currency}{amount}",
            CompactAmount = "{first}.{fraction}e+{exponent}",
            AmmoReserve = "/ {count}",
            VoiceRange = "They can hear you",
            VoiceEmpty = "No one can hear you",
            VoiceMore = "+{count}",
            UnknownSpeaker = "Player #{index}"
        },

        --- Identify unowned objects and keep the last owner's status visible beside a shortened name.
        EntityInfo = {
            Owner = "Owner: {name}",
            World = "World",
            Offline = "{name} (Offline)",
            Health = "{health}/{maxHealth}",

            --- Show rated power under HP and include charge only for devices with storage.
            Electric = {
                Idle = "Idle",
                Generator = "Output",
                Powered = "Online",
                Battery = "Battery",
                Waiting = "No power",
                Status = "{state} · {watts} W",
                WithCharge = "{state} · {watts} W · {percent}%"
            }
        },

        --- Titles and two-line model tooltips for the BaseWars creation tabs in the Q menu.
        SpawnMenu = {
            Props = "Props",
            Shop = "Shop",
            PropHealth = "{model}\nHP: {health}",
            PropIndestructible = "{model}\nHP: ∞"
        },

        --- Card captions and private purchase feedback for the Q menu shop.
        Shop = {
            Price = "{currency}{amount}",
            Compact = "{amount}{suffix}",
            Fraction = "{whole}.{fraction}",
            Exponent = "{amount}e{exponent}",
            --- Short scales starting with thousands. Larger amounts use scientific notation.
            Suffixes = { "K", "M", "B", "T" },
            Level = "LVL {level}",
            Role = "{role}+",
            Requirements = "{level} · {role}",
            NeedLevel = "{item} requires level {level} or higher.",
            NeedRole = "{item} requires the {role} role or higher.",
            NeedBoth = "{item} requires level {level}+ and the {role} role or higher.",
            LimitReached = "{item} limit reached ({limit}). Remove one before buying another.",
            Tooltip = "{item}\n{price}\nLevel: {level}{role}{limit}",
            TooltipPrice = "Price: {currency}{amount}",
            TooltipRole = "\nRole: {role}",
            TooltipLimit = "\nMax: {limit}",
            Unavailable = "You cannot buy this item right now.",
            NoSpace = "Aim at an open spot in front of you.",
            Purchased = "Bought {item} for {currency}{amount}.",
            SellTarget = "Aim at nearby equipment you own from the shop. Props cannot be sold.",
            SellTooLow = "The resale value is less than {currency}1. You kept the item.",
            SellFailed = "The sale could not be completed. You kept the item.",
            Sold = "Sold {item} for {currency}{amount}.",
            Refunded = "You received a shop refund of {currency}{amount}.",

            --- Full minimum role names for tooltips and purchase errors.
            Roles = {
                user = "User", vip = "VIP", moderator = "Moderator", admin = "Admin", superadmin = "Superadmin",
                elite = "Elite"
            },

            --- Shorten only the role names that would crowd a model preview.
            CardRoles = { moderator = "Mod", superadmin = "S.Admin" },

            --- Section headings keyed by the category IDs in Shop.Categories.
            Categories = {
                storage = "Storage",
                electronics = "Electronics"
            },

            --- Short product names for cards and purchase confirmations.
            Items = {
                tester = "Tester",
                box = "Box", case = "Case", crate = "Crate", trunk = "Trunk", cabinet = "Cabinet",
                keyboard = "Keyboard", radio = "Radio", monitor = "Monitor", receiver = "Receiver", register = "Register",
                tv = "TV"
            }
        },

        --- Private server diagnostics and feedback when the server tightens building limits.
        AntiLag = {
            Title = "Performance",
            Heading = "Server performance",
            Unavailable = "Performance monitoring is disabled.",
            WarmingUp = "Collecting the first server sample. Try again in a few seconds.",
            Overload = "Critical server load at {tps} TPS. Open the performance tab for details.",
            Limited = "Slow down. The current limit for {action} is {limit} per second.",
            --- These labels identify the shared player budget that rejected a building action.
            Actions = {
                Props = "props", Entities = "other spawns", Constraints = "constraints", Tools = "building tools"
            },
            Summary = "{level} | {tps} / {target} TPS | {players} players | {entities} entities | {active} active props | Lua {memory} MiB",
            Activity = "Peak tick gap {gap} ms | {spawn} spawns/s | {blocked} blocked/s | Peak ping {ping} ms | Peak loss {loss}%",
            Snapshot = "Snapshot at {time}",
            Clock = "%H:%M:%S",
            Ticks = "Server ticks per second",
            Physics = "Active physics props",
            NoSample = "—",
            Spawns = "Sandbox spawns per second",
            Blocked = "Blocked actions/s",
            Target = "{tps} / {target} TPS",
            Objects = "{players} players   ·   {entities} entities   ·   {active} active props",
            Runtime = "Lua {memory} MiB   ·   Peak tick gap {gap} ms",
            Network = "Highest ping {ping} ms   ·   Highest loss {loss}%",
            Sample = "{age}s ago   ·   {level}   ·   {tps} TPS   ·   {active} active   ·   {spawn} spawns/s   ·   {blocked} blocked/s",
            Minutes = "−{minutes}m",
            Now = "Snapshot",
            --- These views share the same private snapshot and keep their selection across updates.
            Views = { "Graphs", "Players", "Incidents", "Network" },
            --- Describe the time window or ordering of each Performance view.
            Ranges = { "Last 5 minutes", "Top 10 by active props", "Server + network", "" },
            Previous = "Previous page",
            Next = "Next page",
            Page = "{page} / {pages}",
            --- Player activity is ranked by awake props first, then recent building activity.
            Players = {
                --- The two action columns cover the last minute, independently of prop ownership.
                Columns = { "#", "Player", "Active", "Total props", "Spawns · 60s", "Blocked · 60s" },
                Unknown = "Player #{id}",
                Empty = "No players have props or recent building activity.",
                Note = "Ranked by awake, movable props. Individual CPU usage is unavailable."
            },
            --- Network graphs and per-player counters cover only BaseWars application payloads.
            Traffic = {
                --- An event keeps its highest severity until the triggering activity subsides.
                Types = { "Net Flood", "Invalid Requests", "Command Spam", "Rate Limit Abuse" },
                --- Flood uses a sustained per-second rate. All other thresholds use five-second totals.
                Units = { "/s", "/5s", "/5s", "/5s" },
                Alert = "{level} · {player} · {kind} · {value}{unit}",
                Peak = "{value}{unit}",
                Charts = "View graphs",
                Ranking = "View top 10",
                Back = "Back to top 10",
                Requests = "Incoming requests/s",
                Bytes = "Incoming payload (KB/s)",
                Rejected = "Rejected requests/s",
                Sample = "{age}s ago   ·   {requests} requests/s   ·   {kb} KB/s   ·   {rejected} rejected/s   ·   {tps} TPS",
                --- The list shows five-second averages and one-minute peaks for the busiest players.
                Columns = { "Player", "Req/s", "Peak/s", "KB/s", "Rejected", "Status" },
                Empty = "No requests or commands in the last minute.",
                Note = "Click a player for details. Rates average 5s. Peaks and rejections cover 60s.",
                --- Service traffic and command attempts are identified separately in each player's detail view.
                Detail = {
                    --- Per-player channel totals include all messages in the last completed minute.
                    Columns = { "{player}   ·   Channel", "Total · 60s", "Rejected · 60s" },
                    Refresh = "Performance refresh (service)",
                    Commands = "Command attempts (all sources)",
                    Note = "Commands may overlap channels. Flood alerts exclude valid refreshes and screenshots."
                }
            },
            --- Incident rows combine continuous server load and per-player network alerts.
            Incidents = {
                --- Show local start time, elapsed time and the worst readings within each event.
                Columns = { "Started", "Duration", "Severity", "Incident", "Worst", "Status" },
                Server = "Server load",
                Physics = "{peak} active props",
                Minimum = "{low} TPS",
                Timestamp = "%d.%m %H:%M:%S",
                Duration = "{minutes}m {seconds}s",
                Open = "Ongoing", Closed = "Recovered",
                Empty = "No server or network incidents recorded on this map.",
                Note = "Local time. Up to 20 server and 20 network events. Worst shows min TPS or peak activity."
            },
            --- These names also label the colored bands in the server tick graph.
            Levels = { "Normal", "Warning", "High", "Critical" }
        },

        --- Labels, permission hints and confirmation prompts in the Utilities prop protection panel.
        PropProtection = {
            Category = "Prop Protection",
            Option = "Permissions",
            Name = "Player",
            Global = "[GLOBAL]",
            World = "[WORLD]",
            Disconnected = "[DISCONNECTED]",
            GlobalHint = "Everyone can use the checked actions on other players' objects.",
            WorldHint = "Everyone can use the checked actions on world objects.",
            DisconnectedHint = "Access to objects while their owners are disconnected.",
            Friend = "Friend",
            Physgun = "Physics Gun",
            Hands = "Pick up by hand (E)",
            Gravgun = "Gravity Gun",
            Toolgun = "Tool Gun",
            Intro = "Choose who can move your props, equipment and vehicles. Granting access adds a friend. Uncheck the star to revoke all personal access.",
            Groups = "GLOBAL covers other players' objects. WORLD covers world objects. DISCONNECTED covers objects awaiting cleanup.",
            Hint = "Right-click a player to copy their name or SteamID.",
            AdminHint = "Right-click a player to copy their details, freeze props or clean up.",
            CopyName = "Copy name",
            CopyID = "Copy SteamID",
            Admin = "Admin options",
            Freeze = "Freeze props",
            Remove = "Clean up props",
            Cleanup = "Clean up disconnected players' props",
            ConfirmPlayer = "Remove all physical props owned by {player}?",
            ConfirmCleanup = "Remove all physical props owned by disconnected players?",
            Confirm = "Remove props",
            Cancel = "Cancel",
            Frozen = "Froze {count} props.",
            Removed = "Removed {count} props.",
            Failed = "Could not apply the change. Please try again."
        },

        --- Localized labels for the player, missing names and deaths without an attacker.
        KillFeed = {
            You = "#basewars.killfeed.you",
            Suicide = "#basewars.killfeed.suicide",
            Environment = "#basewars.killfeed.environment",
            Unknown = "#basewars.killfeed.unknown"
        },

        --- Death card headings, combat totals and manual respawn prompts. The game names NPCs and weapons.
        DeathScreen = {
            KilledBy = "Killed by",
            Died = "You died",
            Suicide = "Suicide",
            Environment = "Environment",
            Unknown = "Unknown",
            Dealt = "Damage dealt {damage}   ·   Hits {hits}",
            Received = "Damage taken {damage}   ·   Hits {hits}",
            Waiting = "Respawn available in {seconds}s",
            Ready = "Press attack or jump to respawn"
        },

        --- Card headings by BW.NotifyType and the suffix for text that does not fit.
        Notify = {
            Info = "Info",
            Error = "Error",
            Success = "Success",
            Warning = "Warning",
            Hint = "Hint",
            Ellipsis = "..."
        },

        --- Private feedback for rejected commands. Internal errors stay in the console.
        Commands = {
            Denied = "You cannot use this command.",
            Arguments = "Invalid arguments for {command}.",
            Cooldown = "Wait {seconds}s before using {command} again.",
            Failed = "Could not run {command}.",
            CannotDrop = "You cannot drop items right now.",
            NoSpace = "Make room in front of you to drop an item.",
            DropWeapon = "You cannot drop this weapon.",
            DropAmount = "Enter a whole amount from 1 to {currency}{max}.",
            InsufficientFunds = "You do not have enough money."
        },

        --- Feedback for Workshop lookups and the numbered model list in the local console.
        WorkshopModels = {
            unavailable = "This Workshop item is unavailable or blocked.",
            wrongtype = "This Workshop item is not a model pack.",
            banned = "This Workshop item has been banned.",
            unsupported = "This archive does not meet the player model requirements.",
            cooldown = "Wait before requesting another Workshop item.",
            oversized = "This Workshop item exceeds the download limit.",
            download = "Could not download the Workshop item.",
            archive = "The Workshop archive is unsupported or could not be mounted.",
            empty = "No compatible player models were found in this item.",
            invalid = "Use a Workshop item ID or link and a valid model number.",
            limited = "The Workshop download budget for this session has been reached.",
            listed = "Found {count} player models. See the console for their numbers.",
            entry = "{number}. {path}"
        },

        --- Shared F4 window labels used by every registered section.
        Menu = {
            Heading = "BaseWars",
            Close = "Close",
            Settings = "Settings"
        },

        --- Local graphics controls apply immediately and never change another player's view.
        Graphics = {
            Title = "Performance",
            Local = "Saved on this device",
            Custom = "Custom",
            Reset = "Restore defaults",
            Decals = "Clear decals",
            Sounds = "Reset sounds",
            SoundHint = "Stops all current sounds, including normal playback.",
            --- Preset cards use the same order as the four graphics profiles.
            Profiles = { "Quality", "Balanced", "Performance", "Potato" },
            --- Short summaries distinguish the most visible change in each preset.
            Summaries = { "Original map view", "Long view", "Shorter view", "Minimum detail" },
            --- These presets can be selected independently of the world rendering profile.
            Interface = {
                Title = "3D Interface", Range = "Visibility", Details = "Text & effects",
                Match = "Match graphics",
                Note = "Graphics presets set both pages. Changes here only affect 3D labels.",
                --- Label detail levels correspond to the four graphics presets in order.
                Profiles = { "Full", "Medium", "Low", "Minimal" },
                --- Show the associated graphics profile on each interface preset card.
                Summaries = { "Quality preset", "Balanced preset", "Performance preset", "Potato preset" },
                Level = "Lv {value}", Karma = "Karma {value}"
            },
            World = "World rendering",
            Details = "Details & interface",
            --- These captions also describe the archived client preferences in the console.
            Fields = {
                Mode = "World view", Distance = "View distance", Start = "Fog starts",
                Shadows = "Prop shadows", Cosmetics = "Cosmetic distance", Blur = "Menu blur",
                Halo = "Ally outlines", Effects = "Extra effects",
                NameRange = "Player nametags", InfoRange = "Entity Info", Extras = "Extra information",
                Density = "Visible nametags", Outline = "Text outline", Icons = "Icons",
                Motion = "Animations", Rate = "Data refresh"
            },
            --- Each row follows the numeric choices used by the local graphics controls.
            Choices = {
                --- Original fog, fog without clipping, or fog masking a closer far plane.
                Mode = { "Map", "Fog only", "Fog + limit" },
                --- Shadow presets affect only physical props and never hide the models.
                Shadows = { "Map", "Medium", "Near", "Off" },
                --- Blur applies to F4 and the scoreboard.
                Blur = { "Off", "Light", "Full" },
                --- Limits only apply when the player has opted into the faction highlight.
                Halo = { "Default", "Near", "Off" },
                --- Lower levels skip optional post-processing and idle preview animation.
                Effects = { "Minimal", "Reduced", "Full" },
                --- Control when extra player stats and equipment rows are read.
                Extras = { "Off", "Aim", "Near", "Always" },
                --- Maximum simultaneous player tags, reserving priority for the aimed player.
                Density = { "All", "16", "8", "4" },
                --- Reduce the amount of text overdraw for player labels.
                Outline = { "Off", "Shadow", "Light", "Full" },
                --- Keep only the health icon when optional icons are suppressed.
                Icons = { "Off", "Health", "All" },
                --- Shorten fades and numeric transitions independently of refresh timing.
                Motion = { "Off", "Minimal", "Reduced", "Full" },
                --- Data sampling choices leave camera tracking at the render frame rate.
                Rate = { "5 Hz", "10 Hz", "20 Hz", "30 Hz" }
            },
            --- Tooltips explain which local visual effects each control changes.
            Help = {
                Mode = "Fog only keeps the map's draw distance. Fog + limit also clips the distant world.",
                Distance = "Distance in Source units. The map can already have a shorter viewing distance.",
                Start = "Distance where fog starts to thicken. Full density is reached before the view limit.",
                Shadows = "Medium keeps prop shadows within {medium} units. Near keeps them within {near}.",
                Cosmetics = "Maximum distance for worn accessories. Does not affect the fitting room.",
                Blur = "Controls the background behind F4 and the scoreboard.",
                Halo = "Near limits enabled faction outlines to {near} units. Your faction preference is preserved.",
                Effects = "Reduced skips the death screen filter. Minimal also hides worn trails and pauses idle previews.",
                NameRange = "Maximum distance to players in Source units. Zero hides overhead labels.",
                InfoRange = "Maximum distance to the targeted surface in Source units. Zero hides Entity Info.",
                Extras = "Level, karma and equipment details. Near shows them within half the selected range or on aim.",
                Density = "Prioritize the aimed player. Smaller limits also reduce fading object labels.",
                Outline = "Nametag outline quality. Off also removes Entity Info text shadows.",
                Icons = "Health keeps only the heart icon. Level and karma get text labels when icons are hidden.",
                Motion = "Reduced shortens transitions. Minimal only fades labels. Off switches instantly.",
                Rate = "How often label data is sampled. Position and visibility still follow the camera."
            },
            Units = "{value} units",
            Off = "Off",
            MapView = "Using the map's fog and viewing distance.",
            Locked = "This map uses its original fog and viewing distance.",
            FogOnly = "Full fog at {finish} units. Original view distance.",
            Limited = "Full fog at {finish} units. View limit at {distance}.",
            Drag = "Drag a bar or use the mouse wheel to adjust it."
        },

        --- Labels and purchase feedback for the two F4 cosmetic pages.
        Cosmetics = {
            Category = "Cosmetics", Shop = "Shop", Inventory = "Inventory",
            Catalog = "Collection", Owned = "Owned", Equipped = "Equipped",
            Filter = "{name} · {count}", Price = "Price", LowFirst = "Lowest price first", HighFirst = "Highest price first",
            --- Filter both the catalog and inventory by the visual type and body slot.
            Categories = { all = "All", hats = "Hats", accessories = "Accessories", trails = "Trails", models = "Models" },
            --- Guide one Workshop purchase from a link to a specific player model and its permanent receipt.
            Workshop = {
                Card = "Custom model", Source = "Steam Workshop", Link = "Enter Workshop link",
                Prompt = "Paste a Workshop item link or ID. You can try on the model before paying {coins}.",
                Check = "Check models", Checking = "Checking Workshop…", Preview = "Loading model…",
                Hint = "Buy one player model from a Workshop item. Each model is purchased separately.",
                Label = "Workshop #{id}", Details = "Workshop #{id} · {path}",
                Number = "{index} / {count}", Previous = "Previous model", Next = "Next model",
                Confirm = "Buy this model for {coins}?\nWorkshop #{id}\n{path}\nOnly this model will be added to your inventory.",
                Title = "Buy player model", Buy = "Buy model", Cancel = "Cancel",
                Bought = "Model added to your inventory.", Retry = "Retry preview"
            },
            Balance = "{amount} coins", Single = "{amount} coin",
            Preview = "Fitting room", Current = "Your outfit", Rotate = "LMB rotate · RMB pan · Wheel zoom",
            TryOn = "Select an item to try it on", Reset = "Reset camera and show current outfit",
            Buy = "Buy for {coins}", Equip = "Equip", Unequip = "Unequip",
            Full = "Slot full · remove an item (3/3)", Adjust = "Adjust fit", Saved = "Fit saved.",
            --- Label transforms, trail settings and the RGB picker in the fitting room.
            Fit = {
                Position = "Position & size", Rotation = "Rotation", Distance = "{value} units", Angle = "{value}°",
                Percent = "{value}%", Width = "Width",
                TrailPosition = "Position", Trail = "Trail", LifetimeValue = "{value}% · {seconds}s",
                LengthHint = "How far the trail extends while you move.",
                LifetimeHint = "How long the trail takes to disappear after you stop.",
                Color = "Color", ResetColor = "Reset color", Back = "Back to fit",
                ResetParameter = "Reset {parameter} to default",
                Hex = "#{hex}", DefaultHex = "Default · #{hex}",
                Save = "Save fit", Reset = "Reset fit", Cancel = "Cancel", Less = "−", More = "+",
                --- Match the saved fields. The RGB picker handles field 8 separately.
                Axes = { "X", "Y", "Z", "Pitch", "Yaw", "Roll", "Size", [9] = "Length", [10] = "Lifetime" }
            },
            Missing = "Short by {coins}", Bought = "{item} added to inventory.",
            Empty = "Your inventory is empty", Browse = "Browse shop", NoItems = "No items available",
            Loading = "Loading inventory…", Pending = "Saving…", Retry = "Retry",
            Changed = "This item has changed. Reopen the shop.", Wait = "Please wait a moment.",
            Unavailable = "Cosmetics are unavailable. Try again shortly.",
            Failed = "Could not save your changes.", Timeout = "No response. Reload your inventory.",
            State = "You must be alive and out of jail to change your outfit or trade items.",
            NotOwned = "You do not own this item.", Duplicate = "You already own this item.",
            Funds = "You do not have enough coins.",
            ItemHint = "{item} · {id}", Recipient = "Choose one other online player by exact name or #UserID.",
            Amount = "Enter a positive whole number of coins.", RemoveFirst = "Unequip this item before gifting or selling it.",
            RecipientOwns = "That player already owns this item.",
            CoinsSent = "You sent {coins} to {player}.", CoinsReceived = "{player} sent you {coins}.",
            GiftSent = "You gave {item} to {player}.", GiftReceived = "{player} gave you {item}.",
            GiftBought = "You spent {coins} to send {item} to {player}.",
            --- Confirm the payout before selling an unequipped item back to the shop.
            Sale = {
                Hint = "RMB · Sell or gift", Offer = "Sell for {coins}", Title = "Sell item",
                Prompt = "Sell {item} back to the shop for {coins}?\nThe item will leave your inventory.",
                Confirm = "Sell", Cancel = "Cancel", Sold = "Sold {item} for {coins}."
            },
            --- Guide the sender from the F4 balance through amount entry and final confirmation.
            Transfer = {
                Title = "Send coins", Choose = "Send coins to…", Next = "Review transfer",
                Amount = "How many coins do you want to send to {player}?\nYou have {balance}.",
                Retry = "{error}\n\n{prompt}",
                Confirm = "Send {coins} to {player}?\nYour remaining balance will be {balance}.",
                Send = "Send coins", Cancel = "Cancel"
            },
            --- Identify the online recipient and confirm a permanent transfer from either F4 tab.
            Gift = {
                Hint = "RMB · Gift", Choose = "Gift {item} to…", Player = "{name} (#{id})",
                BuyHint = "RMB · Buy gift", Buy = "Buy as a gift · {coins}", Own = "Give my copy",
                BuyPrompt = "Buy {item} for {player}?\nYou will pay {coins}. Your own inventory will stay unchanged.",
                BuyTitle = "Buy as a gift", BuySend = "Buy and send",
                Empty = "No other players available", Gone = "This player is no longer available.",
                Title = "Gift item", Prompt = "Give {item} to {player}?\nThis permanently transfers ownership.",
                Send = "Send gift", Cancel = "Cancel"
            },

            --- Use the same keys as Cosmetics.Slots for the location shown on each card.
            Slots = {
                head = "Head", face = "Face", chest = "Chest", back = "Back", waist = "Waist", trail = "Trail",
                left_shoulder = "Left shoulder", right_shoulder = "Right shoulder", left_hand = "Left hand",
                right_hand = "Right hand", left_foot = "Left foot", right_foot = "Right foot"
            },

            --- Match each shop item ID to a name that can be translated without changing ownership.
            Items = {
                top_hat = "Top Hat", graduation_cap = "Graduate", chef_hat = "Master Chef",
                traffic_cone = "Road Crew", bucket_helm = "Tin Helmet", lamp_hat = "Lampshade",
                donut_hat = "Glazed Donut", melon_hat = "Melon Crown", cactus_hat = "Prickly",
                patrol_helmet = "Patrol Helmet",
                hula_doll = "Hula Dancer", field_radio = "Field Radio", power_cell = "Power Cell",
                chest_camera = "Press Pass", clock_medallion = "Timekeeper", balloon_dog = "Balloon Dog",
                shoulder_crow = "Lookout", case_pack = "Courier", saw_pack = "Sawblade", star_pack = "Gold Star",
                plasma_trail = "Plasma", laser_trail = "Hot Wire", electric_trail = "Voltage",
                smoke_trail = "Afterglow", love_trail = "Heartbeat", mint_trail = "Mint Rush",
                comic_trail = "LOL", comet_trail = "Comet", crystal_trail = "Ice Shards",
                citadel_trail = "Citadel"
            }
        },

        --- F4 skill navigation, rank details and private purchase feedback.
        Skills = {
            Title = "Skills", Level = "Level {level}", Available = "Available", Spent = "Spent",
            Points = "{points} SP", Invested = "{spent} / {total} SP",
            Rank = "Rank {rank} / {max}", Price = "{cost} SP", Mastered = "Mastered",
            Current = "Current rank", Next = "Next rank", First = "First rank",
            Requires = "Requires", Requirement = "{skill} · Rank {rank}", Unlocked = "Available from level 1",
            Learn = "Learn · {cost} SP", Upgrade = "Upgrade · {cost} SP", Locked = "Requirements not met",
            Missing = "Need {points} more SP", Reset = "Reset skills", Cancel = "Cancel",
            ResetTitle = "Reset all skills?", Refund = "Return {points} SP from all branches. This clears every learned rank.",
            Pay = "Pay {currency}{amount}", ResetCost = "Reset cost · {currency}{amount}",
            ResetAmount = "{currency}{amount}", NoCost = "Free",
            CompareResets = "{branch} · {cost}     /     All skills · {total}",
            Loading = "Loading skills…", Pending = "Saving…", Retry = "Retry",
            Learned = "{skill} reached rank {rank}.", Cleared = "All skill points returned.",
            Empty = "You have no skills to reset.", Funds = "You cannot afford this reset.",
            State = "You must be alive and out of jail to change skills.",
            Wait = "Please wait before trying again.", Timeout = "No response. Reload your skills to continue.",
            Changed = "Your skills changed. Review them and try again.",
            Unavailable = "Skills are unavailable. Try again shortly.",
            Failed = "Could not save your skills. No changes were made.",

            BranchReset = "Reset branch", BranchTitle = "Reset {branch}?", Free = "Confirm free reset",
            BranchRefund = "Return {points} SP from {branch}. Other branches stay unchanged.",
            BranchCleared = "Branch points returned.", LockedCombat = "Wait {seconds} s after combat.",
            FreeRevision = "Balance update · One free full reset available",
            Swapped = "Loadout updated.", Full = "Unequip a technique or mastery to make room.",
            Equip = "Equip", Unequip = "Unequip", EnableMastery = "Mastery on", DisableMastery = "Mastery off",
            Slots = "Techniques {used}/{max}   ·   Masteries {active}/{limit}",
            Ready = "Ready", Inactive = "Unequipped", Active = "Equipped", Mastery = "Mastery",
            Countdown = "{seconds} s", Remaining = "Active · {seconds} s", Stacks = "{count} stacks",
            Shield = "{amount} shield", InBranch = "Spend 14 SP in this branch",
            PassiveCost = "Spend 7 SP on branch passives", Suspended = "Suspended",
            OverBudget = "Skills paused. Regain the required levels or reset all skills for free.",
            KillRule = "Kill bonuses apply once per enemy every 60 s. Up to 25 HP per hit, including kills.",
            Technique = "Technique", Techniques = "Techniques", Mechanics = "Passives",
            Joined = "{first} {next}", Status = "{mode} · {state}", SlotLabel = "{skill} · {rank}",
            Passive = "Passive", SlotHint = "Select the bottom node in a branch to change its technique.",
            Cooldown = "Cooldown · {seconds} s", PassiveRank = "Rank {rank}",
            MasteryPath = "Mastery requires both paths", Capped = "{label} · Cap reached",
            LimitWarning = "This bonus may hit a cap when other effects apply.",
            Limits = "Skill caps · Run +30% · Jump +35% · HP 150 · PvP +40% / −35% · Structures +100%",
            --- The build summary shows only learned skills and groups effects with matching conditions.
            Summary = {
                Open = "Summary", Back = "Skill tree", Title = "Build summary",
                Empty = "No skills learned yet", Hint = "Spend skill points in the tree to see your bonuses and penalties.",
                Bonus = "Bonus", Penalty = "Penalty", Stacking = "When several rows apply, their percentages multiply.",
                Positive = "+{amount}", Negative = "−{amount}", Percent = "{value}%", Seconds = "{value} s",
                Source = "{skill} {value}", Scope = "{target} · {condition}",
                Base = "Base", WithSkills = "With skills", Change = "Change", Arrow = "→",
                MovementTitle = "{section} · units/s", DamageTitle = "{section} · per 100 damage, row only",

                --- Filter labels and section headings distinguish outgoing and incoming changes.
                Sections = {
                    All = "All", Movement = "Movement", Vitals = "Survival", Abilities = "Abilities",
                    Techniques = "Techniques", Mechanics = "Passive abilities",
                    DamageDealt = "Damage dealt", DamageTaken = "Damage taken"
                },

                --- Stat labels specify the units and timing of non-damage bonuses.
                Stats = {
                    RunSpeed = "Run speed", WalkSpeed = "Walk speed", SlowWalkSpeed = "Slow walk speed",
                    CrouchedWalkSpeed = "Crouched walk speed", LadderClimbSpeed = "Ladder speed", JumpPower = "Jump power",
                    SpawnHealth = "Starting and maximum HP on spawn", SpawnArmor = "Starting armor on spawn",
                    MaxArmor = "Armor capacity on spawn", RecoveryHaste = "Recovery delay after combat",
                    HealthRegen = "HP every 5 s out of combat", SecondWind = "HP per 5 s out of combat below 50% HP",
                    ArmorRegen = "Armor every 5 s out of combat", ArmorReserve = "Armor recovery cap",
                    KillHealth = "HP per player kill", MeleeKillHealth = "HP per melee player kill",
                    MeleeKillArmor = "Armor per melee player kill"
                },

                --- The other participant is the victim for dealt damage and the attacker for taken damage.
                Targets = {
                    Any = "Any source", Players = "Players", Self = "Self", Props = "Physics props",
                    Equipment = "Entities", Monsters = "NPCs and NextBots"
                },

                --- Each key corresponds to a shared damage predicate in the skill catalog.
                Conditions = {
                    Always = "All hits", Shock = "Electric shock", Blast = "Explosions",
                    Melee = "Melee", Fall = "Falls", Crush = "Crushing impacts", Fire = "Burns",
                    Toxic = "Poison or acid", Drown = "Drowning", Adjacent = "Within 150 units",
                    Close = "Within 300 units", Far = "900+ units away", Distant = "1,500+ units away",
                    Crouching = "While crouched", Concealed = "While crouched, 900+ units away",
                    Critical = "Your HP below 30%", Wounded = "Target below 25% HP", Large = "Target with 250+ max HP",
                    Weak = "Target below 30% HP", Equipment = "BaseWars equipment", Electric = "Electrical equipment",
                    Damaged = "BaseWars gear at ≤50% durability", ArmoredBullet = "Bullets while you have armor",
                    FarBullet = "Bullets at 900+ units", Plated = "Bullets against 35+ armor", Sunder = "Melee against armor",
                    Healthy = "Bullets against targets above 90% HP", BloodRush = "Melee while below 50% HP",
                    FastBullet = "Bullets while grounded at 180+ u/s", Steady = "Bullets while grounded below 20 u/s"
                }
            },

            --- Branch titles on the skill tree navigation strip.
            Branches = {
                bulwark = "Bulwark", assault = "Assault", scout = "Scout", raider = "Raider",
                ranger = "Ranger", survival = "Survival", brawler = "Brawler", engineer = "Engineer"
            },

            --- Stable node IDs keep translated names separate from saved grants.
            Names = {
                vitality = "Vitality", plating = "Plating", reinforced = "Reinforced", heavyweight = "Heavyweight",
                tolerance = "Pain Tolerance", steel_core = "Steel Core", last_reserve = "Last Stand", fortress = "Fortress",
                advance = "Advance", point_blank = "Point Blank", charge = "Momentum", last_mag = "Last Magazine",
                evasion = "Evasion", combat_rush = "Combat Rush", adrenaline = "Adrenaline", overdrive = "Overdrive",
                quick_step = "Quick Step", sprinter = "Sprinter", spring = "Spring", parkour = "Parkour",
                roll = "Roll", escape = "Escape", stride = "Momentum Runner", double_jump = "Double Jump",
                demolition = "Demolition", sabotage = "Sabotage", shrapnel = "Shrapnel", demolition_expert = "Demolition Expert",
                emp = "EMP", breach_signal = "Breach", blast_suit = "Blast Suit", weakness = "Structural Weakness",
                long_shot = "Long Shot", steady_aim = "Steady Aim", cover = "Cover", first_blood = "First Blood",
                head_refill = "Deadeye", piercer = "Piercer", relocation = "Relocation", mark = "Hunter's Mark",
                recovery = "Recovery", first_aid = "First Aid", second_chance = "Second Chance", field_repair = "Armor Repair",
                adaptation = "Adaptive Resistance", reserve = "Reserve", field_medicine = "Field Medicine", emergency = "Emergency Recovery",
                heavy_hand = "Heavy Hand", guard = "Guard", counter = "Counterattack", thick_skin = "Thick Skin",
                lunge = "Lunge", executioner = "Executioner", vampire = "Vampire", combo = "Combo",
                service = "Service Reach", insulated = "Insulated", economy = "Efficient Repairs", battery = "Emergency Battery",
                reinforce = "Reinforcement", failsafe = "Failsafe", grounding = "Grounding", repair = "Field Repair"
            },

            --- Passive descriptions display the cumulative value. Technique ranks add behavior in order.
            Descriptions = {
                vitality = "+{amount} max HP and starting HP on your next spawn.",
                plating = "+{amount} armor on your next spawn.",
                reinforced = "Take {amount}% less blast damage.",
                heavyweight = "Reduce knockback by {amount}%.",
                tolerance = "Spread {amount}% of incoming enemy damage over the next 5 s.",
                steel_core = "+{amount} armor capacity on your next spawn and +{extra} to the Armor Repair limit.",
                last_reserve = "Crossing below 25% HP grants {amount} temporary armor for 6 s. 90 s cooldown.",
                --- Each rank describes the additional behavior of fortress.
                fortress = {
                    "Crouch for 1 s to block 20 frontal damage for up to 4 s. Standing ends it. 20 s cooldown.",
                    "Crouch for 1 s to block 35 frontal damage for up to 4 s. Standing ends it. 20 s cooldown.",
                    "Share up to 20 shield points with allies directly behind you. Each ally can receive 20 total per 4 s."
                },
                advance = "Run {amount}% faster.",
                point_blank = "Deal {amount}% more damage to players within 300 units.",
                charge = "After sprinting for 2 s, your next hit within 300 units deals {amount}% more damage.",
                last_mag = "The final 20% of magazines holding at least 5 rounds deals {amount}% more bullet damage to players.",
                evasion = "Take {amount}% less bullet damage while moving at 180 u/s or faster on the ground.",
                combat_rush = "Destroy a 50+ HP enemy prop after dealing at least 25% of its HP to gain +{amount}% run speed for 3 s. 10 s cooldown.",
                adrenaline = "Restore {amount} HP when you kill an enemy player.",
                --- Each rank describes the additional behavior of overdrive.
                overdrive = {
                    "A player kill gives +15% run speed for 4 s. 15 s cooldown after it ends.",
                    "A player kill gives +15% run speed for 4 s and reloads 30% of your magazine from reserves. 15 s cooldown after it ends.",
                    "Each further kill adds 2 s, up to 10 s from activation."
                },
                quick_step = "Walk {amount}% faster.",
                sprinter = "Run {amount}% faster.",
                spring = "+{amount}% jump power.",
                parkour = "Step over obstacles {amount} units higher.",
                roll = "Tap crouch within 0.3 s before landing to reduce fall damage by {amount}%.",
                escape = "Enemy damage that puts you below 30% HP gives +{amount}% run speed for 3 s. 60 s cooldown.",
                stride = "Build up to +{amount}% run speed over 4 s of continuous sprinting.",
                --- Each rank describes the additional behavior of double jump.
                double_jump = {
                    "After jumping from the ground, jump again for 60% power before falling faster than 300 u/s. 8 s cooldown.",
                    "After jumping from the ground, jump again for 80% power before falling faster than 300 u/s. 5 s cooldown.",
                    "Also dash 220 units/s in your movement direction on the air jump."
                },
                demolition = "Deal {amount}% more damage to physics props.",
                sabotage = "Deal {amount}% more damage to BaseWars equipment.",
                shrapnel = "Deal {amount}% more blast damage to props.",
                demolition_expert = "Blasts split {amount}% of actual damage among up to 3 nearest visible enemy props within 160 units. Once per second.",
                emp = "Disable enemy equipment when it drops below 30% HP for {amount} s. 45 s per device.",
                breach_signal = "Destroy a 50+ HP enemy prop after dealing at least 25% of its HP to mark the breach for your faction for {amount} s.",
                blast_suit = "Take {amount}% less damage from your own explosions.",
                --- Each rank describes the additional behavior of weakness.
                weakness = {
                    "Hit a structure 3 times, less than 5 s apart. The next hit within 6 s deals +30%. 10 s per target and faction.",
                    "Hit a structure 3 times, less than 5 s apart. The next hit within 6 s deals +50%. 10 s per target and faction.",
                    "Faction members can consume the exposed weakness for +50% damage."
                },
                long_shot = "Deal {amount}% more bullet damage to players at 900 units or more.",
                steady_aim = "Deal {amount}% more bullet damage to players when grounded and moving below 20 u/s.",
                cover = "Take {amount}% less damage from players at 900 units or more.",
                first_blood = "After 10 s without combat or shooting, your first shot deals {amount}% more damage to players.",
                head_refill = "A damaging headshot loads 1 reserve round outside the final 20% of a 5+ round magazine. {amount} s cooldown.",
                piercer = "Deal {amount}% more bullet damage to players with at least 35 armor.",
                relocation = "An enemy kill at 900+ units gives +10% run speed for {amount} s.",
                --- Each rank describes the additional behavior of mark.
                mark = {
                    "Aim at a player for 1.5 s to mark them for 6 s. Losing sight leaves only the last position.",
                    "Aim for 0.75 s to mark a player for 6 s. Deal +8% damage to that target. Cover hides their movement.",
                    "Share the mark with faction members. They deal +4% to that target."
                },
                recovery = "Restore {amount} HP every 5 s after 15 s out of combat.",
                first_aid = "Start recovery {amount} s sooner after combat.",
                second_chance = "Survive a lethal enemy hit of up to {amount} immediate damage with 1 HP and clear deferred damage. 5 min cooldown.",
                field_repair = "Recover {amount} armor every 5 s out of combat. Base limit 25, raised by Reserve and Steel Core. Resets remove unused grants.",
                adaptation = "Repeated hits of the same type within 5 s build up to {amount}% resistance.",
                reserve = "Raise the Armor Repair recovery limit by {amount} armor.",
                field_medicine = "Share {amount}% of your HP recovery with the nearest ally within 300 units. Both must be out of combat. Each ally can receive 3 HP per 5 s.",
                --- Each rank describes the additional behavior of emergency.
                emergency = {
                    "Below 35% HP after an enemy hit, avoid further hits for 3 s to recover 15 HP. 60 s cooldown.",
                    "Below 35% HP after an enemy hit, avoid further hits for 3 s to recover 30 HP. 60 s cooldown.",
                    "Also restore 15 armor and cleanse one removable negative effect."
                },
                heavy_hand = "Deal {amount}% more melee damage to players.",
                guard = "Take {amount}% less club and slash damage.",
                counter = "After taking an enemy melee hit, your next melee hit within 3 s deals +{amount}% damage. 3 s cooldown.",
                thick_skin = "Take {amount}% less damage from players within 150 units.",
                lunge = "While grounded, attack an enemy within 220 units with ready fists, a crowbar or a stunstick to lunge at {amount} u/s. 12 s cooldown.",
                executioner = "Killing a player below 15% HP with a melee hit restores {amount} armor.",
                vampire = "Restore {amount} HP when you kill another player in melee.",
                --- Each rank describes the additional behavior of combo.
                combo = {
                    "Consecutive melee hits on one player give +5% per stack, up to 3. Expires after 2 s.",
                    "Consecutive melee hits on one player give +5% per stack, up to 5. Expires after 2 s.",
                    "The fifth damaging hit consumes all stacks, knocks the enemy back and restores 15 HP."
                },
                service = "Crouch and hold use to reinforce one owned prop by 4% until upgraded. Extend service range by {amount} units from 120.",
                insulated = "Take {amount}% less shock damage.",
                economy = "Save {amount}% on the $1 per HP field repair cost. Fractional savings carry over to future repairs.",
                battery = "Keep your equipment running for {amount} s after power loss. 90 s cooldown per device.",
                reinforce = "Crouch and hold use to add {amount}% temporary HP to up to 5 of your props. Replaces the Service Reach bonus.",
                failsafe = "Your electrical equipment shuts down below 15% HP. A later destruction blast deals {amount}% less damage.",
                grounding = "Take {amount}% less damage from equipment sparks and destruction blasts.",
                --- Each rank describes the additional behavior of repair.
                repair = {
                    "Crouch and hold use to repair your equipment for 3% HP/s at $1 per HP. Requires 10 s without damage. One repair per device per second.",
                    "Crouch and hold use to repair 5% HP/s at $1 per HP after 10 s without damage. One repair per device per second. Allies must grant Tool Gun access.",
                    "Repair up to 2 additional nearby devices at half speed."
                }
            }
        },

        --- F4 code redemption, referral progress and private server responses.
        Rewards = {
            Category = "Promo codes",
            Promo = "Promo codes",
            Referral = "Referrals",
            Admin = "Administration",
            Redeem = "Redeem",
            Apply = "Apply code",
            Refresh = "Refresh",
            Enter = "Enter a promo code",
            PromoHint = "Codes are case-insensitive. Each code has its own activation limits.",
            Format = "Use 3-24 letters A-Z, digits, hyphens or underscores.",
            Unavailable = "This feature is disabled.",
            Denied = "Your group cannot manage promo codes.",
            NotReady = "Your profile is still loading. Try again shortly.",
            Failure = "Could not save your changes. Please try again.",
            Wait = "Please wait before trying again.",
            Timeout = "No response from the server. Check your status before retrying.",
            Unknown = "This code is invalid or inactive.",
            Expired = "This promo code has expired.",
            Full = "This code has reached its activation limit.",
            Used = "You have reached your activation limit for this code.",
            NoSpace = "Stand in a clear area on foot to receive your items.",
            HasWeapon = "You already have this weapon.",
            NoItem = "This item is unavailable. Your code was not used.",
            KarmaFull = "Not enough room for the full karma reward. Your code was not used.",
            RoleDenied = "This role cannot be assigned to you. Your code was not used.",
            RoleConflict = "This reward conflicts with your current role or its duration. Your code was not used.",
            RoleGrant = "{role} ({duration})",
            Success = "Received {rewards}",
            Reward = "{label} +{value}",
            Item = "{label} · {value}",
            Separator = "   /   ",
            Money = "Money",
            Coins = "Coins",
            Exp = "XP",
            Karma = "Karma",
            Weapon = "Weapon ID",
            Entity = "Entity ID",
            Role = "Role",
            RoleDuration = "Role duration (0 = permanent)",
            NoRole = "No role",
            NotAvailable = "Unavailable",

            --- The inviter and invited player can have different payout amounts.
            Invite = {
                Own = "Your referral code",
                Copy = "Copy code",
                Copied = "Referral code copied.",
                Stats = "Invited {total}    ·    Completed {paid}",
                Hint = "Rewards after your friend plays for {minutes} min",
                Inviter = "You receive {rewards}",
                Guest = "Your friend receives {rewards}",
                Experience = "{amount} XP",
                Enter = "Enter a friend's code",
                Rule = "You can link one friend. Only time played after entering their code counts.",
                Self = "You cannot use your own referral code.",
                Already = "You have already linked a referral code.",
                Linked = "Code linked. Your playtime now counts toward the reward.",
                Progress = "Referral progress    ·    {played} / {required} min",
                Paid = "Referral completed. Both rewards have been paid.",
                Payout = "Referral reward received: {amount}."
            },

            --- Administration controls for issuing codes and changing their availability.
            Manage = {
                New = "New code",
                Code = "Code",
                Create = "Create",
                Save = "Save",
                Cancel = "Cancel",
                Edit = "Edit",
                Enable = "Enable",
                Disable = "Disable",
                Delete = "Delete",
                ConfirmDelete = "Delete {code}?",
                DeleteWarning = "This permanently deletes the code and all its activations. You can reuse the name.",
                KeepRewards = "Players keep rewards they already received.",
                Deleted = "Promo code and activation history deleted.",
                Changed = "This code has changed or no longer exists. Reopen the list.",
                Total = "Limit (0 = unlimited)",
                PerPlayer = "Uses per player",
                Hours = "Hours (0 = forever)",
                Unchanged = "Keep expiry",
                Rewards = "Rewards",
                Usage = "{used} / {limit} uses   ·   {perPlayer} per player",
                Unlimited = "Unlimited",
                Active = "Active",
                Disabled = "Disabled",
                Expired = "Expired",
                Full = "Limit reached",
                Until = "Expires {date}",
                Date = "%d.%m.%Y %H:%M",
                Empty = "No promo codes yet.",
                Previous = "Previous",
                Next = "Next",
                Page = "Page {page}",
                Duplicate = "This code already exists.",
                Invalid = "Check the code, limits and reward values.",
                InvalidRole = "Choose a role you can assign in Administration.",
                MissingRole = "Select a role before setting its duration.",
                Missing = "Choose at least one reward.",
                Saved = "Promo code saved.",
                Fixed = "Rewards are fixed after creation. Create a new code to change them."
            }
        },

        --- The F4 landing page combines the current server's status with the local player's profile.
        Dashboard = {
            Title = "Dashboard",
            Map = "Map  ·  {map}",
            Online = "{count} / {max} online",
            Ping = "{ping} ms",
            Population = "Players by faction",
            OnlineLabel = "online",
            Unaffiliated = "No faction",
            Others = "Other factions",
            Share = "{percent}%",
            ActiveFactions = "Active factions",
            AverageLevel = "Average level",
            Level = "Level {level}",
            Experience = "{xp} / {required} XP",
            MaxLevel = "Maximum level",
            Profile = "Your profile",
            Group = "Server group",
            Karma = "Karma",
            Joined = "First joined",
            Stats = "Lifetime stats",
            Time = "Time played",
            Duration = "{hours}h {minutes}m",
            Kills = "Player kills",
            Deaths = "Deaths"
        },

        --- Actions and labels on the in-world Escape menu.
        EscapeMenu = {
            Heading = "{server}", -- Use the server name, custom text or both.
            Resume = "Resume",
            Shortcut = "ESC",
            Settings = "Settings",
            Exit = "Exit"
        },

        --- Shared chat tooltips and Escape menu captions for the shortcuts in BW.Config.Links.
        Links = {
            Website = "Website",
            Discord = "Discord",
            Donate = "Donate"
        },

        --- One random chat advert per interval. Leave the list empty to pause adverts.
        --- Each line starts in white with no automatic prefix. Use <#RRGGBB> to change color and <#FFFFFF> to restore white.
        Adverts = {
            "<#68D2FF>[BaseWars]: <#EBC066>Press <#68D2FF>F4<#EBC066> to browse factions or create your own.",
            "<#68D2FF>[BaseWars]: <#EBC066>Type <#68D2FF>/thirdperson<#EBC066> to switch your camera view.",
            "<#68D2FF>[BaseWars]: <#EBC066>Use <#68D2FF>/faction help<#EBC066> to list faction commands in your console."
        },

        --- Use the same <#RRGGBB> tags as adverts. Event fields are inserted literally after color parsing.
        --- Both messages accept {name} and {steamid}. Only Leave receives {reason}.
        PlayerConnections = {
            Join = "<#68D2FF>[BaseWars]: <#EBC066>{name} <#FFFFFF>({steamid}) <#EBC066>connected to the server.",
            Leave = "<#68D2FF>[BaseWars]: <#EBC066>{name} <#FFFFFF>({steamid}) <#EBC066>left the server. <#68D2FF>Reason: <#FFFFFF>{reason}",
            UnknownPlayer = "Unknown player",
            UnknownID = "Unknown SteamID",
            UnknownReason = "No reason given",
            BotID = "BOT"
        },

        --- Channel names, message labels and controls in the client chat box.
        ChatBox = {
            Global = "Global",
            Faction = "Faction",
            Team = "Team",
            Private = "[{channel}] ",
            Dead = "[DEAD] ",
            Prefix = "{prefix} ",
            FactionTag = "[{tag}] ",
            Speaker = "{name}: ",
            Placeholder = "Type a message...",
            Length = "{count} / {limit}",
            TooLong = "Limit exceeded ({count} / {limit})",
            SlowDown = "Wait a moment before sending again.",
            Emoji = ":{name}:",
            Picker = "Emoji",
            Send = "Send",
            CopyHint = "Right-click a message to copy",
            CopyHintShort = "Right-click to copy",
            Copied = "Message copied",
            Latest = "Jump to latest",
            LinkUnavailable = "{label} (link not configured)",
            Mention = "Mention",
            MentionCode = "@{name} ",
            ArgumentHint = "{command}   ·   {argument}",
            --- Extra labels for chat-only faction arguments. Other commands use Text.Admin.Args.
            ArgumentNames = {
                recipient = "online player or #UserID", cosmetic = "cosmetic ID",
                action = "action", factionID = "faction ID", factionName = "faction name",
                tag = "tag", shade = "color, #RRGGBB or R G B", green = "green (0–255)",
                blue = "blue (0–255)", damageGroup = "damage target", toggle = "on / off"
            },
            TimeFormat = "%H:%M",
            TimeSeparator = " • ",

            --- Local preferences and units shown in the chat settings window.
            Settings = {
                Title = "Chat settings",
                Width = "Chat width",
                Height = "Chat height",
                PositionX = "Horizontal chat position from left (0) to right (1), or -1 for automatic placement",
                PositionY = "Vertical chat position from top (0) to bottom (1), or -1 for automatic placement",
                Lines = "Visible lines",
                FontSize = "Font size",
                Weight = "Font weight",
                Spacing = "Line spacing",
                DisplayTime = "Display time",
                Opacity = "Chat opacity",
                Timestamps = "Timestamps",
                Animation = "Animations",
                Sound = "Mention sound",
                Suggestions = "Suggestions",
                Pixels = "{value} px",
                Seconds = "{value} s",
                Percent = "{value}%",
                Reset = "Reset",
                Apply = "Apply"
            },

            --- Command hints use the canonical names in Commands.Options, including for aliases.
            Commands = {
                buy = "<catalog ID>   Buy an item",
                sell = "Sell the equipment you are aiming at",
                drop = "Drop your active weapon",
                dropmoney = "<amount>   Drop cash",
                givecoins = "<player> <amount>   Send coins permanently",
                giftitem = "<player> <cosmetic ID> [buy]   Give your item or add buy to purchase a new copy",
                faction = "<action>   Manage your faction",
                factionhalo = "Toggle ally outlines",
                playermodel = "<Workshop ID or URL> [number or list]   Choose a player model, or use reset",
                thirdperson = "Toggle third-person view"
            }
        },

        --- Tab scoreboard headings, public profile details and local player actions.
        Scoreboard = {
            Title = "{server}",
            Name = "NAME",
            Faction = "FACTION",
            Level = "LVL",
            Karma = "KARMA",
            Kills = "K",
            Deaths = "D",
            Ping = "PING",
            Bot = "BOT",
            FirstJoin = "First joined {date}",
            DateFormat = "%d.%m.%Y",
            PlayTime = "Played {hours}h {minutes}m",
            TotalKills = "Total kills {kills}",
            TotalDeaths = "Total deaths {deaths}",
            FactionRole = "Faction role  ·  {rank}",
            NoRank = "None",
            ServerGroup = "Server group  ·  {group}",
            Mute = "Mute",
            Unmute = "Unmute",
            Copied = "Copied",
            Players = "Current Players {count}"
        },

        --- Faction commands, private invitations, membership events and local visibility settings.
        Factions = {
            Citizen = "Citizen", -- Reserved label for players without a faction. It grants no membership.
            Usage =
            "Use /faction list, create \"Name\" [tag], join <id>, info or leave. See /faction help for all actions.",
            Help =
            "Faction commands  |  /faction or bw_faction\nlist, info [id], create \"Name\" [tag], join <id>, leave\ninvite, kick, promote, demote, transfer <user ID or exact name>\nrename \"Name\", tag <tag or ->, open, disband\ncolor #RRGGBB, color R G B (0-255) or color <palette name>\ndamage players|objects on|off\nConsole only  |  bw_faction create \"Name\" <tag or -> <password>, bw_faction join <id> <password>, bw_faction password <password>\nToggle ally outlines with /factionhalo.",
            Console = "See your console for details.",
            ConsoleOnly = "Enter faction passwords in the console with bw_faction.",
            Unavailable = "Factions are currently unavailable.",
            NotReady = "Wait for your connection to finish authenticating.",
            AlreadyMember = "You already belong to a faction.",
            NoFaction = "You are not in a faction.",
            NotFound = "Faction not found.",
            NoFactions = "There are no active factions.",
            Denied = "Your faction rank does not allow this action.",
            InvalidName = "Choose a unique faction name of {min} to {max} characters.",
            InvalidTag = "Choose a unique tag of {min} to {max} characters without spaces, or use - to clear it.",
            InvalidPassword = "Use a password of {min} to {max} bytes.",
            Locked =
            "An invitation or the correct password is required. Use bw_faction join {id} <password> in the console.",
            Full = "This faction has no free slots.",
            Cooldown = "Wait {seconds}s before joining or creating a faction.",
            InvalidPlayer = "Use the player's user ID or unique full nickname.",
            UnavailablePlayer = "This player is already in a faction or unavailable.",
            InviteSent = "Invitation sent to {player}.",
            InvitePending = "This player already has an invitation.",
            Invited = "{player} invited you to {name}. Type /faction join {id} within {seconds}s.",
            Created = "Created {name} (#{id}).",
            Joined = "{player} joined {name}.",
            Left = "{player} left {name}.",
            LeftSelf = "You left {name}.",
            Kicked = "{player} was removed from {name}.",
            KickedSelf = "You were removed from {name}.",
            Disbanded = "{name} was disbanded.",
            Restored = "Welcome back to {name}.",
            RankChanged = "{player} is now {rank}.",
            Updated = "Settings updated for {name}.",
            Damage = "Friendly fire in {name}  |  Players {players}  |  Objects {objects}",
            On = "on",
            Off = "off",
            Open = "open",
            Protected = "password",
            Shades = "Use #RRGGBB, three RGB values from 0 to 255, or a palette name.",
            Listing = "#{id}  {name}  |  {count}/{max}  |  {access}  |  {color}",
            Member = "#{id}  {player}  |  {rank}",
            Reserved = "Slots reserved for reconnects  |  {count}",
            Tagged = "[{tag}] {name}",
            HaloHelp = "Highlight members of your faction with a green outline.",
            NametagsHelp = "Show overhead labels for members of your faction.",
            ThroughWallsHelp = "Show outlines through walls when Highlight allies is on.",
            AlliesHelp = "Show faction members' health and armor on the HUD.",
            Halo = "Ally outlines are {state}.",

            --- F4 navigation, roster controls, management actions and feedback for the local player.
            Menu = {
                Category = "Factions",
                All = "All factions",
                Mine = "Manage",
                Own = "Your faction",
                LeaveShort = "Leave",
                Personal = "My faction",
                Citizens = "Citizens",
                FilterAll = "All",
                FilterFree = "Free",
                Search = "Search factions or players",
                NoMatches = "No matching factions or players",
                CreateSymbol = "+",
                Showing = "{visible} of {total}",
                NoPlayers = "No players in this group",
                CitizenHint = "Players without a faction",
                Leader = "Leader: {player}",
                PublicAccess = "Open to everyone",
                PrivateAccess = "Password or invitation",
                Offline = "offline",
                Current = "Current",
                Capacity = "{count} / {max}",
                Unlimited = "{count} online",
                PlayerInfo = "LVL {level}  ·  {role}",
                Roster = "Members",
                Members = "{count} players",
                Summary = "{members} members  ·  {access}",
                Settings = "Faction settings",
                SettingsHint = "Changes apply to the entire faction.",
                NewPassword = "New password (leave empty to keep the current one)",
                PlayerHint = "Right click for player actions",
                Profile = "Steam profile",
                CopyID = "Copy SteamID",
                Copied = "SteamID copied: {id}",
                Reserved = "{count} spots reserved for reconnects",
                Join = "Join",
                Full = "Full",
                Joined = "In faction",
                LeaveFirst = "Leave your current faction to join another.",
                JoinHint = "Invited? Leave the password blank.",
                Password = "Password",
                InvalidJoin = "Incorrect password or expired invitation.",
                InvalidTag = "Choose a unique tag of {min}–{max} characters without spaces.",
                Invite = "Invite",
                Kick = "Kick",
                Promote = "Promote",
                Demote = "Demote",
                Transfer = "Make leader",
                Leave = "Leave faction",
                Disband = "Disband faction",
                Confirm = "Confirm",
                Save = "Save changes",
                Unlock = "Remove password",
                Players = "Member damage",
                Objects = "Object damage",
                Highlight = "Highlight allies",
                Nametags = "Ally nametags",
                ThroughWalls = "Through walls",
                Allies = "Allies on HUD",
                Toggle = "{label}  ·  {state}",
                Yes = "On",
                No = "Off",
                PendingAction = "Waiting for the server…",
                LeaderOnly = "Only the leader can edit settings.",

                --- Confirm changes that affect another player or cannot be undone.
                Confirmations = {
                    kick = "Remove {target} from your faction?",
                    transfer = "Make {target} the leader? You will become an officer.",
                    leave = "Leave {target}? You will need to wait before joining another faction.",
                    disband = "Disband {target} for all members?",
                    open = "Allow anyone to join {target} without a password?"
                },

                --- Shared creation and editing controls. Blank passwords preserve existing access during edits.
                Title = "Create faction",
                Details = "Faction details",
                Subtitle = "Up to {max} members. A tag and password are optional.",
                Name = "Faction name",
                TagHint = "Tag ({min}–{max} chars)",
                Color = "Faction color",
                Random = "Random color",
                Hex = "HEX",
                Open = "Open",
                Protected = "Password",
                PasswordHint = "Password (leave empty for an open faction)",
                Show = "Show",
                Hide = "Hide",
                Cancel = "Cancel",
                Submit = "Create faction",
                BadColor = "Enter a six-digit HEX color.",
                Timeout = "No response from the server. Please try again."
            },

            --- Display names for internal rank keys used in the roster and change notices.
            Ranks = { leader = "Leader", officer = "Officer", member = "Member" }
        },

        --- Reorder the four bracketed rewards freely. Zero amounts hide their entire block.
        --- The last separator also joins the two remaining rewards when one is hidden.
        Payday = "Payday! You received [{currency}{money}], [{karma} karma], [{exp} XP] and [{coins}].",

        --- A single experience award can cross several levels. Show only the final level.
        LevelUp = "Level up! You reached level {level} and earned {points} SP.",

        --- Private warning after a death pickup has been funded by the player's balance.
        MoneyLost = "Oops! You lost {currency}{amount}.",

        --- World object names and feedback shown when items are collected.
        Entities = {
            Base = "BaseWars Entity",
            Electric = "Electrical Equipment",
            PropPhysics = "Prop Physics",
            Money = "Money",
            MoneyPickup = "You picked up {currency}{amount}.",
            WeaponCase = "Weapon Case"
        },

        --- Weapon selection symbols and magazine counts shared by the client displays.
        Weapons = {
            Ammo = "{clip} / {reserve}",
            HandsGlyph = "C" -- Icon in the creditslogo font. Keep this glyph when translating.
        }
    },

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
            --- The server traces the seller's aim and looks up the original transaction.
            sell = { Cooldown = 0.5, MaxArgs = 0 },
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

    --- Shared menu controls and audio feedback. The shop also uses SuccessSound after payment.
    --- Sound paths are relative to sound/. Set any path to "" to mute that cue.
    Menu = {
        Key = KEY_F4, -- KEY_NONE disables the shortcut.
        ClickSound = "garrysmod/ui_click.wav",
        SuccessSound = "buttons/button9.wav",
        ErrorSound = "buttons/button10.wav"
    },

    --- Server-authoritative F4 skill purchases. A full reset refunds all spent points together.
    Skills = {
        Message = "bw_Skills",
        TechniqueMessage = "bw_Techniques",
        Revision = 3, -- Increase after a global balance change to grant one full refund to existing builds.
        ResetBase = 5000, -- Whole currency units charged once per full reset.
        ResetPerPoint = 25, -- Additional currency units per refunded skill point.
        BranchBase = 1000, -- Fixed price for refunding one branch.
        BranchPerPoint = 25, -- Price per point in that branch.
        FreeThrough = 20, -- Inclusive level limit for unlimited free refunds.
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
            InviterMoney = 50000,
            InviterCoins = 150,
            InviterExp = 5000,
            GuestMoney = 50000,
            GuestCoins = 150,
            GuestExp = 5000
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
                { ID = "Money", Max = 1000000000, Field = "Money" },
                --- Credit whole cosmetic coins while the cosmetic shop is enabled.
                { ID = "Coins", Max = 1000000000, Field = "Coins" },
                --- Apply progression and level-ups together with the claim.
                { ID = "Exp", Max = 10000000, Field = "Exp" },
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

    --- Replace the pause menu during normal play. Shift+Escape still opens the native menu.
    EscapeMenu = {
        Enabled = true,   -- Set to false to restore Garry's Mod's Escape menu.
        TurnTime = 0.55,  -- Seconds per full camera swing, both on opening and on return. Zero is instant.
        Distance = 116    -- Preferred distance in Source units before collision checks.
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

    --- Schedule public chat adverts from Text.Adverts on the shared game clock.
    Adverts = {
        Enabled = true,
        Interval = 180 -- Game seconds between messages. Players joining mid-interval wait for the next one.
    },

    --- Replace native join/leave lines independently of scheduled adverts and the custom chat window.
    PlayerConnections = {
        Enabled = true,  -- Disable to restore the game's own messages.
        ShowBots = true -- Hide both announcements for bots when false.
    },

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

    --- Set Enabled to false to leave Tab to another scoreboard or the stock gamemode.
    Scoreboard = {
        Enabled = true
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
                Enabled = true, Price = 320, Slot = "head",
                Model = "models/player/items/humans/top_hat.mdl",
                Offset = Vector(-0.78, -1.46, 0), -- Local X, Y and Z in Source units.
                Angles = Angle(90, 10, 0),        -- Pitch, yaw and roll in degrees.
                Scale = 1                         -- 1 keeps the original size.
            },
            --- Use the same human head alignment as the top hat.
            graduation_cap = {
                Price = 450, Slot = "head", Model = "models/player/items/humans/graduation_cap.mdl",
                Offset = Vector(-0.78, -1.46, 0), Angles = Angle(90, 10, 0)
            },
            --- Lift the brim above the hairline.
            chef_hat = {
                Price = 525, Slot = "head", Model = "models/chefhat.mdl",
                Offset = Vector(5, -0.5, 0), Angles = Angle(90, 10, 0)
            },
            --- Scale the prop down to the width of a hat.
            traffic_cone = {
                Price = 275, Slot = "head", Model = "models/props_junk/trafficcone001a.mdl",
                Offset = Vector(12, 0.6, 0), Angles = Angle(90, 10, 0), Scale = 0.55
            },
            --- Invert the bucket so the open rim rests above the eyes.
            bucket_helm = {
                Price = 300, Slot = "head", Model = "models/props_junk/metalbucket01a.mdl",
                Offset = Vector(8.5, 0.5, 0), Angles = Angle(90, 10, 180), Scale = 0.63
            },
            --- Keep the wider edge of the shade at the hairline.
            lamp_hat = {
                Price = 400, Slot = "head", Model = "models/props_c17/lampshade001a.mdl",
                Offset = Vector(9, 0.6, 0), Angles = Angle(90, 10, 0), Scale = 0.8
            },
            --- Center the ring horizontally on the crown.
            donut_hat = {
                Price = 575, Slot = "head", Model = "models/noesis/donut.mdl",
                Offset = Vector(8, 0.4, 0), Angles = Angle(90, 10, 0), Scale = 0.68
            },
            --- Sink the lower curve just into the top of the hair.
            melon_hat = {
                Price = 700, Slot = "head", Model = "models/props_junk/watermelon01.mdl",
                Offset = Vector(10.5, 0.9, 0), Angles = Angle(90, 10, 0), Scale = 0.72
            },
            --- Keep the pot upright relative to the reference head pose.
            cactus_hat = {
                Price = 900, Slot = "head", Model = "models/props_lab/cactus.mdl",
                Offset = Vector(10, 0.9, 0), Angles = Angle(90, 10, 0), Scale = 0.75
            },
            --- Align the helmet opening with the face and leave room for the ears.
            patrol_helmet = {
                Price = 1150, Slot = "head", Model = "models/barneyhelmet.mdl",
                Offset = Vector(2.6, -0.5, 0), Angles = Angle(0, -80, -90), Scale = 1.08
            },

            --- Clip the cell vertically to the left side of the belt.
            power_cell = {
                Price = 300, Slot = "waist", Model = "models/items/battery.mdl",
                Offset = Vector(6.7, -3, 2), Angles = Angle(-90, 0, -90), Scale = 0.62
            },
            --- Mount the camera at the front of the upper torso.
            chest_camera = {
                Price = 425, Slot = "chest", Model = "models/maxofs2d/camera.mdl",
                Offset = Vector(0, 6.5, 0), Angles = Angle(90, 0, 0), Scale = 0.75
            },
            --- Face the dial outward like a pendant.
            clock_medallion = {
                Price = 500, Slot = "chest", Model = "models/props_c17/clock01.mdl",
                Offset = Vector(3, 5, 0), Angles = Angle(90, 90, 0), Scale = 0.43
            },
            --- Balance the small balloon animal on the outer left shoulder.
            balloon_dog = {
                Price = 600, Slot = "left_shoulder", Model = "models/balloons/balloon_dog.mdl",
                Offset = Vector(5.5, 2.3, 0), Angles = Angle(-90, -74, 0), Scale = 0.38
            },
            --- Seat the doll on the left shoulder near the end of the clavicle.
            hula_doll = {
                Price = 650, Slot = "left_shoulder", Model = "models/props_lab/huladoll.mdl",
                Offset = Vector(5, 2, 0), Angles = Angle(0, 16, -90), Scale = 1.3
            },
            --- Perch the bird on the opposite shoulder from the doll.
            shoulder_crow = {
                Price = 800, Slot = "right_shoulder", Model = "models/crow.mdl",
                Offset = Vector(5.5, 2.4, 0), Angles = Angle(90, 106, 0), Scale = 0.55
            },
            --- Strap the broad side of the case against the back.
            case_pack = {
                Price = 700, Slot = "back", Model = "models/props_c17/briefcase001a.mdl",
                Offset = Vector(0, -7, 0), Angles = Angle(90, 0, 0), Scale = 0.82
            },
            --- Keep the blade parallel to the back as a flat decoration.
            saw_pack = {
                Price = 950, Slot = "back", Model = "models/props_junk/sawblade001a.mdl",
                Offset = Vector(1, -5.8, 0), Angles = Angle(90, -90, 0), Scale = 0.56
            },
            --- Turn the radio face outward on the upper back.
            field_radio = {
                Price = 1000, Slot = "back", Model = "models/props_lab/citizenradio.mdl",
                Offset = Vector(-3, 0, -7), Angles = Angle(90, 0, 0), Scale = 0.48
            },
            --- Lower the anchor to center the star between the shoulder blades.
            star_pack = {
                Price = 1300, Slot = "back", Model = "models/balloons/balloon_star.mdl",
                Offset = Vector(-3, -6.5, 0), Angles = Angle(0, -89, -90), Scale = 0.58
            },

            --- Move the trail origin relative to the feet and tune how quickly the tail fades.
            plasma_trail = {
                Enabled = true, Price = 300, Slot = "trail",
                Trail = "trails/plasma", -- Material path without materials/ or .vmt.
                Offset = Vector(0, 0, 0),
                Width = 10,              -- Starting width in Source units.
                Lifetime = 1.15,         -- Base seconds for both moving history and stationary fade at 100%.
                Color = "Cyan"           -- Key in BW.Config.Palette.
            },
            --- Keep the narrow laser close to the runner.
            laser_trail = { Price = 275, Slot = "trail", Trail = "trails/laser", Width = 6, Lifetime = 0.75, Color = "Red" },
            --- Tint the electric arcs violet.
            electric_trail = { Price = 350, Slot = "trail", Trail = "trails/electric", Width = 14, Lifetime = 1.2, Color = "Purple" },
            --- Leave a long amber smoke ribbon.
            smoke_trail = { Price = 500, Slot = "trail", Trail = "trails/smoke", Width = 16, Lifetime = 1.65, Color = "Amber" },
            --- Preserve the heart texture's original colors.
            love_trail = { Price = 850, Slot = "trail", Trail = "trails/love", Width = 12, Lifetime = 1.5 },
            --- Give the mint trail a broad silhouette.
            mint_trail = { Price = 1200, Slot = "trail", Trail = "trails/physbeam", Width = 12, Lifetime = 1.35, Color = "Teal" },
            --- Preserve the stock printed ribbon's colors.
            comic_trail = { Price = 320, Slot = "trail", Trail = "trails/lol", Width = 13, Lifetime = 1 },
            --- Use a narrow warm tracer with a short tail.
            comet_trail = { Price = 475, Slot = "trail", Trail = "effects/laser_tracer", Width = 9, Lifetime = 0.85, Color = "Orange" },
            --- Stretch the crystal pattern into a wider blue ribbon.
            crystal_trail = { Price = 775, Slot = "trail", Trail = "cable/crystal_beam1", Width = 15, Lifetime = 1.3, Color = "Sky" },
            --- Let the Citadel beam linger behind the runner.
            citadel_trail = { Price = 1350, Slot = "trail", Trail = "effects/laser_citadel1", Width = 16, Lifetime = 1.8, Color = "Violet" }
        }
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

    --- Replaces the sandbox weapon set on normal spawns. Roles may add weapons below.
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
                { NameRange = 500, InfoRange = 350, Extras = 3, Density = 0, Outline = 3, Icons = 2, Motion = 3, Rate = 3 },
                --- Medium limits extra information to close or targeted subjects.
                { NameRange = 400, InfoRange = 300, Extras = 2, Density = 1, Outline = 2, Icons = 2, Motion = 2, Rate = 2 },
                --- Low keeps a single text shadow and only the health icon.
                { NameRange = 300, InfoRange = 250, Extras = 1, Density = 2, Outline = 1, Icons = 1, Motion = 1, Rate = 1 },
                --- Minimal keeps basic identification and health without decorative passes.
                { NameRange = 200, InfoRange = 150, Extras = 0, Density = 3, Outline = 0, Icons = 0, Motion = 0, Rate = 0 }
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

    --- Physical test products for the Q menu. SpawnMenu.Tabs.shop controls purchase access too.
    Shop = {
        Distance = 128, -- Maximum reach in Source units from the player's eyes for purchases and sales.
        FreezeOnPurchase = true, -- Vehicles and equipment with FreezeDisabled always stay mobile.
        RefundsEnabled = true, -- Cover new purchases and automatic refunds. Pending payouts wait while disabled.

        --- Percent of the original price returned at full health by the seller's current role.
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

        --- Sections and items appear in list order. IDs must be unique across the shop.
        --- Prices are positive whole currency units. Quote values above 9007199254740991 for exact arithmetic.
        --- Level and Role are inclusive minimums. Limit caps live copies per owner for that ID.
        --- Class selects a scripted entity. Omit it for prop_physics. Both use the matching Sandbox limit.
        --- Set FreezeOnPurchase on an item to override the shop default for that product.
        Categories = {
            --- At the starting balance the first three products show all three price colors.
            {
                ID = "storage",
                --- Test prices, a level gate and a role gate independently.
                Items = {
                    { ID = "box", Model = "models/props_junk/cardboard_box001a.mdl", Price = 100 },
                    { ID = "case", Model = "models/props_c17/suitcase001a.mdl", Price = 1500, Limit = 1 },
                    { ID = "crate", Model = "models/props_junk/wood_crate001a.mdl", Price = 10000 },
                    { ID = "trunk", Model = "models/props_junk/wood_crate002a.mdl", Price = 400, Level = 5 },
                    { ID = "cabinet", Model = "models/props_lab/box01a.mdl", Price = 2000, Role = "vip" }
                }
            },
            --- Higher roles can buy items from every parent in their chain.
            {
                ID = "electronics",
                --- Include the exact tenfold threshold and an item requiring both level and role.
                Items = {
                    --- Temporary load for inspecting battery, mains and empty states without a generator.
                    { ID = "tester", Class = "bw_power_tester", Model = "models/props_c17/consolebox03a.mdl", Price = 100, Limit = 1 },
                    { ID = "keyboard", Model = "models/props_c17/computer01_keyboard.mdl", Price = 500, Limit = 2 },
                    { ID = "radio", Model = "models/props_lab/citizenradio.mdl", Price = 1250, Role = "moderator" },
                    { ID = "monitor", Model = "models/props_lab/monitor01a.mdl", Price = 100000, Role = "admin" },
                    { ID = "receiver", Model = "models/props_lab/reciever01a.mdl", Price = 1200000, Role = "superadmin" },
                    { ID = "register", Model = "models/props_c17/cashregister01a.mdl", Price = 2500, Level = 10, Role = "vip", Limit = 1 },
                    --- Elite is intentionally absent from the hierarchy so even the host sees the role lock.
                    { ID = "tv", Model = "models/props_c17/tv_monitor01.mdl", Price = 1000, Role = "elite" }
                }
            }
        }
    },

    --- Defines the cost of each level. The profile's Level field sets the playable range.
    Progression = {
        --- Returns the experience needed for one transition. Shared.
        ---@param nextLevel integer # Target level, e.g. 2 when advancing from level 1.
        ---@return integer required # Experience within the current level, excluding earlier levels.
        MaxExp = function(nextLevel)
            return 100 * nextLevel ^ 2
        end
    },

    --- BaseWars resolves inherited fields before applying individual role overrides. Immunity protects peers.
    --- With administration disabled, keys match GetUserGroup. Shop.RoleParents overrides Inherits for purchases.
    --- PrefixIcon sets the chat and scoreboard badge using a built-in Silk path such as "icon16/star.png".
    --- Missing badges fall back to the user role. The scoreboard gives bots a computer icon.
    --- Prefix is optional chat text. PrefixColor accepts Color(255, 160, 70) or a key in Palette, then Colors.Menu.
    --- Nicknames use the team color regardless of the role.
    --- ExtraWeapons adds classes to Loadout.Weapons on spawn, e.g. { "weapon_pistol" }.
    --- SpawnMenu overrides individual defaults, e.g. Tabs = { spawnlists = true, props = false } or
    --- Tools = { light = true, remover = false }. Set either list to true for all or false for none.
    --- DeathDrops overrides Economy.DeathDrops. Set Weapons or Money to false to disable that
    --- pickup, or use MoneyPercent = 15 to drop 15% of the balance. Respawn equipment is unchanged.
    --- Payday multiplies Money, Karma and Exp independently. Use 0 to disable a reward,
    --- 0.2 for one fifth, 1 for the base amount or 1.2 for 20% extra. Fractional karma
    --- gives a proportional chance of receiving one extra point.
    Roles = {
        --- Regular players use the standard loadout, death drops and rewards.
        ["user"] = {
            Immunity = 0,
            PrefixIcon = "icon16/user.png",
            Prefix = "[User]",
            PrefixColor = "Gray300",
            ExtraWeapons = {},
            DeathDrops = {}
        },

        --- VIPs receive a cash bonus on payday.
        ["vip"] = {
            Immunity = 10,
            Inherits = "user",
            PrefixIcon = "icon16/star.png",
            Prefix = "[VIP]",
            PrefixColor = "Gold",
            ExtraWeapons = {},
            DeathDrops = {},
            Payday = { Money = 1.2, Karma = 1, Exp = 1 }
        },

        --- Moderators inherit VIP shop access and payday bonuses unless overridden.
        ["moderator"] = {
            Immunity = 40,
            Prefix = "[Mod]",
            Inherits = "vip",
            PrefixIcon = "icon16/user_green.png"
        },

        --- Admins start with regular player benefits and their own administrative permissions.
        ["admin"] = {
            Immunity = 70,
            Prefix = "[Admin]",
            Inherits = "user",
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
            PrefixIcon = "icon16/shield.png",
            Prefix = "[Owner]",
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

    --- Defines currency formatting, loot on death and periodic rewards.
    Economy = {
        Currency = "$",          -- Prefix shown before the amount.
        Separator = " ",         -- Thousands separator for full amounts.
        MaxDropAmount = 1000000, -- Maximum whole units per voluntary drop. Death drops are independent.

        --- Each non-loadout weapon gets its own case. Money drops use the entire balance
        --- once it reaches MinBalance. Pickups remain until collected or the map changes.
        DeathDrops = {
            Weapons = true,
            Money = true,
            MinBalance = 5000,
            MoneyPercent = 22 -- 0 to 100 with up to two decimal places. Round the payout down.
        },

        --- All connected players share one payday. Lower balances shift only the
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

            --- Roll whole points within these fractions of the full cost of the
            --- next level. The player's existing experience does not reduce the roll.
            Exp = {
                MinFraction = 0.01,
                MaxFraction = 0.03
            }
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

    --- The server sets the earliest manual respawn time and sends one private report per normal death.
    DeathScreen = {
        Message = "bw_DeathScreen",
        RespawnDelay = 8, -- Seconds before attack or jump can respawn the player. Zero allows immediate input.

        --- Keep weapon projectiles on the shooter's card and resolve their weapon names in both death displays.
        ProjectileWeapons = {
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
        AllyRow = Color(22, 29, 42, 210),    -- Keep teammate names readable against bright maps.
        VoicePanel = Color(12, 17, 26, 228), -- Background for speaker cards on the right.

        -- Status colors for in-game notifications and other UI feedback.
        Debug = Color(189, 159, 255),
        Info = Color(104, 210, 255),
        Success = Color(99, 222, 154),
        Warning = Color(255, 196, 89),
        Error = Color(255, 107, 107),

        --- Separate neutral product cards from the Derma category background. Overlays keep the model visible.
        Shop = {
            Card = Color(179, 182, 186),
            Outline = Color(115, 119, 124),
            Hover = Color(255, 255, 255, 55),
            LockedAlpha = 45, -- A light gray veil keeps locked previews recognizable.
            TintAlpha = 110, -- Tint the card only when the level and role requirements are met.
            PriceAlpha = 112 -- Blend the status color over a dark base to contrast with white prices.
        },

        --- Use translucent graphite cards and a subtle inset behind the highlighted weapon.
        WeaponSelector = {
            Panel = Color(14, 18, 24, 218),
            Highlight = Color(255, 255, 255, 14)
        },

        --- Keep the world visible through the menu and highlight the targeted action in HUD blue.
        EscapeMenu = {
            Backdrop = Color(6, 11, 18, 48),
            Header = Color(12, 17, 26, 236),
            Row = Color(17, 23, 33, 210),
            Hover = Color(30, 60, 81, 234)
        },

        --- Contrast the cause of death against the card. Personal events use Accent and Error.
        KillFeed = {
            Panel = Color(17, 22, 30, 226),
            Cause = Color(34, 43, 55, 240)
        },

        --- Chat surfaces appear only while typing. The passive feed uses a text shadow instead.
        ChatBox = {
            Panel = Color(13, 14, 17, 224),
            Input = Color(34, 39, 43, 244),
            Hover = Color(65, 78, 89, 160),
            Mention = Color(255, 209, 111),
            Message = Color(245, 246, 248)
        },

        --- Tint the blurred map behind Tab while keeping individual rows and actions distinct.
        Scoreboard = {
            Backdrop = Color(7, 8, 10, 148),
            Row = Color(13, 14, 17, 179),
            Hover = Color(34, 39, 43, 220),
            Selected = Color(17, 19, 22, 225),
            Details = Color(12, 14, 17, 210),
            Accent = Color(47, 237, 167)
        },

        --- Use opaque graphite surfaces to keep F4 contrast independent of the blurred map.
        Menu = {
            Background = Color(23, 26, 30),
            Header = Color(19, 22, 26),
            Toolbar = Color(33, 37, 42),
            Border = Color(66, 74, 82),
            RowBorder = Color(54, 60, 67),
            Row = Color(35, 39, 44),
            Hover = Color(44, 49, 55),
            Selected = Color(29, 68, 59),
            OwnFaction = Color(31, 48, 46),
            OwnFactionHover = Color(39, 60, 56),
            LeaderBadge = Color(70, 53, 30),
            OfficerBadge = Color(27, 51, 84),
            MemberBadge = Color(22, 56, 49),
            Active = Color(112, 249, 196),
            Field = Color(24, 27, 31),
            Sidebar = Color(44, 49, 55),
            Control = Color(51, 57, 64),
            Muted = Color(170, 179, 190),
            Accent = Color(47, 237, 167),
            Red = Color(240, 115, 120),
            Gold = Color(235, 192, 102),
            Grip = Color(100, 110, 120),
            Danger = Color(90, 35, 40),
            DangerHover = Color(115, 44, 51)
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
    }
}

--- Stable wire order for per-channel counters. Use the actual configured names on both realms.
BW.Config.AntiLag.Network.Channels = {
    BW.Config.Admin.Message, BW.Config.Skills.Message, BW.Config.Rewards.Message,
    BW.Config.Factions.ActionMessage, BW.Config.PropProtection.Message, BW.Config.Cosmetics.Shop.Message,
    BW.Config.ChatBox.Message, BW.Config.ChatBox.TypingMessage, BW.Config.Admin.Screenshot.Message
}
