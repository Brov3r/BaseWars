---@class BWAdminScreenshot : BWModule # Capture requests and private HUD scheduling.
local MODULE = MODULE
MODULE.Name = "Admin Screenshots"
MODULE.Author = "Brov3r"
MODULE.Dependencies = SERVER and { "admin", "requeststats" } or { "admin" }

local receiver

-- One reliable chunk in flight per connection. Each receiver requests only the next index.
local REQUEST, DATA, NEXT, VIEW, STOP = 1, 2, 3, 4, 5
local chunk, limit, timeout = 28 * 1024, 768 * 1024, 45
local channel, cfg, text
local receive, start, stop

local function begin(kind, id)
    net.Start(channel)
    net.WriteUInt(kind, 8)
    net.WriteUInt(id, 32)
end

local function send(recipient)
    if SERVER then net.Send(recipient) else net.SendToServer() end
end

local function sendPart(job, recipient)
    local first = (job.index - 1) * chunk + 1
    local bytes = job.image:sub(first, first + chunk - 1)
    begin(DATA, job.id)
    net.WriteUInt(job.index, 8)
    net.WriteUInt(#job.image, 24)
    net.WriteData(bytes, #bytes)
    send(recipient)
    job.index = job.index + 1
    return first + #bytes > #job.image
end

local function readPart(job, bits, sender)
    if bits <= 72 or bits > (chunk + 9) * 8 or bits % 8 ~= 0 then return false end
    local index, total = net.ReadUInt(8), net.ReadUInt(24)
    if index ~= job.index or total < 64 or total > limit or job.total and total ~= job.total then return false end
    local remaining = total - (index - 1) * chunk
    local length = bits / 8 - 9
    if length ~= math.min(remaining, chunk) then return false end
    local bytes = net.ReadData(length)
    if not bytes or #bytes ~= length then return false end
    job.total, job.parts[index], job.index = total, bytes, index + 1
    if length == remaining then
        job.image, job.parts, job.index = table.concat(job.parts), nil, 1
    else
        begin(NEXT, job.id)
        net.WriteUInt(job.index, 8)
        send(sender)
    end
    return true
end

if SERVER then
    local admin, pending, cooldowns

    -- Bound the decoder's pixel budget independently of the compressed length.
    -- Accept only baseline JPEG from the game encoder, without arbitrary metadata or extra scans.
    local function dimensions(data)
        if data:sub(1, 2) ~= "\255\216" or data:sub(-2) ~= "\255\217" then return end
        local pos, width, height = 3, nil, nil
        for _ = 1, 32 do
            if pos + 3 >= #data then return end
            local prefix, marker, hi, lo = data:byte(pos, pos + 3)
            local length = hi * 256 + lo
            if prefix ~= 255 or length < 2 or pos + length + 2 >= #data then return end
            if marker == 192 then
                if width or length ~= 17 or data:byte(pos + 4) ~= 8 or data:byte(pos + 9) ~= 3 then return end
                local a, b, c, d = data:byte(pos + 5, pos + 8)
                width, height = c * 256 + d, a * 256 + b
                if width < 1 or height < 1 or width > 8192 or height > 8192 or width * height > 12582912 then return end
            elseif marker == 218 then
                if not width or length ~= 12 then return end
                if data:find("\255[^%z\208-\215]", pos + length + 2) ~= #data - 1 then return end
                return width, height
            elseif marker == 224 then
                if length ~= 16 or data:sub(pos + 4, pos + 8) ~= "JFIF\0" then return end
            elseif marker ~= 219 and marker ~= 196 and marker ~= 221 then return end
            pos = pos + 2 + length
        end
    end

    local function connected(ply)
        return IsValid(ply) and ply:IsPlayer() and not ply:IsBot() and ply:IsConnected()
    end

    local function authorized(actor, target)
        return connected(actor) and connected(target) and BW.Config.Admin.Enabled
            and BW.Loader.Modules.commands:CanRun(actor, "screenshot") and admin:CanTarget(actor, target)
    end

    local function finish(job, problem)
        local actor, target = job.actor, job.target
        pending[actor], pending[target] = nil, nil
        if problem then
            local peer = job.image and actor or target
            if connected(peer) then
                begin(STOP, job.id)
                send(peer)
            end
            if connected(actor) then actor:ChatPrint(BW.Translate(problem, actor)) end
        end
        admin:Log("admin", actor, target, BW.Translate(problem or text.Delivered))
    end

    --- Requests one game view for a single authorized moderator. Server only.
    ---@param actor Player # Connected administrator receiving the image.
    ---@param target Player # Connected subject selected by the command router.
    ---@return string|false message # Private status line, or false if authorization has changed.
    function MODULE:Request(actor, target)
        local text = BW.TextFor(actor).Admin.Screenshot
        if not connected(target) then return text.Human end
        if not authorized(actor, target) then return false end
        if pending[actor] or pending[target] then return text.Busy end
        local now = RealTime()
        local remaining = (cooldowns[target] or 0) - now
        if remaining > 0 then return string.Interpolate(text.Cooldown, { seconds = math.ceil(remaining) }) end
        self.State.serial = (self.State.serial or 0) % 4294967295 + 1
        local job = { actor = actor, target = target, id = self.State.serial, deadline = now + timeout,
            index = 1, parts = {}, name = target:Nick(), steam = target:SteamID64() }
        pending[actor], pending[target] = job, job
        cooldowns[target] = now + math.max(10, cfg.TargetCooldown)
        admin:Log("admin", actor, target, "screenshot")
        begin(REQUEST, job.id)
        send(target)
        return string.Interpolate(text.Requested, { player = job.name })
    end

    receive = function(bits, ply)
        local job = pending[ply]
        if not job or bits < 40 or bits > (chunk + 9) * 8 or bits % 8 ~= 0 then return "invalid" end
        local kind, id = net.ReadUInt(8), net.ReadUInt(32)
        if id ~= job.id then return "invalid" end
        if RealTime() >= job.deadline then return finish(job, text.Timeout) end
        if not authorized(job.actor, job.target) then return finish(job, text.Cancelled) end
        if not job.image and ply == job.target then
            if kind == STOP and bits == 40 then
                finish(job, text.Failed)
                return "service"
            end
            if kind ~= DATA or not readPart(job, bits, ply) then
                finish(job, text.Failed)
                return "invalid"
            end
            job.captured = job.captured or os.time()
            if not job.image then return "service" end
            local width, height = dimensions(job.image)
            if not width or not height then
                finish(job, text.Failed)
                return "invalid"
            end
            begin(VIEW, job.id)
            net.WriteString(job.name)
            net.WriteString(job.steam)
            net.WriteUInt(job.captured, 32)
            net.WriteUInt(width, 16)
            net.WriteUInt(height, 16)
            send(job.actor)
            if sendPart(job, job.actor) then finish(job) end
        elseif job.image and ply == job.actor then
            if kind ~= NEXT or bits ~= 48 or net.ReadUInt(8) ~= job.index then
                finish(job, text.Failed)
                return "invalid"
            end
            if sendPart(job, ply) then finish(job) end
        else
            return "invalid"
        end
        return "service"
    end

    start = function(mod)
        util.AddNetworkString(channel)
        mod.State.cooldowns = mod.State.cooldowns or {}
        admin, pending, cooldowns = BW.Loader.Modules.admin, {}, mod.State.cooldowns
        mod:Hook("PlayerDisconnected", function(_, ply)
            cooldowns[ply] = nil
            if pending[ply] then finish(pending[ply], text.Cancelled) end
        end)
        mod:Timer("Expire", 1, 0, function()
            local now = RealTime()
            for ply, job in pairs(pending) do
                if ply == job.actor and now >= job.deadline then finish(job, text.Timeout) end
            end
        end)
    end

    stop = function()
        for ply, job in pairs(pending) do
            if ply == job.actor then finish(job, text.Cancelled) end
        end
    end
else
    local current, viewer

    local function abort(id)
        current = nil
        begin(STOP, id)
        send()
    end

    local function available()
        return system.HasFocus() and not gui.IsGameUIVisible() and not gui.IsConsoleVisible()
            and not vgui.CursorVisible() and not IsValid(vgui.GetKeyboardFocus())
    end

    --- Defers private overlays until the game HUD has been captured. Client only.
    ---@param paint function # Existing HUDPaint callback that draws the private overlay without arguments.
    ---@return boolean deferred # True when the callback will run later in the same frame.
    function MODULE:DeferPrivateHUD(paint)
        if not current or not current.deferred or current.frame ~= FrameNumber() then return false end
        current.deferred[#current.deferred + 1] = paint
        return true
    end

    local function capture(job)
        if RealTime() >= job.deadline or not available() then return abort(job.id) end
        -- PostDrawHUD includes HUDPaint but precedes DrawOverlay. Never hide a menu to obtain a frame.
        local w, h = ScrW(), ScrH()
        if w > 8192 or h > 8192 or w * h > 12582912 then return abort(job.id) end
        local image = render.Capture({ format = "jpeg", quality = math.Clamp(cfg.Quality, 1, 100),
            x = 0, y = 0, w = w, h = h })
        if not image then return abort(job.id) end
        LocalPlayer():Notify(BW.NotifyType.Info, text.Captured, 8)
        if #image < 64 or #image > limit then return abort(job.id) end
        job.image, job.deadline = image, RealTime() + timeout
        if sendPart(job) then current = nil end
    end

    receive = function(bits)
        if bits < 40 or bits > (chunk + 9) * 8 or bits % 8 ~= 0 then return end
        local kind, id = net.ReadUInt(8), net.ReadUInt(32)
        if kind == REQUEST and bits == 40 then
            local now = RealTime()
            if now < (MODULE.State.nextCapture or 0) or not available() then return abort(id) end
            MODULE.State.nextCapture = now + 10
            current = { id = id, index = 1, waiting = true, deadline = now + 2 }
        elseif kind == VIEW then
            if not BW.HasAccess(LocalPlayer(), "cmd.screenshot", false) then return end
            local name, steam = net.ReadString(), net.ReadString()
            local stamp, w, h = net.ReadUInt(32), net.ReadUInt(16), net.ReadUInt(16)
            if bits ~= 120 + (#name + #steam) * 8 or w == 0 or h == 0 then return end
            current = { id = id, index = 1, parts = {}, deadline = RealTime() + timeout,
                name = name, steam = steam, stamp = stamp, width = w, height = h }
        elseif current and current.id == id then
            if kind == STOP then current = nil
            elseif kind == NEXT and current.image and bits == 48 and net.ReadUInt(8) == current.index then
                if sendPart(current) then current = nil end
            elseif kind == DATA and current.parts then
                if not readPart(current, bits) then return abort(id) end
                if not current.image then return end
                local job = current
                current = nil
                if not BW.HasAccess(LocalPlayer(), "cmd.screenshot", false) then return end
                if IsValid(viewer) then viewer:Remove() end
                viewer = vgui.Create("BWAdminScreenshot")
                --- The registered viewer owns the screenshot presentation method.
                ---@cast viewer BWAdminScreenshotViewer
                viewer:Display(job)
            end
        end
    end

    start = function(mod)
        mod:Hook("PreDrawHUD", function()
            if not current or not current.waiting or render.GetRenderTarget() then return end
            current.frame, current.deferred = FrameNumber(), {}
        end)
        mod:Hook("HUDShouldDraw", function(_, name)
            if name == "CHudChat" and current and current.waiting then return false end
        end)
        mod:Hook("PostDrawHUD", function()
            if not current or not current.waiting or current.frame ~= FrameNumber() or render.GetRenderTarget() then return end
            local deferred = current.deferred
            current.waiting, current.deferred = nil, nil
            capture(current)
            if #deferred == 0 then return end
            cam.Start2D()
            for _, paint in ipairs(deferred) do paint() end
            cam.End2D()
        end)
        mod:Timer("Expire", 1, 0, function()
            if current and RealTime() >= current.deadline then abort(current.id) end
            if IsValid(viewer) and not BW.HasAccess(LocalPlayer(), "cmd.screenshot", false) then viewer:Remove() end
        end)
    end

    stop = function()
        if IsValid(viewer) then viewer:Remove() end
        current, viewer = nil, nil
    end
end

--- Starts the private game view transfer service on this realm. Shared. Returns nothing.
function MODULE:Init()
    local settings = BW.Config.Admin
    local override = settings.Commands.screenshot
    if not settings.Enabled or override and override.Enabled == false then return end
    cfg = settings.Screenshot
    text = SERVER and BW.TextKeys.Admin.Screenshot or BW.Config.Text.Admin.Screenshot
    channel = cfg.Message
    start(self)
    receiver = receive
    if SERVER then
        ---@type BWRequestStats # Only validated screenshot transfers qualify as service traffic.
        local stats = assert(BW.Loader.Modules.requeststats)
        receiver = stats:Watch(channel, receive)
    end
    net.Receive(channel, receiver)
end

--- Releases partially transferred images and the private receiver. Shared. Returns nothing.
function MODULE:Shutdown()
    if not channel then return end
    if net.Receivers[channel:lower()] == receiver then net.Receivers[channel:lower()] = nil end
    stop()
    channel = nil
end
