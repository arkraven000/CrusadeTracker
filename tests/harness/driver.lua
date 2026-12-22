--[[ Drives the running mod the way a player does: by reading the UI TTS would
show a seat, then clicking buttons and typing into inputs. ]]
local Mock = require("tests/harness/tts_mock")
local Driver = {}

--- Forget every loaded module so the next boot starts from nothing.
function Driver.unload()
    for name in pairs(package.loaded) do
        if name:match("^src/") then package.loaded[name] = nil end
    end
    onLoad, onSave, onChat, onDestroy = nil, nil, nil, nil
end

--- Start the mod. o: { state = saved text, guid = run as an object, script = path, ui = host UI }
function Driver.boot(o)
    o = o or {}
    Driver.unload()
    Mock.reset()
    Mock.presetUI(o.ui or {})
    if o.guid then Mock.makeObject(o.guid) else self = nil end
    Driver.guid = o.guid
    if o.script then dofile(o.script) else require("src/core/Global") end
    onLoad(o.state or "")
    Mock.step()
end

--- Visit every node a seat can see.
function Driver.walk(color, fn)
    local function go(nodes)
        for _, n in ipairs(nodes) do
            local a = n.attributes or {}
            if not a.visibility or a.visibility == color then
                fn(n, a)
                go(n.children or {})
            end
        end
    end
    go(Mock.liveUI())
end

--- All buttons a seat can press, as { id, text, handler }
function Driver.buttons(color)
    local list = {}
    Driver.walk(color, function(n, a)
        if n.tag == "Button" and a.interactable ~= "false" then list[#list + 1] = { id = a.id, text = a.text, handler = a.onClick } end
    end)
    return list
end

--- All text on a seat's screen, joined
function Driver.screen(color)
    local out = {}
    Driver.walk(color, function(_, a) if a.text then out[#out + 1] = a.text end end)
    return table.concat(out, "\n")
end

local function call(handler, ...)
    local guid, name = handler:match("^(.-)/(.+)$")
    assert(guid == Driver.guid, "handler " .. handler .. " is not addressed to this script")
    local fn = assert(_G[name or handler], "no handler " .. handler)
    fn(...)
end

--- Press a button by id
function Driver.press(color, b)
    call(b.handler, Player[color], "-1", b.id)
    Mock.step()
end

--- Press the nth button with this exact label (ignoring a leading tick)
function Driver.click(color, text, nth)
    local count = 0
    for _, b in ipairs(Driver.buttons(color)) do
        if b.text == text or b.text == "√ " .. text then
            count = count + 1
            if count == (nth or 1) then return Driver.press(color, b) end
        end
    end
    error("no button \"" .. text .. "\" #" .. (nth or 1) .. " on screen:\n" .. Driver.screen(color), 2)
end

function Driver.has(color, text)
    return Driver.screen(color):find(text, 1, true) ~= nil
end

--- Type into the input whose id contains `part`
function Driver.type(color, part, text)
    local done
    Driver.walk(color, function(n, a)
        if n.tag == "InputField" and not done and a.id:find(part, 1, true) then
            call(a.onValueChanged, Player[color], text, a.id)
            done = true
        end
    end)
    if not done then error("no input matching " .. part .. " on screen:\n" .. Driver.screen(color), 2) end
    Mock.step()
end

--- Open the window if needed and go to a screen from the menu
function Driver.menu(color, label)
    local open = false
    Driver.walk(color, function(_, a) if a.id == "ctWindow_" .. color then open = true end end)
    if not open then
        Driver.walk(color, function(_, a) if a.id == "ctLauncher" then Driver.launcher = a.onClick end end)
        call(Driver.launcher, Player[color], "-1", "ctLauncher")
        Mock.step()
    end
    if label then Driver.click(color, label) end
end

return Driver
