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
    draft.bonusXP[unitId], draft.outOfAction[unitId] = nil, nil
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
end

--- Points fielded by a participant
function Battle.armyPoints(participant)
    local total = 0
    for _, id in ipairs(participant.units) do total = total + Store.campaign.units[id].pointsCost end
    return total
end

-- What the results chosen by hand say about a participant who has none: a side
-- shares its result, and one side's win is every other side's loss.
local function impliedResult(draft, participant)
    local enemies, lost = 0, 0
    for _, q in ipairs(draft.participants) do
        if q ~= participant and Campaign.sameTeam(participant.playerId, q.playerId) then
            if q.result then return q.result end
        elseif q ~= participant then
            enemies = enemies + 1
            if q.result == "win" then return "loss" end
            if q.result == "draw" then return "draw" end
            if q.result == "loss" then lost = lost + 1 end
        end
    end
    return enemies > 0 and lost == enemies and "win" or nil
end

--- Result for a participant: chosen by hand, implied by another hand-made
--- choice, or read from victory points.
-- Teammates share a side, so the best total across a team decides.
-- @return string "win" | "loss" | "draw"
function Battle.result(draft, participant)
    local chosen = participant.result or impliedResult(draft, participant)
    if chosen then return chosen end
    local function sideScore(p)
        local total = 0
        for _, q in ipairs(draft.participants) do
            if q == p or Campaign.sameTeam(p.playerId, q.playerId) then total = total + q.victoryPoints end
        end
        return total
    end
    local mine, best, tied = sideScore(participant), nil, false
    for _, q in ipairs(draft.participants) do
        if q ~= participant and not Campaign.sameTeam(participant.playerId, q.playerId) then
            local score = sideScore(q)
            if best == nil or score > best then best = score end
        end
    end
    tied = best == nil or mine == best
    if tied then return "draw" end
    return mine > best and "win" or "loss"
end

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
        if b.phase == c.currentPhase and #b.participants == #draft.participants then
            local same = true
            for _, p in ipairs(b.participants) do same = same and Battle.participant(draft, p.playerId) ~= nil end
            if same then return b end
        end
    end
    return nil
end

--- Check a draft up to a wizard step (1 setup, 2 armies, 3 results, 4 aftermath)
-- @return boolean, string
function Battle.validate(draft, step)
    local c = Store.campaign
    if #draft.participants < 2 then return false, "Choose at least two players." end
    if step >= 2 then
        for _, p in ipairs(draft.participants) do
            if not c.players[p.playerId] then return false, "A player in this battle no longer exists. Start again." end
            if #p.units == 0 then return false, c.players[p.playerId].name .. " has no units in the battle." end
            for _, id in ipairs(p.units) do
                local u = c.units[id]
                if not u or u.isFallen or u.ownerId ~= p.playerId then return false, "A unit in this battle no longer exists. Start again." end
            end
        end
    end
    if step >= 3 then
        for i, p in ipairs(draft.participants) do
            for j = i + 1, #draft.participants do
                local q = draft.participants[j]
                local a, b = p.result, q.result
                local allied = Campaign.sameTeam(p.playerId, q.playerId)
                if a and b and ((allied and a ~= b) or (not allied and (a == "win" and b ~= "loss" or b == "win" and a ~= "loss"))) then
                    return false, c.players[p.playerId].name .. " and " .. c.players[q.playerId].name .. " cannot both have those results."
                end
            end
        end
    end
    if step >= 4 then
        for _, u in ipairs(Battle.unitsToTest(draft)) do
            local test = draft.outOfAction[u.id]
            if not test then return false, u.name .. " still needs its Out of Action test." end
            local owner = c.players[u.ownerId].name
            if not testStillFits(u, test) then return false, owner .. "'s " .. u.name .. " has changed since its test. Check what happens to it." end
            if not test.passed and not test.choice then return false, "Choose what happens to " .. u.name .. "." end
        end
    end
    return true
end

--- XP a unit will earn, with the parts listed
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
    return total, parts
end

--- Apply a complete draft
-- @param draft table Draft
-- @return table|nil, string Battle record, or nil and the reason
function Battle.commit(draft)
    local ok, reason = Battle.validate(draft, 4)
    if not ok then return nil, reason end
    if draft.committed then return nil, "This battle is already recorded." end
    local c = Store.campaign
    local rules = c.ruleset
    draft.committed = true

    local record = DataModel.createBattle()
    record.id, record.number, record.date, record.phase = Utils.newId("b"), (c.battleCount or #c.battles) + 1, os.time(), c.currentPhase
    record.size, record.mission, record.notes, record.hex = draft.size, Utils.trim(draft.mission), Utils.trim(draft.notes), draft.hex
    -- What this battle changed, so exactly that can be taken back later.
    local undo = { units = {}, players = {} }

    -- Everything read from the draft is worked out before anything changes.
    local plan = {}
    for _, p in ipairs(draft.participants) do
        local entry = { participant = p, result = Battle.result(draft, p), xp = {} }
        for _, id in ipairs(p.units) do entry.xp[id] = Battle.xpFor(draft, p, c.units[id]) end
        plan[#plan + 1] = entry
    end

    local winners = {}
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
            if draft.marked[id] then record.marked[id] = true end
            local applied, ranks = Progression.addXP(u, entry.xp[id], rules)
            record.xp[id] = applied
            if ranks > 0 then Campaign.log("unit", Campaign.unitLabel(u) .. " is now " .. Progression.rankName(u) .. ".") end
            if draft.destroyed[id] then
                record.destroyed[id] = true
                u.combatTallies.timesDestroyed = u.combatTallies.timesDestroyed + 1
                local test = draft.outOfAction[id]
                if test then
                    local outcome = "Passed"
                    if not test.passed then
                        if test.choice == "scar" then
                            Progression.addScar(u, test.value, rules)
                            change.scar = u.battleScars[#u.battleScars].id
                            outcome = "Scar: " .. test.value
                        elseif test.choice == "blow" then
                            for i, h in ipairs(u.battleHonours) do if h.id == test.value then change.honourAt = i end end
                            change.honour = Progression.removeHonour(u, test.value)
                            outcome = "Lost " .. change.honour.name
                        else
                            Campaign.killUnit(id)
                            change.killed = true
                            outcome = "Permanently destroyed"
                        end
                    end
                    record.outOfAction[id] = { roll = test.roll, outcome = outcome }
                end
            end
        end

        local change = { rp = 0, campaignPoints = 0, resources = {}, result = entry.result }
        player.battleTally = player.battleTally + 1
        local tally = ({ win = "victories", loss = "losses", draw = "draws" })[entry.result]
        player[tally] = player[tally] + 1
        change.rp = Campaign.addRP(player.id, rules.rpPerBattle + (entry.result == "win" and rules.rpWin or 0))
        change.campaignPoints = ({ win = rules.pointsWin, loss = rules.pointsLoss, draw = rules.pointsDraw })[entry.result]
        Campaign.addCampaignPoints(player.id, change.campaignPoints)
        for _, r in ipairs(rules.resources) do
            local gain = (r.perBattle or 0) + (entry.result == "win" and (r.perWin or 0) or 0)
            if gain ~= 0 then change.resources[r.name] = Campaign.addResource(player.id, r.name, gain) end
        end
        undo.players[player.id] = change
        table.insert(record.participants, { playerId = player.id, name = player.name, color = player.color, faction = player.faction,
            result = entry.result, victoryPoints = p.victoryPoints, units = Utils.deepCopy(p.units), agendas = Utils.trim(p.agendas),
            rp = change.rp, campaignPoints = change.campaignPoints })
        if entry.result == "win" then winners[#winners + 1] = player end
    end

    if draft.hex and rules.captureOnWin == 1 and #winners > 0 then
        local hex, captor = Map.hex(draft.hex), winners[1]
        for _, w in ipairs(winners) do
            if w.mapHex == draft.hex then captor = w break end
        end
        if hex.controlledBy ~= captor.id then
            undo.hexHolder = hex.controlledBy
            Map.setController(draft.hex, captor.id)
            record.captured = captor.id
        end
    end

    c.battleCount = record.number
    table.insert(c.battles, record)
    record.undo = undo
    local old = c.battles[#c.battles - UNDO_DEPTH]
    if old then old.undo = nil end
    Campaign.log("battle", Battle.headline(record))
    return record
end

--- One-line summary of a recorded battle
-- @param record table Battle record
-- @return string
function Battle.headline(record)
    local names, winners = {}, {}
    for _, p in ipairs(record.participants) do
        names[#names + 1] = p.name
        if p.result == "win" then winners[#winners + 1] = p.name end
    end
    local result = #winners > 0 and (table.concat(winners, " and ") .. (#winners > 1 and " win" or " wins")) or "Draw"
    return "Battle " .. (record.number or "?") .. ": " .. table.concat(names, " vs ") .. " - " .. result
end

--- Can this recorded battle be undone now? Only the latest can, but undoing it
--- makes the one before it the latest.
function Battle.canUndo(record)
    local c = Store.campaign
    return record.undo ~= nil and c.battles[#c.battles] == record
end

--- Take back what the last recorded battle changed. Purchases, honours and edits
--- made since then stay.
-- @return boolean, string
function Battle.undoLast()
    local c = Store.campaign
    local record = c.battles[#c.battles]
    if not record or not Battle.canUndo(record) then return false, "There is no battle to undo." end
    local undo, short = record.undo, {}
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
            if change.killed and u.isFallen then
                u.isFallen = false
                table.insert(owner.orderOfBattle, id)
            end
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
            if Campaign.addRP(id, -change.rp) ~= -change.rp then short[#short + 1] = p.name end
            Campaign.addCampaignPoints(id, -change.campaignPoints)
            for name, amount in pairs(change.resources) do Campaign.addResource(id, name, -amount) end
        end
    end
    if record.captured and Map.peek(record.hex).controlledBy == record.captured then
        Map.setController(record.hex, c.players[undo.hexHolder or ""] and undo.hexHolder or nil)
    end
    table.remove(c.battles)
    c.battleCount = (record.number or 1) - 1
    Campaign.log("battle", "Undid battle " .. (record.number or "?") .. ".")
    return true, "Battle " .. (record.number or "") .. " was undone." .. (#short > 0 and " " .. table.concat(short, " and ") .. " had already spent the RP from it." or "")
end

return Battle
