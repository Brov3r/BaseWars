--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Skills"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "menu", "playerdata", "skilltree" }

---@type BWMenuModule # Shared client window and section registry.
local menu
---@type BWSkillTree # Ordered node list for the packed server snapshot.
local tree
---@type BWSkillsPage? # Mounted page awaiting a private server response.
local page
local channel

local function send(panel, index)
    if panel.Pending then return end
    local id = ((MODULE.State.sequence or 0) + 1) % 65536
    MODULE.State.sequence = id
    panel.Pending, panel.Deadline = id, RealTime() + 8
    net.Start(channel)
    net.WriteUInt(id, 16)
    net.WriteUInt(index, 8)
    net.WriteUInt(panel.Token or 0, 16)
    net.SendToServer()
end

local function receive()
    local request = net.ReadUInt(16)
    if not page or not IsValid(page) or page.Pending ~= request then return end
    page.Pending, page.Token = nil, net.ReadUInt(16)
    local ok, message, ready = net.ReadBool(), net.ReadString(), net.ReadBool()
    if ready then
        page.Free = net.ReadBool()
        page.Slots = {}
        for i = 1, #tree.Branches do page.Slots[i] = net.ReadUInt(2) end
        local index = net.ReadUInt(8)
        if index == 0 or index == 255 then
            for i = 1, #tree.Nodes do page.Ranks[i] = index == 255 and 0 or net.ReadUInt(3) end
            if index == 0 then
                page.MovementBase = {
                    RunSpeed = net.ReadFloat(), WalkSpeed = net.ReadFloat(), SlowWalkSpeed = net.ReadFloat(),
                    LadderClimbSpeed = net.ReadFloat(), CrouchedWalkSpeed = net.ReadFloat(), JumpPower = net.ReadFloat()
                }
            end
        elseif tree.Branches[index - 160] then
            for _, node in ipairs(tree.Branches[index - 160].Nodes) do page.Ranks[node.Index] = 0 end
        elseif tree.Nodes[index] then
            page.Ranks[index] = net.ReadUInt(3)
        end
    end
    page:Result(ok, message, ready)
end

local function open(panel, window)
    --- Only the registered skill tree page uses this callback.
    ---@cast panel BWSkillsPage
    page = panel
    panel.Send = send
    panel:Activate(window, tree, MODULE.State)
    send(panel, 0)
end

--- Adds the skill tree as a standalone F4 section. Client only. Returns nothing.
function MODULE:Init()
    menu = assert(BW.Loader.Modules.menu)
    tree = assert(BW.Loader.Modules.skilltree)
    channel = BW.Config.Skills.Message
    net.Receive(channel, receive)
    menu:Register("skills", {
        Label = BW.Config.Text.Skills.Title, Icon = "icon16/chart_organisation.png",
        Order = 50, Panel = "BWSkillsPage", Open = open
    })
end

--- Discards the pending page and removes only this receiver on refresh. Client only. Returns nothing.
function MODULE:Shutdown()
    if menu then menu:Unregister("skills") end
    if channel and net.Receivers[channel:lower()] == receive then net.Receivers[channel:lower()] = nil end
    page = nil
end
