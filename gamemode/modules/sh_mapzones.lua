---@class BWMapZones : BWModule # Shares height boundaries between server damage and local hazard feedback.
---@field DamageCustom? integer # Server-only marker distinguishing zone damage from other world hits.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Map Zones"
MODULE.Author = "Brov3r"
MODULE.Dependencies = CLIENT and { "notify" } or {}

local settings, zone, apply

local function finite(value)
    return type(value) == "number" and value > -math.huge and value < math.huge
end

local function getZone(cfg)
    if not cfg.Enabled then return end
    local name = game.GetMap():lower()
    local limits = cfg.Maps[name]
    if not limits then return end

    local low, high = limits.MinZ, limits.MaxZ
    if low == nil and high == nil then return end
    if (low ~= nil and not finite(low)) or (high ~= nil and not finite(high))
        or (low and high and low >= high) then
        BW.Log.error("[MapZones]", "Invalid height limits for", name)
        return
    end
    return limits
end

-- Use the player origin on both realms so crouching and third-person cameras cannot move the boundary.
local function signedDistance(ply)
    if not IsValid(ply) or not ply:Alive() or ply:Team() == TEAM_SPECTATOR
        or ply:GetObserverMode() ~= OBS_MODE_NONE then return 0 end

    local z = ply:GetPos().z
    if zone.MinZ and z < zone.MinZ then return z - zone.MinZ end
    if zone.MaxZ and z > zone.MaxZ then return z - zone.MaxZ end
    return 0
end

if SERVER then
    MODULE.DamageCustom = 47803
    local timerID

    local function damagePlayers()
        if not timerID then return end
        local world = game.GetWorld()
        for _, ply in player.Iterator() do
            local offset = signedDistance(ply)
            if offset ~= 0 then
                local steps = math.floor(math.abs(offset) / settings.StepSize)
                local amount = settings.BaseDamage + steps * settings.StepDamage
                if amount > 0 then
                    local info = DamageInfo()
                    info:SetAttacker(world)
                    info:SetInflictor(world)
                    info:SetDamageType(offset < 0 and DMG_NERVEGAS or DMG_GENERIC)
                    info:SetDamageCustom(MODULE.DamageCustom)
                    info:SetDamage(amount)
                    info:SetDamagePosition(ply:GetPos())
                    ply:TakeDamageInfo(info)
                end
            end
        end
    end

    apply = function(mod)
        if zone and (not finite(settings.Interval) or settings.Interval <= 0
            or not finite(settings.StepSize) or settings.StepSize <= 0
            or not finite(settings.BaseDamage) or settings.BaseDamage < 0
            or not finite(settings.StepDamage) or settings.StepDamage < 0) then
            BW.Log.error("[MapZones]", "Invalid damage interval, step size or damage amount")
            zone = nil
        end
        if not zone then
            if timerID then timer.Remove(timerID) end
            timerID = nil
            return
        end
        timerID = mod:Timer("Damage", settings.Interval, 0, damagePlayers)
    end
else
    local gas, origin, clouds, repeats
    local halfSize, size = 16384, 32768

    local function drawGas(_, depth, skybox, sky3D)
        if not gas or gas.SurfaceAlpha <= 0 or depth or sky3D or (skybox and sky3D == nil) then return end
        local distance = math.abs(EyePos().z - origin.z)
        if distance >= gas.DrawDistance then return end

        local color = BW.Config.Colors.MapGas
        local alpha = gas.SurfaceAlpha * math.min(1, 4 * (1 - distance / gas.DrawDistance))
        local drift = CurTime() * gas.Speed / gas.TileSize
        local u, v = drift % 1, (drift * 0.35) % 1
        cam.Start3D2D(origin, angle_zero, 1)
            surface.SetMaterial(clouds)
            surface.SetDrawColor(color.r, color.g, color.b, alpha)
            surface.DrawTexturedRectUV(-halfSize, -halfSize, size, size, u, v, u + repeats, v + repeats)
            -- A second scale breaks up visible tiling without a refraction pass or particles.
            if BW.Graphics and BW.Graphics.Values.Effects >= 2 then
                local tiles = repeats * 1.65
                surface.SetDrawColor(color.r, color.g, color.b, alpha * 0.65)
                surface.DrawTexturedRectUV(-halfSize, -halfSize, size, size, -v, u, tiles - v, tiles + u)
            end
        cam.End3D2D()
    end

    local function warnAndTint(mod)
        if not zone then return end
        local ply = LocalPlayer()
        local offset = signedDistance(ply)
        if offset == 0 then
            mod.State.side = nil
            return
        end

        local side = offset < 0 and "Below" or "Above"
        if mod.State.side ~= side then
            mod.State.side = side
            ply:Notify(BW.NotifyType.Warning, BW.TextFor(ply).MapZones[side])
        end
        if not gas or offset > 0 or gas.OverlayAlpha <= 0 then return end
        local color = BW.Config.Colors.MapGas
        local alpha = gas.OverlayAlpha * math.min(1, -offset / gas.FadeDepth)
        surface.SetDrawColor(color.r, color.g, color.b, alpha)
        surface.DrawRect(0, 0, ScrW(), ScrH())
    end

    apply = function(mod)
        gas = nil
        if not zone then
            mod.State.side = nil
            return
        end
        mod:Hook("HUDPaintBackground", warnAndTint)
        local cfg = settings.Gas
        if not zone.MinZ or zone.DrawGas == false or not cfg.Enabled then return end
        if not finite(cfg.TileSize) or cfg.TileSize <= 0 or not finite(cfg.FadeDepth) or cfg.FadeDepth <= 0
            or not finite(cfg.DrawDistance) or cfg.DrawDistance <= 0 or not finite(cfg.Speed)
            or not finite(cfg.SurfaceAlpha) or cfg.SurfaceAlpha < 0 or cfg.SurfaceAlpha > 255
            or not finite(cfg.OverlayAlpha) or cfg.OverlayAlpha < 0 or cfg.OverlayAlpha > 255 then
            BW.Log.error("[MapZones]", "Invalid gas scale, distance, speed or opacity")
            return
        end
        gas = cfg
        if gas.SurfaceAlpha <= 0 then return end
        if not clouds then
            local texture = file.Exists("materials/nature/forest_clouds001a.vtf", "GAME")
                and "nature/forest_clouds001a" or "nature/cloudshadow"
            clouds = CreateMaterial("bw_mapzone_gas", "UnlitGeneric", {
                ["$basetexture"] = texture, ["$translucent"] = 1, ["$nocull"] = 1,
                ["$vertexcolor"] = 1, ["$vertexalpha"] = 1
            })
        end
        origin, repeats = Vector(0, 0, zone.MinZ), size / gas.TileSize
        mod:Hook("PostDrawTranslucentRenderables", drawGas)
    end
end

local function configure(mod)
    if settings == BW.Config.MapZones then return end
    settings = BW.Config.MapZones
    zone = getZone(settings)
    apply(mod)
end

--- Activates only the current map's rules and follows shared config replacements. Shared. Returns nothing.
function MODULE:Init()
    settings = nil
    configure(self)
    self:Hook("OnReloaded", configure)
end
