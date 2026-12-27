---@class BWNameTagPlayer : Player # Remote player with public profile readers installed by playerdata.
---@field GetLevel? fun(self: BWNameTagPlayer): integer? # Current level, unavailable until synchronized or when the field is private.
---@field GetKarma? fun(self: BWNameTagPlayer): integer? # Signed karma, unavailable until synchronized or when the field is private.
---@field GetFaction? fun(self: BWNameTagPlayer): BWFaction? # Current public faction, absent outside a group or during reload.

---@class BWNameTag : BWModule # Draws a camera-facing label above each nearby visible player.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "NameTag"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "playerdata" }

local levelIcon = Material("icon16/award_star_gold_3.png")
local karmaUp = Material("icon16/thumb_up.png")
local karmaDown = Material("icon16/thumb_down.png")
local karmaNeutral = Material("icon16/heart.png")
---@type ConVar? # Personal preference, available once the faction module has initialized.
local allyNametags
local tags = {}
local headMatrix = Matrix()
local depthPasses = bit.bor(STUDIO_SHADOWDEPTHTEXTURE, STUDIO_SSAODEPTHTEXTURE)
local statSize, statGap = 10, 3

local function anchor(ply, tag, origin)
    local model = ply:GetModel()
    if tag.model ~= model then
        tag.model = model
        tag.bone = ply:LookupBone("ValveBiped.Bip01_Head1")
    end

    if tag.bone then
        -- Reuse the current render pose without carrying a missing bone over from another model.
        headMatrix:Identity()
        ply:CopyBoneMatrix(tag.bone, headMatrix)
        local head = headMatrix:GetTranslation()
        if not head:IsZero() and head ~= origin then
            head.z = head.z + 18
            return head
        end
    end
    origin.z = origin.z + ply:OBBMaxs().z + 12
    return origin
end

local function measure(line, font, value)
    if line.value == value and line.font == font then return end
    line.value, line.font = value, font
    if value == nil or value == "" then
        line.text, line.width = nil, 0
        return
    end
    line.text = tostring(value)
    surface.SetFont(font)
    line.width, line.height = surface.GetTextSize(line.text)
end

-- Reuse the measured bounds for the outline instead of measuring each offset separately.
local function outlined(line, x, y, color)
    x, y = math.floor(x + 0.5), math.floor(y - line.height / 2 + 0.5)
    surface.SetFont(line.font)
    surface.SetTextColor(BW.Config.Palette.Black)
    for dx = -1, 1 do
        for dy = -1, 1 do
            if dx ~= 0 or dy ~= 0 then
                surface.SetTextPos(x + dx, y + dy)
                surface.DrawText(line.text)
            end
        end
    end
    surface.SetTextColor(color)
    surface.SetTextPos(x, y)
    surface.DrawText(line.text)
end

local function icon(material, x, y, size)
    surface.SetMaterial(material)
    surface.SetDrawColor(BW.Config.Palette.White)
    surface.DrawTexturedRect(math.floor(x + 0.5), y - size / 2, size, size)
end

local function drawLines(tag, teamColor)
    local white = BW.Config.Palette.White
    local name, group = tag.name, tag.team
    if name.text then outlined(name, -name.width / 2, -10, white) end
    if group.text then outlined(group, -group.width / 2, 15, teamColor or white) end

    -- Public fields arrive separately. Center only the values already received.
    local level, karma = tag.level, tag.karma
    local y = group.text and 34 or 15
    local inset = statSize + statGap
    local levelWidth = level.text and level.width + inset or 0
    local karmaWidth = karma.text and karma.width + inset or 0
    local gap = level.text and karma.text and 12 or 0
    local x = -(levelWidth + gap + karmaWidth) / 2
    if level.text then
        icon(levelIcon, x, y, statSize)
        outlined(level, x + inset, y, white)
        x = x + levelWidth + gap
    end
    if karma.text then
        local badge = karma.value > 0 and karmaUp or karma.value < 0 and karmaDown or karmaNeutral
        icon(badge, x, y, statSize)
        outlined(karma, x + inset, y, white)
    end
end

--- Draws one tag in the current camera view without touching the player's entity. Client only. Returns nothing.
---@param _ BWNameTag # Active module supplied by the loader.
---@param ply BWNameTagPlayer # Player model just rendered by the engine.
---@param flags integer # Studio render flags used to skip depth and shadow passes.
local function drawTag(_, ply, flags)
    local settings = BW.Config.NameTag
    if not settings.Enabled or bit.band(flags or 0, depthPasses) ~= 0 then return end
    -- Drawing the tag during the halo's second model pass would outline the text and icons too.
    if halo.RenderedEntity() == ply then return end
    local viewer = LocalPlayer()
    if not IsValid(ply) or not IsValid(viewer) or ply == viewer or not ply:Alive() or ply:IsDormant() then return end
    if ply:GetNoDraw() or ply:GetNWBool("BW_IsInvis") then return end

    local origin = ply:GetPos()
    local distance = EyePos():DistToSqr(origin)
    local limit = settings.MaxDist
    local tag = tags[ply]
    if limit <= 0 or distance >= limit * limit then
        if tag then tag.alpha = 0 end
        return
    end
    local faction = ply.GetFaction and ply:GetFaction()
    if faction and faction.Members[viewer:UserID()] then
        allyNametags = allyNametags or GetConVar("bw_faction_nametags")
        if allyNametags and not allyNametags:GetBool() then return end
    end
    if not tag then
        tag = { name = {}, team = {}, level = {}, karma = {} }
        tags[ply] = tag
    end

    local fade = math.Clamp(settings.FadeDist, 0, limit)
    local target = fade > 0 and math.min(1, (limit - math.sqrt(distance)) / fade) or 1
    if tag.alpha and fade > 0 and settings.FadeSpeed > 0 then
        target = Lerp(1 - math.exp(-FrameTime() * settings.FadeSpeed), tag.alpha, target)
    end
    tag.alpha = target
    if target < 1 / 255 then return end

    local style = BW.Loader.Fonts.NameTag[1]
    local group = faction or team.GetAllTeams()[ply:Team()]
    local label = group and group.Name
    if BW.Config.Factions.Enabled then
        label = faction and faction.Label or BW.Config.Text.Factions.Citizen
    end
    measure(tag.name, style.Nick, ply:Nick())
    measure(tag.team, style.Team, label)
    measure(tag.level, style.Stats, ply.GetLevel and ply:GetLevel())
    measure(tag.karma, style.Stats, ply.GetKarma and ply:GetKarma())

    local pos, ang = anchor(ply, tag, origin), EyeAngles()
    ang:RotateAroundAxis(ang:Up(), -90)
    ang:RotateAroundAxis(ang:Forward(), 90)
    cam.Start3D2D(pos, ang, settings.Scale)
        local alpha = surface.GetAlphaMultiplier()
        surface.SetAlphaMultiplier(alpha * target)
        drawLines(tag, group and group.Color)
        surface.SetAlphaMultiplier(alpha)
    cam.End3D2D()
end

--- Replaces the stock target ID only while overhead labels are enabled. Client only. Returns nothing.
function MODULE:Init()
    self:Hook("HUDDrawTargetID", function()
        if BW.Config.NameTag.Enabled then return false end
    end)
    self:Hook("PostPlayerDraw", drawTag)
    self:Hook("EntityRemoved", function(_, ent) tags[ent] = nil end)
end
