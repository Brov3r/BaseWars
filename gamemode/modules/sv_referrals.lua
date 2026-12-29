---@class BWReferralPlayer : Player # Online recipient with the notification method installed by the notify module.
---@field Notify fun(self: BWReferralPlayer, id: integer, text: string) # Displays a private referral payout message.

---@class BWReferrals : BWModule # Tracks invitation progress and awards both participants on completion.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Referrals"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "database", "playtime", "notify" }

---@type BWDatabase # Persistent profile and referral storage on this server.
local db
---@type BWPlayTime # Includes online seconds since the last periodic save.
local playtime
local pending = {}
local lookup = "SELECT inviter, started, required, paid FROM bw_referrals WHERE guest = ?"

local function personalCode(id)
    for _ = 1, 4 do
        local code, err = db:QueryValue("SELECT code FROM bw_invite_codes WHERE owner = ?", { id })
        if code or err then return code end
        -- Both columns are unique. A collision never reassigns another player's code.
        if not db:Query("INSERT OR IGNORE INTO bw_invite_codes VALUES (?, upper(hex(randomblob(4))))", { id }) then
            return nil
        end
    end
end

local function notify(id, money)
    local ply = player.GetBySteamID64(id)
    if not IsValid(ply) then return end
    --- The notify dependency is active for every connected recipient.
    ---@cast ply BWReferralPlayer
    local economy = BW.Config.Economy
    local amount = string.Interpolate(BW.Config.Text.HUD.Balance, {
        currency = economy.Currency, amount = string.Comma(money, economy.Separator)
    })
    ply:Notify(BW.NotifyType.Success, string.Interpolate(BW.Config.Text.Rewards.Invite.Payout, { amount = amount }))
end

local function complete(id, row, seconds)
    if not row or row.paid ~= 0 or seconds - row.started < row.required then return end
    local cfg = BW.Config.Rewards.Referrals
    local ok, err = db:GrantRewards({
        [id] = { Money = cfg.GuestMoney }, [row.inviter] = { Money = cfg.InviterMoney }
    }, "Referral", function(store)
        if not store:Query("UPDATE bw_referrals SET paid = ? WHERE guest = ? AND paid = 0", { os.time(), id }) then
            return false
        end
        return store:QueryValue("SELECT changes()") == 1
    end)
    if not ok then
        pending[id] = nil
        BW.Log.error("[Referrals]", "Payout failed", id, err)
        return
    end
    pending[id] = false
    row.paid = os.time()
    notify(id, cfg.GuestMoney)
    notify(row.inviter, cfg.InviterMoney)
end

-- Use the playtime module's existing checkpoints, including the final one on disconnect.
local function changed(_, target, key, previous, seconds)
    if key ~= "PlayTime" or not BW.Config.Rewards.Referrals.Enabled then return end
    if seconds <= previous or (IsValid(target) and target:IsBot()) then return end
    local id = type(target) == "string" and target or IsValid(target) and target:SteamID64()
    if not id or #id ~= 17 or pending[id] == false then return end
    if not pending[id] then
        local rows = db:Query(lookup, { id })
        if not rows then return end
        pending[id] = rows[1] and rows[1].paid == 0 and rows[1] or false
    end
    complete(id, pending[id], seconds)
end

--- Shows the caller's private referral summary or associates a new inviter. Server only.
---@param ply Player # Authenticated human whose profile is loaded.
---@param code? string # Normalized invite code. Omit to inspect progress without linking.
---@return boolean success # False for a rejected code or unavailable storage.
---@return string message # Localized feedback or an empty string for a status request.
---@return table? status # Own code, invitation counts and playtime progress on success.
function MODULE:Request(ply, code)
    local text, cfg = BW.Config.Text.Rewards, BW.Config.Rewards.Referrals
    if not cfg.Enabled then return false, text.Unavailable end
    local id, seconds = ply:SteamID64(), playtime:Checkpoint(ply)
    if not seconds then return false, text.NotReady end
    local own = personalCode(id)
    local rows = db:Query(lookup, { id })
    local totals = db:Query([[SELECT count(*) AS total, count(NULLIF(paid, 0)) AS paid
        FROM bw_referrals WHERE inviter = ?]], { id })
    if not own or not rows or not totals then return false, text.Failure end
    local row = rows[1]
    if code then
        if row then return false, text.Invite.Already end
        if code == own then return false, text.Invite.Self end
        local owner, err = db:QueryValue("SELECT owner FROM bw_invite_codes WHERE code = ?", { code })
        if err then return false, text.Failure end
        if not owner then return false, text.Unknown end
        if owner == id then return false, text.Invite.Self end
        -- Persist the baseline before accepting the link so a crash cannot count earlier time.
        if not db:Save(ply) or not db:Query([[INSERT INTO bw_referrals (guest, inviter, started, required)
            VALUES (?, ?, ?, ?)]], { id, owner, seconds, cfg.RequiredSeconds }) then
            return false, text.Failure
        end
        row = { inviter = owner, started = seconds, required = cfg.RequiredSeconds, paid = 0 }
    end
    pending[id] = row and row.paid == 0 and row or false
    complete(id, row, seconds)
    return true, code and text.Invite.Linked or "", {
        code = own, total = totals[1].total, paid = totals[1].paid,
        linked = row ~= nil, completed = row and row.paid > 0 or false,
        played = row and math.max(0, seconds - row.started) or 0,
        required = row and row.required or cfg.RequiredSeconds
    }
end

--- Creates durable invitation links and resumes unpaid referrals on playtime changes. Server only. Returns nothing.
function MODULE:Init()
    db = assert(BW.Loader.Modules.database)
    playtime = assert(BW.Loader.Modules.playtime)
    pending = {}
    assert(db:Transaction(function(store)
        assert(store:Query([[CREATE TABLE IF NOT EXISTS bw_invite_codes (
            owner TEXT PRIMARY KEY NOT NULL, code TEXT NOT NULL UNIQUE)]]))
        assert(store:Query([[CREATE TABLE IF NOT EXISTS bw_referrals (
            guest TEXT PRIMARY KEY NOT NULL, inviter TEXT NOT NULL, started INTEGER NOT NULL,
            required INTEGER NOT NULL CHECK(required >= 0), paid INTEGER NOT NULL DEFAULT 0,
            CHECK(guest <> inviter))]]))
        assert(store:Query("CREATE INDEX IF NOT EXISTS bw_referrals_owner ON bw_referrals(inviter)"))
    end))
    self:Hook("BW.ProfileChanged", changed)
    self:Hook("PlayerDisconnected", function(_, ply)
        local id = ply:SteamID64()
        if id then pending[id] = nil end
    end)
end
