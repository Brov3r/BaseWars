---@class BWMenuSection # One sidebar entry registered by a client module.
---@field Label string # Localized title from BW.Config.Text.
---@field Icon IMaterial # Built-in Silk icon loaded once when the owner starts.
---@field Panel string # Registered VGUI class for the content area.
---@field Order number # Lower values appear first. Equal values are ordered by section ID.
---@field Category? string # Localized sidebar heading for consecutive sections. Omit for an ungrouped entry.
---@field Open? fun(page: Panel, window: BWMenu, id: string) # Optional activation callback after sizing the page.
---@field Enabled? fun(): boolean # Optional visibility check when opening the menu. Omit for always visible sections.

---@class BWMenuModule : BWModule # Client-owned section registry and keyboard shortcuts for the common menu.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Menu"
MODULE.Author = "Brov3r"

---@type table<string, BWMenuSection> # Active sections by stable ID, removed with their owning modules.
local sections = {}
---@type BWMenu? # One popup for the current client, absent when closed.
local window

local function close()
    if window and IsValid(window) then window:Remove() end
    window = nil
end

--- Adds a sidebar entry during its owner's Init. Client only. Returns nothing.
---@param id string # Unique section key used when navigating from another page.
---@param section BWMenuSection # Presentation, panel class and optional activation callback.
function MODULE:Register(id, section)
    assert(type(id) == "string" and id ~= "" and not sections[id], "Invalid or duplicate menu section")
    assert(section.Label and section.Icon and section.Panel and type(section.Order) == "number", "Invalid menu section")
    close()
    sections[id] = section
end

--- Releases a section and closes its window to discard callbacks before reload. Client only. Returns nothing.
---@param id string # Key previously registered by the owner.
function MODULE:Unregister(id)
    if not sections[id] then return end
    close()
    sections[id] = nil
end

local function toggle()
    if gui.IsGameUIVisible() then return end
    if window and IsValid(window) then return close() end
    if not IsValid(LocalPlayer()) or IsValid(vgui.GetKeyboardFocus()) then return end

    local ids = {}
    for id, section in pairs(sections) do
        if not section.Enabled or section.Enabled() then ids[#ids + 1] = id end
    end
    if #ids == 0 then return end
    table.sort(ids, function(a, b)
        local left, right = sections[a].Order, sections[b].Order
        if left == right then return a < b end
        return left < right
    end)

    local panel = vgui.Create("BWMenu")
    --- The loader registers the common window before starting any client modules.
    ---@cast panel BWMenu
    window = panel
    panel:Open(sections, ids)
    panel:MakePopup()
end

local function escape()
    if not window or not IsValid(window) then return end
    if not window:Back() then close() end
    return false
end

--- Owns the shortcut independently of which gameplay modules are enabled. Client only. Returns nothing.
function MODULE:Init()
    -- Sample both edges in one place, even when a text entry owns the keyboard.
    local key = BW.Config.Menu.Key
    local held = key ~= KEY_NONE and input.IsKeyDown(key)
    self:Hook("Think", function()
        local shortcut = BW.Config.Menu.Key
        local down = shortcut ~= KEY_NONE and input.IsKeyDown(shortcut)
        if down == held then return end
        held = down
        if down then toggle() end
    end)
    self:Hook("OnPauseMenuShow", escape)
end

--- Closes all child panels and releases registration callbacks. Client only. Returns nothing.
function MODULE:Shutdown()
    close()
    sections = {}
end
