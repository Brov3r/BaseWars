---@class BWBaseComputer : BWModule # Owns server-side terminal sessions and their private equipment lists.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Base Computer"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "shop", "ownership" }

local sessions, throttle = {}, {}
local shop, ownership, channel
local catalog, equipment

local function accessible(ply, terminal)
    if not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() or not ply:IsConnected() or not ply:Alive()
        or ply:IsFrozen() or ply:InVehicle() or ply:Team() == TEAM_SPECTATOR
        or ply:GetObserverMode() ~= OBS_MODE_NONE or BW.IsJailed(ply) or BW.IsBuildBanned(ply) then return false end
    return IsValid(terminal) and terminal:GetClass() == "bw_base_computer" and terminal:IsPowered()
        and terminal:MachineOwner() == ply and terminal:NearestPoint(ply:EyePos()):DistToSqr(ply:EyePos()) <= BW.Config.Computer.Distance ^ 2
        and ply:Visible(terminal)
end

local function owned(ply, ent)
    return IsValid(ent) and ent.IsBWElectric and shop:ActiveReceipt(ent) and ownership:GetObjectOwner(ent) == ply
end

local function close(ply)
    sessions[ply] = nil
    if not IsValid(ply) or not ply:IsConnected() then return end
    net.Start(channel)
    net.WriteUInt(0, 32)
    net.Send(ply)
end

local function production(ent)
    local level = ent.Printer.Levels[ent:GetUpgradeLevel()]
    if not ent:IsPowered() or ent:IsOnFire() or ent:GetPaper() == 0 or ent:GetPrintProgress() >= level.Seconds then return 0 end
    -- Lucky and ordinary printers both have an expected multiplier of one.
    return math.Round(level.Amount * 60 * (100 + ent:GetPrintBonus()) / (100 * level.Seconds))
end

local function sample(session, ent, changes)
    -- Creation IDs keep stale clicks from operating a replacement in the same entity slot.
    local id = ent:GetCreationID()
    local row = session.rows[id] or { ent = ent }
    row.seen = true
    local health, max, state = ent:Health(), ent:GetMaxHealth(), ent:GetPowerState()
    local generator = ent.PowerOutput > 0
    local watts = generator and ent:GetPowerOutput() or ent:GetPowerUsage()
    local used = generator and math.Round(ent:GetNWFloat("bw_PowerUsed", 0)) or 0
    local paper = ent.Printer and ent:GetPaper() or -1
    local heat = ent.Printer and ent:GetNWInt("bw_Heat", 0) or 0
    local income = ent.Printer and production(ent) or 0
    local disabled = ent:GetNWBool("bw_Offline", false)
    if row.disabled == disabled and row.health == health and row.max == max and row.state == state and row.watts == watts
        and row.used == used and row.paper == paper and row.heat == heat and row.income == income then return end
    row.id, row.generator, row.disabled = id, generator, disabled
    row.health, row.max, row.state, row.watts, row.used = health, max, state, watts, used
    row.paper, row.heat, row.income = paper, heat, income
    session.rows[id] = row
    changes[#changes + 1] = row
end

local function write(row, terminal)
    net.WriteUInt(row.id, 32)
    net.WriteBool(row.seen)
    if not row.seen then return end
    net.WriteString(row.ent:GetClass())
    net.WriteString(row.state)
    net.WriteBool(row.ent ~= terminal)
    net.WriteBool(row.disabled)
    net.WriteUInt(row.health, 24)
    net.WriteUInt(row.max, 24)
    net.WriteUInt(row.watts, 32)
    net.WriteBool(row.generator)
    if row.generator then net.WriteUInt(row.used, 32) end
    net.WriteBool(row.paper >= 0)
    if row.paper >= 0 then
        net.WriteUInt(row.paper, 16)
        net.WriteUInt(row.heat, 8)
        net.WriteUInt(row.income, 32)
    end
end

-- Config refresh replaces the catalog. Only class IDs are stable between terminal updates.
local function equipmentClasses()
    local categories = BW.Config.Shop.Categories
    if categories == catalog then return equipment end
    local classes = {}
    for _, category in ipairs(categories) do
        for _, item in ipairs(category.Items) do
            if item.PowerOutput or item.PowerUsage then classes[#classes + 1] = item.ID end
        end
    end
    catalog, equipment = categories, classes
    return classes
end

local function update(ply, session)
    if session.expires < RealTime() or not accessible(ply, session.terminal) then return close(ply) end
    local changes = {}
    for _, class in ipairs(equipmentClasses()) do
        local active = shop.State[class]
        if active then
            for ent in pairs(active) do
                if owned(ply, ent) then sample(session, ent, changes) end
            end
        end
    end
    for id, row in pairs(session.rows) do
        if not row.seen then
            changes[#changes + 1] = row
            session.rows[id] = nil
        end
    end
    for first = 1, #changes, 128 do
        local last = math.min(first + 127, #changes)
        net.Start(channel)
        net.WriteUInt(session.token, 32)
        net.WriteBool(session.opening and first == 1)
        net.WriteUInt(last - first + 1, 8)
        for i = first, last do write(changes[i], session.terminal) end
        net.Send(ply)
    end
    session.opening = false
    for _, row in pairs(session.rows) do row.seen = false end
end

--- Starts a private, proximity-bound owner session. Server only. Returns nothing.
---@param ply Player # Living player using the terminal.
---@param terminal BWMachine # Powered computer verified against the current shop receipt.
function MODULE:Open(ply, terminal)
    local now = RealTime()
    if (throttle[ply] or 0) > now or not accessible(ply, terminal) then return end
    throttle[ply] = now + 0.25
    self.State.serial = (self.State.serial or 0) % 4294967295 + 1
    local session = { terminal = terminal, token = self.State.serial, rows = {}, opening = true, expires = now + 300 }
    sessions[ply] = session
    update(ply, session)
end

local function receive(bits, ply)
    local session = sessions[ply]
    if not session or (bits ~= 32 and bits ~= 65) or net.ReadUInt(32) ~= session.token then return end
    if bits == 32 then sessions[ply] = nil return end
    local now = RealTime()
    if (throttle[ply] or 0) > now then return end
    throttle[ply] = now + 0.2
    if session.expires < now or not accessible(ply, session.terminal) then return close(ply) end
    local row, disabled = session.rows[net.ReadUInt(32)], net.ReadBool()
    if not row or row.ent == session.terminal or not owned(ply, row.ent) or row.ent:GetCreationID() ~= row.id then return end
    local ent = row.ent
    if ent:GetNWBool("bw_Offline", false) == disabled then return end
    ent:SetNWBool("bw_Offline", disabled)
    if disabled and ent.PowerUsage > 0 then ent:SetPowerInput(0) end
    update(ply, session)
end

--- Installs private requests and samples only open terminals. Server only. Returns nothing.
function MODULE:Init()
    shop, ownership = BW.Loader.Modules.shop, BW.Loader.Modules.ownership
    channel = BW.Config.Computer.Channel
    util.AddNetworkString(channel)
    net.Receive(channel, receive)
    self:Hook("PlayerDisconnected", function(_, ply) sessions[ply], throttle[ply] = nil, nil end)
    self:Timer("Refresh", 1, 0, function()
        for ply, session in pairs(sessions) do update(ply, session) end
    end)
end

--- Invalidates selections and removes the private receiver. Server only. Returns nothing.
function MODULE:Shutdown()
    for ply in pairs(sessions) do close(ply) end
    if channel and net.Receivers[channel:lower()] == receive then net.Receivers[channel:lower()] = nil end
    throttle = {}
end
