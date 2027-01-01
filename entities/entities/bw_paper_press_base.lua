if SERVER then AddCSLuaFile() end

---@class BWPaperPress : BWMachine # Supplies sheets to nearby owned printers.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_machine_base"
ENT.PrintName = BW.Config.Text.Entities.Electric
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true

if CLIENT then return end

--- Sends one sheet to the least stocked printer, rotating ties to avoid starving empty printers. Server only. Returns nothing.
---@param owner Player # Current online press owner.
---@param key string # Verified account key of the owner.
---@param modules table # Live server modules for ownership and receipt checks.
function ENT:RunMachine(owner, key, modules)
    self.work = (self.work or 0) + 1
    if self.work < self.Machine.Interval then return end
    self.work = 0

    local origin, radius = self:GetPos(), self:GetMachineRange()
    local selected, stock = nil, BW.Config.Printing.Capacity
    for _, ent in ipairs(ents.FindInSphere(origin, radius)) do
        if ent.Printer and ent.GetPaper and origin:DistToSqr(ent:GetPos()) <= radius * radius
            and modules.shop:ActiveReceipt(ent) and modules.ownership:GetObjectOwner(ent) == owner then
            --- Only printers with live receipts and a paper reservoir reach selection.
            ---@cast ent BWPrinter
            local count = ent:GetPaper()
            if count < stock or count == stock and selected and (ent.lastSheet or 0) < (selected.lastSheet or 0) then
                selected, stock = ent, count
            end
        end
    end
    if selected then
        selected:SetNWInt("bw_Paper", stock + 1)
        selected.lastSheet = CurTime()
    end
end
