---@class BWScoreboardModule : BWModule # Owns the client scoreboard while the Tab binding is held.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Scoreboard"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "factions", "playerdata", "reputation" }

---@type BWScoreboard? # Reuse avatars and scroll position between presses until the module stops.
local window

local function show()
    if not BW.Config.Scoreboard.Enabled or not IsValid(LocalPlayer()) then return end
    -- VGUI copies methods onto each instance, so a refreshed panel needs fresh row callbacks.
    if window and IsValid(window) and window.Init ~= vgui.GetControlTable("BWScoreboard").Init then
        window:Remove()
        window = nil
    end
    if not window or not IsValid(window) then
        local panel = vgui.Create("BWScoreboard")
        --- The loader registers the client panel before activating this module.
        ---@cast panel BWScoreboard
        window = panel
    end
    window:Show()
    window:MakePopup()
    window:SetKeyboardInputEnabled(false)
    return true
end

local function hide()
    if window and IsValid(window) then window:Hide() end
end

--- Only suppresses the stock scoreboard when BaseWars opens its own panel. Client only. Returns nothing.
function MODULE:Init()
    self:Hook("ScoreboardShow", show)
    self:Hook("ScoreboardHide", hide)
end

--- Releases the popup and its player callbacks before a reload. Client only. Returns nothing.
function MODULE:Shutdown()
    if window and IsValid(window) then window:Remove() end
    window = nil
end
