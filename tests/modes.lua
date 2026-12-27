--[[ Campaigns scored by phase, Dominatus, and rules files. Loaded by run.lua. ]]
return function(t)
local test, eq, domain, duel, Mock, Driver, Scenario = t.test, t.eq, t.domain, t.duel, t.Mock, t.Driver, t.Scenario
local function modules() return require("src/crusade/Phases"), require("src/crusade/Dominatus"), require("src/rules/DominatusDeck") end
local function campaign(d, preset, n, teams)
    local seats, players = { "White", "Red", "Blue", "Green", "Yellow", "Purple" }, {}
    for i = 1, n do players[i] = { name = "P" .. i, color = seats[i], team = teams == false and nil or (i - 1) % 3 + 1 } end
    return d.C.create({ name = "T", rules = d.R.create(preset), players = players }), d.C.players()
end
local function fight(d, a, b, va, vb, prepare)
    local x = d.B.newDraft({ a.id, b.id })
    for i, p in ipairs({ a, b }) do for _, u in ipairs(d.C.roster(p.id)) do d.B.toggleUnit(x, p.id, u.id) end x.participants[i].victoryPoints = i == 1 and va or vb end
    if prepare then prepare(x, x.participants[1], x.participants[2]) end
    return x
end
local function awards(result) local s = {} for _, r in ipairs(result.rows) do s[#s + 1] = r.name:sub(1, 3) .. r.award end return table.concat(s, " ") end
local function snap(c) local s = Mock.copy(c) s.log, s.undo, s.drafts, s.battleCount = nil, nil, nil, nil return Mock.encode(s, {}) end

test("points by battle size, and for a narrative goal", function()
    local d = domain()
    local c, p = campaign(d, "pariah", 3)
    for _, q in ipairs(p) do d.C.addUnit(q.id, { name = "Squad", pointsCost = 100 }) end
    local function points(size, goal)
        local x = fight(d, p[1], p[2], 60, 40, function(x, a) x.size = size a.goalMet = goal end)
        local r = d.B.rewards return r(x, x.participants[1]).campaignPoints .. " " .. r(x, x.participants[2]).campaignPoints
    end
    eq(points("Incursion"), "2 1") eq(points("Strike Force"), "3 1") eq(points("Onslaught"), "4 2") eq(points("Strike Force", true), "3 1", "no goal in these rules")
    c.ruleset = d.R.create("armageddon") eq(points("Strike Force", true):match("^%d+") - points("Strike Force"):match("^%d+"), 5)
end)
test("phases: points become a score, start again at 0, and ties go by battles won", function()
    local d = domain()
    local c, p = campaign(d, "pariah", 3) local Ph = modules()
    p[1].campaignPoints, p[2].campaignPoints, p[3].campaignPoints = 9, 5, 5
    eq(Ph.preview().tied, false) eq(select(2, awards(Ph.preview()):gsub("[1-9]", "")), 1, "a tie for second gives nobody the second award")
    p[3].campaignPoints = 4
    assert(Ph.close(1, {})) eq(c.currentPhase, 2) eq(p[1].campaignPoints, 0)
    local again, why = Ph.close(1, {}) eq(again, false) assert(why:find("already"))
    local s = d.T.scores() eq(s[p[1].allianceId], 2) eq(s[p[2].allianceId], 1) eq(s[p[3].allianceId], 0)
    p[2].campaignPoints, p[3].campaignPoints = 6, 6 eq(Ph.preview().tied, true) p[1].campaignPoints = 0
    assert(Ph.close(2, { awards = { [p[3].allianceId] = 3 } })) eq(d.T.scores()[p[3].allianceId], 3)
    p[1].campaignPoints = 1
    local ok, said = Ph.close(3, {}) eq(ok, true) assert(c.finished) assert(said:find(c.alliances[p[1].allianceId].name, 1, true), said) -- 2 + 4 against 3 and 1
    eq(Ph.close(3, {}), false)
end)
test("phases: the last phase of Armageddon decides", function()
    local d = domain()
    local c, p = campaign(d, "armageddon", 3) local Ph = modules()
    for n = 1, 3 do p[1].campaignPoints = 30 assert(Ph.close(n, {})) end
    eq(d.T.scores()[p[1].allianceId], 3) p[2].campaignPoints, p[1].campaignPoints = 10, 5
    assert(Ph.close(4, {})) assert(c.finished:find(c.alliances[p[2].allianceId].name, 1, true), c.finished)
    assert(Ph.reopen(4)) eq(c.finished, nil) p[1].campaignPoints = 10
    assert(Ph.close(4, {})) assert(c.finished:find(c.alliances[p[1].allianceId].name, 1, true), "level: most phases won")
end)
test("phases: reopening gives back what the phase had", function()
    local d = domain()
    local c, p = campaign(d, "pariah", 3) local Ph = modules()
    for _, q in ipairs(p) do d.C.addUnit(q.id, { name = "Squad", pointsCost = 100 }) end
    assert(d.B.commit(fight(d, p[1], p[2], 60, 40)))
    local before = snap(c)
    assert(Ph.close(1, {})) eq(d.B.undoLast(), false, "a battle of a closed phase")
    assert(Ph.reopen(1)) eq(snap(c), before)
    assert(Ph.close(1, {})) assert(d.B.commit(fight(d, p[2], p[3], 60, 40)))
    eq(Ph.reopen(1), false) assert(d.B.undoLast()) assert(Ph.reopen(1)) assert(d.B.undoLast())
end)
test("campaigns that do not score phases are as before", function()
    local d = domain()
    local _, p1, _, _, _, draft = duel(d, "tyrannic") local Ph = modules()
    eq(Ph.scored(), false) assert(d.B.commit(draft())) local had = p1.campaignPoints d.C.setPhase(2) eq(p1.campaignPoints, had) assert(d.B.undoLast())
end)

test("Dominatus: the deck is complete and well formed", function()
    local d = domain() local _, _, Deck = modules()
    eq(#Deck.LOCATIONS, 9) eq(#Deck.AGENDAS, 27)
    local perPhase, seen = { 0, 0, 0 }, {}
    for _, l in ipairs(Deck.LOCATIONS) do perPhase[l.phase] = perPhase[l.phase] + 1 end for i = 1, 3 do eq(perPhase[i], 3) end
    for _, card in ipairs(Deck.CARDS) do eq(seen[card.name], nil, card.name) seen[card.name] = true assert(d.R.isDominatus(d.R.create("dominatus"))) assert(#card.description > 0) end
end)
test("Dominatus: a battle gives cards instead of XP, and undo takes them back", function()
    local d = domain()
    local c, p = campaign(d, "dominatus", 3) local _, D, Deck = modules()
    local lord = d.C.addUnit(p[1].id, { name = "Lord", pointsCost = 100, isCharacter = true }) d.C.addUnit(p[2].id, { name = "Squad", pointsCost = 100 })
    local before = snap(c)
    local x = fight(d, p[1], p[2], 70, 40, function(x, a) a.agenda = D.agendas(p[1].id, 1)[1].name a.agendaGained = 1 x.kills[lord.id] = 2 x.destroyed[lord.id] = true end)
    local a, b = x.participants[1], x.participants[2]
    eq(D.spoils(x, a, "win").count, 2) eq(D.spoils(x, a, "win").kind, Deck.HONOUR) eq(D.spoils(x, b, "loss").count, 1) eq(D.spoils(x, b, "loss").kind, Deck.SKILL) eq(D.spoils(x, a, "draw").kind, Deck.SKILL)
    eq(d.B.commit(x), nil, "no card chosen yet")
    for _, q in ipairs({ a, b }) do d.B.drawSpoils(x, q) q.card = q.drawn[1] end
    assert(d.B.commit(x)) eq(#p[1].cards, 1) eq(p[1].cards[1].kind, Deck.HONOUR) eq(p[2].cards[1].kind, Deck.SKILL) eq(p[1].agendaCards, 1)
    eq(lord.experiencePoints, 0) eq(#lord.battleScars, 0) eq(p[1].requisitionPoints, 0) eq(lord.combatTallies.unitsDestroyed, 2)
    eq(#d.V.check(), 0) assert(d.B.undoLast()) eq(snap(c), before)
end)
test("Dominatus: a changed result needs another card", function()
    local d = domain()
    local _, p = campaign(d, "dominatus", 3)
    local x = fight(d, p[1], p[2], 70, 40) local a, b = x.participants[1], x.participants[2]
    for _, q in ipairs({ a, b }) do d.B.drawSpoils(x, q) q.card = q.drawn[1] end
    a.victoryPoints = 10
    eq(d.B.commit(x), nil, "the cards were drawn for the other result")
end)
test("Dominatus: upgrades go to different units, within the limit, and nobody gets a card twice", function()
    local d = domain()
    local c, p = campaign(d, "dominatus", 3) local _, D, Deck = modules()
    local units = {} for i = 1, 5 do units[i] = d.C.addUnit(p[1].id, { name = "Lord " .. i, pointsCost = 100, isCharacter = true }) end
    local all = D.available(p[1].id, Deck.SKILL)
    for i = 1, 5 do assert(D.addCard(p[1].id, all[i].name)) end
    eq(D.addCard(p[1].id, all[1].name), nil) eq(#D.available(p[1].id, Deck.SKILL), #all - 5)
    local x = fight(d, p[1], p[2], 1, 0) local a = x.participants[1]
    for i = 1, 5 do d.B.cycleUpgrade(x, a, units[i].id) end
    eq(d.B.upgradesUsed(x, a), c.ruleset.upgradesPerBattle) local seen = {} for _, name in pairs(x.upgrades) do eq(seen[name], nil) seen[name] = true end
    D.setLocation("Titangrave") eq(D.upgradeLimit(), c.ruleset.upgradesPerBattle + (D.location().extraUpgrades or 0))
    eq(D.addAgendas(p[1].id, 9), c.ruleset.agendaMax)
end)
test("Dominatus: control, ascendancy, relics and Narrative Points", function()
    local d = domain()
    local c, p = campaign(d, "dominatus", 3) local Ph, D, Deck = modules()
    local function give(q, n, phase) local list = D.available(q.id, Deck.HONOUR, phase) for i = 1, n do assert(D.addCard(q.id, list[i].name)) end end
    eq(D.tally().controller, nil) give(p[1], 2, 1) give(p[2], 1, 1) D.addAgendas(p[1].id, 1) D.addAgendas(p[2].id, 2) D.addAgendas(p[3].id, 2)
    D.setLocation(nil) assert(c.location)
    local r = Ph.preview() eq(r.controller, p[1].allianceId) eq(awards(r), "Lib1 Opp1 Rai1")
    assert(Ph.close(1, {})) eq(c.location, nil) eq(p[2].agendaCards, 0) assert(#p[2].relicDraw.options >= 2) eq(#D.waiting(), 3)
    local ok, why = Ph.close(2, {}) eq(ok, false) assert(why:find("Relic"))
    for _, q in ipairs(p) do assert(D.takeRelic(q.id, q.relicDraw.options[1])) end eq(D.takeRelic(p[1].id, "Anything"), false)
    eq(#p[3].cards, 1) eq(p[3].cards[1].kind, Deck.RELIC)
    assert(Ph.reopen(1)) eq(#p[3].cards, 0, "the Relic goes back") eq(p[3].agendaCards, 2)
    assert(Ph.close(1, {})) for _, q in ipairs(p) do D.takeRelic(q.id, nil) end
    give(p[1], 1, 2) give(p[2], 1, 2) eq(Ph.preview().controller, p[1].allianceId, "level in the phase: most in all")
    give(p[2], 1, 2) give(p[1], 1, 2) D.removeCard(p[1].id, p[1].cards[1].id) eq(Ph.preview().tied, true) eq(Ph.preview().controller, nil) eq(Ph.preview(p[2].allianceId).controller, p[2].allianceId)
    assert(Ph.close(2, { controller = p[2].allianceId })) eq(d.T.scores()[p[2].allianceId], 2)
    give(p[3], 1, 3) assert(Ph.close(3, {})) eq(d.T.scores()[p[3].allianceId], 1 + 2) assert(c.finished:find("Raiders"), c.finished) eq(#D.waiting(), 0)
end)
test("Dominatus and scored campaigns survive a save and reload", function()
    Driver.boot() Scenario.dominatus() local before = snap(require("src/core/Store").campaign)
    local text = onSave() Driver.boot({ state = text }) eq(snap(require("src/core/Store").campaign), before) eq(#require("src/crusade/Validator").check(), 0)
    Driver.menu("White") Driver.menu("White", "Cards") t.quiet()
end)
test("Dominatus: removing an alliance in setup keeps the cards of the others", function()
    Driver.boot() local W = "White" Driver.menu(W)
    local function click(...) for _, x in ipairs({ ... }) do Driver.click(W, x) end end
    click("Start a campaign", "Dominatus") Driver.type(W, "_name", "X") click("Next", "Add everyone seated", "Next")
    Driver.click(W, "Remove", 1) click("Split evenly", "Next", "Next", "Create campaign")
    local c, D = require("src/core/Store").campaign, require("src/crusade/Dominatus")
    eq(c.ruleset.teams[1], "Oppressors") eq(#c.ruleset.agendas, 18)
    local p = require("src/crusade/Campaign").players()[1] eq(#D.agendas(p.id, 1), 3) t.quiet()
    local C, third = require("src/crusade/Campaign"), nil
    for _, q in ipairs(C.players()) do if D.teamNumber(q.allianceId) == 2 then third = q end end
    local had = D.agendas(third.id, 1)[1].name C.removeTeam(C.teams()[1].id)
    eq(D.teamNumber(third.allianceId), 1) eq(D.agendas(third.id, 1)[1].name, had, "removing one while playing") eq(#c.ruleset.agendas, 9)
end)

test("rules files: the example in the guide loads", function()
    local d = domain()
    local f = assert(io.open("docs/RULES_PACKS.md")) local doc = f:read("*a") f:close()
    local from = assert(doc:find("```json", 1, true)) local text = doc:sub(from + 7, doc:find("```", from + 7, true) - 1)
    local r, ignored = d.R.read(text)
    assert(r, ignored) eq(ignored, nil) eq(r.name, "Our Ullanor Rules") eq(r.phases, 4) eq(r.presetId, "playon") eq(#r.phaseAwards, 2) eq(#r.resources, 1) eq(#r.teams, 3) eq(r.map.enabled, true) eq(r.xpBattle, 1, "the rest is standard")
end)
test("rules files: mistakes are explained, not swallowed", function()
    local d = domain()
    local function why(text) local r, reason = d.R.read(text) eq(r, nil, text) return reason end
    assert(why("") and why("  ") and why("not json"):find("JSON") and why("[1,2]") and why('{"hello":1}') and why('{"rules":5}') and why('{"campaign":{"id":"x"},"schema":2}'))
    local r, ignored = d.R.read('{"pointsWim":4,"pointsWin":"4","phases":-3,"teams":["A",""],"locations":"x","presetId":"nope","resources":[{"name":"Shards","win":1}]}')
    eq(r.pointsWin, 4) eq(r.phases, 0) eq(#r.teams, 1) eq(r.presetId, "core11") assert(ignored:find("pointsWim, resources.win", 1, true), ignored) eq(type(r.locations), "table")
    r = assert(d.R.read('{"mode":"dominatus","agendaMax":5}')) eq(#r.cards, #d.R.create("dominatus").cards)
    for _, preset in ipairs(d.R.PRESETS) do local again, odd = d.R.read(JSON.encode(d.R.create(preset.id))) eq(odd, nil, preset.id) eq(again.name, preset.name) end eq(r.agendaMax, 5)
    assert(#assert(d.R.read('{"notes":"' .. string.rep("x", 5000) .. '"}')).notes <= d.R.NOTES_LIMIT + #"…")
end)
test("rules files: a running campaign can change its rules", function()
    Driver.boot() Scenario.build(3) local S, W = require("src/core/Store"), "White"
    Driver.menu(W) local function load_() Driver.menu(W, "Rules") Driver.click(W, "Load rules") end
    load_() eq(S.campaign.ruleset.presetId, "playon", "no such tab")
    Notes.addNotebookTab({ title = "Crusade Rules", body = '{"presetId":"playon","name":"New","pointsWin":7,"oops":1}' })
    local xp = {} for id, u in pairs(S.campaign.units) do xp[id] = u.experiencePoints end
    load_() assert(Driver.has(W, "Cancel")) Driver.click(W, "Load rules")
    eq(S.campaign.ruleset.pointsWin, 7) eq(S.campaign.ruleset.name, "New") for id, v in pairs(xp) do eq(S.campaign.units[id].experiencePoints, v) end
    local before = S.campaign.ruleset
    eq((require("src/crusade/Campaign").replaceRules(require("src/rules/Ruleset").create("dominatus"))), false) eq(S.campaign.ruleset, before) t.quiet()
end)
end
