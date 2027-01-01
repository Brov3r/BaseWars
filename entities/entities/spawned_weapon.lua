if SERVER then
    AddCSLuaFile()
end

---@class BWWeaponCase : ENT # Single-use weapon or primary ammunition pickup.
---@field BWDropper? string # Original owner SteamID64 for loot credit, absent for untracked cases.
---@field BWStorageExit? number # Server time in seconds before another container can accept this case.
---@field GetWeaponClass fun(self: BWWeaponCase): string # Reads the stored weapon class, initially empty.
---@field BWCasePrice? number|string # Paid recipe or shop price used as a ceiling for recycling proceeds.
---@field SetWeaponClass fun(self: BWWeaponCase, class: string) # Sets the class to grant on pickup.
---@field GetAmmoCount fun(self: BWWeaponCase): integer # Reads the number of primary reserve rounds in the case.
---@field SetAmmoCount fun(self: BWWeaponCase, count: integer) # Sets the nonnegative reserve round count.
---@field collecting? boolean # Prevents concurrent pickup attempts during weapon and ammo callbacks.
local ENT = ENT

ENT.Type = "anim"
ENT.Base = "base_entity"
ENT.PrintName = BW.Config.Text.Entities.WeaponCase
ENT.Author = "Brov3r"
ENT.Spawnable = false
ENT.PhysgunDisabled = true
ENT.IsBWWorldPickup = true
ENT.DisableDuplicator = true
ENT.DoNotDuplicate = true

--- Keeps the weapon class and reserve count available on both realms. Shared. Returns nothing.
function ENT:SetupDataTables()
    self:NetworkVar("String", 0, "WeaponClass")
    self:NetworkVar("Int", 0, "AmmoCount")
end

if CLIENT then
    local case = Material("icon16/briefcase.png", "smooth")

    --- Shows the packed weapon and primary reserve below the owner label. Client only.
    ---@param row BWInfoRow # Display cache for this individual case.
    ---@param info BWEntityInfo # Renderer sharing the bin's weapon translations.
    ---@return string? label # Weapon name, nil until its class has arrived.
    ---@return IMaterial? icon # Case icon when a weapon is available, otherwise nil.
    function ENT:GetBWInfo(row, info)
        local class, count = self:GetWeaponClass(), self:GetAmmoCount()
        if class == "" then return end
        if row.class ~= class or row.count ~= count or row.config ~= BW.Config then
            row.class, row.count, row.config = class, count, BW.Config
            row.weapon = info:WeaponName(class)
            row.value = string.Interpolate(BW.Config.Text.Storage.Rounds, row)
        end
        return row.weapon, case
    end

    --- Draws the case model. Client only. Returns nothing.
    function ENT:Draw()
        self:DrawModel()
    end
    return
end

--- Creates a physics pickup that reacts once per use key press. Server only. Returns nothing.
function ENT:Initialize()
    self:SetModel("models/weapons/w_suitcase_passenger.mdl")
    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    self:SetUseType(SIMPLE_USE)
    self:SetCollisionGroup(COLLISION_GROUP_WEAPON)
    self:PhysWake()
end

--- Adds reserve rounds without replacing ammo shared with other weapons. Server only.
---@param ply Player # Living player using the case.
---@param class string # Registered weapon class stored by the server.
---@param count integer # Number of primary reserve rounds to offer.
---@param price? number|string # Paid price carried to the weapon for future drops, absent for unpriced loot.
---@return boolean collected # True when the player received the weapon or gained at least one round.
local function collect(ply, class, count, price)
    local weapon = ply:GetWeapon(class)
    local owned = IsValid(weapon)
    if not owned then
        -- Suppress the weapon's default reserve so only the case supplies extra ammo.
        weapon = ply:Give(class, true)
        if not IsValid(weapon) or not weapon:IsWeapon() or not ply:HasWeapon(class) then return false end
        weapon.BWCasePrice = price
    end

    if count > 0 then
        local ammoType = weapon:GetPrimaryAmmoType()
        if ammoType >= 0 and ply:GiveAmmo(count, ammoType) > 0 then return true end
    end
    return not owned
end

--- Leaves the case available when the player cannot accept its contents. Server only. Returns nothing.
---@param activator Entity # Entity attempting to use the case.
function ENT:Use(activator)
    if self.collecting or self:IsMarkedForDeletion() then return end
    if not IsValid(activator) or not activator:IsPlayer() then return end
    --- Only players have a weapon inventory and ammunition reserves.
    ---@cast activator Player
    if not activator:Alive() then return end

    local class, count = self:GetWeaponClass(), self:GetAmmoCount()
    if class == "" or count < 0 then return end
    -- Player:Give can also spawn non-weapon entities. Accept only SWEPs and listed engine weapons.
    if not weapons.GetStored(class) and not list.HasEntry("Weapon", class) then return end

    self.collecting = true
    if not collect(activator, class, count, self.BWCasePrice) then
        self.collecting = nil
        return
    end
    local dropper = self.BWDropper
    self:Remove()
    local achievements = BW.Loader.Modules.achievements
    if achievements and dropper and activator:SteamID64() ~= dropper then achievements:Record(activator, "cases") end
end
