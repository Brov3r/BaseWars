--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Client Cleanup"
MODULE.Author = "Brov3r"

local scheduled = {}

local function schedule(mod, name, interval, command)
    if interval <= 0 then
        if scheduled[name] then timer.Remove(scheduled[name]) end
        scheduled[name] = nil
        return
    end
    -- Align late joins and reloads with the next map-time boundary, without a broadcast.
    local now = CurTime()
    local last = math.floor(now / interval)
    scheduled[name] = mod:Timer(name, interval - now % interval, 0, function()
        local time = CurTime()
        timer.Adjust(scheduled[name], interval - time % interval, 0)
        local period = math.floor(time / interval)
        if period <= last or not IsValid(LocalPlayer()) then return end
        last = period
        RunConsoleCommand(command)
    end)
end

local function configure(mod)
    if not IsValid(LocalPlayer()) then return end
    local cfg = BW.Config.AntiLag
    schedule(mod, "Decals", cfg.Enabled and cfg.Cleanup.DecalInterval or 0, "r_cleardecals")
    schedule(mod, "Sounds", cfg.Enabled and cfg.Cleanup.SoundInterval or 0, "stopsound")
end

--- Starts independent local cleanup timers after the game clock is synchronized. Client only. Returns nothing.
function MODULE:Init()
    self:Hook("InitPostEntity", configure)
    self:Hook("OnReloaded", configure)
    configure(self)
end
