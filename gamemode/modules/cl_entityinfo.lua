---@class BWEntityInfo : BWModule # Camera-facing owner labels and optional status rows for targeted objects.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Entity Info"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "cppi", "renderbudget", "bigint" }

---@type BWRenderBudget # Shared client visibility, detail and sampling preferences.
local budget
---@type BWBigInt # Shares the shop's compact decimal formatting with health readouts.
local big

local heart = Material("icon16/heart.png")
local star = Material("icon16/star.png", "smooth")
local clock = Material("icon16/clock.png", "smooth")
local lock = Material("icon16/lock.png", "smooth")
local tags, rows = {}, {}
local sight = { mask = MASK_VISIBLE, output = {} }
local sightFrame, sightBlocked
local lastFrame, current
local rowRevision = 0
local iconSize, iconGap = 12, 4
local starGap = 2
---@type BWCPPI # Indicates whether the built-in adapter or an external provider handles CPPI.
local cppi

---@class BWInfoRow # Per-object label cache. Optional fields below are supplied by the row reader.
---@field blocked? boolean # Whether the last machine sample lacked a required resource or destination.
---@field bonus? number # Previous cooling bonus in percent.
---@field radius? number # Previous effective range in Source units.
---@field burning? boolean # Whether the last printer sample was on fire.
---@field empty? boolean # Whether the last printer sample had run out of paper.
---@field config? table # Configuration instance used for the last reading.
---@field upgradeConfig? table # Upgrade settings used for the cached price.
---@field cashConfig? table # Configuration used to format loose cash.
---@field cashDigits? string # Exact cash digits before formatting.
---@field currency? string # Currency symbol for the cached amount.
---@field amount? string|number # Display amount or exact production cost.
---@field chance? number # Special booster chance in percent.
---@field seconds? number # Remaining whole seconds on a timed reading.
---@field duration? number # Full production cycle in seconds.
---@field name? string # Localized item or production label.
---@field powered? boolean # Last sampled device power state.
---@field rate? string|number|BWPrinterLevel # Production rate or printer level used for the last sample.
---@field countdown? string # Formatted explosive timer.
---@field price? string|number # Base price for the last upgrade quote.
---@field cost? string # Formatted cost of the next upgrade.
---@field capacity? number|string # Storage limit used by this reading.
---@field count? integer # Stored case count or weapon ammunition.
---@field digits? string # Unformatted storage balance.
---@field class? string # Last weapon class used for name lookup.
---@field weapon? string # Localized weapon name.
---@field value? string # Right-aligned reading, omitted for a plain text row.
---@field color? Color # Label tint, white by default.
---@field valueColor? Color # Optional independent tint for the right-aligned reading, white by default.
---@field saleDeadline? number # Server time in seconds when the item is scheduled for sale.
---@field level? integer # Filled stars, omitted for objects without upgrades.
---@field max? integer # Total number of stars when a level is present.
---@field levelText? string # Level shown instead of stars when icons are disabled.
---@field action? string # Right-aligned upgrade label and price, absent at maximum level.

--- Adds or replaces a row below the owner and health line. Client only. Returns nothing.
--- Depend on entityinfo, register in Init and pass nil as the reader in Shutdown.
---@param id string # Stable row key owned by the registering module.
---@param read? fun(ent: Entity, row: BWInfoRow): string?, IMaterial?, number? # Updates the object's cache and returns text, optional Silk icon and optional fill from 0 to 1. Nil text hides the row.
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

-- A scripted entity can supply its own row alongside rows registered by modules.
local function readEntity(ent, row)
    if ent.GetBWInfo then return ent:GetBWInfo(row, MODULE) end
end

local function readAccessLock(ent)
    if ent.IsBWBase and ent:GetNWBool("bw_AccessLock", false) then
        return BW.Config.Text.EntityInfo.AccessLock, lock
    end
end

-- Keep the countdown separate so an expiring entity can still show its own contents.
local function readAutoSale(ent, row)
    if not ent.IsBWBase then return end
    local deadline = ent:GetNWFloat("bw_SellAt", 0)
    if deadline <= 0 then return end
    local seconds = math.max(0, math.ceil(deadline - CurTime()))
    row.saleDeadline = deadline
    local text = BW.Config.Text.EntityInfo
    local brewed = ent.IsBWBooster and ent:GetNWBool("bw_Brewed", false)
    if row.seconds ~= seconds or row.config ~= BW.Config or row.brewed ~= brewed then
        row.seconds, row.config, row.brewed = seconds, BW.Config, brewed
        row.value = string.Interpolate(brewed and text.ExpiresIn or text.SaleTime, row)
    end
    return brewed and ent.PrintName or text.AutoSale, clock
end

--- Synchronizes the model and timer with the server deadline even when the label is hidden. Client only.
---@param deadline number # Absolute game time of the automatic sale in seconds.
---@return number strength # Warning intensity from zero to one, zero outside the final five seconds.
function MODULE:AutoSalePulse(deadline)
    local remaining = deadline - CurTime()
    if remaining <= 0 or remaining > 5 then return 0 end
    if budget.Values.Motion < 2 then return 1 end
    return 0.5 - 0.5 * math.cos(remaining * 2 * math.pi)
end

local saleTint = {}
local function saleColor(deadline)
    local pulse = MODULE:AutoSalePulse(deadline)
    if pulse <= 0 then return end
    local white, red = BW.Config.Palette.White, BW.Config.Palette.Red
    saleTint.r = math.Round(Lerp(pulse, white.r, red.r))
    saleTint.g = math.Round(Lerp(pulse, white.g, red.g))
    saleTint.b = math.Round(Lerp(pulse, white.b, red.b))
    return saleTint
end

--- Fits exact cash amounts in an info row, using HUD notation for very large sums. Client only. Returns nothing.
---@param row BWInfoRow # Per-object row that owns the formatted cash value.
---@param digits string # Nonnegative decimal digits from a bank or a physical pickup.
function MODULE:CashValue(row, digits)
    if row.cashConfig == BW.Config and row.cashDigits == digits then return end
    row.cashConfig, row.cashDigits = BW.Config, digits
    local economy = BW.Config.Economy
    row.currency = economy.Currency
    row.amount = #digits <= 9 and string.Comma(digits, economy.Separator) or big.Compact(digits)
    row.value = string.Interpolate(BW.Config.Text.Storage.Balance, row)
end

--- Resolves the same localized weapon name inside and outside a bin. Client only.
---@param class string # Weapon class supplied by a case or the server-side bin snapshot.
---@return string label # Engine translation, scripted name or class if neither is available.
function MODULE:WeaponName(class)
    local name = language.GetPhrase(class)
    if name ~= class then return name end
    local def = weapons.GetStored(class) or list.GetEntry("Weapon", class)
    name = def and def.PrintName
    if not name or name == "" or name == "<MISSING SWEP PRINT NAME>" then return class end
    return name:sub(1, 1) == "#" and language.GetPhrase(name) or name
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
        local t = (tag.updated - value.started) / (value.pulse or duration)
        if t >= 1 then
            value.from = value.target
        else
            -- Easing out on each torch pulse would slow the bar between consecutive hits.
            if not value.pulse then t = t * (2 - t) end
            shown = value.from + (value.target - value.from) * t
        end
    end
    if target ~= value.target then
        value.from, value.target, value.started = shown, target, tag.updated
        if key == "health" then
            value.pulse = tag.torch and math.min(duration, BW.Config.Blowtorch.Interval) or nil
        end
    end
    return shown
end

local function measureHealth(ent, tag, font)
    local health, maxHealth = ent:Health(), ent:GetMaxHealth()
    if health <= 0 or maxHealth <= 1 or ent.IsBWWorldPickup then
        tag.values.health, tag.values.maxHealth, tag.torchHP = nil, nil, nil
        return
    end
    local torch = tag.torch
    if torch and IsValid(torch) and torch.GetTorchProp and torch:GetTorchProp() == ent then
        local pulse = torch:GetTorchPropTime()
        if pulse ~= tag.torchTime then
            tag.torchTime, tag.torchHP = pulse, torch:GetTorchPropHealth()
        end
    end
    -- Release the override as soon as the prop catches up. A missed update must never pin the label.
    if tag.torchHP then
        if health == tag.torchHP or CurTime() - tag.torchTime >= 1 then
            tag.torchHP = nil
        else
            health = tag.torchHP
        end
    end
    local shown = MODULE:DisplayValue(ent, "health", health)
    local maximum = MODULE:DisplayValue(ent, "maxHealth", maxHealth)
    health, maxHealth = math.floor(shown + 0.5), math.floor(maximum + 0.5)
    local template = BW.Config.Text.EntityInfo.Health
    if tag.hp ~= health or tag.maxHP ~= maxHealth or tag.config ~= BW.Config or tag.healthFont ~= font then
        tag.hp, tag.maxHP = health, maxHealth
        tag.health, tag.maxHealth = big.Compact(health), big.Compact(maxHealth)
        tag.readout = string.Interpolate(template, tag)
        tag.healthFont, tag.healthWidth = font, surface.GetTextSize(tag.readout)
    end
    return math.Clamp(shown / maximum, 0, 1)
end

--- Resolves the same owner used by prop protection, independent of temporary physics holders. Client only.
---@param ent BWExternalProp # Target object, optionally served by an external CPPI implementation.
---@param tag table # Display cache for this object only.
---@return string name # Current nickname, last known nickname or the world label.
---@return boolean offline # True only for a retained owner who has disconnected.
local function ownerName(ent, tag)
    local world = BW.Config.Text.EntityInfo.World
    tag.displayOwner, tag.anonymous = nil, false
    if ent.IsBWWorldPickup or ent:CreatedByMap() then return world, false end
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
    if fill then tag.title = BW.MenuUI.Fit(tag.title, font, settings.BarWidth - reserved) end
    tag.width, tag.height = surface.GetTextSize(tag.title)
end

local function shadowed(text, x, y, alpha, color)
    local black = BW.Config.Palette.Black
    color = color or BW.Config.Palette.White
    -- Fade the shadow faster so it cannot gray out the small white glyphs during transitions.
    if budget.Values.Outline > 0 then
        local shadowAlpha = math.floor(alpha * (alpha / 255) * 0.65)
        surface.SetTextColor(black.r, black.g, black.b, shadowAlpha)
        surface.SetTextPos(x + 1, y + 1)
        surface.DrawText(text)
    end
    surface.SetTextColor(color.r, color.g, color.b, alpha)
    surface.SetTextPos(x, y)
    surface.DrawText(text)
end

local function rect(color, alpha, x, y, width, height)
    surface.SetDrawColor(color.r, color.g, color.b, alpha)
    surface.DrawRect(x, y, width, height)
end

local function drawIcon(icon, x, y, alpha, color)
    surface.SetMaterial(icon)
    surface.SetDrawColor(color.r, color.g, color.b, alpha)
    surface.DrawTexturedRect(x, y, iconSize, iconSize)
end

local function drawLevel(row, x, y, alpha, height)
    local palette = BW.Config.Palette
    if budget.Values.Icons < 2 then
        shadowed(row.levelText, x, y, alpha, palette.Amber)
        return
    end
    local top = y + math.floor((height - iconSize) / 2)
    for i = 1, row.max do
        drawIcon(star, x, top, alpha, i <= row.level and palette.White or palette.Gray600)
        x = x + iconSize + starGap
    end
end

local function drawRow(text, icon, fill, x, y, alpha, textHeight, row, width)
    local palette, settings = BW.Config.Palette, BW.Config.EntityInfo
    local height = settings.BarHeight
    width = width or settings.BarWidth
    if icon then
        drawIcon(icon, x, y + math.floor((textHeight - iconSize) / 2), alpha, palette.White)
        x = x + iconSize + iconGap
    end
    shadowed(text, x, y, alpha, row and row.color)
    if row and row.value then
        local right = width / 2 - row.valueWidth
        if row.inline then
            drawLevel(row, width / 2 - row.levelWidth, y, alpha, textHeight)
            right = x + row.textWidth + 2 * iconGap
        end
        shadowed(row.value, right, y, alpha, row.saleDeadline and saleColor(row.saleDeadline) or row.valueColor)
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
    if row and row.level and not row.inline then
        y = y + 3
        drawLevel(row, -width / 2, y, alpha, textHeight)
        if row.action then
            if row.levelWidth + iconGap + row.actionWidth > width then y = y + textHeight + 2 end
            shadowed(row.action, width / 2 - row.actionWidth, y, alpha)
        end
        y = y + textHeight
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
        -- Loose pickups have no health bar. Keep the owner, divider and contents together above the model.
        width = tag.detail >= 2 and tag.contentWidth or tag.width
        local top = -math.floor(height / 2) - (tag.detail >= 2 and tag.contentHeight or 0)
        shadowed(tag.title, -math.floor(tag.width / 2), top, alpha)
        if tag.detail == 0 then return end
        local x, line = -math.floor(width / 2), top + height + 2
        rect(palette.White, math.floor(220 * tag.alpha), x, line, width, 1)
        rect(palette.Black, math.floor(200 * tag.alpha), x, line + 1, width, 1)
        y = line + 5
    end
    if tag.detail < 2 then return end
    for i = 1, #rows do
        local row = tag.rows[i]
        if row.text and row.text ~= "" then
            local icon = budget.Values.Icons == 2 and row.icon or nil
            y = drawRow(row.text, icon, row.fill, -width / 2, y, alpha, height, row, width)
        end
    end
end

local function viewer()
    local ply = LocalPlayer()
    if not IsValid(ply) or not ply:Alive() or ply:GetViewEntity() ~= ply then return end
    local menu = BW.Loader.Modules.escapemenu
    --- The optional pause menu temporarily replaces the playing camera.
    ---@cast menu BWEscapeMenu, +nil
    if not (menu and menu:IsOpen()) then return ply end
end

local charges = {}
local chargeFrame, aimedCharge, chargePoint

local function trackCharge(_, ent)
    if ent.BWInfoTrace then charges[ent] = true end
end

-- Parenting makes C4 non-solid. Test only the visible part of the eye ray, once for both the halo and label.
local function chargeTarget(hit)
    if not next(charges) then return end
    local frame = FrameNumber()
    if chargeFrame ~= frame then
        chargeFrame, aimedCharge, chargePoint = frame, nil, nil
        local start, delta = hit.StartPos, hit.HitPos - hit.StartPos
        for ent in pairs(charges) do
            if IsValid(ent) and not ent:IsDormant() and not ent:GetNoDraw() then
                local mins, maxs = ent:GetModelBounds()
                local point = util.IntersectRayWithOBB(start, delta, ent:GetPos(), ent:GetAngles(), mins, maxs)
                if point then
                    aimedCharge, chargePoint = ent, point
                    delta = point - start
                end
            end
        end
    end
    return aimedCharge, chargePoint
end

local function target(ply, range)
    local hit = ply:GetEyeTrace()
    if hit.StartSolid then return end
    local ent, point = chargeTarget(hit)
    if not ent then
        if not hit.Hit or hit.HitWorld then return end
        ent, point = hit.Entity, hit.HitPos
    end
    if not ent or not IsValid(ent) or ent:IsPlayer()
        or ent:IsWorld() or ent:IsDormant() or ent:GetNoDraw() then return end
    -- Neither ownership labels nor the shared aim halo should give away a decoy.
    if ent.HideBWInfo then return end
    if not point or point:DistToSqr(ply:GetShootPos()) > range * range then return end
    -- The displaced camera can be behind cover even when the weapon has a clear shot.
    if BW.ThirdPerson and BW.ThirdPerson.Active then
        -- Share this check between labels and outlines, just like the engine's per-frame eye trace.
        local frame = FrameNumber()
        if sightFrame ~= frame then
            sight.filter, sight.start, sight.endpos = ply, BW.ThirdPerson.ViewOrigin, point
            local block = util.TraceLine(sight) or sight.output
            sightBlocked = block.StartSolid or (block.Hit and block.Entity ~= ent)
            sightFrame = frame
        end
        if sightBlocked then return end
    end
    return ent
end

--- Resolves the current aim independently of label visibility, hold time and fades. Client only.
---@param range number # Maximum distance to the hit surface in Source units.
---@return Entity? ent # Visible object under the crosshair, or nil outside the playing view or range.
function MODULE:GetTarget(range)
    local ply = viewer()
    if ply then return target(ply, range) end
end

local function measureRow(row, font)
    local width = BW.Config.EntityInfo.BarWidth
    local icons = budget.Values.Icons == 2
    local inset = icons and row.icon and iconSize + iconGap or 0
    row.valueWidth = row.value and surface.GetTextSize(row.value) or 0
    row.text = BW.MenuUI.Fit(row.text, font, width - inset - row.valueWidth - iconGap)
    row.inset = inset
    row.inline = false
    if not row.level then return end

    row.levelWidth = icons and row.max * (iconSize + starGap) - starGap or surface.GetTextSize(row.levelText)
    if row.action then
        row.actionWidth = surface.GetTextSize(row.action)
    elseif row.value then
        -- Reclaim the last line at maximum level only when the reading and all stars fit.
        row.textWidth = surface.GetTextSize(row.text)
        row.inline = inset + row.textWidth + row.valueWidth + row.levelWidth + 3 * iconGap <= width
    end
end

local function sample(ent, tag, refresh)
    local font = BW.Loader.Fonts.NameTag[1].EntityInfo
    local previousWidth = tag.healthWidth
    surface.SetFont(font)
    tag.fill = measureHealth(ent, tag, font)
    if refresh or previousWidth ~= tag.healthWidth then measureName(ent, tag, font, tag.fill) end
    if not refresh then return end
    tag.rowRevision = rowRevision
    if tag.detail < 2 then return end
    tag.contentWidth, tag.contentHeight = tag.width, 0
    -- Crossfading objects can have different update deadlines. Never share sampled data between them.
    for i, reader in ipairs(rows) do
        local row = tag.rows[i]
        if not row or row.reader ~= reader.read then
            row = { reader = reader.read }
            tag.rows[i] = row
        end
        row.text, row.icon, row.fill = reader.read(ent, row)
        if row.text then measureRow(row, font) end
        if not tag.fill and row.text and row.text ~= "" then
            local gap = row.value and 3 * iconGap or 0
            local needed = row.inset + surface.GetTextSize(row.text) + gap + row.valueWidth
            local width = BW.Config.EntityInfo.BarWidth
            -- Center on whole pixels so the divider, icon and right edge of the value align.
            local span = math.max(tag.contentWidth, row.level and width or math.min(width, needed))
            tag.contentWidth = math.ceil(span / 2) * 2
            tag.contentHeight = tag.contentHeight + tag.height + 6 + (row.fill and BW.Config.EntityInfo.BarHeight or 0)
        end
    end
end

local function discard(ent)
    tags[ent] = nil
    if current == ent then current = nil end
end

local function drawTag(ply, ent, tag, angles, scale)
    local pos
    if ent.BWInfoHeight then
        pos = ent:GetPos() + ent:GetUp() * ent.BWInfoHeight
    else
        pos = ent:LocalToWorld(ent:OBBCenter())
        local height = ent:OBBMaxs().z - ent:OBBMins().z
        if height < 25 then pos.z = pos.z + height / 2 + 5 end
    end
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
    -- The timer is the charge's only reading, including on the minimal interface preset.
    local detail = ent.BWInfoTrace and tag.aimed and 2 or budget:Detail(distance, budget.Values.InfoRange, tag.aimed)
    local refresh = budget:Due(tag, detail)
    if refresh then
        local weapon = tag.aimed and ply:GetActiveWeapon()
        tag.torch = weapon and IsValid(weapon) and weapon.GetTorchProp and weapon or nil
    end
    -- Only the current torch target needs frame-by-frame HP between regular row samples.
    if refresh or (tag.aimed and tag.torch and tag.fill) then sample(ent, tag, refresh) end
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
    local ply, settings = viewer(), BW.Config.EntityInfo
    if not settings.Enabled or budget.Values.InfoRange <= 0 or settings.Scale <= 0 or not ply then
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
    big = assert(BW.Loader.Modules.bigint)
    self:SetRow("entity", readEntity)
    self:SetRow("accesslock", readAccessLock)
    self:SetRow("autosale", readAutoSale)
    for _, ent in ents.Iterator() do trackCharge(self, ent) end
    self:Hook("NetworkEntityCreated", trackCharge)
    self:Hook("PostDrawTranslucentRenderables", renderTags)
    self:Hook("EntityRemoved", function(_, ent)
        charges[ent] = nil
        discard(ent)
    end)
end
