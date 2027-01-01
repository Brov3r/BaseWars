BW.Log = BW.Log or {}

---@param ... any # Values to convert to text, including nil arguments.
---@return string message # Space-separated argument values without a trailing newline.
local function formatMessage(...)
    local count = select("#", ...)
    if count == 1 then return tostring((...)) end

    -- The argument count preserves nil values, including trailing ones.
    local parts = { ... }
    for i = 1, count do
        parts[i] = tostring(parts[i])
    end

    return table.concat(parts, " ")
end

--- Writes one formatted line to the local console. Returns nothing.
---@param level string # Uppercase level matching a key in BW.Config.Colors.Log.
---@param ... any # Values to include after the timestamp and level.
local function write(level, ...)
    local colors = BW.Config.Colors.Log

    MsgC(
        colors.Time, os.date("%H:%M:%S"),
        colors.Separator, " • ",
        colors[level], level,
        colors.Separator, " > ",
        colors.Text, formatMessage(...), "\n"
    )
end

--- Logs diagnostic details. Shared. Returns nothing.
---@param ... any # Diagnostic values to print, separated by spaces.
function BW.Log.debug(...)
    write("DEBUG", ...)
end

--- Logs an informational message. Shared. Returns nothing.
---@param ... any # Informational values to print, separated by spaces.
function BW.Log.info(...)
    write("INFO", ...)
end

--- Logs a completed operation. Shared. Returns nothing.
---@param ... any # Details of the successful operation, separated by spaces.
function BW.Log.success(...)
    write("SUCCESS", ...)
end

--- Logs a warning. Shared. Returns nothing.
---@param ... any # Warning details to print, separated by spaces.
function BW.Log.warn(...)
    write("WARN", ...)
end

--- Logs an error and a non-fatal stack trace. Shared. Returns nothing.
---@param ... any # Module name and error details to print before the stack trace.
function BW.Log.error(...)
    local message = formatMessage(...)
    write("ERROR", message)
    -- Forwarded client errors include the exception and stack but omit the preceding MsgC line.
    ErrorNoHaltWithStack(SERVER and "[BW.Server] " or "[BW.Client] ", message, "\n")
end
