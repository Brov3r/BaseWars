---@class BWAdverts : BWModule # Displays configured chat adverts on the shared game clock.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Chat Adverts"
MODULE.Author = "Brov3r"

local timerID

-- Only configured adverts accept color tags. Keep malformed tags as ordinary text.
local function parse(text)
    if type(text) ~= "string" then return end
    local parts, cursor, color = {}, 1, BW.Config.Palette.White
    local visible = false
    while true do
        local first, last, r, g, b = text:find("<#(%x%x)(%x%x)(%x%x)>", cursor)
        local span = text:sub(cursor, first and first - 1 or -1)
        if span ~= "" then
            parts[#parts + 1] = color
            parts[#parts + 1] = span
            if span:find("%S") then visible = true end
        end
        if not last then break end
        color = Color(tonumber(r, 16), tonumber(g, 16), tonumber(b, 16))
        cursor = last + 1
    end
    if visible then return parts end
end

local function configure(mod)
    local settings = BW.Config.Adverts
    local interval = settings.Interval
    local messages = {}
    if settings.Enabled then
        if type(interval) ~= "number" or not (interval > 0 and interval < math.huge) then
            BW.Log.error("[Adverts]", "Interval must be a positive number of seconds")
        else
            for _, text in ipairs(BW.Config.Text.Adverts) do
                local parts = parse(text)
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

--- Starts the client schedule once the game clock is synchronized. Returns nothing.
function MODULE:Init()
    self:Hook("InitPostEntity", configure)
    self:Hook("OnReloaded", function(mod)
        if IsValid(LocalPlayer()) then configure(mod) end
    end)
    if IsValid(LocalPlayer()) then configure(self) end
end
