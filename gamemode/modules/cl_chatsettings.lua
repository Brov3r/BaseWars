---@class BWChatSettings : BWModule # Archived local overrides for chat appearance and input helpers.
---@field Fields table[] # Ordered controls with their numeric limits and client convars.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Chat Settings"
MODULE.Author = "Brov3r"

-- Width and height use physical pixels. Their limits come from the current viewport.
local widthField = { key = "Width", name = "widthpx", step = 1, unit = "Pixels" }
local heightField = { key = "Height", step = 1, unit = "Pixels" }
local fields = {
    widthField, heightField,
    { key = "FontSize", min = 12, max = 28, step = 1, unit = "Pixels" },
    { key = "Weight", min = 300, max = 800, step = 100 },
    { key = "Spacing", min = 0, max = 16, step = 1, unit = "Pixels" },
    { key = "DisplayTime", min = 2, max = 60, step = 1, unit = "Seconds" },
    { key = "Opacity", min = 15, max = 100, step = 1, unit = "Percent" },
    { key = "Timestamps" }, { key = "Animation" }, { key = "Sound" }, { key = "Suggestions" }
}
local variants = { [0] = "SmallBody", [1] = "Body", [2] = "LargeBody" }
local oldWidth, oldLines, oldFont
local positionX, positionY

--- Registers archived, non-userinfo convars. Client only. Returns nothing.
function MODULE:Init()
    self.Fields = fields
    local text = BW.Config.Text.ChatBox.Settings
    positionX = CreateClientConVar("bw_chat_pos_x", "-1", true, false, text.PositionX, -1, 1)
    positionY = CreateClientConVar("bw_chat_pos_y", "-1", true, false, text.PositionY, -1, 1)
    oldWidth = CreateClientConVar("bw_chat_width", "-1", true, false, text.Width, -1, 960)
    oldLines = CreateClientConVar("bw_chat_lines", "-1", true, false, text.Lines, -1, 30)
    oldFont = CreateClientConVar("bw_chat_font", "-1", true, false, text.FontSize, -1, 2)
    for _, field in ipairs(fields) do
        local name = field.name or field.key:lower()
        local limit = field.max
        if not field.step then limit = 1 end
        field.var = CreateClientConVar("bw_chat_" .. name, "-1", true, false, text[field.key], -1, limit)
    end
end

--- Resolves chat preferences without editing the shared config. Client only.
---@param scale number # Interface scale used to convert legacy widths and row heights to screen pixels.
---@param defaults? boolean # True to ignore local overrides when resetting the dialog.
---@return table values # Numeric settings. Height is absent until the panel fits the original row count.
function MODULE:Read(scale, defaults)
    local cfg, styles = BW.Config.ChatBox, BW.Config.Fonts.ChatBox.Styles
    local width, lines, body = cfg.Width, cfg.Lines, styles.Body
    if not defaults then
        if oldWidth:GetInt() >= 0 then width = math.max(340, oldWidth:GetInt()) end
        if oldLines:GetInt() >= 0 then lines = math.max(4, oldLines:GetInt()) end
        body = styles[variants[oldFont:GetInt()] or "Body"]
    end
    local values = {
        PositionX = defaults and -1 or positionX:GetFloat(), PositionY = defaults and -1 or positionY:GetFloat(),
        Width = math.Round(width * scale), Lines = lines, LegacyStep = math.Round((body.Size + 6) * scale),
        FontSize = body.Size, Weight = body.Weight, Spacing = 6, DisplayTime = cfg.DisplayTime,
        Opacity = math.Round(BW.Config.Colors.ChatBox.Panel.a * 100 / 255),
        Timestamps = 0, Animation = 1, Sound = 1, Suggestions = 1
    }
    if not defaults then
        for _, field in ipairs(fields) do
            local value = field.var:GetInt()
            if value >= 0 then
                if field.min then
                    value = math.Clamp(math.Round(value / field.step) * field.step, field.min, field.max)
                end
                values[field.key] = value
            end
        end
    end
    return values
end

--- Archives a completed drag independently of the settings dialog. Client only. Returns nothing.
---@param x? number # Fraction of available horizontal travel from 0 to 1, omitted for automatic placement.
---@param y? number # Fraction of available vertical travel from 0 to 1, omitted for automatic placement.
function MODULE:SavePosition(x, y)
    positionX:SetFloat(x or -1)
    positionY:SetFloat(y or -1)
end

--- Saves the dimensions needed to restore the resize preview. Client only. Returns nothing.
---@param width? integer # Fitted width in pixels, omitted to keep the current width preference.
---@param height? integer # Fitted height in pixels, omitted to keep the current height preference.
function MODULE:SaveSize(width, height)
    if width then widthField.var:SetInt(width) end
    if height then heightField.var:SetInt(height) end
end

--- Commits the draft and retires the old presets only on Apply. Client only. Returns nothing.
---@param values table # Current numeric settings from the dialog.
---@param defaults table # Server defaults fitted to the same viewport as the draft.
function MODULE:Save(values, defaults)
    for _, field in ipairs(fields) do
        local value = values[field.key]
        field.var:SetInt(value == defaults[field.key] and -1 or value)
    end
    oldWidth:SetInt(-1)
    oldLines:SetInt(-1)
    oldFont:SetInt(-1)
end

--- Loads only the selected chat faces when building the panel. Client only.
---@param values table # Applied body size and weight, independent of the settings controls.
---@param style table # Resolution-specific chat fonts registered by the loader.
---@return table fonts # Message and interface fonts at the current display scale.
function MODULE:Fonts(values, style)
    local spec = BW.Config.Fonts.ChatBox
    local size = math.Round(values.FontSize * style.Scale)
    local emphasis = spec.Styles.Name.Weight - spec.Styles.Body.Weight
    return {
        Scale = style.Scale, Detail = style.Detail, Heading = style.Name,
        Name = BW.Loader.RegisterFont(spec, math.min(900, values.Weight + emphasis), size),
        Body = BW.Loader.RegisterFont(spec, values.Weight, size),
        Size = values.FontSize
    }
end
