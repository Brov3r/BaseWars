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
MODULE.Dependencies = { "playerdata", "renderbudget", "reputation" }

---@type BWRenderBudget # Shares the local distance, detail and refresh preferences with object labels.
local budget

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

local function measure(line, font, value, template)
    if line.value == value and line.font == font and line.template == template then return end
    line.value, line.font, line.template = value, font, template
    if value == nil or value == "" then
        line.text, line.width = nil, 0
        return
    end
    line.text = template and string.Interpolate(template, line) or tostring(value)
    surface.SetFont(font)
    line.width, line.height = surface.GetTextSize(line.text)
end

-- Reuse the measured bounds for the outline instead of measuring each offset separately.
local function outlined(line, x, y, color)
    x, y = math.floor(x + 0.5), math.floor(y - line.height / 2 + 0.5)
    surface.SetFont(line.font)
    local mode = budget.Values.Outline
    if mode > 0 then surface.SetTextColor(BW.Config.Palette.Black) end
    if mode == 1 then
        surface.SetTextPos(x + 1, y + 1)
        surface.DrawText(line.text)
    elseif mode >= 2 then
        for dx = -1, 1 do
            for dy = -1, 1 do
                if (dx ~= 0 or dy ~= 0) and (mode == 3 or dx == 0 or dy == 0) then
                    surface.SetTextPos(x + dx, y + dy)
                    surface.DrawText(line.text)
                end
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

local function sample(ply, tag, faction)
    local style = BW.Loader.Fonts.NameTag[1]
    measure(tag.name, style.Nick, ply:Nick())
    if tag.detail < 1 then return end
    local group = faction or team.GetAllTeams()[ply:Team()]
    local label = group and group.Name
    if BW.Config.Factions.Enabled then
        label = faction and faction.Label or BW.Config.Text.Factions.Citizen
    end
    tag.teamColor = group and group.Color
    measure(tag.team, style.Team, label)
    if tag.detail < 2 then return end
    local text = BW.Config.Text.Graphics.Interface
    local plain = budget.Values.Icons < 2
    measure(tag.level, style.Stats, ply.GetLevel and ply:GetLevel(), plain and text.Level or nil)
    local karma = ply.GetKarma and ply:GetKarma()
    measure(tag.karma, style.Stats, karma, plain and text.Karma or nil)
    local reputation = BW.Loader.Modules.reputation
    tag.karmaColor = karma and BW.Config.Colors.Reputation[reputation:Level(karma).ID]
    tag.wanted = karma and reputation:Bounty(karma, ply:IsBot())
end

local function drawLines(tag)
    local white = BW.Config.Palette.White
    local name, group = tag.name, tag.team
    if name.text then outlined(name, -name.width / 2, -10, white) end
    if tag.detail < 1 then return end
    if group.text then outlined(group, -group.width / 2, 15, tag.teamColor or white) end
    if tag.detail < 2 then return end

    -- Public fields arrive separately. Center only the values already received.
    local level, karma = tag.level, tag.karma
    local y = group.text and 34 or 15
    local icons = budget.Values.Icons == 2
    local inset = icons and statSize + statGap or 0
    local levelWidth = level.text and level.width + inset or 0
    local karmaWidth = karma.text and karma.width + inset or 0
    local gap = level.text and karma.text and 12 or 0
    local x = -(levelWidth + gap + karmaWidth) / 2
    if level.text then
        if icons then icon(levelIcon, x, y, statSize) end
        outlined(level, x + inset, y, white)
        x = x + levelWidth + gap
    end
    if karma.text then
        if icons then
            local badge = karma.value > 0 and karmaUp or karma.value < 0 and karmaDown or karmaNeutral
            if tag.wanted then badge = BW.Loader.Modules.reputation.WantedIcon end
            icon(badge, x, y, statSize)
        end
        outlined(karma, x + inset, y, tag.karmaColor or white)
    end
end

--- Draws one tag in the current camera view without touching the player's entity. Client only. Returns nothing.
---@param _ BWNameTag # Active module supplied by the loader.
---@param ply BWNameTagPlayer # Player model just rendered by the engine.
---@param flags integer # Studio render flags used to skip depth and shadow passes.
local function drawTag(_, ply, flags)
    local settings = BW.Config.NameTag
    local limit = budget.Values.NameRange
    if not settings.Enabled or limit <= 0 or bit.band(flags or 0, depthPasses) ~= 0 then return end
    -- Drawing the tag during the halo's second model pass would outline the text and icons too.
    if halo.RenderedEntity() == ply then return end
    local viewer = LocalPlayer()
    if not IsValid(ply) or not IsValid(viewer) or ply == viewer or not ply:Alive() or ply:IsDormant() then return end
    if BW.IsHidden(ply) or ply:GetNoDraw() or ply:GetNWBool("BW_IsInvis") then return end

    local origin = ply:GetPos()
    local distance = EyePos():DistToSqr(origin)
    local tag = tags[ply]
    if distance >= limit * limit then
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

    local eligible, aimed = budget:NameSlot(viewer, ply, tag)
    if not eligible then return end
    local pos = anchor(ply, tag, origin)
    if not budget:ShowName(viewer, ply, tag, pos, aimed) then return end

    local motion = budget.Values.Motion
    local fade = math.Clamp(settings.FadeDist, 0, limit) * motion / 3
    local target = fade > 0 and math.min(1, (limit - math.sqrt(distance)) / fade) or 1
    if tag.alpha and fade > 0 and settings.FadeSpeed > 0 then
        target = Lerp(1 - math.exp(-FrameTime() * settings.FadeSpeed * 3 / motion), tag.alpha, target)
    end
    tag.alpha = target
    if target < 1 / 255 then return end

    local detail = budget:Detail(distance, limit, aimed)
    if budget:Due(tag, detail) then sample(ply, tag, faction) end

    local ang = EyeAngles()
    ang:RotateAroundAxis(ang:Up(), -90)
    ang:RotateAroundAxis(ang:Forward(), 90)
    cam.Start3D2D(pos, ang, settings.Scale)
        local alpha = surface.GetAlphaMultiplier()
        surface.SetAlphaMultiplier(alpha * target)
        drawLines(tag)
        surface.SetAlphaMultiplier(alpha)
    cam.End3D2D()
end

--- Replaces the stock target ID only while overhead labels are enabled. Client only. Returns nothing.
function MODULE:Init()
    budget = assert(BW.Loader.Modules.renderbudget)
    self:Hook("HUDDrawTargetID", function()
        if BW.Config.NameTag.Enabled then return false end
    end)
    self:Hook("PostPlayerDraw", drawTag)
    self:Hook("EntityRemoved", function(_, ent) tags[ent] = nil end)
end
