if SERVER then AddCSLuaFile() end

---@class BWDonationBox : BWStorage # Owner-only wallet collection with a public, per-box donor ranking.
---@field donations? table<string, number|string> # Lifetime amounts keyed by the original dropper, created on the first deposit.
---@field bestDonation? number|string # Highest lifetime contribution, including amounts already collected.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "bw_storage_base"
ENT.PrintName = BW.Config.Text.Shop.Items.bw_donation_box
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.BWInfoHeight = 24

if SERVER then
    local storage = baseclass.Get("bw_storage_base")

    --- Accepts only paid voluntary drops, including merges from the same donor. Server only.
    ---@param other Entity # Object touching the box.
    ---@return boolean accepted # False for loot, withdrawals, printer output or reserved stacks.
    function ENT:CanInteract(other)
        return other.BWDonor ~= nil and storage.CanInteract(self, other)
    end

    --- Updates the lifetime leader only after the refund journal accepts a deposit. Server only. Returns nothing.
    ---@param drop BWMoneyPickup # Funded stack carrying the original donor's key and display name.
    ---@param amount number|string # Exact positive value just added to the balance.
    function ENT:RecordDonation(drop, amount)
        local big, key = BW.Loader.Modules.bigint, drop.BWDonor
        if not key or not drop.BWDonorName then return end
        self.donations = self.donations or {}
        local sum = big.Add(self.donations[key] or 0, amount)
        self.donations[key] = sum
        -- The first contributor to reach a tied total keeps the lead.
        if big.Compare(sum, self.bestDonation or 0) <= 0 then return end
        self.bestDonation = sum
        self:SetNWString("bw_TopDonor", drop.BWDonorName)
        self:SetNWString("bw_TopDonation", big.Decimal(sum))
    end

    --- Restricts collection to the current owner even when other equipment is shared. Server only.
    ---@param ply Player # Player requesting the entire balance.
    ---@return boolean allowed # False outside reach, while restricted or for any non-owner.
    function ENT:CanUse(ply)
        local ownership = BW.Loader.Modules.ownership
        return ownership ~= nil and storage.CanUse(self, ply) and ownership:GetObjectOwner(self) == ply
    end

    --- Credits the owner's wallet directly so a bystander cannot intercept the withdrawal. Server only. Returns nothing.
    ---@param ply Player # Nearby owner verified by CanUse.
    function ENT:OnUse(ply)
        local modules, now = BW.Loader.Modules, CurTime()
        local receipt = modules.shop and modules.shop:ActiveReceipt(self)
        if not receipt or not modules.refunds or (ply.BWStorageReady or 0) > now then return end
        ply.BWStorageReady = now + 0.35
        local amount, text = receipt.deposit or 0, BW.TextFor(ply).Donations
        if amount == 0 then return ply:Notify(BW.NotifyType.Info, BW.TextFor(ply).Storage.Empty) end
        if not modules.refunds:SetDeposit(self, receipt, 0, ply) then
            return ply:Notify(BW.NotifyType.Error, text.Failed)
        end
        ply:Notify(BW.NotifyType.Success, string.Interpolate(text.Collected, {
            currency = BW.Config.Economy.Currency, amount = modules.bigint.Decimal(amount)
        }))
    end
    return
end

local award = Material("icon16/award_star_gold_1.png", "smooth")
local coins = Material("icon16/coins.png", "smooth")
local front, back = Vector(16.24, 0, 0), Vector(-16.24, 0, 0)
local forward, reverse = Angle(0, 90, 90), Angle(0, -90, 90)

--- Shows the same sign on both broad faces of the stock box. Client only. Returns nothing.
---@param flags number # Studio flags passed to the normal equipment draw call.
function ENT:Draw(flags)
    self:DrawEquipment(flags)
    local eye = EyePos()
    if eye:DistToSqr(self:GetPos()) > 800 * 800 then return end
    local info = BW.Loader.Modules.entityinfo
    if not info then return end
    local ui, colors, text = BW.MenuUI, BW.Config.Colors, BW.Config.Text.Donations
    local fonts = BW.Loader.Fonts.Menu[5]
    local name = self:GetNWString("bw_TopDonor", "")
    local sign = self.sign
    if not sign or sign.config ~= BW.Config or sign.name ~= name then
        sign = {
            config = BW.Config, name = name, balance = {}, top = {},
            donor = ui.Fit(name, fonts.Body, 206),
            hint = string.Interpolate(text.Hint, { prefix = BW.Config.Commands.ChatPrefix })
        }
        self.sign = sign
    end
    info:CashValue(sign.balance, self:GetNWString("bw_Storage", "0"))
    info:CashValue(sign.top, self:GetNWString("bw_TopDonation", "0"))
    local facing = self:WorldToLocal(eye).x > 0
    cam.Start3D2D(self:LocalToWorld(facing and front or back), self:LocalToWorldAngles(facing and forward or reverse), 0.09)
        ui.Rect(colors.Background, -196, -108, 392, 216)
        ui.Rect(colors.Success, -196, -108, 392, 4)
        ui.Icon(coins, -178, -78, 20)
        ui.Caption(self.PrintName, fonts.Name, -146, -78, colors.Text)
        ui.Caption(sign.balance.value, fonts.Symbol, 0, -36, colors.Success, TEXT_ALIGN_CENTER)
        ui.Rect(colors.Surface, -182, 0, 364, 66)
        ui.Icon(award, -170, 17, 18)
        ui.Caption(text.Leader, fonts.Small, -144, 17, colors.Warning)
        ui.Caption(name ~= "" and sign.donor or text.First, fonts.Body, -168, 45, colors.Text)
        if name ~= "" then ui.Caption(sign.top.value, fonts.Body, 168, 45, colors.Warning, TEXT_ALIGN_RIGHT) end
        ui.Caption(sign.hint, fonts.Detail, 0, 86, colors.TextMuted, TEXT_ALIGN_CENTER)
    cam.End3D2D()
end
