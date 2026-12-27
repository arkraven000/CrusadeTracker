--[[
CRUSADE CAMPAIGN TRACKER - Campaign map
Offset hex grid ("column,row", even rows shifted right by half a hex), who holds
each hex, where each army token stands, and the matchups that follow from it.
]]

local Store = require("src/core/Store")
local Utils = require("src/core/Utils")
local Library = require("src/rules/Library")
local DataModel = require("src/core/DataModel")
local Campaign = require("src/crusade/Campaign")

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

--- Name a hex
function Map.rename(key, name)
    local before = Map.label(key)
    Map.hex(key).name = Utils.trim(name)
    if Map.label(key) ~= before then Campaign.log("campaign", before .. " is now " .. Map.label(key) .. ".") end
end

--- Take a hex out of play or put it back
function Map.setActive(key, active)
    local hex = Map.hex(key)
    hex.active = active
    if not active then hex.controlledBy = nil end
    Campaign.log("campaign", Map.label(key) .. (active and " is back in play." or " is out of play."))
end

--- Number of hexes a player holds
function Map.held(playerId)
    local n = 0
    for key, hex in pairs(Store.campaign.hexes) do
        if hex.controlledBy == playerId and Map.playable(key) then n = n + 1 end
    end
    return n
end

--- Has this army used its move this round?
function Map.hasMoved(player) return player.movedRound == Store.campaign.currentPhase end

--- Move a player's army token. The first placement is free; after that an army
--- moves once a round, to a neighbouring hex (unless the ruleset allows any move).
-- @param playerId string Player id
-- @param key string Destination
-- @param force boolean Ignore the limits (an organiser allows it, or corrects a mistake)
-- @return boolean, string
function Map.move(playerId, key, force)
    local c = Store.campaign
    local p = c.players[playerId]
    if not Map.playable(key) then return false, "That hex is out of play." end
    if p.mapHex == key then return true end
    local placed = p.mapHex ~= nil and Map.playable(p.mapHex)
    if placed and c.ruleset.adjacentMoves == 1 and not force then
        if Map.hasMoved(p) then return false, p.name .. "'s army has already moved this round." end
        if not Utils.indexOf(Map.neighbours(p.mapHex), key) then
            return false, "Armies move one hex at a time. " .. p.name .. " is at " .. Map.label(p.mapHex) .. "."
        end
    end
    if placed then p.movedRound = c.currentPhase end
    Campaign.log("campaign", p.name .. "'s army " .. (placed and "moves from " .. Map.label(p.mapHex) .. " to " or "musters at ") .. Map.label(key) .. ".")
    p.mapHex = key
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

--- Have two players already fought each other this round?
function Map.played(idA, idB)
    local c = Store.campaign
    for _, b in ipairs(c.battles) do
        if b.phase == c.currentPhase then
            local found = 0
            for _, p in ipairs(b.participants) do if p.playerId == idA or p.playerId == idB then found = found + 1 end end
            if found == 2 then return true end
        end
    end
    return false
end

-- The largest set of pairs in which each player appears at most once.
local function bestPairs(players, touching)
    if #players < 2 then return {} end -- table.remove on an empty list is an error in TTS
    local first = table.remove(players, 1)
    local most = math.floor((#players + 1) / 2)
    local best = bestPairs({ unpack(players) }, touching) -- first sits out
    for i, other in ipairs(players) do
        if #best == most then break end
        if touching(first, other) then
            local rest = { unpack(players) }
            table.remove(rest, i)
            local pairsFound = bestPairs(rest, touching)
            if #pairsFound + 1 > #best then
                table.insert(pairsFound, 1, { first, other })
                best = pairsFound
            end
        end
    end
    return best
end

--- Matchups implied by the map: opponents in the same hex first, then as many
--- neighbouring pairs as possible. Each army is paired at most once.
-- @return table Array of { a = player, b = player, hex = key, contact = "same"|"adjacent", played = boolean }
function Map.matchups()
    local players, list = {}, {}
    for _, p in ipairs(Campaign.players()) do
        if p.mapHex and Map.playable(p.mapHex) then players[#players + 1] = p end
    end
    local function pass(contact, touching)
        local found = bestPairs({ unpack(players) }, function(a, b) return not Campaign.sameTeam(a.id, b.id) and touching(a, b) end)
        for _, pair in ipairs(found) do
            local a, b = pair[1], pair[2]
            Utils.removeValue(players, a)
            Utils.removeValue(players, b)
            list[#list + 1] = { a = a, b = b, hex = b.mapHex, contact = contact, played = Map.played(a.id, b.id) }
        end
    end
    pass("same", function(a, b) return a.mapHex == b.mapHex end)
    pass("adjacent", function(a, b) return Utils.indexOf(Map.neighbours(a.mapHex), b.mapHex) ~= nil end)
    return list
end

local function rgb(hex)
    return { tonumber(hex:sub(2, 3), 16) / 255, tonumber(hex:sub(4, 5), 16) / 255, tonumber(hex:sub(6, 7), 16) / 255 }
end

--- Switch the map on or off, or resize it
-- @param rules table Ruleset (live, or one being set up)
-- @param enabled boolean
-- @param width number Columns, 3-10
-- @param height number Rows, 3-9
function Map.configure(rules, enabled, width, height)
    rules.map = { enabled = enabled, width = Utils.clamp(width, 3, 10), height = Utils.clamp(height, 3, 9) }
    Store.touch()
end

--- What the drawing shows, to tell when it has to be redrawn
-- @return table
function Map.drawing()
    local c = Store.campaign
    local seen = { size = { c.ruleset.map.width, c.ruleset.map.height }, hexes = {}, armies = {} }
    for key, hex in pairs(c.hexes) do seen.hexes[key] = { hex.active, hex.controlledBy or "" } end
    for id, p in pairs(c.players) do seen.armies[id] = { p.mapHex or "", p.color } end
    return seen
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
