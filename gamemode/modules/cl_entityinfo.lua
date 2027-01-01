---@class BWEntityInfo : BWModule # Camera-facing owner labels and optional status rows for targeted objects.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Entity Info"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "cppi", "renderbudget" }

---@type BWRenderBudget # Shared client visibility, detail and sampling preferences.
local budget

local heart = Material("icon16/heart.png")
local tags, rows = {}, {}
local sight = { mask = MASK_VISIBLE, output = {} }
local lastFrame, current
local rowRevision = 0
local iconSize, iconGap = 12, 4
---@type BWCPPI # Indicates whether the built-in adapter or an external provider handles CPPI.
local cppi

--- Adds or replaces a row below the owner and health line. Client only. Returns nothing.
--- Depend on entityinfo, register in Init and pass nil as the reader in Shutdown.
---@param id string # Stable row key owned by the registering module.
---@param read? fun(ent: Entity): string?, IMaterial?, number? # Returns localized text, an optional Silk icon and optional bar fill from 0 to 1. Nil text hides the row.
function MODULE:SetRow(id, read)
    rowRevision = rowRevision + 1
    for i, row in ipairs(rows) do
        if row.id == id then
            if read then row.read = read else table.remove(rows, i) end
            return
        end
    end
    if read then rows[#rows + 1] = { id = id, read = read } end
end

--- Samples a transition once on the label's clock so text and fill share the same value. Client only.
---@param ent Entity # Object whose visible label owns the transition.
---@param key string # Stable metric name unique within the label.
---@param target number # Latest unrounded value from the entity.
---@return number shown # Interpolated value, or the target on first display or with animations disabled.
function MODULE:DisplayValue(ent, key, target)
    local tag = tags[ent]
    if not tag then return target end
    local motion = budget.Values.Motion
    local duration = motion == 3 and BW.Config.HUD.AnimTime or motion == 2 and BW.Config.HUD.AnimTime * 0.5 or 0
    if duration <= 0 then
        tag.values[key] = nil
        return target
    end

    local value = tag.values[key]
    if not value then
        tag.values[key] = { from = target, target = target }
        return target
    end

    -- Sample before retargeting so consecutive hits never restart from a stale value.
    local shown = value.target
    if value.from ~= value.target then
        local t = (tag.updated - value.started) / duration
        if t >= 1 then
            value.from = value.target
        else
            shown = value.from + (value.target - value.from) * t * (2 - t)
        end
    end
    if target ~= value.target then
        value.from, value.target, value.started = shown, target, tag.updated
    end
    return shown
end

local function measureHealth(ent, tag, font)
    local health, maxHealth = ent:Health(), ent:GetMaxHealth()
    if health <= 0 or maxHealth <= 1 then
        tag.values.health, tag.values.maxHealth = nil, nil
        return
    end
    local shown = MODULE:DisplayValue(ent, "health", health)
    local maximum = MODULE:DisplayValue(ent, "maxHealth", maxHealth)
    health, maxHealth = math.floor(shown + 0.5), math.floor(maximum + 0.5)
    local template = BW.Config.Text.EntityInfo.Health
    if tag.health ~= health or tag.maxHealth ~= maxHealth or tag.template ~= template or tag.healthFont ~= font then
        tag.health, tag.maxHealth, tag.template = health, maxHealth, template
        tag.readout = string.Interpolate(template, tag)
        tag.healthFont, tag.healthWidth = font, surface.GetTextSize(tag.readout)
    end
    return shown / maximum
end

--- Resolves the same owner used by prop protection, independent of temporary physics holders. Client only.
---@param ent BWExternalProp # Target object, optionally served by an external CPPI implementation.
---@param tag table # Display cache for this object only.
---@return string name # Current nickname, last known nickname or the world label.
---@return boolean offline # True only for a retained owner who has disconnected.
local function ownerName(ent, tag)
    local world = BW.Config.Text.EntityInfo.World
    tag.displayOwner, tag.anonymous = nil, false
    if ent:CreatedByMap() then return world, false end
    if not cppi.Installed and BW.Config.CPPI.UseExternal and ent.CPPIGetOwner then
        local owner = ent:CPPIGetOwner()
        if owner and IsValid(owner) and owner:IsPlayer() then
            tag.displayOwner, tag.anonymous = owner, BW.IsHidden(owner)
            if tag.anonymous then return BW.Config.Text.Admin.Anonymous, false end
            return owner:Nick(), false
        end
    end

    local key = ent:GetNWString("bw_PropOwner", "")
    if key == "" then return world, false end
    local last = ent:GetNWString("bw_OfflineOwner", "")
    if last ~= "" then return last, true end
    -- SteamID64 lookup walks the player list. Repeat only after a transfer or a lost player.
    if tag.key ~= key or not IsValid(tag.owner) then
        local botID = tonumber(key:match("^bot:(%d+)$") or "")
        tag.key, tag.owner = key, botID and Player(botID) or player.GetBySteamID64(key)
    end
    local owner = tag.owner
    if owner and IsValid(owner) then
        --- A successful SteamID64 lookup yields a player instead of the false sentinel.
        ---@cast owner Player
        tag.displayOwner, tag.anonymous = owner, BW.IsHidden(owner)
        if tag.anonymous then return BW.Config.Text.Admin.Anonymous, false end
        return owner:Nick(), false
    end
    return BW.Config.Text.HUD.Loading, false
end

local function measureName(ent, tag, font, fill)
    local name, offline = ownerName(ent, tag)
    local settings, text = BW.Config.EntityInfo, BW.Config.Text.EntityInfo
    tag.inset = budget.Values.Icons > 0 and iconSize + iconGap or 0
    local reserved = fill and tag.healthWidth + tag.inset + iconGap or 0
    if tag.source == name and tag.offline == offline and tag.font == font
        and tag.config == BW.Config and tag.reserved == reserved then return end
    tag.source, tag.offline, tag.font, tag.config = name, offline, font, BW.Config
    tag.reserved, tag.name = reserved, ""
    -- Use one status label so the offline marker leaves room for the actual nickname.
    local template = offline and text.Offline or text.Owner
    local limit = settings.SoloNickWidth
    if fill then
        local labelWidth = surface.GetTextSize(string.Interpolate(template, tag))
        limit = math.min(settings.NickWidth, settings.BarWidth - reserved - labelWidth)
    end
    tag.name = BW.MenuUI.Fit(utf8.force((name:gsub("%c", " "))), font, limit)
    tag.title = string.Interpolate(template, tag)
    tag.width, tag.height = surface.GetTextSize(tag.title)
end

local function shadowed(text, x, y, alpha)
    local black, white = BW.Config.Palette.Black, BW.Config.Palette.White
    -- Fade the shadow faster so it cannot gray out the small white glyphs during transitions.
    if budget.Values.Outline > 0 then
        local shadowAlpha = math.floor(alpha * (alpha / 255) * 0.65)
        surface.SetTextColor(black.r, black.g, black.b, shadowAlpha)
        surface.SetTextPos(x + 1, y + 1)
        surface.DrawText(text)
    end
    surface.SetTextColor(white.r, white.g, white.b, alpha)
    surface.SetTextPos(x, y)
    surface.DrawText(text)
end

local function rect(color, alpha, x, y, width, height)
    surface.SetDrawColor(color.r, color.g, color.b, alpha)
    surface.DrawRect(x, y, width, height)
end

local function drawRow(text, icon, fill, x, y, alpha, textHeight)
    local palette, settings = BW.Config.Palette, BW.Config.EntityInfo
    local width, height = settings.BarWidth, settings.BarHeight
    shadowed(text, x, y, alpha)
    if icon then
        local white = palette.White
        surface.SetMaterial(icon)
        surface.SetDrawColor(white.r, white.g, white.b, alpha)
        surface.DrawTexturedRect(width / 2 - iconSize, y + textHeight - iconSize, iconSize, iconSize)
    end
    y = y + textHeight + 2
    if fill then
        rect(palette.Gray800, alpha, -width / 2, y, width, height)
        -- Blend the leading pixel so small battery changes still move smoothly.
        local pixels = width * math.Clamp(fill, 0, 1)
        local filled = math.floor(pixels)
        if filled > 0 then rect(palette.White, alpha, -width / 2, y, filled, height) end
        if pixels > filled then rect(palette.White, alpha * (pixels - filled), -width / 2 + filled, y, 1, height) end
        y = y + height
    end
    return y + 4
end

local function drawLines(tag, fill)
    local palette, width = BW.Config.Palette, BW.Config.EntityInfo.BarWidth
    local alpha, height = math.floor(tag.alpha * 255), tag.height
    surface.SetFont(tag.font)
    local y
    if fill then
        local top = -height - 2
        shadowed(tag.title, -width / 2, top, alpha)
        local x = width / 2 - tag.inset - tag.healthWidth
        y = drawRow(tag.readout, tag.inset > 0 and heart or nil, tag.detail > 0 and fill or nil, x, top, alpha, height)
    else
        local x, top = -math.floor(tag.width / 2), -math.floor(height / 2)
        shadowed(tag.title, x, top, alpha)
        if tag.detail == 0 then return end
        local line = top + height + 2
        rect(palette.White, math.floor(220 * tag.alpha), x, line, tag.width, 1)
        rect(palette.Black, math.floor(200 * tag.alpha), x, line + 1, tag.width, 1)
        y = line + 5
    end
    if tag.detail < 2 then return end
    for i = 1, #rows do
        local row = tag.rows[i]
        if row.text and row.text ~= "" then
            local icon = budget.Values.Icons == 2 and row.icon or nil
            y = drawRow(row.text, icon, row.fill, -width / 2, y, alpha, height)
        end
    end
end

local function target(ply, range)
    local hit = ply:GetEyeTrace()
    local ent = hit.Entity
    if not hit.Hit or hit.HitWorld or hit.StartSolid or not ent or not IsValid(ent) or ent:IsPlayer()
        or ent:IsWorld() or ent:IsDormant() or ent:GetNoDraw() then return end
    if hit.HitPos:DistToSqr(ply:GetShootPos()) > range * range then return end
    -- The displaced camera can be behind cover even when the weapon has a clear shot.
    if BW.ThirdPerson and BW.ThirdPerson.Active then
        sight.filter, sight.start, sight.endpos = ply, BW.ThirdPerson.ViewOrigin, hit.HitPos
        local block = util.TraceLine(sight) or sight.output
        if block.StartSolid or (block.Hit and block.Entity ~= ent) then return end
    end
    return ent
end

local function sample(ent, tag)
    local font = BW.Loader.Fonts.NameTag[1].EntityInfo
    surface.SetFont(font)
    tag.fill = measureHealth(ent, tag, font)
    measureName(ent, tag, font, tag.fill)
    tag.rowRevision = rowRevision
    if tag.detail < 2 then return end
    -- Crossfading objects can have different update deadlines. Never share sampled data between them.
    for i, reader in ipairs(rows) do
        local row = tag.rows[i]
        if not row then
            row = {}
            tag.rows[i] = row
        end
        row.text, row.icon, row.fill = reader.read(ent)
    end
end

local function discard(ent)
    tags[ent] = nil
    if current == ent then current = nil end
end

local function drawTag(ply, ent, tag, angles, scale)
    local pos = ent:LocalToWorld(ent:OBBCenter())
    local height = ent:OBBMaxs().z - ent:OBBMins().z
    if height < 25 then pos.z = pos.z + height / 2 + 5 end
    if not budget:OnScreen(pos) then return end
    local distance = tag.aimed and 0 or budget:Retained(ply, ent, tag, pos)
    if not distance then
        discard(ent)
        return
    end

    -- A visibility change must mask the owner's name immediately, even at the lowest data rate.
    local owner = tag.displayOwner
    if tag.rowRevision ~= rowRevision or (owner and (not IsValid(owner) or BW.IsHidden(owner) ~= tag.anonymous)) then
        tag.revision = nil
    end
    local detail = budget:Detail(distance, budget.Values.InfoRange, tag.aimed)
    if budget:Due(tag, detail) then sample(ent, tag) end
    cam.Start3D2D(pos, angles, scale)
        cam.IgnoreZ(true)
        drawLines(tag, tag.fill)
        cam.IgnoreZ(false)
    cam.End3D2D()
end

local function updateTags(ply, settings)
    local values = budget.Values
    local aimed, now = target(ply, values.InfoRange), RealTime()
    local hold = settings.HoldTime * math.max(0, values.Motion - 1) / 2
    local duration = settings.FadeTime * values.Motion / 3
    if aimed then
        local tag = tags[aimed]
        if not tag then
            tag = { alpha = 0, updated = now - FrameTime(), values = {}, rows = {} }
            tags[aimed] = tag
        end
        if not tag.aimed then tag.revision = nil end
        tag.lastAim, tag.nextSight = now, nil
        current = aimed
    elseif current and now >= tags[current].lastAim + hold then
        current = nil
    end

    local fading = 0
    local limit = BW.Config.Graphics.Interface.Fading[values.Density + 1]
    for ent, tag in pairs(tags) do
        local step = duration > 0 and (now - tag.updated) / duration or 1
        tag.updated, tag.aimed = now, ent == aimed
        tag.alpha = math.Approach(tag.alpha, ent == current and 1 or 0, step)
        if (ent ~= current and (limit == 0 or tag.alpha <= 0)) or not IsValid(ent) or ent:IsDormant() or ent:GetNoDraw() then
            discard(ent)
        elseif ent ~= current then
            fading = fading + 1
        end
    end
    -- Keep only the most recent transitions, including after a preset change.
    while fading > limit do
        local oldest
        for ent, tag in pairs(tags) do
            if ent ~= current and (not oldest or tag.lastAim < tags[oldest].lastAim) then oldest = ent end
        end
        discard(oldest)
        fading = fading - 1
    end
end

local function renderTags(_, depth, skybox, sky3D)
    if depth or sky3D or (skybox and sky3D == nil) then return end
    local ply, settings = LocalPlayer(), BW.Config.EntityInfo
    local menu = BW.Loader.Modules.escapemenu
    --- The optional pause menu temporarily replaces the playing camera.
    ---@cast menu BWEscapeMenu, +nil
    if not settings.Enabled or budget.Values.InfoRange <= 0 or settings.Scale <= 0 or not IsValid(ply)
        or not ply:Alive() or ply:GetViewEntity() ~= ply or (menu and menu:IsOpen()) then
        if next(tags) then table.Empty(tags) end
        current = nil
        return
    end

    -- Reflections can render the scene more than once in the same frame.
    local frame = FrameNumber()
    if lastFrame ~= frame then
        lastFrame = frame
        updateTags(ply, settings)
    end
    if not next(tags) then return end
    local angles = EyeAngles()
    angles:RotateAroundAxis(angles:Up(), -90)
    angles:RotateAroundAxis(angles:Forward(), 90)
    for ent, tag in pairs(tags) do
        if ent ~= current and tag.alpha > 0.01 then drawTag(ply, ent, tag, angles, settings.Scale) end
    end
    local active = tags[current]
    if active and active.alpha > 0.01 then drawTag(ply, current, active, angles, settings.Scale) end
end

--- Renders only targeted or fading objects and drops removed entities immediately. Client only. Returns nothing.
function MODULE:Init()
    cppi = assert(BW.Loader.Modules.cppi)
    budget = assert(BW.Loader.Modules.renderbudget)
    self:Hook("PostDrawTranslucentRenderables", renderTags)
    self:Hook("EntityRemoved", function(_, ent) discard(ent) end)
end
