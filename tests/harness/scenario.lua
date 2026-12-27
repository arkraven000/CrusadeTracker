--[[ A campaign with enough in it to fill every screen. ]]
local Scenario = {}

Scenario.seats = {
    { color = "White", steam_name = "Ana", host = true }, { color = "Red", steam_name = "Bo" }, { color = "Blue", steam_name = "Cam <b>" },
    { color = "Green", steam_name = "Dee" }, { color = "Yellow", steam_name = "Eli" }, { color = "Purple", steam_name = "Fay" },
}

--- Build a six-player team campaign through the domain services.
function Scenario.build(battles, preset)
    local Campaign, Ruleset = require("src/crusade/Campaign"), require("src/rules/Ruleset")
    local Battle, Map, Store = require("src/crusade/Battle"), require("src/crusade/Map"), require("src/core/Store")
    local Progression = require("src/crusade/Progression")
    math.randomseed(7)
    local rules = Ruleset.create(preset or "playon")
    rules.resources = { { name = "Blackstone Fragments", start = 2, perBattle = 1, perWin = 1 } }
    rules.upgrades = { { name = "Fortified Outpost", cost = 3, currency = "Blackstone Fragments", description = "One hex you hold cannot be taken until the end of the next round, whatever the result of the battle fought over it." },
        { name = "Call the Reserves", cost = 1, currency = "RP", description = "Move your army two hexes this round." } }
    rules.stances = { { name = "Aggressive", description = "Commit to an all-out assault." }, { name = "Defensive", description = "Dig in and hold." } }
    rules.unitTallies, rules.useSites = { { name = "Veteran tally" } }, 1
    local factions = { "Space Wolves", "Orks", "Necrons", "Aeldari", "Death Guard", "Adeptus Custodes" }
    local players = {}
    for i, s in ipairs(Scenario.seats) do players[i] = { name = s.steam_name, color = s.color, steamId = "7656" .. s.color, faction = factions[i], team = (i - 1) % 3 + 1, forceName = i == 1 and "The Hounds of Morkai" or "" } end
    local c = Campaign.create({ name = "The Vigilus Campaign", description = "Three teams, three rounds, one world.", rules = rules, players = players })
    local names = { "Warlord Prime", "Line Squad", "Assault Squad", "Heavy Support Platform", "Veteran Guard", "Outriders", "Scout Element" }
    for i, p in ipairs(Campaign.players()) do
        for j, name in ipairs(names) do
            Campaign.addUnit(p.id, { name = name, unitType = j == 1 and "Captain" or name, pointsCost = 80 + j * 15, modelCount = j == 1 and 1 or 5, isCharacter = j == 1, isBattleline = j == 2,
                isEpicHero = i == 2 and j == 7, equipment = "Bolt rifles, close combat weapons, 2x plasma gun, power fist" })
        end
        p.mapHex = Map.key(math.ceil(i / 2) * 2, i % 2 == 0 and 3 or 2)
        Map.setController(Map.key(math.ceil(i / 2) * 2, i % 2 == 0 and 4 or 1), p.id)
    end
    Map.hex("2,3").name, Map.hex("7,6").active = "Hive Primus", false
    Campaign.addSite("Orbital Array")
    local list = Campaign.players()
    for n = 1, battles or 9 do
        local a, b = list[(n - 1) % 6 + 1], list[n % 6 + 1]
        local draft = Battle.newDraft({ a.id, b.id }, n % 2 == 0 and Map.key(n % 7 + 1, n % 5 + 1) or nil)
        draft.mission, draft.notes = "Take and Hold", n == 9 and "The line held until the last turn, when the Warlord fell on the objective." or ""
        for k, part in ipairs(draft.participants) do
            local roster = Campaign.roster(part.playerId)
            part.victoryPoints, part.agendas = 40 + (n * 17 + k * 23) % 50, "Assassins"
            for j = 1, math.min(6, #roster) do
                local u = roster[j]
                Battle.toggleUnit(draft, part.playerId, u.id)
                draft.kills[u.id] = (n + j + k) % 3
                draft.bonusXP[u.id] = j == 1 and 4 or 1
                if j == 2 then Battle.toggleMarked(draft, part, u.id) end
                if (n + j) % 4 == 0 then
                    draft.destroyed[u.id] = true
                    if u.canGainXP then
                        local test = Battle.recordTest(draft, u.id, n % 3 == 0 and 1 or 4)
                        if not test.passed and not test.choice then
                            if Battle.canTakeScar(u) then Battle.resolveTest(draft, u.id, "scar", Progression.availableScars(u, rules)[1].name)
                            else Battle.resolveTest(draft, u.id, "blow", u.battleHonours[1].id) end
                        end
                    end
                end
            end
        end
        assert(Battle.commit(draft))
        for _, u in ipairs(Campaign.unitsAwaitingHonours()) do
            if n < 8 then
                local t = require("src/rules/Library").TRAITS[#u.battleHonours + 1]
                assert(Campaign.addHonour(u.id, { category = "Battle Trait", name = t.name, description = t.description }))
            end
        end
    end
    local hero = Campaign.roster(list[1].id)[1]
    hero.enhancement = { name = "Wolf-touched Pelt", pointsCost = 20 }
    c.players[list[1].id].stance = "Aggressive"
    Store.touch()
    return c
end

--- A Dominatus campaign in its second phase: phase 1 closed, Relics drawn, two battles fought.
function Scenario.dominatus()
    local Campaign, Battle, Store = require("src/crusade/Campaign"), require("src/crusade/Battle"), require("src/core/Store")
    local Dominatus, Phases = require("src/crusade/Dominatus"), require("src/crusade/Phases")
    math.randomseed(11)
    local factions, players = { "Space Wolves", "Orks", "Aeldari", "Adeptus Custodes", "Death Guard", "Drukhari" }, {}
    for i, s in ipairs(Scenario.seats) do players[i] = { name = s.steam_name, color = s.color, steamId = "7656" .. s.color, faction = factions[i], team = (i - 1) % 3 + 1 } end
    Campaign.create({ name = "Weekend on Armageddon", description = "", rules = require("src/rules/Ruleset").create("dominatus"), players = players })
    local list = Campaign.players()
    for _, p in ipairs(list) do
        for j, name in ipairs({ "Warlord Prime", "Battle Leader", "Line Squad", "Heavy Support Platform", "Outriders" }) do
            Campaign.addUnit(p.id, { name = name, pointsCost = 90 + j * 25, modelCount = j < 3 and 1 or 5, isCharacter = j < 3 })
        end
    end
    local function battle(a, b, n)
        local draft = Battle.newDraft({ list[a].id, list[b].id })
        draft.mission = "Crucible of Battle"
        for k, part in ipairs(draft.participants) do
            local roster = Campaign.roster(part.playerId)
            part.victoryPoints = 45 + (n * 17 + k * 23) % 50
            for j, u in ipairs(roster) do
                Battle.toggleUnit(draft, part.playerId, u.id)
                if (n + j + k) % 3 > 0 then draft.kills[u.id] = (n + j + k) % 3 end
                if (n + j) % 4 == 0 then draft.destroyed[u.id] = true end
            end
            part.agenda = Dominatus.agendas(part.playerId, Store.campaign.currentPhase)[n % 3 + 1].name
            part.agendaGained = part.victoryPoints > 60 and 1 or 0
            for j = 1, 2 do Battle.cycleUpgrade(draft, part, roster[j].id) end
        end
        for _, part in ipairs(draft.participants) do -- once every result is known
            Battle.drawSpoils(draft, part)
            if part.drawn then part.card = part.drawn[1] end
        end
        assert(Battle.commit(draft))
    end
    Dominatus.setLocation("The Morpheon Line")
    for i, pair in ipairs({ { 1, 2 }, { 3, 4 }, { 5, 6 }, { 2, 3 }, { 4, 5 }, { 6, 1 } }) do battle(pair[1], pair[2], i) end
    assert(Phases.close(1, {}))
    Dominatus.setLocation("Blackfire Death Pits")
    for i, pair in ipairs({ { 1, 5 }, { 2, 4 } }) do battle(pair[1], pair[2], i + 6) end
    Store.touch()
    return Store.campaign
end

local CROWD = { "White", "Red", "Blue", "Green", "Yellow", "Purple", "Pink", "Orange", "Teal", "Brown" }

--- The largest campaign the tracker should still show properly: ten players in
--- six teams, 24-letter names, 16 units each, full lists, notes and saves.
function Scenario.crowd()
    local Mock, Driver = require("tests/harness/tts_mock"), require("tests/harness/driver")
    local seats, players = {}, {}
    for i, color in ipairs(CROWD) do seats[i] = { color = color, steam_name = string.char(64 + i) .. ". Commander Maximilian", host = i == 1 } end
    Mock.seat(seats) Mock.tabs = {} Driver.boot()
    local Campaign, Battle, Map, Store = require("src/crusade/Campaign"), require("src/crusade/Battle"), require("src/crusade/Map"), require("src/core/Store")
    local rules = require("src/rules/Ruleset").create("playon")
    rules.teams, rules.useSites = {}, 1
    for i = 1, 6 do rules.teams[i] = "The Grand Crusade Host " .. i end
    rules.resources, rules.upgrades, rules.stances, rules.unitTallies = {}, {}, {}, {}
    for i = 1, 6 do
        rules.resources[i] = { name = "Blackstone Fragments " .. i, start = 100, perBattle = 1, perWin = 1 }
        rules.unitTallies[i] = { name = "Characters slain " .. i }
    end
    for i = 1, 9 do
        rules.upgrades[i] = { name = "Orbital Bombardment Beacon " .. i, cost = 3, currency = rules.resources[(i - 1) % 6 + 1].name, description = "One hex you hold cannot be taken until the end of the next round, whatever the result." }
        rules.stances[i] = { name = "Aggressive posture " .. i, description = "Commit everything to an all-out assault along the whole of the front line." }
    end
    local teams = { 1, 1, 1, 2, 2, 2, 3, 4, 5, 6 }
    for i, s in ipairs(seats) do players[i] = { name = s.steam_name, color = s.color, steamId = "7656" .. s.color, team = teams[i], faction = "Adeptus Mechanicus Explorators", forceName = "The Hounds of Morkai Unbound" } end
    local c = Campaign.create({ name = "The Long War for the Vigilus Continuum", description = "Six teams, one world, and no reinforcements.", rules = rules, players = players })
    local list = Campaign.players()
    for i, p in ipairs(list) do
        for j = 1, 16 do
            Campaign.addUnit(p.id, { name = "Venerable Dreadnought Talon " .. j, unitType = "Venerable Dreadnought", pointsCost = 135, modelCount = 5, isCharacter = j <= 2,
                equipment = string.rep("Heavy flamer, twin lascannon, Dreadnought combat weapon, ", 4), notes = string.rep("Sworn to the last wall of the old fortress. ", 5) })
        end
        p.mapHex = i <= 8 and "3,3" or nil
        Map.setController(Map.key((i - 1) % 7 + 1, i > 7 and 5 or 1), p.id)
    end
    for i = 1, 9 do Campaign.addSite("Orbital Defence Array Number " .. i) end
    for n = 1, 24 do
        local draft = Battle.newDraft({ list[1].id, list[2].id, list[4].id, list[5].id })
        draft.mission, draft.notes = "Take and Hold the Outer Bastion", string.rep("A long story. ", 40)
        for k, part in ipairs(draft.participants) do
            part.victoryPoints, part.agendas = 40 + (n * 17 + k * 23) % 50, "Assassins, Behind Enemy Lines, Heroes of the Imperium"
            for j = 1, 12 do
                local id = Campaign.roster(part.playerId)[j].id
                Battle.toggleUnit(draft, part.playerId, id)
                draft.kills[id] = (n + j) % 2
            end
        end
        assert(Battle.commit(draft))
    end
    local hero = Campaign.roster(list[1].id)[1]
    for i = 1, 6 do Campaign.addHonour(hero.id, { category = "Battle Trait", name = "Unbroken Exemplar of War " .. i, description = "An effect that runs to about sixty characters or so, really." }, true) end
    for _, s in ipairs({ "Fatigued", "Deep Scars", "Crippling Damage" }) do Campaign.addScar(hero.id, s) end
    hero.enhancement = { name = "The Blade of the Fallen Star", pointsCost = 25 }
    local V = require("src/persistence/Vault")
    for i = 1, 14 do c.name = "The Long War for the Vigilus Continuum " .. i V.archive() end
    Store.touch()
    Driver.menu("White")
end

return Scenario
