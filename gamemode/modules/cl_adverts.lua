---@class BWAdverts : BWModule # Displays configured chat adverts on the shared game clock.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Chat Adverts"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "chatformat" }

local timerID, formatter

local function configure(mod)
    local settings = BW.Config.Adverts
    local interval = settings.Interval
    local messages = {}
    if settings.Enabled then
        if type(interval) ~= "number" or not (interval > 0 and interval < math.huge) then
            BW.Log.error("[Adverts]", "Interval must be a positive number of seconds")
        else
            for _, text in ipairs(BW.Config.Text.Adverts) do
                local parts = formatter:Parse(text)
                if parts then messages[#messages + 1] = parts end
            end
        end
    end

    if #messages == 0 then
        if timerID then timer.Remove(timerID) end
        timerID = nil
        return
    end

    -- Align late joins and reloads with the next boundary instead of starting a personal countdown.
    local now = CurTime()
    local previous = math.floor(now / interval)
    timerID = mod:Timer("Display", interval - now % interval, 0, function()
        if not timerID then return end
        local time = CurTime()
        local period = math.floor(time / interval)
        timer.Adjust(timerID, interval - time % interval, 0)
        if period <= previous or not IsValid(LocalPlayer()) then return end
        previous = period

        -- Outside prediction the period supplies the same random choice on every client.
        local roll = util.SharedRandom("BW.Adverts", 0, #messages, period)
        local index = math.min(#messages, math.floor(roll) + 1)
        chat.AddText(unpack(messages[index]))
    end)
end

--- Rebuilds the parsed announcements on the existing schedule after a reload or language change. Client only. Returns nothing.
function MODULE:RefreshLabels()
    if IsValid(LocalPlayer()) then configure(self) end
end

--- Starts the client schedule once the game clock is synchronized. Returns nothing.
function MODULE:Init()
    formatter = BW.Loader.Modules.chatformat
    self:Hook("InitPostEntity", configure)
    self:Hook("OnReloaded", self.RefreshLabels)
    self:RefreshLabels()
end
