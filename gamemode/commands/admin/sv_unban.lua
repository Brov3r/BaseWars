return function(modules)
    return {
        Role = "admin", Args = "steam", Provider = "adminmoderation", Console = true,
        Run = function(_, id)
            if not modules.database:QueryValue("SELECT 1 FROM bw_admin_bans WHERE account=?", { id }) then return false end
            return modules.database:Query("DELETE FROM bw_admin_bans WHERE account=?", { id }) ~= nil
        end
    }
end
