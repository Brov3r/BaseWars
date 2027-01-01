return function(modules)
    return {
        Role = "admin", Args = "account warning", Provider = "adminmoderation", Console = true,
        Run = function(_, target, id)
            local args = { type(target) == "string" and target or modules.ownership:GetKey(target), id }
            if not modules.database:QueryValue("SELECT 1 FROM bw_admin_warnings WHERE account=? AND id=?", args) then
                return false
            end
            return modules.database:Query("DELETE FROM bw_admin_warnings WHERE account=? AND id=?", args) ~= nil
        end
    }
end
