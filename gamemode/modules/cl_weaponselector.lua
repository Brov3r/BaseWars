---@class BWWeaponSelector : BWModule # Handles local slot navigation and the transient weapon list.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Weapon Selector"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "hud" }

local hud, menu
local round = math.Round
local fastSwitch = GetConVar("hud_fastswitch")
local directions = { invnext = 1, invprev = -1 }
local slots = { slot0 = 9, slot10 = 9 }
for i = 1, 9 do slots["slot" .. i] = i - 1 end

local function canSelect(ply)
    local settings = BW.Config.HUD
    if not settings.Enabled or not settings.WeaponSelector.Enabled or not fastSwitch then return false end
    if not IsValid(ply) or not ply:Alive() or ply:InVehicle() or ply:IsDrivingEntity() then return false end
    if ply:GetObserverMode() ~= OBS_MODE_NONE or ply:IsTyping() then return false end
    return not gui.IsGameUIVisible() and not vgui.CursorVisible()
end

local function owns(ply, weapon)
    return IsValid(weapon) and weapon:GetOwner() == ply
end

local function stillOpen(ply, now)
    if not menu then return false end
    if now >= menu.expires or not canSelect(ply) or not owns(ply, menu.weapon)
        or menu.fast ~= fastSwitch:GetBool() or menu.style ~= (hud.style or BW.Loader.Fonts.HUD[1])
        or (not menu.closing and not menu.fast and menu.active ~= ply:GetActiveWeapon()) then
        menu = nil
        return false
    end
    return true
end

-- Reuse the current opacity when a click or a new scroll reverses a fade.
local function visibility(now)
    local duration = BW.Config.HUD.AnimTime
    if duration <= 0 then return 1 end
    return math.Clamp(math.min(now - menu.opened, menu.expires - now) / duration, 0, 1)
end

local function before(a, b)
    if a.slot ~= b.slot then return a.slot < b.slot end
    if a.position ~= b.position then return a.position < b.position end
    return a.weapon:GetClass() < b.weapon:GetClass()
end

-- Build one ordered inventory per navigation event. Rapid wheel inputs can arrive
-- before the engine has applied the previous input.SelectWeapon request.
local function choose(ply, current, step, slot)
    local items, tabs = {}, {}
    for _, weapon in ipairs(ply:GetWeapons()) do
        if owns(ply, weapon) then
            items[#items + 1] = { weapon = weapon, slot = weapon:GetSlot(), position = weapon:GetSlotPos() }
        end
    end
    if #items == 0 then return end
    table.sort(items, before)

    local index, target, tab
    for i, item in ipairs(items) do
        if not tab or tab.slot ~= item.slot then
            local number = item.slot + 1
            tab = { slot = item.slot, key = tostring(number == 10 and 0 or number), first = i, index = #tabs + 1 }
            tabs[tab.index] = tab
            if item.slot == slot then target = tab end
        end
        tab.last, item.tab = i, tab
        if item.weapon == current then index = i end
    end

    if step then
        index = index and (index - 1 + step) % #items + 1 or (step > 0 and 1 or #items)
    elseif target then
        index = index and items[index].tab == target and index < target.last and index + 1 or target.first
    else
        return
    end

    local item = items[index]
    return { items = items, tabs = tabs, tab = item.tab, index = index, weapon = item.weapon }
end

local function weaponName(weapon, class)
    -- Stock weapons can return uppercase display text even when the class has a localized name.
    local translated = language.GetPhrase(class)
    if translated ~= class then return translated end

    local name = weapon:GetPrintName()
    if not name or name == "" or name == "<MISSING SWEP PRINT NAME>" then return class end
    if name:sub(1, 1) == "#" then return language.GetPhrase(name) end
    return name
end

local function prepareRow(item, ply, style, limit)
    local weapon = item.weapon
    local class = weapon:GetClass()
    local ammoType = weapon:GetPrimaryAmmoType()
    local ammoWidth = 0
    if weapon.DrawAmmo ~= false and ammoType >= 0 and class ~= "weapon_physgun" and class ~= "weapon_physcannon" then
        item.clip, item.reserve = weapon:Clip1(), ply:GetAmmoCount(ammoType)
        item.ammo = item.clip < 0 and tostring(item.reserve) or string.Interpolate(BW.Config.Text.Weapons.Ammo, item)
        ammoWidth = surface.GetTextSize(item.ammo) + round(12 * style.Scale)
    end
    item.name = weaponName(weapon, class)
    local width = surface.GetTextSize(item.name) + ammoWidth
    if width <= limit then return width end
    item.name = BW.MenuUI.Fit(item.name, style.Weapon, limit - ammoWidth)
    return limit
end

local function layout(choice, ply)
    local style = hud.style or BW.Loader.Fonts.HUD[1]
    local s, tab, count = style.Scale, choice.tab, #choice.tabs
    local margin, gap = round(BW.Config.HUD.Margin * s), round(4 * s)
    local available = ScrW() - 2 * margin
    local width = math.min(round(46 * s), math.floor((available + gap) / count) - gap)
    local start = round((ScrW() - count * (width + gap) + gap) / 2)
    choice.style, choice.top, choice.gap = style, margin, gap
    choice.start, choice.width, choice.height = start, width, round(28 * s)
    choice.targetCenter = start + (tab.index - 1) * (width + gap) + width / 2
    choice.center = menu and menu.center or choice.targetCenter

    -- Scroll long slots around the selection without covering the crosshair.
    choice.rowHeight, choice.padding = round(27 * s), round(3 * s)
    local room = ScrH() * 0.44 - margin - choice.height - gap - 2 * choice.padding
    local rows = math.min(tab.last - tab.first + 1, math.max(1, math.floor(room / choice.rowHeight)))
    choice.first = math.Clamp(choice.index - math.floor(rows / 2), tab.first, tab.last - rows + 1)
    choice.last = choice.first + rows - 1
    choice.targetRow = choice.index - choice.first
    choice.row = menu and menu.tab.slot == tab.slot and math.min(menu.row, rows - 1) or choice.targetRow

    -- Give translated names room beside the ammunition without widening the slot keys.
    local inset = round(24 * s)
    local limit = math.min(round(244 * s), available) - inset
    choice.listWidth = math.min(round(184 * s), available)
    surface.SetFont(style.Weapon)
    for i = choice.first, choice.last do
        local used = prepareRow(choice.items[i], ply, style, limit)
        choice.listWidth = math.max(choice.listWidth, used + inset)
    end
end

local function playSound(ply, confirmed)
    local settings = BW.Config.HUD.WeaponSelector
    local path = settings[confirmed and "SelectSound" or "MoveSound"]
    if not path or path == "" or settings.SoundVolume <= 0 then return end
    ply:EmitSound(path, SNDLVL_NONE, 100, settings.SoundVolume)
end

local function onBind(_, ply, bind, pressed)
    if not pressed then return end
    -- Give compound binds and the engine's previous-weapon history full control.
    if bind == "lastinv" or bind:find(";", 1, true) then
        menu = nil
        return
    end

    if menu and not menu.closing and (bind == "+attack" or bind == "+attack2") then
        local now = RealTime()
        if not stillOpen(ply, now) then return end
        -- Release the input immediately, even while the final frame fades away.
        menu.closing = true
        menu.expires = now + visibility(now) * BW.Config.HUD.AnimTime
        if menu.fast then return end
        if bind == "+attack" then
            input.SelectWeapon(menu.weapon)
            playSound(ply, true)
        end
        return true
    end

    local step, slot = directions[bind], slots[bind]
    if not step and not slot then return end
    if not canSelect(ply) then return end
    local active = ply:GetActiveWeapon()
    -- The physics gun needs the original wheel commands to adjust grab distance.
    if step and IsValid(active) and active:GetClass() == "weapon_physgun" and ply:KeyDown(IN_ATTACK) then return end

    local now, fast = RealTime(), fastSwitch:GetBool()
    local current = stillOpen(ply, now) and not menu.closing and menu.weapon or active
    local choice = choose(ply, current, step, slot)
    if not choice then return end

    local settings = BW.Config.HUD.WeaponSelector
    choice.fast, choice.active = fast, active
    choice.expires = now + (fast and settings.FastDuration or settings.Duration)
    choice.opened = menu and now - visibility(now) * BW.Config.HUD.AnimTime or now
    layout(choice, ply)
    menu = choice
    if fast then input.SelectWeapon(choice.weapon) end
    if choice.weapon ~= current then playSound(ply, fast) end
    return true
end

local function drawTabs(y)
    local colors, style = BW.Config.Colors, menu.style
    local x, w, h = menu.start, menu.width, menu.height
    local s, line = style.Scale, round(2 * style.Scale)
    for _, tab in ipairs(menu.tabs) do
        local selected = tab == menu.tab
        draw.RoundedBox(round(5 * s), x, y, w, h, colors.WeaponSelector.Panel)
        BW.MenuUI.Caption(tab.key, style.Weapon, x + w / 2, y + h / 2,
            selected and BW.Config.Palette.White or colors.TextMuted, TEXT_ALIGN_CENTER)
        x = x + w + menu.gap
    end
    local underline = round(w * 0.4)
    surface.SetDrawColor(colors.Accent)
    surface.DrawRect(round(menu.center - underline / 2), y + h - line, underline, line)
end

local function drawList(y, active)
    local colors, style = BW.Config.Colors, menu.style
    local s, w = style.Scale, menu.listWidth
    local x = math.Clamp(round(menu.center - w / 2), menu.top, ScrW() - menu.top - w)
    local h, pad = menu.rowHeight, menu.padding
    local rows = menu.last - menu.first + 1
    draw.RoundedBox(round(5 * s), x, y, w, rows * h + 2 * pad, colors.WeaponSelector.Panel)

    local top = y + pad
    local highlight = top + round(menu.row * h)
    draw.RoundedBox(round(3 * s), x + pad, highlight, w - 2 * pad, h, colors.WeaponSelector.Highlight)
    surface.SetDrawColor(colors.Accent)
    surface.DrawRect(x + pad, round(highlight + h / 2 - 6 * s), round(2 * s), round(12 * s))

    for i = menu.first, menu.last do
        local item, middle = menu.items[i], top + h / 2
        local tint = item.weapon == active and colors.Text or colors.TextMuted
        if i == menu.index then tint = BW.Config.Palette.White end
        BW.MenuUI.Caption(item.name, style.Weapon, x + 12 * s, middle, tint)
        if item.ammo then
            BW.MenuUI.Caption(item.ammo, style.Weapon, x + w - 12 * s, middle, colors.TextMuted, TEXT_ALIGN_RIGHT)
        end
        top = top + h
    end
end

local function paint()
    if not menu then return end
    local now, ply = RealTime(), LocalPlayer()
    if not stillOpen(ply, now) then return end
    local duration = BW.Config.HUD.AnimTime
    local step = duration > 0 and 1 - math.exp(-RealFrameTime() * 3.5 / duration) or 1
    menu.center = Lerp(step, menu.center, menu.targetCenter)
    menu.row = Lerp(step, menu.row, menu.targetRow)
    local t = visibility(now)
    local fade = t * t * (3 - 2 * t)
    local y = menu.top - round((1 - fade) * 8 * menu.style.Scale)
    local previous = surface.GetAlphaMultiplier()
    surface.SetAlphaMultiplier(previous * fade)
    drawTabs(y)
    drawList(y + menu.height + menu.gap, ply:GetActiveWeapon())
    surface.SetAlphaMultiplier(previous)
end

--- Installs local weapon navigation and renders it even while using the camera. Client only. Returns nothing.
function MODULE:Init()
    hud, menu = BW.Loader.Modules.hud, nil
    self:Hook("PlayerBindPress", onBind)
    self:Hook("HUDShouldDraw", function(_, name)
        if name == "CHudWeaponSelection" and menu and not menu.closing then return false end
    end)
    -- The camera suppresses HUDPaint, but players still need to switch away from it.
    self:Hook("DrawOverlay", paint)
    self:Hook("OnScreenSizeChanged", function() menu = nil end)
end
