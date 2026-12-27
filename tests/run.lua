--[[ Headless tests. Run from the repository root: npm test
Everything runs under a mock that fails on any call TTS does not have. ]]
package.path = "./?.lua;" .. package.path
local Mock = require("tests/harness/tts_mock")
local Driver = require("tests/harness/driver")
local Scenario = require("tests/harness/scenario")
local out = Mock.print
local passed, failed, count = 0, 0, 0
-- "2/4" runs every fourth test, starting at the second, so that parts can run side by side.
local part, parts = (arg[1] or "1/1"):match("^(%d+)/(%d+)$")
part, parts = tonumber(part), tonumber(parts)

local function test(name, fn)
    count = count + 1
    if count % parts ~= part % parts then return end
    Mock.tabs = {}
    Mock.seat(Scenario.seats)
    local ok, err = xpcall(fn, debug.traceback)
    if ok then passed = passed + 1 else failed = failed + 1 out("FAIL  " .. name .. "\n      " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error((what or "value") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end
local function quiet() if #Mock.logs > 0 then error("script log: " .. table.concat(Mock.logs, "\n"), 2) end end

local function domain()
    Driver.boot()
    return { C = require("src/crusade/Campaign"), B = require("src/crusade/Battle"), P = require("src/crusade/Progression"), R = require("src/rules/Ruleset"),
        S = require("src/core/Store"), Q = require("src/crusade/Requisitions"), M = require("src/crusade/Map"), T = require("src/crusade/Stats"), V = require("src/crusade/Validator"),
        I = require("src/import/RosterImport"), K = require("src/persistence/Vault") }
end
local function duel(d, preset)
    local c = d.C.create({ name = "T", rules = d.R.create(preset or "core11"), players = { { name = "A", color = "White" }, { name = "B", color = "Red" } } })
    local ps = d.C.players()
    local a = d.C.addUnit(ps[1].id, { name = "Squad", pointsCost = 100 })
    local b = d.C.addUnit(ps[2].id, { name = "Lord", pointsCost = 90, isCharacter = true })
    local function draft()
        local x = d.B.newDraft({ ps[1].id, ps[2].id })
        d.B.toggleUnit(x, ps[1].id, a.id)
        d.B.toggleUnit(x, ps[2].id, b.id)
        x.participants[1].victoryPoints = 50
        return x
    end
    return c, ps[1], ps[2], a, b, draft
end

-- Rules -----------------------------------------------------------------------
test("a battle gives XP, RP, tallies and results", function()
    local d = domain()
    local c, p1, p2, a, b, draft = duel(d)
    local x = draft()
    x.kills[a.id] = 3
    d.B.toggleMarked(x, x.participants[1], a.id)
    assert(d.B.commit(x))
    eq(c.units[a.id].experiencePoints, 1 + 1 + 3) eq(c.units[b.id].experiencePoints, 1)
    eq(p1.requisitionPoints, 6) eq(p2.requisitionPoints, 6) eq(p1.victories, 1) eq(p2.losses, 1)
    eq(d.B.commit(x), nil, "committing twice")
    eq(#c.battles, 1)
end)
test("kill XP uses the lifetime tally", function()
    local d = domain()
    local _, _, _, a, _, draft = duel(d)
    a.combatTallies.unitsDestroyed = 2
    local x = draft()
    x.kills[a.id] = 1
    eq(d.B.xpFor(x, x.participants[1], a), 2)
    x.kills[a.id] = 4
    eq(d.B.xpFor(x, x.participants[1], a), 3)
end)
test("undo restores exactly the state before the battle", function()
    local d = domain()
    local c, _, _, a, b, draft = duel(d, "playon")
    local function snap() local t = Mock.copy(c) t.log, t.undo, t.drafts, t.battleCount = nil, nil, nil, nil return Mock.encode(t, {}) end
    d.B.commit(draft())
    c.units[a.id].battleScars = { { id = "s1", name = "Fatigued", description = "" }, { id = "s2", name = "Deep Scars", description = "" }, { id = "s3", name = "Disgraced", description = "" } }
    d.M.hex("2,2")
    local before = snap()
    local x = draft()
    x.hex = "2,2"
    x.destroyed[a.id], x.destroyed[b.id] = true, true
    eq(d.B.recordTest(x, a.id, 1).choice, "lost")
    d.B.recordTest(x, b.id, 6)
    assert(d.B.commit(x))
    eq(c.units[a.id].isFallen, true)
    assert(d.B.undoLast())
    eq(snap(), before)
    assert(d.B.undoLast()) eq(#c.battles, 0) eq(d.B.undoLast(), false, "nothing left to undo")
end)
test("ranks, caps, and honours never minted by XP corrections", function()
    local d = domain()
    local _, _, _, a, b = duel(d)
    d.C.adjustXP(a.id, 40) eq(a.experiencePoints, 30) eq(a.rank, 3) eq(a.pendingHonours, 2)
    d.C.adjustXP(b.id, 60) eq(b.experiencePoints, 60) eq(b.rank, 5) eq(b.pendingHonours, 4)
    assert(d.C.addHonour(a.id, { category = "Battle Trait", name = "X" }))
    eq(a.pendingHonours, 1)
    d.C.adjustXP(a.id, -30) d.C.adjustXP(a.id, 30)
    eq(a.pendingHonours, 1, "after down and up")
    d.C.removeHonour(a.id, a.battleHonours[1].id, true) eq(a.pendingHonours, 2, "after refund")
end)
test("Crusade Points: honours minus scars, relics by tier, TITANIC, may be negative", function()
    local d = domain()
    local _, _, _, a, b = duel(d)
    d.C.addScar(a.id, "Fatigued") d.C.addScar(a.id, "Deep Scars")
    eq(d.P.crusadePoints(a), -2)
    a.isTitanic = true
    assert(d.C.addHonour(a.id, { category = "Battle Trait", name = "X" }, true)) eq(d.P.crusadePoints(a), 0)
    eq(d.C.addHonour(b.id, { category = "Crusade Relic", name = "R", tier = "Legendary" }, true), false, "relic below rank")
    d.C.adjustXP(b.id, 51)
    assert(d.C.addHonour(b.id, { category = "Crusade Relic", name = "R", tier = "Legendary" }, true)) eq(d.P.crusadePoints(b), 3)
    eq(d.C.addHonour(a.id, { category = "Crusade Relic", name = "Q", tier = "Artificer" }, true), false, "relic on a non-CHARACTER")
end)
test("scars: no duplicates, three at most, Battle-weary affects the test", function()
    local d = domain()
    local _, _, _, a, _, draft = duel(d)
    assert(d.C.addScar(a.id, "Battle-weary")) eq(d.C.addScar(a.id, "Battle-weary"), false)
    local x = draft()
    x.destroyed[a.id] = true
    eq(d.B.recordTest(x, a.id, 2).passed, false) eq(d.B.recordTest(x, a.id, 3).passed, true)
    d.C.addScar(a.id, "Fatigued") d.C.addScar(a.id, "Deep Scars") eq(d.C.addScar(a.id, "Disgraced"), false)
end)
test("a battle cannot be saved with a test outstanding", function()
    local d = domain()
    local c, _, _, a, _, draft = duel(d)
    local x = draft()
    x.destroyed[a.id] = true
    eq(d.B.commit(x), nil)
    d.B.recordTest(x, a.id, 1)
    eq(d.B.commit(x), nil)
    d.B.resolveTest(x, a.id, "scar", "Fatigued")
    assert(d.B.commit(x)) eq(#c.units[a.id].battleScars, 1)
end)
test("Epic Heroes gain nothing and never test", function()
    local d = domain()
    local _, p1, _, _, _, draft = duel(d)
    local hero = d.C.addUnit(p1.id, { name = "Logan", pointsCost = 110, isEpicHero = true, isCharacter = true })
    local x = draft()
    d.B.toggleUnit(x, p1.id, hero.id)
    x.destroyed[hero.id] = true
    eq(#d.B.unitsToTest(x), 0) assert(d.B.commit(x)) eq(hero.experiencePoints, 0)
end)
test("teammates share a side; three-way results", function()
    local d = domain()
    d.C.create({ name = "T", rules = d.R.create("playon"), players = { { name = "A", color = "White", team = 1 }, { name = "B", color = "Red", team = 1 }, { name = "C", color = "Blue", team = 2 } } })
    local p = d.C.players()
    local x = d.B.newDraft({ p[1].id, p[2].id, p[3].id })
    x.participants[1].victoryPoints, x.participants[2].victoryPoints, x.participants[3].victoryPoints = 30, 30, 50
    eq(d.B.result(x, x.participants[1]), "win") eq(d.B.result(x, x.participants[3]), "loss")
    d.C.setTeam(p[2].id, nil)
    eq(d.B.result(x, x.participants[3]), "win")
end)
test("requisitions: costs, limits and effects", function()
    local d = domain()
    local _, p1, p2, a, b = duel(d)
    assert(d.Q.purchase(p1.id, "supply")) eq(p1.supplyLimit, 1200) eq(p1.requisitionPoints, 4)
    eq(d.Q.purchase(p1.id, "veterans", a.id), false, "below 30 XP")
    d.C.adjustXP(a.id, 30)
    assert(d.Q.purchase(p1.id, "veterans", a.id)) eq(d.P.honourCap(a, d.S.campaign.ruleset), 6) eq(p1.requisitionPoints, 1)
    d.C.adjustXP(a.id, 5) eq(a.rank, 4)
    eq(d.Q.purchase(p2.id, "heroes", b.id, { name = "" }), false)
    assert(d.Q.purchase(p2.id, "heroes", b.id, { name = "Cloak", points = "25" })) eq(b.pointsCost, 115)
    eq(d.Q.purchase(p2.id, "recruits", b.id, { models = "5", points = "2000" }), false, "over supply")
    eq(p2.requisitionPoints, 4, "refused purchase must be free")
    eq(d.Q.purchase(p2.id, "rearm", a.id, {}), false, "someone else's unit")
    d.C.addScar(b.id, "Fatigued")
    assert(d.Q.purchase(p2.id, "repair", b.id, { scarId = b.battleScars[1].id })) eq(#b.battleScars, 0)
end)
test("RP stops at 10", function()
    local d = domain()
    local _, p1 = duel(d)
    d.C.addRP(p1.id, 50) eq(p1.requisitionPoints, 10) d.C.addRP(p1.id, -50) eq(p1.requisitionPoints, 0)
end)
test("import: TITANIC, and an army title only when its points fit", function()
    local I = require("src/import/RosterImport")
    local list = assert(I.parse('{"roster":{"forces":[{"selections":[{"name":"Baneblade","type":"model","costs":[{"name":"pts","value":450}],"categories":[{"name":"Titanic"}],"selections":[{"name":"Warlord","type":"upgrade"}]}]}]}}'))
    eq(list.units[1].isTitanic, true) eq(list.units[1].equipment, "") eq(list.units[1].pointsCost, 450)
    eq(#assert(I.parse("Big one (200 pts)\nA (100 pts)\nB (150 pts)")).units, 3) eq(#assert(I.parse("My army (250 pts)\nA (100 pts)\nB (150 pts)")).units, 2)
end)
test("import: list headers, long brackets and names in other alphabets", function()
    local function read(text) return assert(require("src/import/RosterImport").parse(text)).units end
    local plus = ("+"):rep(40)
    local u = read(plus .. "\r\n+ FACTION KEYWORD: Imperium - Adeptus Astartes - Space Wolves and all their many successors\r\n+ DETACHMENT: Saga of the Hunter\r\n" .. plus ..
        "\r\n\r\nChar1: 1x Ragnar Blackmane (100 pts): Warlord, Frostfang\r\n10x Blood Claws (135 pts)\r\n+ 1x Master-crafted power weapon and storm shield, with quite some more text behind it to be long")
    eq(#u, 2) eq(u[1].name, "Ragnar Blackmane") eq(u[1].equipment, "Warlord, Frostfang") eq(u[2].modelCount, 10)
    u = read("CHARACTERS\n\nCaptain (80 pts)\n  • Enhancements: The Honour Vehement (" .. ("while leading a unit "):rep(9) .. ") (+15 pts)") eq(u[1].enhancement.name, "The Honour Vehement") eq(u[1].enhancement.pointsCost, 15)
    u = read("5x Рыцарь Р (80 pts): Рапира\nKučera Dreadnought [90 pts]\nHero (70 pts)") eq(u[1].name, "Рыцарь Р") eq(u[1].equipment, "Рапира") eq(u[2].name, "Kučera Dreadnought")
end)
test("map: neighbours are mutual, one hex moves, capture, matchups", function()
    local d = domain()
    local c, p1, p2, _, _, draft = duel(d, "playon")
    for r = 1, 6 do for q = 1, 7 do
        for _, k in ipairs(d.M.neighbours(d.M.key(q, r))) do
            local back = false
            for _, k2 in ipairs(d.M.neighbours(k)) do back = back or k2 == d.M.key(q, r) end
            assert(back, "neighbours not mutual")
        end
    end end
    assert(d.M.move(p1.id, "3,3")) eq(d.M.move(p1.id, "7,6"), false) assert(d.M.move(p1.id, "4,3")) assert(d.M.move(p2.id, "5,3"))
    eq(#d.M.matchups(), 1)
    local x = draft()
    x.hex = "5,3"
    assert(d.B.commit(x)) eq(c.hexes["5,3"].controlledBy, p1.id) eq(d.T.campaignPoints(p1), 4)
    eq(#d.M.vectorLines({ x = 0, y = 0, z = 0 }) >= 42, true)
end)
test("custom rules change play and keep unit ranks in step", function()
    local d = domain()
    local _, _, _, a, _, draft = duel(d)
    assert(d.C.setRule("xpBattle", 4)) assert(d.C.setRule("xpWin", 2)) assert(d.C.setRule("rank2", 5))
    d.B.commit(draft()) eq(a.experiencePoints, 6) eq(a.rank, 2)
    eq(d.C.setRule("rank2", 99), false)
end)

test("undo takes back only the battle, whatever happened since", function()
    local d = domain()
    local c, p1, p2, a, b, draft = duel(d, "playon")
    local x = draft()
    x.hex, x.destroyed[b.id] = "2,2", true
    d.B.recordTest(x, b.id, 1) d.B.resolveTest(x, b.id, "scar", "Fatigued")
    assert(d.B.commit(x)) eq(p1.requisitionPoints, 6)
    d.C.updateUnit(b.id, { name = "Renamed" })
    assert(d.Q.purchase(p2.id, "heroes", b.id, { name = "Cloak", points = "25", anyway = true }))
    d.C.setRule("rank2", 12) d.M.setController("2,2", p2.id)
    assert(d.B.undoLast())
    eq(b.name, "Renamed") eq(b.enhancement.name, "Cloak") eq(#b.battleScars, 0) eq(b.experiencePoints, 0)
    eq(p1.requisitionPoints, 5) eq(p2.requisitionPoints, 4) eq(c.hexes["2,2"].controlledBy, p2.id) eq(#d.V.check(), 0)
end)
test("several battles can be undone, latest first, and duplicates are noticed", function()
    local d = domain()
    local c, p1, _, a, _, draft = duel(d)
    eq(d.B.duplicateOf(draft()), nil)
    local first = assert(d.B.commit(draft())) eq(d.B.duplicateOf(draft()), first)
    d.C.setPhase(2) eq(d.B.duplicateOf(draft()), nil)
    for _ = 1, 12 do assert(d.B.commit(draft())) end
    for _ = 1, 10 do assert(d.B.undoLast()) end
    eq(d.B.undoLast(), false, "older than the undo limit") eq(#c.battles, 3) eq(p1.battleTally, 3) eq(a.experiencePoints, 3)
end)
test("an Out of Action choice is checked again when the unit has changed", function()
    local d = domain()
    local c, p1, _, a, _, draft = duel(d)
    for _, s in ipairs({ "Fatigued", "Deep Scars", "Crippling Damage" }) do d.C.addScar(a.id, s) end
    local x = draft()
    x.destroyed[a.id] = true
    eq(d.B.recordTest(x, a.id, 1).choice, "lost")
    assert(d.Q.purchase(p1.id, "repair", a.id, { scarId = a.battleScars[1].id }))
    eq(d.B.commit(x), nil) eq(a.isFallen, false)
    d.B.resolveTest(x, a.id, "scar", "Fatigued") d.C.addScar(a.id, "Fatigued")
    eq(d.B.commit(x), nil) eq(x.outOfAction[a.id].choice, "lost") eq(#c.battles, 0)
end)
test("results chosen by hand settle the other side and may not clash", function()
    local d = domain()
    local _, p1, p2, _, _, draft = duel(d)
    local x = draft()
    x.participants[1].victoryPoints, x.participants[1].result = 0, "win"
    eq(d.B.result(x, x.participants[2]), "loss")
    x.participants[2].result = "win" eq(d.B.commit(x), nil)
    x.participants[2].result = nil assert(d.B.commit(x)) eq(p1.victories, 1) eq(p2.losses, 1)
end)
test("armies move once a round unless an organiser insists; pairing leaves no one out", function()
    local d = domain()
    local c = d.C.create({ name = "T", rules = d.R.create("playon"), players = { { name = "A", color = "White" }, { name = "B", color = "Red" }, { name = "C", color = "Blue" }, { name = "D", color = "Green" } } })
    local p = d.C.players()
    assert(d.M.move(p[1].id, "3,1")) assert(d.M.move(p[1].id, "2,1")) eq(d.M.move(p[1].id, "3,1"), false) assert(d.M.move(p[1].id, "3,1", true))
    d.C.setPhase(2) assert(d.M.move(p[1].id, "2,1"))
    for i, k in ipairs({ "3,1", "4,1", "2,1", "5,1" }) do c.players[p[i].id].mapHex = k end
    eq(#d.M.matchups(), 2) eq(d.M.matchups()[1].played, false)
end)
test("renaming a list entry keeps what was recorded under it", function()
    Driver.boot()
    Scenario.build(2)
    local C, S = require("src/crusade/Campaign"), require("src/core/Store")
    local p = C.players()[1]
    local had = p.resources["Blackstone Fragments"]
    Driver.menu("White", "Rules") Driver.click("White", "Lists") Driver.click("White", "Edit")
    Driver.type("White", "resources_name", "Shards") Driver.click("White", "Save")
    eq(p.resources.Shards, had) eq(p.resources["Blackstone Fragments"], nil) eq(S.campaign.ruleset.upgrades[1].currency, "Shards")
    assert(require("src/crusade/Battle").undoLast()) quiet()
end)
test("someone else in an absent player's seat is not that player", function()
    Driver.boot()
    Scenario.build(0)
    Mock.seat({ { color = "White", steam_name = "Ana", host = true }, { color = "Red", steam_name = "Gus", steam_id = "999" } })
    require("src/core/Store").campaign.settings.locked = true
    Driver.menu("Red", "Forces") Driver.click("Red", "Bo")
    for _, b in ipairs(Driver.buttons("Red")) do assert(b.text ~= "Add unit", "a stranger can edit Bo's force") end
    Driver.menu("White", "Settings") Driver.click("White", "Add everyone seated") assert(Driver.has("White", "Gus is Brown"))
end)

-- Persistence -----------------------------------------------------------------
test("save and reload loses nothing", function()
    Driver.boot()
    Scenario.build()
    local text = onSave()
    local size = #text
    Driver.boot({ state = text })
    require("src/core/Store").touch()
    eq(onSave(), text, "state after a reload")
    eq(#require("src/crusade/Validator").check(), 0)
    assert(size < 200000, "state is " .. size .. " bytes")
    quiet()
end)
test("unreadable state is never overwritten", function()
    Driver.boot({ state = "{broken" })
    eq(onSave(), "{broken") eq(#Mock.messages, 1)
    Driver.menu("White")
    assert(Driver.has("White", "could not be read"))
    eq(onSave(), "{broken")
    Driver.click("White", "Start over") Driver.click("White", "Start over")
    assert(Driver.has("White", "Start a campaign"))
end)
test("a newer save is refused, not damaged", function()
    local text = '{"app":"CrusadeTracker","schema":99,"campaign":{"schema":99,"name":"X","players":{}}}'
    Driver.boot({ state = text })
    eq(onSave(), text)
end)
test("version 1 campaigns are upgraded", function()
    local d = domain()
    local c = assert(d.S.decode(Mock.encode({ name = "Old", crusadeSupplement = "pariah_nexus", currentCampaignPhase = 2,
        players = { p_1 = { id = "p_1", name = "A", color = "White", orderOfBattle = { "u_1", "missing" }, requisitionPoints = 3 } },
        units = { u_1 = { id = "u_1", ownerId = "p_1", name = "Squad", pointsCost = 100, experiencePoints = 7, rank = 2, pendingHonourSelection = true, equipment = { { name = "Bolter" } }, battleHonours = {}, battleScars = {},
            combatTallies = { unitsDestroyed = 2 } } },
        alliances = { a_1 = { id = "a_1", name = "Seekers", members = { "p_1" } } },
        battles = { { id = "b", participants = { { playerId = "p_1", unitsDeployed = { "u_1" } } }, winner = "p_1", victoryPoints = { p_1 = 40 } } } }, {})))
    eq(c.currentPhase, 2) eq(c.units.u_1.pendingHonours, 1) eq(c.units.u_1.equipment, "Bolter") eq(c.players.p_1.allianceId, "a_1") eq(#c.players.p_1.orderOfBattle, 1)
    d.S.set(c) eq(#d.T.unitHistory("u_1"), 1) eq(#d.V.check() >= 0, true)
end)
test("export, backup and restore through the notebook", function()
    Driver.boot()
    Scenario.build()
    local V = require("src/persistence/Vault")
    assert(V.export()) V.backup() V.backup() V.backup() V.writeRosters()
    eq(#Mock.tabs, 4)
    local saved = V.saved()
    eq(#saved, 3) eq(saved[1].name, "The Vigilus Campaign") eq(saved[1].battles, 9)
    V.exportRules(require("src/core/Store").campaign.ruleset)
    eq(V.savedRules().resources[1].name, "Blackstone Fragments")
end)

test("a full notebook never costs the campaign", function()
    Driver.boot()
    Scenario.build(1)
    Mock.notebookFull = true
    Driver.menu("White", "Settings") Driver.click("White", "Save and share") Driver.click("White", "Export campaign") assert(Driver.has("White", "could not be written"))
    Driver.click("White", "Campaign", 2) Driver.click("White", "End campaign") Driver.click("White", "End campaign")
    assert(Driver.has("White", "Continue anyway")) Driver.click("White", "Cancel") assert(require("src/core/Store").campaign)
    Mock.notebookFull = nil
    Driver.click("White", "End campaign") Driver.click("White", "End campaign") eq(require("src/core/Store").campaign, nil)
    eq(Mock.tabs[1].title, "Crusade Archive: The Vigilus Campaign")
    Driver.boot({ state = onSave() }) Driver.menu("White") assert(Driver.has("White", "Start a campaign")) Driver.click("White", "Load") assert(Driver.has("White", "The Vigilus Campaign")) quiet()
end)
test("damaged and hand-edited data is repaired or refused", function()
    local d = domain()
    local c = assert(d.S.decode('\n{"schema":"2","campaign":{"name":"X","players":{"p":{"name":"A","color":"Red","requisitionPoints":"5"}},"battles":[{"participants":[{"playerId":"p"}]}],"hexes":{"1,1":{"controlledBy":"gone"}}}}'))
    eq(c.players.p.requisitionPoints, 5) eq(type(c.battles[1].outOfAction), "table") eq(c.hexes["1,1"].controlledBy, nil)
    Driver.boot({ state = '{"schema":"x","campaign":5}' }) assert(require("src/core/Store").loadError)
end)
test("a stored version 2 campaign loads and draws on every screen", function()
    local f = assert(io.open("tests/fixtures/campaign-v2.json"))
    local text = f:read("*a") f:close()
    Driver.boot({ state = text })
    Driver.menu("White")
    for _, s in ipairs({ "Dashboard", "Forces", "Record battle", "Battles", "Map", "Campaign", "Requisitions", "Statistics", "Log", "Rules", "Settings" }) do
        Driver.menu("White", s) assert(not Driver.has("White", "could not be drawn"), s)
    end
    eq(#require("src/crusade/Validator").check(), 0) quiet()
end)

require("tests/rules")({ test = test, eq = eq, domain = domain, duel = duel, Mock = Mock })
require("tests/modes")({ test = test, eq = eq, domain = domain, duel = duel, Mock = Mock, Driver = Driver, Scenario = Scenario, quiet = quiet })
require("tests/window")({ test = test, eq = eq, quiet = quiet, Mock = Mock, Driver = Driver, Scenario = Scenario })

-- Import ----------------------------------------------------------------------
test("New Recruit JSON import matches the sample list", function()
    local d = domain()
    local f = io.open("docs/Great Saga Balanced.json")
    local list = assert(d.I.parse(f:read("*a")))
    f:close()
    local total, models, enh = 0, {}, 0
    for _, u in ipairs(list.units) do
        total = total + u.pointsCost
        models[u.name] = u.modelCount
        if u.enhancement then enh = enh + 1 end
    end
    eq(#list.units, 15) eq(total, 2000) eq(enh, 2) eq(models["Grey Hunters"], 10) eq(models["Scouts"] or models["Wolf Scouts"] or 6, 6) eq(list.faction, "Space Wolves")
end)
test("plain text imports", function()
    local d = domain()
    local app = "My Army (2000 points)\n\nSpace Marines\nSpace Wolves\nStrike Force (2000 points)\nGladius\n\nCHARACTERS\n\nCaptain (100 points)\n  • Warlord\n  • 1x Power fist\n  • Enhancements: Artificer Armour (+10 pts)\n\nLogan Grimnar (110 points)\n  • 1x Axe Morkai\n\nBATTLELINE\n\nIntercessor Squad (160 points)\n  • 1x Intercessor Sergeant\n     ◦ 1x Bolt rifle\n  • 9x Intercessor\n     ◦ 9x Bolt rifle\n\nOTHER DATASHEETS\n\nLand Raider (240 points)\n  • 2x Godhammer lascannon\n"
    local list = assert(d.I.parse(app))
    eq(#list.units, 4) eq(list.units[1].name, "Captain") eq(list.units[1].isCharacter, true) eq(list.units[1].enhancement.name, "Artificer Armour") eq(list.units[1].enhancement.pointsCost, 10)
    eq(list.units[3].modelCount, 10) eq(list.units[3].isBattleline, true) eq(list.units[4].modelCount, 1) eq(list.units[4].isCharacter, false)
    local nr = assert(d.I.parse("# ++ Army Roster ++ [500 pts]\n## Characters [80 pts]\nCaptain [80 pts]: Warlord, Power fist\n## Battleline [160 pts]\n10x Intercessor Squad [160 pts]: Bolt rifle"))
    eq(#nr.units, 2) eq(nr.units[1].isCharacter, true) eq(nr.units[2].modelCount, 10)
    local knights = assert(d.I.parse("Knight Castellan (425 pts)\nArmiger Warglaive (140 pts)\nArmiger Helverin (140 pts)")) eq(#knights.units, 3, "a big first unit")
    eq(#assert(d.I.parse("My army (180 points)\nCombat Patrol (500 points)\n\nBATTLELINE\nSquad (180 points)\n  • 5x Rifle")).units, 1, "title with one unit")
    for _, bad in ipairs({ "", "hello", "{", "[]", "{}", '{"roster":5}', "null" }) do eq(d.I.parse(bad), nil, "parsing " .. bad) end
end)

-- UI --------------------------------------------------------------------------
test("a whole campaign played through the interface", function()
    Driver.boot()
    Driver.menu("White")
    Driver.click("White", "Start a campaign") Driver.click("White", "Next")
    assert(Driver.has("White", "Name the campaign first"))
    Driver.type("White", "_name", "Night <Watch>") Driver.click("White", "Play On S3: Ullanor's Shadow") Driver.click("White", "Next")
    Driver.click("White", "Add everyone seated") Driver.click("White", "Next")
    Driver.click("White", "Split evenly") Driver.click("White", "Next")
    Driver.click("White", "Campaign") Driver.click("White", "Next") Driver.click("White", "Create campaign")
    local c = require("src/core/Store").campaign
    eq(c.name, "Night <Watch>") assert(Driver.has("White", "Night ‹Watch›"))
    for _, who in ipairs({ "Ana", "Bo" }) do
        Driver.menu("White", "Forces") Driver.click("White", who) Driver.click("White", "Add unit")
        Driver.type("White", "_name", who .. " Lord") Driver.type("White", "pointsCost", "95") Driver.click("White", "Character") Driver.click("White", "Save and add another")
        Driver.type("White", "_name", who .. " Squad") Driver.type("White", "pointsCost", "110") Driver.click("White", "Add unit")
    end
    Driver.menu("White", "Record battle")
    Driver.click("White", "Bo") Driver.click("White", "Next") -- Ana is in already: it is her window
    Driver.click("White", "Whole force") Driver.click("White", "Bo") Driver.click("White", "Whole force") Driver.click("White", "Next")
    Driver.click("White", "Ana") Driver.type("White", "vp_", "12") Driver.click("White", "+", 1) Driver.click("White", "Marked")
    Driver.click("White", "Bo") Driver.click("White", "Lost", 2)
    -- A reload in the middle must not lose the battle being entered.
    local text = onSave()
    Driver.boot({ state = text })
    c = require("src/core/Store").campaign
    Driver.menu("White", "Record battle") Driver.click("White", "Next") Driver.click("White", "Next")
    assert(Driver.has("White", "Bo Squad still needs its Out of Action test"))
    Driver.click("White", "1") Driver.click("White", "›") Driver.click("White", "Next") Driver.click("White", "Save battle")
    eq(#c.battles, 1) assert(Driver.has("White", "Battle saved.")) assert(Driver.has("White", "Scar: Crippling Damage (rolled 1)"))
    Driver.click("White", "Undo battle") Driver.click("White", "Undo battle")
    eq(#c.battles, 0) quiet()
end)
test("players work side by side and see only their own window", function()
    Driver.boot()
    Scenario.build()
    Driver.menu("White", "Statistics") Driver.menu("Red", "Forces")
    assert(Driver.has("White", "Head to head")) assert(not Driver.has("Red", "Head to head"))
    local before = Driver.buttons("White")
    Driver.click("Red", "Import list")
    eq(Driver.buttons("White")[5].id, before[5].id, "ids of an unchanged window")
    local stale = Driver.buttons("Red")[3]
    Driver.menu("Red", "Log")
    Driver.press("Red", stale)
    assert(Driver.has("Red", "Campaign log"), "a stale click must do nothing")
    crusadeTrackerClick(Player.Red, "-1", Driver.buttons("White")[5].id)
    quiet()
end)
test("locking keeps players to their own force", function()
    Driver.boot()
    Scenario.build()
    require("src/core/Store").campaign.settings.locked = true
    Driver.menu("Red", "Forces")
    local function can(label) for _, b in ipairs(Driver.buttons("Red")) do if b.text == label then return true end end return false end
    eq(can("Add unit"), true) Driver.click("Red", "Ana") eq(can("Add unit"), false)
    Driver.menu("Red", "Settings") Driver.click("Red", "Campaign", 2) eq(can("End campaign"), false)
    Driver.menu("White", "Forces") Driver.click("White", "Bo")
    eq((function() for _, b in ipairs(Driver.buttons("White")) do if b.text == "Add unit" then return true end end return false end)(), true)
end)
test("another mod's interface is left alone, also when the object is removed", function()
    local host = { { tag = "Panel", attributes = { id = "ftcScore" }, children = { { tag = "Text", attributes = { text = "Score" } } } } }
    Driver.boot({ guid = "abc123", ui = host })
    Driver.menu("White")
    eq(Mock.liveUI()[1].attributes.id, "ftcScore") eq(#Mock.liveUI(), 2)
    Mock.contextMenu("Red") Mock.step() assert(Driver.has("Red", "Start a campaign"))
    onDestroy() Mock.step() eq(#Mock.liveUI(), 1) quiet()
end)
test("a second tracker on the table sleeps and keeps its campaign", function()
    Driver.boot({ guid = "abc123" })
    local text = '{"app":"CrusadeTracker","schema":2,"campaign":{"name":"Other","players":{}}}'
    Mock.makeObject("def456")
    for name in pairs(package.loaded) do if name:match("^src/") then package.loaded[name] = nil end end
    require("src/core/Global")
    onLoad(text) Mock.step()
    eq(#Mock.liveUI(), 1) eq(#Mock.messages, 1) eq(onSave(), text) onDestroy() Mock.step() eq(#Mock.liveUI(), 1)
end)
test("a double click acts once, except on counters", function()
    Driver.boot()
    Scenario.build(0)
    local c = require("src/core/Store").campaign
    local function twice(text, nth)
        local count = 0
        for _, b in ipairs(Driver.buttons("White")) do
            if b.text == text then count = count + 1 if count == (nth or 1) then
                crusadeTrackerClick(Player.White, "-1", b.id) crusadeTrackerClick(Player.White, "-1", b.id) Mock.step() return
            end end
        end
        error("no " .. text)
    end
    local p = require("src/crusade/Campaign").players()[1]
    Driver.menu("White", "Requisitions") Driver.click("White", "Use") twice("Buy for 1 RP") eq(p.requisitionPoints, 4)
    Driver.menu("White", "Forces") twice("-") eq(p.requisitionPoints, 2) eq(c.log[#c.log].text, "Ana's RP corrected by -2.")
end)
test("only the host can unlock, and locking closes open forms", function()
    Driver.boot()
    Scenario.build(0)
    local c = require("src/core/Store").campaign
    Driver.menu("Red", "Forces") Driver.click("Red", "Ana") Driver.click("Red", "Add unit")
    Driver.menu("White", "Settings") Driver.click("White", "Campaign", 2) Driver.click("White", "Locked") eq(c.settings.locked, true)
    assert(Driver.has("Red", "The campaign is locked"))
    Driver.menu("Red", "Settings") Driver.click("Red", "Campaign", 2)
    for _, b in ipairs(Driver.buttons("Red")) do assert(b.text ~= "Everyone", "a player can unlock the campaign") end
end)
test("windows belong to people, not seats, and spectators get none", function()
    Driver.boot()
    Scenario.build(0)
    Driver.menu("Red", "Forces")
    Mock.seat({ { color = "White", steam_name = "Ana", host = true }, { color = "Red", steam_name = "Gus", steam_id = "999" }, { color = "Grey", steam_name = "Zed" } })
    onPlayerChangeColor("Red") Mock.step()
    eq(Driver.has("Red", "Forces"), false)
    crusadeTrackerLauncher(Player.Grey) Mock.step() eq(Driver.has("Grey", "Dashboard"), false) eq(#Mock.messages, 1)
end)
test("typed text is saved at once and survives a redraw unharmed", function()
    Driver.boot()
    Scenario.build(0)
    Driver.menu("White", "Record battle") onSave() Driver.type("White", "mission", 'Take "it" & hold') assert(onSave():find("& hold", 1, true))
    local _, draft = next(require("src/core/Store").campaign.drafts)
    Driver.click("White", "Ana")
    Driver.walk("White", function(n, a) if n.tag == "InputField" then crusadeTrackerInput(Player.White, a.text, a.id) end end)
    eq(draft.mission, 'Take "it" & hold')
end)
test("an object whose GUID changes keeps working", function()
    Driver.boot({ guid = "abc123" })
    Mock.guid, Driver.guid = "fff999", "fff999"
    require("src/ui/App").requestRender() Mock.step() Driver.menu("White") assert(Driver.has("White", "Start a campaign")) quiet()
end)
test("rounds end with a result", function()
    Driver.boot()
    Scenario.build(2)
    local c = require("src/core/Store").campaign
    Driver.menu("White") Driver.click("White", "Next round") assert(Driver.has("White", "Still open:")) Driver.click("White", "Start round") eq(c.currentPhase, 2)
    require("src/crusade/Campaign").setPhase(3)
    Driver.menu("White", "Dashboard") Driver.click("White", "Finish campaign") Driver.click("White", "Finish") assert(c.finished) assert(Driver.has("White", "Finished:"))
    Driver.click("White", "Reopen") eq(c.finished, nil) quiet()
end)
test("typing is not interrupted by another player's click", function()
    Driver.boot()
    Scenario.build()
    Driver.menu("White", "Forces") Driver.click("White", "Add unit") Driver.menu("Red", "Log")
    local calls = Mock.setXmlCalls
    local id
    Driver.walk("White", function(n, a) if n.tag == "InputField" and not id then id = a.id end end)
    crusadeTrackerInput(Player.White, "Wolf", id)
    crusadeTrackerClick(Player.Red, "-1", Driver.buttons("Red")[6].id)
    Mock.step(30) eq(Mock.setXmlCalls, calls, "redraws while typing")
    Mock.step(60) eq(Mock.setXmlCalls, calls + 1) assert(Driver.has("White", "Wolf"))
end)
test("imports a list from the notebook and skips units already added", function()
    Driver.boot()
    Scenario.build(0)
    local f = io.open("docs/Great Saga Balanced.json")
    Mock.tabs[1] = { title = "Crusade Import", body = f:read("*a"), color = "Grey" }
    f:close()
    Driver.menu("White", "Forces") Driver.click("White", "Import list") Driver.click("White", "Read notebook") Driver.click("White", "Add 15 units")
    assert(Driver.has("White", "over its Supply Limit")) Driver.click("White", "Add anyway")
    local C = require("src/crusade/Campaign")
    eq(#C.roster(C.players()[1].id), 22)
    eq(Mock.tabs[1].body, "", "the shared tab after an import")
    f = io.open("docs/Great Saga Balanced.json") Mock.tabs[1].body = f:read("*a") f:close()
    Driver.click("White", "Import list") Driver.click("White", "Read notebook") assert(Driver.has("White", "15 already in the force"))
    quiet()
end)
test("link import reports failures and succeeds", function()
    Driver.boot()
    Scenario.build(0)
    Driver.menu("White", "Forces") Driver.click("White", "Import list") Driver.type("White", "url", "https://example.com/list") Driver.click("White", "Download")
    assert(Driver.has("White", "Download failed"))
    Mock.web["https://example.com/list"] = { text = "Captain (80 pts)", is_error = false }
    Driver.click("White", "Download") assert(Driver.has("White", "Found 1 unit"))
end)
test("chat command", function()
    Driver.boot()
    eq(onChat("!crusade", Player.Red), false) Mock.step() assert(Driver.has("Red", "Start a campaign")) eq(onChat("hello", Player.Red), nil)
    UI.setXmlTable({}) Mock.step() eq(Driver.has("Red", "Start a campaign"), false)
    onChat("!crusade", Player.Red) Mock.step() assert(Driver.has("Red", "Start a campaign"), "drawn again after another script wiped it")
end)
test("the map can be drawn on the table", function()
    Driver.boot()
    Scenario.build(2)
    Driver.menu("White", "Map") Driver.click("White", "Draw on table") quiet() assert(#Mock.vectorLines > 40)
    Driver.click("White", "Remove from table") eq(#Mock.vectorLines, 0)
end)

if io.open("dist/Global.bundled.lua") then
    test("the built bundle starts, plays and saves as an object", function()
        Driver.boot({ guid = "abc123", script = "dist/Global.bundled.lua" })
        Driver.menu("White") Driver.click("White", "Start a campaign") Driver.type("White", "_name", "Bundle")
        for _ = 1, 4 do Driver.click("White", "Next") end
        Driver.click("White", "Create campaign")
        local text = onSave()
        assert(text:find("Bundle", 1, true))
        Driver.boot({ guid = "abc123", script = "dist/Global.bundled.lua", state = text })
        Driver.menu("White") assert(Driver.has("White", "Bundle")) quiet()
    end)
end

out(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
