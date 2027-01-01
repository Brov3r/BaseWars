---@class BWMenuSection # A standalone page or one tab within a sidebar category.
---@field Label string # Localized title from BW.Config.Text.
---@field Icon IMaterial|string # Preloaded material or an icon16/*.png path resolved at registration.
---@field Panel string # Registered VGUI class for the content area.
---@field Order? number # Lower values appear first. Defaults to the array position times ten, or zero for standalone entries.
---@field Category? string # Existing category ID or a shared localized heading. Omit for a standalone entry.
---@field Open? fun(page: Panel, window: BWMenu, id: string) # Optional activation callback after sizing the page.
---@field Enabled? fun(): boolean # Optional visibility check when opening the menu. Omit for always visible sections.

---@class BWMenuEntry : BWMenuSection # Page declared as part of a category in tab order.
---@field ID string # Unique navigation key across all categories, independent of the translated label.

---@class BWMenuPageInfo : BWMenuSection # A validated page ready for the client window.
---@field Icon IMaterial # Resolved icon shared across window instances.
---@field Order number # Explicit order or the registration default.
---@field LabelKey string # Original key or fixed caption to resolve when reopening the menu.
---@field Bound boolean # Hide this page while its owning category is unloaded.

---@class BWMenuCategory # A group of pages owned by one client module.
---@field Label string # Localized sidebar label from BW.Config.Text.
---@field Icon IMaterial|string # Sidebar material or a built-in icon16/*.png path.
---@field Order number # Sort position relative to other categories and standalone entries.
---@field Enabled? fun(): boolean # Optional visibility check for all pages in the group. Defaults to visible.
---@field Tabs BWMenuEntry[] # Ordered pages removed together on shutdown. A single visible page needs no tab bar.

---@class BWMenuGroup # Visible sidebar entry for the current window.
---@field ID string # Stable sort key shared by its pages.
---@field Label string # Localized name used by the navigation button.
---@field Icon IMaterial # Resolved Silk icon for the sidebar.
---@field Order number # Position among visible categories.
---@field IDs string[] # Sorted IDs of enabled pages in this category.
---@field Selected string # Most recently visited page, initially the first visible tab.
---@field Enabled? fun(): boolean # Category visibility check, absent for unrestricted navigation.

---@class BWMenuModule : BWModule # Client-owned section registry and keyboard shortcuts for the common menu.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Menu"
MODULE.Author = "Brov3r"

---@type table<string, BWMenuPageInfo> # Active sections by stable ID, removed with their owning modules.
local sections = {}
---@type table<string, table> # Resolved category settings and the entries owned by each registration.
local categories = {}
---@type BWMenu? # One popup for the current client, absent when closed.
local window

local function close()
    if window and IsValid(window) then window:Remove() end
    window = nil
end

local function resolveIcon(icon, id)
    if type(icon) == "string" then
        assert(icon:match("^icon16/[%w_]+%.png$"), "Expected a Silk icon path for " .. id)
        return Material(icon, "smooth")
    end
    return assert(icon, "Missing menu icon for " .. id)
end

--- Discards cached page visibility after an access change. Client only. Returns nothing.
function MODULE:Invalidate()
    close()
end

local function prepare(id, section, category, order)
    assert(type(id) == "string" and id ~= "" and not sections[id], "Invalid or duplicate menu section")
    assert(type(section.Label) == "string" and type(section.Panel) == "string"
        and type(section.Order or order) == "number", "Invalid menu section " .. id)
    return {
        Label = BW.Translate(section.Label), LabelKey = section.Label, Icon = resolveIcon(section.Icon, id), Panel = section.Panel, Order = section.Order or order,
        Category = category or section.Category, Open = section.Open, Enabled = section.Enabled,
        Bound = category ~= nil or categories[section.Category] ~= nil
    }
end

--- Adds a standalone page or a tab to an existing category in Init. Client only. Returns nothing.
--- When extending another module's category, declare that owner as a dependency so it registers first.
---@param id string # Unique section key used when navigating from another page.
---@param section BWMenuSection # Presentation, panel class and optional activation callback.
function MODULE:Register(id, section)
    local entry = prepare(id, section, nil, 0)
    close()
    sections[id] = entry
end

--- Registers an ordered group in Init. Declare "menu" as a client dependency. Client only. Returns nothing.
---@param id string # Stable category key, also accepted by Register for additional sections.
---@param category BWMenuCategory # Heading, sort position, optional visibility and ordered page definitions.
function MODULE:RegisterCategory(id, category)
    assert(type(id) == "string" and id ~= "" and not categories[id], "Invalid or duplicate menu category")
    assert(type(category.Label) == "string" and type(category.Order) == "number"
        and type(category.Tabs) == "table" and #category.Tabs > 0, "Invalid menu category " .. id)
    -- Validate the entire batch before making any of its pages reachable.
    local entries = {}
    for i, section in ipairs(category.Tabs) do
        local key = section.ID
        assert(not entries[key], "Duplicate menu section in " .. id)
        entries[key] = prepare(key, section, id, i * 10)
    end
    local icon = resolveIcon(category.Icon, id)
    close()
    categories[id] = {
        Label = category.Label, Order = category.Order, Icon = icon, Enabled = category.Enabled, Entries = entries
    }
    for key, entry in pairs(entries) do sections[key] = entry end
end

--- Releases a category in Shutdown without removing independently registered pages. Client only. Returns nothing.
---@param id string # Category key previously passed to RegisterCategory by this module.
function MODULE:UnregisterCategory(id)
    local category = categories[id]
    if not category then return end
    close()
    for key, entry in pairs(category.Entries) do
        if sections[key] == entry then sections[key] = nil end
    end
    categories[id] = nil
end

--- Releases a section and closes its window to discard callbacks before reload. Client only. Returns nothing.
---@param id string # Key previously registered by the owner.
function MODULE:Unregister(id)
    if not sections[id] then return end
    close()
    sections[id] = nil
end

local function byOrder(a, b)
    if sections[a].Order == sections[b].Order then return a < b end
    return sections[a].Order < sections[b].Order
end

-- Resolve visibility before grouping so a hidden tab never leaves an empty category behind.
local function navigation()
    local order, groups, enabled = {}, {}, {}
    for key, category in pairs(categories) do
        enabled[key] = not category.Enabled or category.Enabled()
    end
    for id, section in pairs(sections) do
        section.Label = BW.Translate(section.LabelKey)
        local key = section.Category
        -- Independently registered tabs must not expose an internal ID when their category unloads.
        local visible = enabled[key] or (not categories[key] and not section.Bound)
        if visible and (not section.Enabled or section.Enabled()) then
            local group = key and groups[key]
            if not group then
                group = { ID = key or id, IDs = {} }
                if key then groups[key] = group end
                order[#order + 1] = group
            end
            group.IDs[#group.IDs + 1] = id
        end
    end
    for _, group in ipairs(order) do
        table.sort(group.IDs, byOrder)
        group.Selected = group.IDs[1]
        local first = sections[group.Selected]
        local category = categories[first.Category]
        group.Label = category and BW.Translate(category.Label) or first.Category or first.Label
        group.Icon = category and category.Icon or first.Icon
        group.Order = category and category.Order or first.Order
        group.Enabled = category and category.Enabled
    end
    table.sort(order, function(a, b)
        if a.Order == b.Order then return a.ID < b.ID end
        return a.Order < b.Order
    end)
    return order
end

local function toggle()
    if gui.IsGameUIVisible() then return end
    if window and IsValid(window) then return close() end
    if not IsValid(LocalPlayer()) or IsValid(vgui.GetKeyboardFocus()) then return end

    local order = navigation()
    if #order == 0 then return end
    local panel = vgui.Create("BWMenu")
    --- The loader registers the common window before starting any client modules.
    ---@cast panel BWMenu
    window = panel
    panel:Open(sections, order, MODULE.State)
    panel:MakePopup()
end

--- Opens a registered, visible section or reactivates it with a new selection. Client only.
---@param id string # Requested section ID from the owning module.
---@return boolean opened # False if hidden, unavailable or blocked by another panel.
function MODULE:OpenSection(id)
    local section = sections[id]
    if not section or section.Enabled and not section.Enabled() then return false end
    if not window or not IsValid(window) then
        self.State.active = id
        toggle()
        return window ~= nil and IsValid(window) and window.Active == id
    end
    if window.Active ~= id then return window:Select(id) end
    if section.Open then section.Open(window.Page, window, id) end
    return true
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
    sections, categories = {}, {}
end
