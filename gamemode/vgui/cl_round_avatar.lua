---@class BWRoundAvatar : Panel # Reusable circular Steam portrait, centered in a rectangular layout.
local PANEL = {}
local mask = 0x80
local circles = {}

-- Share horizontal spans between portraits of the same size. Neighboring rows with
-- the same inset use one rectangle, with no textures or geometry allocated in Paint.
local function spans(size)
    if circles[size] then return circles[size] end
    local rows, radius = {}, size / 2
    for y = 0, size - 1 do
        local dy = y + 0.5 - radius
        local x = math.Round(radius - math.sqrt(radius * radius - dy * dy))
        local last = rows[#rows]
        if last and last.x == x then
            last.h = last.h + 1
        else
            rows[#rows + 1] = { x = x, y = y, w = size - 2 * x, h = 1 }
        end
    end
    circles[size] = rows
    return rows
end

--- Keeps the native image under the parent's mask and out of the input path. Client only. Returns nothing.
function PANEL:Init()
    self:SetMouseInputEnabled(false)
    self:SetKeyboardInputEnabled(false)
    self.Avatar = vgui.Create("AvatarImage", self)
    self.Avatar:SetMouseInputEnabled(false)
    self.Avatar:SetPaintedManually(true)
end

--- Assigns a Steam portrait. Client only. Returns nothing.
---@param ply Player # Player to show. Invalid players clear the image.
---@param size? integer # Steam source resolution, defaulting to 64 pixels for list rows.
function PANEL:SetPlayer(ply, size)
    self.Avatar:SetPlayer(IsValid(ply) and ply:IsPlayer() and ply or NULL, size or 64)
end

--- Fits the largest centered circle inside the panel. Client only. Returns nothing.
---@param w number # Available width in pixels.
---@param h number # Available height in pixels.
function PANEL:PerformLayout(w, h)
    local size = math.min(w, h)
    if size < 1 or not IsValid(self.Avatar) then return end
    self.X0, self.Y0 = math.floor((w - size) / 2), math.floor((h - size) / 2)
    self.Diameter, self.Rows = size, spans(size)
    self.Avatar:SetPos(self.X0, self.Y0)
    self.Avatar:SetSize(size, size)
end

--- Clips the Steam image to the cached circle without clearing other stencil bits. Client only.
---@return boolean handled # Always true to suppress the default panel background.
function PANEL:Paint()
    if not self.Rows or not IsValid(self.Avatar) then return true end
    local x, y, d = self.X0, self.Y0, self.Diameter
    surface.SetDrawColor(BW.Config.Colors.SurfaceHover)
    render.SetStencilEnable(true)
    render.SetStencilWriteMask(mask)
    render.SetStencilTestMask(mask)
    render.SetStencilReferenceValue(mask)
    render.SetStencilFailOperation(STENCIL_ZERO)
    render.SetStencilZFailOperation(STENCIL_KEEP)
    render.SetStencilPassOperation(STENCIL_REPLACE)
    render.SetStencilCompareFunction(STENCIL_NEVER)
    surface.DrawRect(x, y, d, d)

    render.SetStencilCompareFunction(STENCIL_ALWAYS)
    for i = 1, #self.Rows do
        local row = self.Rows[i]
        surface.DrawRect(x + row.x, y + row.y, row.w, row.h)
    end
    render.SetStencilPassOperation(STENCIL_KEEP)
    render.SetStencilCompareFunction(STENCIL_EQUAL)
    self.Avatar:PaintManual()

    render.SetStencilCompareFunction(STENCIL_NEVER)
    surface.DrawRect(x, y, d, d)
    render.SetStencilFailOperation(STENCIL_KEEP)
    render.SetStencilCompareFunction(STENCIL_ALWAYS)
    render.SetStencilReferenceValue(0)
    render.SetStencilWriteMask(0xFF)
    render.SetStencilTestMask(0xFF)
    render.SetStencilEnable(false)
    return true
end

vgui.Register("BWRoundAvatar", PANEL, "Panel")
