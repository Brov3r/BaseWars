if SERVER then AddCSLuaFile() end

---@class BWBuildText : ENT # Configurable world sign with individually colored lines.
---@field GetSignText fun(self: BWBuildText): string # First line of the sign.
---@field SetSignText fun(self: BWBuildText, value: string) # Publishes the first line of the sign.
---@field GetTextHeight fun(self: BWBuildText): integer # First line height in world units.
---@field SetTextHeight fun(self: BWBuildText, value: integer) # Sets the first line height in world units.
local ENT = ENT
ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = BW.Config.Text.BuildTools.Modes.bw_3d2dtext.name
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.DoNotDuplicate = true
ENT.PhysgunDisabled = true
ENT.RenderGroup = RENDERGROUP_TRANSLUCENT

local lineKeys = {}
for i = 2, 8 do lineKeys[i] = "bw_sign_line" .. i end

--- Sends the bounded label to viewers in the sign's PVS. Shared. Returns nothing.
function ENT:SetupDataTables()
    self:NetworkVar("String", 0, "SignText")
    self:NetworkVar("Int", 0, "TextHeight")
end

if SERVER then
    --- Preserves the original first line and sends only changed extra rows. Server only. Returns nothing.
    ---@param rows table[] # Validated plain text, height and RGB values for each line.
    ---@param last integer # Last nonempty line from 1 to 8, including any gaps above it.
    function ENT:SetLines(rows, last)
        local first = rows[1]
        self:SetSignText(first.text)
        self:SetTextHeight(first.size)
        self:SetColor(Color(first.r, first.g, first.b))
        for i = 2, 8 do
            local row, key = rows[i], lineKeys[i]
            -- A fixed eight-byte style header keeps arbitrary UTF-8 text free of separator rules.
            local value = i <= last and string.format("%02d%02x%02x%02x%s", row.size, row.r, row.g, row.b, row.text) or ""
            if self:GetNWString(key, "") ~= value then self:SetNWString(key, value) end
        end
    end

    --- Keeps tools aimed at the surface behind the label. Server only. Returns nothing.
    function ENT:Initialize()
        self:SetModel("models/hunter/plates/plate025x025.mdl")
        self:SetMoveType(MOVETYPE_NONE)
        self:SetSolid(SOLID_NONE)
        self:DrawShadow(false)
    end
    return
end

local mins, maxs = Vector(-130, -140, -1), Vector(130, 140, 1)

--- Includes the maximum rendered width even when the origin is just off screen. Client only. Returns nothing.
function ENT:Initialize()
    self:SetRenderBounds(mins, maxs)
end
ENT.OnReloaded = ENT.Initialize

local function measure(row, text, size)
    local w, h = surface.GetTextSize(text)
    row.text, row.size, row.x, row.y = text, size, -w / 2, -h / 2
    row.scale = w > 0 and h > 0 and math.min(size / h, 256 / w) or nil
end

local function layout(ent, font)
    local rows = ent.BWLines
    if not rows or rows.font ~= font then
        rows = { font = font, {} }
        ent.BWLines = rows
    end
    local first, text, size = rows[1], ent:GetSignText(), ent:GetTextHeight()
    if first.text ~= text or first.size ~= size then measure(first, text, size) end
    local total = size
    for i = 2, 8 do
        local value = ent:GetNWString(lineKeys[i], "")
        if #value < 8 then
            rows[i] = nil
            break
        end
        local row = rows[i]
        if not row or row.value ~= value then
            row = { value = value, color = Color(tonumber(value:sub(3, 4), 16) or 255,
                tonumber(value:sub(5, 6), 16) or 255, tonumber(value:sub(7, 8), 16) or 255) }
            measure(row, value:sub(9), tonumber(value:sub(1, 2)))
            rows[i] = row
        end
        total = total + 1 + row.size
    end
    return rows, total
end

--- Centers the whole sign and fits each line into 256 world units. Client only. Returns nothing.
function ENT:DrawTranslucent()
    local pos = self:GetPos()
    if EyePos():DistToSqr(pos) > 1800 * 1800 or (EyePos() - pos):Dot(self:GetUp()) <= 0 then return end
    local rules = BW.Loader.Modules.spawnrestrictions
    if not rules or not rules:BuildToolEnabled("bw_3d2dtext") then return end
    if self:GetTextHeight() <= 0 then return end
    local font = BW.Loader.Fonts.HUD[5].Ammo
    surface.SetFont(font)
    local rows, total = layout(self, font)
    local y, down, angles = -total / 2, self:GetRight(), self:GetAngles()
    for _, row in ipairs(rows) do
        if row.scale then
            cam.Start3D2D(pos + down * (y + row.size / 2), angles, row.scale)
                surface.SetTextColor(row.color or self:GetColor())
                surface.SetTextPos(row.x, row.y)
                surface.DrawText(row.text)
            cam.End3D2D()
        end
        y = y + row.size + 1
    end
end
