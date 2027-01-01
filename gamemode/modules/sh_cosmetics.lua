---@class BWCosmetics : BWModule # Server-managed body slots and their client-visible selections.
---@field Layers table<string, string[]> # Ordered selection keys for each enabled body slot, shared by both realms.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Cosmetics"
MODULE.Author = "Brov3r"
MODULE.Dependencies = SERVER and { "database", "ownership" } or {}

local prefix = "bw_cosmetic_"
local settings, slots, items, baseSlots

local function isPlayer(ply)
    return isentity(ply) and IsValid(ply) and ply:IsPlayer()
end

local function validID(id)
    return type(id) == "string" and #id <= 64 and id:match("^[a-z0-9_%-]+$") ~= nil
end

local function validName(value)
    return type(value) == "string" and value:find("%S") and not value:find("%z")
end

local function positive(value)
    return type(value) == "number" and value > 0 and value < math.huge
end

local function validTransform(def)
    return type(def) == "table" and (def.Offset == nil or isvector(def.Offset))
        and (def.Angles == nil or isangle(def.Angles))
        and (def.Enabled == nil or type(def.Enabled) == "boolean")
end

local function validVisual(item)
    if item.Model ~= nil then
        return item.Trail == nil and validName(item.Model) and item.Model:lower():sub(-4) == ".mdl"
            and (item.Scale == nil or positive(item.Scale))
    end
    return validName(item.Trail) and (item.Width == nil or positive(item.Width))
        and (item.Lifetime == nil or positive(item.Lifetime))
        and (item.Color == nil or BW.Config.Palette[item.Color] ~= nil)
end

-- Only configured IDs cross the network. A disabled or missing definition leaves its database row intact.
local function configure()
    settings, slots, items, baseSlots = BW.Config.Cosmetics, {}, {}, {}
    MODULE.Layers = {}
    if not settings.Enabled then return end
    for id, slot in pairs(settings.Slots) do
        if not validID(id) or not validTransform(slot) or not (slot.Bone or slot.Attachment or slot.Origin == true)
            or (slot.Bone ~= nil and not validName(slot.Bone))
            or (slot.Attachment ~= nil and not validName(slot.Attachment)) then
            BW.Log.warn("[Cosmetics] Invalid slot", tostring(id))
        elseif slot.Enabled ~= false then
            slots[id] = slot
            -- Keep the original key for the first layer, including pre-shop saves.
            local layers = { id, id .. ":2", id .. ":3" }
            MODULE.Layers[id] = layers
            for _, key in ipairs(layers) do baseSlots[key] = id end
        end
    end
    for id, item in pairs(settings.Items) do
        if not validID(id) or not validTransform(item) or not settings.Slots[item.Slot] or not validVisual(item) then
            BW.Log.warn("[Cosmetics] Invalid item or slot for", tostring(id))
        elseif item.Enabled ~= false and slots[item.Slot] then
            items[id] = item
        end
    end
end

local function percentageBounds(low, high)
    return math.Clamp(math.floor(low), 1, 100), math.Clamp(math.floor(high), 100, 255)
end

--- Returns the adjustment range in integer steps. Shared.
---@param axis integer # Offsets (1-3), degrees (4-6), size (7), RGB (8), trail length (9) or fade time (10).
---@return integer minimum # Smallest permitted step relative to the configured item.
---@return integer maximum # Largest permitted step, bounded by the storage format.
function MODULE:FitBounds(axis)
    local fit = settings.Fit
    if axis == 7 then return percentageBounds(fit.SizeMin, fit.SizeMax) end
    if axis == 8 then return 0, 0xFFFFFF end
    if axis == 9 then return percentageBounds(fit.LengthMin, fit.LengthMax) end
    if axis == 10 then return percentageBounds(fit.LifetimeMin, fit.LifetimeMax) end
    if axis > 3 then return 0, math.Clamp(math.floor(fit.RotationLimit), 0, 360) end
    local limit = math.Clamp(math.floor(fit.OffsetLimit * 4), 0, 120)
    return -limit, limit
end

-- Keep the existing short format at 100%. Only extended rows need a placeholder for default RGB.
local function encodeFit(values)
    local length, lifetime = values[9] or 100, values[10] or 100
    if length == 100 and lifetime == 100 then
        return table.concat(values, ",", 1, values[8] and 8 or 7)
    end
    return table.concat(values, ",", 1, 7) .. "," .. (values[8] or -1) .. "," .. length .. "," .. lifetime
end

local function decodeFit(data)
    local values = { 0, 0, 0, 0, 0, 0, 100 }
    if data then
        local i = 1
        for value in data:gmatch("%-?%d+") do
            if i > 10 then break end
            if i ~= 8 or value ~= "-1" then
                values[i] = math.Clamp(tonumber(value) or 0, MODULE:FitBounds(i))
            end
            i = i + 1
        end
    end
    return values
end

--- Reads one active selection. Shared. Clients see only the server values received for this player.
---@param ply Player # Player whose cosmetics are being inspected.
---@param slot string # Selection key from Layers, e.g. head or head:2.
---@return string? id # Item ID, or nil for an empty, unavailable or disabled selection.
---@return string? fit # Packed local adjustments, absent for the default fit.
function MODULE:GetEquipped(ply, slot)
    if not baseSlots[slot] or not isPlayer(ply) then return nil end
    local id, fit = ply:GetNW2String(prefix .. slot, ""):match("^([^|]+)|?(.*)$")
    if items[id] and items[id].Slot == baseSlots[slot] then return id, fit ~= "" and fit or nil end
end

--- Finds the item's current layer or the first available one. Shared.
---@param ply Player # Wearer whose active selections should be checked.
---@param id string # Active cosmetic ID.
---@return string? key # Layer key, or nil if full or unavailable.
---@return boolean worn # True only if this exact item occupies the returned layer.
function MODULE:GetLayer(ply, id)
    local item, free = items[id], nil
    if not item or not isPlayer(ply) then return nil, false end
    for _, key in ipairs(self.Layers[item.Slot]) do
        local current = self:GetEquipped(ply, key)
        if current == id then return key, true end
        if not current and not free then free = key end
    end
    return free, false
end

--- Formats a coin amount using the configured separator and currency labels. Shared.
---@param value integer # Whole number of coins to display.
---@param ply? Player # Intended reader on the server. Defaults to English there and the local language on clients.
---@return string label # Localized balance with the singular or plural currency name.
function MODULE:FormatCoins(value, ply)
    local t = BW.TextFor(ply).Cosmetics
    return string.Interpolate(value == 1 and t.Single or t.Balance, {
        amount = string.Comma(value, BW.Config.Economy.Separator)
    })
end

--- Resolves a sale listing from the validated catalog. Shared.
---@param id string # Stable item ID from Cosmetics.Items.
---@return table? item # Read-only visual and price, or nil for hidden, unpriced or invalid listings.
function MODULE:GetShopItem(id)
    if not settings.Enabled or not settings.Shop.Enabled then return nil end
    local item = items[id]
    if not item or not positive(item.Price) or item.Price % 1 ~= 0 or item.Price > 2147483647 then return nil end
    if not validName(BW.Config.Text.Cosmetics.Items[id]) then return nil end
    return item
end

--- Quotes the role-based payout for a catalog item. Shared, with a fresh check on the server.
---@param ply Player # Seller whose current BaseWars role determines the percentage.
---@param id string # Stable ID of the item to sell back to the shop.
---@return integer? coins # Whole coins rounded down, or nil if no positive sale is available.
function MODULE:GetSellPrice(ply, id)
    local item = self:GetShopItem(id)
    if not item or not isPlayer(ply) then return end
    local rates = settings.Shop.SellPercent
    if type(rates) ~= "table" then return end
    local percent = rates[BW.RoleID(ply)] or rates.user
    if not positive(percent) or percent > 100 or percent % 1 ~= 0 then return end
    local coins = math.floor(item.Price * percent / 100)
    if coins > 0 then return coins end
end

if SERVER then
    ---@type BWDatabase # Provides bound SQLite queries and reports storage errors.
    local database
    ---@type BWOwnership # Resolves authenticated SteamID64 strings and temporary bot IDs.
    local ownership
    local schema = [[CREATE TABLE IF NOT EXISTS bw_cosmetics (
        owner TEXT NOT NULL, slot TEXT NOT NULL, item TEXT NOT NULL,
        PRIMARY KEY (owner, slot)
    )]]
    local selectRows = "SELECT slot, item FROM bw_cosmetics WHERE owner = ?"
    local fitSchema = [[CREATE TABLE IF NOT EXISTS bw_cosmetic_fits (
        owner TEXT NOT NULL, item TEXT NOT NULL, fit TEXT NOT NULL, PRIMARY KEY (owner, item)
    )]]
    local selectFits = "SELECT item, fit FROM bw_cosmetic_fits WHERE owner = ?"
    local saveFit = "INSERT OR REPLACE INTO bw_cosmetic_fits (owner, item, fit) VALUES (?, ?, ?)"
    local saveRow = "INSERT OR REPLACE INTO bw_cosmetics (owner, slot, item) VALUES (?, ?, ?)"
    local removeRow = "DELETE FROM bw_cosmetics WHERE owner = ? AND slot = ?"
    local pending

    --- Packs one item with this player's saved fit for the renderer. Server only.
    ---@param ply Player # Authenticated wearer or owner previewing an unequipped item.
    ---@param id string # Validated cosmetic ID. The caller checks ownership before private sync.
    ---@return string value # Bare ID for the default fit, otherwise the ID and packed adjustments.
    function MODULE:PackSelection(ply, id)
        local state = self.State[ply]
        local fit = state and state.fits[id]
        return fit and id .. "|" .. fit or id
    end

    --- Captures the visible, stationary layers without retaining a reference to the wearer. Server only.
    ---@param ply Player # Player whose equipped items and saved fitting adjustments are copied.
    ---@param limit integer # Maximum bytes available in the receiving entity's string fields.
    ---@return string outfit # Complete slot selections, empty without a loaded wardrobe or visible models.
    function MODULE:CaptureOutfit(ply, limit)
        local state = self.State[ply]
        if not state or not settings.Enabled then return "" end
        local selections, size = {}, 0
        for slot, id in pairs(state.selected) do
            local item = items[id]
            -- A stationary projection never produces movement samples for trails.
            if item and item.Model and item.Slot == baseSlots[slot] then
                local value = slot .. "=" .. self:PackSelection(ply, id) .. ";"
                if size + #value > limit then
                    BW.Log.warn("[Cosmetics] Projection outfit exceeds", limit, "bytes")
                    break
                end
                size = size + #value
                selections[#selections + 1] = value
            end
        end
        return table.concat(selections)
    end

    local function publish(ply, slot, id)
        local key = prefix .. slot
        local value = ""
        if items[id] and items[id].Slot == baseSlots[slot] then
            value = MODULE:PackSelection(ply, id)
        end
        if ply:GetNW2String(key, "") ~= value then ply:SetNW2String(key, value) end
    end

    local function load(mod, ply)
        if not settings.Enabled or not isPlayer(ply) then return end
        local state = mod.State[ply]
        if state or pending[ply] then return state end
        local key = ownership:GetKey(ply)
        local rows = key and (ply:IsBot() and {} or database:Query(selectRows, { key }))
        local fits = rows and (ply:IsBot() and {} or database:Query(selectFits, { key }))
        if not rows or not fits then
            -- Authentication can finish after PlayerInitialSpawn. Retry only outstanding loads.
            if not next(pending) then
                mod:Timer("RetryLoads", BW.Config.Database.RetryInterval, 1, function(active)
                    local batch = pending
                    pending = {}
                    for target in pairs(batch) do load(active, target) end
                end)
            end
            pending[ply] = true
            return
        end
        state = { key = key, selected = {}, fits = {} }
        mod.State[ply] = state
        for _, row in ipairs(fits) do
            state.fits[row.item] = encodeFit(decodeFit(row.fit))
        end
        for _, row in ipairs(rows) do
            if validID(row.slot) or validID(row.slot:match("^(.+):[23]$")) then
                state.selected[row.slot] = row.item
                publish(ply, row.slot, row.item)
            end
        end
        return state
    end

    local function change(mod, ply, slot, id)
        if not baseSlots[slot] then return false, "Unknown or disabled slot" end
        local state = load(mod, ply)
        if not state then return false, "Cosmetics unavailable" end
        if state.selected[slot] == id then return true end
        if not ply:IsBot() then
            local rows, err = database:Query(id and saveRow or removeRow, { state.key, slot, id })
            if not rows then return false, err end
        end
        state.selected[slot] = id
        publish(ply, slot, id)
        return true
    end

    --- Adds an item to its first free layer. Server only. The caller checks entitlement.
    ---@param ply Player # Authenticated player or bot. Bot selections last only for this connection.
    ---@param id string # Active item ID from BW.Config.Cosmetics.Items.
    ---@return boolean accepted # True after saving or if already equipped, false on rejection or storage failure.
    ---@return string? err # Internal reason for failure, or nil on success.
    function MODULE:Equip(ply, id)
        local item = items[id]
        if not item then return false, "Unknown or disabled cosmetic" end
        if not load(self, ply) then return false, "Cosmetics unavailable" end
        local key = self:GetLayer(ply, id)
        if not key then return false, "Slot full" end
        return change(self, ply, key, id)
    end

    --- Clears a slot even if its previous item has left the catalog. Server only.
    ---@param ply Player # Connected player whose selection should be cleared.
    ---@param slot string # Active selection key returned by GetLayer.
    ---@return boolean accepted # True for a cleared or empty slot, false on rejection or storage failure.
    ---@return string? err # Internal reason for failure, or nil on success.
    function MODULE:Unequip(ply, slot)
        return change(self, ply, slot, nil)
    end

    --- Saves a worn item's adjustment for this owner only. Server only. The caller checks ownership.
    ---@param ply Player # Authenticated wearer whose personal fit should change.
    ---@param id string # ID of the equipped item.
    ---@param values integer[] # Offsets, angles, size, optional RGB and a trail-only pair of length and fade percentages.
    ---@return boolean accepted # True after persisting the fit, false for invalid input or storage failure.
    ---@return string? err # Internal diagnostic on failure, otherwise nil.
    function MODULE:SaveFit(ply, id, values)
        local state = load(self, ply)
        local key, worn = self:GetLayer(ply, id)
        if not state or not worn or state.selected[key] ~= id then return false, "Not equipped" end
        if type(values) ~= "table" or #values > 10 then return false, "Invalid fit" end
        local extended = values[9] ~= nil or values[10] ~= nil
        if extended and not items[id].Trail then return false, "Invalid fit" end
        for i = 1, extended and 10 or 8 do
            local v = values[i]
            if i ~= 8 or v ~= nil then
                local low, high = self:FitBounds(i)
                if type(v) ~= "number" or v % 1 ~= 0 or v < low or v > high then return false, "Invalid fit" end
            end
        end
        local fit = encodeFit(values)
        if state.fits[id] == fit then return true end
        if not ply:IsBot() then
            local rows, err = database:Query(saveFit, { state.key, id, fit })
            if not rows then return false, err end
        end
        state.fits[id] = fit
        publish(ply, key, id)
        return true
    end

    local function restore(mod)
        configure()
        if settings.Enabled then
            assert(database:Query(schema))
            assert(database:Query(fitSchema))
        end
        for _, ply in ipairs(player.GetAll()) do
            local state = mod.State[ply]
            if state then
                state.fits = state.fits or {}
                for slot, id in pairs(state.selected) do publish(ply, slot, id) end
            elseif next(items) then
                load(mod, ply)
            end
        end
    end

    --- Restores selections after authentication and preserves them across respawns. Server only. Returns nothing.
    function MODULE:Init()
        database = assert(BW.Loader.Modules.database)
        ownership = assert(BW.Loader.Modules.ownership)
        pending = {}
        restore(self)
        self:Hook("PlayerInitialSpawn", function(mod, ply)
            if next(items) then load(mod, ply) end
        end)
        self:Hook("PlayerDisconnected", function(mod, ply)
            mod.State[ply], pending[ply] = nil, nil
        end)
        self:Hook("OnReloaded", function(mod)
            if settings ~= BW.Config.Cosmetics then restore(mod) end
        end)
    end
    return
end

local visuals, materials, keys = {}, {}, {}
local pose = Matrix()
local depthPasses = bit.bor(STUDIO_SHADOWDEPTHTEXTURE, STUDIO_SSAODEPTHTEXTURE)
local samples = 32

local function release(ply)
    local equipped = visuals[ply]
    visuals[ply] = nil
    if not equipped then return end
    for _, visual in pairs(equipped) do
        if IsValid(visual.model) then visual.model:Remove() end
    end
end

--- Resolves the fitting room and world tint without changing the configured opacity. Client only.
---@param id string # Active cosmetic ID whose original color is used on reset.
---@param rgb? integer # Packed 0xRRGGBB override, absent to use the original texture or trail color.
---@return Color tint # Read-only tint. White preserves the original model texture.
function MODULE:GetTint(id, rgb)
    local item = items[id]
    local base = BW.Config.Palette[item and item.Trail and item.Color or "White"]
    if rgb == nil then return base end
    return Color(math.floor(rgb / 65536), math.floor(rgb / 256) % 256, rgb % 256, base.a)
end

local function selectVisual(equipped, slot, value)
    local previous = equipped[slot]
    if not previous and (not value or value == "") then return end
    if previous and previous.value == value then return end
    local id, fit = (value or ""):match("^([^|]+)|?(.*)$")
    if previous and previous.id ~= id then
        if IsValid(previous.model) then previous.model:Remove() end
        equipped[slot], previous = nil, nil
    end
    local item = items[id]
    if not item or item.Slot ~= baseSlots[slot] or (item.Trail and not materials[item.Trail]) then return end
    local anchor = slots[item.Slot]
    -- Compose both offsets only when the selection changes. The animated pose is applied at draw time.
    local offset, angles = LocalToWorld(item.Offset or vector_origin, item.Angles or angle_zero,
        anchor.Offset or vector_origin, anchor.Angles or angle_zero)
    local factor, rgb, length, lifetime = 1, nil, 100, 100
    if fit ~= "" then
        local v = decodeFit(fit)
        factor, rgb = v[7] / 100, v[8]
        length, lifetime = v[9] or 100, v[10] or 100
        offset, angles = LocalToWorld(Vector(v[1] / 4, v[2] / 4, v[3] / 4), Angle(v[4], v[5], v[6]), offset, angles)
    end
    -- Moving a slider changes the transform, never the client model or its material.
    local visual = previous or { id = id, item = item, anchor = anchor }
    visual.offset, visual.angles, visual.value = offset, angles, value
    visual.color = (item.Trail or rgb ~= nil) and MODULE:GetTint(id, rgb) or nil
    if id == "combat_helmet" then visual.color = BW.Config.Palette.LightGreen end
    if item.Trail then
        local base = item.Lifetime or 0.5
        visual.width = (item.Width or 8) * factor
        visual.history = base * length / 100
        visual.fade = base * lifetime / 100
        visual.previewLength = 40 * length / 100
        if not previous then
            visual.points, visual.times, visual.count, visual.last = {}, {}, 0, 0
        end
    else
        local scale = (item.Scale or 1) * factor
        if scale ~= visual.scale and IsValid(visual.model) then visual.model:SetModelScale(scale, 0) end
        visual.scale = scale
    end
    equipped[slot] = visual
end

local function prepare()
    for ply in pairs(visuals) do release(ply) end
    configure()
    -- This client-only layer leaves all three wearable head slots available.
    if items.combat_helmet then baseSlots.helmet = "head" end
    if items.combat_antiscan then baseSlots.antiscan = "waist" end
    materials, keys = {}, {}
    for _, item in pairs(items) do
        for _, slot in ipairs(MODULE.Layers[item.Slot]) do keys[prefix .. slot] = slot end
        local name = item.Trail
        if name and materials[name] == nil then
            local material = Material(name)
            if material:IsError() then
                BW.Log.warn("[Cosmetics] Missing trail material", name)
                materials[name] = false
            else
                materials[name] = material
            end
        end
    end
end

--- Returns a preloaded material for a trail thumbnail. Client only.
---@param path string # Material path from the validated definition.
---@return IMaterial? material # Cached material or nil if missing or disabled.
function MODULE:GetTrailMaterial(path)
    return materials[path] or nil
end

local yaw = Angle()
local function transform(ply, model, visual, origin)
    if visual.playerModel ~= model then
        visual.playerModel = model
        local anchor = visual.anchor
        visual.attachment = anchor.Attachment and ply:LookupAttachment(anchor.Attachment)
        visual.bone = anchor.Bone and ply:LookupBone(anchor.Bone)
        visual.count = 0
    end
    if visual.anchor.Origin == true then
        -- Looking up or down must not tilt the offset away from the floor.
        yaw.y = (origin and ply:GetRenderAngles() or ply:GetAngles()).y
        return LocalToWorld(visual.offset, visual.angles, origin or ply:GetPos(), yaw)
    end
    if visual.attachment and visual.attachment > 0 then
        local data = ply:GetAttachment(visual.attachment)
        if data then return LocalToWorld(visual.offset, visual.angles, data.Pos, data.Ang) end
    end
    if not visual.bone then return end
    pose:Identity()
    ply:CopyBoneMatrix(visual.bone, pose)
    local pos = pose:GetTranslation()
    if pos:IsZero() then return end
    return LocalToWorld(visual.offset, visual.angles, pos, pose:GetAngles())
end

local function drawModel(visual, pos, angles)
    local model = visual.model
    if not model or not IsValid(model) then
        if visual.retry and visual.retry > CurTime() then return end
        local created = ClientsideModel(visual.item.Model)
        if not created or not IsValid(created) then
            visual.retry = CurTime() + 5
            BW.Log.warn("[Cosmetics] Cannot create model", visual.item.Model)
            return
        end
        model = created
        visual.model = model
        model:SetNoDraw(true)
        model:SetModelScale(visual.scale, 0)
    end
    model:SetPos(pos)
    model:SetAngles(angles)
    model:SetupBones()
    if visual.id == "combat_helmet" then visual.seen = CurTime() end
    local color = visual.color
    if not color then
        model:DrawModel()
        return
    end
    -- Preserve lighting and any tint already applied by the surrounding render pass.
    local r, g, b = render.GetColorModulation()
    render.SetColorModulation(r * color.r / 255, g * color.g / 255, b * color.b / 255)
    model:DrawModel()
    render.SetColorModulation(r, g, b)
end

-- A bounded client-side history keeps trails out of the server entity list and network stream.
local function drawTrail(visual, pos, origin)
    local item, now = visual.item, CurTime()
    local points, times, last = visual.points, visual.times, visual.last
    local width = visual.width
    local count = visual.count
    -- Only player displacement emits a trail. Turning or animating an attachment is not travel.
    local distance = count > 0 and visual.origin:DistToSqr(origin) or 0
    local elapsed = count > 0 and now - visual.seen or 0
    if elapsed < 0 or elapsed > 0.25 or distance > 256 * 256 then count = 0 end
    visual.seen = now
    -- One unit ages out a full ribbon. Switching rates leaves existing points at their current age.
    local moving = distance >= 0.01
    local clock = count > 0 and visual.clock + elapsed / (moving and visual.history or visual.fade) or 0
    visual.clock = clock
    while count > 0 and clock - times[(last - count) % samples + 1] >= 1 do
        count = count - 1
    end

    if count == 0 or moving then
        -- Between samples only the moving tip follows the player. All older points stay in world space.
        if count < 2 or clock >= visual.nextSample then
            last = last % samples + 1
            count = math.min(count + 1, samples)
            visual.nextSample = clock + 1 / samples
        end
        visual.origin = origin
        points[last], times[last] = pos, clock
    elseif count == 1 then
        -- A single invisible starting point can follow a new stance until movement resumes.
        points[last], times[last] = pos, clock
    end
    visual.count, visual.last = count, last
    if count < 2 then return end
    render.SetMaterial(materials[item.Trail])
    render.StartBeam(count)
    for i = 0, count - 1 do
        local index = (last - i - 1) % samples + 1
        local age = clock - times[index]
        -- Freeze the texture with the last movement while the entire ribbon tapers away.
        local texture = times[last] - times[index]
        render.AddBeam(points[index], width * (1 - age), texture, visual.color)
    end
    render.EndBeam()
end

--- Copies the local player's current settings for editing. Client only.
---@param key string # Equipped layer key from GetLayer.
---@return integer[] values # Offsets, angles, size, optional RGB and trail percentages. All percentages default to 100.
function MODULE:GetFit(key)
    local id, fit = self:GetEquipped(LocalPlayer(), key)
    local values = decodeFit(fit)
    if items[id] and items[id].Trail then
        values[9], values[10] = values[9] or 100, values[10] or 100
    end
    return values
end

--- Updates only the mannequin's slots, leaving the player's live selections untouched. Client only. Returns nothing.
---@param ent Entity # Client model owned and removed by the fitting room panel.
---@param outfit table<string, string> # Equipped IDs by layer, with an optional packed try-on selection.
---@param editing? string # ID being adjusted locally, absent while browsing.
---@param values? integer[] # Unsaved transforms, optional RGB and trail settings, absent while browsing.
function MODULE:SetPreview(ent, outfit, editing, values)
    if not IsValid(ent) or ent:IsPlayer() then return end
    local equipped = visuals[ent] or {}
    visuals[ent] = equipped
    local ply = LocalPlayer()
    for _, slot in pairs(keys) do
        local id = outfit[slot]
        local value = id
        if id and id == editing and values then
            value = id .. "|" .. encodeFit(values)
        elseif id then
            local worn, fit = self:GetEquipped(ply, slot)
            if worn == id and fit then value = id .. "|" .. fit end
        end
        selectVisual(equipped, slot, value)
    end
end

-- The stationary mannequin shows a short straight sample aligned with its facing direction.
local point = Vector()
local function previewTrail(visual, pos, ent)
    local forward, length = ent:GetForward(), visual.previewLength
    point:SetUnpacked(pos.x - forward.x * length, pos.y - forward.y * length, pos.z)
    render.SetMaterial(materials[visual.item.Trail])
    render.StartBeam(2)
    render.AddBeam(pos, visual.width, 0, visual.color)
    render.AddBeam(point, visual.width * 0.05, 1, visual.color)
    render.EndBeam()
end

local function drawOutfit(ent, equipped, origin, trailsOnly)
    local model = ent:GetModel()
    local showTrails = not origin or not BW.Graphics or BW.Graphics.Values.Effects > 0
    for _, visual in pairs(equipped) do
        if visual.item.Model and not trailsOnly then
            local pos, angles = transform(ent, model, visual, origin)
            if pos then drawModel(visual, pos, angles) end
        elseif visual.item.Trail and showTrails then
            local pos = transform(ent, model, visual, origin)
            if pos and origin then
                drawTrail(visual, pos, origin)
            elseif pos then
                previewTrail(visual, pos, ent)
            end
        end
    end
end

--- Draws the fitting room outfit in the model panel's 3D context. Client only. Returns nothing.
---@param ent Entity # Mannequin just rendered by DModelPanel.
function MODULE:DrawPreview(ent)
    if IsValid(ent) and visuals[ent] then drawOutfit(ent, visuals[ent]) end
end

--- Draw the decoy's frozen layers using the same fitting and distance rules as a player. Client only. Returns nothing.
---@param ent BWHologram # Already drawn body whose bones and attachments are ready for accessories.
---@param flags number # Studio flags from the current opaque render pass.
function MODULE:DrawHologram(ent, flags)
    if not settings.Enabled or bit.band(flags or 0, depthPasses) ~= 0 or halo.RenderedEntity() == ent then return end
    local equipped = visuals[ent]
    if equipped and not next(equipped) then return end
    local range = BW.Graphics and math.min(settings.MaxDist, BW.Graphics.Values.Cosmetics) or settings.MaxDist
    local origin = ent:GetPos()
    if range <= 0 or EyePos():DistToSqr(origin) > range * range then return end
    if not equipped then
        local outfit = ent:GetOutfitA() .. ent:GetOutfitB() .. ent:GetOutfitC()
        equipped = {}
        visuals[ent] = equipped
        for slot, value in outfit:gmatch("([^=;]+)=([^;]+);") do
            selectVisual(equipped, slot, value)
        end
    end
    drawOutfit(ent, equipped, origin)
end

-- Reuse the last visible model as short-lived local debris, never a second usable pickup.
local function dropHelmet(ply, visual)
    if not visual or visual.id ~= "combat_helmet" or not visual.seen or CurTime() - visual.seen > 0.1 then return end
    if not IsValid(ply) or not ply:Alive() or ply:IsDormant() or ply:GetNoDraw()
        or BW.IsHidden(ply) or ply:GetNWBool("BW_IsInvis") then return end
    if BW.Graphics and BW.Graphics.Values.Effects <= 0 then return end
    local model = visual.model
    if not IsValid(model) or not model:PhysicsInitBox(model:GetModelBounds()) then return end
    local body = model:GetPhysicsObject()
    if not IsValid(body) then return end
    visual.model = nil
    model:SetCollisionGroup(COLLISION_GROUP_DEBRIS)
    model:SetColor(visual.color)
    model:SetNoDraw(false)
    body:Wake()
    body:SetVelocity(ply:GetVelocity() - ply:GetForward() * 80 + vector_up * 130)
    body:AddAngleVelocity(VectorRand() * 400)
    SafeRemoveEntityDelayed(model, 3)
end

local function headgear(ply, equipped, hits)
    if hits <= 0 then dropHelmet(ply, equipped.helmet) end
    selectVisual(equipped, "helmet", hits > 0 and "combat_helmet" or nil)
end

local function drawPlayer(ply, flags, trailsOnly)
    if not next(keys) or not settings.Enabled or not positive(settings.MaxDist) then return end
    local equipped = visuals[ply]
    if equipped and not next(equipped) then return end
    if bit.band(flags or 0, depthPasses) ~= 0 or halo.RenderedEntity() == ply then return end
    if not IsValid(ply) or not ply:Alive() or ply:IsDormant() or ply:GetNoDraw() then return end
    if trailsOnly then
        if ply:ShouldDrawLocalPlayer() or ply:GetViewEntity() ~= ply then return end
    elseif ply == LocalPlayer() and not ply:ShouldDrawLocalPlayer() then
        return
    end
    local range = BW.Graphics and math.min(settings.MaxDist, BW.Graphics.Values.Cosmetics) or settings.MaxDist
    local origin = ply:GetPos()
    if range <= 0 or EyePos():DistToSqr(origin) > range * range then return end
    local admin = BW.Loader.Modules.admin
    if BW.IsHidden(ply) or ply:GetNWBool("BW_IsInvis") then return end
    if admin and admin.Translucent and admin.Translucent[ply:UserID()] then return end

    if not equipped then
        -- The first draw can follow an initial snapshot, a full update or a Lua refresh.
        equipped = {}
        visuals[ply] = equipped
        for key, slot in pairs(keys) do selectVisual(equipped, slot, ply:GetNW2String(key, "")) end
        headgear(ply, equipped, ply:GetNW2Int("bw_HelmetHits", 0))
        selectVisual(equipped, "antiscan", ply:GetNW2Bool("bw_AntiScan", false) and "combat_antiscan" or nil)
        if not next(equipped) then return end
    end
    drawOutfit(ply, equipped, origin, trailsOnly)
end

--- Tracks only changed slots after the first visible frame. Client only. Returns nothing.
function MODULE:Init()
    prepare()
    self:Hook("PostPlayerDraw", function(_, ply, flags)
        drawPlayer(ply, flags, false)
    end)
    -- First person skips PostPlayerDraw. Share its history across camera switches without drawing headgear.
    self:Hook("PostDrawTranslucentRenderables", function(_, depth, skybox, sky3D)
        if depth or sky3D or (skybox and sky3D == nil) then return end
        if BW.Graphics and BW.Graphics.Values.Effects <= 0 then return end
        drawPlayer(LocalPlayer(), 0, true)
    end)
    self:Hook("EntityNetworkedVarChanged", function(_, ent, name, _, value)
        -- The engine still returns the previous value inside this hook.
        local equipped = visuals[ent]
        if not equipped then return end
        if name == "bw_HelmetHits" then
            headgear(ent, equipped, value or 0)
            return
        end
        if name == "bw_AntiScan" then
            selectVisual(equipped, "antiscan", value and "combat_antiscan" or nil)
            return
        end
        local slot = keys[name]
        if slot then selectVisual(equipped, slot, value) end
    end)
    self:Hook("EntityRemoved", function(_, ent) release(ent) end)
    self:Hook("OnReloaded", function()
        if settings ~= BW.Config.Cosmetics then prepare() end
    end)
end

--- Releases manually drawn models before the loader replaces this module. Client only. Returns nothing.
function MODULE:Shutdown()
    for ply in pairs(visuals) do release(ply) end
end
