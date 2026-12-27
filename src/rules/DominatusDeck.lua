--[[
CRUSADE CAMPAIGN TRACKER - Dominatus deck
What the tracker needs to know about each card: its name, when it is used and a
short reminder of what it does. The cards themselves have the exact wording.
Copied into a campaign's ruleset, where all of it can be edited.
Checked against https://wahapedia.ru/wh40k11ed/the-rules/dominatus/

`team` is the number of an alliance (1 Liberators, 2 Oppressors, 3 Raiders; 0 any),
so that renaming an alliance changes nothing. `phase` 0 means any phase.
]]

local Deck = {}

Deck.TEAMS = { "Liberators", "Oppressors", "Raiders" }

Deck.HONOUR, Deck.SKILL, Deck.RELIC = "Battle Honour", "Battle Skill", "Relic"

--- Kinds of upgrade card
Deck.KINDS = { Deck.HONOUR, Deck.SKILL, Deck.RELIC }

local function location(phase, name, draw, extraUpgrades, bonus, description)
    return { name = name, phase = phase, draw = draw, extraUpgrades = extraUpgrades, bonus = bonus, description = description }
end

--- Location cards. draw: whoever holds it draws one more card of that kind.
Deck.LOCATIONS = {
    location(1, "The Mannheim Gap", Deck.SKILL, 0, "Holders draw one more Battle Skill card to choose from.",
        "Side edges are canyon walls: no arrivals within 6\" without FLY or Deep Strike, and a hazard roll for ending a move within 6\"."),
    location(1, "Volcanus Archipelago", Deck.RELIC, 0, "Holders draw one more Relic card to choose from.",
        "Each Movement phase one reserves unit arrives as if it were a round later. Rapid Ingress once per battle for 0CP."),
    location(1, "The Morpheon Line", Deck.HONOUR, 0, "Holders draw one more Battle Honour card to choose from.",
        "Units in cover have a 5+ invulnerable save against shooting. Stationary hidden INFANTRY are detected only within 12\"."),
    location(2, "Cerbera Base", "None", 0, "Holders choose the next location instead of rolling for it.",
        "Every unit has SMOKE. Models more than 24\" apart cannot see each other. Hazard rolls for arriving AIRCRAFT and for flying."),
    location(2, "Victorinus Spaceport", "None", 0, "When taken, each player in the alliance gets a random Battle Skill or phase 1 Battle Honour card.",
        "Each Movement phase one reserves unit may arrive by a riskier, closer Deep Strike, then tests battle-shock and hazard."),
    location(2, "Blackfire Death Pits", "None", 0, "When taken, each player may swap one Battle Honour and one Battle Skill for others of the same type.",
        "Hazard roll for staying still or advancing. -1 to charge targets in terrain. BATTLELINE may start actions after advancing or falling back."),
    location(3, "Eyes of the Emperor Observatory", "None", 0, "When taken, players below the limit reveal 4 Secondary Mission cards: each Fixed one is an Agenda Achieved card.",
        "Once per battle some destroyed units come back in reserves. Each round an orbital strike hits one random objective."),
    location(3, "Titangrave", "None", 1, "When taken, each player with 4 or more Battle Honour cards gains an Agenda Achieved card.",
        "One more upgrade card per army. Arriving near objectives risks hazard. MONSTERS and VEHICLES hit each other better."),
    location(3, "Hive Acheron Subsprawl", "None", 0, "When taken, each player with 3 or more Battle Skill cards gains an Agenda Achieved card.",
        "Up to three INFANTRY units in reserves gain Deep Strike. Epic Challenge once a round for 0CP. WARLORDS steady nearby units."),
}

local function agendas(list)
    local out = {}
    for team, phases in ipairs(list) do
        for phase, names in ipairs(phases) do
            for _, name in ipairs(names) do out[#out + 1] = { name = name, team = team, phase = phase } end
        end
    end
    return out
end

--- Agenda cards: three for every alliance in every phase
Deck.AGENDAS = agendas({
    { { "Planetfall", "Vital Strongpoint", "Secure Perimeter" }, { "Rescue Survivors", "Hidden Prize", "Encirclement" },
      { "Cast Down Their Idols", "Reclaim This World", "Slay the Tyrant" } },
    { { "Dig In", "Loot and Scoot", "Repel the Foe" }, { "Breakthrough", "Convoy Ambush", "Sabotage Supplies" },
      { "Lead by Example", "Ash and Rubble", "A Proper Challenge" } },
    { { "Clandestine Infiltration", "Vanguard Recon", "Establish Contact" }, { "A Knife in the Dark", "A Thief in the Night", "Seeds of Destruction" },
      { "Erase All Trace", "Capture Trophies", "Extraction" } },
})

local function card(kind, name, phase, team, description)
    return { name = name, kind = kind, phase = phase, team = team, description = description }
end

--- Upgrade cards
Deck.CARDS = {
    card(Deck.HONOUR, "Shadow Stalker", 1, 0, "Unit has Stealth."),
    card(Deck.HONOUR, "Undying Duty", 1, 0, "Models lost in melee may hurt the attacker: mortal wounds on 5+. Stronger on a MONSTER."),
    card(Deck.HONOUR, "Grim Veterans", 1, 0, "+1 OC while not battle-shocked. INFANTRY also re-roll leadership."),
    card(Deck.HONOUR, "Kingslayer", 1, 0, "Melee weapons have [PRECISION]. Re-roll hits against CHARACTER units."),
    card(Deck.HONOUR, "Fire and Fury", 1, 0, "Ranged weapons have [ASSAULT] and [HEAVY]. MONSTER or VEHICLE: better [BLAST] hits."),
    card(Deck.HONOUR, "Wraith of Ruin", 2, 0, "Unit cannot be seen from more than 18\" away."),
    card(Deck.HONOUR, "Swift as the Wind", 2, 0, "+2\" Move; +3\" for a MONSTER or VEHICLE."),
    card(Deck.HONOUR, "Battle Hungry", 2, 0, "Re-roll charges. MOUNTED also re-roll advances."),
    card(Deck.HONOUR, "Ferocious Combatant", 2, 0, "Melee weapons have [SUSTAINED HITS 1]. MONSTER or VEHICLE: also [CLEAVE 1]."),
    card(Deck.HONOUR, "Breach and Burn", 2, 0, "Shooting at targets within 18\" has [IGNORES COVER]."),
    card(Deck.HONOUR, "Path to Conquest", 3, 0, "No effect in battle. Decides who takes the last location."),
    card(Deck.SKILL, "Front-line Champion", 0, 0, "Re-roll hits against units within 9\"."),
    card(Deck.SKILL, "Fortune's Favoured", 0, 0, "Once per battle: 4+ invulnerable save against one unit's attacks."),
    card(Deck.SKILL, "Lead from the Front", 0, 0, "Scouts 6\"; 9\" if MOUNTED."),
    card(Deck.SKILL, "Born Survivor", 0, 0, "Feel No Pain 6+; 5+ for INFANTRY and MOUNTED."),
    card(Deck.SKILL, "Natural Leader", 0, 0, "Friendly units within 9\" pass battle-shock. WARLORD: also better Leadership."),
    card(Deck.SKILL, "High Strategy", 0, 0, "Start the battle with 1CP; 2CP if WARLORD."),
    card(Deck.SKILL, "Tempered in Battle", 0, 0, "Shoot and charge after falling back. INFANTRY can also start actions."),
    card(Deck.SKILL, "Tactical Redeployment", 0, 0, "Redeploy up to three units, or put them in reserves."),
    card(Deck.SKILL, "Terrifying Presence", 0, 0, "Each Fight phase one engaged enemy unit tests battle-shock. Harder against a MONSTER or VEHICLE."),
    card(Deck.RELIC, "Blade of Sacrifice", 0, 1, "Lose up to 3 wounds to add as much to melee Attacks, Strength and AP. Not for EPIC HEROES."),
    card(Deck.RELIC, "Strategic Laurels", 0, 1, "While holding an objective, a leadership roll each Command phase for 1CP."),
    card(Deck.RELIC, "The Emperor's Tarot", 0, 1, "First turn: swap a Fixed Mission, or arrange the top 3 Tactical Missions."),
    card(Deck.RELIC, "Vortex Grenade", 0, 1, "Once per battle: mortal wounds to a unit within 8\", at some risk."),
    card(Deck.RELIC, "Master-crafted Armour", 0, 1, "4+ invulnerable save, better Toughness, Save and Wounds. Not for EPIC HEROES."),
    card(Deck.RELIC, "Powerfield Projector", 0, 2, "5+ invulnerable save against shooting; saves of 6 hurt the shooter. Not for EPIC HEROES."),
    card(Deck.RELIC, "Ruinator", 0, 2, "Once per battle a melee weapon gains [DEVASTATING WOUNDS] and more power, and [HAZARDOUS]. Not for EPIC HEROES."),
    card(Deck.RELIC, "Temporal Talisman", 0, 2, "Unit has Fights First. Not for EPIC HEROES."),
    card(Deck.RELIC, "Personal Teleporter", 0, 2, "Unit has Deep Strike, and Rapid Ingress once for 0CP."),
    card(Deck.RELIC, "Enhanced Bionics", 0, 2, "Heals D3 wounds a turn, and may return once when destroyed."),
    card(Deck.RELIC, "Maelstrom Clarion", 0, 3, "Enemy units cannot arrive within 12\"."),
    card(Deck.RELIC, "Displacer Field", 0, 3, "Once per battle, slip into reserves after being shot at."),
    card(Deck.RELIC, "Disruption Orb", 0, 3, "Enemy stratagems on units within 12\" cost 1CP more."),
    card(Deck.RELIC, "Fate-forged Weapon", 0, 3, "+1 AP and Damage in melee, and re-roll wounds. Not for EPIC HEROES."),
    card(Deck.RELIC, "Cloak of Shadows", 0, 3, "Unit has Infiltrators. Not for EPIC HEROES."),
}

return Deck
