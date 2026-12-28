---@class BWChatSettings : BWModule # Archived local overrides for chat appearance and input helpers.
---@field Fields table[] # Ordered controls with their numeric limits and client convars.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Chat Settings"
MODULE.Author = "Brov3r"

-- A negative value follows the active server's defaults, including after a config reload.
local fields = {
    { key = "Width", min = 340, max = 960, step = 20, unit = "Pixels" },
    { key = "Lines", min = 4, max = 30, step = 1 },
    { key = "Font", min = 0, max = 2, step = 1, unit = "Pixels" },
    { key = "DisplayTime", min = 2, max = 60, step = 1, unit = "Seconds" },
    { key = "Opacity", min = 15, max = 100, step = 5, unit = "Percent" },
    { key = "Timestamps" }, { key = "Animation" }, { key = "Sound" }, { key = "Suggestions" }
}
local variants = { [0] = "Small", [1] = "", [2] = "Large" }

--- Registers archived, non-userinfo convars. Client only. Returns nothing.
function MODULE:Init()
    self.Fields = fields
    for _, field in ipairs(fields) do
        field.var = CreateClientConVar("bw_chat_" .. field.key:lower(), "-1", true, false,
            BW.Config.Text.ChatBox.Settings[field.key], -1, field.max or 1)
    end
end

--- Resolves chat preferences without editing the shared config. Client only.
---@param defaults? boolean # True to ignore local overrides when resetting the dialog.
---@return table values # Fresh numeric settings, with 1 for enabled switches and 0 for disabled ones.
function MODULE:Read(defaults)
    local cfg = BW.Config.ChatBox
    local values = {
        Width = cfg.Width, Lines = cfg.Lines, DisplayTime = cfg.DisplayTime, Font = 1,
        Opacity = math.Round(BW.Config.Colors.ChatBox.Panel.a * 100 / 255),
        Timestamps = 0, Animation = 1, Sound = 1, Suggestions = 1
    }
    if not defaults then
        for _, field in ipairs(fields) do
            local value = field.var:GetInt()
            if value >= 0 then values[field.key] = math.Clamp(value, field.min or 0, field.max or 1) end
        end
    end
    return values
end

--- Stores only overrides so Reset follows future server defaults. Client only. Returns nothing.
---@param values table # Numeric preferences from the local settings dialog.
function MODULE:Save(values)
    local defaults = self:Read(true)
    for _, field in ipairs(fields) do
        local value = values[field.key]
        field.var:SetInt(value == defaults[field.key] and -1 or value)
    end
end

--- Looks up preloaded faces for the chosen message size. Client only.
---@param choice integer # Compact, normal or large selector index from 0 to 2.
---@param style table # Resolution-specific chat fonts registered by the loader.
---@return table fonts # Text faces, layout scale and unscaled body size in pixels.
function MODULE:Fonts(choice, style)
    local prefix = variants[choice]
    return {
        Scale = style.Scale, Detail = style.Detail,
        Name = style[prefix .. "Name"], Body = style[prefix .. "Body"],
        Size = BW.Config.Fonts.ChatBox.Styles[prefix .. "Body"].Size
    }
end
