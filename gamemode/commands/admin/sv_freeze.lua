return function(modules)
    return {
        Role = "moderator", Args = "target duration", Provider = "adminphysgun", Console = true,
        Multi = true, Column = "life", OptionalDuration = true,
        Run = function(_, target, seconds) return modules.adminphysgun.Freeze(target, seconds) end
    }
end
