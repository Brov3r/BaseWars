--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Power Grid"
MODULE.Author = "Brov3r"

local devices

-- Only the last generator on the path spends spare capacity. Intermediate ones
-- move the same number of watts from one consumer to another.
local function transfer(source, parent, watts)
    source.free = source.free - watts
    while source do
        local load = parent[source]
        source.draw[load] = (source.draw[load] or 0) + watts
        source = parent[load]
        if source then source.draw[load] = source.draw[load] - watts end
    end
    return watts
end

-- In overlapping radii an earlier device may be able to switch generators,
-- freeing the only source that reaches the next device without cutting anyone off.
local function drawPower(request, watts)
    local queue, parent = { request }, { [request] = false }
    request.limit = watts
    local head = 1
    while head <= #queue do
        local load = queue[head]
        head = head + 1
        for _, source in ipairs(load.sources) do
            if not parent[source] then
                parent[source] = load
                if source.free > 0 then
                    return transfer(source, parent, math.min(load.limit, source.free))
                end
                for other, used in pairs(source.draw) do
                    if used > 0 and parent[other] == nil then
                        parent[other] = source
                        other.limit = math.min(load.limit, used)
                        queue[#queue + 1] = other
                    end
                end
            end
        end
    end
    return 0
end

-- Each augmenting path can supply only part of a request when several generators overlap.
local function drawUpTo(load, watts)
    local supplied = 0
    while supplied < watts do
        local draw = drawPower(load, watts - supplied)
        if draw == 0 then break end
        supplied = supplied + draw
    end
    return supplied
end

-- Rebuild from this transfer's positions and upgraded radii. Each disk touches at most
-- nine XY cells. Inserting in the original order preserves the allocator's path choices.
local function coverage(generators, count, consumers, size)
    if count < 4 or consumers < 8 then return end
    local stored = scripted_ents.GetStored("bw_electric")
    if not stored then return end
    local cells = {}
    for generator, source in pairs(generators) do
        -- Overrides may supply equipment outside the standard radius.
        if generator.CanSupplyPower ~= stored.t.CanSupplyPower or generator.PowerRadius <= 0 then return end
        local pos, reach = generator:GetPos(), source.radius + 1
        source.origin, source.limit = pos, source.radius * source.radius
        for x = math.floor((pos.x - reach) / size), math.floor((pos.x + reach) / size) do
            local column = cells[x]
            if not column then
                column = {}
                cells[x] = column
            end
            for y = math.floor((pos.y - reach) / size), math.floor((pos.y + reach) / size) do
                local bucket = column[y]
                if not bucket then
                    bucket = {}
                    column[y] = bucket
                end
                bucket[#bucket + 1] = source
            end
        end
    end
    return cells
end

local function allocate(ent, generators, demand, cells, size)
    local load = { sources = {} }
    if cells and ent.CanReceivePower then
        local pos = ent:GetPos()
        local column = cells[math.floor(pos.x / size)]
        local bucket = column and column[math.floor(pos.y / size)]
        -- Standard generators were validated when collecting live sources. Consumer state
        -- is common to the entire bucket, but reach still depends on each generator.
        if not bucket or not ent:CanReceivePower() then return 0 end
        for _, source in ipairs(bucket) do
            if source.origin:DistToSqr(pos) <= source.limit then
                load.sources[#load.sources + 1] = source
            end
        end
    else
        for generator, source in pairs(generators) do
            if generator:CanSupplyPower(ent, source.radius) then load.sources[#load.sources + 1] = source end
        end
    end

    if drawUpTo(load, demand) < demand then
        -- A partial allocation cannot run or charge the device. Release it for smaller loads.
        for _, source in ipairs(load.sources) do
            source.free = source.free + (source.draw[load] or 0)
            source.draw[load] = nil
        end
        return 0
    end
    return demand, load.sources
end

local function extraCharge(ent, sources, spare)
    -- One transfer delivers the base charge plus any bonus that still fits.
    local missing = ent.EnergyCapacity - ent:GetStoredEnergy() - (ent.chargeRemainder or 0)
    local room = missing - ent.ChargeRate
    local limit = math.min(spare, room)
    local granted, threshold = 0, 0
    -- Only higher-rated generators can fund the next part of the bonus. Equal ratings never stack.
    while granted < limit do
        local load, nextBonus = { sources = {} }, math.huge
        for _, source in ipairs(sources) do
            if source.bonus > threshold then
                load.sources[#load.sources + 1] = source
                nextBonus = math.min(nextBonus, source.bonus)
            end
        end
        if #load.sources == 0 then break end
        local target = math.min(limit, ent.ChargeRate * nextBonus / 100)
        granted = granted + drawUpTo(load, target - granted)
        if granted < target then break end
        threshold = nextBonus
    end
    return granted
end

local function older(a, b)
    -- Reserve stations first so their own load cannot oscillate as printer demand changes.
    local first, second = a:GetClass() == "bw_overclock_station", b:GetClass() == "bw_overclock_station"
    if first ~= second then return first end
    return a:GetCreationID() < b:GetCreationID()
end

-- Ignore float replication noise when a nearly full battery requests a fraction of a watt.
local function publishDraw(ent, watts)
    if math.abs(ent:GetNWFloat("bw_PowerUsed", 0) - watts) > 0.001 then ent:SetNWFloat("bw_PowerUsed", watts) end
end

local function distribute()
    if not next(devices) then return end
    local shop = BW.Loader.Modules.shop
    local leeches = shop and shop.State.bw_power_leech
    local drained = {}
    if leeches then
        for device in pairs(leeches) do
            if IsValid(device) and device:Draining(CurTime()) then
                drained[device.target] = math.max(drained[device.target] or 0, device.Machine.Drain)
            end
        end
    end
    local consumers = {}
    for ent in pairs(devices) do
        if not IsValid(ent) or not ent.IsBWElectric or ent:IsMarkedForDeletion() then
            devices[ent] = nil
        elseif ent.PowerUsage > 0 then
            consumers[#consumers + 1] = ent
        end
    end
    local generators, available, count, size = {}, 0, 0, 1
    for ent in pairs(devices) do
        if ent.PowerOutput > 0 and ent.PowerUsage <= 0 then
            local drain = drained[ent] or 0
            if ent:GetNWInt("bw_Leech", 0) ~= drain then ent:SetNWInt("bw_Leech", drain) end
            if #consumers == 0 or ent:Health() <= 0 or not ent:IsPowered() then
                publishDraw(ent, 0)
            else
                local watts, radius = ent:GetPowerOutput(), ent:GetPowerRadius()
                count = count + 1
                -- Allow a one-unit margin at cell edges for engine vector rounding.
                size = math.max(size, radius + 1)
                generators[ent] = {
                    capacity = watts, free = watts, draw = {}, radius = radius,
                    bonus = BW.Config.Equipment.Levels[ent:GetUpgradeLevel()].ChargeBonus
                }
                available = available + watts
            end
        end
    end
    if #consumers == 0 then return end

    -- Stable priority during overload. Finish planning before any power callback can remove equipment.
    table.sort(consumers, older)
    local cells = coverage(generators, count, #consumers, size)
    local inputs, sources, stations = {}, {}, {}
    for i, ent in ipairs(consumers) do
        if ent.Printer then
            local source = shop and shop:CoveringMachine(ent, "bw_overclock_station", stations)
            local speed = source and source.Machine.Speed or 0
            if ent:GetNWInt("bw_Overclock", 0) ~= speed then ent:SetNWInt("bw_Overclock", speed) end
        end
        local demand = ent:GetPowerUsage()
        if available >= demand then
            inputs[i], sources[i] = allocate(ent, generators, demand, cells, size)
            available = available - inputs[i]
        else
            inputs[i] = 0
        end
        if inputs[i] > 0 and ent:GetClass() == "bw_overclock_station" then stations[ent] = true end
    end
    -- Only spare power can accelerate charging. A bonus must never displace a normal load.
    for i, ent in ipairs(consumers) do
        if available <= 0 then break end
        if sources[i] and ent.EnergyCapacity > 0 and ent.ChargeRate > 0 then
            local watts = extraCharge(ent, sources[i], available)
            inputs[i] = inputs[i] + watts
            available = available - watts
        end
    end
    for ent, source in pairs(generators) do
        publishDraw(ent, source.capacity - source.free)
    end
    for i, ent in ipairs(consumers) do
        if IsValid(ent) and not ent:IsMarkedForDeletion() then ent:SetPowerInput(inputs[i]) end
    end
end

-- Auto Refresh can restore an electrical base on a live entity without firing OnEntityCreated.
local function trackExisting()
    for _, ent in ents.Iterator() do
        if IsValid(ent) and ent.IsBWElectric then devices[ent] = true end
    end
end

--- Tracks equipment and schedules transfers independently of one-second work cycles. Server only. Returns nothing.
function MODULE:Init()
    devices = {}
    trackExisting()
    self:Hook("OnReloaded", trackExisting)
    -- Scripted fields may not exist yet during OnEntityCreated. Classify on the next pass.
    self:Hook("OnEntityCreated", function(_, ent) devices[ent] = true end)
    self:Timer("Distribute", 1 / BW.Config.Equipment.TransferMultiplier, 0, distribute)
end
