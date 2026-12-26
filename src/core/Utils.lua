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

-- TTS runs MoonSharp, not PUC Lua. Its strings hold UTF-16 characters, and its
-- patterns compare only the low byte of each one: "‹" matches "9" and "%s"
-- matches some Cyrillic letters. So text a player typed never meets a pattern
-- with a non-ASCII character or %s in it; these helpers go character by character.
Utils.WIDE = #"é" == 1
local EACH = Utils.WIDE and "." or "[%z\1-\127\194-\244][\128-\191]*"

--- Replace single characters
-- @param s string Text
-- @param map table|function Character -> replacement (nil keeps it), or a function doing the same
-- @return string
function Utils.mapChars(s, map) return (tostring(s or ""):gsub(EACH, map)) end

local function blank(byte) return byte == 32 or (byte >= 9 and byte <= 13) end

--- Split text into lines. Not with "(.-)\n": MoonSharp gives up on a ".-" that
--- has to cross more than about a hundred characters.
-- @param s string Text
-- @return table Array of strings
function Utils.lines(s)
    local list, from = {}, 1
    while true do
        local at = s:find("\n", from, true)
        list[#list + 1] = s:sub(from, (at or #s + 1) - 1)
        if not at then return list end
        from = at + 1
    end
end

--- Trim surrounding whitespace
-- @param s string Text (nil is treated as empty)
-- @return string Trimmed text
function Utils.trim(s)
    s = tostring(s or "")
    local from, to = 1, #s
    while from <= to and blank(s:byte(from)) do from = from + 1 end
    while to >= from and blank(s:byte(to)) do to = to - 1 end
    return s:sub(from, to)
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

--- Shorten text to a number of characters, without splitting a UTF-8 character
function Utils.clip(s, max)
    s = tostring(s or "")
    local count, i = 0, 1
    while i <= #s do
        count = count + 1
        if count > max then return Utils.trim(s:sub(1, i - 1)) .. "…" end
        if Utils.WIDE then
            -- Emoji and fancy letters are two units; half of one is not valid XML.
            local unit = string.unicode(s, i)
            i = i + ((unit >= 0xD800 and unit < 0xDC00) and 2 or 1)
        else
            local b = s:byte(i)
            i = i + (b < 0x80 and 1 or b < 0xE0 and 2 or b < 0xF0 and 3 or 4)
        end
    end
    return s
end

return Utils
