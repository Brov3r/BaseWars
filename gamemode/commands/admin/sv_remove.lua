return function(modules)
    return {
        Role = "admin", Provider = "adminactions",
        Run = function(ply)
            if modules.raids and modules.raids:InRaid(ply) then return false end
            local ent = ply:GetEyeTrace().Entity
            if not modules.propprotection:IsProp(ent) or ent:CreatedByMap()
                or ply:GetPos():DistToSqr(ent:GetPos()) > 1024 ^ 2 then return false end
            local owner = modules.ownership:GetObjectOwner(ent)
            if owner ~= ply and not modules.admin:CanTarget(ply, owner) then return false end
            ent:Remove()
            return true
        end
    }
end
