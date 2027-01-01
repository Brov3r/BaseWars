---@class BWChatMentions : BWModule # Resolves chat mentions against the players currently on this client.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Chat Mentions"
MODULE.Author = "Brov3r"

-- Keep byte offsets stable when matching Latin and Cyrillic nicknames, including capital Yo.
local function fold(value)
    return (value:lower():gsub("\208[\129\144-\175]", function(letter)
        local code = utf8.codepoint(letter)
        return utf8.char(code == 1025 and 1105 or code + 32)
    end))
end

--- Uses the same Latin and Cyrillic matching for command arguments and mentions. Client only.
---@param value string # Display name or search fragment typed in chat.
---@return string key # Case-insensitive key without modifying the original spelling.
function MODULE:SearchKey(value)
    return fold(value)
end

local function boundary(text, at)
    if at < 1 or at > #text then return true end
    return not text:sub(at, at):find("[%w_@/\128-\255]")
end

local function candidates()
    local names = {}
    for _, ply in player.Iterator() do
        if IsValid(ply) and not BW.IsHidden(ply) then
            local name = string.Trim(utf8.force(ply:Nick()))
            if name ~= "" then
                names[#names + 1] = { name = name, key = fold(name), player = ply }
            end
        end
    end
    return names
end

--- Matches the final @name including spaces in the nickname. Client only.
---@param text string # Current chat draft.
---@return table[]? matches # Players and completed drafts, or nil outside a mention.
function MODULE:Suggestions(text)
    local first = text:match("^.*()@")
    if not first or not boundary(text, first - 1) then return end
    local query, matches = fold(text:sub(first + 1)), {}
    for _, item in ipairs(candidates()) do
        if item.key:sub(1, #query) == query then
            item.value = text:sub(1, first) .. item.name .. " "
            matches[#matches + 1] = item
        end
    end
    table.sort(matches, function(a, b)
        if #a.key ~= #b.key then return #a.key < #b.key end
        return a.key < b.key
    end)
    return matches
end

--- Provides Tab completion even when the suggestion list is disabled. Client only.
---@param text string # Current chat draft before the Tab key was pressed.
---@return string? draft # First completion, or nil to allow normal chat completion.
function MODULE:Complete(text)
    local matches = self:Suggestions(text)
    if matches and matches[1] then return matches[1].value end
end

--- Finds complete nicknames in a plain text segment outside links. Client only.
---@param text string # Message text with its original capitalization.
---@return table[]? matches # Non-overlapping inclusive byte ranges and local ownership, or nil for no match.
function MODULE:Find(text)
    if not text:find("@", 1, true) then return end
    local folded, names = fold(text), candidates()
    local matches, last = nil, 0
    for first in folded:gmatch("()@") do
        if first > last and boundary(text, first - 1) then
            -- Prefer the full nickname when both "John" and "John Smith" are online.
            local best
            for _, item in ipairs(names) do
                local finish = first + #item.key
                if finish <= #text and boundary(text, finish + 1)
                    and folded:sub(first + 1, finish) == item.key
                    and (not best or #item.key > #best.key
                        or (#item.key == #best.key and text:sub(first + 1, finish) == item.name)) then
                    best = item
                end
            end
            if best then
                last = first + #best.key
                matches = matches or {}
                matches[#matches + 1] = { first = first, last = last, own = best.player == LocalPlayer() }
            end
        end
    end
    return matches
end

--- Plays at most one local mention cue per configured interval. Client only. Returns nothing.
function MODULE:PlaySound()
    local cfg, now = BW.Config.ChatBox, RealTime()
    if cfg.MentionSound == "" or now < (self.State.nextSound or 0) then return end
    self.State.nextSound = now + cfg.MentionCooldown
    surface.PlaySound(cfg.MentionSound)
end
