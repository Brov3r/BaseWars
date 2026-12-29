--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Dashboard"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "menu", "playerdata" }

---@type BWMenuModule? # Registry that owns the dashboard entry while the module is active.
local menu

--- Registers the first standalone F4 page. Client only. Returns nothing.
function MODULE:Init()
    menu = assert(BW.Loader.Modules.menu)
    menu:Register("dashboard", {
        Label = BW.Config.Text.Dashboard.Title,
        Icon = "icon16/house.png",
        Order = -100,
        Panel = "BWDashboard",
        Open = function(page, window)
            --- The registered panel receives the window's current font scale after layout.
            ---@cast page BWDashboard
            page:Setup(window.Fonts)
        end
    })
end

--- Releases the page before reloading its profile readers. Client only. Returns nothing.
function MODULE:Shutdown()
    if menu then menu:Unregister("dashboard") end
    menu = nil
end
