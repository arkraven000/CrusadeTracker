--[[
CRUSADE CAMPAIGN TRACKER - Entry point
The same bundle runs as a table's Global script or as the script of one object
dropped onto any table. In object mode the UI handlers are addressed as
"guid/function" and the campaign is saved inside the object.
]]

local Store = require("src/core/Store")
local Map = require("src/crusade/Map")
local App = require("src/ui/App")
require("src/ui/screens/Setup")
require("src/ui/screens/Overview")
require("src/ui/screens/Forces")
require("src/ui/screens/BattleScreens")
require("src/ui/screens/World")
require("src/ui/screens/Settings")

-- `self` is the scripted object, or absent / the Global object in a Global script.
local function hostObject()
    if self == nil or self == Global then return nil end
    local ok, guid = pcall(function() return self.getGUID() end)
    if ok and type(guid) == "string" and guid ~= "" and guid ~= "-1" then return self, guid end
    return nil
end

local drawnMap = ""

-- Draw, move or clear the map on the table to match the campaign.
local function drawMap()
    local host = hostObject()
    local lines = {}
    if Store.campaign and Store.campaign.settings.tableMap and Map.enabled() then
        -- Lines on an object are relative to it; keep them just above the surface.
        lines = Map.vectorLines(host and { x = 0, y = 0.2, z = -14 } or { x = 0, y = 1.1, z = 0 })
    end
    local signature = JSON.encode(lines)
    if signature == drawnMap then return end
    drawnMap = signature
    if host then host.setVectorLines(lines) else Global.setVectorLines(lines) end
end

-- Two trackers on one table would fight over the screen. The first one loaded
-- runs; a second keeps its own campaign safe and stays asleep.
local RUNNING = "crusadeTrackerRunning"
local asleep = false

local function claimTable(guid)
    local running = Global.getVar(RUNNING)
    if running and running ~= guid and (running == "Global" or getObjectFromGUID(running)) then return false end
    Global.setVar(RUNNING, guid)
    return true
end

function onLoad(savedData)
    local host, guid = hostObject()
    if host then App.prefix = guid .. "/" end
    math.randomseed(os.time())
    local ok, err = pcall(Store.load, savedData)
    if not ok then log("Crusade Tracker: load failed: " .. tostring(err)) end
    if not claimTable(guid or "Global") then
        asleep = true
        broadcastToAll("There is already a Crusade Tracker on this table. Delete one, then save and reload, to use the other.", { 1, 0.5, 0.45 })
        return
    end
    App.afterRender = function()
        local drawn, reason = pcall(drawMap)
        if not drawn then log("Crusade Tracker: map drawing failed: " .. tostring(reason)) end
    end
    if host then
        host.addContextMenuItem("Open Crusade Tracker", function(color) App.toggle(color) end)
    end
    App.requestRender()
    if Store.loadError then
        broadcastToAll("Crusade Tracker could not read its saved campaign. Open the tracker to load a backup.", { 1, 0.5, 0.45 })
    end
end

function onSave()
    return Store.serialize()
end

function onChat(message, player)
    if asleep then return end
    if tostring(message):lower():match("^%s*!crusade%s*$") then
        App.toggle(player.color)
        return false
    end
end

function onDestroy()
    if asleep then return end
    Global.setVar(RUNNING, nil)
    App.remove()
end

function crusadeTrackerClick(player, _, id) App.onClick(player, id) end
function crusadeTrackerInput(player, value, id) App.onInput(player, value, id) end
function crusadeTrackerLauncher(player) App.onLauncher(player) end
