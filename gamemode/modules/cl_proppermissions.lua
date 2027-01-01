---@class BWPropColumn : DListView_Column # Sandbox uses a button inside each column for the header icon.
---@field Header DButton # Header button displaying the Silk icon and localized tooltip.

---@class BWPropRow : DListView_Line # Player row with Sandbox's right-click callback.
---@field OnRightClick fun() # Opens the action menu for the selected player.

---@class BWPropCheckBox : DCheckBox # Permission cell that shares the player row's context menu.
---@field DoRightClick fun() # Opens the same actions as right-clicking the player's name.

---@class BWPropMenu : BWModule # Utilities panel for outgoing grants and administrative actions.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Prop Permissions"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "spawnmenu", "propprotection", "notify" }

---@type BWPropProtection # Client copy of the owner's confirmed grants.
local rules
---@type BWSpawnMenu # Rebuilds the Sandbox menu when the registration changes.
local menu
---@type BWNotify # Displays server failures and administrative results.
local notices
---@type DListView? # Current list, recreated when Sandbox rebuilds the menu.
local list
local channel, action, rows, text
-- Square headers keep the 16 px Silk icons centered and clear of the 4 px resize handle.
local headerSize = 24
local columns = {
    { "Friend", "icon16/star.png" },
    { "Physgun", "icon16/arrow_out.png" },
    { "Hands", "icon16/cursor.png" },
    { "Gravgun", "icon16/lightning.png" },
    { "Toolgun", "icon16/wrench.png" }
}

local function send(op, id, column, enabled)
    if not BW.Config.PropProtection.Enabled or not IsValid(LocalPlayer()) then return end
    if id and not IsValid(Player(id)) then return end
    net.Start(channel)
    net.WriteUInt(op, 4)
    if id then net.WriteUInt(id, 32) end
    if column then
        net.WriteUInt(column, 3)
        net.WriteBool(enabled)
    end
    net.SendToServer()
end

local function confirm(id, name)
    local message = id and string.Interpolate(text.ConfirmPlayer, { player = name }) or text.ConfirmCleanup
    Derma_Query(message, text.Category, text.Confirm, function()
        send(id and action.Remove or action.Cleanup, id)
    end, text.Cancel)
end

local function playerMenu(ply)
    if not IsValid(ply) then return end
    local id, name, steam = ply:UserID(), ply:Nick(), ply:SteamID()
    local options = DermaMenu()
    if not ply:IsBot() then
        options:AddOption(text.CopyID, function() SetClipboardText(steam) end):SetIcon("icon16/page_copy.png")
    end
    options:AddOption(text.CopyName, function() SetClipboardText(name) end):SetIcon("icon16/user.png")
    if BW.HasAccess(LocalPlayer(), "props.cleanup", LocalPlayer():IsAdmin()) then
        local admin, item = options:AddSubMenu(text.Admin)
        item:SetIcon("icon16/shield.png")
        admin:AddOption(text.Freeze, function() send(action.Freeze, id) end):SetIcon("icon16/anchor.png")
        admin:AddOption(text.Remove, function() confirm(id, name) end):SetIcon("icon16/cross.png")
    end
    options:Open()
end

local function update(key)
    if not IsValid(list) or not rows[key] then return end
    local flags = rules.Groups[key] or rules.Personal[key] or 0
    for column, box in pairs(rows[key]) do
        box:SetChecked(bit.band(flags, bit.lshift(1, column)) ~= 0)
    end
end

local function addRow(grid, name, op, ply, hint)
    local id = ply and ply:UserID()
    local key = id or rules.GroupNames[op]
    local line = grid:AddLine(name)
    --- Each row supports the built-in context callback.
    ---@cast line BWPropRow
    line:SetTooltip(hint or name)
    if ply then
        line.OnRightClick = function() playerMenu(ply) end
        if ply == LocalPlayer() then return end
    else
        -- The native Sandbox list has a light background.
        line:SetColumnText(1, name):SetTextColor(BW.Config.Palette.DarkSky)
    end
    rows[key] = {}
    for i = ply and 1 or 2, #columns do
        local column = i - 1
        -- DListView_Line calls ApplySchemeSettings on every cell during selection.
        local cell = vgui.Create("DPanel", line)
        cell:SetPaintBackground(false)
        local box = vgui.Create("DCheckBox", cell)
        --- DCheckBox inherits the DButton context action.
        ---@cast box BWPropCheckBox
        box:SetPos(math.floor((headerSize - box:GetWide()) / 2), 3)
        box:SetTooltip(text[columns[i][1]])
        if ply then box.DoRightClick = line.OnRightClick end
        -- Wait for the authoritative reply before changing the displayed value.
        box.DoClick = function() send(op, id, column, not box:GetChecked()) end
        --- Sandbox also accepts a panel as a list cell, replacing its text label.
        ---@diagnostic disable-next-line: param-type-mismatch
        line:SetColumnText(i + 1, cell)
        rows[key][column] = box
    end
    update(key)
end

local function populate()
    if not list or not IsValid(list) or not IsValid(LocalPlayer()) then return end
    list:Clear()
    rows = {}
    if rules:CanManageGroups(LocalPlayer()) then
        addRow(list, text.Global, action.GLOBAL, nil, text.GlobalHint)
        addRow(list, text.World, action.WORLD, nil, text.WorldHint)
        addRow(list, text.Disconnected, action.DISCONNECTED, nil, text.DisconnectedHint)
    end
    local players = player.GetAll()
    table.sort(players, function(a, b) return a:Nick():lower() < b:Nick():lower() end)
    for _, ply in ipairs(players) do
        if not BW.IsHidden(ply) and (ply ~= LocalPlayer() or BW.HasAccess(ply, "props.cleanup", ply:IsAdmin())) then
            addRow(list, ply:Nick(), action.Personal, ply)
        end
    end
end

--- Updates the open grant list when staff visibility changes. Client only. Returns nothing.
function MODULE:RefreshRoster()
    populate()
end

local function build(panel)
    panel:SetName(text.Category)
    panel:Help(text.Intro)
    list = vgui.Create("DListView", panel)
    list:SetTall(math.Clamp(ScrH() * 0.38, 190, 410))
    list:SetHeaderHeight(headerSize)
    list:SetDataHeight(21)
    list:SetMultiSelect(false)
    list:SetSortable(false)
    list:AddColumn(text.Name)
    for _, spec in ipairs(columns) do
        local column = list:AddColumn("")
        --- The stock DListView_ColumnPlain inherits the header button.
        ---@cast column BWPropColumn
        column:SetFixedWidth(headerSize)
        column.Header:SetIcon(spec[2])
        column.Header:SetTooltip(text[spec[1]])
    end
    panel:AddPanel(list)
    populate()
    panel:CheckBox(text.LockFriends, rules.LockFriends)
    panel:CheckBox(text.LockFaction, rules.LockFaction)
    panel:ControlHelp(text.LockHint)
    if rules:CanManageGroups(LocalPlayer()) then
        panel:Help(text.Groups)
        if rules.Groups.GLOBAL == nil then send(action.Snapshot) end
    end
    if BW.HasAccess(LocalPlayer(), "props.cleanup", LocalPlayer():IsAdmin()) then
        panel:ControlHelp(text.AdminHint)
        local cleanup = panel:Button(text.Cleanup)
        cleanup.DoClick = function() confirm() end
    else
        panel:ControlHelp(text.Hint)
    end
end

local function receive()
    if not BW.Config.PropProtection.Enabled then return end
    local op = net.ReadUInt(4)
    if op == action.Snapshot then
        table.Empty(rules.Groups)
        if net.ReadBool() then
            for i = action.GLOBAL, action.DISCONNECTED do
                rules.Groups[rules.GroupNames[i]] = net.ReadUInt(rules.FlagBits)
            end
        end
        table.Empty(rules.Personal)
        for _ = 1, net.ReadUInt(8) do
            local id = net.ReadUInt(32)
            rules.Personal[id] = net.ReadUInt(rules.FlagBits)
        end
        populate()
    elseif op == action.Personal then
        local id, flags = net.ReadUInt(32), net.ReadUInt(rules.FlagBits)
        rules.Personal[id] = flags ~= 0 and flags or nil
        update(id)
    elseif rules.GroupNames[op] then
        local group = rules.GroupNames[op]
        rules.Groups[group] = net.ReadUInt(rules.FlagBits)
        update(group)
        return
    elseif op == action.Error then
        notices:AddNotification(BW.NotifyType.Error, text.Failed)
        return
    else
        local template = op == action.Freeze and text.Frozen or text.Removed
        notices:AddNotification(BW.NotifyType.Success, string.Interpolate(template, { count = net.ReadUInt(16) }))
        return
    end
    local ply = LocalPlayer()
    local adapter = BW.Loader.Modules.cppi
    --- A third-party provider publishes its own friend notifications.
    ---@cast adapter BWCPPI, +nil
    if adapter and adapter.Installed and IsValid(ply) then hook.Run("CPPIFriendsChanged", ply, rules:GetFriends(ply)) end
end

local function rosterChanged(mod, ent)
    if not IsValid(list) or not ent:IsPlayer() then return end
    -- Let the engine update player.GetAll before rebuilding visible rows.
    mod:Timer("Roster", 0.1, 1, populate)
end

--- Registers the category ahead of Sandbox User and Admin sections. Client only. Returns nothing.
function MODULE:Init()
    rules = assert(BW.Loader.Modules.propprotection)
    menu = assert(BW.Loader.Modules.spawnmenu)
    notices = assert(BW.Loader.Modules.notify)
    channel, action = BW.Config.PropProtection.Message, rules.Action
    text = BW.Config.Text.PropProtection
    CreateClientConVar(rules.LockFriends, "0", true, true, text.LockFriends, 0, 1)
    CreateClientConVar(rules.LockFaction, "0", true, true, text.LockFaction, 0, 1)
    net.Receive(channel, receive)
    self:Hook("AddGamemodeToolMenuCategories", function()
        if not BW.Config.PropProtection.Enabled then return end
        text = BW.Config.Text.PropProtection
        spawnmenu.AddToolCategory("Utilities", "BWPropProtection", text.Category)
    end)
    self:Hook("PopulateToolMenu", function()
        if not BW.Config.PropProtection.Enabled then return end
        --- Sandbox still requires the callback in position seven. The obsolete final argument is omitted.
        ---@diagnostic disable-next-line: deprecated
        spawnmenu.AddToolMenuOption("Utilities", "BWPropProtection", "bw_proppermissions", text.Option, "", "", build)
    end)
    -- Roster events keep the panel current without recreating hundreds of controls on every Q press.
    if not self.State.listening then
        gameevent.Listen("player_changename")
        self.State.listening = true
    end
    self:Hook("player_changename", function(mod)
        if IsValid(list) then mod:Timer("Roster", 0.1, 1, populate) end
    end)
    self:Hook("NetworkEntityCreated", rosterChanged)
    self:Hook("EntityRemoved", rosterChanged)
    menu:Invalidate()
end

--- Releases the receiver and schedules fresh panel callbacks. Client only. Returns nothing.
function MODULE:Shutdown()
    if channel and net.Receivers[channel:lower()] == receive then net.Receivers[channel:lower()] = nil end
    if menu then menu:Invalidate() end
    list, rows = nil, nil
end
