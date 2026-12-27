--[[ The numbers and effects a campaign depends on, one by one. Loaded by run.lua. ]]
return function(t)
local test, eq, domain, duel = t.test, t.eq, t.domain, t.duel
local function trait(name) return { category = "Battle Trait", name = name } end
-- n players; teams = { 1, 1, 2 } or nil
local function table_(d, n, teams, preset)
    local seats, players = { "White", "Red", "Blue", "Green", "Yellow", "Purple", "Pink", "Orange", "Teal", "Brown" }, {}
    for i = 1, n do players[i] = { name = "P" .. i, color = seats[i], team = teams and teams[i] } end
    local c = d.C.create({ name = "T", rules = d.R.create(preset or (teams and "playon" or "core11")), players = players })
    return c, d.C.players()
end
local function fight(d, players, vp, results)
    local ids = {}
    for i, p in ipairs(players) do ids[i] = p.id end
    local x = d.B.newDraft(ids)
    for i, p in ipairs(x.participants) do p.victoryPoints, p.result = vp[i] or 0, results and results[i] or nil end
    return x
end
local function outcome(d, x)
    local r, problem = d.B.results(x)
    local list = {}
    for i, p in ipairs(x.participants) do list[i] = r[p.playerId] end
    return table.concat(list, " "), problem
end

test("default numbers are the published ones", function()
    local r = domain().R.create("core11")
    for key, value in pairs({ startingRP = 5, startingSupply = 1000, supplyIncrease = 200, maxRP = 10, rpPerBattle = 1, rpWin = 0, xpBattle = 1, xpKills = 1, killsPerXP = 3, xpMarked = 3, markedPerPlayer = 1,
        rank2 = 6, rank3 = 16, rank4 = 31, rank5 = 51, xpCap = 30, maxHonours = 3, maxHonoursElite = 6, maxScars = 3, outOfActionPass = 2,
        rpSupply = 1, rpHeroes = 1, rpHeroesMax = 3, rpVeterans = 3, rpRearm = 1, rpRepair = 1, rpRepairMax = 5, rpRecruits = 1, rpRecruitsMax = 4 }) do eq(r[key], value, key) end
end)
test("rank boundaries for CHARACTERs, squads and Legendary Veterans", function()
    local d = domain()
    local _, _, _, squad, lord = duel(d)
    local rules = d.S.campaign.ruleset
    local function rank(u, xp) u.experiencePoints = xp return d.P.rankFor(u, rules) end
    for _, r in ipairs({ { 0, 1 }, { 5, 1 }, { 6, 2 }, { 15, 2 }, { 16, 3 }, { 30, 3 }, { 31, 4 }, { 50, 4 }, { 51, 5 }, { 500, 5 } }) do
        eq(rank(lord, r[1]), r[2], "CHARACTER at " .. r[1]) eq(rank(squad, r[1]), math.min(3, r[2]), "squad at " .. r[1])
    end
    squad.hasLegendaryVeterans = true
    eq(rank(squad, 31), 4) eq(rank(squad, 51), 5)
end)
test("what each honour and scar is worth", function()
    local d = domain()
    local _, _, _, squad, lord = duel(d)
    d.C.adjustXP(lord.id, 51)
    for i, tier in ipairs({ "Artificer", "Antiquity", "Legendary" }) do
        assert(d.C.addHonour(lord.id, { category = "Crusade Relic", name = tier, tier = tier }, true)) eq(d.P.crusadePoints(lord), i)
        d.C.removeHonour(lord.id, lord.battleHonours[1].id)
    end
    assert(d.C.addHonour(squad.id, trait("X"), true)) eq(d.P.crusadePoints(squad), 1)
    squad.isTitanic = true eq(d.P.crusadePoints(squad), 2)
    lord.enhancement = { name = "Cloak", pointsCost = 10 } eq(d.P.crusadePoints(lord), 0, "an Enhancement")
    lord.isTitanic = true assert(d.C.addHonour(lord.id, { category = "Crusade Relic", name = "R", tier = "Antiquity" }, true)) eq(d.P.crusadePoints(lord), 2, "a TITANIC relic keeps its tier's value")
end)
test("relics need the rank of their tier, and one of each per force", function()
    local d = domain()
    local _, p, _, _, lord = duel(d)
    local function try(xp, tier) lord.experiencePoints = xp d.P.refreshRank(lord, d.S.campaign.ruleset) return (d.C.addHonour(lord.id, { category = "Crusade Relic", name = tier .. xp, tier = tier }, true)) end
    eq(try(30, "Antiquity"), false) eq(try(31, "Antiquity"), true) eq(try(50, "Legendary"), false) eq(try(51, "Legendary"), true)
    local other = d.C.addUnit(lord.ownerId, { name = "Second", isCharacter = true })
    eq(d.C.addHonour(other.id, { category = "Crusade Relic", name = "ANTIQUITY31", tier = "Artificer" }, true), false, "the same relic in capitals")
    eq(d.C.addHonour(d.C.addUnit(p.id, { name = "Third", isCharacter = true }).id, { category = "Crusade Relic", name = "Antiquity31", tier = "Artificer" }, true), true, "another player's force")
end)
test("honour limits, duplicates and what a unit has earned", function()
    local d = domain()
    local _, _, _, squad = duel(d)
    eq(d.C.addHonour(squad.id, trait("A")), false, "an honour not earned")
    assert(d.C.addHonour(squad.id, trait("A"), true)) eq(d.C.addHonour(squad.id, trait("a"), true), false, "same trait")
    assert(d.C.addHonour(squad.id, { category = "Weapon Modification", weapon = "Gun", name = "B & C" }, true))
    eq(d.C.addHonour(squad.id, { category = "Weapon Modification", weapon = "gun", name = "D & E" }, true), false, "same weapon")
    assert(d.C.addHonour(squad.id, trait("B"), true)) eq(d.C.addHonour(squad.id, trait("C"), true), false, "a fourth")
    squad.hasLegendaryVeterans = true
    for _, n in ipairs({ "C", "D", "E" }) do assert(d.C.addHonour(squad.id, trait(n), true)) end
    eq(d.C.addHonour(squad.id, trait("F"), true), false, "a seventh")
end)
test("an honour lost for good is not picked again; one picked by mistake is", function()
    local d = domain()
    local _, _, _, squad = duel(d)
    d.C.adjustXP(squad.id, 6)
    assert(d.C.addHonour(squad.id, trait("A"))) d.C.removeHonour(squad.id, squad.battleHonours[1].id) eq(squad.pendingHonours, 0)
    assert(d.C.addHonour(squad.id, trait("B"), true)) d.C.removeHonour(squad.id, squad.battleHonours[1].id, true) eq(squad.pendingHonours, 0, "a bonus is never refunded")
end)
test("scars block what they should", function()
    local d = domain()
    local _, p1, p2, squad, lord = duel(d)
    local rules = d.S.campaign.ruleset
    for name, blocks in pairs({ ["Disgraced"] = true, ["Mark of Shame"] = true, ["Fatigued"] = false, ["Deep Scars"] = false, ["Crippling Damage"] = false, ["Battle-weary"] = false }) do
        lord.battleScars = {} assert(d.C.addScar(lord.id, name))
        eq((d.P.canTakeEnhancement(lord, rules)), not blocks, name .. " and Enhancements")
        eq(d.P.outOfActionModifier(lord, rules), name == "Battle-weary" and -1 or 0, name .. " and the test")
    end
    lord.battleScars = {} d.C.addScar(lord.id, "Disgraced") eq(d.P.canBeMarked(lord, rules), false)
    local hero = d.C.addUnit(p2.id, { name = "Epic", isEpicHero = true }) eq(d.C.addScar(hero.id, "Fatigued"), false) eq((d.P.canTakeEnhancement(hero, rules)), false)
    eq((d.P.canTakeEnhancement(squad, rules)), true, "an Upgrade on a squad") squad.enhancement = { name = "X", pointsCost = 5 } eq((d.P.canTakeEnhancement(squad, rules)), false, "a second one")
    eq(#d.V.check(), 0)
end)
test("requisition prices rise with honours and Enhancements, up to their caps", function()
    local d = domain()
    local _, p1, _, squad = duel(d)
    local rules = d.S.campaign.ruleset
    local function price(id, unit) return d.Q.get(id).cost(p1, unit, rules) end
    local repair, recruits = { [0] = 1, 2, 3, 4, 5, 5 }, { [0] = 1, 2, 2, 3, 3, 4, 4, 4 }
    for n = 0, 7 do
        squad.battleHonours = {}
        for i = 1, n do squad.battleHonours[i] = { id = "h" .. i, category = "Battle Trait", name = "T" .. i } end
        eq(price("repair", squad), repair[n] or 5, "repair at " .. n) eq(price("recruits", squad), recruits[n], "recruits at " .. n)
    end
    for n, cost in ipairs({ 1, 2, 3, 3 }) do eq(price("heroes", squad), cost) d.C.addUnit(p1.id, { name = "C" .. n }).enhancement = { name = "E", pointsCost = 0 } end
    eq(d.Q.priceRange(d.Q.get("repair"), rules), "1-5 RP") rules.rpRepair, rules.rpRepairMax = 2, 3 eq(price("repair", squad), 3, "a house price") eq(d.Q.priceRange(d.Q.get("repair"), rules), "2-3 RP")
end)
test("Renowned Heroes takes the place of a rank-up honour", function()
    local d = domain()
    local _, p1, p2, squad, lord, draft = duel(d)
    assert(d.B.commit(draft()))
    eq(d.Q.purchase(p2.id, "heroes", lord.id, { name = "Cloak" }), false, "no rank gained") eq(p2.requisitionPoints, 6)
    d.C.adjustXP(lord.id, 5) eq(lord.pendingHonours, 1)
    assert(d.Q.purchase(p2.id, "heroes", lord.id, { name = "Cloak", points = "20" })) eq(lord.pendingHonours, 0) eq(lord.pointsCost, 110)
    d.C.removeEnhancement(lord.id) eq(lord.pointsCost, 90)
    assert(d.Q.purchase(p1.id, "heroes", squad.id, { name = "Upgrade", anyway = true })) eq(#d.V.check(), 0)
end)
test("requisitions refuse what the rules do not allow", function()
    local d = domain()
    local _, p1, p2, squad, lord = duel(d)
    eq(d.Q.purchase(p2.id, "veterans", lord.id), false, "a CHARACTER") d.C.adjustXP(squad.id, 29) eq(d.Q.purchase(p1.id, "veterans", squad.id), false, "29 XP")
    d.C.adjustXP(squad.id, 1) assert(d.Q.purchase(p1.id, "veterans", squad.id)) d.C.addRP(p1.id, 10) eq(d.Q.purchase(p1.id, "veterans", squad.id), false, "twice")
    eq(d.Q.purchase(p1.id, "recruits", squad.id, { models = "1", points = "100" }), false, "no more models")
    eq(d.Q.purchase(p1.id, "recruits", squad.id, { models = "5", points = "1001" }), false, "1 point over") assert(d.Q.purchase(p1.id, "recruits", squad.id, { models = "5", points = "1000" })) eq(squad.modelCount, 5) eq(squad.pointsCost, 1000)
    d.C.addRP(p1.id, -50) eq(d.Q.purchase(p1.id, "supply"), false, "no RP") d.C.addRP(p1.id, 1) assert(d.Q.purchase(p1.id, "supply"), "exactly enough RP")
    d.C.killUnit(squad.id) d.C.addRP(p1.id, 5) eq(d.Q.purchase(p1.id, "rearm", squad.id, {}), false, "a fallen unit")
end)
test("upgrades are paid from the right purse and can be given back", function()
    local d = domain()
    local c, p = duel(d)
    c.ruleset.resources = { { name = "Gold", start = 4, perBattle = 0, perWin = 0 } } d.C.syncResources() eq(p.resources.Gold, 4)
    assert(d.Q.purchaseUpgrade(p.id, { name = "Fort", cost = 3, currency = "gold" })) eq(p.resources.Gold, 1) eq(p.requisitionPoints, 5)
    eq(d.Q.purchaseUpgrade(p.id, { name = "Fort", cost = 3, currency = "Gold" }), false) eq(d.Q.purchaseUpgrade(p.id, { name = "Typo", cost = 1, currency = "Glod" }), false)
    assert(d.Q.returnUpgrade(p.id, "Fort")) eq(p.resources.Gold, 4) eq(#p.upgrades, 0)
    assert(d.Q.purchaseUpgrade(p.id, { name = "Spy", cost = 2, currency = "rp" })) eq(p.requisitionPoints, 3) assert(d.Q.returnUpgrade(p.id, "Spy")) eq(p.requisitionPoints, 5) eq(d.Q.returnUpgrade(p.id, "Spy"), false)
end)

test("a battle writes every record, and undo takes every one back", function()
    local d = domain()
    local c, p1, p2, squad, lord = duel(d, "playon")
    local r = c.ruleset
    r.resources = { { name = "Gold", start = 0, perBattle = 1, perWin = 2 } } d.C.syncResources()
    r.rpWin, r.xpSurvive, r.xpWin = 1, 1, 2
    d.C.adjustXP(lord.id, 16) assert(d.C.addHonour(lord.id, trait("First"))) assert(d.C.addHonour(lord.id, trait("Second")))
    d.M.setController("2,2", p2.id)
    local function snap() local copy = t.Mock.copy(c) copy.log, copy.drafts, copy.battleCount, copy.battles = nil, nil, nil, nil return t.Mock.encode(copy, {}) end
    local before = snap()
    local x = d.B.newDraft({ p1.id, p2.id }, "2,2")
    d.B.toggleUnit(x, p1.id, squad.id) d.B.toggleUnit(x, p2.id, lord.id)
    x.participants[1].victoryPoints, x.participants[2].victoryPoints, x.participants[2].agendas = 70, 30, "Hold"
    x.kills[squad.id], x.bonusXP[squad.id], x.destroyed[lord.id], x.mission, x.notes = 4, 2, true, "Raid", "Close"
    d.B.toggleMarked(x, x.participants[1], squad.id)
    d.B.recordTest(x, lord.id, 1) d.B.resolveTest(x, lord.id, "blow", lord.battleHonours[1].id)
    local promised = d.B.rewards(x, x.participants[1])
    local b = assert(d.B.commit(x))
    -- 1 battle + 1 kills + 3 marked + 2 bonus + 1 survived + 2 win
    eq(squad.experiencePoints, 10) eq(b.xp[squad.id], 10) eq(squad.rank, 2) eq(squad.pendingHonours, 1)
    eq(squad.combatTallies.unitsDestroyed, 4) eq(squad.combatTallies.battlesParticipated, 1) eq(squad.combatTallies.timesDestroyed, 0)
    eq(lord.combatTallies.timesDestroyed, 1) eq(lord.experiencePoints, 17) eq(#lord.battleHonours, 1) eq(lord.battleHonours[1].name, "Second")
    eq(p1.requisitionPoints, 7) eq(p2.requisitionPoints, 6) eq(p1.resources.Gold, 3) eq(p2.resources.Gold, 1) eq(p1.campaignPoints, 3) eq(p2.campaignPoints, 0)
    eq(promised.rp, 2) eq(promised.resources.Gold, 3) eq(promised.campaignPoints, 3)
    eq(p1.victories, 1) eq(p2.losses, 1) eq(p1.battleTally, 1) eq(p2.battleTally, 1) eq(c.hexes["2,2"].controlledBy, p1.id) eq(b.captured, p1.id)
    eq(b.kills[squad.id], 4) eq(b.marked[squad.id], true) eq(b.destroyed[lord.id], true) eq(b.outOfAction[lord.id].outcome, "Lost First") eq(b.mission, "Raid") eq(b.notes, "Close") eq(b.participants[2].agendas, "Hold") eq(b.participants[1].victoryPoints, 70) eq(b.number, 1)
    assert(d.B.undoLast()) eq(snap(), before) eq(d.B.commit(d.B.newDraft({ p1.id })), nil)
end)
test("rewards shown before saving stop at the caps", function()
    local d = domain()
    local _, p1, _, squad, _, draft = duel(d)
    d.C.addRP(p1.id, 5) d.C.adjustXP(squad.id, 29)
    local x = draft() x.bonusXP[squad.id] = 5
    eq(d.B.rewards(x, x.participants[1]).rp, 0) eq((d.B.xpFor(x, x.participants[1], squad)), 1)
    assert(d.B.commit(x)) eq(p1.requisitionPoints, 10) eq(squad.experiencePoints, 30)
end)
test("results in games with three sides or teams", function()
    local d = domain()
    local _, p = table_(d, 3)
    for _, case in ipairs({ { { 10, 20, 90 }, {}, "loss loss win" }, { { 50, 50, 10 }, {}, "draw draw loss" }, { { 5, 5, 5 }, {}, "draw draw draw" },
        { { 10, 20, 90 }, { nil, nil, "loss" }, "loss win loss" }, { { 20, 20, 90 }, { nil, nil, "loss" }, "draw draw loss" }, { { 0, 9, 9 }, { "win" }, "win loss loss" },
        { { 10, 20, 90 }, { "loss", nil, "loss" }, "loss win loss" }, { { 9, 9, 9 }, { "draw", "draw", "loss" }, "draw draw loss" } }) do
        local text, problem = outcome(d, fight(d, p, case[1], case[2])) eq(text, case[3]) eq(problem, nil)
    end
    for _, bad in ipairs({ { "loss", "loss", "loss" }, { "win", "win" }, { "win", "draw", "draw" }, { "draw", "loss", "loss" } }) do assert(select(2, outcome(d, fight(d, p, {}, bad))), table.concat(bad, " ")) end
    _, p = table_(d, 2)
    assert(select(2, outcome(d, fight(d, p, {}, { "loss", "loss" })))) assert(select(2, outcome(d, fight(d, p, {}, { "draw", "loss" })))) eq((outcome(d, fight(d, p, { 9, 1 }, { "loss" }))), "loss win")
    _, p = table_(d, 4, { 1, 1, 2, 2 })
    eq((outcome(d, fight(d, p, { 30, 30, 50, 5 }))), "win win loss loss") eq((outcome(d, fight(d, p, { 0, 0, 50, 5 }, { "win" }))), "win win loss loss")
    assert(select(2, outcome(d, fight(d, p, {}, { "win", "loss" }))), "allies with different results")
end)
test("teammates can play each other", function()
    local d = domain()
    local c, p = table_(d, 3, { 1, 1, 2 })
    eq((outcome(d, fight(d, { p[1], p[2] }, { 10, 80 }))), "loss win") eq((outcome(d, fight(d, { p[1], p[2] }, { 10, 80 }, { "win" }))), "win loss")
    for i = 1, 2 do d.C.addUnit(p[i].id, { name = "U" }) end
    local x = fight(d, { p[1], p[2] }, { 10, 80 })
    for i = 1, 2 do d.B.toggleUnit(x, p[i].id, p[i].orderOfBattle[1]) end
    local b = assert(d.B.commit(x)) eq(d.B.headline(b), "Battle 1: P2 beats P1") eq(p[2].campaignPoints, c.ruleset.pointsWin) eq(p[1].campaignPoints, c.ruleset.pointsLoss)
    eq(select(2, d.T.headToHead(p[1].id, p[2].id)), 1)
end)
test("allies share the headline and are not each other's opponents", function()
    local d = domain()
    local _, p = table_(d, 4, { 1, 2, 1, 2 })
    local x = fight(d, p, { 5, 5, 5, 5 })
    for i = 1, 4 do d.B.toggleUnit(x, p[i].id, d.C.addUnit(p[i].id, { name = "U" }).id) end
    eq(d.B.headline(assert(d.B.commit(x))), "Battle 1: P1 and P3 vs P2 and P4 - Draw")
    eq(select(3, d.T.headToHead(p[1].id, p[3].id)), 0) eq(select(3, d.T.headToHead(p[1].id, p[2].id)), 1)
end)
test("cards changed while a battle is entered cannot break it", function()
    local d = domain()
    local c, p1, _, squad, _, draft = duel(d)
    local x = draft()
    x.destroyed[squad.id] = true
    d.B.toggleMarked(x, x.participants[1], squad.id)
    d.B.recordTest(x, squad.id, 1) d.B.resolveTest(x, squad.id, "scar", "Fatigued")
    d.C.updateUnit(squad.id, { canGainXP = false })
    assert(d.B.commit(x)) eq(#c.battles, 1) eq(#squad.battleScars, 0) eq(squad.experiencePoints, 0) eq(squad.isFallen, false) eq(squad.combatTallies.battlesParticipated, 1)
    d.C.updateUnit(squad.id, { canGainXP = true })
    x = draft() d.B.toggleMarked(x, x.participants[1], squad.id) d.C.addScar(squad.id, "Disgraced")
    assert(d.B.commit(x)) eq(squad.experiencePoints, 1, "a mark that no longer counts")
    -- A refused save leaves everything alone, and can be tried again.
    x = draft() x.participants[1].result, x.participants[2].result = "loss", "loss"
    eq(d.B.commit(x), nil) eq(p1.battleTally, 2) x.participants[1].result = nil assert(d.B.commit(x))
end)
test("a unit is not destroyed while an earlier honour waits to be picked", function()
    local d = domain()
    local _, _, _, squad, _, draft = duel(d)
    d.C.adjustXP(squad.id, 6)
    for _, s in ipairs({ "Fatigued", "Deep Scars", "Disgraced" }) do d.C.addScar(squad.id, s) end
    local x = draft() x.destroyed[squad.id] = true
    d.B.recordTest(x, squad.id, 1) eq(d.B.commit(x), nil)
    assert(d.C.addHonour(squad.id, trait("Saved"))) eq(d.B.commit(x), nil, "the choice has changed")
    d.B.resolveTest(x, squad.id, "scar", "Fatigued") eq(d.B.commit(x), nil, "a fourth scar")
    d.B.resolveTest(x, squad.id, "blow", squad.battleHonours[1].id) assert(d.B.commit(x)) eq(squad.isFallen, false) eq(#squad.battleHonours, 0)
end)
test("Marked for Greatness limits", function()
    local d = domain()
    local c, p1, _, squad, _, draft = duel(d)
    local two = d.C.addUnit(p1.id, { name = "Two" })
    local x = draft() d.B.toggleUnit(x, p1.id, two.id)
    local part = x.participants[1]
    d.B.toggleMarked(x, part, squad.id) d.B.toggleMarked(x, part, two.id) eq((x.marked[squad.id] and 1 or 0) + (x.marked[two.id] and 1 or 0), 1)
    c.ruleset.markedPerPlayer = 0 d.B.validate(x, 3) eq(next(x.marked), nil)
end)
test("capturing a hex", function()
    local d = domain()
    local c, p = table_(d, 4, { 1, 1, 2, 2 })
    local function captor(hex, results) local x = fight(d, p, {}, results or { "win" }) x.hex = hex local w = d.B.captor(x) return w and w.name end
    p[2].mapHex = "3,3" eq(captor("3,3"), "P2", "the winner standing there") eq(captor("2,2"), "P1")
    d.M.setController("2,2", p[2].id) eq(captor("2,2"), nil, "an ally holds it already") d.M.setController("2,2", p[3].id) eq(captor("2,2"), "P1") eq(captor("2,2", { "draw" }), nil)
    c.ruleset.captureOnWin = 0 eq(captor("2,2"), nil)
end)
test("undo, correct and save again keeps the battle's place", function()
    local d = domain()
    local c, p1, _, squad, _, draft = duel(d)
    local x = draft() x.notes = "First" local b = assert(d.B.commit(x)) b.date = 1000
    d.C.setPhase(2)
    local again = assert(d.B.reopen()) eq(#c.battles, 0) eq(squad.experiencePoints, 0) eq(again.notes, "First") eq(#again.participants[1].units, 1)
    again.kills[squad.id] = 3 local b2 = assert(d.B.commit(again)) eq(b2.phase, 1) eq(b2.date, 1000) eq(b2.number, 1) eq(squad.experiencePoints, 2) eq(p1.battleTally, 1)
    assert(d.S.decode(onSave()))
end)
test("correcting a battle does not pay spent rewards twice", function()
    local d = domain()
    local c, p1, _, _, _, draft = duel(d)
    c.ruleset.resources = { { name = "Glory", start = 0, perBattle = 2, perWin = 0 } } d.C.syncResources() c.ruleset.pointsWin, c.ruleset.pointsLoss, c.ruleset.pointsDraw = 3, 3, 3
    d.C.addRP(p1.id, -99) assert(d.B.commit(draft())) eq(p1.requisitionPoints, 1) eq(p1.resources.Glory, 2)
    d.C.addRP(p1.id, -1) d.C.addResource(p1.id, "Glory", -2) d.C.addCampaignPoints(p1.id, -2)
    for _ = 1, 2 do -- corrected twice: still paid once
        local again = assert(d.B.reopen()) eq(d.B.rewards(again, again.participants[1]).rp, 0)
        assert(d.B.commit(again)) eq(p1.requisitionPoints, 0) eq(p1.resources.Glory, 0) eq(p1.campaignPoints, 1) assert(d.S.decode(onSave()))
    end
    d.C.addRP(p1.id, 10) assert(d.B.undoLast()) assert(d.B.commit(draft())) eq(p1.requisitionPoints, 10) d.C.addRP(p1.id, -8)
    local again = assert(d.B.reopen()) eq(p1.requisitionPoints, 2) assert(d.B.commit(again)) eq(p1.requisitionPoints, 2)
end)
test("only the battle that was asked about is undone", function()
    local d = domain()
    local c, _, _, _, _, draft = duel(d)
    local one, two = assert(d.B.commit(draft())), nil
    local x = draft() x.participants[1].victoryPoints = 7 two = assert(d.B.commit(x))
    eq(d.B.undoLast(one.id), false) eq(d.B.reopen(one.id), nil) eq(#c.battles, 2) eq(d.B.undoLast(two.id), true) eq(d.B.undoLast(two.id), false) eq(#c.battles, 1)
end)
test("giving an upgrade back says what really came back", function()
    local d = domain()
    local c, p1 = duel(d)
    c.ruleset.upgrades = { { name = "Forge", cost = 3, currency = "RP", description = "" } }
    local Q = require("src/crusade/Requisitions") assert(Q.purchaseUpgrade(p1.id, c.ruleset.upgrades[1])) d.C.addRP(p1.id, 99) d.C.addRP(p1.id, -1)
    local ok, message = Q.returnUpgrade(p1.id, "Forge") eq(ok, true) assert(message:find("1 RP returned", 1, true), message) eq(p1.requisitionPoints, 10)
end)
test("cards that may not gain XP never do", function()
    local d = domain()
    local c, p1, _, squad, lord, draft = duel(d)
    for _, f in ipairs({ "isSwarm", "isFortification", "isEpicHero" }) do
        local u = d.C.addUnit(p1.id, { name = f, [f] = true }) eq(u.canGainXP, false, f)
    end
    d.C.updateUnit(lord.id, { isEpicHero = true }) eq(lord.canGainXP, false)
    local x = draft() x.destroyed[lord.id] = true eq(#d.B.unitsToTest(x), 0) assert(d.B.commit(x)) eq(lord.experiencePoints, 0) eq(squad.experiencePoints, 1)
end)
test("totals above a lowered limit are kept, and may only go down", function()
    local d = domain()
    local c, p1, _, squad, _, draft = duel(d)
    d.C.addRP(p1.id, 5) squad.experiencePoints = 30 c.ruleset.maxRP, c.ruleset.xpCap = 4, 20
    assert(d.B.commit(draft())) eq(p1.requisitionPoints, 10) eq(squad.experiencePoints, 30)
    p1.supplyLimit = 50 eq(d.C.overSupply(p1.id, 0), 50) assert(d.C.updateUnit(squad.id, { pointsCost = 90 })) eq(squad.pointsCost, 90)
    local text = table.concat(require("src/crusade/Validator").check(), " ") assert(text:find("over their Supply Limit", 1, true) and text:find("more than 4 RP", 1, true), text)
end)
test("the winner standing on the hex takes it", function()
    local d = domain()
    local c, ps = table_(d, 3, { 1, 1, 2 }) for _, order in ipairs({ { 1, 2, 3 }, { 2, 1, 3 } }) do
        local x = fight(d, { ps[order[1]], ps[order[2]], ps[3] }, { 5, 5, 0 }) x.hex = "3,3" ps[1].mapHex, ps[2].mapHex = "1,1", "3,3" eq(d.B.captor(x), ps[2])
    end
end)
test("a renamed resource is still taken back by undo", function()
    local d = domain()
    local c, p1, _, _, _, draft = duel(d)
    c.ruleset.resources = { { name = "Glory", start = 0, perBattle = 2, perWin = 0 } } d.C.syncResources() assert(d.B.commit(draft())) eq(p1.resources.Glory, 2)
    local entry = { name = "Fame", start = 0, perBattle = 2, perWin = 0 } c.ruleset.resources[1] = entry d.C.renameListEntry("resources", "Glory", entry) eq(p1.resources.Fame, 2)
    assert(d.B.undoLast()) eq(p1.resources.Fame, 0)
end)
test("half-entered battles follow what happens to units and the map", function()
    local d = domain()
    local c, ps = table_(d, 2, { 1, 2 }) local u = d.C.addUnit(ps[1].id, { name = "U" })
    local x = d.B.newDraft({ ps[1].id, ps[2].id }) d.B.toggleUnit(x, ps[1].id, u.id) x.hex = "99,99" x.kills[u.id] = 2 d.C.killUnit(u.id)
    d.B.prune(x) eq(#x.participants[1].units, 0) eq(x.hex, nil) eq(x.kills[u.id], nil)
end)
test("a modifier that changes after the roll counts", function()
    local d = domain()
    local _, _, _, squad, _, draft = duel(d)
    local x = draft() x.destroyed[squad.id] = true eq(d.B.recordTest(x, squad.id, 2).passed, true) d.C.addScar(squad.id, "Battle-weary") eq(d.B.commit(x), nil) eq(x.outOfAction[squad.id].passed, false)
end)
test("undo: only the latest, says who had spent, and forgets players who left", function()
    local d = domain()
    local c, p1, p2, _, _, draft = duel(d, "playon") d.C.setTeam(p1.id, d.C.teams()[1].id) d.C.setTeam(p2.id, d.C.teams()[2].id)
    d.M.setController("3,3", p2.id)
    local x = draft() x.hex = "3,3" local one = assert(d.B.commit(x)) eq(one.captured, p1.id) eq(d.B.canUndo(one), true)
    c.hexes["3,3"].controlledBy = p1.id d.C.addRP(p1.id, -99) local id = p2.id d.C.removePlayer(id)
    local ok, message = d.B.undoLast() eq(ok, true) eq(d.M.peek("3,3").controlledBy, nil) assert(message:find("A had already spent", 1, true), message)
    c, p1, p2, _, _, draft = duel(d) one = assert(d.B.commit(draft())) x = draft() x.participants[1].victoryPoints = 9 local two = assert(d.B.commit(x)) eq(d.B.canUndo(one), false) eq(d.B.canUndo(two), true)
end)
test("Renowned Heroes before a battle is for the first CHARACTER only", function()
    local d = domain()
    local _, _, p2, squad, lord = duel(d)
    local early = require("src/crusade/Requisitions").get("heroes").early
    eq(early(p2, lord), nil) assert(early(p2, squad)) lord.enhancement = { name = "E", pointsCost = 0 }
    assert(early(p2, d.C.addUnit(p2.id, { name = "Second", isCharacter = true })))
end)
test("the campaign check finds a relic above its bearer's rank", function()
    local d = domain()
    local _, _, _, _, lord = duel(d)
    table.insert(lord.battleHonours, { id = "h", category = "Crusade Relic", name = "R", tier = require("src/rules/Library").RELIC_TIERS[3].name })
    assert(table.concat(require("src/crusade/Validator").check(), " "):find("below the rank", 1, true))
end)
test("undo names what no longer fits", function()
    local d = domain()
    local _, p1, _, squad, _, draft = duel(d)
    for _, n in ipairs({ "A", "B", "C" }) do d.C.addHonour(squad.id, trait(n), true) end
    local x = draft() x.destroyed[squad.id] = true d.B.recordTest(x, squad.id, 1) d.B.resolveTest(x, squad.id, "blow", squad.battleHonours[1].id) assert(d.B.commit(x))
    d.C.addHonour(squad.id, trait("D"), true)
    local ok, message = d.B.undoLast() eq(ok, true) eq(#squad.battleHonours, 4) assert(message:find("Check this", 1, true), message)
    for _, h in ipairs({ unpack(squad.battleHonours) }) do d.C.removeHonour(squad.id, h.id) end
    for _, s in ipairs({ "Fatigued", "Deep Scars", "Disgraced" }) do d.C.addScar(squad.id, s) end
    x = draft() x.destroyed[squad.id] = true eq(d.B.recordTest(x, squad.id, 1).choice, "lost") assert(d.B.commit(x)) eq(squad.isFallen, true)
    d.C.addUnit(p1.id, { name = "Squad" }) assert(d.B.undoLast()) eq(squad.isFallen, false) eq(squad.name, "Squad 2")
end)
test("the last army can be brought again", function()
    local d = domain()
    local _, p1, _, squad, _, draft = duel(d)
    local x = d.B.newDraft({ p1.id }) eq(d.B.repeatArmy(x, p1.id), false)
    assert(d.B.commit(draft())) local two = d.C.addUnit(p1.id, { name = "Two" }) d.B.toggleUnit(x, p1.id, two.id)
    eq(d.B.repeatArmy(x, p1.id), true) eq(#x.participants[1].units, 1) eq(x.participants[1].units[1], squad.id)
end)
test("a finished campaign takes no more battles", function()
    local d = domain()
    local c, _, _, _, _, draft = duel(d)
    d.C.finish("A wins") eq(d.B.commit(draft()), nil) d.C.finish(nil) assert(d.B.commit(draft())) eq(c.finished, nil)
end)

test("removing players and teams leaves nothing behind", function()
    local d = domain()
    local c, p = table_(d, 3, { 1, 2, 2 })
    local u = d.C.addUnit(p[1].id, { name = "U" })
    d.M.setController("2,2", p[1].id) d.C.removePlayer(p[1].id) eq(c.units[u.id], nil) eq(c.hexes["2,2"].controlledBy, nil) eq(c.players[p[1].id], nil)
    local team = p[2].allianceId d.C.addSite("Fort") c.sites[1].controlledBy = team
    assert(d.C.renameTeam(team, "Reds")) eq(c.alliances[team].name, "Reds") eq(d.C.renameTeam(team, " "), false)
    d.K.exportRules(c.ruleset) local names = table.concat(d.K.savedRules().teams, ",") assert(names:find("Reds", 1, true), names)
    d.C.removeTeam(team) eq(p[2].allianceId, nil) eq(p[3].allianceId, nil) eq(c.sites[1].controlledBy, nil)
end)
test("names and colours stay unique", function()
    local d = domain()
    local _, p1, p2, squad = duel(d)
    eq(d.C.addUnit(p1.id, { name = "squad" }).name, "squad 2") eq(d.C.addUnit(p1.id, { name = "Squad" }).name, "Squad 3") eq(d.C.addUnit(p2.id, { name = "Squad" }).name, "Squad")
    eq(d.C.updateUnit(squad.id, { name = "SQUAD 2" }), false) assert(d.C.updateUnit(squad.id, { name = "Squad" }))
    eq(d.C.addPlayer({ name = "X", color = "Red" }), nil) eq(d.C.updatePlayer(p1.id, { color = "Red" }), false) eq(d.C.updatePlayer(p1.id, { name = "" }), false)
end)
test("a force belongs to a person, whatever seat they take", function()
    local d = domain()
    local _, p1, p2 = duel(d)
    p1.steamId, p2.steamId = "1", "2"
    eq(d.C.playerForSeat("Blue", "2"), p2) eq(d.C.playerForSeat("White", "2"), p2) eq(d.C.playerForSeat("White", "3"), nil)
    eq(d.C.updatePlayer(p2.id, { steamId = "1" }), false, "someone else's account") assert(d.C.updatePlayer(p2.id, { color = "Green" })) eq(p2.steamId, "2")
    p2.steamId = "1" eq(d.C.playerForSeat("Green", "1"), p2, "hotseat") eq(d.C.playerForSeat("White", "1"), p1, "hotseat")
end)
test("units retire, return, and keep their card", function()
    local d = domain()
    local _, p1, _, squad = duel(d)
    d.C.killUnit(squad.id, true) eq(#d.C.roster(p1.id), 0) eq(squad.isRetired, true)
    d.C.returnUnit(squad.id) eq(#d.C.roster(p1.id), 1) eq(squad.isFallen, false) eq(squad.isRetired, nil) eq(d.C.overSupply(p1.id, 900), 0) eq(d.C.overSupply(p1.id, 901), 1)
end)
test("a corrected kill tally says when XP may be owed", function()
    local d = domain()
    local _, _, _, squad = duel(d)
    eq(d.C.adjustTally(squad.id, "unitsDestroyed", 2), nil) assert(d.C.adjustTally(squad.id, "unitsDestroyed", 1)) eq(squad.experiencePoints, 0) d.C.adjustTally(squad.id, "unitsDestroyed", -9) eq(squad.combatTallies.unitsDestroyed, 0)
end)
test("rules stay within limits, also in edited files", function()
    local d = domain()
    local c, _, _, squad = duel(d, "playon")
    local r = c.ruleset
    assert(d.C.setRule("killsPerXP", 0)) assert(r.killsPerXP >= 1) eq(d.C.setRule("rank3", 6), false, "not above the rank before it")
    d.C.setPhase(3) eq(d.C.setRule("phases", 2), false) assert(d.C.setRule("phases", 0)) assert(d.C.setRule("phases", 3)) d.C.setPhase(9) eq(c.currentPhase, 3)
    d.C.adjustXP(squad.id, 6) eq(squad.rank, 2) assert(d.C.setRule("rank2", 8)) eq(squad.rank, 1)
    r.killsPerXP, r.resources, r.upgrades = 0, { { name = "Gold", perBattle = "lots", perWin = "2" }, "junk", { start = 3 } }, { { name = "Fort", cost = "3", currency = 5 } }
    d.R.complete(r) eq(r.killsPerXP, 1) eq(#r.resources, 1) eq(r.resources[1].perBattle, 0) eq(r.resources[1].perWin, 2) eq(r.upgrades[1].cost, 3) eq(r.upgrades[1].currency, "5")
    for _ = 1, 450 do d.C.log("rules", "x") end eq(#c.log <= 400, true)
end)

test("map neighbours, teams and switches", function()
    local d = domain()
    local c, p = table_(d, 4, { 1, 1, 2, 2 })
    local function around(k) local list = d.M.neighbours(k) table.sort(list) return table.concat(list, " ") end
    eq(around("3,3"), "2,2 2,3 2,4 3,2 3,4 4,3") eq(around("3,4"), "2,4 3,3 3,5 4,3 4,4 4,5") eq(#d.M.neighbours("1,1") < 6, true)
    for i, k in ipairs({ "3,3", "3,3", "3,3", "6,6" }) do p[i].mapHex = k end
    eq(#d.M.matchups(), 1) local m = d.M.matchups()[1] eq(d.C.sameTeam(m.a.id, m.b.id), false)
    for i = 1, 4 do p[i].mapHex = nil end eq(#d.M.matchups(), 0) p[1].mapHex = "3,3" eq(#d.M.matchups(), 0)
    d.M.setController("2,2", p[1].id) eq(d.M.held(p[1].id), 1) eq(d.T.campaignPoints(p[1]), c.ruleset.pointsPerHex) c.ruleset.map.enabled = false eq(d.T.campaignPoints(p[1]), 0)
end)
test("ten armies on one hex are paired at once", function()
    local d = domain()
    local _, p = table_(d, 10, nil, "playon")
    for _, q in ipairs(p) do q.mapHex = "3,3" end
    eq(#d.M.matchups(), 5)
end)
test("standings, leader and statistics add up", function()
    local d = domain()
    local c, p = table_(d, 3, { 1, 2 })
    p[1].campaignPoints, p[2].campaignPoints, p[3].campaignPoints = 5, 9, 7
    local rows = d.T.standings() eq(rows[1].player, p[2]) eq(rows[3].player, p[1]) eq(d.T.teamStandings()[1].points, 9)
    assert(d.T.leader():find("wins", 1, true)) p[3].campaignPoints = 50 eq(d.T.leader(), "P3 wins", "a player without a team") p[2].campaignPoints = 50 assert(d.T.leader():find("tie", 1, true))
    local d2 = domain() local _, a, _, squad, _, draft = duel(d2)
    for _ = 1, 3 do local x = draft() x.kills[squad.id] = 1 assert(d2.B.commit(x)) end
    local time = d2.T.timeline(a.id) eq(#time, 3) eq(time[3].totalXP, 4) eq(d2.T.topUnits("kills")[1].value, 3) eq((d2.T.headToHead(a.id, d2.C.players()[2].id)), 3)
    d2.C.killUnit(squad.id) eq(d2.T.standings()[1].kills, 3, "kills of a lost unit count") eq(c ~= nil, true)
end)

test("text lists: swarms, fortifications, headings and footers", function()
    local d = domain()
    local list = assert(d.I.parse("Army (300 points)\nStrike Force (2000 points)\n\nEPIC HEROES\n\nGuilliman (100 points)\n\nSWARMS\n\nRippers (40 points)\n\nFORTIFICATIONS\n\nAegis (60 points)\n\nIMPERIAL ALLIES\n\nKnight (100 points)\n  • 1x Lance\n\nExported with App Version: v1.0"))
    eq(#list.units, 4) eq(list.units[1].isEpicHero, true) eq(list.units[2].isSwarm, true) eq(list.units[3].isFortification, true) eq(list.units[4].isFortification, false) eq(list.units[4].equipment, "1x Lance")
    list = assert(d.I.parse("++ Army Roster ++\n+ Character +\nLord [80 pts]: Sword\n+ Vehicle +\nTank [100 pts]: Gun")) eq(#list.units, 2) eq(list.units[1].isCharacter, true) eq(list.units[2].isCharacter, false)
    eq(assert(d.I.parse("Captain (80 pts)")).units[1].name, "Captain")
end)
test("long lines in a list are read", function()
    local d = domain()
    local gear = string.rep("Heavy flamer, twin lascannon, ", 60)
    local list = assert(d.I.parse("## Battleline\n10x Intercessor Squad [160 pts]: " .. gear .. "\n" .. string.rep("x", 900) .. "\nCaptain (80 pts)\n  • Enhancements: " .. string.rep("Long ", 90) .. "(+10 pts)"))
    eq(#list.units, 2) eq(list.units[1].modelCount, 10) eq(list.units[1].pointsCost, 160) eq(list.units[2].enhancement.pointsCost, 10)
end)
test("names in other alphabets survive typing, clipping and trimming", function()
    domain()
    local Kit, U = require("src/ui/Kit"), require("src/core/Utils")
    for _, s in ipairs({ "Рота", "Дима Р", "Squad 9: Ночь", "Ġanna Ж Л Д", "19:45 9 am", "a<b & \"c\" (\"d\")", "Łódź 漢字" }) do eq(U.trim(s), s) eq(Kit.restore(Kit.safe(s)), s) end
    eq(U.trim(" \t x \r\n"), "x") eq(Kit.safe("a\nb"), "a b") eq(Kit.safe("a\nb", true), "a\nb") eq(Kit.safe("a&<b>"):find("[&<>]"), nil)
    local fancy = "A𝕯𝖆𝖗𝖐" for n = 1, 5 do local cut = Kit.clip(fancy, n) assert(cut == fancy or cut:sub(-#"…") == "…") assert(t.Mock.validText(cut), "half a character at " .. n) end
end)
test("the source avoids what MoonSharp gets wrong", function()
    local files = { "core/DataModel", "core/Global", "core/Store", "core/Utils", "crusade/Battle", "crusade/Campaign", "crusade/Dominatus", "crusade/Map", "crusade/Phases", "crusade/Progression", "crusade/Requisitions", "crusade/Stats", "crusade/Validator",
        "import/RosterImport", "persistence/Vault", "rules/DominatusDeck", "rules/Library", "rules/Ruleset", "ui/App", "ui/Kit", "ui/screens/BattleScreens", "ui/screens/Forces", "ui/screens/Overview", "ui/screens/PhaseScreens", "ui/screens/RulesEditor", "ui/screens/Settings", "ui/screens/Setup", "ui/screens/World" }
    for _, name in ipairs(files) do
        local n = 0
        local f = assert(io.open("src/" .. name .. ".lua"))
        for _, line in ipairs(require("src/core/Utils").lines(f:read("*a"))) do
            n = n + 1
            -- In a loop, "local x" may keep the value of the pass before. Write "local x = nil".
            assert(line:find("=", 1, true) or line:find("(", 1, true) or not line:match("^ *local [%w_, ]+$"), "src/" .. name .. ".lua:" .. n .. ": give the local a value")
        end
        f:close()
    end
end)
end
