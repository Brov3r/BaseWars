--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Settings"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "menu" }

local gear = Material("icon16/cog.png", "smooth")
---@type BWMenuModule? # Registry that owns the F4 settings category while this module is active.
local menu

--- Registers an empty settings page in the F4 sidebar. Client only. Returns nothing.
function MODULE:Init()
    menu = assert(BW.Loader.Modules.menu)
    local label = BW.Config.Text.Menu.Settings
    menu:RegisterCategory("settings", {
        Label = label,
        Icon = gear,
        Order = 200,
        Tabs = {
            { ID = "settings", Label = label, Icon = gear, Panel = "Panel" }
        }
    })
end

--- Releases the settings category on reload. Client only. Returns nothing.
function MODULE:Shutdown()
    if menu then menu:UnregisterCategory("settings") end
    menu = nil
end
