---@class BWWorkshopArchive : BWModule # Inspects downloaded GMA directories and probes player models locally.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Workshop Model Archives"
MODULE.Author = "Brov3r"

-- Only read the directory, never copy a whole pack into Lua memory.
-- Layout follows Facepunch/gmad, src/create_gmad.cpp (GMA v3).
local function uint32(data, pos)
    local a, b, c, d = data:byte(pos, pos + 3)
    if d then return a + b * 256 + c * 65536 + d * 16777216 end
end

local extensions = {
    models = { mdl = true, phy = true, vvd = true, vtx = true, ani = true },
    materials = { vmt = true, vtf = true, png = true, jpg = true },
    sound = { wav = true, mp3 = true, ogg = true }
}

local function contentPath(name)
    if name:find("[%c\\:]") or name:find("..", 1, true) or name:find("//", 1, true) or name:find("/%.") then
        return false
    end
    -- Standard player packs include registration scripts. Never include or evaluate them.
    if name:match("^lua/autorun/[%w_./ ()%-]+%.lua$") then return true end
    local types = extensions[name:match("^(%a+)/")]
    return types and types[name:match("%.([%w]+)$")]
end

local function directory(handle, size)
    handle:Seek(0)
    local length = math.min(size, 512 * 1024)
    local data = handle:Read(length)
    if not data or #data < length then return nil, "archive" end
    if data:sub(1, 5) ~= "GMAD\3" or data:byte(22) ~= 0 then return end
    -- Empty required-content list, then title, description, author and a four-byte version.
    local pos = 23
    for _ = 1, 3 do
        local last = data:find("\0", pos, true)
        if not last then return end
        pos = last + 1
    end
    pos = pos + 4

    local files, total = {}, 0
    for i = 1, 4097 do
        local index = uint32(data, pos)
        pos = pos + 4
        if index == 0 then
            if pos - 1 + total <= size then return files, pos - 1 end
            return
        end
        if index ~= i then return end
        local last = data:find("\0", pos, true)
        if not last or last - pos > 180 or last + 12 > #data then return end
        local name = data:sub(pos, last - 1):lower()
        if files[name] or not contentPath(name) then return end
        -- A 64-bit length with a nonzero high word is already larger than the item budget.
        if uint32(data, last + 5) ~= 0 then return end
        local length = uint32(data, last + 1)
        files[name] = { offset = total, length = length }
        total = total + length
        if total > size then return end
        pos = last + 13
    end
end

-- Source studiohdr_t stores the movement hull at byte 104. The view bounds can be all zero.
local function playerHull(handle, start, entry)
    if entry.length < 160 then return false end
    handle:Seek(start + entry.offset)
    if handle:Read(4) ~= "IDST" then return false end
    handle:Seek(start + entry.offset + 104)
    local x, y, z = handle:ReadFloat(), handle:ReadFloat(), handle:ReadFloat()
    local width, depth, height = handle:ReadFloat() - x, handle:ReadFloat() - y, handle:ReadFloat() - z
    return height >= 48 and height <= 112 and width > 0 and width <= 144 and depth > 0 and depth <= 144
end

local function compatible(path)
    -- These models are absent from the server's precache. Probe them with a temporary local entity.
    local probe = ClientsideModel(path)
    if not probe or not IsValid(probe) then return end
    probe:SetNoDraw(true)
    local ok = probe:LookupBone("ValveBiped.Bip01_Head1") ~= nil
        and probe:LookupBone("ValveBiped.Bip01_Pelvis") ~= nil
        and probe:SelectWeightedSequence(ACT_HL2MP_IDLE) >= 0
        and probe:SelectWeightedSequence(ACT_HL2MP_RUN) >= 0
    probe:Remove()
    return ok
end

--- Mounts only bounded model packs and checks the engine's actual mounted file list. Client only.
---@param path string # Local path supplied directly by steamworks.DownloadUGC.
---@param handle File # Open GMA handle, valid only during the Steam download callback.
---@param validPath fun(name: string): boolean # Checks whether a model path can be shared over the selection channel.
---@return table? pack # Mounted candidates and their local probe results, nil on rejection.
---@return string? reason # Failure code for the caller, nil on success.
function MODULE:Mount(path, handle, validPath)
    local size = handle:Size()
    if size > BW.Config.WorkshopModels.MaxBytes then return nil, "oversized" end
    if size < 32 then return nil, "archive" end
    local files, start = directory(handle, size)
    if not files then return nil, start or "unsupported" end

    local candidates, count = {}, 0
    for name, entry in pairs(files) do
        local stem = validPath(name) and name:sub(1, -5)
        if stem and files[stem .. ".vvd"] and files[stem .. ".dx90.vtx"] and playerHull(handle, start, entry) then
            count = count + 1
            if count > 32 then return nil, "unsupported" end
            candidates[name] = true
        end
    end
    if count == 0 then return nil, "empty" end

    local ok, mounted = game.MountGMA(path)
    if not ok or not mounted then return nil, "archive" end
    -- A listen host can reuse this exact download in the server filesystem.
    local pack = { candidates = {}, source = path }
    for _, fileName in ipairs(mounted) do
        local name = fileName:lower()
        if candidates[name] then pack.candidates[name] = 0 end
    end
    if not next(pack.candidates) then return nil, "archive" end
    return pack
end

--- Probes only the selected model for a viewer, once per mounted path. Client only.
---@param pack table # Mounted archive returned by Mount.
---@param path string # Exact model path received from the server.
---@return boolean? accepted # False for absent or incompatible models, nil for a temporary engine failure.
function MODULE:Supports(pack, path)
    local result = pack.candidates[path]
    if result ~= 0 then return result == true end
    result = compatible(path)
    if result ~= nil then pack.candidates[path] = result end
    return result
end

--- Builds the full sorted list only for inspections and explicit catalogue requests. Client only.
---@param pack table # Mounted archive returned by Mount.
---@return string[]? paths # Read-only compatible paths, nil if none could be verified.
---@return string? reason # Failure code, nil on success. A temporary failure must never ban the pack.
function MODULE:List(pack)
    if pack.paths then return pack.paths end
    local paths = {}
    for path in pairs(pack.candidates) do
        local ok = self:Supports(pack, path)
        if ok == nil then return nil, "archive" end
        if ok then paths[#paths + 1] = path end
    end
    if #paths == 0 then return nil, "empty" end
    table.sort(paths)
    pack.paths = paths
    return paths
end
