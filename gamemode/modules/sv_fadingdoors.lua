---@class BWFadingDoors : BWModule # Key bindings and temporary door opening.
local MODULE = MODULE
MODULE.Name = "Fading Doors"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "buildprops" }

local ownership, protection, rules, props
local bindings, byButton, opened, closeTimer

local function cue(ent, sound)
    if sound and sound ~= "" then ent:EmitSound(sound, 65, 100, 0.65) end
end

local function restore(ent, saved)
    if not IsValid(ent) then return end
    ent:SetNotSolid(false)
    ent:SetCollisionGroup(saved.group)
    ent:SetMaterial(saved.material)
    ent:SetColor(saved.color)
    ent:SetRenderMode(saved.mode)
    ent.BWFaded = nil
    local phys = ent:GetPhysicsObject()
    if IsValid(phys) then
        phys:RecheckCollisionFilter()
        if saved.moving then
            phys:EnableMotion(true)
            phys:Wake()
        end
    end
end

local function closeDoor(ent, saved)
    restore(ent, saved)
    opened[ent] = nil
    cue(ent, saved.closeSound)
end

local function close()
    local now = CurTime()
    local disabled = not rules:BuildToolEnabled("bw_fadingdoor")
    for ent, saved in pairs(opened) do
        if not IsValid(ent) then
            opened[ent] = nil
        elseif disabled or now >= saved.untilTime or not bindings[ent]
            or not IsValid(saved.owner) or ownership:GetObjectOwner(ent) ~= saved.owner then
            closeDoor(ent, saved)
        end
    end
    if not next(opened) then timer.Pause(closeTimer) end
end

local function fade(ent, binding, owner, toggle, hold)
    if opened[ent] then
        if toggle or binding.auto == false then
            closeDoor(ent, opened[ent])
        else
            opened[ent].untilTime = CurTime() + (hold or binding.seconds)
        end
        return true
    end
    if not props:Prepare(ent) or ent:GetCollisionGroup() == COLLISION_GROUP_WORLD then return false end
    if not next(opened) then timer.UnPause(closeTimer) end
    local color, phys = ent:GetColor(), ent:GetPhysicsObject()
    local deadline = binding.auto == false and math.huge or CurTime() + (hold or binding.seconds)
    opened[ent] = { untilTime = binding.resumeUntil or deadline, color = color, mode = ent:GetRenderMode(),
        group = ent:GetCollisionGroup(), material = ent:GetMaterial(), moving = phys:IsMotionEnabled(),
        owner = owner, closeSound = binding.closeSound }
    -- Free props must not fall through the map while non-solid.
    phys:EnableMotion(false)
    ent.BWFaded = true
    ent:SetCollisionGroup(COLLISION_GROUP_WORLD)
    ent:SetNotSolid(true)
    phys:RecheckCollisionFilter()
    if binding.material then ent:SetMaterial(binding.material) end
    ent:SetRenderMode(RENDERMODE_TRANSCOLOR)
    ent:SetColor(Color(color.r, color.g, color.b, binding.alpha or 35))
    if not binding.resumeUntil then cue(ent, binding.openSound) end
    return true
end

local function unbind(ent)
    local binding = bindings[ent]
    if not binding then return end
    local list = byButton[binding.button]
    list[ent], bindings[ent] = nil, nil
    if not next(list) then byButton[binding.button] = nil end
end

local function index(ent, binding)
    local key = binding.button
    byButton[key] = byButton[key] or {}
    byButton[key][ent] = binding
end

--- Operates only doors still owned by the account that bound this key. Server only.
---@param owner Player # Online owner of the matching key or keypad.
---@param button integer # Validated physical button code selected in the Q menu.
---@param toggle? boolean # True for a key or Sandbox button. A keypad refreshes timed doors and toggles manual ones.
---@param hold? integer # Optional keypad override for automatic closing, in seconds.
---@return boolean activated # False for a disabled tool, denied owner or missing usable doors.
function MODULE:Open(owner, button, toggle, hold)
    local list = byButton[button]
    if not list or not IsValid(owner) or not owner:IsPlayer() or BW.IsJailed(owner) or BW.IsBuildBanned(owner)
        or not rules:IsAllowed(BW.RoleID(owner), "Tools", "bw_fadingdoor") then return false end
    local key, activated = ownership:GetKey(owner), false
    if not key then return false end
    for ent, binding in pairs(list) do
        if binding.owner == key then
            if ownership:GetObjectOwner(ent) ~= owner then
                unbind(ent)
            elseif toggle and binding.lastPress == engine.TickCount() then
                -- A button assigned to the use key can produce both inputs in the same tick.
                activated = true
            elseif fade(ent, binding, owner, toggle, hold) then
                if toggle then binding.lastPress = engine.TickCount() end
                activated = true
            end
        end
    end
    return activated
end

--- Adds, rebinds or removes an owner-only door without granting access to tool delegates. Server only.
---@param tool table # Equipped Fading Door tool.
---@param trace TraceResult # Server-selected physical prop.
---@param remove? boolean # True for right click, omitted when binding the door.
---@return boolean changed # False for another owner's prop, an invalid key or an unsafe binding.
function MODULE:Apply(tool, trace, remove)
    local ply, ent = tool:GetOwner(), trace.Entity
    if not ent or not protection:CanEdit(ply, ent) or opened[ent] then return false end
    if remove then
        if not bindings[ent] then return false end
        unbind(ent)
        return true
    end
    if not props:Prepare(ent) or ent:GetCollisionGroup() == COLLISION_GROUP_WORLD then return false end
    local button = math.floor(tool:ReadNumber("key", 0, BUTTON_CODE_LAST))
    if button == KEY_NONE then return false end
    unbind(ent)
    local cfg = BW.Config.FadingDoor
    bindings[ent] = {
        owner = ownership:GetKey(ply), button = button,
        auto = tool:ReadNumber("autoclose", 0, 1) == 1, seconds = math.Round(tool:ReadNumber("seconds", 1, 15)),
        alpha = math.Round(tool:ReadNumber("alpha", 0, 255)),
        material = cfg.Materials[math.floor(tool:ReadNumber("material", 0, #cfg.Materials))],
        openSound = cfg.OpenSounds[math.floor(tool:ReadNumber("opensound", 0, #cfg.OpenSounds))],
        closeSound = cfg.CloseSounds[math.floor(tool:ReadNumber("closesound", 0, #cfg.CloseSounds))]
    }
    index(ent, bindings[ent])
    return true
end

local function preventMove(_, _, ent)
    if opened[ent] then return false end
end

-- Sandbox switches latch on alternate presses. A momentary button also goes off
-- when released, which must not immediately reverse the door action.
local function buttonChanged(button, _, old, on)
    if old == on or not on and not button:GetIsToggle() then return end
    local doors = BW.Loader.Modules.fadingdoors
    local owner = button:GetPlayer()
    if doors and IsValid(owner) then doors:Open(owner, button:GetKey(), true) end
end

local function watchButton(_, _, ent)
    if not IsValid(ent) or ent:GetClass() ~= "gmod_button" or ent.BWDoorListener then return end
    -- Listen to the accepted state change, not the use attempt that other hooks may deny.
    ent:NetworkVarNotify("On", buttonChanged)
    ent.BWDoorListener = true
end

--- Rebuilds the key index and checks only doors waiting to close. Server only. Returns nothing.
function MODULE:Init()
    local modules = BW.Loader.Modules
    ownership, protection, rules = modules.ownership, modules.propprotection, modules.spawnrestrictions
    props = modules.buildprops
    bindings, byButton, opened = self.State, {}, {}
    closeTimer = self:Timer("Close", 0.2, 0, close)
    timer.Pause(closeTimer)
    for ent, binding in pairs(bindings) do
        if IsValid(ent) then
            index(ent, binding)
            if binding.resumeUntil then
                local owner = ownership:GetObjectOwner(ent)
                if IsValid(owner) then fade(ent, binding, owner) end
                binding.resumeUntil = nil
            end
        else
            bindings[ent] = nil
        end
    end
    self:Hook("PlayerButtonDown", function(mod, ply, button)
        if byButton[button] and IsValid(ply) and ply:Alive() then mod:Open(ply, button, true) end
    end)
    self:Hook("PlayerUse", watchButton)
    self:Hook("EntityRemoved", function(_, ent)
        unbind(ent)
        opened[ent] = nil
    end)
    self:Hook("PhysgunPickup", preventMove)
    self:Hook("AllowPlayerPickup", preventMove)
    self:Hook("GravGunPickupAllowed", preventMove)
    self:Hook("CanTool", function(_, _, trace)
        if opened[trace.Entity] then return false end
    end)
    self:Hook("CanProperty", function(_, _, _, ent)
        if opened[ent] then return false end
    end)
end

--- Leaves no non-solid props behind if the service is unloaded. Server only. Returns nothing.
function MODULE:Shutdown()
    for ent, saved in pairs(opened) do
        if bindings[ent] then bindings[ent].resumeUntil = saved.untilTime end
        restore(ent, saved)
    end
end
