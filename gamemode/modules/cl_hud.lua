---@class BWHUDPlayer : Player # Local player with the private readers installed by playerdata.
---@field GetMoney fun(self: BWHUDPlayer): number|string|nil # Exact balance or nil before synchronization.
---@field GetKarma fun(self: BWHUDPlayer): number|nil # Signed reputation or nil before synchronization.
---@field GetLevel fun(self: BWHUDPlayer): number|nil # Current level or nil before synchronization.
---@field GetExp fun(self: BWHUDPlayer): number|nil # Experience earned this level or nil before synchronization.
---@field GetFaction? fun(self: BWHUDPlayer): BWFaction? # Current membership when the faction module is active.

---@class BWHUD : BWModule # Draws the local profile, vitals and active weapon's ammunition.
---@field avatar? BWHexAvatar # Manually painted portrait created on the first enabled layout.
---@field ammoY? number # Top of the ammunition display in pixels, absent until the HUD is first enabled.
---@field allyTop? number # Top edge of the highest visible ally row in pixels, absent when the roster is hidden.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "HUD"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "playerdata", "bigint" }

local hidden = {
    CHudHealth = true,
    CHudBattery = true,
    CHudAmmo = true,
    CHudSecondaryAmmo = true
}

local levelIcon = Material("icon16/award_star_gold_3.png")
local karmaUp = Material("icon16/thumb_up.png")
local karmaDown = Material("icon16/thumb_down.png")
local karmaNeutral = Material("icon16/heart.png")

local function pixels(value, scale)
    return math.floor(value * scale + 0.5)
end

local function layout(hud)
    local settings = BW.Config.HUD
    if not settings.Enabled then
        hud.config = nil
        return
    end

    -- A config refresh can enable the HUD after the module has already started.
    local avatar = hud.avatar
    if not IsValid(avatar) then
        avatar = vgui.Create("BWHexAvatar")
        avatar:SetPaintedManually(true)
        hud.avatar = avatar
    end
    local w, h = ScrW(), ScrH()
    local dim = settings.Dimensions
    local styles = BW.Loader.Fonts.HUD
    local target = math.min(w / 1280, h / 1080)
    local style = styles[1]
    for i = 2, #styles do
        if math.abs(styles[i].Scale - target) < math.abs(style.Scale - target) then style = styles[i] end
    end

    local scale = style.Scale
    local margin = pixels(settings.Margin, scale)
    local size = pixels(dim.Avatar, scale)
    local top = h - margin - size
    hud.config, hud.fonts, hud.style = BW.Config, styles, style
    hud.x, hud.y = margin * 2 + size, top + pixels(5, scale)
    hud.available = math.max(1, w - hud.x - margin)
    hud.armorWidth = math.min(hud.available, pixels(dim.ArmorBarW, scale))
    hud.healthWidth = math.min(hud.available, pixels(dim.HealthBarW, scale))
    hud.armorHeight, hud.healthHeight = pixels(dim.ArmorBarH, scale), pixels(dim.HealthBarH, scale)
    hud.armorY = hud.y + pixels(26, scale)
    hud.healthY = hud.armorY + hud.armorHeight + pixels(4, scale)
    hud.statsY = hud.healthY + hud.healthHeight + pixels(6, scale)
    hud.iconSize, hud.gap = pixels(dim.IconSize, scale), pixels(4, scale)
    hud.shadow, hud.smallShadow = pixels(2, scale), pixels(1, scale)
    hud.ammoX, hud.ammoY = w - margin, h - pixels(90, scale)
    hud.reserveY = hud.ammoY + pixels(32, scale)
    hud.allyWidth = pixels(dim.AllyRowW, scale)
    hud.allyHeight = pixels(dim.AllyRowH, scale)
    hud.allyLeft = hud.ammoX - hud.allyWidth
    hud.allyBarWidth = hud.allyWidth - 4 * hud.gap
    hud.allyArmorHeight = pixels(4, scale)
    hud.allyHealthHeight = pixels(6, scale)
    hud.allyGroup, hud.allyIDs, hud.allyRows = nil, {}, {}
    for i = 1, BW.Config.Factions.MaxMembers - 1 do hud.allyRows[i] = {} end
    hud.balanceText, hud.levelText, hud.karmaText, hud.reserveText = nil, nil, nil, nil

    --- The registered hex avatar extends the generic VGUI panel with an experience border.
    ---@cast avatar BWHexAvatar
    avatar:SetSize(size, size)
    avatar:SetPos(margin, top)
    avatar:SetBorderWidth(pixels(dim.AvatarExpWidth, scale))
    avatar:InvalidateLayout(true)
end

local function shadowed(text, font, x, y, color, offset, align)
    draw.SimpleText(text, font, x + offset, y + offset, BW.Config.Palette.Black, align, TEXT_ALIGN_TOP)
    draw.SimpleText(text, font, x, y, color, align, TEXT_ALIGN_TOP)
end

local function icon(material, x, y, size)
    surface.SetMaterial(material)
    surface.SetDrawColor(BW.Config.Palette.White)
    surface.DrawTexturedRect(x, y, size, size)
end

local function smooth(current, target, step)
    if not current or math.abs(target - current) < 0.001 then return target end
    local value = current + (target - current) * step
    -- At large balances a fractional step can round back to the same integer forever.
    if step > 0 and value == current then return target end
    return value
end

local function bar(x, y, width, height, fraction, color)
    surface.SetDrawColor(BW.Config.Palette.Gray800)
    surface.DrawRect(x, y, width, height)
    local filled = pixels(width, fraction)
    if filled > 0 then
        surface.SetDrawColor(color)
        surface.DrawRect(x, y, filled, height)
    end
end

-- Keep synchronized BigInt strings exact and limit work on very long balances.
local function formatBalance(hud, value)
    local text = BW.Config.Text.HUD
    if value == nil then return text.Loading end
    local economy = BW.Config.Economy
    local big = BW.Loader.Modules.bigint
    --- The loader guarantees the bigint dependency is active before the first frame.
    ---@cast big BWBigInt
    local digits = big.Decimal(value)
    local parts = hud.balanceParts
    parts.currency = economy.Currency
    if #digits <= 64 then
        local first = (#digits - 1) % 3 + 1
        local groups = digits:sub(first + 1):gsub("(%d%d%d)", economy.Separator .. "%1")
        parts.amount = digits:sub(1, first) .. groups
        local formatted = string.Interpolate(text.Balance, parts)
        surface.SetFont(hud.style.Money)
        if surface.GetTextSize(formatted) <= hud.available then return formatted end
    end
    parts.first, parts.fraction, parts.exponent = digits:sub(1, 1), digits:sub(2, 4), #digits - 1
    parts.amount = string.Interpolate(text.CompactAmount, parts)
    return string.Interpolate(text.Balance, parts)
end

local function drawStatus(hud, ply, step)
    local palette, style = BW.Config.Palette, hud.style
    local level, exp = ply:GetLevel(), ply:GetExp()
    local progress = 0
    if level and level >= BW.Config.Database.Tables.Profile.Fields.Level.Max then
        progress = 1
    elseif level and exp then
        local required = BW.Config.Progression.MaxExp(level + 1)
        if required > 0 then progress = math.Clamp(exp / required, 0, 1) end
    end
    if hud.level ~= level or not hud.levelText then
        hud.level, hud.levelText = level, level and tostring(level) or BW.Config.Text.HUD.Loading
        hud.progress = nil
    end
    hud.progress = smooth(hud.progress, progress, step)
    hud.avatar:SetProgress(hud.progress)
    hud.avatar:PaintManual()

    local money = ply:GetMoney()
    -- Only animate balances that can be represented as exact Lua integers.
    if type(money) == "number" then
        hud.displayMoney = smooth(hud.displayMoney, money, step)
        money = math.floor(hud.displayMoney)
    else
        hud.displayMoney = nil
    end
    if hud.balance ~= money or not hud.balanceText then
        hud.balance, hud.balanceText = money, formatBalance(hud, money)
    end
    shadowed(hud.balanceText, style.Money, hud.x, hud.y, palette.White, hud.shadow, TEXT_ALIGN_LEFT)

    local armor = math.Clamp(ply:Armor() / math.max(1, ply:GetMaxArmor()), 0, 1)
    local health = math.Clamp(ply:Health() / math.max(1, ply:GetMaxHealth()), 0, 1)
    hud.armor = smooth(hud.armor, armor, step)
    hud.health = smooth(hud.health, health, step)
    bar(hud.x, hud.armorY, hud.armorWidth, hud.armorHeight, hud.armor, palette.Cyan)
    bar(hud.x, hud.healthY, hud.healthWidth, hud.healthHeight, hud.health, palette.White)

    local karma = ply:GetKarma()
    if hud.karma ~= karma or not hud.karmaText then
        hud.karma, hud.karmaText = karma, karma and tostring(karma) or BW.Config.Text.HUD.Loading
        hud.karmaIcon = karmaNeutral
        if karma and karma > 0 then hud.karmaIcon = karmaUp end
        if karma and karma < 0 then hud.karmaIcon = karmaDown end
        surface.SetFont(style.Stats)
        hud.karmaWidth = surface.GetTextSize(hud.karmaText)
    end

    local right = hud.x + hud.healthWidth
    local textY = hud.statsY - hud.smallShadow
    icon(levelIcon, hud.x, hud.statsY, hud.iconSize)
    shadowed(hud.levelText, style.Stats, hud.x + hud.iconSize + hud.gap, textY, palette.White, hud.smallShadow, TEXT_ALIGN_LEFT)
    icon(hud.karmaIcon, right - hud.karmaWidth - hud.gap - hud.iconSize, hud.statsY, hud.iconSize)
    shadowed(hud.karmaText, style.Stats, right, textY, palette.White, hud.smallShadow, TEXT_ALIGN_RIGHT)
end

local function drawAmmo(hud, ply, weapon, step)
    -- Avoid interpolating between the magazine sizes of unrelated weapons.
    if hud.weapon ~= weapon then
        hud.weapon, hud.clip, hud.reserve = weapon, nil, nil
    end
    if not IsValid(weapon) or weapon.DrawAmmo == false then return end
    local class = weapon:GetClass()
    if class == "weapon_physgun" or class == "weapon_physcannon" or class == "gmod_tool" then return end

    local ammoType = weapon:GetPrimaryAmmoType()
    local reserve = ammoType >= 0 and ply:GetAmmoCount(ammoType) or 0
    local clip = weapon:Clip1()
    if clip <= 0 and reserve <= 0 then
        hud.clip, hud.reserve = nil, nil
        return
    end
    if clip < 0 then clip, reserve = reserve, 0 end
    hud.clip, hud.reserve = smooth(hud.clip, clip, step), smooth(hud.reserve, reserve, step)

    local palette = BW.Config.Palette
    local rounds, spare = math.floor(hud.clip), math.floor(hud.reserve)
    local tint = palette.White
    if rounds <= BW.Config.HUD.LowAmmo then tint = palette.Orange end
    if rounds == 0 then tint = palette.Red end
    local reserveTint = spare == 0 and palette.Gray500 or palette.Gray200
    if hud.reserveParts.count ~= spare or not hud.reserveText then
        hud.reserveParts.count = spare
        hud.reserveText = string.Interpolate(BW.Config.Text.HUD.AmmoReserve, hud.reserveParts)
    end
    shadowed(tostring(rounds), hud.style.Ammo, hud.ammoX, hud.ammoY, tint, hud.shadow, TEXT_ALIGN_RIGHT)
    shadowed(hud.reserveText, hud.style.AmmoReserve, hud.ammoX, hud.reserveY, reserveTint, hud.smallShadow, TEXT_ALIGN_RIGHT)
end

-- Match the local HUD's bar order and colors. A missing first sample leaves both tracks empty.
local function drawAlly(hud, row, name, vitals, y)
    local font, gap, palette = hud.style.AmmoReserve, hud.gap, BW.Config.Palette
    if row.name ~= name then
        row.name, row.label = name, BW.MenuUI.Fit(name, font, hud.allyBarWidth)
    end
    local x = hud.allyLeft + 2 * gap
    local healthY = y + hud.allyHeight - 2 * gap - hud.allyHealthHeight
    local armorY = healthY - gap - hud.allyArmorHeight
    draw.RoundedBox(gap, hud.allyLeft, y, hud.allyWidth, hud.allyHeight, BW.Config.Colors.AllyRow)
    draw.SimpleText(row.label, font, x + hud.allyBarWidth, (y + armorY) / 2, palette.White, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
    bar(x, armorY, hud.allyBarWidth, hud.allyArmorHeight, vitals and vitals.Armor or 0, palette.Cyan)
    bar(x, healthY, hud.allyBarWidth, hud.allyHealthHeight, vitals and vitals.Health or 0, palette.White)
end

local function drawAllies(hud, ply)
    local group = ply.GetFaction and ply:GetFaction()
    local ids = hud.allyIDs
    if group ~= hud.allyGroup then
        hud.allyGroup = group
        for i = #ids, 1, -1 do
            hud.allyRows[i].player = nil
            ids[i] = nil
        end
        if group then
            local own = ply:UserID()
            for uid in pairs(group.Members) do
                if uid ~= own and #ids < #hud.allyRows then ids[#ids + 1] = uid end
            end
            table.sort(ids)
        end
    end
    if not group then return end

    local y = hud.ammoY - hud.gap * 3
    for i = #ids, 1, -1 do
        local row, uid = hud.allyRows[i], ids[i]
        if not IsValid(row.player) or row.player:UserID() ~= uid then row.player = Player(uid) end
        if IsValid(row.player) and not BW.IsHidden(row.player) then
            y = y - hud.allyHeight
            if y < 0 then break end
            drawAlly(hud, row, row.player:Nick(), group.Vitals and group.Vitals[uid], y)
            hud.allyTop = y
            y = y - hud.gap
        end
    end
end

local function visiblePlayer(hud)
    if not BW.Config.HUD.Enabled then return end
    local menu = BW.Loader.Modules.escapemenu
    --- The optional menu temporarily hides both personal and ally status.
    ---@cast menu BWEscapeMenu, +nil
    if menu and menu:IsOpen() then return end
    local ply = LocalPlayer()
    --- The playerdata dependency installs readers for private fields on the player metatable.
    ---@cast ply BWHUDPlayer
    if not IsValid(ply) or not ply:Alive() then
        hud.player = nil
        return
    end
    local weapon = ply:GetActiveWeapon()
    if IsValid(weapon) and weapon:GetClass() == "gmod_camera" then return end

    if hud.config ~= BW.Config or hud.fonts ~= BW.Loader.Fonts.HUD then layout(hud) end
    return ply, weapon
end

local function paint(hud)
    local ply, weapon = visiblePlayer(hud)
    if not ply then return end
    if hud.player ~= ply then
        hud.player, hud.weapon = ply, nil
        hud.health, hud.armor, hud.progress, hud.displayMoney = nil, nil, nil, nil
        hud.avatar:SetPlayer(ply)
    end
    local duration = BW.Config.HUD.AnimTime
    local step = duration > 0 and 1 - math.exp(-FrameTime() * 4 / duration) or 1
    drawStatus(hud, ply, step)
    drawAmmo(hud, ply, weapon, step)
end

--- Replaces only the stock vitals and ammo counters. Client only. Returns nothing.
function MODULE:Init()
    self.balanceParts, self.reserveParts = {}, {}
    layout(self)
    self:Hook("OnScreenSizeChanged", layout)
    self:Hook("HUDShouldDraw", function(_, name)
        if hidden[name] and BW.Config.HUD.Enabled then return false end
    end)
    -- Notifications keep their original HUDPaint positions and cover the roster while visible.
    self:Hook("HUDPaintBackground", function(hud)
        hud.allyTop = nil
        hud.allySetting = hud.allySetting or GetConVar("bw_faction_hud")
        if not hud.allySetting or not hud.allySetting:GetBool() then return end
        local ply = visiblePlayer(hud)
        if ply then drawAllies(hud, ply) end
    end)
    self:Hook("HUDPaint", paint)
end

--- Removes the manually painted portrait when the HUD stops or reloads. Client only. Returns nothing.
function MODULE:Shutdown()
    if self.avatar and IsValid(self.avatar) then self.avatar:Remove() end
end
