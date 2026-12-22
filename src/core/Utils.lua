--[[
CRUSADE CAMPAIGN TRACKER - Utilities
Small helpers with no knowledge of the campaign.
]]

local Utils = {}

local idCounter = 0

--- Create an id that is unique within and across sessions.
-- Letters and hyphens only as separators, so ids are always valid JSON object keys.
-- @param prefix string Short type prefix, e.g. "u" for unit
-- @return string Unique id
function Utils.newId(prefix)
    idCounter = idCounter + 1
    return string.format("%s-%d-%d-%d", prefix, os.time(), idCounter, math.random(1000, 9999))
end

--- Deep copy plain data (no cycles, no metatables)
-- @param value any Value to copy
-- @return any Copy
function Utils.deepCopy(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for k, v in pairs(value) do copy[k] = Utils.deepCopy(v) end
    return copy
end

--- Fill keys missing from target with copies from defaults (recursive for keyed
-- tables), and bring values of the wrong type into line: hand-edited exports
-- and other tools write numbers as text.
-- @param target table Table to complete
-- @param defaults table Default values
-- @return table target
function Utils.fillDefaults(target, defaults)
    for k, v in pairs(defaults) do
        if target[k] == nil then
            target[k] = Utils.deepCopy(v)
        elseif type(v) == "number" and type(target[k]) ~= "number" then
            target[k] = tonumber(target[k]) or v
        elseif type(v) == "string" and type(target[k]) ~= "string" then
            target[k] = type(target[k]) == "number" and tostring(target[k]) or v
        elseif type(v) == "table" and type(target[k]) ~= "table" then
            target[k] = Utils.deepCopy(v)
        elseif type(v) == "table" and type(target[k]) == "table" and next(v) ~= nil and v[1] == nil then
            Utils.fillDefaults(target[k], v)
        end
    end
    return target
end

--- Trim surrounding whitespace
-- @param s string Text (nil is treated as empty)
-- @return string Trimmed text
function Utils.trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

--- Clamp a number
-- @param value number Value
-- @param low number|nil Minimum
-- @param high number|nil Maximum
-- @return number Clamped value
function Utils.clamp(value, low, high)
    if low and value < low then return low end
    if high and value > high then return high end
    return value
end

--- Parse a whole number typed by a user
-- @param text string User text
-- @param fallback number Value when text is not a number
-- @return number Whole number
function Utils.toInt(text, fallback)
    local n = tonumber(Utils.trim(text))
    if not n or n ~= n or n > 1e9 or n < -1e9 then return fallback end
    return math.floor(n)
end

--- Find the index of a value in an array
-- @param list table Array
-- @param value any Value
-- @return number|nil Index
function Utils.indexOf(list, value)
    for i, v in ipairs(list) do
        if v == value then return i end
    end
    return nil
end

--- Remove the first occurrence of a value from an array
-- @param list table Array
-- @param value any Value
-- @return boolean True when something was removed
function Utils.removeValue(list, value)
    local i = Utils.indexOf(list, value)
    if i then table.remove(list, i) end
    return i ~= nil
end

--- Format a unix timestamp for display
-- @param timestamp number Unix time
-- @return string Date text
function Utils.formatDate(timestamp)
    if type(timestamp) ~= "number" then return "-" end
    return os.date("%d %b %Y %H:%M", timestamp)
end

--- Signed number, e.g. "+3" / "-1"
-- @param n number Number
-- @return string Text
function Utils.signed(n)
    return (n >= 0 and "+" or "") .. tostring(n)
end

return Utils
