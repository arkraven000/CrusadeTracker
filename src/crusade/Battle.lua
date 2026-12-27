--[[
CRUSADE CAMPAIGN TRACKER - Battles
A battle is entered as a draft that changes nothing. commit() validates the
whole draft first and only then applies it, so a battle can never be half
applied or applied twice, and undoLast() can reverse it.
]]

local Utils = require("src/core/Utils")
local Store = require("src/core/Store")
local DataModel = require("src/core/DataModel")
local Campaign = require("src/crusade/Campaign")
local Progression = require("src/crusade/Progression")
local Map = require("src/crusade/Map")
local Library = require("src/rules/Library")
local Validator = require("src/crusade/Validator")
local Ruleset = require("src/rules/Ruleset")
local Dominatus = require("src/crusade/Dominatus")

local Battle = {}

local UNDO_DEPTH = 10 -- recent battles that can be undone, newest first

--- Start a draft
-- @param playerIds table|nil Players to include
-- @param hex string|nil Hex key the battle is fought over
-- @return table Draft
function Battle.newDraft(playerIds, hex)
    local draft = DataModel.createDraft()
    draft.hex = hex
    for _, id in ipairs(playerIds or {}) do Battle.toggleParticipant(draft, id) end
    return draft
end

--- Participant entry for a player
function Battle.participant(draft, playerId)
    for i, p in ipairs(draft.participants) do
        if p.playerId == playerId then return p, i end
    end
    return nil
end

--- Add or remove a player
function Battle.toggleParticipant(draft, playerId)
    local p, i = Battle.participant(draft, playerId)
    draft.twin = nil
    if p then
        for _, unitId in ipairs(p.units) do Battle.clearUnit(draft, unitId) end
        table.remove(draft.participants, i)
    else
        table.insert(draft.participants, { playerId = playerId, units = {}, victoryPoints = 0, agendas = "" })
    end
end

--- Forget everything recorded for a unit
function Battle.clearUnit(draft, unitId)
    draft.kills[unitId], draft.destroyed[unitId], draft.marked[unitId] = nil, nil, nil
    draft.bonusXP[unitId], draft.outOfAction[unitId], draft.upgrades[unitId] = nil, nil, nil
end

--- Add or remove a unit from a player's Crusade army
function Battle.toggleUnit(draft, playerId, unitId)
    local p = Battle.participant(draft, playerId)
    if Utils.removeValue(p.units, unitId) then
        Battle.clearUnit(draft, unitId)
    else
        table.insert(p.units, unitId)
    end
end

-- A closed phase has given out its points, so its battles cannot change any more.
local function isClosed(phase)
    if not Ruleset.scoresPhases(Store.campaign.ruleset) then return false end
    for _, e in ipairs(Store.campaign.phaseResults) do if e.phase == phase then return true end end
    return false
end

-- Drop agendas, drawn cards and upgrades that no longer fit what else was entered.
local function pruneCards(draft)
    if not Dominatus.active() then return end
    local results = Battle.results(draft)
    local phase = draft.phase or Store.campaign.currentPhase
    for _, p in ipairs(draft.participants) do
        if p.agenda and not Library.find(Dominatus.agendas(p.playerId, phase), p.agenda) then p.agenda = nil end
        if not p.agenda then p.agendaGained = nil end
        local due = Dominatus.spoils(draft, p, results[p.playerId])
        if p.drawFor ~= (due and due.key) then p.drawFor, p.drawn, p.card = due and due.key or nil, nil, nil end
        if p.card and not Library.find(due.cards, p.card) then p.card, p.drawn = nil, nil end
        local used = 0
        for _, id in ipairs(p.units) do
            local name = draft.upgrades[id]
            if name then
                used = used + 1
                if used > Dominatus.upgradeLimit() or not Library.find(Store.campaign.players[p.playerId].cards, name) then draft.upgrades[id] = nil end
            end
        end
    end
end

--- Drop players and units that have left the campaign since the draft was started
function Battle.prune(draft)
    local c = Store.campaign
    for i = #draft.participants, 1, -1 do
        local p = draft.participants[i]
        for j = #p.units, 1, -1 do
            local u = c.units[p.units[j]]
            if not u or u.isFallen or u.ownerId ~= p.playerId then
                Battle.clearUnit(draft, p.units[j])
                table.remove(p.units, j)
            end
        end
        if not c.players[p.playerId] then table.remove(draft.participants, i) end
    end
    if draft.hex and not (Map.enabled() and Map.playable(draft.hex)) then draft.hex = nil end
    -- Cards can change while a battle is being entered: drop marks and tests that no longer apply.
    local testing = {}
    for _, u in ipairs(Battle.unitsToTest(draft)) do testing[u.id] = true end
    for id in pairs(draft.outOfAction) do if not testing[id] then draft.outOfAction[id] = nil end end
    for _, p in ipairs(draft.participants) do
        local marks = 0
        for _, id in ipairs(p.units) do
            if draft.marked[id] then
                marks = marks + 1
                if marks > c.ruleset.markedPerPlayer or not Progression.canBeMarked(c.units[id], c.ruleset) then draft.marked[id] = nil end
            end
        end
    end
    if isClosed(draft.phase) then draft.phase = nil end
    if #draft.participants > 0 then pruneCards(draft) end
end

--- Dominatus: upgrade cards a participant brings
-- @return number, table How many are in use, and card name -> unit id
function Battle.upgradesUsed(draft, participant)
    local count, users = 0, {}
    for _, id in ipairs(participant.units) do
        if draft.upgrades[id] then count, users[draft.upgrades[id]] = count + 1, id end
    end
    return count, users
end

--- Dominatus: give a unit the next card nobody else in the army has (after the last one: none)
-- @return boolean, string
function Battle.cycleUpgrade(draft, participant, unitId)
    local player = Store.campaign.players[participant.playerId]
    local now, count, users = draft.upgrades[unitId], Battle.upgradesUsed(draft, participant)
    if not now and count >= Dominatus.upgradeLimit() then return false, "An army can use " .. Dominatus.upgradeLimit() .. " upgrade cards in this battle." end
    local at = 0
    for i, card in ipairs(player.cards) do if card.name == now then at = i end end
    for i = at + 1, #player.cards do
        if not users[player.cards[i].name] then
            draft.upgrades[unitId] = player.cards[i].name
            return true
        end
    end
    draft.upgrades[unitId] = nil
    if not now then return false, player.name .. " has no upgrade card left to give." end
    return true
end

--- Dominatus: draw the cards a player may choose from after this battle
function Battle.drawSpoils(draft, participant)
    pruneCards(draft)
    local due = Dominatus.spoils(draft, participant, Battle.result(draft, participant))
    if not due then return end
    participant.drawn = Dominatus.draw(due.cards, due.count)
    participant.card = #participant.drawn == 1 and participant.drawn[1] or nil
end

--- Has anything been entered that would hurt to lose?
function Battle.isStarted(draft)
    if not draft then return false end
    local units = 0
    for _, p in ipairs(draft.participants) do units = units + #p.units end
    return units > 0 or (draft.step or 1) > 1
end

--- Fill a participant's army with the units they brought last time
-- @return boolean False when there is no earlier battle
function Battle.repeatArmy(draft, playerId)
    local c, p = Store.campaign, Battle.participant(draft, playerId)
    for i = #c.battles, 1, -1 do
        for _, q in ipairs(c.battles[i].participants) do
            if q.playerId == playerId then
                while #p.units > 0 do Battle.toggleUnit(draft, playerId, p.units[1]) end
                for _, id in ipairs(q.units) do
                    local u = c.units[id]
                    if u and not u.isFallen and u.ownerId == playerId then Battle.toggleUnit(draft, playerId, id) end
                end
                return true
            end
        end
    end
    return false
end

--- Points fielded by a participant
function Battle.armyPoints(participant)
    local total = 0
    for _, id in ipairs(participant.units) do total = total + Store.campaign.units[id].pointsCost end
    return total
end

--- Results of the whole battle. Allies share a side: one result chosen by hand
--- counts for all of them, and their victory points are added up.
--- One winning side beats all others; without one, the sides level on the best score draw.
-- @return table, string|nil, number Player id -> "win" | "loss" | "draw", what is
-- wrong with the choices made by hand, and the number of sides
function Battle.results(draft)
    local sides, problem = {}, nil
    for _, p in ipairs(draft.participants) do
        local side = nil
        for _, s in ipairs(sides) do
            if Campaign.sameTeam(s.members[1].playerId, p.playerId) then side = s end
        end
        if not side then
            side = { members = {}, score = 0 }
            sides[#sides + 1] = side
        end
        table.insert(side.members, p)
        side.score = side.score + p.victoryPoints
        if p.result and side.chosen and side.chosen ~= p.result then problem = "Allies must have the same result." end
        side.chosen = side.chosen or p.result
    end

    if #sides == 1 and #draft.participants > 1 then
        -- Teammates playing each other: every player is a side.
        problem, sides = nil, {}
        for i, p in ipairs(draft.participants) do sides[i] = { members = { p }, score = p.victoryPoints, chosen = p.result } end
    end

    local count, open = { win = 0, draw = 0, loss = 0 }, {}
    for _, s in ipairs(sides) do
        s.result = s.chosen
        if s.chosen then count[s.chosen] = count[s.chosen] + 1 else open[#open + 1] = s end
    end
    if count.win > 0 then
        for _, s in ipairs(open) do s.result = "loss" end
        if count.win > 1 or count.draw > 0 then problem = problem or "Only one side can win, and then the others lose." end
    elseif count.draw > 0 then
        for _, s in ipairs(open) do s.result = "draw" end
        if count.draw + #open < 2 then problem = problem or "A draw needs two sides that draw." end
    else
        -- Sides marked as losers are out of the running, whatever they scored.
        local best, level = nil, 0
        for _, s in ipairs(open) do
            if best == nil or s.score > best then best, level = s.score, 1 elseif s.score == best then level = level + 1 end
        end
        for _, s in ipairs(open) do s.result = s.score < best and "loss" or level == 1 and "win" or "draw" end
        if #open == 0 then problem = problem or "Not every side can lose. Set a winner or a draw." end
    end
    local results = {}
    for _, s in ipairs(sides) do for _, p in ipairs(s.members) do results[p.playerId] = s.result end end
    return results, problem, #sides
end

--- Result for one participant (see Battle.results)
-- @return string "win" | "loss" | "draw"
function Battle.result(draft, participant) return Battle.results(draft)[participant.playerId] end

--- Toggle Marked for Greatness, keeping to the ruleset's limit per player
-- @return boolean, string
function Battle.toggleMarked(draft, participant, unitId)
    local rules, unit = Store.campaign.ruleset, Store.campaign.units[unitId]
    if draft.marked[unitId] then
        draft.marked[unitId] = nil
        return true
    end
    if rules.markedPerPlayer < 1 then return false, "This ruleset does not use Marked for Greatness." end
    if not Progression.canBeMarked(unit, rules) then return false, unit.name .. " cannot be Marked for Greatness." end
    local chosen = {}
    for _, id in ipairs(participant.units) do
        if draft.marked[id] then chosen[#chosen + 1] = id end
    end
    if #chosen >= rules.markedPerPlayer then draft.marked[chosen[1]] = nil end
    draft.marked[unitId] = true
    return true
end

--- Units that must take an Out of Action test (units that never gain XP pass)
-- @return table Array of units
function Battle.unitsToTest(draft)
    local list = {}
    if Dominatus.active() then return list end
    for _, p in ipairs(draft.participants) do
        for _, id in ipairs(p.units) do
            local u = Store.campaign.units[id]
            if draft.destroyed[id] and u.canGainXP then list[#list + 1] = u end
        end
    end
    return list
end

--- Record an Out of Action roll
-- @param draft table Draft
-- @param unitId string Unit id
-- @param roll number D6 result (before modifiers)
-- @return table Test { roll, modifier, passed, options }
function Battle.recordTest(draft, unitId, roll)
    local rules, unit = Store.campaign.ruleset, Store.campaign.units[unitId]
    local modifier = Progression.outOfActionModifier(unit, rules)
    local test = { roll = roll, modifier = modifier, passed = roll + modifier >= rules.outOfActionPass }
    if not test.passed and Battle.mustBeRemoved(unit) then test.choice = "lost" end
    draft.outOfAction[unitId] = test
    return test
end

--- Has the unit run out of both scars to take and honours to lose?
function Battle.mustBeRemoved(unit)
    return not Battle.canTakeScar(unit) and #unit.battleHonours == 0
end

--- Can a failed test be paid with a scar?
function Battle.canTakeScar(unit)
    local rules = Store.campaign.ruleset
    return #unit.battleScars < rules.maxScars and #Progression.availableScars(unit, rules) > 0
end

--- Choose the price of a failed test
-- @param choice string "scar" | "blow"
-- @param value string Scar name, or honour id
function Battle.resolveTest(draft, unitId, choice, value)
    local test = draft.outOfAction[unitId]
    test.choice, test.value = choice, value
end

-- The unit's card may have changed since its test was entered (a scar repaired,
-- an honour removed). Returns false when the choice no longer fits.
local function testStillFits(unit, test)
    local rules = Store.campaign.ruleset
    test.modifier = Progression.outOfActionModifier(unit, rules)
    test.passed = test.roll + test.modifier >= rules.outOfActionPass
    if test.passed then
        test.choice, test.value = nil, nil
        return true
    end
    local mustGo, fits = Battle.mustBeRemoved(unit), true
    if mustGo then
        fits = test.choice == "lost"
    elseif test.choice == "scar" then
        fits = Battle.canTakeScar(unit) and Library.find(Progression.availableScars(unit, rules), test.value) ~= nil
    elseif test.choice == "blow" then
        fits = false
        for _, h in ipairs(unit.battleHonours) do fits = fits or h.id == test.value end
    elseif test.choice == "lost" then
        fits = false
    end
    if not fits then test.choice, test.value = mustGo and "lost" or nil, nil end
    return fits
end

--- A battle between the same players already recorded this round
-- @return table|nil Battle record
function Battle.duplicateOf(draft)
    local c = Store.campaign
    for i = #c.battles, 1, -1 do
        local b = c.battles[i]
        if b.phase == (draft.phase or c.currentPhase) and #b.participants == #draft.participants then
            local same = true
            for _, p in ipairs(b.participants) do same = same and Battle.participant(draft, p.playerId) ~= nil end
            if same then return b end
        end
    end
    return nil
end

--- Check a draft up to a wizard step (1 setup, 2 armies, 3 results, 4 aftermath)
-- @return boolean, string
-- @return boolean, string, string|nil Success, reason, and the unit it is about
function Battle.validate(draft, step)
    local c = Store.campaign
    Battle.prune(draft)
    if #draft.participants < 2 then return false, "Choose at least two players." end
    if step >= 2 then
        for _, p in ipairs(draft.participants) do
            if not c.players[p.playerId] then return false, "A player in this battle no longer exists. Start again." end
            if #p.units == 0 and not Dominatus.active() then return false, c.players[p.playerId].name .. " has no units in the battle." end
            for _, id in ipairs(p.units) do
                local u = c.units[id]
                if not u or u.isFallen or u.ownerId ~= p.playerId then return false, "A unit in this battle no longer exists. Start again." end
            end
        end
    end
    if step >= 3 then
        local _, problem = Battle.results(draft)
        if problem then return false, problem end
    end
    if step >= 4 and Dominatus.active() then
        local results = Battle.results(draft)
        for _, p in ipairs(draft.participants) do
            if Dominatus.spoils(draft, p, results[p.playerId]) and not p.card then return false, c.players[p.playerId].name .. " still has a card to choose." end
        end
    end
    if step >= 4 then
        for _, u in ipairs(Battle.unitsToTest(draft)) do
            local test = draft.outOfAction[u.id]
            if not test then return false, Campaign.unitLabel(u) .. " still needs its Out of Action test.", u.id end
            if not testStillFits(u, test) then return false, Campaign.unitLabel(u) .. " has changed since its test. Check what happens to it.", u.id end
            if test.choice == "lost" and u.pendingHonours > 0 and Progression.honourCap(u, c.ruleset) > 0 then
                return false, Campaign.unitLabel(u) .. " still has an earlier honour to pick, which could save it. Pick it on its card first.", u.id
            end
            if not test.passed and not test.choice then return false, "Choose what happens to " .. Campaign.unitLabel(u) .. ".", u.id end
        end
    end
    return true
end

--- XP a unit will earn, up to its cap, with the parts listed
-- @return number, table Total, array of reasons
function Battle.xpFor(draft, participant, unit)
    local rules, total, parts = Store.campaign.ruleset, 0, {}
    if not unit.canGainXP then return 0, { "never gains XP" } end
    local function add(n, why)
        if n > 0 then
            total = total + n
            parts[#parts + 1] = "+" .. n .. " " .. why
        end
    end
    add(rules.xpBattle, "battle")
    local before = unit.combatTallies.unitsDestroyed
    local after = before + (draft.kills[unit.id] or 0)
    add((math.floor(after / rules.killsPerXP) - math.floor(before / rules.killsPerXP)) * rules.xpKills, "kills")
    if draft.marked[unit.id] then add(rules.xpMarked, "marked") end
    if Battle.result(draft, participant) == "win" then add(rules.xpWin, "victory") end
    if not draft.destroyed[unit.id] then add(rules.xpSurvive, "survived") end
    add(draft.bonusXP[unit.id] or 0, "bonus")
    local room = Progression.xpRoom(unit, total, rules)
    if room < total then parts[#parts + 1] = "capped at " .. rules.xpCap .. " XP" end
    return room, parts
end

--- What a player will earn, up to the RP cap
-- After "Undo and correct it", whatever they had already spent of the first
-- entry is not paid out again (draft.owed).
-- @return table { result, rp, overCap (RP lost to the cap), campaignPoints, resources = { [name] = amount } }
function Battle.rewards(draft, participant)
    local rules, result = Store.campaign.ruleset, Battle.result(draft, participant)
    local won, resources = result == "win", {}
    local player = Store.campaign.players[participant.playerId]
    local owed = draft.owed and draft.owed[participant.playerId] or { rp = 0, campaignPoints = 0, resources = {} }
    for _, r in ipairs(rules.resources) do
        local gain = (r.perBattle or 0) + (won and (r.perWin or 0) or 0) - (owed.resources[r.name] or 0)
        gain = math.max(gain, -(player.resources[r.name] or 0))
        if gain ~= 0 then resources[r.name] = gain end
    end
    local due = rules.rpPerBattle + (won and rules.rpWin or 0) - owed.rp
    local points = ({ win = rules.pointsWin, loss = rules.pointsLoss, draw = rules.pointsDraw })[result]
    if draft.size == "Incursion" and won then points = math.max(0, points - rules.pointsIncursion) end
    if draft.size == "Onslaught" then points = points + rules.pointsOnslaught end
    if participant.goalMet then points = points + rules.pointsGoal end
    return { result = result, resources = resources,
             rp = Campaign.rpRoom(participant.playerId, due), overCap = math.max(0, due - Campaign.rpRoom(participant.playerId, due)),
             campaignPoints = math.max(points - owed.campaignPoints, -player.campaignPoints),
             agendas = Dominatus.active() and participant.agenda and participant.agendaGained or 0 }
end

--- What becomes of a destroyed unit
-- @return string|nil e.g. "Scar: Fatigued"; nil while undecided or not tested
function Battle.outcome(draft, unit)
    local test = draft.outOfAction[unit.id]
    if not test then return nil end
    if test.passed then return "Passed" end
    if test.choice == "scar" then return "Scar: " .. test.value end
    if test.choice == "lost" then return "Permanently destroyed" end
    for _, h in ipairs(unit.battleHonours) do if h.id == test.value then return "Lost " .. h.name end end
    return nil
end

--- Who takes the hex the battle is fought over
-- @return table|nil Player, nil when it does not change hands
function Battle.captor(draft)
    if not draft.hex or Store.campaign.ruleset.captureOnWin ~= 1 then return nil end
    local captor = nil
    for _, p in ipairs(draft.participants) do
        local player = Store.campaign.players[p.playerId]
        if Battle.result(draft, p) == "win" and (not captor or (player.mapHex == draft.hex and captor.mapHex ~= draft.hex)) then captor = player end
    end
    local holder = Map.peek(draft.hex).controlledBy
    -- A hex the winning side already holds stays with whoever holds it.
    if not captor or holder == captor.id or (holder and Campaign.sameTeam(holder, captor.id)) then return nil end
    return captor
end

--- Apply a complete draft
-- @param draft table Draft
-- @return table|nil, string Battle record, or nil and the reason
function Battle.commit(draft)
    if draft.committed then return nil, "This battle is already recorded." end
    if Store.campaign.finished then return nil, "The campaign is finished. Reopen it on the dashboard to record more battles." end
    local ok, reason = Battle.validate(draft, 4)
    if not ok then return nil, reason end
    local c = Store.campaign
    local rules = c.ruleset

    local record = DataModel.createBattle()
    record.id, record.number, record.date, record.phase = Utils.newId("b"), (c.battleCount or #c.battles) + 1, draft.date or os.time(), draft.phase or c.currentPhase
    record.size, record.mission, record.notes, record.hex = draft.size, Utils.trim(draft.mission), Utils.trim(draft.notes), draft.hex
    -- What this battle changed, so exactly that can be taken back later.
    local undo = { units = {}, players = {}, draft = Utils.deepCopy(draft) }

    -- Everything read from the draft is worked out before anything changes.
    local plan = {}
    for _, p in ipairs(draft.participants) do
        local entry = { participant = p, rewards = Battle.rewards(draft, p), xp = {}, outcome = {} }
        for _, id in ipairs(p.units) do
            entry.xp[id] = Battle.xpFor(draft, p, c.units[id])
            entry.outcome[id] = Battle.outcome(draft, c.units[id])
        end
        plan[#plan + 1] = entry
    end
    local captor = Battle.captor(draft)
    local _, _, sides = Battle.results(draft)
    local teams = sides < #draft.participants -- false when teammates fought each other
    draft.committed = true

    for _, entry in ipairs(plan) do
        local p, player = entry.participant, c.players[entry.participant.playerId]
        for _, id in ipairs(p.units) do
            local u = c.units[id]
            local change = {}
            undo.units[id] = change
            record.unitNames[id] = u.name
            local kills = draft.kills[id] or 0
            u.combatTallies.battlesParticipated = u.combatTallies.battlesParticipated + 1
            u.combatTallies.unitsDestroyed = u.combatTallies.unitsDestroyed + kills
            if kills > 0 then record.kills[id] = kills end
            record.upgrades[id] = draft.upgrades[id]
            if draft.marked[id] then record.marked[id] = true end
            local applied, ranks = Progression.addXP(u, entry.xp[id], rules)
            record.xp[id] = applied
            if ranks > 0 then Campaign.log("unit", Campaign.unitLabel(u) .. " is now " .. Progression.rankName(u) .. ".") end
            if draft.destroyed[id] then
                record.destroyed[id] = true
                u.combatTallies.timesDestroyed = u.combatTallies.timesDestroyed + 1
                local test = draft.outOfAction[id]
                if test then
                    if not test.passed then
                        if test.choice == "scar" then
                            Progression.addScar(u, test.value, rules)
                            change.scar = u.battleScars[#u.battleScars].id
                        elseif test.choice == "blow" then
                            for i, h in ipairs(u.battleHonours) do if h.id == test.value then change.honourAt = i end end
                            change.honour = Progression.removeHonour(u, test.value)
                        elseif test.choice == "lost" then
                            Campaign.killUnit(id)
                            change.killed = true
                        end
                    end
                    record.outOfAction[id] = { roll = test.roll, outcome = entry.outcome[id] }
                end
            end
        end

        local gains = entry.rewards
        local change = { rp = 0, overCap = gains.overCap, campaignPoints = gains.campaignPoints, resources = {}, result = gains.result }
        player.battleTally = player.battleTally + 1
        local tally = ({ win = "victories", loss = "losses", draw = "draws" })[gains.result]
        player[tally] = player[tally] + 1
        change.rp = Campaign.addRP(player.id, gains.rp)
        Campaign.addCampaignPoints(player.id, gains.campaignPoints)
        for name, gain in pairs(gains.resources) do change.resources[name] = Campaign.addResource(player.id, name, gain) end
        local card = nil
        if Dominatus.active() then
            change.agendas = Dominatus.addAgendas(player.id, gains.agendas)
            card = p.card and Dominatus.addCard(player.id, p.card)
            if card then
                change.card = card.id
                -- Correcting an older entry must not move its card to a later phase.
                if card.phase == c.currentPhase then card.phase = record.phase end
                card.gained = record.phase
            end
        end
        undo.players[player.id] = change
        table.insert(record.participants, { playerId = player.id, name = player.name, color = player.color, faction = player.faction, team = teams and player.allianceId or nil,
            result = gains.result, victoryPoints = p.victoryPoints, units = Utils.deepCopy(p.units), agendas = Utils.trim(p.agendas),
            rp = change.rp, campaignPoints = change.campaignPoints, goalMet = p.goalMet, agenda = p.agenda, agendaGained = change.agendas, card = card and card.name })
    end

    if captor then
        undo.hexHolder = Map.peek(draft.hex).controlledBy
        Map.setController(draft.hex, captor.id)
        record.captured = captor.id
    end

    c.battleCount = record.number
    table.insert(c.battles, record)
    record.undo = undo
    local old = c.battles[#c.battles - UNDO_DEPTH]
    if old then old.undo = nil end
    Campaign.log("battle", Battle.headline(record))
    return record
end

--- One-line summary of a recorded battle, winners first: "Battle 3: Ana and Cam beat Bo and Dee"
-- @param record table Battle record
-- @param room number|nil Characters available: every name is shortened alike to fit
-- @return string
function Battle.headline(record, room)
    local people = #record.participants
    local most = room and math.max(5, math.floor((room - 16 - 5 * people) / people)) or 99
    local winners, sides, seen = {}, {}, {}
    for i, p in ipairs(record.participants) do
        if not seen[i] then
            local names = {}
            for j = i, people do
                local q = record.participants[j]
                if j == i or (p.team and q.team == p.team) then
                    seen[j] = true
                    names[#names + 1] = Utils.clip(q.name, most)
                end
            end
            if p.result ~= "win" then sides[#sides + 1] = table.concat(names, " and ")
            else for _, name in ipairs(names) do winners[#winners + 1] = name end end -- older records do not name the team
        end
    end
    local text = #winners > 0 and table.concat(winners, " and ") .. (#winners > 1 and " beat " or " beats ") .. table.concat(sides, ", ") or table.concat(sides, " vs ") .. " - Draw"
    return "Battle " .. (record.number or "?") .. ": " .. text
end

--- Can this recorded battle be undone now? Only the latest can, but undoing it
--- makes the one before it the latest.
function Battle.canUndo(record)
    local c = Store.campaign
    return record.undo ~= nil and c.battles[#c.battles] == record
end

--- Take back what the last recorded battle changed. Purchases, honours and edits
--- made since then stay.
-- @param battleId string|nil Only undo this battle: refused when it is no longer the latest
-- @return boolean, string, table What was already spent, per player id
function Battle.undoLast(battleId)
    local c = Store.campaign
    local record = c.battles[#c.battles]
    if not record or not Battle.canUndo(record) then return false, "There is no battle to undo." end
    if battleId and record.id ~= battleId then return false, "That battle is no longer the latest. Nothing was undone." end
    if isClosed(record.phase) then return false, "Phase " .. record.phase .. " is closed. Reopen it on the dashboard first." end
    local undo, short, owed, before = record.undo, {}, {}, {}
    for _, issue in ipairs(Validator.check()) do before[issue] = true end
    for id, change in pairs(undo.units) do
        local u = c.units[id] -- nil when deleted since
        local owner = u and c.players[u.ownerId]
        if owner then
            local t = u.combatTallies
            t.battlesParticipated = math.max(0, t.battlesParticipated - 1)
            t.unitsDestroyed = math.max(0, t.unitsDestroyed - (record.kills[id] or 0))
            if record.destroyed[id] then t.timesDestroyed = math.max(0, t.timesDestroyed - 1) end
            if change.scar then Progression.removeScar(u, change.scar) end
            if change.honour then table.insert(u.battleHonours, math.min(change.honourAt, #u.battleHonours + 1), change.honour) end
            if change.killed and u.isFallen then Campaign.returnUnit(id) end
            u.experiencePoints = math.max(0, u.experiencePoints - (record.xp[id] or 0))
            Progression.refreshRank(u, c.ruleset)
        end
    end
    for id, change in pairs(undo.players) do
        local p = c.players[id]
        if p then
            p.battleTally = math.max(0, p.battleTally - 1)
            local tally = ({ win = "victories", loss = "losses", draw = "draws" })[change.result]
            p[tally] = math.max(0, p[tally] - 1)
            local points = p.campaignPoints
            if change.card then Dominatus.removeCard(id, change.card) end
            if change.agendas then Dominatus.addAgendas(id, -change.agendas) end
            local rest = { rp = change.rp + Campaign.addRP(id, -change.rp), resources = {} }
            local spent = rest.rp > 0
            rest.rp = rest.rp + (change.overCap or 0) -- lost to the cap: correcting the battle does not bring it back
            Campaign.addCampaignPoints(id, -change.campaignPoints)
            rest.campaignPoints = change.campaignPoints + p.campaignPoints - points
            for name, amount in pairs(change.resources) do
                if p.resources[name] then rest.resources[name] = amount + Campaign.addResource(id, name, -amount) end
                spent = spent or (rest.resources[name] or 0) > 0
            end
            if spent then short[#short + 1] = p.name end
            owed[id] = rest
        end
    end
    if record.captured and Map.peek(record.hex).controlledBy == record.captured then
        Map.setController(record.hex, c.players[undo.hexHolder or ""] and undo.hexHolder or nil)
    end
    table.remove(c.battles)
    c.battleCount = (record.number or 1) - 1
    Campaign.log("battle", "Undid battle " .. (record.number or "?") .. ".")
    local message = "Battle " .. (record.number or "") .. " was undone." .. (#short > 0 and " " .. table.concat(short, " and ") .. " had already spent some of what it earned." or "")
    -- Something given out since then may clash with what came back.
    for _, issue in ipairs(Validator.check()) do
        if not before[issue] then message = message .. " Check this: " .. issue break end
    end
    return true, message, owed
end

--- Undo the last battle and hand its entries back as a draft, to correct and save again
-- @param battleId string|nil As for undoLast
-- @return table|nil, string Draft and the undo message, or nil and the reason
function Battle.reopen(battleId)
    local c = Store.campaign
    local record = c.battles[#c.battles]
    local draft = record and record.undo and record.undo.draft
    if not draft then return nil, "This battle can no longer be edited." end
    if c.finished then return nil, "The campaign is finished. Reopen it on the dashboard first." end
    local ok, message, owed = Battle.undoLast(battleId)
    if not ok then return nil, message end
    draft = Utils.fillDefaults(Utils.deepCopy(draft), DataModel.createDraft())
    draft.committed, draft.twin, draft.step = nil, nil, 3
    -- It keeps its place in the campaign's history.
    draft.date, draft.phase = record.date, record.phase
    -- What they had already spent is not paid a second time. It adds up when a battle is corrected again.
    draft.owed = draft.owed or {}
    for id, rest in pairs(owed) do
        local old = draft.owed[id] or { rp = 0, campaignPoints = 0, resources = {} }
        old.rp, old.campaignPoints = old.rp + rest.rp, old.campaignPoints + rest.campaignPoints
        for name, amount in pairs(rest.resources) do old.resources[name] = (old.resources[name] or 0) + amount end
        draft.owed[id] = old
    end
    Battle.prune(draft)
    return draft, message
end

return Battle
