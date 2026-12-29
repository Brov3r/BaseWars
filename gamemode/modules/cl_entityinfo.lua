---@class BWEntityInfo : BWModule # Camera-facing owner labels and optional status rows for targeted objects.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Entity Info"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "cppi" }

local heart = Material("icon16/heart.png")
local tags, rows = {}, {}
local sight = { mask = MASK_VISIBLE, output = {} }
local lastFrame, current, loseTime
local iconSize, iconGap = 12, 4
---@type BWCPPI # Indicates whether the built-in adapter or an external provider handles CPPI.
local cppi

--- Adds or replaces a row below the owner and health line. Client only. Returns nothing.
--- Depend on entityinfo, register in Init and pass nil as the reader in Shutdown.
---@param id string # Stable row key owned by the registering module.
---@param read? fun(ent: Entity): string?, IMaterial?, number? # Returns localized text, an optional Silk icon and optional bar fill from 0 to 1. Nil text hides the row.
function MODULE:SetRow(id, read)
    for i, row in ipairs(rows) do
        if row.id == id then
            if read then row.read = read else table.remove(rows, i) end
            return
        end
    end
    if read then rows[#rows + 1] = { id = id, read = read } end
end

local function measureHealth(ent, tag, font)
    local health, maxHealth = ent:Health(), ent:GetMaxHealth()
    if health <= 0 or maxHealth <= 1 then return end
    local template = BW.Config.Text.EntityInfo.Health
    if tag.health ~= health or tag.maxHealth ~= maxHealth or tag.template ~= template or tag.healthFont ~= font then
        tag.health, tag.maxHealth, tag.template = health, maxHealth, template
        tag.readout = string.Interpolate(template, tag)
        tag.healthFont, tag.healthWidth = font, surface.GetTextSize(tag.readout)
    end
    return health / maxHealth
end

--- Resolves the same owner used by prop protection, independent of temporary physics holders. Client only.
---@param ent BWExternalProp # Target object, optionally served by an external CPPI implementation.
---@param tag table # Display cache for this object only.
---@return string name # Current nickname, last known nickname or the world label.
---@return boolean offline # True only for a retained owner who has disconnected.
local function ownerName(ent, tag)
    local world = BW.Config.Text.EntityInfo.World
    if ent:CreatedByMap() then return world, false end
    if not cppi.Installed and BW.Config.CPPI.UseExternal and ent.CPPIGetOwner then
        local owner = ent:CPPIGetOwner()
        if owner and IsValid(owner) and owner:IsPlayer() then return owner:Nick(), false end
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
    if IsValid(owner) then
        --- A successful SteamID64 lookup yields a player instead of the false sentinel.
        ---@cast owner Player
        return owner:Nick(), false
    end
    return BW.Config.Text.HUD.Loading, false
end

local function measureName(ent, tag, font, fill)
    local name, offline = ownerName(ent, tag)
    local settings, text = BW.Config.EntityInfo, BW.Config.Text.EntityInfo
    local reserved = fill and tag.healthWidth + iconSize + iconGap * 2 or 0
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
    local shadowAlpha = math.floor(alpha * (alpha / 255) * 0.65)
    surface.SetTextColor(black.r, black.g, black.b, shadowAlpha)
    surface.SetTextPos(x + 1, y + 1)
    surface.DrawText(text)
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
        local filled = math.floor(width * math.Clamp(fill, 0, 1) + 0.5)
        if filled > 0 then rect(palette.White, alpha, -width / 2, y, filled, height) end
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
        local x = width / 2 - iconSize - iconGap - tag.healthWidth
        y = drawRow(tag.readout, heart, fill, x, top, alpha, height)
    else
        local x, top = -math.floor(tag.width / 2), -math.floor(height / 2)
        shadowed(tag.title, x, top, alpha)
        local line = top + height + 2
        rect(palette.White, math.floor(220 * tag.alpha), x, line, tag.width, 1)
        rect(palette.Black, math.floor(200 * tag.alpha), x, line + 1, tag.width, 1)
        y = line + 5
    end
    for _, row in ipairs(rows) do
        if row.text and row.text ~= "" then
            y = drawRow(row.text, row.icon, row.fill, -width / 2, y, alpha, height)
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

local function drawTag(ent, tag, angles, scale)
    local font = BW.Loader.Fonts.NameTag[1].EntityInfo
    surface.SetFont(font)
    local fill = measureHealth(ent, tag, font)
    measureName(ent, tag, font, fill)
    -- Run other modules' readers before changing the depth buffer or pushing a camera matrix.
    for _, row in ipairs(rows) do row.text, row.icon, row.fill = row.read(ent) end
    local pos = ent:LocalToWorld(ent:OBBCenter())
    local height = ent:OBBMaxs().z - ent:OBBMins().z
    if height < 25 then pos.z = pos.z + height / 2 + 5 end
    cam.Start3D2D(pos, angles, scale)
        cam.IgnoreZ(true)
        drawLines(tag, fill)
        cam.IgnoreZ(false)
    cam.End3D2D()
end

local function updateTags(ply, settings)
    local aimed, now = target(ply, settings.MaxDist), RealTime()
    if aimed then
        current, loseTime = aimed, now + settings.HoldTime
        if not tags[aimed] then tags[aimed] = { alpha = 0, updated = now } end
    elseif current and now >= loseTime then
        current = nil
    end
    -- Only the last target gets a grace period. A switch immediately crossfades the two labels.
    for ent, tag in pairs(tags) do
        local step = settings.FadeTime > 0 and (now - tag.updated) / settings.FadeTime or 1
        tag.updated = now
        tag.alpha = math.Approach(tag.alpha, ent == current and 1 or 0, step)
        if (tag.alpha <= 0 and ent ~= current) or not IsValid(ent) or ent:IsDormant() or ent:GetNoDraw() then
            tags[ent] = nil
        end
    end
end

local function renderTags(_, depth, skybox, sky3D)
    if depth or sky3D or (skybox and sky3D == nil) then return end
    local ply, settings = LocalPlayer(), BW.Config.EntityInfo
    local menu = BW.Loader.Modules.escapemenu
    --- The optional pause menu temporarily replaces the playing camera.
    ---@cast menu BWEscapeMenu, +nil
    if not settings.Enabled or settings.MaxDist <= 0 or settings.Scale <= 0 or not IsValid(ply)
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
        if ent ~= current and tag.alpha > 0.01 then drawTag(ent, tag, angles, settings.Scale) end
    end
    local active = tags[current]
    if active and active.alpha > 0.01 then drawTag(current, active, angles, settings.Scale) end
end

--- Renders only targeted or fading objects and drops removed entities immediately. Client only. Returns nothing.
function MODULE:Init()
    cppi = assert(BW.Loader.Modules.cppi)
    self:Hook("PostDrawTranslucentRenderables", renderTags)
    self:Hook("EntityRemoved", function(_, ent) tags[ent] = nil end)
end
