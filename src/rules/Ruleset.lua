--[[
CRUSADE CAMPAIGN TRACKER - Rulesets
A ruleset is plain data copied INTO each campaign when it is created, so house
rules travel with the campaign and exports. Every number in FIELDS and every
list in LISTS is editable in game. What an honour or scar is worth in Crusade
Points, the relic tiers and the shape of the rank ladder are fixed in code.

Baseline numbers follow the 11th Edition Crusade rules page (which carries the
10th Edition Crusade rules forward unchanged):
https://wahapedia.ru/wh40k11ed/the-rules/crusade-rules/
]]

local Utils = require("src/core/Utils")
local Library = require("src/rules/Library")
local Deck = require("src/rules/DominatusDeck")

local Ruleset = {}

--- Kinds of campaign. A field, list or preset without a `mode` belongs to both.
Ruleset.MODES = { { "crusade", "Crusade" }, { "dominatus", "Dominatus" } }

local CRUSADE_GROUPS = { Force = true, Experience = true, Ranks = true, Casualties = true, Requisitions = true }

--- Editable numbers and switches, in the order the rules editor shows them.
--- min/max bound the value; toggle marks an on/off switch.
Ruleset.FIELDS = {
    { group = "Force", key = "startingSupply", label = "Starting supply limit", value = 1000, min = 0, max = 20000, step = 100 },
    { group = "Force", key = "supplyIncrease", label = "Supply per requisition", value = 200, min = 0, max = 5000, step = 50 },
    { group = "Force", key = "startingRP", label = "Starting RP", value = 5, min = 0, max = 99, step = 1 },
    { group = "Force", key = "maxRP", label = "RP cap (0 = no cap)", value = 10, min = 0, max = 99, step = 1 },
    { group = "Force", key = "rpPerBattle", label = "RP for every battle", value = 1, min = 0, max = 20, step = 1 },
    { group = "Force", key = "rpWin", label = "Extra RP for a win", value = 0, min = 0, max = 20, step = 1 },

    { group = "Experience", key = "xpBattle", label = "XP for taking part", value = 1, min = 0, max = 50, step = 1 },
    { group = "Experience", key = "xpKills", label = "XP per kill milestone", value = 1, min = 0, max = 50, step = 1 },
    { group = "Experience", key = "killsPerXP", label = "Kills per milestone", value = 3, min = 1, max = 50, step = 1 },
    { group = "Experience", key = "xpMarked", label = "Marked for Greatness XP", value = 3, min = 0, max = 50, step = 1 },
    { group = "Experience", key = "markedPerPlayer", label = "Units marked per player", value = 1, min = 0, max = 10, step = 1 },
    { group = "Experience", key = "xpWin", label = "Extra XP for a win", value = 0, min = 0, max = 50, step = 1 },
    { group = "Experience", key = "xpSurvive", label = "Extra XP for surviving", value = 0, min = 0, max = 50, step = 1 },
    { group = "Experience", key = "xpCap", label = "Non-CHARACTER XP cap (0 = none)", value = 30, min = 0, max = 999, step = 1 },

    { group = "Ranks", key = "rank2", label = "XP for Blooded", value = 6, min = 1, max = 999, step = 1 },
    { group = "Ranks", key = "rank3", label = "XP for Battle-hardened", value = 16, min = 1, max = 999, step = 1 },
    { group = "Ranks", key = "rank4", label = "XP for Heroic", value = 31, min = 1, max = 999, step = 1 },
    { group = "Ranks", key = "rank5", label = "XP for Legendary", value = 51, min = 1, max = 999, step = 1 },
    { group = "Ranks", key = "maxHonours", label = "Max honours (non-CHARACTER)", value = 3, min = 0, max = 20, step = 1 },
    { group = "Ranks", key = "maxHonoursElite", label = "Max honours (CHARACTER / Veteran)", value = 6, min = 0, max = 20, step = 1 },

    { group = "Casualties", key = "maxScars", label = "Max battle scars", value = 3, min = 0, max = 20, step = 1 },
    { group = "Casualties", key = "outOfActionPass", label = "Out of Action passes on (D6)", value = 2, min = 1, max = 6, step = 1 },

    { group = "Requisitions", key = "rpSupply", label = "Increase Supply Limit", value = 1, min = 0, max = 20, step = 1 },
    { group = "Requisitions", key = "rpHeroes", label = "Renowned Heroes, +1 per Enhancement", value = 1, min = 0, max = 20, step = 1 },
    { group = "Requisitions", key = "rpHeroesMax", label = "Renowned Heroes: at most", value = 3, min = 0, max = 20, step = 1 },
    { group = "Requisitions", key = "rpVeterans", label = "Legendary Veterans", value = 3, min = 0, max = 20, step = 1 },
    { group = "Requisitions", key = "rpRearm", label = "Rearm and Resupply", value = 1, min = 0, max = 20, step = 1 },
    { group = "Requisitions", key = "rpRepair", label = "Repair and Recuperate, +1 per honour", value = 1, min = 0, max = 20, step = 1 },
    { group = "Requisitions", key = "rpRepairMax", label = "Repair and Recuperate: at most", value = 5, min = 0, max = 20, step = 1 },
    { group = "Requisitions", key = "rpRecruits", label = "Fresh Recruits, +1 per 2 honours", value = 1, min = 0, max = 20, step = 1 },
    { group = "Requisitions", key = "rpRecruitsMax", label = "Fresh Recruits: at most", value = 4, min = 0, max = 20, step = 1 },

    { group = "Scoring", mode = "crusade", key = "pointsWin", label = "Campaign points: win", value = 0, min = 0, max = 100, step = 1 },
    { group = "Scoring", mode = "crusade", key = "pointsDraw", label = "Campaign points: draw", value = 0, min = 0, max = 100, step = 1 },
    { group = "Scoring", mode = "crusade", key = "pointsLoss", label = "Campaign points: loss", value = 0, min = 0, max = 100, step = 1 },
    { group = "Scoring", mode = "crusade", key = "pointsPerHex", label = "Campaign points per hex held", value = 0, min = 0, max = 100, step = 1 },
    { group = "Scoring", mode = "crusade", key = "pointsGoal", label = "Campaign points: narrative goal met (0 = none)", value = 0, min = 0, max = 100, step = 1 },
    { group = "Scoring", mode = "crusade", key = "pointsIncursion", label = "Incursion: a win gives fewer points by", value = 0, min = 0, max = 100, step = 1 },
    { group = "Scoring", mode = "crusade", key = "pointsOnslaught", label = "Onslaught: everyone gets extra points", value = 0, min = 0, max = 100, step = 1 },
    { group = "Campaign", key = "phases", label = "Rounds / phases (0 = open-ended)", value = 0, min = 0, max = 50, step = 1 },
    { group = "Campaign", key = "captureOnWin", label = "Winner captures the hex", value = 1, toggle = true },
    { group = "Campaign", key = "adjacentMoves", label = "Armies move one hex at a time", value = 1, toggle = true },
    { group = "Campaign", mode = "crusade", key = "useSites", label = "Track strategic sites", value = 0, toggle = true },

    { group = "Scoring", mode = "crusade", key = "phaseScoring", label = "Score each phase by itself (points start again at 0)", value = 0, toggle = true },
    { group = "Scoring", mode = "crusade", key = "phaseTieWins", label = "Level in a phase: most battles won goes first", value = 1, toggle = true },
    { group = "Scoring", mode = "crusade", key = "lastPhaseDecides", label = "The last phase decides the campaign", value = 0, toggle = true },
    { group = "Scoring", mode = "crusade", key = "tieResource", label = "Level at the end: most of the first resource wins", value = 0, toggle = true },

    { group = "Dominatus", mode = "dominatus", key = "battlesPerPhase", label = "Battles per player in a phase", value = 2, min = 1, max = 20, step = 1 },
    { group = "Dominatus", mode = "dominatus", key = "battlesLastPhase", label = "Battles per player in the last phase", value = 1, min = 1, max = 20, step = 1 },
    { group = "Dominatus", mode = "dominatus", key = "agendaMax", label = "Agenda Achieved cards a player can hold", value = 3, min = 1, max = 20, step = 1 },
    { group = "Dominatus", mode = "dominatus", key = "upgradesPerBattle", label = "Upgrade cards an army can use in a battle", value = 3, min = 0, max = 20, step = 1 },
    { group = "Dominatus", mode = "dominatus", key = "narrativeControl", label = "Narrative points for the location", value = 1, min = 0, max = 20, step = 1 },
    { group = "Dominatus", mode = "dominatus", key = "narrativeControlLast", label = "Narrative points for the last location", value = 2, min = 0, max = 20, step = 1 },
    { group = "Dominatus", mode = "dominatus", key = "narrativeAscendancy", label = "Narrative points for ascendancy", value = 1, min = 0, max = 20, step = 1 },
}

--- Lists a campaign can extend. `fields` drives the generic list editor; a field
--- with `pick` is chosen from Ruleset.choices, not typed.
Ruleset.LISTS = {
    { key = "resources", mode = "crusade", label = "Resources", singular = "resource",
      fields = { { key = "name", label = "Name" }, { key = "start", label = "Start", number = true },
                 { key = "perBattle", label = "Per battle", number = true }, { key = "perWin", label = "Extra per win", number = true } } },
    { key = "upgrades", mode = "crusade", label = "Upgrades", singular = "upgrade",
      fields = { { key = "name", label = "Name" }, { key = "cost", label = "Cost", number = true },
                 { key = "currency", label = "Paid in", pick = "currency" }, { key = "description", label = "Effect" } } },
    { key = "traits", mode = "crusade", label = "Battle traits", singular = "trait",
      fields = { { key = "name", label = "Name" }, { key = "description", label = "Effect" } } },
    { key = "relics", mode = "crusade", label = "Crusade relics", singular = "relic",
      fields = { { key = "name", label = "Name" }, { key = "tier", label = "Tier", pick = "tier" }, { key = "description", label = "Effect" } } },
    { key = "scars", mode = "crusade", label = "Battle scars", singular = "scar",
      fields = { { key = "name", label = "Name" }, { key = "description", label = "Effect" } } },
    { key = "unitTallies", label = "Extra unit tallies", singular = "tally", fields = { { key = "name", label = "Name" } } },
    { key = "stances", mode = "crusade", label = "Strategic stances", singular = "stance",
      fields = { { key = "name", label = "Name" }, { key = "description", label = "Effect" } } },
    { key = "phaseAwards", mode = "crusade", label = "Phase awards", singular = "phase award",
      fields = { { key = "name", label = "Name" }, { key = "win", label = "Victor", number = true }, { key = "second", label = "Runner-up", number = true } } },
    { key = "locations", mode = "dominatus", label = "Locations", singular = "location",
      fields = { { key = "name", label = "Name" }, { key = "phase", label = "Phase (0 = any)", number = true }, { key = "draw", label = "Holders draw 1 more", pick = "draw" },
                 { key = "extraUpgrades", label = "Extra upgrades in play", number = true }, { key = "bonus", label = "Bonus" }, { key = "description", label = "War zone rules" } } },
    { key = "agendas", mode = "dominatus", label = "Agendas", singular = "agenda",
      fields = { { key = "name", label = "Name" }, { key = "team", label = "Alliance (1, 2, 3; 0 = any)", number = true }, { key = "phase", label = "Phase (0 = any)", number = true } } },
    { key = "cards", mode = "dominatus", label = "Upgrade cards", singular = "card",
      fields = { { key = "name", label = "Name" }, { key = "kind", label = "Type", pick = "kind" }, { key = "phase", label = "Phase (0 = any)", number = true },
                 { key = "team", label = "Alliance (1, 2, 3; 0 = any)", number = true }, { key = "description", label = "Effect" } } },
}

--- Longest free text that goes with a ruleset
Ruleset.NOTES_LIMIT = 2000

local function baseline()
    local r = { mode = "crusade", notes = "", teams = {}, map = { enabled = false, width = 7, height = 6 } }
    for _, f in ipairs(Ruleset.FIELDS) do r[f.key] = f.value end
    for _, l in ipairs(Ruleset.LISTS) do r[l.key] = {} end
    return r
end

local function resource(name, start, perBattle, perWin)
    return { name = name, start = start or 0, perBattle = perBattle or 0, perWin = perWin or 0 }
end

local function awards(list)
    local out = {}
    for i, a in ipairs(list) do out[i] = { name = "Phase " .. i, win = a[1], second = a[2] } end
    return out
end

-- What the two published campaigns score, shared with the Play On seasons that used them.
local PARIAH_SCORING = { phases = 3, pointsWin = 3, pointsDraw = 2, pointsLoss = 1, pointsIncursion = 1, pointsOnslaught = 1,
    phaseScoring = 1, tieResource = 1, phaseAwards = awards({ { 2, 1 }, { 3, 1 }, { 4, 0 } }) }
local ARMAGEDDON_SCORING = { phases = 4, pointsGoal = 5, phaseScoring = 1, phaseTieWins = 0, lastPhaseDecides = 1, phaseAwards = awards({ { 1, 0 } }) }

local function with(base, more)
    local set = Utils.deepCopy(base)
    for k, v in pairs(more) do set[k] = v end
    return set
end

local PARIAH_TEAMS, ARMAGEDDON_TEAMS = { "Seekers", "Protectors", "Interlopers" }, { "Gatebreakers", "Desecrators", "Marauders" }
local PARIAH_STANCES = { { name = "Aggressive", description = "Commit to an all-out assault." }, { name = "Balanced", description = "Maintain flexibility." }, { name = "Defensive", description = "Dig in and hold." } }
local PARIAH_UPGRADES = {
    { name = "Single-Minded Seeker", cost = 10, currency = "Blackstone Fragments", description = "After a game with this Warlord roll D6 (+2 if you won): on 6+ gain 3 fragments." },
    { name = "Neuro-Emitter", cost = 15, currency = "Blackstone Fragments", description = "Once per battle three friendly units gain Feel No Pain 5+ against Psychic Attacks for a phase." },
    { name = "Acquisitive Opportunist", cost = 15, currency = "Blackstone Fragments", description = "Warlord gains Scouts 6\", Lone Operative or Stealth, by Footing." },
    { name = "Empathic Disinclinator", cost = 20, currency = "Blackstone Fragments", description = "Friendly units near one chosen objective have a 5+ invulnerable save." },
    { name = "Empyrically Polarised Blackstone", cost = 20, currency = "Blackstone Fragments", description = "Once per phase, change your Footing after they are revealed." } }

--- Campaign presets. `set` overrides the baseline above.
Ruleset.PRESETS = {
    { id = "core11", name = "11th Edition Crusade", edition = "11th",
      description = "Standard Crusade rules as used in 11th Edition. No teams, no extra resources.", set = {} },
    { id = "playon", name = "Play On S3: Ullanor's Shadow", edition = "11th",
      description = "For Play On Tabletop's third season (three teams, Armageddon). Its rules are not published yet, so the scoring here is a stand-in. When you have them, change the numbers in step 4, write the rest under Notes, or load a rules file.",
      set = { teams = { "Team One", "Team Two", "Team Three" }, map = { enabled = true, width = 7, height = 6 },
              phases = 3, pointsWin = 3, pointsDraw = 1, pointsPerHex = 1,
              notes = "STAND-IN RULES. Known about season 3: five players in three teams play 19 battles over Armageddon. Its campaign rules are not published yet. The points per win, draw and hex, the map and the three rounds are the tracker's own suggestion. Replace this text and the numbers when you have the real rules." } },
    { id = "playon1", name = "Play On S1: Nephilim War", edition = "11th",
      description = "Play On Tabletop's first season: the Pariah Nexus book with three teams of two, armies moved on a map to decide the matchups, and a roundtable after every three battles. Three phases, each scored by itself.",
      set = with(PARIAH_SCORING, { teams = PARIAH_TEAMS, map = { enabled = true, width = 7, height = 6 }, adjacentMoves = 0,
              resources = { resource("Blackstone Fragments") }, stances = PARIAH_STANCES, upgrades = PARIAH_UPGRADES,
              notes = "Season 1 as shown: six players, three teams, 18 battles. After every three battles everyone meets to buy upgrades, sort out scars and move armies on the map, which decides the next matchups. How far armies move was not stated, so moves are free here." }) },
    { id = "playon2", name = "Play On S2: Season of Blood", edition = "11th",
      description = "Play On Tabletop's second season: the Armageddon book with six factions in three teams, meeting after every three battles to report and choose who fights whom. Four phases of narrative goals.",
      set = with(ARMAGEDDON_SCORING, { teams = ARMAGEDDON_TEAMS,
              notes = "Season 2 as shown: six factions in three teams. After each series of three games everyone meets to report wins and losses and decide who fights whom. The team names here are the ones from the Armageddon book." }) },
    { id = "custom", name = "Blank Custom Crusade", edition = "11th",
      description = "Two teams, a map and one custom resource to rename. Change anything: XP, ranks, RP, honours, scars, resources and upgrades.",
      set = { teams = { "Attackers", "Defenders" }, map = { enabled = true, width = 7, height = 6 }, phases = 3, pointsWin = 3, pointsDraw = 1,
              resources = { resource("Supplies", 0, 1, 1) } } },
    { id = "tyrannic", name = "Tyrannic War", edition = "11th",
      description = "Defenders, Invaders and Raiders over three phases, with a veteran tally on every unit and Monster Hunter / Striding Behemoth upgrades.",
      set = { teams = { "Defenders", "Invaders", "Raiders" }, phases = 3, unitTallies = { { name = "Veteran tally" } },
              upgrades = {
                { name = "Monster Hunters", cost = 1, currency = "RP", description = "INFANTRY or MOUNTED unit gains the Tyrannic War Veteran keyword and its upgrade tree." },
                { name = "Striding Behemoths", cost = 1, currency = "RP", description = "MONSTER or WALKER unit gains the Tyrannic War Veteran keyword and its upgrade tree." } } } },
    { id = "pariah", name = "Pariah Nexus", edition = "11th",
      description = "Seekers, Protectors and Interlopers harvest Blackstone Fragments over three phases, each scored by itself. The phase's victor and runner-up score for the campaign: 2 and 1, then 3 and 1, then 4 and 0.",
      set = with(PARIAH_SCORING, { teams = PARIAH_TEAMS, resources = { resource("Blackstone Fragments") }, stances = PARIAH_STANCES, upgrades = PARIAH_UPGRADES }) },
    { id = "nachmund", name = "Nachmund Gauntlet", edition = "11th",
      description = "Guardians, Despoilers and Marauders fight over Strategic Sites with Strategic Asset Points across three phases.",
      set = { teams = { "Guardians", "Despoilers", "Marauders" }, phases = 3, useSites = 1, resources = { resource("Strategic Asset Points") } } },
    { id = "armageddon", name = "Armageddon", edition = "11th",
      description = "Gatebreakers, Desecrators and Marauders over four phases. A player who meets their narrative goal scores 5. The alliance alone in the lead wins the phase, and the last phase decides the campaign.",
      set = with(ARMAGEDDON_SCORING, { teams = ARMAGEDDON_TEAMS }) },
    { id = "core10", name = "10th Edition Crusade", edition = "10th",
      description = "The same Crusade rules labelled for a 10th Edition group.", set = {} },
    { id = "dominatus", mode = "dominatus", name = "Dominatus: Armageddon", edition = "11th",
      description = "The narrative campaign deck from the Armageddon box: two or three alliances, five battles each over three phases. Tracks the location, agendas, upgrade cards, control, ascendancy and Narrative Points. No XP, scars or requisitions.",
      set = { mode = "dominatus", teams = Deck.TEAMS, phases = 3, startingRP = 0, rpPerBattle = 0, xpBattle = 0, xpKills = 0, xpMarked = 0, markedPerPlayer = 0,
              phaseScoring = 1, phaseTieWins = 0, lastPhaseDecides = 1, locations = Deck.LOCATIONS, agendas = Deck.AGENDAS, cards = Deck.CARDS } },
}

--- Get a preset by id
-- @param id string Preset id
-- @return table Preset (the first one when unknown)
function Ruleset.preset(id)
    for _, p in ipairs(Ruleset.PRESETS) do
        if p.id == id then return p end
    end
    return Ruleset.PRESETS[1]
end

--- Build a complete, independent ruleset from a preset
-- @param presetId string Preset id
-- @return table Ruleset data
function Ruleset.create(presetId)
    local preset = Ruleset.preset(presetId)
    local rules = baseline()
    for k, v in pairs(preset.set) do rules[k] = Utils.deepCopy(v) end
    rules.presetId, rules.name, rules.edition = preset.id, preset.name, preset.edition
    return rules
end

--- Is this the ruleset of a Dominatus campaign?
function Ruleset.isDominatus(rules) return rules.mode == "dominatus" end

--- Does each phase have a result of its own?
function Ruleset.scoresPhases(rules) return Ruleset.isDominatus(rules) or rules.phaseScoring == 1 end

--- What one stretch of the campaign is called
-- @return string "Phase" | "Round"
function Ruleset.phaseWord(rules) return Ruleset.scoresPhases(rules) and "Phase" or "Round" end

--- Is this field, list or preset used in this kind of campaign?
-- @param item table Entry of FIELDS, LISTS or PRESETS
-- @param mode string "crusade" | "dominatus"
function Ruleset.applies(item, mode)
    local own = item.mode or (CRUSADE_GROUPS[item.group or ""] and "crusade")
    return not own or own == mode
end

--- Take the cards and agendas of a removed alliance out, and renumber the others
-- @param rules table Ruleset
-- @param number number Place the alliance had in the list
function Ruleset.dropTeam(rules, number)
    for _, key in ipairs({ "agendas", "cards" }) do
        local list = rules[key]
        for n = #list, 1, -1 do
            local team = list[n].team or 0
            if team == number then table.remove(list, n) elseif team > number then list[n].team = team - 1 end
        end
    end
end

--- Read a rules file: a ruleset, or only the parts that differ from a preset
-- (named in `presetId`, else 11th Edition Crusade).
-- @param text string JSON
-- @return table|nil, string|nil Complete ruleset and what was ignored in it, or nil and the reason
function Ruleset.read(text)
    text = Utils.trim(text)
    if text == "" then return nil, "There are no rules in it." end
    local ok, data = pcall(JSON.decode, text)
    if not ok or type(data) ~= "table" then return nil, "The text is not valid JSON. Look for a missing comma or quote." end
    local rules = data.rules or data
    if type(rules) ~= "table" or data.campaign then return nil, "It does not contain rules." end
    -- Something else pasted by mistake would otherwise read as the standard rules.
    local start, known, base = rules.presetId or (rules.mode == "dominatus" and "dominatus") or "core11", false, nil
    base = Ruleset.create(start)
    local odd = {}
    for k in pairs(rules) do if base[k] ~= nil then known = true else odd[#odd + 1] = tostring(k) end end
    if not known then return nil, "It does not contain rules." end
    for _, l in ipairs(Ruleset.LISTS) do
        local fields, told = {}, {}
        for _, field in ipairs(l.fields) do fields[field.key] = true end
        for _, entry in ipairs(type(rules[l.key]) == "table" and rules[l.key] or {}) do
            for k in pairs(type(entry) == "table" and entry or {}) do
                if not fields[k] and not told[k] then told[k] = true odd[#odd + 1] = l.key .. "." .. tostring(k) end
            end
        end
    end
    table.sort(odd)
    rules.presetId = base.presetId -- the first preset when the file names an unknown one
    local done, result = pcall(function() return Ruleset.complete(Utils.fillDefaults(rules, base)) end)
    if not done then return nil, "The rules are damaged." end
    return result, #odd > 0 and "Not understood, so ignored: " .. Utils.clip(table.concat(odd, ", "), 80) .. "." or nil
end

--- Fill gaps in a stored ruleset (older saves, hand-edited imports)
-- @param rules table|nil Stored ruleset
-- @return table Complete ruleset
function Ruleset.complete(rules)
    if type(rules) ~= "table" then return Ruleset.create("core11") end
    Utils.fillDefaults(rules, baseline())
    for _, f in ipairs(Ruleset.FIELDS) do
        if type(rules[f.key]) ~= "number" then rules[f.key] = f.value end
        if not f.toggle then rules[f.key] = Utils.clamp(rules[f.key], f.min, f.max) end
    end
    if rules.mode ~= "dominatus" then rules.mode = "crusade" end
    rules.notes = Utils.clip(tostring(rules.notes), Ruleset.NOTES_LIMIT)
    for i = #rules.teams, 1, -1 do
        rules.teams[i] = Utils.trim(tostring(rules.teams[i]))
        if rules.teams[i] == "" then table.remove(rules.teams, i) end
    end
    local map = rules.map
    map.enabled, map.width, map.height = map.enabled == true, Utils.clamp(tonumber(map.width) or 7, 3, 10), Utils.clamp(tonumber(map.height) or 6, 3, 9)
    -- Battles add these up, so text or gaps in a hand-edited file must not get through.
    for _, l in ipairs(Ruleset.LISTS) do
        for i = #rules[l.key], 1, -1 do
            local entry = rules[l.key][i]
            if type(entry) ~= "table" or entry.name == nil then
                table.remove(rules[l.key], i)
            else
                for _, field in ipairs(l.fields) do
                    if field.number then entry[field.key] = tonumber(entry[field.key]) or 0
                    elseif entry[field.key] ~= nil then entry[field.key] = tostring(entry[field.key]) end
                end
            end
        end
    end
    rules.name = rules.name or "Custom Crusade"
    rules.edition = rules.edition or "11th"
    return rules
end

--- Change one number, keeping rank thresholds in ascending order
-- @param rules table Ruleset
-- @param key string Field key
-- @param value number New value
-- @return boolean, string Success and reason when refused
function Ruleset.setField(rules, key, value)
    for _, f in ipairs(Ruleset.FIELDS) do
        if f.key == key then
            value = f.toggle and (value ~= 0 and 1 or 0) or Utils.clamp(value, f.min, f.max)
            local n = tonumber(key:match("^rank(%d)$"))
            if n then
                local below, above = rules["rank" .. (n - 1)] or 0, rules["rank" .. (n + 1)]
                if value <= below or (above and value >= above) then
                    return false, "Rank thresholds must go up in order."
                end
            end
            rules[key] = value
            return true
        end
    end
    return false, "Unknown rule."
end

--- What an upgrade is paid in: "RP" or the exact name of a resource
-- @param rules table Ruleset
-- @param text string|nil As typed or stored
-- @return string|nil Nil when no such resource exists
function Ruleset.currency(rules, text)
    text = Utils.trim(text):lower()
    if text == "" or text == "rp" then return "RP" end
    for _, r in ipairs(rules.resources) do
        if r.name:lower() == text then return r.name end
    end
    return nil
end

--- Values a `pick` field can take
-- @return table Array of strings
function Ruleset.choices(rules, pick)
    local list = {}
    if pick == "kind" then return Utils.deepCopy(Deck.KINDS) end
    if pick == "draw" then return { "None", unpack(Deck.KINDS) } end
    if pick == "tier" then
        for _, t in ipairs(Library.RELIC_TIERS) do list[#list + 1] = t.name end
    else
        list[1] = "RP"
        for _, r in ipairs(rules.resources) do list[#list + 1] = r.name end
    end
    return list
end

local function combined(base, extra)
    local list = {}
    for _, e in ipairs(extra or {}) do list[#list + 1] = e end
    for _, e in ipairs(base) do list[#list + 1] = e end
    return list
end

--- Battle scars available in this ruleset (custom ones first)
function Ruleset.scars(rules) return combined(Library.SCARS, rules.scars) end

--- Battle traits available in this ruleset (custom ones first)
function Ruleset.traits(rules) return combined(Library.TRAITS, rules.traits) end

return Ruleset
