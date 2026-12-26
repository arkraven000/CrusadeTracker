--[[
CRUSADE CAMPAIGN TRACKER - Unit progression
XP, ranks, Battle Honours, Battle Scars and Crusade Points for one unit.
Pure functions of (unit, rules): no logging, no UI.
]]

local Utils = require("src/core/Utils")
local Library = require("src/rules/Library")
local Ruleset = require("src/rules/Ruleset")

local Progression = {}

--- Can this unit pass Battle-hardened and hold the larger number of honours?
-- @param unit table Unit
-- @return boolean
function Progression.isElite(unit)
    return unit.isCharacter or unit.hasLegendaryVeterans or false
end

--- Maximum Battle Honours for a unit
-- @param unit table Unit
-- @param rules table Ruleset
-- @return number
function Progression.honourCap(unit, rules)
    return Progression.isElite(unit) and rules.maxHonoursElite or rules.maxHonours
end

--- Rank a unit should hold at its current XP
-- @param unit table Unit
-- @param rules table Ruleset
-- @return number Rank 1-5
function Progression.rankFor(unit, rules)
    local rank = 1
    for n = 2, 5 do
        if unit.experiencePoints >= rules["rank" .. n] then rank = n end
    end
    if rank > 3 and not Progression.isElite(unit) then rank = 3 end
    return rank
end

--- Display name of a unit's rank
-- @param unit table Unit
-- @return string
function Progression.rankName(unit)
    return Library.RANKS[unit.rank] or Library.RANKS[1]
end

--- XP needed for the next rank
-- @param unit table Unit
-- @param rules table Ruleset
-- @return number|nil XP threshold, nil at the unit's top rank
function Progression.nextRankAt(unit, rules)
    local top = Progression.isElite(unit) and 5 or 3
    if unit.rank >= top then return nil end
    return rules["rank" .. (unit.rank + 1)]
end

--- How much of an XP gain or loss the unit can take
-- @return number
function Progression.xpRoom(unit, amount, rules)
    if not unit.canGainXP then return 0 end
    local before, cap = unit.experiencePoints, nil
    if rules.xpCap > 0 and not Progression.isElite(unit) then cap = math.max(rules.xpCap, before) end
    return Utils.clamp(before + amount, 0, cap) - before
end

--- Add XP, respecting caps, and queue one honour per rank gained
-- @param unit table Unit
-- @param amount number XP to add (may be negative for corrections)
-- @param rules table Ruleset
-- @return number, number XP actually applied, ranks gained
function Progression.addXP(unit, amount, rules)
    amount = Progression.xpRoom(unit, amount, rules)
    if amount == 0 then return 0, 0 end
    unit.experiencePoints = unit.experiencePoints + amount
    return amount, Progression.refreshRank(unit, rules)
end

--- Recalculate rank from XP; each new rank earns a Battle Honour
-- @param unit table Unit
-- @param rules table Ruleset
-- @return number Ranks gained (0 when unchanged or lowered)
function Progression.refreshRank(unit, rules)
    local old = unit.rank
    unit.rank = Progression.rankFor(unit, rules)
    -- Derived, not counted up: correcting XP down and up again must not mint honours.
    unit.pendingHonours = unit.canGainXP and math.max(0, unit.rank - 1 - unit.honoursTaken) or 0
    return math.max(0, unit.rank - old)
end

--- Use up one rank-up honour (chosen, or swapped for an Enhancement)
-- @param unit table Unit
function Progression.takeRankHonour(unit)
    unit.honoursTaken = unit.honoursTaken + 1
    unit.pendingHonours = math.max(0, unit.pendingHonours - 1)
end

--- Crusade Points one honour is worth on this unit
-- @param unit table Unit
-- @param honour table Honour
-- @return number
function Progression.honourPoints(unit, honour)
    if honour.category == "Crusade Relic" then
        local tier = Library.find(Library.RELIC_TIERS, honour.tier)
        return tier and tier.crusadePoints or 1
    end
    return unit.isTitanic and 2 or 1
end

--- Crusade Points: honours minus scars. Negative totals are correct.
-- XP does not contribute (that was 9th Edition).
-- @param unit table Unit
-- @return number
function Progression.crusadePoints(unit)
    local total = 0 - #unit.battleScars -- not -#x: Lua prints that as "-0"
    for _, honour in ipairs(unit.battleHonours) do
        total = total + Progression.honourPoints(unit, honour)
    end
    return total
end

--- Give a unit a Battle Honour
-- @param unit table Unit
-- @param honour table { category, name, description, tier, weapon }
-- @param rules table Ruleset
-- @param bonus boolean True when awarded outside a rank-up (mission reward)
-- @return boolean, string Success, and reason when refused
function Progression.addHonour(unit, honour, rules, bonus)
    honour.name = Utils.trim(honour.name)
    if honour.name == "" then return false, "The honour needs a name." end
    if not unit.canGainXP then return false, unit.name .. " can never gain Battle Honours." end
    if #unit.battleHonours >= Progression.honourCap(unit, rules) then
        return false, unit.name .. " already has the maximum number of honours. Remove one first."
    end
    if not bonus and unit.pendingHonours < 1 then
        return false, unit.name .. " has no rank-up honour waiting."
    end
    for _, h in ipairs(unit.battleHonours) do
        if honour.category == "Weapon Modification" then
            if h.category == honour.category and tostring(h.weapon):lower() == tostring(honour.weapon):lower() then
                return false, honour.weapon .. " has already been modified."
            end
        elseif h.name:lower() == honour.name:lower() then
            return false, unit.name .. " already has " .. honour.name .. "."
        end
    end
    if honour.category == "Crusade Relic" then
        if not unit.isCharacter then return false, "Only CHARACTER units can carry Crusade Relics." end
        local tier = Library.find(Library.RELIC_TIERS, honour.tier)
        if not tier then return false, "Pick a relic tier." end
        if unit.rank < tier.rank then
            return false, tier.name .. " relics need rank " .. Library.RANKS[tier.rank] .. "."
        end
    elseif honour.category == "Weapon Modification" and Utils.trim(honour.weapon) == "" then
        return false, "Name the weapon being modified."
    end
    honour.id = Utils.newId("h")
    honour.date = os.time()
    table.insert(unit.battleHonours, honour)
    honour.fromRank = not bonus
    if not bonus then Progression.takeRankHonour(unit) end
    return true
end

--- Remove an honour by id
-- @param unit table Unit
-- @param honourId string Honour id
-- @return table|nil Removed honour
function Progression.removeHonour(unit, honourId)
    for i, h in ipairs(unit.battleHonours) do
        if h.id == honourId then return table.remove(unit.battleHonours, i) end
    end
    return nil
end

--- Give a unit a Battle Scar
-- @param unit table Unit
-- @param scarName string Scar name from the ruleset
-- @param rules table Ruleset
-- @return boolean, string Success, and reason when refused
function Progression.addScar(unit, scarName, rules)
    local scar = Library.find(Ruleset.scars(rules), scarName)
    if not scar then return false, "Unknown Battle Scar." end
    if not unit.canGainXP then return false, unit.name .. " never gains Battle Scars." end
    if Library.find(unit.battleScars, scarName) then return false, unit.name .. " already has " .. scarName .. "." end
    if #unit.battleScars >= rules.maxScars then return false, unit.name .. " already has the maximum number of scars." end
    table.insert(unit.battleScars, { id = Utils.newId("s"), name = scar.name, description = scar.description, date = os.time() })
    return true
end

--- Remove a scar by id
-- @param unit table Unit
-- @param scarId string Scar id
-- @return table|nil Removed scar
function Progression.removeScar(unit, scarId)
    for i, s in ipairs(unit.battleScars) do
        if s.id == scarId then return table.remove(unit.battleScars, i) end
    end
    return nil
end

--- Scars the unit does not have yet
-- @param unit table Unit
-- @param rules table Ruleset
-- @return table Array of scar definitions
function Progression.availableScars(unit, rules)
    local list = {}
    for _, s in ipairs(Ruleset.scars(rules)) do
        if not Library.find(unit.battleScars, s.name) then list[#list + 1] = s end
    end
    return list
end

local function anyScar(unit, rules, flag)
    local all = Ruleset.scars(rules)
    for _, s in ipairs(unit.battleScars) do
        local def = Library.find(all, s.name)
        if def and def[flag] then return true end
    end
    return false
end

--- Can the unit be Marked for Greatness?
function Progression.canBeMarked(unit, rules)
    return unit.canGainXP and not anyScar(unit, rules, "blocksMarked")
end

--- Can the unit have an Enhancement? Units that are not CHARACTERs can, since
--- 11th Edition has Enhancements tagged "Upgrade" for them.
-- @return boolean, string
function Progression.canTakeEnhancement(unit, rules)
    if unit.isEpicHero then return false, "Epic Heroes cannot take Enhancements." end
    if unit.enhancement then return false, unit.name .. " already has an Enhancement." end
    if anyScar(unit, rules, "blocksEnhancement") then return false, "Its Battle Scars prevent an Enhancement." end
    return true
end

--- Total modifier to the unit's Out of Action tests
-- @return number
function Progression.outOfActionModifier(unit, rules)
    local total, all = 0, Ruleset.scars(rules)
    for _, s in ipairs(unit.battleScars) do
        local def = Library.find(all, s.name)
        total = total + (def and def.outOfAction or 0)
    end
    return total
end

return Progression
