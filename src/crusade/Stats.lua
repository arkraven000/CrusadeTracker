--[[
CRUSADE CAMPAIGN TRACKER - Statistics
Read-only summaries, always computed from the campaign.
]]

local Store = require("src/core/Store")
local Utils = require("src/core/Utils")
local Campaign = require("src/crusade/Campaign")
local Progression = require("src/crusade/Progression")
local Map = require("src/crusade/Map")

local Stats = {}

--- Campaign points including territory
function Stats.campaignPoints(player)
    local rules = Store.campaign.ruleset
    local hexes = rules.map.enabled and Map.held(player.id) or 0
    return player.campaignPoints + hexes * rules.pointsPerHex
end

--- Per-player totals, best first
-- @return table Array of rows
function Stats.standings()
    local rows = {}
    for _, p in ipairs(Campaign.players()) do
        local row = { player = p, points = Stats.campaignPoints(p), wins = p.victories, draws = p.draws, losses = p.losses,
                      battles = p.battleTally, hexes = Map.enabled() and Map.held(p.id) or 0,
                      units = 0, xp = 0, kills = 0, crusadePoints = 0, honours = 0, scars = 0 }
        for _, u in ipairs(Campaign.roster(p.id)) do
            row.units = row.units + 1
            row.xp = row.xp + u.experiencePoints
            row.kills = row.kills + u.combatTallies.unitsDestroyed
            row.crusadePoints = row.crusadePoints + Progression.crusadePoints(u)
            row.honours = row.honours + #u.battleHonours
            row.scars = row.scars + #u.battleScars
        end
        for _, u in ipairs(Campaign.fallen(p.id)) do row.kills = row.kills + u.combatTallies.unitsDestroyed end
        rows[#rows + 1] = row
    end
    table.sort(rows, function(a, b)
        if a.points ~= b.points then return a.points > b.points end
        if a.wins ~= b.wins then return a.wins > b.wins end
        if a.losses ~= b.losses then return a.losses < b.losses end
        return a.player.id < b.player.id
    end)
    return rows
end

--- Team totals, best first
-- @return table Array of { team, points, wins, members }
function Stats.teamStandings()
    local rows, byId = {}, {}
    for _, t in ipairs(Campaign.teams()) do
        local row = { team = t, points = t.campaignPoints, wins = 0, members = {} }
        rows[#rows + 1], byId[t.id] = row, row
    end
    for _, p in ipairs(Campaign.players()) do
        local row = byId[p.allianceId or ""]
        if row then
            row.points = row.points + Stats.campaignPoints(p)
            row.wins = row.wins + p.victories
            row.members[#row.members + 1] = p
        end
    end
    table.sort(rows, function(a, b)
        if a.points ~= b.points then return a.points > b.points end
        if a.wins ~= b.wins then return a.wins > b.wins end
        return (a.team.order or 0) < (b.team.order or 0)
    end)
    return rows
end

--- Who is ahead: teams when there are any, otherwise players
-- @return string e.g. "Team One wins", "Ana and Bo tie"
function Stats.leader()
    local rows, names = Stats.teamStandings(), {}
    if #rows == 0 then
        rows = Stats.standings()
    else
        -- Players without a team compete on their own.
        for _, r in ipairs(Stats.standings()) do if not r.player.allianceId then rows[#rows + 1] = r end end
        table.sort(rows, function(a, b)
            if a.points ~= b.points then return a.points > b.points end
            if a.wins ~= b.wins then return a.wins > b.wins end
            return (a.team or a.player).id < (b.team or b.player).id
        end)
    end
    for _, r in ipairs(rows) do
        if r.points == rows[1].points and r.wins == rows[1].wins then names[#names + 1] = (r.team or r.player).name end
    end
    if #names == 0 then return "No players" end
    return table.concat(names, " and ") .. (#names > 1 and " tie" or " wins")
end

--- Best units by a metric
-- @param metric string "xp" | "kills" | "crusadePoints" | "battles"
-- @param playerId string|nil Only this player's units
-- @return table Array of { unit, value }
function Stats.topUnits(metric, playerId)
    local value = ({
        xp = function(u) return u.experiencePoints end,
        kills = function(u) return u.combatTallies.unitsDestroyed end,
        crusadePoints = Progression.crusadePoints,
        battles = function(u) return u.combatTallies.battlesParticipated end,
    })[metric]
    local rows = {}
    for _, u in pairs(Store.campaign.units) do
        if not playerId or u.ownerId == playerId then rows[#rows + 1] = { unit = u, value = value(u) } end
    end
    table.sort(rows, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return a.unit.name == b.unit.name and a.unit.id < b.unit.id or a.unit.name < b.unit.name
    end)
    return rows
end

--- Campaign-wide totals
-- @return table
function Stats.overview()
    local c = Store.campaign
    local o = { battles = #c.battles, units = 0, fallen = 0, xp = 0, kills = 0, honours = 0, scars = 0, averageVP = 0 }
    for _, u in pairs(c.units) do
        if u.isFallen then o.fallen = o.fallen + 1 else o.units = o.units + 1 end
        o.xp = o.xp + u.experiencePoints
        o.kills = o.kills + u.combatTallies.unitsDestroyed
        o.honours = o.honours + #u.battleHonours
        o.scars = o.scars + #u.battleScars
    end
    local vp, n = 0, 0
    for _, b in ipairs(c.battles) do
        for _, p in ipairs(b.participants) do vp, n = vp + (p.victoryPoints or 0), n + 1 end
    end
    if n > 0 then o.averageVP = math.floor(vp / n + 0.5) end
    return o
end

--- What a unit did in each battle, newest first
-- @return table Array of { battle, result, xp, kills, destroyed, outcome }
function Stats.unitHistory(unitId)
    local rows = {}
    for i = #Store.campaign.battles, 1, -1 do
        local b = Store.campaign.battles[i]
        for _, p in ipairs(b.participants) do
            if Utils.indexOf(p.units, unitId) then
                rows[#rows + 1] = { battle = b, result = p.result, team = p.team, xp = b.xp[unitId] or 0, kills = b.kills[unitId] or 0,
                    destroyed = b.destroyed[unitId] or false, outcome = b.outOfAction[unitId] and b.outOfAction[unitId].outcome }
            end
        end
    end
    return rows
end

--- A player's campaign battle by battle, oldest first
-- @return table Array of { battle, result, victoryPoints, xp, totalXP }
function Stats.timeline(playerId)
    local rows, total = {}, 0
    for _, b in ipairs(Store.campaign.battles) do
        for _, p in ipairs(b.participants) do
            if p.playerId == playerId then
                local xp = 0
                for _, id in ipairs(p.units) do xp = xp + (b.xp[id] or 0) end
                total = total + xp
                rows[#rows + 1] = { battle = b, result = p.result, victoryPoints = p.victoryPoints, xp = xp, totalXP = total }
            end
        end
    end
    return rows
end

--- Wins/losses/draws between two players, leaving out battles they fought as allies
-- @return number, number, number
function Stats.headToHead(idA, idB)
    local w, l, d = 0, 0, 0
    for _, b in ipairs(Store.campaign.battles) do
        local a, o = nil
        for _, p in ipairs(b.participants) do
            if p.playerId == idA then a = p elseif p.playerId == idB then o = p end
        end
        if a and o and not (a.team and a.team == o.team) then
            if a.result == "win" and o.result ~= "win" then w = w + 1
            elseif o.result == "win" and a.result ~= "win" then l = l + 1
            elseif a.result == "draw" and o.result == "draw" then d = d + 1 end
        end
    end
    return w, l, d
end

return Stats
