--- Toggles the local shoulder camera from chat or the console. Client only. Returns nothing.
---@param ply Player # Local player who requested the perspective change.
return function(ply)
    local camera = assert(BW.Loader.Modules.thirdview, "ThirdView is unavailable")
    --- Resolve the active camera at invocation so a hot reload cannot leave a stale reference.
    ---@cast camera BWThirdView
    camera:Toggle(ply)
end
