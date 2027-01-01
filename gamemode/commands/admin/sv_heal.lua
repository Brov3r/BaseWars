--- The filename supplies the command name. The registry reads Text.Admin.Help.heal and Text.Admin.Actions.heal.
---@return BWAdminCommand definition # Reusable example of an optional target and a multi-select health column.
return function()
    return {
        Role = "admin", Args = "self", Provider = "adminactions", Console = true,
        Multi = true, Column = "health",
        Run = function(_, target)
            if not target:Alive() then return false end
            target:SetHealth(target:GetMaxHealth())
            return true
        end
    }
end
