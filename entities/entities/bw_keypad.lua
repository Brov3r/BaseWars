if SERVER then AddCSLuaFile() end

---@class BWKeypad : ENT # Door panel with owner authorization and timed PIN entry.
---@field GetConfigured fun(self: BWKeypad): boolean # Whether the panel has a valid setup.
---@field SetConfigured fun(self: BWKeypad, value: boolean) # Enables the keypad once the owner and PIN are assigned.
---@field GetDigitCount fun(self: BWKeypad): integer # Entered digit count or a display status code.
---@field SetDigitCount fun(self: BWKeypad, value: integer) # Publishes the number of digits or an access status without exposing the PIN.
---@field GetEntryUntil fun(self: BWKeypad): number # Server time in seconds when input expires.
---@field SetEntryUntil fun(self: BWKeypad, value: number) # Sets the input expiry time in server seconds.
---@field GetRetryAt fun(self: BWKeypad): number # Earliest server time in seconds for a retry.
---@field SetRetryAt fun(self: BWKeypad, value: number) # Sets the earliest allowed retry in server seconds.
local ENT = ENT
ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = BW.Config.Text.BuildTools.Modes.bw_keypad.name
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.DoNotDuplicate = true
ENT.PhysgunDisabled = true
ENT.BWInfoHeight = 14
ENT.RenderGroup = RENDERGROUP_OPAQUE

-- The stock model faces local +X. Keep the trace surface just above its raised buttons.
local scale = 0.02
local mins, maxs = Vector(0, -3, -5.5), Vector(1.08, 3, 5.5)
local face, rotation = Vector(1.08, 0, 0), Angle(0, 90, 90)
-- Derive the display and hit grid from one face so the case never shows through the gaps.
local halfW, halfH = math.Round(maxs.y / scale), math.Round(maxs.z / scale)
local padding, gap = 12, 6
local left, screenTop, width = padding - halfW, padding - halfH, (halfW - padding) * 2
local cellW, cellH = (width + gap) / 3, 78
local top = halfH - padding - cellH * 4 + gap
local scanKey, scanHeight = 13, 84
local scanTop = top - scanHeight - gap * 2
local screenHeight = scanTop - screenTop - gap * 2
local displayKey, entryTimeout = "bw_keypad_display", 6
local publicEntry, noDoor = -2, -1

--- Replicates display state without the configured PIN. Shared. Returns nothing.
function ENT:SetupDataTables()
    self:NetworkVar("Bool", 0, "Configured")
    self:NetworkVar("Int", 0, "DigitCount")
    self:NetworkVar("Float", 0, "EntryUntil")
    self:NetworkVar("Float", 1, "RetryAt")
end

--- Keeps other tools from changing the panel's surface or attaching constraints. Shared.
---@param ply Player # Player holding the Tool Gun.
---@param trace TraceResult # Server or predicted trace against this keypad.
---@param mode string # Selected Sandbox tool mode.
---@return boolean allowed # True only for the keypad and remover after ownership checks.
function ENT:CanTool(ply, trace, mode)
    return mode == "bw_keypad" or mode == "remover"
end

local function aimed(ent, ply)
    local trace = ply:GetEyeTrace()
    if trace.Entity ~= ent or trace.HitNormal:Dot(ent:GetForward()) < 0.95
        or trace.HitPos:DistToSqr(ply:EyePos()) > 96 * 96 then return end
    local hit = ent:WorldToLocal(trace.HitPos)
    local x, y = hit.y / scale, -hit.z / scale
    if x >= left and x < left + width and y >= scanTop and y < scanTop + scanHeight then return scanKey end
    x, y = x - left, y - top
    if x < 0 or x >= cellW * 3 or y < 0 or y >= cellH * 4
        or x % cellW >= cellW - gap or y % cellH >= cellH - gap then return end
    return math.floor(y / cellH) * 3 + math.floor(x / cellW) + 1
end

if CLIENT then
    local scanIcon = Material("icon16/group_key.png", "smooth")

    --- Includes the entire clickable face in client visibility tests. Client only. Returns nothing.
    function ENT:Initialize()
        self:SetRenderBounds(mins, maxs)
    end
    ENT.OnReloaded = ENT.Initialize

    local function status(ent, t, c)
        local rules = BW.Loader.Modules.spawnrestrictions
        if not ent:GetConfigured() or not rules or not rules:BuildToolEnabled("bw_keypad") then
            return t.Offline, c.TextMuted
        end
        if ent:GetRetryAt() > CurTime() then
            return ent:GetRetryAt() - CurTime() > 1.5 and t.Rejected or t.Wait, c.Error
        end
        if ent:GetEntryUntil() > CurTime() then
            local count = ent:GetDigitCount()
            if count == noDoor then return t.NoDoor, c.Warning end
            if count == 0 then return t.Accepted, c.Success end
            -- Public digits arrive independently. Keep the last visible string until the next one arrives.
            if count == publicEntry then
                local visible = ent:GetNWString(displayKey, "")
                return visible ~= "" and visible or t.Ready, c.Accent
            end
            return string.rep(t.Mask, count), c.Accent
        end
        return t.Ready, c.Success
    end

    --- Uses the same local coordinates as the server's Use hit test. Client only. Returns nothing.
    function ENT:Draw()
        self:DrawModel()
        local pos = self:LocalToWorld(face)
        local distance = EyePos():DistToSqr(pos)
        if distance > 1000 * 1000 or (EyePos() - pos):Dot(self:GetForward()) <= 0 then return end
        local t, c = BW.Config.Text.BuildTools.Panel, BW.Config.Colors
        local label, ink = status(self, t, c)
        local hover = distance < 112 * 112 and aimed(self, LocalPlayer())
        local fonts = BW.Loader.Fonts.HUD
        cam.Start3D2D(pos, self:LocalToWorldAngles(rotation), scale)
            surface.SetDrawColor(c.Background)
            surface.DrawRect(-halfW, -halfH, halfW * 2, halfH * 2)
            surface.SetDrawColor(c.Surface)
            surface.DrawRect(left, screenTop, width, screenHeight)
            surface.SetDrawColor(ink)
            surface.DrawRect(left, screenTop + screenHeight - 4, width, 4)
            draw.SimpleText(label, fonts[3].Ammo, 0, screenTop + screenHeight / 2 - 2, ink,
                TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
            local scanY = scanTop + scanHeight / 2
            surface.SetDrawColor(hover == scanKey and c.Accent or c.SurfaceHover)
            surface.DrawRect(left, scanTop, width, scanHeight)
            surface.SetMaterial(scanIcon)
            surface.SetDrawColor(BW.Config.Palette.White)
            surface.DrawTexturedRect(-104, scanY - 20, 40, 40)
            draw.SimpleText(t.Fingerprint, fonts[2].Ammo, 26, scanY, hover == scanKey and c.Background or c.Accent,
                TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
            for i = 1, 12 do
                local x, y = left + (i - 1) % 3 * cellW, top + math.floor((i - 1) / 3) * cellH
                local text = t.Digits[i] or (i == 10 and t.Clear or t.Enter)
                local color = i == 10 and c.Error or i == 12 and c.Success or c.Text
                surface.SetDrawColor(hover == i and color or c.SurfaceHover)
                surface.DrawRect(x, y, cellW - gap, cellH - gap)
                draw.SimpleText(text, fonts[4].Ammo, x + (cellW - gap) / 2, y + (cellH - gap) / 2,
                    hover == i and c.Background or color, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
            end
        cam.End3D2D()
    end
    return
end

--- Matches the stock keypad face with an oriented hitbox for use traces. Server only. Returns nothing.
function ENT:Initialize()
    self:SetModel("models/props_lab/keypad.mdl")
    self:SetMoveType(MOVETYPE_NONE)
    self:SetSolid(SOLID_OBB)
    self:SetCollisionBounds(mins, maxs)
    self:SetCollisionGroup(COLLISION_GROUP_WORLD)
    self:SetUseType(SIMPLE_USE)
    self:DrawShadow(false)
end

--- Converts the previous flat display once, retaining the panel's PIN and owner. Server only. Returns nothing.
function ENT:OnReloaded()
    if self:OBBMins().x > -8 then return end
    local normal = self:GetUp()
    self:SetPos(self:GetPos() - normal * 1.1)
    self:SetAngles(normal:AngleEx(-self:GetRight()))
    self:SetCollisionBounds(mins, maxs)
end

local function clear(ent)
    if ent.BWEntryTimer then
        timer.Remove(ent.BWEntryTimer)
        ent.BWEntryTimer = nil
    end
    if ent:GetNWString(displayKey, "") ~= "" then ent:SetNWString(displayKey, "") end
    ent.Typing, ent.BWPinEntry = nil, ""
    ent:SetDigitCount(0)
    ent:SetEntryUntil(0)
end

--- Cancels the active entry deadline when this keypad is removed. Server only. Returns nothing.
function ENT:OnRemove()
    if self.BWEntryTimer then timer.Remove(self.BWEntryTimer) end
end

--- Resets the panel when placed or reprogrammed by its owner. Server only. Returns nothing.
---@param owner string # Verified account key at the time of configuration.
---@param button integer # Physical button code shared with the owner's doors.
---@param pin string # Four to eight digits previously validated by the Q menu command.
---@param hold? integer # Override for timed doors in seconds, zero or omitted to use the door setting.
---@param showInput? boolean # Only true permits bystanders to see digits during an access attempt.
---@param allowFriends? boolean # False restricts fingerprint access to the owner. Defaults to true for existing panels.
function ENT:Configure(owner, button, pin, hold, showInput, allowFriends)
    self.Account, self.ButtonCode, self.Pin = owner, button, pin
    self.BWHold = hold and hold > 0 and hold or nil
    self.BWShowInput = showInput == true
    self.BWAllowFriends = allowFriends ~= false
    self:SetConfigured(true)
    self:SetRetryAt(0)
    clear(self)
end

--- Allows access attempts only on panels configured from the Q menu. Server only.
---@param ply Player # Player attempting to use the physical keypad.
---@return boolean allowed # False for a disabled keypad, stale owner, restricted player or distant panel.
function ENT:CanUse(ply)
    if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() or ply:IsFrozen() or ply:InVehicle()
        or ply:GetObserverMode() ~= OBS_MODE_NONE or BW.IsJailed(ply) or BW.IsBuildBanned(ply)
        or self:IsMarkedForDeletion() or not self.Account or not self:Visible(ply)
        or self:NearestPoint(ply:EyePos()):DistToSqr(ply:EyePos()) > 96 * 96 then return false end
    local modules = BW.Loader.Modules
    if not modules.fadingdoors or not modules.spawnrestrictions:BuildToolEnabled("bw_keypad") then return false end
    local owner, key = modules.ownership:GetObjectOwner(self)
    return key == self.Account and owner ~= nil and IsValid(owner) and self.Pin ~= nil and self:GetConfigured()
        and modules.spawnrestrictions:IsAllowed(BW.RoleID(owner), "Tools", "bw_keypad")
end

-- Panels placed before this toggle was added have no flag and keep their original friend access.
local function friendAccess(ent, ply)
    if ent.BWAllowFriends == false or not BW.Config.PropProtection.Enabled then return false end
    local modules = BW.Loader.Modules
    local rules = modules.propprotection
    local grants = rules and rules.Grants and rules.Grants[ent.Account]
    local key = modules.ownership:GetKey(ply)
    return grants and key and bit.band(grants[key] or 0, rules.Friend) ~= 0
end

--- Accepts one server-traced button per use and rate-limits incorrect codes per panel. Server only. Returns nothing.
---@param ply Player # Activator pressing the use key.
function ENT:Use(ply)
    local now = CurTime()
    if (self.NextPress or 0) > now or self:GetRetryAt() > now or not self:CanUse(ply) then return end
    local key = aimed(self, ply)
    if not key then return end
    if not self.BWPinEntry or now >= self:GetEntryUntil() or not IsValid(self.Typing) then clear(self) end
    if self.Typing and self.Typing ~= ply then return end
    self.NextPress = now + 0.12
    -- All digits sound identical so nearby players cannot identify the PIN by ear.
    if key ~= 12 and key ~= scanKey then
        self:EmitSound("buttons/blip1.wav", 55, 100, 0.6)
        if key == 10 then return clear(self) end
        if #self.BWPinEntry >= 8 then return end
        self.Typing = ply
        self.BWPinEntry = self.BWPinEntry .. (key == 11 and "0" or tostring(key))
        if self.BWShowInput then self:SetNWString(displayKey, self.BWPinEntry) end
        self:SetDigitCount(self.BWShowInput and publicEntry or #self.BWPinEntry)
        self:SetEntryUntil(now + entryTimeout)
        -- Expire the actual input even when nobody presses another button.
        self.BWEntryTimer = self.BWEntryTimer or ("BW.Keypad.Clear." .. self:GetCreationID())
        timer.Create(self.BWEntryTimer, entryTimeout, 1, function()
            if not IsValid(self) then return end
            self.BWEntryTimer = nil
            clear(self)
        end)
        return
    end

    local owner = BW.Loader.Modules.ownership:GetObjectOwner(self)
    if not owner or not IsValid(owner) then return end
    local granted = key == 12 and self.BWPinEntry == self.Pin
        or key == scanKey and (ply == owner or friendAccess(self, ply))
    clear(self)
    if not granted then
        self:SetRetryAt(now + 3)
        self:EmitSound("buttons/button10.wav", 60, 100, 0.65)
        return
    end
    local opened = BW.Loader.Modules.fadingdoors:Open(owner, self.ButtonCode, false, self.BWHold)
    if not opened then self:SetDigitCount(noDoor) end
    self:SetEntryUntil(now + 1.5)
    self:EmitSound(opened and "buttons/button14.wav" or "buttons/button19.wav", 60, 100, 0.65)
end
