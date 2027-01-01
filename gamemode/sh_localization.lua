-- The native phrase library is client-only. Server messages use the same mounted
-- files so private values never have to travel as interpolation arguments.
local source = BW.TextKeys
local preference = "bw_language"
local dictionaries, catalogs = {}, {}
local fallback = "resource/localization/en/basewars.properties"
local escapes = { n = "\n", r = "\r", t = "\t" }

-- Expand the markers once, before any realm caches translated strings.
local function expand(keys, prefix)
    for id, value in pairs(keys) do
        if type(value) == "table" then
            expand(value, prefix .. "." .. tostring(id):lower())
        elseif value == true then
            keys[id] = prefix .. "." .. tostring(id):lower()
        end
    end
end
expand(source, "#basewars")

local function dictionary(path)
    if dictionaries[path] then return dictionaries[path] end
    local result = {}
    dictionaries[path] = result
    local contents = file.Read(path, "GAME")
    if not contents then
        if BW.Log then BW.Log.error("[Localization]", "Cannot read", path) end
        return result
    end
    for line in contents:gmatch("[^\r\n]+") do
        local key, value = line:match("^(basewars%.[%w_.%-]+)=(.*)$")
        if key then
            result[key] = value:gsub("\\u(%x%x%x%x)", function(code)
                return utf8.char(tonumber(code, 16))
            end):gsub("\\(.)", function(c) return escapes[c] or c end)
        end
    end
    return result
end

local function resolve(keys, output, phrase)
    for id, value in pairs(keys) do
        if type(value) == "table" then
            output[id] = resolve(value, output[id] or {}, phrase)
        elseif value:sub(1, 10) == "#basewars." then
            output[id] = phrase(value:sub(2))
        else
            output[id] = value
        end
    end
    return output
end

if SERVER then
    local english = dictionary(fallback)

    -- Only server-discovered paths can be opened, regardless of the userinfo value.
    local function pathFor(ply)
        if not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() then return fallback end
        local code = ply:GetInfo(preference) or ""
        return BW.LocaleFiles and BW.LocaleFiles[code:lower()] or fallback
    end

    --- Resolves a configured key or leaves a fixed string unchanged. Server only.
    ---@param value string # Trusted label or template from BW.TextKeys.
    ---@param ply? Player # Intended reader. Defaults to English for console and audit output.
    ---@return string phrase # Recipient's phrase, English fallback or the original value for an unknown key.
    function BW.Translate(value, ply)
        if value:sub(1, 10) ~= "#basewars." then return value end
        local key = value:sub(2)
        return dictionary(pathFor(ply))[key] or english[key] or value
    end

    --- Selects the cached message templates for one recipient. Server only.
    ---@param ply? Player # Recipient. Omit for English console output and audit records.
    ---@return table text # Read-only labels in the same shape as BW.Config.Text.
    function BW.TextFor(ply)
        local path = pathFor(ply)
        if not catalogs[path] then
            local phrases = dictionary(path)
            catalogs[path] = resolve(source, {}, function(key)
                return phrases[key] or english[key] or "#" .. key
            end)
        end
        return catalogs[path]
    end

    BW.Config.Text = BW.TextFor()
    return
end

local languageID = GetConVar("gmod_language")
local selected = CreateClientConVar(preference, languageID:GetString(), false, true)
local callback = "BW.Localization.Change"
local labels, phrases = {}, {}

--- Looks up a configured menu or weapon label in the current client language.
---@param value string # Configured phrase key or fixed caption.
---@return string phrase # Translated label or unchanged literal when there is no configured key.
function BW.Translate(value)
    return phrases[value] or value
end

--- Uses the same access pattern as server messages in shared gameplay functions. Client only.
---@param ply? Player # Ignored because the active language always belongs to LocalPlayer.
---@return table text # Client labels resolved for the current game language.
function BW.TextFor(ply)
    return BW.Config.Text
end

--- Folds Latin and Cyrillic search terms for translated labels. Client only.
---@param value string # UTF-8 label or search query.
---@return string folded # Lowercase text for literal comparisons.
function BW.FoldSearch(value)
    return (value:lower():gsub("\208[\129\144-\175]", function(letter)
        local code = utf8.codepoint(letter)
        return utf8.char(code == 1025 and 1105 or code + 32)
    end))
end

local function refresh()
    local code = languageID:GetString():lower()
    if selected:GetString() ~= code then selected:SetString(code) end
    -- Loose files may already be mounted when the engine has not yet indexed them.
    local localPath = "resource/localization/" .. code .. "/basewars.properties"
    local localFile = code:match("^[a-z][a-z]%-?[a-z]*$") and file.Exists(localPath, "GAME")
    BW.Config.Text = resolve(source, labels, function(key)
        local phrase = language.GetPhrase(key)
        if phrase == key then
            phrase = localFile and dictionary(localPath)[key] or dictionary(fallback)[key] or "#" .. key
        end
        phrases["#" .. key] = phrase
        return phrase
    end)
end

refresh()
timer.Remove(callback)
cvars.RemoveChangeCallback("gmod_language", callback)
cvars.AddChangeCallback("gmod_language", function()
    -- Wait for the engine to finish changing the active phrase table.
    timer.Create(callback, 0, 1, function()
        refresh()
        local modules = BW.Loader and BW.Loader.Modules
        if not modules then return end
        if modules.menu then modules.menu:Invalidate() end
        if modules.admin and modules.admin.Commands then modules.admin:RefreshLabels() end
        if modules.adverts then modules.adverts:RefreshLabels() end
        if modules.buildtools then modules.buildtools:RefreshLabels() end
        if modules.weaponmenu then modules.weaponmenu:RefreshLabels() end
        if modules.shop then modules.shop:RefreshLabels() end
        if modules.factions then modules.factions:RefreshLabels() end
        if modules.spawnmenu then modules.spawnmenu:Invalidate() end
    end)
end, callback)
