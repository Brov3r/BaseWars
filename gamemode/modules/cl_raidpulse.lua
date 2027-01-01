--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Raid Pulse Markers"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "raids" }

local state, channel
local markers = {}
local device = Material("icon16/cog.png", "smooth")
local power = Material("icon16/lightning.png", "smooth")
local printer = Material("icon16/printer.png", "smooth")
local defense = Material("icon16/shield.png", "smooth")
local storage = Material("icon16/briefcase.png", "smooth")

local function symbol(class)
    if class:find("^bw_generator_") then return power end
    if class:find("^bw_printer_") and class ~= "bw_printer_cooler" then return printer end
    if class:find("^bw_turret_") or class == "bw_shield_generator" then return defense end
    if class == "bw_trashcan" or class == "bw_bank" then return storage end
    return device
end

local function receive()
    local id, expires, count = net.ReadUInt(32), net.ReadFloat(), net.ReadUInt(8)
    if not state.raid or state.raid.id ~= id or expires <= CurTime() then return end
    for _ = 1, count do
        local key, pos, class = net.ReadUInt(32), net.ReadVector(), net.ReadString()
        local name = BW.Config.Text.Shop.Items[class]
        if name then
            markers[key] = { raid = id, expires = expires, pos = pos, name = name, icon = symbol(class) }
        end
    end
end

local function paint()
    if not next(markers) then return end
    local raid, ply, now = state.raid, LocalPlayer(), CurTime()
    local visible = IsValid(ply) and ply:Alive() and ply:GetObserverMode() == OBS_MODE_NONE
    local w, h = ScrW(), ScrH()
    local best, distance, x, y = nil, 72 * 72
    local palette = BW.Config.Palette
    for key, marker in pairs(markers) do
        if not raid or raid.id ~= marker.raid or now >= marker.expires then
            markers[key] = nil
        elseif visible then
            local screen = marker.pos:ToScreen()
            if screen.visible and screen.x > 0 and screen.x < w and screen.y > 0 and screen.y < h then
                local alpha = math.min(1, (marker.expires - now) * 2)
                surface.SetDrawColor(palette.Gray950.r, palette.Gray950.g, palette.Gray950.b, 205 * alpha)
                surface.DrawRect(screen.x - 10, screen.y - 10, 20, 20)
                surface.SetMaterial(marker.icon)
                surface.SetDrawColor(palette.White.r, palette.White.g, palette.White.b, 255 * alpha)
                surface.DrawTexturedRect(screen.x - 8, screen.y - 8, 16, 16)
                local d = (screen.x - w / 2) ^ 2 + (screen.y - h / 2) ^ 2
                if d < distance then best, distance, x, y = marker, d, screen.x, screen.y end
            end
        end
    end
    -- A single caption near the crosshair keeps tightly packed printer banks readable.
    if best then
        draw.SimpleTextOutlined(best.name, BW.Loader.Fonts.NameTag[1].EntityInfo, x, y + 13, palette.LightAmber,
            TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP, 1, palette.Gray950)
    end
end

--- Bind private one-way snapshots separately from F4 player reports. Client only. Returns nothing.
function MODULE:Init()
    state = BW.Loader.Modules.raids.State
    channel = BW.Config.RaidPulse.Channel
    net.Receive(channel, receive)
    self:Hook("HUDPaint", paint)
end

--- Drop old snapshots and release the owned receiver. Client only. Returns nothing.
function MODULE:Shutdown()
    markers = {}
    if channel and net.Receivers[channel:lower()] == receive then net.Receivers[channel:lower()] = nil end
end
