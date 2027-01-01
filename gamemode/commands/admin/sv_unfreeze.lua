return function(modules)
    return {
        Role = "moderator", Args = "target", Provider = "adminphysgun", Console = true,
        Multi = true, Column = "life",
        Run = function(_, target) return modules.adminphysgun.Unfreeze(target) end
    }
end
