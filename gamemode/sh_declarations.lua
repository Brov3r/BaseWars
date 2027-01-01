--- LuaLS declarations for engine bindings and BaseWars methods outside the runtime loader folders.
---@meta
-- The loader injects this binding into each module's private environment.
---@type table # New definition table for the file being read, before loader initialization.
MODULE = {}

--- Sandbox creates a physics prop after checking the player's spawn permissions. Server only.
---@param ply Player # Player responsible for the prop.
---@param pos Vector # Requested world position.
---@param angles Angle # Requested world rotation.
---@param model string # Validated prop model path.
---@param unused nil # Reserved positional argument.
---@param data table # Sandbox duplication settings such as the skin.
---@return Entity? prop # Spawned prop, absent on failure or denial.
function MakeProp(ply, pos, angles, model, unused, data) end

---@class Player # Methods installed on the engine player metatable by active BaseWars modules.
---@field RemoveMoney fun(self: Player, amount: number|string, reason: string): boolean, string? # Debits the exact amount, returning false and a reason if rejected.
---@field Notify fun(self: Player, id: integer, text: string, duration?: number) # Displays private feedback for an optional duration in seconds.
---@field GetFaction fun(self: Player): BWFaction? # Current faction or nil when unaffiliated.
---@field GetFactionID fun(self: Player): integer? # Current map-local faction ID, absent for solo players.
---@field GetFactionName fun(self: Player): string # Faction name or the configured citizen label.
---@field GetFactionRank fun(self: Player): string? # Internal rank key, absent for solo players.
---@field InFaction fun(self: Player): boolean # Whether the player belongs to a faction.
---@field IsFactionMember fun(self: Player, other: Player): boolean # Whether both players belong to the same faction.
---@field GetCoins fun(self: Player): integer? # Private coin balance, absent until the profile loads.
---@field GetMoney fun(self: Player): number|string|nil # Exact balance in whole currency units, absent until loaded.
---@field HasMoney fun(self: Player, amount: number|string): boolean # Whether the loaded balance covers the amount.
---@field BWStorageReady? number # Next permitted public storage interaction in server seconds.

---@class Entity # Optional flags checked on arbitrary trace results and spawned objects.
---@field Supply? string # Portable supply type used to filter recycling inputs.
---@field SellAt? number # Automatic sale deadline in seconds for temporary shop items.
---@field BWStationRepairAt? number # Earliest server time in seconds for another repair pulse.
---@field BWPrinterOwner? string # Owner key stamped on fresh cash, absent for untracked pickups.
---@field BWDonor? string # Original account key on a funded voluntary cash drop only.
---@field BWDonorName? string # Display name captured when the player dropped the cash.
---@field Printer? BWPrinterSettings # Production settings identifying printers in range searches.
---@field GetPaper? fun(self: Entity): integer # Current number of sheets when a paper reservoir is present.
---@field collecting? boolean # Lock checked on collision before accepting a loose pickup.
---@field BWStorageExit? number # Earliest server time in seconds when a pickup can enter another container.
---@field BWFactoryOrder? BWFactoryOrder|BWBoosterOrder # Active prepaid production that blocks an equipment sale.
---@field IsBWBase? boolean # Identifies BaseWars equipment.
---@field IsBWElectric? boolean # Identifies an electrical device.
---@field IsBWStorage? boolean # Identifies a storage container.
---@field Media? "radio"|"tv" # Kind of nearby playback provided by a shop device, otherwise absent.
---@field BWInfoHeight? number # Label height in Source units along local up from the entity origin. Omit for automatic placement.
---@field BWInfoTrace? boolean # Include a non-solid object's bounds in the crosshair trace and keep its aimed details visible.
---@field HideBWInfo? boolean # Exclude this object from both the hover label and its shared outline.
---@field IsBWTurret? boolean # Identifies automated fire in combat events.
---@field IsBWWorldPickup? boolean # Identifies a loose pickup such as a weapon case.
---@field BWJailPanel? boolean # Marks a temporary confinement barrier.
---@field PhysgunDisabled? boolean # Disables Physics Gun pickup when set.
---@field DoNotDuplicate? boolean # Excludes server-managed objects from Sandbox duplication.

--- The engine also accepts exact decimal strings and skips floating-point formatting for them. Shared.
---@param value string # Decimal digits, including balances above the integer precision limit.
---@param separator? string # Nonnumeric separator, defaulting to a comma.
---@return string formatted # Digits grouped by thousands without loss of precision.
function string.Comma(value, separator) end

---@class Panel # Derma dispatches these instance callbacks on panels created by vgui.Create.
---@field Paint? fun(self: Panel, width: number, height: number): boolean? # Draws within pixel bounds and optionally replaces the default paint.
---@field OnCursorMoved? fun(self: Panel, x: number, y: number) # Receives cursor coordinates in panel space.
---@field OnMousePressed? fun(self: Panel, code: integer) # Handles a mouse button press.
---@field OnMouseReleased? fun(self: Panel, code: integer) # Handles a mouse button release.
---@field OnMouseWheeled? fun(self: Panel, delta: number): boolean? # Handles wheel movement and can consume the event.

---@class EditablePanel # Keyboard and frame callbacks overridden by standalone windows.
---@field OnKeyCodePressed? fun(self: EditablePanel, code: integer) # Handles a key while the window has focus.
---@field Think? fun(self: EditablePanel) # Updates the visible window each frame.

---@class DButton # Click callbacks supplied by the owning view.
---@field DoClick? fun(self: DButton) # Activates the primary action.
---@field DoRightClick? fun(self: DButton) # Activates the secondary action.

---@class DTextEntry # Derma text input callbacks.
---@field OnChange? fun(self: DTextEntry) # Handles an edit before submission.
---@field OnEnter? fun(self: DTextEntry, value?: string) # Accepts text on Enter.
---@field OnValueChange? fun(self: DTextEntry, value: string) # Receives the updated text.

---@class DColorMixer # Color selection callbacks on a mixer instance.
---@field ValueChanged? fun(self: DColorMixer, color: Color) # Receives the selected color.

---@class DModelPanel # Preview rendering callbacks on a model viewport.
---@field LayoutEntity? fun(self: DModelPanel, ent: Entity) # Sets the model pose before rendering.
---@field PostDrawModel? fun(self: DModelPanel, ent: Entity) # Draws attachments after the main model.

---@class GM # Spawn cache maintained by the inherited gamemode.
---@field SpawnPoints? Entity[] # Map spawn points, absent until the map is initialized.
