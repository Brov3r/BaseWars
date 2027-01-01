---@class BWSpawnTab # A creation tab whose access is controlled by its registration ID.
---@field Label string # Visible tab title from BW.Config.Text.
---@field Create fun(): Panel # Builds a fresh content panel when Sandbox populates the tab.
---@field Icon? string # Silk icon path, defaulting to icon16/application.png.
---@field Order? number # Lower values appear first. Defaults to Sandbox's order of 1000.

---@class BWSandboxSpawnMenu : PANEL # Sandbox tracks unsaved spawnlist edits on its root window.
---@field m_UnsavedModifications? boolean # True until the player saves or reverts their changes.

---@class BWSpawnMenu : BWModule # Filters Sandbox creation tabs, search results and Tool Gun entries.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Spawn Menu"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "spawnrestrictions" }

---@type BWSpawnRestrictions # Shared role rules also used by the server.
local rules
local registered, hiddenTabs, hiddenTools = {}, {}, {}
local builtTools = {}
local builtConfig, builtGroup
local searchTabs = { "entities", "vehicles", "npcs", "weapons" }
local reserved = { spawnlists = true, effects = true, ragdolls = true, dupes = true, saves = true, postprocess = true }
for _, id in ipairs(searchTabs) do reserved[id] = true end

local function group()
    local ply = LocalPlayer()
    return IsValid(ply) and BW.RoleID(ply) or "user"
end

--- Registers a Q menu tab during the owner's Init. Declare "spawnmenu" as a client dependency.
--- BaseWars tabs are visible unless disabled in SpawnMenu.Tabs globally or for a role. Client only. Returns nothing.
---@param id string # Unique lowercase key used for permissions and spawnmenu.SwitchCreationTab.
---@param tab BWSpawnTab # Localized title, panel factory and optional presentation settings.
function MODULE:RegisterTab(id, tab)
    local tabs = spawnmenu.GetCreationTabs()
    assert(type(id) == "string" and id:match("^[a-z][a-z0-9_]*$") and not reserved[id]
        and not tabs[id] and not hiddenTabs[id], "Invalid, reserved or duplicate spawn menu tab ID")
    assert(type(tab.Label) == "string" and tab.Label ~= "" and type(tab.Create) == "function",
        "Missing label or panel factory for " .. id)
    assert(not tab.Icon or tab.Icon:match("^icon16/[%w_]+%.png$"), "Expected a Silk icon path for " .. id)
    assert(tab.Order == nil or type(tab.Order) == "number", "Invalid tab order for " .. id)

    spawnmenu.AddCreationTab(id, tab.Create, tab.Icon or "icon16/application.png", tab.Order)
    registered[id] = { label = tab.Label, definition = tabs[id] }
    builtConfig = nil
end

--- Releases a tab during the owner's Shutdown. Client only. Returns nothing.
---@param id string # Previously registered ID. Unknown IDs are ignored.
function MODULE:UnregisterTab(id)
    local entry = registered[id]
    if not entry then return end
    local tabs = spawnmenu.GetCreationTabs()
    if tabs[id] == entry.definition then tabs[id] = nil end
    if hiddenTabs[id] == entry.definition then hiddenTabs[id] = nil end
    registered[id], builtConfig = nil, nil
end

local function restoreTabs()
    local tabs = spawnmenu.GetCreationTabs()
    for name, tab in pairs(hiddenTabs) do
        tabs[name] = tabs[name] or tab
        hiddenTabs[name] = nil
    end
end

local function restoreTools()
    for tool, previous in pairs(hiddenTools) do
        if tool.AddToMenu == false then tool.AddToMenu = previous or nil end
        hiddenTools[tool] = nil
    end
end

local function prepare()
    restoreTabs()
    restoreTools()
    builtConfig, builtGroup = BW.Config, group()
    for mode in pairs(BW.Config.SpawnMenu.BuildTools) do
        builtTools[mode] = rules:BuildToolEnabled(mode)
    end

    -- Filter before Sandbox schedules tab factories, including the Workshop browsers.
    local tabs = spawnmenu.GetCreationTabs()
    for name, tab in pairs(tabs) do
        local id = name == "#spawnmenu.content_tab" and "spawnlists" or name:match("^#spawnmenu%.category%.(.+)$") or name
        local entry = registered[name]
        local custom = entry ~= nil and entry.definition == tab
        if not rules:IsAllowed(builtGroup, "Tabs", id, custom) then
            hiddenTabs[name], tabs[name] = tab, nil
        end
    end

    -- The stock tool list and its search provider both consult AddToMenu.
    local gun = weapons.GetStored("gmod_tool")
    if not gun or not gun.Tool then return end
    for mode, tool in pairs(gun.Tool) do
        if tool.AddToMenu ~= false and not rules:IsAllowed(builtGroup, "Tools", mode) then
            hiddenTools[tool] = tool.AddToMenu or false
            tool.AddToMenu = false
        end
    end
end

local function hideAdminUtilities()
    if BW.Config.SpawnMenu.AdminGroups[builtGroup] == true then return end

    -- Sandbox copies the registry into panels before SpawnMenuCreated. Filter both
    -- the activation lookup and the panel identified by its language-independent cookie.
    for tabID, tab in ipairs(spawnmenu.GetTools()) do
        if tab.Name == "Utilities" then
            for index, category in ipairs(tab.Items) do
                if category.ItemName == "Admin" then
                    table.remove(tab.Items, index)
                    return "ToolMenu." .. tabID .. ".Admin"
                end
            end
        end
    end
end

local function created(_, menu)
    restoreTabs()
    -- Sandbox uses each registration key as both a lookup key and the initial button text.
    local creation = menu:GetCreationMenu()
    for id, entry in pairs(registered) do
        local sheet = creation:GetCreationTab(id)
        if sheet then sheet.Tab:SetText(BW.Translate(entry.label)) end
    end

    -- Sandbox adds category headers even when no tools survived the filter.
    -- A hidden header alone would reappear when the player clears the quick filter.
    local hidden = hideAdminUtilities()
    for _, sheet in ipairs(menu:GetToolMenu():GetItems()) do
        for _, category in ipairs(sheet.Panel.List:GetCanvas():GetChildren()) do
            if #category:GetChildren() == 1 or (hidden and category:GetCookieName() == hidden) then
                category:Remove()
            end
        end
    end
end

local function filterSearch(_, content)
    -- The main spawnlist search otherwise includes every provider, even for hidden tabs.
    if not content.ContentNavBar or not IsValid(content.ContentNavBar.Search) then return end
    local providers = { "props", "tools" }
    for _, id in ipairs(searchTabs) do
        if rules:IsAllowed(builtGroup, "Tabs", id) then providers[#providers + 1] = id end
    end
    content.ContentNavBar.Search.m_strSearchType = providers
end

local function refresh()
    if builtConfig == BW.Config and builtGroup == group() then
        local changed = false
        for mode, enabled in pairs(builtTools) do
            if enabled ~= rules:BuildToolEnabled(mode) then changed = true break end
        end
        if not changed then return end
    end
    local menu = g_SpawnMenu
    --- Sandbox owns the window and flags any outstanding spawnlist changes.
    ---@cast menu BWSandboxSpawnMenu
    if not IsValid(menu) or menu.m_UnsavedModifications then return end
    -- Rebuild synchronously before Sandbox opens the panel, once the player's role is known.
    concommand.Run(LocalPlayer(), "spawnmenu_reload", {}, "")
end

--- Schedules a rebuild on the next safe menu open after a Utilities registration changes. Client only. Returns nothing.
function MODULE:Invalidate()
    builtConfig = nil
end

--- Installs filters for initial creation, manual reloads and role changes. Client only. Returns nothing.
function MODULE:Init()
    local restrictions = BW.Loader.Modules.spawnrestrictions
    --- The loader starts the shared policy before registering the client filters.
    ---@cast restrictions BWSpawnRestrictions
    rules = restrictions
    builtConfig = nil
    self:Hook("PreReloadToolsMenu", prepare)
    self:Hook("SpawnMenuCreated", created)
    self:Hook("PopulateContent", filterSearch)
    self:Hook("SpawnMenuOpen", refresh)
end

--- Restores Sandbox registrations and the original tool visibility on reload. Client only. Returns nothing.
function MODULE:Shutdown()
    restoreTabs()
    restoreTools()
    for id in pairs(registered) do self:UnregisterTab(id) end
end
