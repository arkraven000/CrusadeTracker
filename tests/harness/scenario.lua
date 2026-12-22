--[[ A campaign with enough in it to fill every screen. ]]
local Scenario = {}

Scenario.seats = {
    { color = "White", steam_name = "Ana", host = true }, { color = "Red", steam_name = "Bo" }, { color = "Blue", steam_name = "Cam <b>" },
    { color = "Green", steam_name = "Dee" }, { color = "Yellow", steam_name = "Eli" }, { color = "Purple", steam_name = "Fay" },
}

--- Build a six-player team campaign through the domain services.
function Scenario.build(battles)
    local Campaign, Ruleset = require("src/crusade/Campaign"), require("src/rules/Ruleset")
    local Battle, Map, Store = require("src/crusade/Battle"), require("src/crusade/Map"), require("src/core/Store")
    local Progression = require("src/crusade/Progression")
    math.randomseed(7)
    local rules = Ruleset.create("playon")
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

return Scenario
