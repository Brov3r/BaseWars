--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
---@class BWElectricInfo : BWModule # Client power and upgrade labels.
local MODULE = MODULE

MODULE.Name = "Electrical Equipment Info"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "entityinfo", "bigint" }

---@type BWEntityInfo? # Owns the equipment row while the client module is active.
local info
---@type BWBigInt # Formats short amounts from the same decimal digits the server charges.
local big
local icons = {
    Paper = Material("icon16/page_white.png", "smooth"),
    Generator = Material("icon16/lightning.png", "smooth"),
    Radius = Material("icon16/arrow_out.png", "smooth"),
    Used = Material("icon16/chart_pie.png", "smooth"),
    Free = Material("icon16/lightning_add.png", "smooth"),
    Powered = Material("icon16/tick.png", "smooth"),
    Waiting = Material("icon16/cross.png", "smooth"),
    Battery = Material("icon16/lightning_go.png", "smooth"),
    Idle = Material("icon16/control_pause.png", "smooth")
}
local colors = {
    Generator = "Warning", Powered = "Success", Waiting = "Error", Battery = "Accent", Idle = "Text"
}

--- Attaches the current stars and next price to a device's status row. Client only. Returns nothing.
---@param ent BWElectric # Powered device or standalone storage with the shared upgrade methods.
---@param row BWInfoRow # Per-entity cache reused when the equipment is sampled again.
function MODULE:ReadUpgrade(ent, row)
    if not ent.BasePrice then
        row.level, row.action, row.price = nil, nil, nil
        return
    end
    local level = ent:GetUpgradeLevel()
    local playerLevel = LocalPlayer():GetLevel() or 0
    if row.upgradeConfig == BW.Config and row.price == ent.BasePrice and row.level == level
        and row.playerLevel == playerLevel then return end
    row.playerLevel = playerLevel

    local text = BW.Config.Text.EntityInfo.Electric
    row.upgradeConfig, row.price, row.level, row.max = BW.Config, ent.BasePrice, level, #BW.Config.Equipment.Levels
    row.levelText = string.Interpolate(text.Level, row)
    local cost = ent:GetUpgradeCost()
    row.action = nil
    if cost then
        local required = BW.Loader.Modules.shop:RequiredLevel(ent, level + 1)
        if playerLevel < required then
            row.action = string.Interpolate(BW.Config.Text.Equipment.Required, { level = required })
            return
        end
        row.cost = big.Compact(cost)
        row.currency = BW.Config.Economy.Currency
        row.action = string.Interpolate(text.Upgrade, row)
    end
end

-- The total and both allocation rows must preserve the same fractional watts.
local function formatWatts(tenths, row)
    local units = BW.Config.Text.EntityInfo.Electric.Units
    if tenths % 10 == 0 then return big.Compact(tenths / 10, units) end
    local numbers = BW.Config.Text.Numbers
    row.whole, row.fraction = math.floor(tenths / 10), tenths % 10
    row.amount, row.suffix = string.Interpolate(numbers.Fraction, row), units[0]
    return string.Interpolate(numbers.Measurement, row)
end

local function readPower(ent, row)
    if not info or not ent.IsBWElectric then return end
    --- The electrical base supplies the shared settings and replicated reserve.
    ---@cast ent BWElectric
    local text = BW.Config.Text.EntityInfo.Electric
    local state = ent:GetPowerState()
    local rating = ent.PowerUsage > 0 and ent:GetPowerUsage() or ent:GetPowerOutput()
    local tenths = math.floor(info:DisplayValue(ent, "electric.watts", rating) * 10 + 0.5)
    local fill, percent
    if ent.EnergyCapacity > 0 then
        local charge = info:DisplayValue(ent, "electric.charge", ent:GetStoredEnergy() * 100 / ent.EnergyCapacity)
        fill, percent = charge / 100, math.floor(charge)
    end
    if row.config ~= BW.Config or row.tenths ~= tenths or row.percent ~= percent then
        row.tenths, row.percent = tenths, percent
        row.watts = formatWatts(tenths, row)
        row.value = fill and string.Interpolate(text.WithCharge, row) or row.watts
    end
    MODULE:ReadUpgrade(ent, row)
    row.config, row.color = BW.Config, BW.Config.Colors[colors[state]]
    return ent:GetNWBool("bw_Offline", false) and BW.Config.Text.Computer.Off or text[state], icons[state], fill
end

-- Show the generator's rating separately from the watts a particular battery can draw.
local function readCoverage(ent, row)
    if not ent.IsBWElectric or ent.PowerOutput <= 0 then return end
    --- Generator ratings use the same installed level as the server's allocation pass.
    ---@cast ent BWElectric
    local radius = ent:GetPowerRadius()
    local bonus = BW.Config.Equipment.Levels[ent:GetUpgradeLevel()].ChargeBonus
    if row.config ~= BW.Config or row.radius ~= radius or row.bonus ~= bonus then
        local text = BW.Config.Text.EntityInfo.Electric
        row.config, row.radius, row.bonus = BW.Config, radius, bonus
        row.label = string.Interpolate(text.Radius, row)
        row.value = bonus > 0 and string.Interpolate(text.ChargeBonus, row) or nil
    end
    return row.label, icons.Radius
end

-- A single replicated draw keeps both readings consistent when several generators share a load.
local function allocationRow(key)
    return function(ent, row)
        if not ent.IsBWElectric or ent.PowerOutput <= 0 then return end
        --- Use the same upgraded output and operational state as the grid.
        ---@cast ent BWElectric
        local capacity = ent:Health() > 0 and ent:IsPowered() and ent:GetPowerOutput() or 0
        -- Round once in tenths of a watt so both readings always add up to the generator rating.
        local total = math.floor(capacity * 10 + 0.5)
        local used = math.Clamp(math.floor(ent:GetNWFloat("bw_PowerUsed", 0) * 10 + 0.5), 0, total)
        local tenths = key == "Used" and used or total - used
        local text = BW.Config.Text.EntityInfo.Electric
        if row.config ~= BW.Config or row.tenths ~= tenths then
            row.config, row.tenths = BW.Config, tenths
            row.value = formatWatts(tenths, row)
        end
        return text[key], icons[key]
    end
end

local function readPrinter(ent, row)
    if not ent.Printer or not ent.GetPaper then return end
    local paper, heat, bonus = ent:GetPaper(), ent:GetNWInt("bw_Heat", 0), ent:GetPrintBonus()
    if row.config ~= BW.Config or row.paper ~= paper or row.heat ~= heat or row.bonus ~= bonus then
        row.config, row.paper, row.capacity = BW.Config, paper, BW.Config.Printing.Capacity
        row.heat, row.bonus = heat, bonus
        local text = BW.Config.Text.Printer
        row.label = string.Interpolate(text.Stock, row)
        row.value = string.Interpolate(bonus > 0 and text.Cooled or text.Heat, row)
        local colors = BW.Config.Colors
        row.color = paper == 0 and colors.Error or colors.Text
        row.valueColor = heat >= 100 and colors.Error or heat >= 70 and colors.Warning or colors.Success
    end
    return row.label, icons.Paper, paper / row.capacity
end

--- Adds electrical status below the existing owner and health display. Client only. Returns nothing.
function MODULE:Init()
    info = assert(BW.Loader.Modules.entityinfo)
    big = assert(BW.Loader.Modules.bigint)
    info:SetRow("printer.stock", readPrinter)
    info:SetRow("electric", readPower)
    info:SetRow("generator", readCoverage)
    info:SetRow("generator.used", allocationRow("Used"))
    info:SetRow("generator.free", allocationRow("Free"))
end

--- Releases the status reader before either module reloads. Client only. Returns nothing.
function MODULE:Shutdown()
    if info then
        info:SetRow("electric", nil)
        info:SetRow("printer.stock", nil)
        info:SetRow("generator", nil)
        info:SetRow("generator.used", nil)
        info:SetRow("generator.free", nil)
    end
    info = nil
end
