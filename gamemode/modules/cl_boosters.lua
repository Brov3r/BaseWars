---@class BWClientBoosters : BWModule # Private countdowns and predicted movement for the local consumer.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "Boosters"
MODULE.Author = "Brov3r"
MODULE.Dependencies = { "shop" }

---@type BWShop # Matches the cards with the server's physical jar catalog.
local shop
local channel, active, order
local products, icons, rings = {}, {}, {}

-- Cache one quadrant as horizontal spans. Rotate it four ways and clip just the unfinished quadrant.
local function makeRing(scale)
    if rings[scale] then return end
    local radius, inner = math.Round(16 * scale), math.Round(12 * scale)
    local ring = { radius = radius, inner = inner, icon = math.Round(8 * scale), step = math.Round(47 * scale) }
    for y = 1, radius do
        local dy = y - 0.5
        ring[y] = {
            left = math.Round(math.sqrt(math.max(0, inner * inner - dy * dy))),
            right = math.Round(math.sqrt(radius * radius - dy * dy))
        }
    end
    rings[scale] = ring
end

local function arc(ring, x, y, fraction)
    local radius = ring.radius
    local quarters = fraction * 4
    for quadrant = 0, math.ceil(quarters) - 1 do
        local part = quarters - quadrant
        local slope = part < 1 and math.tan(part * math.pi * 0.5)
        for i = 1, radius do
            local row = ring[i]
            local a, b = row.left, row.right
            if slope then b = math.min(b, math.floor((i - 0.5) * slope + 0.5)) end
            if b > a then
                if quadrant == 0 then surface.DrawRect(x + a, y - i, b - a, 1)
                elseif quadrant == 1 then surface.DrawRect(x + i - 1, y + a, 1, b - a)
                elseif quadrant == 2 then surface.DrawRect(x - b, y + i - 1, b - a, 1)
                else surface.DrawRect(x - i, y - b, 1, b - a) end
            end
        end
    end
end

local function badge(product, ring, x, y, fraction)
    local radius, half = ring.radius, ring.icon
    local color = BW.Config.Palette[product.def.BoosterColor]
    if fraction >= 1 then
        -- Shop cards always use a complete ring.
        draw.RoundedBox(radius, x - radius, y - radius, radius * 2, radius * 2, color)
        local r = ring.inner
        draw.RoundedBox(r, x - r, y - r, r * 2, r * 2, BW.Config.Colors.Surface)
    else
        draw.RoundedBox(radius, x - radius, y - radius, radius * 2, radius * 2, BW.Config.Colors.AllyRow)
        surface.SetDrawColor(color)
        arc(ring, x, y, fraction)
    end
    surface.SetMaterial(product.icon)
    surface.SetDrawColor(BW.Config.Palette.White)
    surface.DrawTexturedRect(x - half, y - half, half * 2, half * 2)
end

local function prepare()
    makeRing(1)
    for _, scale in ipairs(BW.Config.Fonts.HUD.Scales) do makeRing(scale) end
    products = {}
    for class, def in pairs(shop:BoosterDefinitions()) do
        local path = def.BoosterIcon
        icons[path] = icons[path] or Material(path, "smooth")
        products[class] = { def = def, icon = icons[path] }
        if active[class] then active[class].def = def end
    end
end

local function remove(index)
    active[order[index]] = nil
    table.remove(order, index)
end

local function receive()
    local class = net.ReadString()
    if class == "" then
        for i = #order, 1, -1 do remove(i) end
        return
    end
    local expires, now = net.ReadFloat(), CurTime()
    for i = #order, 1, -1 do
        local id = order[i]
        if active[id].expires <= now or (class == id and expires <= now) then remove(i) end
    end
    local product = products[class]
    if not product or expires <= now then return end
    if not active[class] then
        order[#order + 1] = class
        active[class] = { def = product.def }
    end
    active[class].expires = expires
end

--- Reads predicted abilities even when the local HUD is hidden. Client only.
---@param ply Player # Player being simulated by SetupMove.
---@return number? jump # Extra jump strength multiplier, nil without a live dose.
---@return table? dash # Per-dose tap and cooldown state, nil without a live dash.
function MODULE:Movement(ply)
    if #order == 0 or ply ~= LocalPlayer() then return nil, nil end
    local now = CurTime()
    local jump, dash = active.bw_booster_double_jump, active.bw_booster_dash
    return jump and jump.expires > now and jump.def.JumpMultiplier or nil, dash and dash.expires > now and dash or nil
end

--- Draws active doses from left to right in their original use order. Client only. Returns nothing.
---@param left number # Left edge in screen pixels after the vital bars.
---@param y number # Vertical center of the two bars in screen pixels.
---@param scale number # Current HUD style scale.
function MODULE:Draw(left, y, scale)
    if #order == 0 then return end
    local now, ring = CurTime(), rings[scale]
    if not ring then return end
    for i = #order, 1, -1 do
        if active[order[i]].expires <= now then remove(i) end
    end
    for i = 1, #order do
        local class = order[i]
        local product = products[class]
        if product then
            local fraction = (active[class].expires - now) / product.def.BoosterDuration
            badge(product, ring, left + ring.radius + (i - 1) * ring.step, y, math.min(1, fraction))
        end
    end
end

--- Supplies matching badges and instructions for booster shop cards. Client only.
---@param class string # Product ID from the shop catalog.
---@param details string # Usual price and requirements tooltip.
---@return string? tooltip # Extended tooltip, nil for other products.
---@return function? paint # Badge painter accepting center x and y, nil for other products.
function MODULE:ShopCard(class, details)
    local product = products[class]
    if not product then return nil, nil end
    local text = BW.Config.Text.Boosters
    local tooltip = string.Interpolate(text.Tooltip, {
        details = details, seconds = product.def.BoosterDuration,
        description = string.Interpolate(text.Descriptions[class], { currency = BW.Config.Economy.Currency }),
        timeout = BW.Config.Boosters.AutoSellTime
    })
    return tooltip, function(x, y) badge(products[class] or product, rings[1], x, y, 1) end
end

--- Prepare materials outside rendering and keep deadlines across refreshes. Client only. Returns nothing.
function MODULE:Init()
    shop = assert(BW.Loader.Modules.shop)
    active, order = self.State.active or {}, self.State.order or {}
    self.State.active, self.State.order = active, order
    channel = BW.Config.Boosters.Message
    prepare()
    self:Hook("InitPostEntity", prepare)
    self:Hook("OnReloaded", prepare)
    self:Hook("PlayerFootstep", function(_, ply)
        local dose = active.bw_booster_quiet
        if dose and ply == LocalPlayer() and dose.expires > CurTime() then return true end
    end)
    net.Receive(channel, receive)
end

--- Releases this activation's private receiver. Client only. Returns nothing.
function MODULE:Shutdown()
    if channel and net.Receivers[channel:lower()] == receive then net.Receivers[channel:lower()] = nil end
end
