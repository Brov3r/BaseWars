--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Electrical Equipment Info"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "entityinfo" }

---@type BWEntityInfo? # Owns the equipment row while the client module is active.
local info
local bolt = Material("icon16/lightning.png")
local label = {}

local function readPower(ent)
    if not info or not ent.IsBWElectric then return end
    --- The electrical base supplies the shared settings and replicated reserve.
    ---@cast ent BWElectric
    local text = BW.Config.Text.EntityInfo.Electric
    local state = text[ent:GetPowerState()]
    local rating = ent.PowerUsage > 0 and ent.PowerUsage or ent.PowerOutput
    local watts = math.floor(info:DisplayValue(ent, "electric.watts", rating) + 0.5)
    local fill, percent
    if ent.EnergyCapacity > 0 then
        local charge = info:DisplayValue(ent, "electric.charge", ent:GetStoredEnergy() * 100 / ent.EnergyCapacity)
        fill, percent = charge / 100, math.floor(charge)
    end
    local template = fill and text.WithCharge or text.Status
    local font = BW.Loader.Fonts.NameTag[1].EntityInfo
    local width = BW.Config.EntityInfo.BarWidth - 16

    -- Reserve room for the Silk icon and reuse the formatted line between power changes.
    if label.state ~= state or label.watts ~= watts or label.percent ~= percent
        or label.template ~= template or label.font ~= font or label.width ~= width then
        label.state, label.watts, label.percent = state, watts, percent
        label.template, label.font, label.width = template, font, width
        label.line = BW.MenuUI.Fit(string.Interpolate(template, label), font, width)
    end
    return label.line, bolt, fill
end

--- Adds electrical status below the existing owner and health display. Client only. Returns nothing.
function MODULE:Init()
    info = assert(BW.Loader.Modules.entityinfo)
    info:SetRow("electric", readPower)
end

--- Releases the status reader before either module reloads. Client only. Returns nothing.
function MODULE:Shutdown()
    if info then info:SetRow("electric", nil) end
    info = nil
end
