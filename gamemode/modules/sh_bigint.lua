---@class BWBigInt : BWModule # Exact integer operations for player fields on both realms.
--- The loader supplies MODULE in this file's private environment.
---@diagnostic disable-next-line: undefined-global
local MODULE = MODULE

MODULE.Name = "BigInt"
MODULE.Author = "Brov3r"

local limit = 9007199254740991
local base = 1000000000

--- Converts a safe integer or signed decimal string to its compact exact value. Shared.
---@param value any # Untrusted value to check before storage or arithmetic.
---@return number|string|nil integer # Safe number or canonical decimal digits, nil for malformed or rounded input.
function MODULE.Normalize(value)
    if type(value) == "number" then
        if math.abs(value) <= limit and value % 1 == 0 then return value == 0 and 0 or value end
        return nil
    end
    if type(value) ~= "string" or not value:match("^%-?%d+$") then return nil end

    local digits = value:gsub("^%-?0*", "")
    if digits == "" then return 0 end
    local negative = value:sub(1, 1) == "-"
    if #digits < 16 or (#digits == 16 and digits <= "9007199254740991") then
        local small = tonumber(digits)
        return negative and -small or small
    end
    return negative and "-" .. digits or digits
end

--- Serializes an already normalized integer without scientific notation. Shared.
---@param value number|string # Exact integer returned by Normalize.
---@return string digits # Decimal digits including a minus sign for negative values.
function MODULE.Decimal(value)
    if type(value) == "string" then return value end
    return string.format("%.0f", value)
end

local parts = {}

--- Formats a nonnegative integer for narrow readouts without converting a long price to a double. Shared.
---@param value integer|string # Whole display value or canonical nonnegative decimal digits.
---@param units? table<integer, string> # Units by power of 1000, starting at index zero. Omit for K, M, B and T.
---@param ply? Player # Intended reader of server messages. Defaults to English on the server and local text on clients.
---@return string label # Up to four digits verbatim, then three significant digits, using exponents beyond the last suffix.
function MODULE.Compact(value, units, ply)
    local digits = MODULE.Decimal(value)
    local text = BW.TextFor(ply).Numbers
    if #digits <= 4 then
        if not units then return digits end
        parts.amount, parts.suffix = digits, units[0]
        return string.Interpolate(text.Measurement, parts)
    end

    -- Rounding the first four digits also handles the carry from 999.5K to 1M.
    local exponent = #digits - 1
    local lead = math.floor((tonumber(digits:sub(1, 4)) + 5) / 10)
    if lead == 1000 then lead, exponent = 100, exponent + 1 end
    local suffix = (units or text.Suffixes)[math.floor(exponent / 3)]
    local split = suffix and exponent % 3 + 1 or 1
    local head = tostring(lead)
    parts.whole, parts.fraction = head:sub(1, split), head:sub(split + 1):gsub("0+$", "")
    parts.amount = parts.fraction == "" and parts.whole or string.Interpolate(text.Fraction, parts)
    if not suffix then
        parts.exponent = exponent
        parts.amount = string.Interpolate(text.Exponent, parts)
        if not units then return parts.amount end
        suffix = units[0]
    end
    parts.suffix = suffix
    return string.Interpolate(units and text.Measurement or text.Compact, parts)
end

--- Builds a large integer from numeric groups without first rounding a large literal. Shared.
---@param first integer # Leading group of up to nine digits, optionally negative.
---@param ... integer # Remaining groups of nine digits each, padded with leading zeros.
---@return number|string integer # Exact normalized value for any BigInt field.
function MODULE.FromParts(first, ...)
    assert(type(first) == "number" and math.abs(first) < base and first % 1 == 0, "Invalid leading group")
    local groups = { MODULE.Decimal(first) }
    for i = 1, select("#", ...) do
        local part = select(i, ...)
        assert(type(part) == "number" and part >= 0 and part < base and part % 1 == 0, "Invalid group")
        groups[i + 1] = string.format("%09d", part)
    end
    return assert(MODULE.Normalize(table.concat(groups)))
end

-- Equal-length unsigned decimal strings sort in numeric order.
local function magnitude(a, b)
    if #a ~= #b then return #a < #b and -1 or 1 end
    if a == b then return 0 end
    return a < b and -1 or 1
end

--- Compares two normalized integers without converting large values to doubles. Shared.
---@param a number|string # Left operand in compact exact form.
---@param b number|string # Right operand in compact exact form.
---@return integer order # Minus one for less, zero for equal, one for greater.
function MODULE.Compare(a, b)
    if a == b then return 0 end
    if type(a) == "number" and type(b) == "number" then return a < b and -1 or 1 end
    local x, y = MODULE.Decimal(a), MODULE.Decimal(b)
    local nx, ny = x:sub(1, 1) == "-", y:sub(1, 1) == "-"
    if nx ~= ny then return nx and -1 or 1 end
    local order = magnitude(x, y)
    return nx and -order or order
end

--- Adds or subtracts normalized values in nine-digit groups when necessary. Shared.
---@param a number|string # Initial exact value.
---@param b number|string # Exact operand to add or subtract.
---@param subtract? boolean # Subtract the second operand when true. Defaults to addition.
---@return number|string result # Exact sum or difference, compacted when it fits in a safe number.
function MODULE.Add(a, b, subtract)
    if type(a) == "number" and type(b) == "number" then
        local result = subtract and a - b or a + b
        if math.abs(result) <= limit then return result end
    end

    local x, y = MODULE.Decimal(a), MODULE.Decimal(b)
    local nx, ny = x:sub(1, 1) == "-", y:sub(1, 1) == "-"
    if nx then x = x:sub(2) end
    if ny then y = y:sub(2) end
    if subtract then ny = not ny end
    if magnitude(x, y) < 0 then x, y, nx, ny = y, x, ny, nx end

    local sign = nx == ny and 1 or -1
    local i, j, carry = #x, #y, 0
    local count = math.ceil(i / 9)
    local groups = {}
    for k = count, 1, -1 do
        local left = tonumber(x:sub(math.max(1, i - 8), i))
        local right = j > 0 and tonumber(y:sub(math.max(1, j - 8), j)) or 0
        local sum = left + sign * right + carry
        carry = math.floor(sum / base)
        groups[k] = string.format("%09d", sum % base)
        i, j = i - 9, j - 9
    end
    local digits = (carry == 1 and "1" or "") .. table.concat(groups)
    return assert(MODULE.Normalize(nx and "-" .. digits or digits))
end

--- Rounds a share of a nonnegative integer down to whole units. Shared.
---@param value number|string # Exact nonnegative integer returned by Normalize.
---@param percent number # Percentage from 0 to 100 with up to two decimal places.
---@return number|string|nil share # Exact whole units, or nil for negative input or an invalid percentage.
function MODULE.Percent(value, percent)
    if type(percent) ~= "number" or not (percent >= 0 and percent <= 100) then return nil end
    if MODULE.Compare(value, 0) < 0 then return nil end
    local points = math.floor(percent * 100 + 0.5)
    if math.abs(percent * 100 - points) > 1e-8 then return nil end
    if points == 0 then return 0 end
    if points == 10000 then return value end
    if type(value) == "number" and value <= limit / 10000 then
        return math.floor(value * points / 10000)
    end

    -- Nine-digit chunks keep each product exact. Discard four decimal places only once.
    local digits = MODULE.Decimal(value)
    local groups, carry = {}, 0
    for i = #digits, 1, -9 do
        local product = tonumber(digits:sub(math.max(1, i - 8), i)) * points + carry
        groups[math.ceil(i / 9)] = string.format("%09d", product % base)
        carry = math.floor(product / base)
    end
    local scaled = tostring(carry) .. table.concat(groups)
    return MODULE.Normalize(scaled:sub(1, -5))
end

--- Applies a percentage and a remaining fraction before rounding once. Shared.
---@param price number|string # Exact nonnegative purchase price in whole currency units.
---@param percent number # Rate from 0 to 100 with up to two decimal places.
---@param health integer # Current hit points, clamped to the original range.
---@param maximum integer # Full hit points. A nonpositive maximum uses the full rate.
---@return number|string? amount # Whole units rounded down, or nil for an invalid rate.
function MODULE.ProratedPercent(price, percent, health, maximum)
    if health >= maximum or maximum <= 0 then return MODULE.Percent(price, percent) end
    local points = MODULE.Percent(10000, percent)
    if not points then return end

    -- Combine the percentage and HP before rounding. Decimal digits keep large prices exact.
    local numerator, denominator = points * math.max(health, 0), 10000 * maximum
    local digits, product, carry = MODULE.Decimal(price), {}, 0
    for i = #digits, 1, -1 do
        local value = (digits:byte(i) - 48) * numerator + carry
        product[i], carry = value % 10, math.floor(value / 10)
    end
    -- The refund cannot exceed the price, so the leading carry is already below the divisor.
    for i = 1, #digits do
        local value = carry * 10 + product[i]
        product[i], carry = math.floor(value / denominator), value % denominator
    end
    return MODULE.Normalize(table.concat(product))
end

--- Makes grouped numeric literals available in both realms. Returns nothing.
function MODULE:Init()
    assert(BW.BigInt == nil, "BW.BigInt is already registered")
    BW.BigInt = self.FromParts
end

--- Releases only the constructor installed by this module. Returns nothing.
function MODULE:Shutdown()
    if BW.BigInt == self.FromParts then BW.BigInt = nil end
end
