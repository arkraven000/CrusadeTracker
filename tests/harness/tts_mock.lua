--[[
Strict mock of the Tabletop Simulator API, for running the mod headless under Lua 5.1.

Semantics follow https://api.tabletopsimulator.com/ . Two rules matter most:
  * UI.setXmlTable applies on a LATER frame; until then UI.loading is true and
    getXmlTable/getAttribute return stale data (documented TTS behaviour).
  * Unknown members of an API table raise an error instead of returning nil, so
    a call to a function TTS does not have fails the test run.
]]
local Mock = { frame = 0, messages = {}, logs = {}, tabs = {}, vectorLines = {}, seated = {} }

-- MoonSharp -----------------------------------------------------------------
-- TTS runs MoonSharp. Fail here where it would raise an error or quietly match
-- the wrong characters, so that plain Lua 5.1 notices too.
local find, gsub = string.find, string.gsub
if #"é" == 2 then
    local remove = table.remove
    table.remove = function(t, i)
        if i ~= nil and (i < 1 or i > #t + 1 or #t == 0) then error("table.remove: position out of range (an error in TTS)", 2) end
        if i == nil then return remove(t) end
        return remove(t, i)
    end
    local EACH = "[%z\1-\127\194-\244][\128-\191]*" -- Utils.mapChars; TTS never takes that branch
    for _, name in ipairs({ "gsub", "match", "gmatch", "find" }) do
        local fn = string[name]
        string[name] = function(s, pattern, a, b)
            local plain = name == "find" and b
            if not plain and pattern ~= EACH and find(pattern, "[\128-\255]") then error("non-ASCII pattern (matches the wrong characters in TTS): " .. pattern, 2) end
            if a == nil then return fn(s, pattern) end
            return fn(s, pattern, a, b)
        end
    end
end

--- Is it whole characters only? Half an emoji makes TTS's XML parser fail.
local checked = {}
function Mock.validText(s)
    if checked[s] == nil then checked[s] = Mock.wholeCharacters(s) end
    return checked[s]
end
function Mock.wholeCharacters(s)
    if #"é" == 2 then 
        for _, whole in ipairs({ "[\194-\223][\128-\191]", "[\224-\239][\128-\191][\128-\191]", "[\240-\244][\128-\191][\128-\191][\128-\191]" }) do s = gsub(s, whole, "") end
        return find(s, "[\128-\255]") == nil
    end
    local i = 1
    while i <= #s do
        local unit = string.unicode(s, i)
        if unit >= 0xDC00 and unit < 0xE000 then return false end
        if unit >= 0xD800 and unit < 0xDC00 then
            local low = i < #s and string.unicode(s, i + 1) or 0
            if low < 0xDC00 or low >= 0xE000 then return false end
            i = i + 1
        end
        i = i + 1
    end
    return true
end

-- JSON ----------------------------------------------------------------------
local escapes = { ['"'] = '\\"', ['\\'] = '\\\\', ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }
local function encodeString(s)
    return '"' .. s:gsub('[%z\1-\31"\\]', function(c)
        return escapes[c] or string.format("\\u%04x", c:byte())
    end) .. '"'
end
local function encode(v, seen)
    local t = type(v)
    if v == nil then return "null" end
    if t == "boolean" then return tostring(v) end
    if t == "string" then return encodeString(v) end
    if t == "number" then
        assert(v == v and v ~= math.huge and v ~= -math.huge, "JSON.encode: non-finite number")
        if v == math.floor(v) and math.abs(v) < 1e15 then return string.format("%d", v) end
        return string.format("%.14g", v)
    end
    assert(t == "table", "JSON.encode: cannot encode a " .. t)
    assert(not seen[v], "JSON.encode: circular reference")
    seen[v] = true
    local count, max = 0, 0
    for k in pairs(v) do
        count = count + 1
        if type(k) == "number" then
            assert(k >= 1 and k == math.floor(k), "JSON.encode: bad numeric key")
            max = math.max(max, k)
        else
            assert(type(k) == "string", "JSON.encode: bad key type " .. type(k))
            max = math.huge
        end
    end
    local out = {}
    if max == count then
        for i = 1, count do out[i] = encode(v[i], seen) end
        seen[v] = nil
        return "[" .. table.concat(out, ",") .. "]"
    end
    assert(max == math.huge, "JSON.encode: sparse array")
    for k, x in pairs(v) do
        assert(type(k) == "string", "JSON.encode: mixed keys")
        out[#out + 1] = encodeString(k) .. ":" .. encode(x, seen)
    end
    table.sort(out)
    seen[v] = nil
    return "{" .. table.concat(out, ",") .. "}"
end

local function utf8char(n)
    if n < 0x80 then return string.char(n) end
    if n < 0x800 then return string.char(0xC0 + math.floor(n / 64), 0x80 + n % 64) end
    return string.char(0xE0 + math.floor(n / 4096), 0x80 + math.floor(n / 64) % 64, 0x80 + n % 64)
end
local unescapes = { n = "\n", t = "\t", r = "\r", b = "\b", f = "\f", ["/"] = "/", ["\\"] = "\\", ['"'] = '"' }
local function decode(s)
    assert(type(s) == "string", "JSON.decode: expected a string")
    local i = 1
    local value
    local function ws() i = s:find("%S", i) or #s + 1 end
    local function str()
        local out = {}
        i = i + 1
        while true do
            local j = assert(s:find('["\\]', i), "JSON.decode: unterminated string")
            out[#out + 1] = s:sub(i, j - 1)
            if s:sub(j, j) == '"' then i = j + 1 return table.concat(out) end
            local e = s:sub(j + 1, j + 1)
            if e == "u" then
                out[#out + 1] = utf8char(tonumber(s:sub(j + 2, j + 5), 16))
                i = j + 6
            else
                out[#out + 1] = assert(unescapes[e], "JSON.decode: bad escape")
                i = j + 2
            end
        end
    end
    value = function()
        ws()
        local c = s:sub(i, i)
        if c == "{" or c == "[" then
            local isArray, close, t = c == "[", c == "[" and "]" or "}", {}
            i = i + 1
            ws()
            if s:sub(i, i) == close then i = i + 1 return t end
            while true do
                ws()
                if isArray then
                    t[#t + 1] = value()
                else
                    assert(s:sub(i, i) == '"', "JSON.decode: expected a key")
                    local k = str()
                    ws()
                    assert(s:sub(i, i) == ":", "JSON.decode: expected ':'")
                    i = i + 1
                    t[k] = value()
                end
                ws()
                local d = s:sub(i, i)
                i = i + 1
                if d == close then return t end
                assert(d == ",", "JSON.decode: expected ',' or close")
            end
        elseif c == '"' then return str()
        elseif s:sub(i, i + 3) == "true" then i = i + 4 return true
        elseif s:sub(i, i + 4) == "false" then i = i + 5 return false
        elseif s:sub(i, i + 3) == "null" then i = i + 4 return nil end
        local num = assert(s:match("^-?%d+%.?%d*[eE]?[+-]?%d*", i), "JSON.decode: unexpected '" .. c .. "'")
        i = i + #num
        return tonumber(num)
    end
    local result = value()
    ws()
    assert(i > #s, "JSON.decode: trailing data")
    return result
end

local function strict(name, t)
    return setmetatable(t, { __index = function(_, k)
        error("TTS API has no " .. name .. "." .. tostring(k), 2)
    end })
end
local function copy(v)
    if type(v) ~= "table" then return v end
    local r = {}
    for k, x in pairs(v) do r[k] = copy(x) end
    return r
end
Mock.encode, Mock.decode, Mock.copy = encode, decode, copy

-- Frames --------------------------------------------------------------------
local queue, nextId = {}, 0
local function schedule(frames, fn, every)
    nextId = nextId + 1
    queue[#queue + 1] = { id = nextId, at = Mock.frame + math.max(1, frames), fn = fn, every = every }
    return nextId
end
--- Advance N frames (default enough for a render and its load to settle).
function Mock.step(n)
    for _ = 1, n or 12 do
        Mock.frame = Mock.frame + 1
        local due, rest = {}, {}
        for _, e in ipairs(queue) do
            if e.at <= Mock.frame then due[#due + 1] = e else rest[#rest + 1] = e end
        end
        queue = rest
        for _, e in ipairs(due) do
            e.fn()
            if e.every then
                e.at = Mock.frame + e.every
                queue[#queue + 1] = e
            end
        end
    end
end

-- UI ------------------------------------------------------------------------
local live = {}
Mock.setXmlCalls = 0
local function find(nodes, id)
    for _, n in ipairs(nodes) do
        if n.attributes and n.attributes.id == id then return n end
        local hit = n.children and find(n.children, id)
        if hit then return hit end
    end
end
local uiState = { loading = false }
local uiApi = strict("UI", {
    getXmlTable = function() return copy(live) end,
    setXmlTable = function(data)
        assert(type(data) == "table", "setXmlTable: expected a table")
        assert(data.tag == nil, "setXmlTable: expected an ARRAY of elements")
        local function check(nodes)
            for _, n in ipairs(nodes) do
                for k, v in pairs(n.attributes or {}) do assert(Mock.validText(tostring(v)), "setXmlTable: broken character in " .. k) end
                check(n.children or {})
            end
        end
        check(data)
        Mock.setXmlCalls = Mock.setXmlCalls + 1
        local snapshot = copy(data)
        uiState.loading = true
        schedule(2, function() live = snapshot uiState.loading = false end)
        return true
    end,
    getAttribute = function(id, a) local n = find(live, id) return n and n.attributes[a] end,
    setAttribute = function(id, a, v)
        assert(type(id) == "string" and type(a) == "string", "setAttribute: bad arguments")
        local n = find(live, id)
        if not n then
            Mock.logs[#Mock.logs + 1] = "setAttribute on missing id " .. id
            return false
        end
        n.attributes[a] = tostring(v)
        return true
    end,
})
UI = setmetatable({}, { __index = function(_, k)
    if k == "loading" then return uiState.loading end
    return uiApi[k]
end })
function Mock.liveUI() return live end
function Mock.presetUI(nodes) live = copy(nodes) end

-- Everything else -------------------------------------------------------------
JSON = strict("JSON", { encode = function(v) return encode(v, {}) end, decode = decode,
    encode_pretty = function(v) return encode(v, {}) end })
Wait = strict("Wait", {
    frames = function(fn, n) return schedule(n or 1, fn) end,
    time = function(fn, s, reps) return schedule(math.ceil(s * 60), fn, reps == -1 and math.ceil(s * 60) or nil) end,
    condition = function(fn, cond, timeout, onTimeout)
        local last = timeout and Mock.frame + timeout * 60
        local function poll()
            if cond() then fn() elseif last and Mock.frame > last then (onTimeout or function() end)() else schedule(1, poll) end
        end
        return schedule(1, poll)
    end,
    stop = function(id)
        for i, e in ipairs(queue) do if e.id == id then table.remove(queue, i) return true end end
        return false
    end,
})
Notes = strict("Notes", {
    getNotebookTabs = function()
        local r = {}
        for i, t in ipairs(Mock.tabs) do r[i] = { index = i - 1, title = t.title, body = t.body, color = t.color } end
        return r
    end,
    addNotebookTab = function(p)
        assert(type(p.title) == "string", "addNotebookTab: title required")
        if Mock.notebookFull then return -1 end
        Mock.tabs[#Mock.tabs + 1] = { title = p.title, body = p.body or "", color = p.color or "Grey" }
        return #Mock.tabs - 1
    end,
    editNotebookTab = function(p)
        local t = assert(Mock.tabs[p.index + 1], "editNotebookTab: no such tab")
        t.title, t.body, t.color = p.title or t.title, p.body or t.body, p.color or t.color
        return true
    end,
    removeNotebookTab = function(i) table.remove(Mock.tabs, i + 1) return true end,
    setNotes = function() return true end,
    getNotes = function() return "" end,
})
function broadcastToAll(m, c) assert(type(m) == "string" and (c == nil or type(c) == "table")) Mock.messages[#Mock.messages + 1] = m return true end
function printToAll(m, c) return broadcastToAll(m, c) end
function broadcastToColor(m, color, c) assert(type(color) == "string") Mock.messages[#Mock.messages + 1] = "@" .. color .. " " .. m return true end
function printToColor(m, color, c) return broadcastToColor(m, color, c) end
function log(m) Mock.logs[#Mock.logs + 1] = tostring(m) end
print = (function(real) Mock.print = real return function(m) Mock.logs[#Mock.logs + 1] = tostring(m) end end)(print)

Mock.web = {} -- url -> { text = , is_error = , error = , response_code = }
WebRequest = strict("WebRequest", {
    get = function(url, cb)
        schedule(3, function()
            cb(Mock.web[url] or { is_error = true, error = "Cannot resolve host", text = "", response_code = 0, is_done = true })
        end)
    end,
})
Time = setmetatable({}, { __index = function(_, k)
    if k == "time" then return Mock.frame / 60 end
    error("TTS API has no Time." .. tostring(k), 2)
end })

--- Seat players. e.g. Mock.seat{ {color="White", steam_name="Ana", host=true}, ... }
function Mock.seat(list)
    Mock.seated = {}
    for _, p in ipairs(list) do
        Mock.seated[#Mock.seated + 1] = strict("Player", {
            color = p.color, steam_name = p.steam_name, steam_id = p.steam_id or ("7656" .. p.color),
            host = p.host or false, admin = p.host or p.admin or false, promoted = p.admin or false, seated = p.color ~= "Grey",
        })
    end
end
Player = setmetatable({}, { __index = function(_, k)
    if k == "getPlayers" or k == "getSpectators" then
        return function() return Mock.seated end
    end
    for _, p in ipairs(Mock.seated) do if p.color == k then return p end end
    return strict("Player", { color = k, seated = false, host = false, admin = false, steam_name = nil })
end })
function getAllObjects() return {} end
function getObjects() return {} end
function getObjectFromGUID(guid) return Mock.objects[guid] end
Mock.objects, Mock.globalVars = {}, {}
Global = strict("Global", {
    getVar = function(name) return Mock.globalVars[name] end,
    setVar = function(name, value) Mock.globalVars[name] = value return true end,
    setVectorLines = function(l) Mock.vectorLines = l or {} return true end,
    getVectorLines = function() return Mock.vectorLines end,
})
--- Make `self` look like a scripted object (object mode).
function Mock.makeObject(guid)
    self = strict("Object", {
        getGUID = function() return self == nil and guid or Mock.guid or guid end,
        getName = function() return "Crusade Tracker" end,
        setName = function() return true end,
        spawning = Mock.spawning or false,
        positionToLocal = function(p) return { x = p.x or p[1], y = p.y or p[2], z = p.z or p[3] } end,
        getPosition = function() return { x = 0, y = 1, z = 0 } end,
        setVectorLines = function(l) Mock.vectorLines = l or {} return true end,
        addContextMenuItem = function(label, fn)
            assert(type(label) == "string" and type(fn) == "function")
            Mock.contextMenu = fn
            return true
        end,
        createButton = function() return true end, clearButtons = function() return true end,
        type = "Tile",
    })
    Mock.objects[guid] = self
end
--- Forget everything between tests.
function Mock.reset()
    queue, live, uiState.loading = {}, {}, false
    Mock.objects, Mock.globalVars = {}, {}
    Mock.guid, Mock.notebookFull = nil, nil
    Mock.messages, Mock.logs, Mock.vectorLines, Mock.contextMenu = {}, {}, {}, nil
end
return Mock
