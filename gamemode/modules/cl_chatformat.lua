---@class BWChatFormat : BWModule # Parses trusted color tags in configured chat announcements.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Chat Announcement Formatting"
MODULE.Author = "Brov3r"

--- Converts a configured message into alternating colors and strings. Client only.
---@param text string # Trusted template with optional <#RRGGBB> tags and named placeholders.
---@param values? table # Literal substitutions, omitted for static adverts.
---@return table? parts # Arguments for chat.AddText, or nil if no visible text remains.
function MODULE:Parse(text, values)
    if type(text) ~= "string" then return end
    local parts, cursor, color = {}, 1, BW.Config.Palette.White
    local visible = false
    while true do
        local first, last, r, g, b = text:find("<#(%x%x)(%x%x)(%x%x)>", cursor)
        local span = text:sub(cursor, first and first - 1 or -1)
        -- Substitutions cannot introduce new tags, even when the name contains a valid hex code.
        if values then span = string.Interpolate(span, values) end
        if span ~= "" then
            parts[#parts + 1] = color
            parts[#parts + 1] = span
            if span:find("%S") then visible = true end
        end
        if not last then break end
        color = Color(tonumber(r, 16) or 0, tonumber(g, 16) or 0, tonumber(b, 16) or 0)
        cursor = last + 1
    end
    if visible then return parts end
end
