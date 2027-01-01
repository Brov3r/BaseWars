--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Rewards"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "menu", "cosmetics" }

---@type BWMenuModule? # Shared registry that owns the F4 sidebar.
local menu
---@type BWRewardsPage? # Currently mounted page, checked again when a reply arrives.
local page
local channel

local function promos()
    return BW.Config.Rewards.PromoCodes.Enabled
end

local function referrals()
    return BW.Config.Rewards.Referrals.Enabled
end

local function admin()
    return promos() and BW.Config.Rewards.PromoCodes.CanManage(LocalPlayer())
end

local function send(panel, action, args)
    if panel.Request then return end
    local id = ((MODULE.State.sequence or 0) + 1) % 65536
    MODULE.State.sequence = id
    panel.Request, panel.Action, panel.Deadline = id, action, RealTime() + 8
    net.Start(channel)
    net.WriteUInt(id, 16)
    net.WriteString(action)
    if args then
        for _, value in ipairs(args) do net.WriteString(tostring(value)) end
    end
    net.SendToServer()
end

local function receive()
    local id = net.ReadUInt(16)
    if not page or not IsValid(page) or page.Request ~= id then return end
    local success, message, data = net.ReadBool(), net.ReadString(), net.ReadString()
    page:Result(success, message, data ~= "" and util.JSONToTable(data) or nil)
end

local function open(panel, window, id)
    --- All three entries use the same page and private request stream.
    ---@cast panel BWRewardsPage
    page = panel
    panel.Send = send
    panel:Activate(window, id)
end

--- Registers only visible reward tabs. Client only. Returns nothing.
function MODULE:Init()
    menu = assert(BW.Loader.Modules.menu)
    channel = BW.Config.Rewards.Message
    net.Receive(channel, receive)
    local text = BW.Config.Text.Rewards
    menu:RegisterCategory("rewards", {
        Label = text.Category, Icon = "icon16/tag_blue.png", Order = 150,
        Tabs = {
            { ID = "rewards.promo", Label = text.Promo, Icon = "icon16/key.png",
                Panel = "BWRewardsPage", Enabled = promos, Open = open },
            { ID = "rewards.referrals", Label = text.Referral, Icon = "icon16/user_add.png",
                Panel = "BWRewardsPage", Enabled = referrals, Open = open },
            { ID = "rewards.admin", Label = text.Admin, Icon = "icon16/shield.png",
                Panel = "BWRewardsPage", Enabled = admin, Open = open }
        }
    })
end

--- Releases the category and its private receiver on reload. Client only. Returns nothing.
function MODULE:Shutdown()
    if menu then menu:UnregisterCategory("rewards") end
    if channel and net.Receivers[channel:lower()] == receive then net.Receivers[channel:lower()] = nil end
    page, menu = nil, nil
end
