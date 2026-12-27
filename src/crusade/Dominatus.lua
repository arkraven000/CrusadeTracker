--[[
CRUSADE CAMPAIGN TRACKER - Dominatus
The narrative deck: locations, agendas, Agenda Achieved cards and upgrade
cards. A phase's result is worked out here and stored by Phases.
]]

local Utils = require("src/core/Utils")
local Store = require("src/core/Store")
local Ruleset = require("src/rules/Ruleset")
local Deck = require("src/rules/DominatusDeck")
local Library = require("src/rules/Library")
local Campaign = require("src/crusade/Campaign")

local Dominatus = {}

--- Is the live campaign a Dominatus campaign?
function Dominatus.active() return Store.campaign ~= nil and Ruleset.isDominatus(Store.campaign.ruleset) end

--- Is this the campaign's last phase?
function Dominatus.isLast(phase)
    local phases = Store.campaign.ruleset.phases
    return phases > 0 and (phase or Store.campaign.currentPhase) >= phases
end

--- Number of a player's alliance as used on the cards (its place in the list)
-- @return number|nil
function Dominatus.teamNumber(allianceId)
    for i, t in ipairs(Campaign.teams()) do if t.id == allianceId then return i end end
    return nil
end

local function fits(value, wanted) return (value or 0) == 0 or value == wanted end

-- Locations ---------------------------------------------------------------------

--- Locations that can be drawn in this phase
function Dominatus.locations()
    local list = {}
    for _, l in ipairs(Store.campaign.ruleset.locations) do if fits(l.phase, Store.campaign.currentPhase) then list[#list + 1] = l end end
    return list
end

--- The location fought over in this phase
-- @return table|nil Entry of ruleset.locations
function Dominatus.location()
    local name = Store.campaign.location
    return name and Library.find(Store.campaign.ruleset.locations, name) or nil
end

--- Choose this phase's location (a card drawn by hand, or picked by an alliance)
-- @param name string|nil Location name; nil draws one at random
-- @return boolean, string
function Dominatus.setLocation(name)
    local list = Dominatus.locations()
    if not name then
        if #list == 0 then return false, "There are no locations for this phase. Add one under Rules, Lists." end
        name = list[math.random(#list)].name
    end
    if name ~= Store.campaign.location then
        Store.campaign.location = name
        Campaign.log("campaign", "Phase " .. Store.campaign.currentPhase .. " is fought over " .. name .. ".")
    end
    return true, "This phase is fought over " .. name .. "."
end

--- Locations an alliance has taken in closed phases
-- @return table Array of entries of ruleset.locations
function Dominatus.held(allianceId)
    local list = {}
    for _, e in ipairs(Store.campaign.phaseResults) do
        local l = e.controller == allianceId and e.location and Library.find(Store.campaign.ruleset.locations, e.location)
        if allianceId and l then list[#list + 1] = l end
    end
    return list
end

-- Cards -------------------------------------------------------------------------

--- Upgrade cards of one kind a player could still receive. Nobody holds the same card twice.
-- @param kind string Entry of DominatusDeck.KINDS
-- @param phase number|nil Phase whose Battle Honours are drawn; nil for every phase
-- @return table Array of entries of ruleset.cards
function Dominatus.available(playerId, kind, phase)
    local p, list = Store.campaign.players[playerId], {}
    local team = Dominatus.teamNumber(p.allianceId)
    for _, card in ipairs(Store.campaign.ruleset.cards) do
        if card.kind == kind and fits(card.team, team) and (phase == nil or fits(card.phase, phase)) and not Library.find(p.cards, card.name) then
            list[#list + 1] = card
        end
    end
    return list
end

--- Draw cards at random
-- @param list table From Dominatus.available
-- @param count number How many
-- @return table Array of names
function Dominatus.draw(list, count)
    local pool, names = { unpack(list) }, {}
    while #names < count and #pool > 0 do names[#names + 1] = table.remove(pool, math.random(#pool)).name end
    return names
end

--- How many cards of a kind a player draws to choose from
-- @param base number Without locations
-- @param extra table|nil A location being taken right now
function Dominatus.drawCount(playerId, kind, base, extra)
    local held = Dominatus.held(Store.campaign.players[playerId].allianceId)
    held[#held + 1] = extra
    for _, l in ipairs(held) do if l.draw == kind then base = base + 1 end end
    return base
end

--- Give a player an upgrade card
-- @return table|nil, string The player's copy, or nil and the reason
function Dominatus.addCard(playerId, name)
    local c = Store.campaign
    local p, card = c.players[playerId], Library.find(c.ruleset.cards, name)
    if not card then return nil, "The campaign has no card called " .. tostring(name) .. "." end
    if Library.find(p.cards, name) then return nil, p.name .. " already has " .. name .. "." end
    -- `phase` is the phase it counts for when a location is taken.
    local copy = { id = Utils.newId("k"), name = card.name, kind = card.kind, description = card.description or "",
                   phase = (card.phase or 0) > 0 and card.phase or c.currentPhase, gained = c.currentPhase }
    table.insert(p.cards, copy)
    Store.touch()
    return copy
end

--- Take an upgrade card away
-- @return boolean
function Dominatus.removeCard(playerId, cardId)
    local p = Store.campaign.players[playerId]
    for i, card in ipairs(p and p.cards or {}) do
        if card.id == cardId then
            table.remove(p.cards, i)
            Store.touch()
            return true
        end
    end
    return false
end

--- Add or remove Agenda Achieved cards, within the limit
-- @return number Change actually made
function Dominatus.addAgendas(playerId, amount)
    local p = Store.campaign.players[playerId]
    local before = p.agendaCards
    p.agendaCards = Utils.clamp(before + amount, 0, math.max(before, Store.campaign.ruleset.agendaMax))
    Store.touch()
    return p.agendaCards - before
end

--- The same, made by hand: logged, so that the log explains the result of a phase
function Dominatus.correctAgendas(playerId, amount)
    Campaign.logChange("force", "agendas" .. playerId, Dominatus.addAgendas(playerId, amount), Store.campaign.players[playerId].name .. "'s Agenda Achieved cards corrected by")
end

--- Give a player a card by hand
-- @return table|nil, string
function Dominatus.grant(playerId, name)
    local card, reason = Dominatus.addCard(playerId, name)
    if card then Campaign.log("force", Store.campaign.players[playerId].name .. " gains the card " .. name .. ".") end
    return card, reason
end

--- Take a card away by hand
function Dominatus.discard(playerId, cardId)
    local p = Store.campaign.players[playerId]
    for _, card in ipairs(p.cards) do
        if card.id == cardId then Campaign.log("force", p.name .. " discards the card " .. card.name .. ".") end
    end
    return Dominatus.removeCard(playerId, cardId)
end

--- Choose one of the Relics drawn at the end of a phase (nil passes)
-- @return boolean, string
function Dominatus.takeRelic(playerId, name)
    local p = Store.campaign.players[playerId]
    if not p.relicDraw then return false, "There are no Relics to choose from." end
    if name then
        if not Utils.indexOf(p.relicDraw.options, name) then return false, "That Relic was not drawn." end
        local card, reason = Dominatus.addCard(playerId, name)
        if not card then return false, reason end
        card.fromPhase = p.relicDraw.phase -- goes back when that phase is reopened
    end
    p.relicDraw = nil
    Campaign.log("force", p.name .. (name and " takes the Relic " .. name or " takes no Relic") .. ".")
    return true, name and p.name .. " takes " .. name .. "." or nil
end

--- Players who still have a Relic to choose
function Dominatus.waiting()
    local list = {}
    if Dominatus.active() then for _, p in ipairs(Campaign.players()) do if p.relicDraw then list[#list + 1] = p end end end
    return list
end

-- Agendas and battles ---------------------------------------------------------------

--- Agendas a player can attempt in a phase
function Dominatus.agendas(playerId, phase)
    local list, team = {}, Dominatus.teamNumber(Store.campaign.players[playerId].allianceId)
    for _, a in ipairs(Store.campaign.ruleset.agendas) do
        if fits(a.team, team) and fits(a.phase, phase) then list[#list + 1] = a end
    end
    return list
end

--- Upgrade cards one army may bring to a battle
function Dominatus.upgradeLimit()
    local l = Dominatus.location()
    return Store.campaign.ruleset.upgradesPerBattle + (l and l.extraUpgrades or 0)
end

--- The card a player draws after a battle
-- @param draft table Battle draft
-- @param participant table Entry of draft.participants
-- @param result string "win" | "loss" | "draw"
-- @return table|nil { kind, count, cards (what can be drawn), key }; nil when there is none
function Dominatus.spoils(draft, participant, result)
    local phase = draft.phase or Store.campaign.currentPhase
    local kind = result == "win" and Deck.HONOUR or Deck.SKILL
    if Dominatus.isLast(phase) and result ~= "win" then return nil end
    local cards = Dominatus.available(participant.playerId, kind, phase)
    if #cards == 0 then return nil end
    local gained = participant.agenda and (participant.agendaGained or 0) > 0
    local count = math.min(#cards, Dominatus.drawCount(participant.playerId, kind, gained and 2 or 1))
    return { kind = kind, count = count, cards = cards, key = kind .. " " .. phase .. " " .. count }
end

-- Phase result ------------------------------------------------------------------------

--- Battles each player has fought, and how many a phase should have
-- @return table, number Player id -> battles, battles planned
function Dominatus.schedule()
    local c, fought = Store.campaign, {}
    for id in pairs(c.players) do fought[id] = 0 end
    for _, b in ipairs(c.battles) do
        if b.phase == c.currentPhase then
            for _, p in ipairs(b.participants) do if fought[p.playerId] then fought[p.playerId] = fought[p.playerId] + 1 end end
        end
    end
    return fought, Dominatus.isLast() and c.ruleset.battlesLastPhase or c.ruleset.battlesPerPhase
end

--- How the current phase stands
-- @param controller string|nil Alliance the organiser gives the location to
-- @return table { rows = { { id, name, honours, allHonours, agendas, control, ascendant, award } }, controller, tied }
function Dominatus.tally(controller)
    local c, rules = Store.campaign, Store.campaign.ruleset
    local rows, byId = {}, {}
    for _, t in ipairs(Campaign.teams()) do
        local row = { id = t.id, name = t.name, honours = 0, allHonours = 0, agendas = 0 }
        rows[#rows + 1], byId[t.id] = row, row
    end
    for _, p in ipairs(Campaign.players()) do
        local row = byId[p.allianceId or ""]
        if row then
            row.agendas = row.agendas + p.agendaCards
            for _, card in ipairs(p.cards) do
                if card.kind == Deck.HONOUR then
                    row.allHonours = row.allHonours + 1
                    if card.phase == c.currentPhase then row.honours = row.honours + 1 end
                end
            end
        end
    end
    -- The location: most Battle Honours of this phase, then most in all. Still level: the organiser decides.
    local best, leaders = nil, {}
    for _, r in ipairs(rows) do
        local better = best == nil or r.honours > best.honours or (r.honours == best.honours and r.allHonours > best.allHonours)
        if better then best, leaders = r, { r }
        elseif r.honours == best.honours and r.allHonours == best.allHonours then leaders[#leaders + 1] = r end
    end
    if best and best.honours == 0 then leaders = {} end
    if not byId[controller or ""] then controller = #leaders == 1 and leaders[1].id or nil end
    local most = 0
    for _, r in ipairs(rows) do most = math.max(most, r.agendas) end
    for _, r in ipairs(rows) do
        r.control, r.ascendant = r.id == controller, most > 0 and r.agendas == most
        r.award = (r.control and (Dominatus.isLast() and rules.narrativeControlLast or rules.narrativeControl) or 0) + (r.ascendant and rules.narrativeAscendancy or 0)
    end
    return { rows = rows, controller = controller, tied = #leaders > 1 }
end

return Dominatus
