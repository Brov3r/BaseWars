---@class BWWeaponBin : BWModule # Binds each one-time menu to its source and original case objects.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Weapon Bin"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "shop", "pickups", "requeststats" }

local channel, receiver
local sessions, nextRequest = {}, {}

--- Sends a private snapshot, preserving entry identity when other users withdraw. Server only. Returns nothing.
---@param ply Player # Nearby player who pressed use on the bin.
---@param bin BWStorage # Container authorized for this use.
---@param cases BWStoredCase[] # Nonempty list belonging to the current purchase.
function MODULE:Open(ply, bin, cases)
    local token = ((self.State.token or 0) + 1) % 4294967296
    self.State.token = token
    local session = { bin = bin, token = token }
    sessions[ply] = session
    net.Start(channel)
    net.WriteUInt(token, 32)
    net.WriteEntity(bin)
    net.WriteUInt(#cases, 8)
    net.WriteUInt(bin:GetCaseCapacity(), 8)
    for i, entry in ipairs(cases) do
        session[i] = entry
        net.WriteString(entry.class)
        net.WriteUInt(entry.ammo, 31)
    end
    net.Send(ply)
end

local function receive(bits, ply)
    if not IsValid(ply) or not ply:IsPlayer() or not ply:IsConnected() then return "denied" end
    local now = CurTime()
    if (nextRequest[ply] or 0) > now then return "limited" end
    nextRequest[ply] = now + 0.2
    if bits ~= 40 then return "invalid" end
    local session = sessions[ply]
    if not session or net.ReadUInt(32) ~= session.token then return "denied" end
    sessions[ply] = nil
    local entry = session[net.ReadUInt(8)]
    if not entry then return "invalid" end
    local bin = session.bin
    if not IsValid(bin) or not bin.IsBWStorage or bin.Storage ~= "cases" or not bin:CanUse(ply) then return "denied" end
    bin:TakeCase(ply, entry)
end

--- Registers the private selection channel and clears departed users. Server only. Returns nothing.
function MODULE:Init()
    channel = BW.Config.Equipment.BinMessage
    util.AddNetworkString(channel)
    receiver = BW.Loader.Modules.requeststats:Watch(channel, receive)
    net.Receive(channel, receiver)
    self:Hook("PlayerDisconnected", function(_, ply)
        sessions[ply], nextRequest[ply] = nil, nil
    end)
end

--- Invalidates open selections and releases the receiver on refresh. Server only. Returns nothing.
function MODULE:Shutdown()
    if channel and net.Receivers[channel:lower()] == receiver then net.Receivers[channel:lower()] = nil end
    sessions, nextRequest = {}, {}
end
