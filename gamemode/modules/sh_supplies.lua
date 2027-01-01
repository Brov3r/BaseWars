--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Supplies"
MODULE.Author = "Brov3r"
MODULE.Dependencies = SERVER and { "shop", "propprotection", "helmet" } or {}

local catalog
local configure
local checkTools

if SERVER then
    ---@type BWDispenser # Public use checks and grants shared with the powered stations.
    local dispenser = baseclass.Get("bw_dispenser_base")

    local function apply(action, target)
        local settings = BW.Config.Supplies
        if action == "ammo" then return dispenser.GiveMagazine(target) end
        if action == "medkit" then return dispenser.Restore(target, settings.Health, 0) end
        if action == "armor" then return dispenser.Restore(target, 0, settings.Armor) end
        if action == "antiscan" then
            local scanner = BW.Loader.Modules.raidscanner
            return scanner and scanner:Equip(target)
        end
        if action == "helmet" then
            local helmet = BW.Loader.Modules.helmet
            --- The loader may be replacing the helmet module during a refresh.
            ---@cast helmet BWHelmet, +nil
            return helmet and helmet:Equip(target)
        end
        if action == "repair" then
            local hp, maximum = target:Health(), target:GetMaxHealth()
            if hp <= 0 or hp >= maximum then return false end
            local damage = BW.Loader.Modules.skillbuild.State.buildings[target]
            if damage and damage.hurt and CurTime() - damage.hurt < settings.RepairDelay then return false end
            target:SetHealth(math.min(maximum, hp + settings.RepairHealth))
            return true
        end
        if action == "extinguisher" then
            if target.RefillSprinkler and not target:IsOnFire() then return target:RefillSprinkler() end
            if target.IsBWBase then return target:StopBurning() end
            if not target:IsOnFire() then return false end
            target:Extinguish()
            return not target:IsOnFire()
        end
        if action == "lock" then
            target:SetNWBool("bw_AccessLock", true)
            return true
        end
        return false
    end

    local function consume(ent, target)
        if ent.collecting or ent.SellAt and CurTime() >= ent.SellAt then return end
        local shop = BW.Loader.Modules.shop
        local active = shop and shop.State[ent:GetClass()]
        local receipt = active and active[ent]
        if not receipt or receipt.selling then return end
        -- Lock the paid copy before a grant can trigger another use or a sale.
        receipt.selling = true
        if not apply(ent.Supply, target) then
            receipt.selling = nil
            return
        end
        ent:Remove()
    end

    local function canUse(ent, ply)
        return (not ent.SellAt or CurTime() < ent.SellAt) and dispenser.CanUse(ent, ply)
    end

    local function carry(ent, ply)
        local rules = BW.Loader.Modules.propprotection
        if rules and not ent:IsPlayerHolding() and rules:CanTouch(ply, ent, rules.Hands) then
            ply:PickupObject(ent)
        end
    end

    local function canInteract(ent, other)
        if other:GetClass() == "bw_recycler" and other:IsPowered() then return false end
        if ent.Supply == "extinguisher" and other.RefillSprinkler and not other:IsOnFire() then
            local owner = other:MachineOwner()
            return IsValid(owner) and BW.Loader.Modules.ownership:GetObjectOwner(ent) == owner
        end
        if ent.Supply == "lock" then
            if not (other.IsBWElectric or other.IsBWStorage or other.IsBWBase and other.Media)
                or other:GetClass() == "bw_donation_box"
                or not other.OnUse or other.BWJailPanel
                or other:IsMarkedForDeletion() or other:Health() <= 0 or other:GetNWBool("bw_AccessLock", false) then
                return false
            end
            local modules = BW.Loader.Modules
            local active = modules.shop and modules.shop.State[other:GetClass()]
            local receipt = active and active[other]
            if not receipt or receipt.selling or receipt.rewarded or not modules.ownership then return false end
            -- A shared tool grant must never let a buyer install a lock on someone else's device.
            local owner, key = modules.ownership:GetObjectOwner(ent)
            return IsValid(owner) and key ~= nil and modules.ownership:GetObjectOwner(other) == owner
        end
        -- A beneficial contact grants no permission to pick up, sell or modify the target.
        local rules = BW.Loader.Modules.propprotection
        return rules and not other.BWJailPanel and rules:IsProtectedObject(other)
    end

    -- A Physics Gun ghost can pass through a solid without generating a new StartTouch.
    -- Expand all six faces slightly so a tool resting on top also reaches the casing.
    local margin = Vector(2, 2, 2)
    local function contact(ent)
        local low, high = ent:WorldSpaceAABB()
        local mins, maxs = ent:GetCollisionBounds()
        local pos, angles = ent:GetPos(), ent:GetAngles()
        for _, other in ipairs(ents.FindInBox(low - margin, high + margin)) do
            if other ~= ent and IsValid(other) and canInteract(ent, other) then
                local bottom, top = other:GetCollisionBounds()
                if util.IsOBBIntersectingOBB(pos, angles, mins - margin, maxs + margin,
                    other:GetPos(), other:GetAngles(), bottom, top, 0) then
                    ent:StartTouch(other)
                    if not IsValid(ent) or ent:IsMarkedForDeletion() then return end
                end
            end
        end
    end

    local function checkMoving(active)
        if not active then return end
        for ent, receipt in pairs(active) do
            if IsValid(ent) and not ent:IsMarkedForDeletion() and type(receipt) == "table" and not receipt.selling
                and (not ent.SellAt or CurTime() < ent.SellAt) then
                local phys = ent:GetPhysicsObject()
                local moving = ent:IsPlayerHolding() or IsValid(phys) and not phys:IsAsleep()
                -- Check once after placement or release, then leave resting supplies to the trigger.
                if moving or not receipt.atRest then
                    receipt.atRest = not moving
                    contact(ent)
                end
            end
        end
    end

    checkTools = function()
        local active = BW.Loader.Modules.shop.State
        checkMoving(active.bw_supply_repair)
        checkMoving(active.bw_supply_extinguisher)
        checkMoving(active.bw_supply_lock)
    end

    configure = function(def, tool)
        def.CanUse = canUse
        def.OnUse = tool and carry or consume
        if tool then
            def.CanInteract = canInteract
            def.OnInteract = consume
        end
    end
end

local function register()
    if catalog == BW.Config.Shop.Categories then return end
    for _, category in ipairs(BW.Config.Shop.Categories) do
        for _, item in ipairs(category.Items) do
            if item.Supply then
                local tool = item.Supply == "repair" or item.Supply == "extinguisher" or item.Supply == "lock"
                local def = {
                    Type = "anim", Base = "bw_base", Author = MODULE.Author,
                    PrintName = BW.Config.Text.Shop.Items[item.ID],
                    Spawnable = false, DisableDuplicator = true,
                    Supply = item.Supply, Model = item.Model, BoxPhysics = item.BoxPhysics,
                    AutoSellTime = BW.Config.Supplies.AutoSellTime,
                    GrabDisabled = not tool, GravgunDisabled = false, FreezeDisabled = true,
                    IsBWPublicSupply = not tool
                }
                if SERVER then configure(def, tool) end
                scripted_ents.Register(def, item.Class)
            end
        end
    end
    catalog = BW.Config.Shop.Categories
end

--- Registers matching physical supply classes on both realms. Shared. Returns nothing.
function MODULE:Init()
    register()
    self:Hook("OnReloaded", register)
    if SERVER then self:Timer("Contact", 0.1, 0, checkTools) end
end
