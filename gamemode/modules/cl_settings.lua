--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Settings"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "menu", "graphics" }

local gear = Material("icon16/cog.png", "smooth")
---@type BWMenuModule? # Registry that owns the F4 settings category while this module is active.
local menu

local function open(page, window)
    page:Activate(window)
end

--- Registers personal graphics preferences separately from staff diagnostics. Client only. Returns nothing.
function MODULE:Init()
    menu = assert(BW.Loader.Modules.menu)
    local label = BW.Config.Text.Menu.Settings
    menu:RegisterCategory("settings", {
        Label = label,
        Icon = gear,
        Order = 200,
        Tabs = {
            {
                ID = "settings", Label = BW.Config.Text.Graphics.Title, Icon = "icon16/monitor.png",
                Panel = "BWGraphicsSettings", Open = open
            },
            {
                ID = "settings.interface", Label = BW.Config.Text.Graphics.Interface.Title,
                Icon = "icon16/textfield.png", Panel = "BWInterfaceSettings", Open = open
            }
        }
    })
end

--- Releases the settings category on reload. Client only. Returns nothing.
function MODULE:Shutdown()
    if menu then menu:UnregisterCategory("settings") end
    menu = nil
end
