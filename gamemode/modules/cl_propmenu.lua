---@class BWPropGrid : DScrollPanel # Sandbox content container used for read-only model icons.
---@field SetTriggerSpawnlistChange fun(self: BWPropGrid, enabled: boolean) # False disables editing and spawnlist notifications.

--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Props"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "spawnmenu", "prophealth" }

---@type BWSpawnMenu? # Registry that owns the props tab while this module is active.
local menu
---@type BWPropHealth # Shared health and destructibility rules for the displayed models.
local props

local function createProps()
    local grid = vgui.Create("ContentContainer")
    --- Sandbox registers this panel alongside the standard model browser.
    ---@cast grid BWPropGrid
    grid:SetTriggerSpawnlistChange(false)

    local text = BW.Config.Text.SpawnMenu
    for _, entry in ipairs(props:Models()) do
        local path = entry.Model
        local icon = spawnmenu.CreateContentIcon("model", grid, { model = path })
        if IsValid(icon) then
            local health, destructible = props:Settings(path)
            local template = destructible and text.PropHealth or text.PropIndestructible
            icon:SetTooltip(string.Interpolate(template, { model = icon:GetTooltip(), health = health }))
        end
    end
    return grid
end

--- Registers the curated model browser before the Sandbox tabs. Client only. Returns nothing.
function MODULE:Init()
    menu = assert(BW.Loader.Modules.spawnmenu)
    props = assert(BW.Loader.Modules.prophealth)
    menu:RegisterTab("props", {
        Label = BW.Config.Text.SpawnMenu.Props,
        Icon = "icon16/bricks.png",
        Order = -math.huge,
        Create = createProps
    })
end

--- Releases the tab before the registry reloads. Client only. Returns nothing.
function MODULE:Shutdown()
    if menu then menu:UnregisterTab("props") end
    menu = nil
end
