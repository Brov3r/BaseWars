--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Entity Halo"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "entityinfo", "graphics" }

---@type BWEntityInfo # Shares the label's aim and camera visibility checks.
local info
---@type BWGraphics # Supplies the player's current outline brightness.
local graphics
local lastFrame

-- Each queued halo keeps its list and color by reference until the render pass.
local function newOutline()
    return { entities = {}, color = ColorAlpha(BW.Config.Colors.EntityHalo, 255), progress = 0 }
end

local first, second = newOutline(), newOutline()

local function clear(outline)
    outline.entities[1], outline.progress = nil, 0
end

local function matches(class, settings)
    local override = settings.Classes[class]
    if override ~= nil then return override end
    for i = 1, #settings.Prefixes do
        if class:find(settings.Prefixes[i], 1, true) == 1 then return true end
    end
    return false
end

local function draw(outline, target, step, settings, strength)
    local ent = outline.entities[1]
    if not ent then return end
    local progress = math.Approach(outline.progress, ent == target and 1 or 0, step)
    if progress <= 0 or not IsValid(ent) or ent:IsDormant() or ent:GetNoDraw() then
        clear(outline)
        return
    end
    outline.progress = progress

    -- Fade additive light toward black. Lowering alpha would expose the model underneath the halo tint.
    local base, color = BW.Config.Colors.EntityHalo, outline.color
    local light = progress * progress * (3 - 2 * progress) * base.a / 255
    color.r = math.floor(base.r * light + 0.5)
    color.g = math.floor(base.g * light + 0.5)
    color.b = math.floor(base.b * light + 0.5)
    if color.r + color.g + color.b == 0 then return end
    halo.Add(outline.entities, color, settings.Blur, settings.Blur, strength, true, false)
end

local function highlight()
    local settings, strength = BW.Config.EntityHalo, graphics.Values.EntityHalo
    if not settings.Enabled or strength == 0 or settings.MaxDist <= 0 then
        clear(first)
        clear(second)
        return
    end

    local target = info:GetTarget(settings.MaxDist)
    if target and not matches(target:GetClass(), settings) then target = nil end
    if target and target ~= first.entities[1] and target ~= second.entities[1] then
        -- Keep the brighter transition when sweeping across several objects in quick succession.
        local nextOutline = first.progress <= second.progress and first or second
        nextOutline.entities[1], nextOutline.progress = target, 0
    end
    if not first.entities[1] and not second.entities[1] then return end

    local frame = FrameNumber()
    local elapsed = frame ~= lastFrame and RealFrameTime() or 0
    lastFrame = frame
    local duration = settings.FadeTime * graphics.Values.Motion / 3
    local step = duration > 0 and elapsed / duration or 1
    draw(first, target, step, settings, strength)
    draw(second, target, step, settings, strength)
end

--- Crossfades depth-tested outlines when the aim changes. Client only. Returns nothing.
function MODULE:Init()
    info = assert(BW.Loader.Modules.entityinfo)
    graphics = assert(BW.Loader.Modules.graphics)
    self:Hook("PreDrawHalos", highlight)
end
