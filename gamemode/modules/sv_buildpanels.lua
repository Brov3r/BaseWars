---@class BWBuildPanels : BWModule # Placement and editing of signs and keypads.
local MODULE = MODULE
MODULE.Name = "Building Panels"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "fadingdoors" }

local ownership, protection, rules
local pins, nextRequest = nil, {}
local command = "bw_keypad_pin"

-- This command can only save a value for the caller. It never accepts a target,
-- a door key or a request to unlock anything.
local function stagePin(ply, _, args)
    if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() then return end
    local now = CurTime()
    -- A final edit on menu close may arrive in the same tick as the debounce timer.
    local nextSlot = math.max(now, nextRequest[ply] or 0)
    if nextSlot > now + 0.1 then return end
    nextRequest[ply] = nextSlot + 0.1
    if BW.IsJailed(ply) or BW.IsBuildBanned(ply) or not ownership:GetKey(ply)
        or not rules:IsAllowed(BW.RoleID(ply), "Tools", "bw_keypad") then return end
    local pin = args[1]
    if #args ~= 1 then return end
    if pin == "clear" then
        pins[ply] = nil
        return
    end
    if #pin < 4 or #pin > 8 or not pin:match("^%d+$") then return end
    pins[ply] = pin
end

local function create(tool, trace, class, offset)
    local ply, target = tool:GetOwner(), trace.Entity
    if not trace.HitWorld and not protection:IsProp(target) then return end
    if not ply:CheckLimit("sents") then return end
    local normal = trace.HitNormal
    local pos = trace.HitPos + normal * offset
    ---@type Angle # Mounting orientation derived from the hit surface.
    local facing = normal:Angle()
    if math.abs(normal.z) > 0.999 then facing.y = ply:EyeAngles().y + 180 end
    local ent = ents.Create(class)
    if not IsValid(ent) then return end
    ent:SetPos(pos)
    ent:SetAngles(class == "bw_keypad" and facing or (-facing:Right()):AngleEx(normal))
    ent:SetCreator(ply)
    ent:Spawn()
    if not IsValid(ent) or ent:IsMarkedForDeletion() then return end
    if not ownership:SetObjectOwner(ent, ply, true) then
        ent:Remove()
        return
    end
    if not trace.HitWorld then
        -- Parenting makes an entity non-solid. Keypads must remain traceable for +use.
        if class == "bw_buildtext" then ent:SetParent(target) else target:DeleteOnRemove(ent) end
    end
    gamemode.Call("PlayerSpawnedSENT", ply, ent)
    ply:AddCleanup("sents", ent)
    undo.Create(tool.Mode)
    undo.SetPlayer(ply)
    undo.AddEntity(ent)
    undo.Finish(tool.Name)
    return ent
end

local function keypad(tool, trace, remove)
    local ply, ent = tool:GetOwner(), trace.Entity
    local existing = IsValid(ent) and ent:GetClass() == "bw_keypad"
    if existing and not protection:CanEdit(ply, ent) then return false end
    if remove then
        if not existing then return false end
        ent:Remove()
        return true
    end
    local pin = pins and pins[ply]
    if not pin then return false end
    local button = math.floor(tool:ReadNumber("key", 0, BUTTON_CODE_LAST))
    if button == KEY_NONE then return false end
    if not existing then ent = create(tool, trace, "bw_keypad", 0.1) end
    if not ent or not IsValid(ent) then return false end
    local showInput = tool:ReadNumber("hideinput", 0, 1) == 0
    local allowFriends = tool:ReadNumber("friendaccess", 0, 1) == 1
    --- Only an existing or newly created bw_keypad reaches configuration.
    ---@cast ent BWKeypad
    ent:Configure(ownership:GetKey(ply), button, pin, math.Round(tool:ReadNumber("hold", 0, 15)), showInput, allowFriends)
    return true
end

local function readLines(tool)
    local rows, last = {}, 0
    for i = 1, 8 do
        local suffix = i == 1 and "" or tostring(i)
        local text = string.Trim(tool:GetClientInfo("text" .. suffix))
        if #text > 96 or text:find("%c") or not utf8.len(text) then return end
        if text ~= "" then last = i end
        rows[i] = {
            text = text, size = math.Round(tool:ReadNumber("size" .. suffix, 2, 32)),
            r = math.Round(tool:ReadNumber("r" .. suffix, 0, 255)),
            g = math.Round(tool:ReadNumber("g" .. suffix, 0, 255)),
            b = math.Round(tool:ReadNumber("b" .. suffix, 0, 255))
        }
    end
    if last > 0 then return rows, last end
end

local function sign(tool, trace, remove)
    local ply, ent = tool:GetOwner()
    -- Signs are non-solid. Match the center on this face, never a sign behind a thin wall.
    for _, candidate in ipairs(ents.FindInSphere(trace.HitPos, 8)) do
        if candidate:GetClass() == "bw_buildtext" and candidate:GetUp():Dot(trace.HitNormal) > 0.98
            and candidate:GetPos():DistToSqr(trace.HitPos) <= 64
            and (trace.HitWorld and not IsValid(candidate:GetParent()) or candidate:GetParent() == trace.Entity)
            and protection:CanEdit(ply, candidate) then
            ent = candidate
            break
        end
    end
    if remove then
        if not ent then return false end
        ent:Remove()
        return true
    end
    local rows, last = readLines(tool)
    if not rows or not last then return false end
    ent = ent or create(tool, trace, "bw_buildtext", 0.25)
    if not ent or not IsValid(ent) then return false end
    --- The tool only edits or creates bw_buildtext signs.
    ---@cast ent BWBuildText
    ent:SetLines(rows, last)
    return true
end

--- Places or edits a physical keypad or surface text from a checked Tool Gun trace. Server only.
---@param tool table # Equipped Sandbox tool.
---@param trace TraceResult # Server-selected mounting surface or existing keypad.
---@param remove? boolean # True for right click, omitted for placement and edits.
---@return boolean changed # False for an invalid surface, limit, value or owner.
function MODULE:Apply(tool, trace, remove)
    local raids = BW.Loader.Modules.raids
    if remove and raids and raids:InRaid(tool:GetOwner()) then return false end
    if tool.Mode == "bw_keypad" then return keypad(tool, trace, remove) end
    return sign(tool, trace, remove)
end

--- Keeps only Q menu PINs for the current connection. Server only. Returns nothing.
function MODULE:Init()
    pins = self.State
    local modules = BW.Loader.Modules
    ownership, protection, rules = modules.ownership, modules.propprotection, modules.spawnrestrictions
    concommand.Add(command, stagePin, nil, nil, { FCVAR_DONTRECORD, FCVAR_UNLOGGED })
    self:Hook("PlayerDisconnected", function(_, ply) pins[ply], nextRequest[ply] = nil, nil end)
end

--- Unregisters only our own console handler during refresh. Server only. Returns nothing.
function MODULE:Shutdown()
    if concommand.GetTable()[command] == stagePin then concommand.Remove(command) end
end
