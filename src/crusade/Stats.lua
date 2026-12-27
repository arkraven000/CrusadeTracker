--[[
CRUSADE CAMPAIGN TRACKER - Statistics
Read-only summaries, always computed from the campaign.
]]

local Store = require("src/core/Store")
local Utils = require("src/core/Utils")
local Campaign = require("src/crusade/Campaign")
local Progression = require("src/crusade/Progression")
local Map = require("src/crusade/Map")
local Ruleset = require("src/rules/Ruleset")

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
                      cards = #p.cards, agendas = 0, averageVP = 0, units = 0, xp = 0, kills = 0, crusadePoints = 0, honours = 0, scars = 0 }
        for _, u in ipairs(Campaign.roster(p.id)) do
            row.units = row.units + 1
            row.xp = row.xp + u.experiencePoints
            row.kills = row.kills + u.combatTallies.unitsDestroyed
            row.crusadePoints = row.crusadePoints + Progression.crusadePoints(u)
            row.honours = row.honours + #u.battleHonours
            row.scars = row.scars + #u.battleScars
        end
        local vp, n = 0, 0
        for _, b in ipairs(Store.campaign.battles) do
            for _, q in ipairs(b.participants) do
                if q.playerId == p.id then vp, n, row.agendas = vp + q.victoryPoints, n + 1, row.agendas + (q.agendaGained or 0) end
            end
        end
        if n > 0 then row.averageVP = math.floor(vp / n + 0.5) end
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

--- What each side has scored in the current phase: teams, and players without one
-- @return table Array of { id, name, order, points, wins (in this phase), members }
function Stats.sides()
    local c, rows, byPlayer = Store.campaign, {}, {}
    local function add(id, name, points, members)
        local row = { id = id, name = name, order = #rows + 1, points = points, wins = 0, members = members }
        rows[#rows + 1] = row
        for _, p in ipairs(members) do
            row.points = row.points + Stats.campaignPoints(p)
            byPlayer[p.id] = row
        end
    end
    local players = Campaign.players()
    for _, t in ipairs(Campaign.teams()) do
        local members = {}
        for _, p in ipairs(players) do if p.allianceId == t.id then members[#members + 1] = p end end
        add(t.id, t.name, t.campaignPoints, members)
    end
    for _, p in ipairs(players) do if not byPlayer[p.id] then add(p.id, p.name, 0, { p }) end end
    for _, b in ipairs(c.battles) do
        if b.phase == c.currentPhase then
            local counted = {} -- a battle won together is one win
            for _, p in ipairs(b.participants) do
                local row = byPlayer[p.playerId]
                if row and p.result == "win" and not counted[row] then row.wins, counted[row] = row.wins + 1, true end
            end
        end
    end
    return rows
end

--- What each side has been awarded for the phases closed so far
-- @return table Side id -> score
function Stats.scores()
    local scores = {}
    for _, s in ipairs(Stats.sides()) do scores[s.id] = 0 end
    for _, e in ipairs(Store.campaign.phaseResults) do
        for _, r in ipairs(e.rows) do if scores[r.id] then scores[r.id] = scores[r.id] + r.award end end
    end
    return scores
end

-- Who leads a campaign whose phases are scored one by one.
local function phaseLeaders()
    local c, scores, rows = Store.campaign, Stats.scores(), {}
    local rules, closed = c.ruleset, c.phaseResults[#c.phaseResults]
    local final = rules.lastPhaseDecides == 1 and closed and rules.phases > 0 and closed.phase >= rules.phases and closed or nil
    local purse = rules.tieResource == 1 and rules.resources[1]
    for _, s in ipairs(Stats.sides()) do
        local row = { name = s.name, order = s.order, keys = { 0, scores[s.id], 0 } }
        for _, r in ipairs(final and final.rows or {}) do
            -- Dominatus phases have no points: their Narrative Points are the result.
            if r.id == s.id then row.keys[1] = Ruleset.isDominatus(rules) and r.award or r.points or 0 end
        end
        for _, p in ipairs(purse and s.members or {}) do row.keys[3] = row.keys[3] + (p.resources[purse.name] or 0) end
        rows[#rows + 1] = row
    end
    local function compare(a, b)
        for i = 1, 3 do if a.keys[i] ~= b.keys[i] then return a.keys[i] - b.keys[i] end end
        return 0
    end
    table.sort(rows, function(a, b)
        local d = compare(a, b)
        if d ~= 0 then return d > 0 end
        return a.order < b.order
    end)
    local names = {}
    for _, r in ipairs(rows) do if compare(r, rows[1]) == 0 then names[#names + 1] = r.name end end
    return names
end

--- Who is ahead: teams when there are any, otherwise players
-- @return string e.g. "Team One wins", "Ana and Bo tie"
function Stats.leader()
    local rows, names = Stats.teamStandings(), {}
    if Ruleset.scoresPhases(Store.campaign.ruleset) then
        names, rows = phaseLeaders(), {}
    elseif #rows == 0 then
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
-- @param metric string "xp" | "kills" | "crusadePoints" | "battles" | "destroyed"
-- @param playerId string|nil Only this player's units
-- @return table Array of { unit, value }
function Stats.topUnits(metric, playerId)
    local value = ({
        xp = function(u) return u.experiencePoints end,
        kills = function(u) return u.combatTallies.unitsDestroyed end,
        crusadePoints = Progression.crusadePoints,
        battles = function(u) return u.combatTallies.battlesParticipated end,
        destroyed = function(u) return u.combatTallies.timesDestroyed end,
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
-- @return table Array of { battle, result, xp, kills, destroyed, outcome, upgrade }
function Stats.unitHistory(unitId)
    local rows = {}
    for i = #Store.campaign.battles, 1, -1 do
        local b = Store.campaign.battles[i]
        for _, p in ipairs(b.participants) do
            if Utils.indexOf(p.units, unitId) then
                rows[#rows + 1] = { battle = b, result = p.result, team = p.team, xp = b.xp[unitId] or 0, kills = b.kills[unitId] or 0,
                    destroyed = b.destroyed[unitId] or false, upgrade = b.upgrades[unitId], outcome = b.outOfAction[unitId] and b.outOfAction[unitId].outcome }
            end
        end
    end
    return rows
end

--- A player's campaign battle by battle, oldest first
-- @return table Array of { battle, result, victoryPoints, xp, totalXP, totalVP }
function Stats.timeline(playerId)
    local rows, total, points = {}, 0, 0
    for _, b in ipairs(Store.campaign.battles) do
        for _, p in ipairs(b.participants) do
            if p.playerId == playerId then
                local xp = 0
                for _, id in ipairs(p.units) do xp = xp + (b.xp[id] or 0) end
                total, points = total + xp, points + p.victoryPoints
                rows[#rows + 1] = { battle = b, result = p.result, victoryPoints = p.victoryPoints, xp = xp, totalXP = total, totalVP = points }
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
