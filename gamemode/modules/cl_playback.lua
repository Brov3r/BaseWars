---@class BWPlayback : BWModule # Manages local sound channels and hidden browser panels for nearby devices.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Nearby Media"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "media" }

local devices, active = {}, {}
local volume, media, preview
local requestedTV, requestUntil
local face, angle = Vector(6.08, -27.865, 35.222), Angle(0, 90, 90)
local screen = Material("icon16/television.png", "smooth")
local cross = Material("icon16/cross.png", "smooth")

local function release(state)
    if IsValid(state.sound) then state.sound:Stop() end
    if IsValid(state.panel) then state.panel:Remove() end
    if IsValid(state.frame) then state.frame:Remove() end
    state.sound, state.panel, state.frame, state.popup = nil, nil, nil, nil
end

local function stop(ent)
    local state = active[ent]
    if not state then return end
    active[ent] = nil
    release(state)
end

local function closeWatchWindow(state)
    if not IsValid(state.frame) then return end
    -- Keep the live browser in its original parent and only hide the surrounding controls.
    state.frame:SetPaintedManually(true)
    state.frame:SetMouseInputEnabled(false)
    state.frame:SetKeyboardInputEnabled(false)
    if IsValid(state.panel) then
        state.panel:SetMouseInputEnabled(false)
        state.panel:RunJavascript("if(window.bwFrame)window.bwFrame(true)")
    end
    state.popup, state.nextFrame = false, nil
    state.deadline = RealTime() + 30
end

--- Opens the current viewer's YouTube page without changing shared playback. Client only.
---@param ent BWMediaDevice # Television targeted by the use button.
---@return boolean opened # False when there is no interactive page for the current video.
function MODULE:OpenWatch(ent)
    local state = active[ent]
    if not state or not state.watch or not IsValid(state.panel) or not IsValid(state.frame) or not IsValid(ent) then return false end
    if ent:GetMediaURL() ~= state.url or ent:GetMediaStart() ~= state.start then return false end
    if state.popup then return true end
    state.popup = true
    state.frame:SetPaintedManually(false)
    state.panel:SetMouseInputEnabled(true)
    state.frame:MakePopup()
    return true
end

local function createWatchWindow(state)
    -- This only exposes the viewer's own browser. It never requests shared controls or changes the TV.
    local ui, c, text = BW.MenuUI, BW.Config.Colors.Menu, BW.Config.Text.Media
    local fonts = BW.Loader.Fonts.Menu[4]
    local width, height = math.min(ScrW() - 24, 1024), math.min(ScrH() - 102, 512)
    local hint = ui.Fit(text.WatchHint, fonts.Small, width - 32)
    local popup = vgui.Create("EditablePanel")
    state.frame = popup
    popup:SetSize(width, height + 78)
    popup:Center()
    popup:SetPaintedManually(true)
    popup:SetKeyboardInputEnabled(false)
    popup:SetMouseInputEnabled(false)
    popup.Paint = function(_, w, h)
        ui.Rect(c.Header, 0, 0, w, h)
        ui.Caption(text.WatchTitle, fonts.Name, 16, 21, BW.Config.Colors.Text)
        ui.Caption(hint, fonts.Small, 16, h - 18, c.Muted)
    end
    local exit = ui.Button(popup)
    ui.Place(exit, 1, width - 42, 0, 42, 42)
    exit:SetTooltip(BW.Config.Text.Menu.Close)
    exit.Paint = function(btn, w, h)
        if btn:IsHovered() then ui.Rect(c.Hover, 0, 0, w, h) end
        ui.Icon(cross, 13, h / 2, 16)
        return true
    end
    exit.DoClick = function() closeWatchWindow(state) end
    popup.OnKeyCodePressed = function(_, key)
        if key == KEY_ESCAPE then closeWatchWindow(state) end
    end
    local panel = state.panel
    panel:SetParent(popup)
    panel:SetPos(0, 42)
    panel:SetSize(width, height)
    panel:SetPaintedManually(false)
end

local function updateRadio(ent, state)
    local soundChannel = state.sound
    if not IsValid(soundChannel) then
        state.status = "Failed"
        return release(state)
    end
    -- A listener joining an ongoing broadcast starts at the live edge, regardless of the radio's age.
    local elapsed = math.max(0, CurTime() - state.start)
    local duration = state.live and 0 or soundChannel:GetLength()
    if duration > 0 and elapsed >= duration then
        state.status = "Ended"
        return release(state)
    end
    soundChannel:SetPos(ent:WorldSpaceCenter())
    soundChannel:SetVolume(state.level / 100)
    -- An online file can only seek into data that BASS has already buffered.
    if duration > 0 and not soundChannel:IsBlockStreamed() and elapsed <= soundChannel:GetBufferedTime()
        and math.abs(soundChannel:GetTime() - elapsed) > 0.75 then
        soundChannel:SetTime(elapsed)
    end
    if state.status == "Loading" then
        soundChannel:Play()
        state.status = "Playing"
    elseif soundChannel:GetState() == GMOD_CHANNEL_STOPPED then
        state.status = state.live and "Failed" or "Ended"
        release(state)
    end
end

local function startRadio(ent, state)
    local flags = state.live and "3d mono noplay" or "3d mono noplay noblock"
    sound.PlayURL(state.url, flags, function(channel, code)
        -- Callbacks may arrive after removal, replacement, leaving range or a module refresh.
        if active[ent] ~= state or not IsValid(ent) or ent:IsDormant() or state.status ~= "Loading"
            or ent:GetMediaURL() ~= state.url or ent:GetMediaStart() ~= state.start then
            if IsValid(channel) then channel:Stop() end
            return
        end
        if not IsValid(channel) then
            state.status = "Failed"
            BW.Log.warn("[Nearby Media]", "Radio stream rejected", code)
            return
        end
        state.sound = channel
        channel:Set3DFadeDistance(180, BW.Config.Media.Radius)
        updateRadio(ent, state)
    end)
end

---@class BWVideoPanel : DHTML # Offscreen player with a restricted set of local playback events.
---@field ConsoleMessage fun(self: BWVideoPanel, message: string) # Accepts status codes from the embedded player.
---@field OnDocumentReady fun(self: BWVideoPanel, url: string) # Initializes the watch page once its DOM is available.
---@field OnFinishLoadingDocument fun(self: BWVideoPanel, url: string) # Rechecks a player loaded after the first DOM event.

local function openWatchPage(panel, state, id, elapsed)
    createWatchWindow(state)
    -- Only the validated ID reaches the URL. The regular page handles the initial position itself.
    local target = "https://www.youtube.com/watch?v=" .. id
    local function ready(view, url)
        if not IsValid(view) or state.panel ~= view or not url or url == "about:blank" then return end
        if url:match("^https://consent%.youtube%.com/") then
            state.status = "Loading"
            return
        end
        if not url:match("^https://www%.youtube%.com/watch%?") or media:Parse("tv", url) ~= state.url then
            state.status = "Blocked"
            return
        end
        -- Run on DOM readiness even while YouTube is still loading secondary resources.
        view:RunJavascript([[(function(){
            if(window.top!==window) return;
            if(window.bwWatch){window.bwWatch();return}
            var id="]] .. id .. [[", level=]] .. state.level .. [[, started=false;
            function selected(){
                return location.origin==="https://www.youtube.com" && location.pathname==="/watch"
                    && new URLSearchParams(location.search).get("v")===id;
            }
            if(!selected()) return;
            window.bwWatch=check;
            function media(){return document.querySelector("#movie_player video") || document.querySelector("video.html5-main-video")}
            var lastFrame="";
            window.bwFrame=function(center){
                var video=media();
                if(!video || !selected()) return;
                if(center===true) video.scrollIntoView({block:"center",inline:"nearest"});
                var r=video.getBoundingClientRect();
                if(r.width<32 || r.height<32 || r.right<=0 || r.bottom<=0 || r.left>=innerWidth || r.top>=innerHeight) return;
                var bounds=[Math.max(0,Math.round(r.left)),Math.max(0,Math.round(r.top)),
                    Math.min(innerWidth,Math.round(r.right)),Math.min(innerHeight,Math.round(r.bottom))].join(",");
                if(bounds!==lastFrame){lastFrame=bounds;console.log("bw-frame-"+bounds)}
            };
            window.addEventListener("resize",window.bwFrame);
            window.gain=function(v){
                level=v;
                var video=media();
                if(video) video.volume=level/100;
            };
            function check(event){
                var video=media();
                if(!video || (event && event.target!==video)) return;
                if(!selected()){console.log("bw-ended");return}
                if(video.error){console.log("bw-failed");return}
                window.bwFrame();
                if(video.ended){
                    var player=document.getElementById("movie_player");
                    if(!player || !player.classList.contains("ad-showing")) console.log("bw-ended");
                    return;
                }
                video.volume=level/100;
                if(video.paused && video.readyState>=2){
                    var request=video.play();
                    if(request && request.catch) request.catch(function(e){
                        if(e.name==="NotAllowedError") console.log("bw-blocked");
                    });
                }else if(!started && !video.paused && video.readyState>=2){
                    started=true;
                    if(window.ResizeObserver) new ResizeObserver(window.bwFrame).observe(video);
                    document.removeEventListener("timeupdate",check,true);
                    console.log("bw-playing");
                }
            }
            ["loadedmetadata","canplay","playing","ended","error"].forEach(function(name){
                document.addEventListener(name,check,true);
            });
            document.addEventListener("timeupdate",check,true);
            check();
        })();]])
    end
    panel.OnDocumentReady = ready
    panel.OnFinishLoadingDocument = ready
    panel:OpenURL(target .. "&t=" .. math.floor(elapsed) .. "s")
end

local function startTV(state, id)
    state.youtube = id ~= nil
    local panel = vgui.Create("DHTML")
    if not IsValid(panel) then state.status = "Failed" return end
    --- This instance interprets only the status messages below.
    ---@cast panel BWVideoPanel
    state.panel = panel
    panel:SetSize(1024, 512)
    panel:SetPaintedManually(true)
    panel:SetKeyboardInputEnabled(false)
    panel:SetMouseInputEnabled(false)
    panel:SetAllowLua(false)
    panel.ConsoleMessage = function(view, message)
        if state.panel ~= view or state.retryID then return end
        if state.status ~= "Loading" and state.status ~= "Playing" then return end
        if message == "bw-playing" then state.status = "Playing"
        elseif message == "bw-ended" then state.status = "Ended"
        elseif state.watch and type(message) == "string" and message:sub(1, 9) == "bw-frame-" and #message <= 32 then
            -- Crop the live page to its actual video rectangle without restyling the YouTube player.
            local x, y, right, bottom = message:match("^bw%-frame%-(%d+),(%d+),(%d+),(%d+)$")
            if not x then return end
            x, y, right, bottom = tonumber(x), tonumber(y), tonumber(right), tonumber(bottom)
            if right > view:GetWide() or bottom > view:GetTall() or right - x < 32 or bottom - y < 32 then return end
            state.left, state.top, state.right, state.bottom = x, y, right, bottom
        elseif message == "bw-blocked" then
            -- A viewer can still start a paused watch page manually before the loading deadline.
            state.status = state.watch and "Loading" or "Blocked"
            if state.watch then state.deadline = RealTime() + 30 end
        elseif message == "bw-yt-153" and id and not state.watch then
            -- Replace the failed embed outside its browser callback on the next proximity check.
            state.retryID = id
            state.status = "Loading"
            BW.Log.warn("[Media/CL]", "YouTube embed error 153, trying the watch page")
        elseif id and not state.watch and type(message) == "string" and message:match("^bw%-yt%-%d+$") then
            state.status = "Blocked"
            state.code = message:sub(7)
            BW.Log.warn("[Media/CL]", "YouTube player error", state.code)
        elseif message == "bw-failed" then state.status = "Failed" end
    end
    local elapsed = math.max(0, CurTime() - state.start)
    if state.watch then return openWatchPage(panel, state, id, elapsed) end
    -- Direct video links are only passed to a quoted media attribute.
    local page = [[<!doctype html><meta charset="utf-8"><style>
        body{margin:0;overflow:hidden}video,iframe{width:876px;height:512px;border:0;object-fit:contain}
        </style><body><script>var start=Date.now(),offset=]] .. elapsed .. [[,level=]] .. state.level .. [[;
        function position(){return offset+(Date.now()-start)/1000}
        function blocked(){console.log("bw-blocked")}
        function failed(){console.log("bw-failed")}
        function ended(){console.log("bw-ended")}
        function playing(){console.log("bw-playing")}
        </script>]]
    if id then
        -- Only the validated eleven-character ID is passed to the official embedded player.
        page = page .. [[<div id="player"></div><script>
            var player;
            function gain(v){level=v;if(player && player.setVolume)player.setVolume(v)}
            function onYouTubeIframeAPIReady(){
                player=new YT.Player("player",{videoId:"]] .. id .. [[",width:876,height:512,
                    playerVars:{playsinline:1,start:Math.floor(position())},
                    events:{onReady:function(e){
                        e.target.setVolume(level);
                        var duration=e.target.getDuration();
                        if(duration>0 && position()>=duration){ended();return}
                        e.target.seekTo(position(),true);
                        e.target.playVideo();
                    },onStateChange:function(e){
                        if(e.data===1)playing();
                        if(e.data===0)ended();
                    },onError:function(e){console.log("bw-yt-"+e.data)},onAutoplayBlocked:blocked}});
            }
            </script><script src="https://www.youtube.com/iframe_api" onerror="blocked()"></script>]]
    else
        page = page .. [[<video playsinline data-source="]] .. state.url:gsub("&", "&amp;") .. [["></video><script>
            var video=document.querySelector("video");
            function gain(v){level=v;video.volume=v/100}
            gain(level);
            video.onplaying=playing;
            video.onerror=failed;
            video.onended=ended;
            video.onloadedmetadata=function(){
                if(position()>=video.duration){ended();return}
                video.currentTime=position();
                var request=video.play();
                if(request && request.catch)request.catch(blocked);
            };
            video.src=video.getAttribute("data-source");
            </script>]]
    end
    panel:SetHTML(page)
end

local function update(ent, eye, radius, gain)
    if gain <= 0 or ent:IsDormant() or not ent.GetMediaURL then return stop(ent) end
    local url = ent:GetMediaURL()
    if url == "" then return stop(ent) end
    local distance = eye:Distance(ent:WorldSpaceCenter())
    if distance >= radius then return stop(ent) end
    local level = preview == ent and 0 or math.Round(gain * math.min(1, (1 - distance / radius) * 1.25) * 100)
    local start, state = ent:GetMediaStart(), active[ent]
    if not state or state.url ~= url or state.start ~= start then
        if requestedTV == ent then requestedTV = nil end
        stop(ent)
        local source, id, live = media:Parse(ent.Media, url)
        state = { url = url, start = start, live = live, level = level, status = "Loading", deadline = RealTime() + 30 }
        active[ent] = state
        if not source or source ~= url then state.status = "Invalid" return end
        if BW.Config.Debug then BW.Log.debug("[Media/CL]", ent, "loading", id and "YouTube" or ent.Media) end
        if ent.Media == "tv" then startTV(state, id) else startRadio(ent, state) end
        return
    end
    if state.retryID then
        local id = state.retryID
        release(state)
        state.retryID, state.watch = nil, true
        state.deadline, state.level = RealTime() + 30, level
        startTV(state, id)
        return
    end
    if state.status == "Loading" and not state.popup and RealTime() > state.deadline then state.status = "Failed" end
    if state.status ~= "Loading" and state.status ~= "Playing" then
        if state.watch and state.status ~= "Ended" and not state.code then
            state.code = "153"
            BW.Log.warn("[Media/CL]", "YouTube watch page unavailable after embed error 153", state.status)
        end
        if state.panel or state.sound then release(state) end
        return
    end
    if state.sound then
        state.level = level
        updateRadio(ent, state)
    elseif IsValid(state.panel) and state.level ~= level then
        state.level = level
        state.panel:QueueJavascript("if(window.gain)gain(" .. level .. ")")
    end
end

local function track(_, ent)
    -- NetworkEntityCreated can fire before the derived entity has inherited its Lua fields.
    local class = ent:GetClass()
    if class == "bw_radio" or class == "bw_tv" then devices[ent] = true end
end

local function forget(_, ent)
    devices[ent] = nil
    stop(ent)
end

local function sample()
    local ply = LocalPlayer()
    if not IsValid(ply) then return end
    local eye, radius, gain = ply:EyePos(), BW.Config.Media.Radius, volume:GetFloat()
    if requestedTV and (gain <= 0 or RealTime() >= requestUntil) then requestedTV = nil end
    for ent in pairs(devices) do
        if IsValid(ent) then update(ent, eye, radius, gain) else forget(nil, ent) end
    end
end

--- Silences the local copy of the television while browsing videos. Client only. Returns nothing.
---@param ent BWMediaDevice? # Television being previewed, or nil to restore distance-based volume.
function MODULE:SetPreview(ent)
    preview = ent
end

--- Shows immediate feedback while the selected video is awaiting server confirmation. Client only. Returns nothing.
---@param ent BWMediaDevice # Television targeted by the local Play on TV button.
function MODULE:AwaitVideo(ent)
    if volume:GetFloat() <= 0 then return end
    -- A rejected request leaves the previous source unchanged, so bound the local indication.
    requestedTV, requestUntil = ent, RealTime() + 2
end

--- Draws the same animated loading indicator in the picker and on the TV. Client only. Returns nothing.
---@param label string # Localized description of the media being opened.
---@param fonts table # Menu font set and scale for the current drawing surface.
---@param x number # Horizontal center in local pixels.
---@param y number # Vertical center in local pixels.
function MODULE:DrawLoading(label, fonts, x, y)
    local ui, c, s = BW.MenuUI, BW.Config.Colors.Menu, fonts.Scale
    local offset = math.cos(RealTime() * 4) * 90 * s
    ui.Caption(label, fonts.Name, x, y - 16 * s, BW.Config.Colors.Text, TEXT_ALIGN_CENTER)
    ui.Rect(c.RowBorder, x - 120 * s, y + 16 * s, 240 * s, 4 * s)
    ui.Rect(c.Accent, x - 30 * s + offset, y + 16 * s, 60 * s, 4 * s)
end

--- Reads the local player state for the equipment label or menu. Client only.
---@param ent BWMediaDevice # Radio or television being inspected.
---@return string label # Localized status, including unsupported sources and disabled playback.
function MODULE:Status(ent)
    local text, state = BW.Config.Text.Media, active[ent]
    if volume:GetFloat() <= 0 then return text.Disabled end
    if not ent.GetMediaURL or ent:GetMediaURL() == "" then return text.Off end
    if not state then return text.Loading end
    if state.live and state.status == "Playing" then return text.Live end
    if state.watch and state.status == "Loading" then return text.WatchLoading end
    if state.code then return string.Interpolate(text.YouTubeError, state) end
    return text[state.status]
end

--- Places video on the 55.82 by 32.63 unit screen facing local positive X. Client only. Returns nothing.
---@param ent BWMediaDevice # Television currently being drawn.
function MODULE:DrawScreen(ent)
    local pos, eye = ent:LocalToWorld(face), EyePos()
    if eye:DistToSqr(pos) > BW.Config.Media.Radius ^ 2 or (eye - pos):Dot(ent:GetForward()) <= 0 then return end
    local state = active[ent]
    local waiting = requestedTV == ent
    local material
    -- The watch page may already contain video or a consent dialog before the first playing event.
    if not waiting and state and IsValid(state.panel) and (state.status == "Playing" or state.watch and state.status == "Loading") then
        if not state.popup and (state.nextFrame or 0) <= RealTime() then
            state.panel:UpdateHTMLTexture()
            state.nextFrame = RealTime() + 1 / 30
        end
        material = state.panel:GetHTMLMaterial()
    end
    local ui, colors = BW.MenuUI, BW.Config.Colors
    local fonts, text = BW.Loader.Fonts.Menu[6], BW.Config.Text.Media
    local loading = waiting or state and (state.status == "Loading" or state.status == "Playing" and not material)
    cam.Start3D2D(pos, ent:LocalToWorldAngles(angle), 55.82 / 876)
        ui.Rect(loading and not material and colors.Menu.Background or BW.Config.Palette.Black, 0, 0, 876, 512)
        if material then
            surface.SetMaterial(material)
            surface.SetDrawColor(BW.Config.Palette.White)
            if state.watch then
                local x, y = state.left or 0, state.top or 0
                local right, bottom = state.right or state.panel:GetWide(), state.bottom or state.panel:GetTall()
                local scale = math.min(876 / (right - x), 512 / (bottom - y))
                local w, h = (right - x) * scale, (bottom - y) * scale
                local tw, th = material:Width(), material:Height()
                if tw > 0 and th > 0 then
                    surface.DrawTexturedRectUV((876 - w) / 2, (512 - h) / 2, w, h, x / tw, y / th, right / tw, bottom / th)
                end
            else
                surface.DrawTexturedRectUV(0, 0, 876, 512, 0, 0, 876 / 1024, 1)
            end
        elseif loading then
            self:DrawLoading((waiting or state.youtube) and text.WatchLoading or text.Loading, fonts, 438, 256)
            if not waiting and state.watch then
                ui.Caption(text.WatchInput, fonts.Small, 438, 334, colors.TextMuted, TEXT_ALIGN_CENTER)
            end
        else
            local blocked = state and state.code == "153"
            ui.Icon(screen, 422, 196, 32)
            ui.Caption(blocked and text.MissingReferrer or self:Status(ent), fonts.Title, 438, 256, colors.Text, TEXT_ALIGN_CENTER)
            local controls = state and state.watch and text.WatchInput or text.Controls
            ui.Caption(blocked and text.DirectHint or controls, fonts.Small, 438, 304, colors.TextMuted, TEXT_ALIGN_CENTER)
        end
        if material and loading then
            -- Keep the page visible if YouTube needs the viewer to interact before playback.
            ui.Rect(colors.Menu.Header, 0, 416, 876, 96)
            self:DrawLoading(text.WatchLoading, fonts, 210, 464)
            ui.Caption(text.WatchInput, fonts.Small, 624, 464, colors.Text, TEXT_ALIGN_CENTER)
        end
    cam.End3D2D()
end

--- Indexes existing and newly transmitted devices without per-frame world scans. Client only. Returns nothing.
function MODULE:Init()
    media = BW.Loader.Modules.media
    volume = GetConVar("bw_media_volume") or CreateClientConVar("bw_media_volume", "0.5", true, false, BW.Config.Text.Media.Volume, 0, 1)
    for _, ent in ipairs(ents.FindByClass("bw_radio")) do track(self, ent) end
    for _, ent in ipairs(ents.FindByClass("bw_tv")) do track(self, ent) end
    self:Hook("NetworkEntityCreated", track)
    self:Hook("EntityRemoved", forget)
    self:Timer("Distance", 0.2, 0, sample)
end

--- Invalidates outstanding downloads and removes all local players on refresh. Client only. Returns nothing.
function MODULE:Shutdown()
    for ent in pairs(active) do stop(ent) end
    preview, requestedTV = nil, nil
    devices = {}
end
