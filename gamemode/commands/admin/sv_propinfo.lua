return function(modules)
    return {
        Role = "moderator", Provider = "adminactions", Announce = false, Audit = false,
        Run = function(ply)
            local ent = ply:GetEyeTrace().Entity
            if not modules.propprotection:IsProtectedObject(ent)
                or ply:GetPos():DistToSqr(ent:GetPos()) > 1024 ^ 2 then return false end
            local owner, key = modules.ownership:GetObjectOwner(ent)
            local t = BW.TextFor(ply).Admin
            local identity = t.World
            if BW.IsHidden(owner, ply) then identity = t.Anonymous
            elseif key then
                identity = string.Interpolate(t.PropOwner, {
                    name = IsValid(owner) and owner:Nick() or t.OfflineTarget, id = key
                })
            end
            return string.Interpolate(t.PropInfo, {
                index = ent:EntIndex(), class = ent:GetClass(), model = ent:GetModel() or "",
                hp = ent:Health(), max = ent:GetMaxHealth(), owner = identity
            })
        end
    }
end
