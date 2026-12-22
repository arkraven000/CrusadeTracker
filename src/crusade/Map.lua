--[[
CRUSADE CAMPAIGN TRACKER - Campaign map
Offset hex grid ("column,row", even rows shifted right by half a hex), who holds
each hex, where each army token stands, and the matchups that follow from it.
]]

local Store = require("src/core/Store")
local Utils = require("src/core/Utils")
local Library = require("src/rules/Library")
local DataModel = require("src/core/DataModel")

local Map = {}

--- Is the map in use?
function Map.enabled() return Store.campaign.ruleset.map.enabled end

--- Build a hex key
function Map.key(column, row) return column .. "," .. row end

--- Split a hex key
-- @return number, number Column, row (1-based)
function Map.parse(key)
    local c, r = tostring(key):match("^(%d+),(%d+)$")
    return tonumber(c), tonumber(r)
end

--- Stored hex, created on first use
function Map.hex(key)
    local hexes = Store.campaign.hexes
    if not hexes[key] then hexes[key] = DataModel.createHex() end
    return hexes[key]
end

--- Read a hex without creating it
function Map.peek(key) return Store.campaign.hexes[key] or DataModel.createHex() end

--- Is a key on the current map and in play?
function Map.playable(key)
    local c, r = Map.parse(key)
    local m = Store.campaign.ruleset.map
    return c ~= nil and c >= 1 and r >= 1 and c <= m.width and r <= m.height and Map.peek(key).active
end

--- Neighbouring keys on the map
function Map.neighbours(key)
    local c, r = Map.parse(key)
    local shift = (r % 2 == 0) and 1 or 0 -- even rows are drawn half a hex to the right
    local list = {}
    for _, d in ipairs({ { -1, 0 }, { 1, 0 }, { shift - 1, -1 }, { shift, -1 }, { shift - 1, 1 }, { shift, 1 } }) do
        local k = Map.key(c + d[1], r + d[2])
        if Map.playable(k) then list[#list + 1] = k end
    end
    return list
end

--- Display name of a hex
function Map.label(key)
    local name = Map.peek(key).name
    return name ~= "" and name or ("Hex " .. key)
end

--- Set or clear a hex's controller
function Map.setController(key, playerId)
    Map.hex(key).controlledBy = playerId
    Store.touch()
end

--- Number of hexes a player holds
function Map.held(playerId)
    local n = 0
    for key, hex in pairs(Store.campaign.hexes) do
        if hex.controlledBy == playerId and Map.playable(key) then n = n + 1 end
    end
    return n
end

--- Move a player's army token
-- @param playerId string Player id
-- @param key string Destination
-- @return boolean, string
function Map.move(playerId, key)
    local c = Store.campaign
    local p = c.players[playerId]
    if not Map.playable(key) then return false, "That hex is out of play." end
    if p.mapHex and Map.playable(p.mapHex) and c.ruleset.adjacentMoves == 1 and p.mapHex ~= key
        and not Utils.indexOf(Map.neighbours(p.mapHex), key) then
        return false, "Armies move one hex at a time. " .. p.name .. " is at " .. Map.label(p.mapHex) .. "."
    end
    p.mapHex = key
    Store.touch()
    return true
end

--- Players whose army stands on a hex, in stable order
function Map.armiesAt(key)
    local list = {}
    for _, p in pairs(Store.campaign.players) do
        if p.mapHex == key then list[#list + 1] = p end
    end
    table.sort(list, function(a, b) return a.id < b.id end)
    return list
end

--- Matchups implied by the map: opponents in the same hex first, then adjacent
--- ones. Each army is paired at most once.
-- @return table Array of { a = player, b = player, hex = key, contact = "same"|"adjacent" }
function Map.matchups()
    local players, used, list = {}, {}, {}
    for _, p in pairs(Store.campaign.players) do
        if p.mapHex and Map.playable(p.mapHex) then players[#players + 1] = p end
    end
    table.sort(players, function(a, b) return a.id < b.id end)
    local function pass(contact, touching)
        for i, a in ipairs(players) do
            for j = i + 1, #players do
                local b = players[j]
                local allied = a.allianceId ~= nil and a.allianceId == b.allianceId
                if not used[a.id] and not used[b.id] and not allied and touching(a, b) then
                    used[a.id], used[b.id] = true, true
                    list[#list + 1] = { a = a, b = b, hex = b.mapHex, contact = contact }
                end
            end
        end
    end
    pass("same", function(a, b) return a.mapHex == b.mapHex end)
    pass("adjacent", function(a, b) return Utils.indexOf(Map.neighbours(a.mapHex), b.mapHex) ~= nil end)
    return list
end

local function rgb(hex)
    return { tonumber(hex:sub(2, 3), 16) / 255, tonumber(hex:sub(4, 5), 16) / 255, tonumber(hex:sub(6, 7), 16) / 255 }
end

--- Vector lines that draw the map flat on the table. Needs no images or objects,
--- and is redrawn from data, so nothing piles up in the save.
-- @param centre table { x, y, z }
-- @return table Lines for setVectorLines
function Map.vectorLines(centre)
    local m, lines, R = Store.campaign.ruleset.map, {}, 1.6
    local w, h = R * math.sqrt(3), R * 1.5
    local function outline(cx, cz, radius, color, thickness)
        local points = {}
        for i = 0, 6 do
            local a = math.pi / 180 * (60 * i + 30)
            points[#points + 1] = { cx + radius * math.cos(a), centre.y, cz + radius * math.sin(a) }
        end
        lines[#lines + 1] = { points = points, color = color, thickness = thickness }
    end
    for r = 1, m.height do
        for c = 1, m.width do
            local key = Map.key(c, r)
            if Map.playable(key) then
                local x = centre.x + (c - (m.width + 1) / 2 + (r % 2 == 0 and 0.5 or 0)) * w
                local z = centre.z - (r - (m.height + 1) / 2) * h
                local owner = Store.campaign.players[Map.peek(key).controlledBy or ""]
                outline(x, z, R * 0.95, owner and rgb(Library.colorHex(owner.color)) or { 0.6, 0.6, 0.6 }, owner and 0.16 or 0.05)
                for i, p in ipairs(Map.armiesAt(key)) do
                    outline(x + (i - 1) * 0.5 - 0.25 * (#Map.armiesAt(key) - 1), z, R * 0.3, rgb(Library.colorHex(p.color)), 0.2)
                end
            end
        end
    end
    return lines
end

return Map
