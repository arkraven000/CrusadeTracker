--[[
CRUSADE CAMPAIGN TRACKER - Rules library
Reference lists (scars, weapon modifications, relic tiers, traits, ranks).
A campaign can extend every list through its ruleset; nothing here is mutated.
]]

local Library = {}

Library.RANKS = { "Battle-ready", "Blooded", "Battle-hardened", "Heroic", "Legendary" }

Library.BATTLE_SIZES = {
    { name = "Incursion", points = 1000 }, { name = "Strike Force", points = 2000 }, { name = "Onslaught", points = 3000 },
}

--- blocksMarked: the unit cannot be Marked for Greatness.
--- blocksEnhancement: Renowned Heroes cannot be used on the unit.
--- outOfAction: modifier to the unit's Out of Action tests.
Library.SCARS = {
    { name = "Crippling Damage", description = "Cannot Advance; -1\" Move." },
    { name = "Battle-weary", description = "-1 to Battle-shock, Leadership, Desperate Escape and Out of Action tests.", outOfAction = -1 },
    { name = "Fatigued", description = "-1 Objective Control; never receives a Charge bonus." },
    { name = "Disgraced", description = "No Stratagems can affect it; cannot be Marked for Greatness.", blocksMarked = true, blocksEnhancement = true },
    { name = "Mark of Shame", description = "Cannot be in an Attached unit; ignores friendly Auras; cannot be Marked for Greatness.", blocksMarked = true, blocksEnhancement = true },
    { name = "Deep Scars", description = "Critical Hits against this unit automatically wound it." },
}

Library.WEAPON_MODS = {
    { name = "Finely Balanced", description = "Improve BS or WS by 1." },
    { name = "Brutal", description = "+1 Strength." },
    { name = "Armour Piercing", description = "Improve AP by 1." },
    { name = "Master-worked", description = "+1 Damage." },
    { name = "Heirloom", description = "+1 Attacks." },
    { name = "Precise", description = "Critical Wounds have [PRECISION]." },
}

Library.RELIC_TIERS = {
    { name = "Artificer", rank = 1, crusadePoints = 1 },
    { name = "Antiquity", rank = 4, crusadePoints = 2 },
    { name = "Legendary", rank = 5, crusadePoints = 3 },
}

--- Generic traits so a table without a codex to hand can still play.
--- Codex traits are typed in (name + effect), or added to the ruleset.
Library.TRAITS = {
    { name = "Lethal Sharpshooter", description = "Ranged weapons have [LETHAL HITS]." },
    { name = "Melee Expert", description = "Melee weapons have [LETHAL HITS]." },
    { name = "Tank Hunter", description = "+1 to Wound rolls against VEHICLE and MONSTER units." },
    { name = "Fortified Position", description = "5+ invulnerable save while in range of an objective you control." },
    { name = "Rapid Deployment", description = "Normal move of up to 6\" before the first turn." },
    { name = "Devastating Charge", description = "Melee weapons have [DEVASTATING WOUNDS] after a Charge move." },
    { name = "Marked for Death", description = "Pick an enemy unit at the start; re-roll Wound rolls of 1 against it." },
    { name = "Stealth Specialist", description = "-1 to be hit by ranged attacks while in terrain." },
    { name = "Never Give Up", description = "Can shoot in a turn in which it Fell Back." },
    { name = "Tenacious Survivor", description = "Each time a wound would be lost, on a 6 it is not lost." },
}

--- Generic relics. Codex relics are typed in, or added to the ruleset.
Library.RELICS = {
    { name = "Blade of Valor", tier = "Artificer", description = "Add 1 to the Strength and Damage characteristics of the bearer's melee weapons" },
    { name = "Mastercrafted Bolter", tier = "Artificer", description = "The bearer's ranged weapons have the [SUSTAINED HITS 1] ability" },
    { name = "Armour of Defiance", tier = "Artificer", description = "The bearer has a 4+ invulnerable save" },
    { name = "Talisman of Warding", tier = "Artificer", description = "The bearer has the Feel No Pain 5+ ability against Psychic attacks" },
    { name = "Icon of Leadership", tier = "Artificer", description = "Add 1 to the Leadership characteristic of friendly units within 6\" of the bearer" },
    { name = "Relic Blade of Heroes", tier = "Antiquity", description = "Add 2 to the Strength and Damage characteristics of the bearer's melee weapons. Melee weapons gain [DEVASTATING WOUNDS]" },
    { name = "Plasma Gun of Antiquity", tier = "Antiquity", description = "The bearer's ranged weapons have [SUSTAINED HITS 2] and [ANTI-INFANTRY 4+]" },
    { name = "Aegis Eternal", tier = "Antiquity", description = "The bearer has a 3+ invulnerable save and Feel No Pain 5+" },
    { name = "Banner of Ancient Glory", tier = "Antiquity", description = "Add 2 to the Leadership characteristic of friendly units within 9\" of the bearer. Units within 6\" can re-roll Battle-shock tests" },
    { name = "Sword of the Imperium", tier = "Legendary", description = "Add 3 to Strength and Damage of bearer's melee weapons. Melee weapons gain [DEVASTATING WOUNDS] and [LANCE]. The bearer can perform Heroic Intervention while not within Engagement Range" },
    { name = "Hellfire Arquebus of Legend", tier = "Legendary", description = "The bearer's ranged weapons have [SUSTAINED HITS D3], [ANTI-MONSTER 2+], and [ANTI-VEHICLE 2+]. Add 6\" to the Range characteristic" },
    { name = "Eternal Aegis", tier = "Legendary", description = "The bearer has a 2+ invulnerable save, Feel No Pain 4+, and cannot lose more than 3 wounds per phase" },
}

--- Seat colours, as documented at https://api.tabletopsimulator.com/player/colors/
Library.COLORS = {
    { name = "White", hex = "#FFFFFF" }, { name = "Brown", hex = "#713B17" }, { name = "Red", hex = "#DA1918" },
    { name = "Orange", hex = "#F4641D" }, { name = "Yellow", hex = "#E7E52C" }, { name = "Green", hex = "#31B32B" },
    { name = "Teal", hex = "#21B19B" }, { name = "Blue", hex = "#1F87FF" }, { name = "Purple", hex = "#A020F0" },
    { name = "Pink", hex = "#F570CE" },
}

--- Hex value for a seat colour
-- @param name string Seat colour name
-- @return string "#RRGGBB"
function Library.colorHex(name)
    for _, c in ipairs(Library.COLORS) do
        if c.name == name then return c.hex end
    end
    return "#808080"
end

--- Find an entry by name in a list
-- @param list table Array of { name = ... }
-- @param name string Name
-- @return table|nil Entry
function Library.find(list, name)
    for _, entry in ipairs(list or {}) do
        if entry.name == name then return entry end
    end
    return nil
end

return Library
