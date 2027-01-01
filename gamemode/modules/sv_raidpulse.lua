---@class BWRaidPulse : BWModule # Server authority for a raid's single-use EMP and equipment scans.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Raid Pulses"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "raids", "ownership", "shop", "notify" }

local raids, ownership, shop, channel

local function defending(ent, raid)
    if not IsValid(ent) or ent:IsMarkedForDeletion() or ent:Health() <= 0 then return false end
    local _, key = ownership:GetObjectOwner(ent)
    return key and raid.defense.members[key] ~= nil and raids:Active(key) == raid
end

local function sendScan(raid, targets, duration)
    local recipients = {}
    local values = { count = #targets, seconds = duration }
    for _, ply in ipairs(player.GetHumans()) do
        local key = ownership:GetKey(ply)
        if key and raid.attack.members[key] and raids:Active(key) == raid then
            recipients[#recipients + 1] = ply
            ply:Notify(BW.NotifyType.Info, string.Interpolate(BW.TextFor(ply).Machines.Scanned, values))
        end
    end
    if #recipients == 0 then return end
    -- Positions survive PVS culling without transmitting or following the actual equipment.
    local expires = CurTime() + duration
    for first = 1, #targets, 128 do
        local last = math.min(first + 127, #targets)
        net.Start(channel)
        net.WriteUInt(raid.id, 32)
        net.WriteFloat(expires)
        net.WriteUInt(last - first + 1, 8)
        for i = first, last do
            local ent = targets[i]
            net.WriteUInt(ent:GetCreationID(), 32)
            net.WriteVector(ent:WorldSpaceCenter())
            net.WriteString(ent:GetClass())
        end
        net.Send(recipients)
    end
end

--- Sample the current defending roster once at activation or fuse expiry. Server only. Returns nothing.
---@param device BWRaidDevice # Intact device with a consumed receipt and authenticated operator.
---@param owner Player # Attacker who triggered the effect.
---@param raid table # Original active conflict, rechecked before any targets are collected.
function MODULE:Fire(device, owner, raid)
    if not raid or not IsValid(device) or device:IsMarkedForDeletion() or device:Health() <= 0
        or not IsValid(owner) or device.operator ~= owner or device.raidID ~= raid.id then return end
    local key = ownership:GetKey(owner)
    if not key or not raid.attack.members[key] or raids:Active(key) ~= raid then return end
    local cfg, center = device.Machine, device:GetPos()
    local scan = device:GetClass() == "bw_raid_scanner"
    local targets = scan and {}
    local count, expires = 0, CurTime() + cfg.Duration
    for _, ent in ipairs(ents.FindInSphere(center, cfg.Radius)) do
        if IsValid(ent) and (ent.IsBWElectric or scan and ent.IsBWStorage)
            and center:DistToSqr(ent:GetPos()) <= cfg.Radius ^ 2
            and shop:ActiveReceipt(ent) and defending(ent, raid) then
            count = count + 1
            if scan then
                targets[count] = ent
            else
                -- Keep the independent EMP skill, manual switch and battery state intact.
                self.State.outages[ent] = raid
                ent:SetNWFloat("bw_BombEMP", math.max(expires, ent:GetNWFloat("bw_BombEMP", 0)))
            end
        end
    end
    local fx = EffectData()
    fx:SetOrigin(device:WorldSpaceCenter())
    fx:SetNormal(vector_up)
    fx:SetScale(1)
    util.Effect(scan and "cball_bounce" or "StunstickImpact", fx, true, true)
    sound.Play(scan and "npc/scanner/scanner_scan2.wav" or "weapons/physcannon/superphys_launch1.wav", center, 70, 105, 0.5)
    if scan then
        sendScan(raid, targets, cfg.Duration)
    else
        owner:Notify(BW.NotifyType.Info, string.Interpolate(BW.TextFor(owner).Machines.EMP, { count = count }))
    end
end

local function restore(mod, ended)
    for ent, raid in pairs(mod.State.outages) do
        if not IsValid(ent) then
            mod.State.outages[ent] = nil
        elseif ended and ended.ID == raid.id or not defending(ent, raid) or ent:GetNWFloat("bw_BombEMP", 0) <= CurTime() then
            ent:SetNWFloat("bw_BombEMP", 0)
            mod.State.outages[ent] = nil
        end
    end
end

--- Remove outages after a transfer or an early raid end. Server only. Returns nothing.
function MODULE:Init()
    local modules = BW.Loader.Modules
    raids, ownership, shop = modules.raids, modules.ownership, modules.shop
    self.State.outages = self.State.outages or {}
    channel = BW.Config.RaidPulse.Channel
    util.AddNetworkString(channel)
    self:Hook("BW.RaidEnded", restore)
    self:Timer("Restore", 0.5, 0, restore)
end
