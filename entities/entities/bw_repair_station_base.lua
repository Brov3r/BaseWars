if SERVER then AddCSLuaFile() end

---@class BWRepairStation : BWMachine # Repairs damaged property from the owner balance.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_machine_base"
ENT.PrintName = BW.Config.Text.Entities.Electric
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true

if CLIENT then return end

local function repairAmount(target, station)
    local now = CurTime()
    if (target.BWStationRepairAt or 0) > now then return end
    local maximum, hp = target:GetMaxHealth(), target:Health()
    if hp >= maximum then return end
    local cfg = station.Machine
    local damage = BW.Loader.Modules.skillbuild.State.buildings[target]
    if damage and damage.hurt and now - damage.hurt < cfg.CombatTime then
        local cap = math.floor(maximum * cfg.Cap / 100)
        if hp < cap then return math.min(cfg.CombatRate, cap - hp) end
        return
    end
    return math.min(cfg.Rate + station:GetUpgradeLevel() - 1, maximum - hp)
end

--- Pays for one pulse from the station owner's wallet. Server only. Returns nothing.
---@param owner Player # Online owner of both the station and the selected property.
---@param key string # Verified account key for any compensating credit.
---@param modules table # Live structural damage and payment services.
function ENT:RunMachine(owner, key, modules)
    if not modules.skillbuild then return end
    local target, amount = self:MaintenanceTarget(owner, repairAmount)
    local blocked = false
    if target and type(amount) == "number" then
        local price = self.Machine.Cost
        local balance = owner:GetMoney()
        amount = math.min(amount, math.floor((tonumber(balance) or 0) / price))
        local cost = amount * price
        if amount <= 0 or not owner:RemoveMoney(cost, "Repair station") then
            blocked = true
        else
            -- A payment callback can remove or transfer the target before the debit returns.
            local restored = 0
            if IsValid(target) and not target:IsMarkedForDeletion() and target:Health() > 0
                and IsValid(self) and self:MachineOwner() == owner and modules.ownership:GetObjectOwner(target) == owner then
                restored = math.min(amount, repairAmount(target, self) or 0)
                if restored > 0 then
                    target.BWStationRepairAt = CurTime() + 1
                    target:SetHealth(target:Health() + restored)
                end
            end
            if restored < amount then
                local ok, err = modules.database:AddPlayerData(IsValid(owner) and owner or key, "Money",
                    (amount - restored) * price, "Cancelled station repair")
                if not ok then BW.Log.error("[Repair Station]", "Refund failed", err) end
            end
        end
    end
    if IsValid(self) and self:GetNWBool("bw_Blocked", false) ~= blocked then self:SetNWBool("bw_Blocked", blocked) end
end
