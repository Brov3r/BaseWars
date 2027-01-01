---@class BWMedia : BWModule # Validates nearby playback sources and authorizes single-use control menus.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Media Controls"
MODULE.Author = "Brov3r"
MODULE.Dependencies = SERVER and { "shop", "propprotection", "notify" } or {}

local maxBytes = 511 -- The source must fit one String NetworkVar.
local audio = { mp3 = true, ogg = true, wav = true, flac = true }
local video = { webm = true, mp4 = true, ogv = true }

local function youtube(host, path, query)
    if host == "youtu.be" then
        return path:match("^/([%w_%-]+)/?$")
    end
    if host ~= "www.youtube.com" and host ~= "youtube.com" and host ~= "m.youtube.com" then return end
    if path == "/watch" then return (query .. "&"):match("[?&]v=([%w_%-]+)&") end
    return path:match("^/shorts/([%w_%-]+)/?$") or path:match("^/embed/([%w_%-]+)/?$")
end

--- Restricts direct media to exact configured hosts and reduces YouTube links to a video ID. Shared.
---@param kind "radio"|"tv" # Server-selected device type.
---@param url string # HTTPS source submitted by the user or replicated by the entity.
---@return string? source # Playback URL, nil for malformed or untrusted input.
---@return string? id # Validated YouTube ID for the embedded player, nil for all other sources.
---@return boolean? live # True for a live radio mount, nil for files, videos or invalid input.
function MODULE:Parse(kind, url)
    if type(url) ~= "string" or #url > maxBytes or url:find("[^!-~]") or url:find("[<>\"'\\]") then return end
    local host, path, query = url:match("^https://([%w%.%-]+)(/[^?#]*)([^#]*)")
    if not host then return end
    host = host:lower()
    if kind == "tv" then
        local id = youtube(host, path, query)
        if id and #id == 11 then return "https://youtu.be/" .. id, id end
    end

    local ext = path:lower():match("%.([a-z0-9]+)$")
    -- MP3 broadcasts can look like files or have no extension at all.
    if kind == "radio" and path ~= "/" and (not ext or ext == "mp3" or ext == "ogg") then
        for _, allowed in ipairs(BW.Config.Media.StreamHosts) do
            if host == allowed then return "https://" .. host .. path .. query, nil, true end
        end
    end
    local formats = kind == "radio" and audio or kind == "tv" and video
    if not formats or not formats[ext] then return end
    for _, allowed in ipairs(BW.Config.Media.Hosts) do
        if host == allowed then return "https://" .. host .. path .. query end
    end
end

if CLIENT then return end

local sessions, throttle = {}, {}
local channel

--- Binds the menu to the actual device used, without accepting a client-selected entity. Server only. Returns nothing.
---@param ply Player # Nearby player admitted by the device.
---@param ent BWMediaDevice # Live radio or television that received the use event.
function MODULE:Open(ply, ent)
    local now = RealTime()
    if (throttle[ply] or 0) > now or not BW.Loader.Modules.shop:ActiveReceipt(ent) then return end
    throttle[ply] = now + 0.35
    local token = ((self.State.token or 0) + 1) % 4294967296
    self.State.token = token
    -- Allow time to search and preview a video. Submission still requires a fresh access check.
    sessions[ply] = { ent = ent, token = token, expires = now + (ent.Media == "tv" and 600 or 90) }
    net.Start(channel)
    net.WriteUInt(token, 32)
    net.WriteEntity(ent)
    net.Send(ply)
end

local function receive(bits, ply)
    if not IsValid(ply) or not ply:IsPlayer() or not ply:IsConnected() then return end
    local session, now = sessions[ply], RealTime()
    -- One packet per rate-limited use, including malformed requests.
    if not session then return end
    sessions[ply] = nil
    if bits < 40 or bits > 40 + maxBytes * 8 or bits % 8 ~= 0 or net.ReadUInt(32) ~= session.token then
        return ply:Notify(BW.NotifyType.Error, BW.TextFor(ply).Media.Expired)
    end
    local ent, text = session.ent, BW.TextFor(ply).Media
    if session.expires < now or not IsValid(ent) or not ent.Media or not ent:CanUse(ply)
        or not BW.Loader.Modules.shop:ActiveReceipt(ent) then
        return ply:Notify(BW.NotifyType.Error, text.Expired)
    end
    local input = net.ReadString()
    if not input or bits ~= 40 + #input * 8 then return ply:Notify(BW.NotifyType.Error, text.Invalid) end
    if input == "" then
        ent:SetMediaURL("")
        ent:SetMediaStart(0)
        return
    end
    local source = MODULE:Parse(ent.Media, input)
    if not source then return ply:Notify(BW.NotifyType.Error, text.Invalid) end
    if (ent.nextSource or 0) > now then return ply:Notify(BW.NotifyType.Info, text.Wait) end
    ent.nextSource = now + BW.Config.Media.Cooldown
    ent:SetMediaStart(CurTime())
    ent:SetMediaURL(source)
    if BW.Config.Debug then BW.Log.debug("[Media/SV]", ent, "accepted playback from", ply) end
end

--- Installs private menu requests and forgets disconnected users. Server only. Returns nothing.
function MODULE:Init()
    channel = BW.Config.Media.Channel
    util.AddNetworkString(channel)
    net.Receive(channel, receive)
    self:Hook("PlayerDisconnected", function(_, ply)
        sessions[ply], throttle[ply] = nil, nil
    end)
end

--- Invalidates outstanding menu requests on reload. Server only. Returns nothing.
function MODULE:Shutdown()
    if channel and net.Receivers[channel:lower()] == receive then net.Receivers[channel:lower()] = nil end
    sessions, throttle = {}, {}
end
