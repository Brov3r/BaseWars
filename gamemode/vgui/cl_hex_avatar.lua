---@class BWHexAvatar : Panel # A square Steam portrait clipped to a regular hexagon with an optional progress border.
---@field Sector? table[] # Cached clockwise vertices of the shorter sector. Absent for an empty or full border.
---@field ShieldVisible? boolean # True while an equipped jammer occupies the top of the HUD portrait.
---@field ShieldRows? table[] # Cached pixel spans for the circular cutout, absent outside the HUD.
local PANEL = {}

local HALF_WIDTH = math.sqrt(3) / 2
local MASK_BIT = 0x80

--- Moves existing vertices clockwise from the top so cached sectors keep their references. Returns nothing.
---@param vertices table[] # Six reusable vertices of the hexagon.
---@param x number # Horizontal center in panel pixels.
---@param y number # Vertical center in panel pixels.
---@param radius number # Distance from the center to a corner in pixels.
local function positionHexagon(vertices, x, y, radius)
    local dx, dy = radius * HALF_WIDTH, radius / 2
    vertices[1].x, vertices[1].y = x, y - radius
    vertices[2].x, vertices[2].y = x + dx, y - dy
    vertices[3].x, vertices[3].y = x + dx, y + dy
    vertices[4].x, vertices[4].y = x, y + radius
    vertices[5].x, vertices[5].y = x - dx, y + dy
    vertices[6].x, vertices[6].y = x - dx, y - dy
end

--- Moves the progress tip linearly along the current edge. Returns nothing.
---@param panel BWHexAvatar # Laid-out avatar whose size or progress changed.
local function updateSector(panel)
    local progress = panel.Progress
    if progress == 0 or progress == 1 then
        panel.Sector = nil
        return
    end

    -- Choose the edge ending at an exact corner for the filled sector and the edge
    -- starting there for the remaining sector. This avoids duplicate vertices.
    local position = progress * 6
    local edge = progress <= 0.5 and math.ceil(position) or math.floor(position) + 1
    local a, b = panel.Outer[edge], panel.Outer[edge % 6 + 1]
    local fraction = position - (edge - 1)
    panel.Tip.x = a.x + (b.x - a.x) * fraction
    panel.Tip.y = a.y + (b.y - a.y) * fraction
    panel.Sector = panel.Sectors[edge]
end

--- Creates the portrait and allocates all polygon vertices once. Client only. Returns nothing.
function PANEL:Init()
    self:SetMouseInputEnabled(false)
    self:SetKeyboardInputEnabled(false)
    self.Avatar = vgui.Create("AvatarImage", self)
    self.Avatar:SetMouseInputEnabled(false)
    self.Avatar:SetPaintedManually(true)

    self.Progress = 0
    local center, tip = {}, {}
    local outer = { {}, {}, {}, {}, {}, {} }
    self.CenterVertex, self.Tip = center, tip
    self.Outer, self.Inner = outer, { {}, {}, {}, {}, {}, {} }

    -- Draw the shorter of the filled and empty sectors so every polygon stays convex.
    self.Sectors = {
        { center, outer[1], tip },
        { center, outer[1], outer[2], tip },
        { center, outer[1], outer[2], outer[3], tip },
        { center, tip, outer[5], outer[6], outer[1] },
        { center, tip, outer[6], outer[1] },
        { center, tip, outer[1] }
    }
end

--- Displays a player's Steam avatar. Client only. Returns nothing.
---@param ply Player # Player to display. An invalid player clears the portrait.
---@param size? number # Steam image resolution in pixels. Use 32, 64 or 184. Defaults to 184.
function PANEL:SetPlayer(ply, size)
    if not IsValid(self.Avatar) then return end
    self.Avatar:SetPlayer(IsValid(ply) and ply:IsPlayer() and ply or NULL, size or 184)
end

--- Fills the border clockwise from the top. Client only. Returns nothing.
---@param fraction number # Fraction of the perimeter to fill, clamped to 0 through 1. Invalid values reset to zero.
function PANEL:SetProgress(fraction)
    fraction = tonumber(fraction) or 0
    if fraction ~= fraction then fraction = 0 end
    fraction = math.Clamp(fraction, 0, 1)
    if fraction == self.Progress then return end

    self.Progress = fraction
    if self.LayoutWidth then updateSector(self) end
end

--- Overrides the automatic border thickness. Client only. Returns nothing.
---@param width? number # Inset in pixels at the top corner. Zero hides the border. Omit to scale with the portrait.
function PANEL:SetBorderWidth(width)
    if type(width) ~= "number" or width ~= width then width = nil end
    if width ~= nil then width = math.max(0, math.floor(width + 0.5)) end
    if self.BorderWidth == width then return end

    self.BorderWidth = width
    self.LayoutWidth = nil
    self:InvalidateLayout()
end

--- Centers a square portrait without stretching it in rectangular panels. Client only. Returns nothing.
---@param w number # Available width in pixels.
---@param h number # Available height in pixels.
function PANEL:PerformLayout(w, h)
    if self.LayoutWidth == w and self.LayoutHeight == h then return end
    if w <= 0 or h <= 0 or not IsValid(self.Avatar) then return end

    local side = math.min(w, h)
    local border = self.BorderWidth or math.max(1, math.floor(side / 12 + 0.5))
    border = math.min(border, math.floor((side - 1) / 2))
    local x, y = math.floor((w - side) / 2), math.floor((h - side) / 2)
    local cx, cy = x + side / 2, y + side / 2
    local imageSize = side - 2 * border

    self.LayoutWidth, self.LayoutHeight = w, h
    self.HasBorder = border > 0
    self.CenterVertex.x, self.CenterVertex.y = cx, cy
    positionHexagon(self.Outer, cx, cy, side / 2)
    positionHexagon(self.Inner, cx, cy, imageSize / 2)
    updateSector(self)

    self.ImageX, self.ImageY, self.ImageSize = x + border, y + border, imageSize
    self.Avatar:SetPos(self.ImageX, self.ImageY)
    self.Avatar:SetSize(imageSize, imageSize)
end

--- Cache the circular shield clearance during HUD layout. Client only. Returns nothing.
---@param x integer # Left edge of the shield in avatar-local pixels.
---@param y integer # Top edge in avatar-local pixels, possibly above the panel.
---@param size integer # Width and height of the HUD icon in pixels.
---@param gap integer # Additional transparent clearance in pixels.
function PANEL:SetShieldBounds(x, y, size, gap)
    local radius, center = size / 2 + gap, y + size / 2
    local rows = {}
    for row = math.max(0, y - gap), y + size + gap - 1 do
        local dy = row + 0.5 - center
        local half = math.sqrt(radius * radius - dy * dy)
        local left = math.Round(x + size / 2 - half)
        local last = rows[#rows]
        if last and last.x == left then
            last.h = last.h + 1
        else
            rows[#rows + 1] = { x = left, y = row, w = x * 2 + size - 2 * left, h = 1 }
        end
    end
    self.ShieldRows = rows
end

local function notch(rows)
    for i = 1, #rows do
        local row = rows[i]
        surface.DrawRect(row.x, row.y, row.w, row.h)
    end
end

--- Clips the progress border and portrait around the optional shield. Client only.
---@param w number # Current panel width in pixels.
---@param h number # Current panel height in pixels.
---@return boolean handled # Always true to suppress the default panel background.
function PANEL:Paint(w, h)
    if w <= 0 or h <= 0 or not IsValid(self.Avatar) then return true end
    if self.LayoutWidth ~= w or self.LayoutHeight ~= h then self:InvalidateLayout(true) end

    local config = BW.Config
    draw.NoTexture()
    local rows = self.ShieldVisible and self.ShieldRows
    surface.SetDrawColor(config.Colors.Background)
    render.SetStencilEnable(true)
    render.SetStencilWriteMask(MASK_BIT)
    render.SetStencilTestMask(MASK_BIT)
    render.SetStencilReferenceValue(MASK_BIT)
    render.SetStencilFailOperation(STENCIL_ZERO)
    render.SetStencilZFailOperation(STENCIL_KEEP)
    render.SetStencilPassOperation(STENCIL_KEEP)
    render.SetStencilCompareFunction(STENCIL_NEVER)
    surface.DrawRect(0, 0, w, h)
    if rows then
        render.SetStencilFailOperation(STENCIL_REPLACE)
        notch(rows)
    end
    render.SetStencilFailOperation(STENCIL_KEEP)
    render.SetStencilCompareFunction(STENCIL_NOTEQUAL)
    if self.HasBorder then
        local track, fill = config.Colors.Surface, config.Palette.Amber
        if self.Progress > 0.5 then track, fill = fill, track end
        surface.SetDrawColor(track)
        surface.DrawPoly(self.Outer)
        if self.Sector then
            surface.SetDrawColor(fill)
            surface.DrawPoly(self.Sector)
        end
    end

    -- The dark backing also masks the progress sector while Steam loads the portrait.
    surface.SetDrawColor(config.Colors.Background)
    render.SetStencilPassOperation(STENCIL_REPLACE)
    surface.DrawPoly(self.Inner)
    -- Reuse the same bit for the portrait by subtracting the shield from the filled interior.
    render.SetStencilFailOperation(STENCIL_ZERO)
    if rows then
        render.SetStencilCompareFunction(STENCIL_NEVER)
        notch(rows)
    end
    render.SetStencilPassOperation(STENCIL_KEEP)
    render.SetStencilCompareFunction(STENCIL_EQUAL)
    self.Avatar:PaintManual()

    draw.NoTexture()
    render.SetStencilCompareFunction(STENCIL_NEVER)
    surface.DrawRect(0, 0, w, h)
    render.SetStencilFailOperation(STENCIL_KEEP)
    render.SetStencilCompareFunction(STENCIL_ALWAYS)
    render.SetStencilReferenceValue(0)
    render.SetStencilWriteMask(0xFF)
    render.SetStencilTestMask(0xFF)
    render.SetStencilEnable(false)
    return true
end

vgui.Register("BWHexAvatar", PANEL, "Panel")
