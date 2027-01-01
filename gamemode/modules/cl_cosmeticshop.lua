--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Cosmetic Shop"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "menu", "cosmetics", "playerdata", "notify", "workshopmodels" }

---@type BWMenuModule # Owns both tabs and their shared fitting room.
local menu
---@type BWCosmeticPage? # Mounted page awaiting private replies, absent outside this category.
local page
local channel, config

local function enabled()
    local cfg = BW.Config.Cosmetics
    return cfg.Enabled and cfg.Shop.Enabled
end

local function send(panel, action, id)
    if panel.Request or not enabled() then return end
    local sequence = (MODULE.State.sequence or 0) % 65535 + 1
    MODULE.State.sequence = sequence
    panel.Request, panel.Deadline = sequence, RealTime() + (action == "inspect" and 125 or 8)
    panel.Action, panel.Target = action, id
    if action == "list" then panel.Incoming = {} end
    net.Start(channel)
    net.WriteUInt(sequence, 16)
    net.WriteString(action)
    net.WriteString(id or "")
    if action == "fit" then
        for i = 1, 3 do net.WriteInt(panel.Fit[i], 8) end
        for i = 4, 6 do net.WriteUInt(panel.Fit[i], 9) end
        net.WriteUInt(panel.Fit[7], 8)
        if panel.Fit[8] ~= nil then net.WriteUInt(panel.Fit[8], 24) end
        if panel.Fit[9] and (panel.Fit[9] ~= 100 or panel.Fit[10] ~= 100) then
            net.WriteUInt(panel.Fit[9], 8)
            net.WriteUInt(panel.Fit[10], 8)
        end
    end
    net.SendToServer()
end

local function receive()
    local request = net.ReadUInt(16)
    if not page or not IsValid(page) then return end
    if request == 0 then
        local gained, selection = net.ReadBool(), net.ReadString()
        page:OwnershipChanged(selection, gained)
        return
    end
    if page.Request ~= request then return end
    local ok, message = net.ReadBool(), net.ReadString()
    local selection
    if ok and page.Action == "list" then
        local last = net.ReadBool()
        for i = 1, net.ReadUInt(10) do
            local value = net.ReadString()
            page.Incoming[value:match("^[^|]+")] = value
        end
        if not last then return end
    elseif ok and (page.Action == "buy" or page.Action == "fit" or page.Action == "inspect" or page.Action == "modelbuy") then
        selection = net.ReadString()
    end
    page:Result(ok, message, selection)
end

local function open(panel, window, id)
    local first = page ~= panel
    page = panel
    panel.Send = send
    panel.Models = BW.Loader.Modules.workshopmodels
    if first then send(panel, "list") end
    panel:Activate(window, id, BW.Loader.Modules.cosmetics)
end

--- Shares a single inventory request across the two F4 tabs. Client only. Returns nothing.
function MODULE:Init()
    menu = assert(BW.Loader.Modules.menu)
    config = BW.Config.Cosmetics
    channel = config.Shop.Message
    net.Receive(channel, receive)
    local text = BW.TextKeys.Cosmetics
    menu:RegisterCategory("cosmetics", {
        Label = text.Category, Icon = "icon16/user_suit.png", Order = 125, Enabled = enabled,
        Tabs = {
            { ID = "cosmetics.shop", Label = text.Shop, Icon = "icon16/cart.png", Panel = "BWCosmeticPage", Open = open },
            { ID = "cosmetics.inventory", Label = text.Inventory, Icon = "icon16/package.png", Panel = "BWCosmeticPage", Open = open }
        }
    })
    self:Hook("EntityNetworkedVarChanged", function(_, ent, name)
        if IsValid(page) and ent == LocalPlayer() and (name == "bw_WorkshopModel" or name:sub(1, 12) == "bw_cosmetic_") then
            -- GetNW2String still sees the previous selection until this event returns.
            page.OutfitDirty = true
        end
    end)
    self:Hook("OnReloaded", function()
        if config ~= BW.Config.Cosmetics then
            config = BW.Config.Cosmetics
            menu:Invalidate()
        end
    end)
end

--- Releases the category and its private response handler. Client only. Returns nothing.
function MODULE:Shutdown()
    if menu then menu:UnregisterCategory("cosmetics") end
    if channel and net.Receivers[channel:lower()] == receive then net.Receivers[channel:lower()] = nil end
    page = nil
end
