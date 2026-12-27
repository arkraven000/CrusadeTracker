--[[
CRUSADE CAMPAIGN TRACKER - Phases with a result of their own
Closing a phase records how it ended, gives out what that is worth, and starts
the next one from zero. Only the last closed phase can be opened again, and only
before a battle has been fought in the next.
]]

local Utils = require("src/core/Utils")
local Store = require("src/core/Store")
local Ruleset = require("src/rules/Ruleset")
local Deck = require("src/rules/DominatusDeck")
local Library = require("src/rules/Library")
local Campaign = require("src/crusade/Campaign")
local Dominatus = require("src/crusade/Dominatus")
local Stats = require("src/crusade/Stats")
local Map = require("src/crusade/Map")

local Phases = {}

--- Does each phase of the live campaign have a result of its own?
function Phases.scored() return Ruleset.scoresPhases(Store.campaign.ruleset) end

--- What players usually still have to do before the round or phase ends
-- @return table Array of texts, e.g. "2 matchups not played"
function Phases.unfinished()
    local open = {}
    local function add(n, one, many) if n > 0 then open[#open + 1] = n .. " " .. (n == 1 and one or many) end end
    if Map.enabled() then
        local games, still, absent = 0, 0, 0
        for _, m in ipairs(Map.matchups()) do if not m.played then games = games + 1 end end
        for _, p in pairs(Store.campaign.players) do
            if not p.mapHex or not Map.playable(p.mapHex) then absent = absent + 1 elseif not Map.hasMoved(p) then still = still + 1 end
        end
        add(absent, "army not on the map", "armies not on the map")
        add(games, "matchup not played", "matchups not played")
        add(still, "army not moved", "armies not moved")
    end
    add(#Campaign.unitsAwaitingHonours(), "honour to pick", "honours to pick")
    if Dominatus.active() then
        local fought, planned = Dominatus.schedule()
        for _, p in ipairs(Campaign.players()) do
            if fought[p.id] < planned then open[#open + 1] = p.name .. " has " .. (planned - fought[p.id]) .. " more to play" end
        end
    end
    return open
end

--- Is this the last phase?
function Phases.isLast() return Dominatus.isLast() end

local function award(rules, phase)
    return rules.phaseAwards[phase] or rules.phaseAwards[#rules.phaseAwards] or { win = 1, second = 0 }
end

--- How the current phase would end if it closed now
-- @param controller string|nil Dominatus: alliance given the location by the organiser
-- @return table { rows = { { id, name, points, wins, award, ... } }, controller, tied = names still level }
function Phases.preview(controller)
    if Dominatus.active() then return Dominatus.tally(controller) end
    local c = Store.campaign
    local rules, rows = c.ruleset, Stats.sides()
    local byWins = rules.phaseTieWins == 1
    table.sort(rows, function(a, b)
        if a.points ~= b.points then return a.points > b.points end
        if byWins and a.wins ~= b.wins then return a.wins > b.wins end
        return a.order < b.order
    end)
    local function level(a, b) return a and b and a.points == b.points and (not byWins or a.wins == b.wins) end
    local worth = award(rules, c.currentPhase)
    for i, r in ipairs(rows) do
        r.award = 0
        if r.points > 0 and not level(r, rows[i - 1]) and not level(r, rows[i + 1]) then r.award = i == 1 and worth.win or i == 2 and worth.second or 0 end
    end
    local tied = rows[1] and rows[1].points > 0 and level(rows[1], rows[2])
    return { rows = rows, tied = tied or false }
end

--- Close the current phase
-- @param phase number The phase the player was looking at: refused when it is no longer the current one
-- @param o table { controller = alliance id (Dominatus), awards = { [side id] = number } corrections, finish = end an open-ended campaign }
-- @return boolean, string
function Phases.close(phase, o)
    local c = Store.campaign
    if c.finished or c.currentPhase ~= phase then return false, "Someone has already closed this phase." end
    local choosing = Dominatus.waiting()[1]
    if choosing and not Phases.isLast() then return false, choosing.name .. " still has a Relic to choose from the phase before." end
    local result = Phases.preview(o.controller)
    if #result.rows == 0 then return false, "There is nobody to score. Add players or teams first." end
    local entry = { phase = phase, date = os.time(), rows = {}, controller = result.controller, location = Dominatus.active() and c.location or nil,
                    before = { players = {}, teams = {} } }
    for i, r in ipairs(result.rows) do
        entry.rows[i] = { id = r.id, name = r.name, points = r.points, wins = r.wins, honours = r.honours, agendas = r.agendas,
                          ascendant = r.ascendant, award = o.awards and o.awards[r.id] or r.award }
    end
    local taken = Dominatus.active() and result.controller and Dominatus.location() or nil
    for id, p in pairs(c.players) do
        entry.before.players[id] = { points = p.campaignPoints, agendas = p.agendaCards }
        if Dominatus.active() then
            if p.agendaCards > 0 and not Phases.isLast() then
                local count = Dominatus.drawCount(id, Deck.RELIC, p.agendaCards, p.allianceId == result.controller and taken or nil)
                local options = Dominatus.draw(Dominatus.available(id, Deck.RELIC), count)
                if #options > 0 then p.relicDraw = { phase = phase, options = options } end
            end
            p.agendaCards = 0
        end
        p.campaignPoints = 0
    end
    for id, t in pairs(c.alliances) do entry.before.teams[id], t.campaignPoints = t.campaignPoints, 0 end
    table.insert(c.phaseResults, entry)

    local parts = {}
    for _, r in ipairs(entry.rows) do parts[#parts + 1] = r.name .. " " .. r.award end
    Campaign.log("campaign", "Phase " .. phase .. " closed. " .. (Dominatus.active() and "Narrative Points: " or "Score: ") .. table.concat(parts, ", ") .. ".")
    if taken then Campaign.log("campaign", c.alliances[result.controller].name .. " takes " .. taken.name .. ".") end
    if Phases.isLast() or o.finish then
        Campaign.finish(Stats.leader())
        return true, "The campaign is finished: " .. Stats.leader() .. "."
    end
    c.location = nil
    Campaign.setPhase(phase + 1)
    return true, "Phase " .. phase .. " is closed. Phase " .. (phase + 1) .. " begins."
end

--- The latest closed phase, when it can still be opened again
-- @return table|nil, string Entry of campaign.phaseResults, or nil and the reason
function Phases.reopenable()
    local c = Store.campaign
    local entry = c.phaseResults[#c.phaseResults]
    if not entry then return nil, "No phase has been closed yet." end
    for _, b in ipairs(c.battles) do
        if (b.phase or 1) > entry.phase then return nil, "A battle has been fought since phase " .. entry.phase .. " closed. Undo it first." end
    end
    return entry
end

--- Open the latest closed phase again, with the points and cards it had
-- @param phase number The phase the player was looking at
-- @return boolean, string
function Phases.reopen(phase)
    local c = Store.campaign
    local entry, reason = Phases.reopenable()
    if not entry then return false, reason end
    if entry.phase ~= phase then return false, "Someone has already changed the phase." end
    -- Points corrected since then stay on top of what the phase had.
    for id, had in pairs(entry.before.players) do
        local p = c.players[id]
        if p then
            p.campaignPoints = p.campaignPoints + had.points
            p.agendaCards = math.min(c.ruleset.agendaMax, p.agendaCards + had.agendas)
            if p.relicDraw and p.relicDraw.phase == phase then p.relicDraw = nil end
            for i = #p.cards, 1, -1 do if p.cards[i].fromPhase == phase then table.remove(p.cards, i) end end
        end
    end
    for id, points in pairs(entry.before.teams) do if c.alliances[id] then c.alliances[id].campaignPoints = c.alliances[id].campaignPoints + points end end
    table.remove(c.phaseResults)
    c.finished, c.currentPhase = nil, phase
    c.location = entry.location
    Campaign.log("campaign", "Phase " .. phase .. " was reopened.")
    return true, "Phase " .. phase .. " is open again."
end

return Phases
