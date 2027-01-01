if SERVER then AddCSLuaFile() end

---@class BWCashCollector : BWMachine # Collects matching printer cash into an owned bank.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_machine_base"
ENT.PrintName = BW.Config.Text.Entities.Electric
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true

if CLIENT then return end

local function nearestBank(modules, owner, origin, distance)
    local banks = modules.shop.State.bw_bank
    if not banks then return end
    local nearest
    for bank in pairs(banks) do
        if modules.shop:ActiveReceipt(bank) then
            local squared = origin:DistToSqr(bank:GetPos())
            if squared <= distance and modules.ownership:GetObjectOwner(bank) == owner then
                nearest, distance = bank, squared
            end
        end
    end
    return nearest
end

--- Lets the bank commit each real pickup through its normal deposit and refund path. Server only. Returns nothing.
---@param owner Player # Online owner shared by the collector and destination bank.
---@param key string # Account key stamped on new printer cash before its release.
---@param modules table # Live ownership and shop modules.
function ENT:RunMachine(owner, key, modules)
    local origin, radius = self:GetPos(), self:GetMachineRange()
    local bank = nearestBank(modules, owner, origin, radius * radius)
    if self:GetNWBool("bw_Blocked", false) ~= (not bank) then self:SetNWBool("bw_Blocked", not bank) end
    if not bank then return end
    for _, drop in ipairs(ents.FindInSphere(origin, radius)) do
        if drop.BWPrinterOwner == key and drop:GetClass() == "spawned_money" and not drop:IsPlayerHolding()
            and origin:DistToSqr(drop:GetPos()) <= radius * radius then
            if not modules.shop:ActiveReceipt(bank) or modules.ownership:GetObjectOwner(bank) ~= owner then return end
            bank:StartTouch(drop)
        end
    end
end
