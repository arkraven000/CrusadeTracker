--[[
CRUSADE CAMPAIGN TRACKER - Requisitions
The six core Requisitions plus any upgrades defined by the ruleset.
Each one checks everything first, then spends RP and applies its effect.
]]

local Utils = require("src/core/Utils")
local Store = require("src/core/Store")
local Campaign = require("src/crusade/Campaign")
local Progression = require("src/crusade/Progression")
local Ruleset = require("src/rules/Ruleset")

local Requisitions = {}

local function enhancementCount(playerId)
    local n = 0
    for _, u in ipairs(Campaign.roster(playerId)) do
        if u.enhancement then n = n + 1 end
    end
    return n
end

-- No Requisition may take the force over its Supply Limit.
local function fitsSupply(player, unit, points)
    local total = Campaign.supplyUsed(player.id) - unit.pointsCost + points
    if points > unit.pointsCost and total > player.supplyLimit then
        return false, "That would use " .. total .. " of " .. player.supplyLimit .. " supply."
    end
    return true
end

--- needsUnit: pick a unit first. form: extra fields the UI collects.
Requisitions.LIST = {
    {
        id = "supply", name = "Increase Supply Limit", timing = "Any time",
        describe = function(rules) return "Raise your Supply Limit by " .. rules.supplyIncrease .. " points." end,
        cost = function(_, _, rules) return rules.rpSupply end,
        apply = function(player, _, _, rules)
            player.supplyLimit = player.supplyLimit + rules.supplyIncrease
            return "Supply Limit is now " .. player.supplyLimit
        end,
    },
    {
        id = "heroes", name = "Renowned Heroes", timing = "First CHARACTER added, or on a rank-up", needsUnit = true,
        form = { { key = "name", label = "Enhancement name" }, { key = "points", label = "Enhancement points", number = true } },
        describe = function() return "Give a CHARACTER an Enhancement (or another unit an Enhancement tagged Upgrade) instead of the Battle Honour it just earned." end,
        cost = function(player, _, rules) return math.min(rules.rpHeroesMax, rules.rpHeroes + enhancementCount(player.id)) end,
        range = function(rules) return rules.rpHeroes, rules.rpHeroesMax end,
        -- Published timing: the force's first CHARACTER, then whenever a unit gains a rank.
        early = function(player, unit)
            if unit.pendingHonours > 0 then return nil end
            if player.battleTally == 0 and unit.isCharacter and enhancementCount(player.id) == 0 then return nil end
            return unit.name .. " has no rank-up honour to give up for this. Renowned Heroes is for a new force's first CHARACTER, or a unit that has just gained a rank."
        end,
        eligible = function(unit, rules) return Progression.canTakeEnhancement(unit, rules) end,
        check = function(player, unit, form)
            if Utils.trim(form.name) == "" then return false, "Enter the Enhancement's name." end
            local early = Requisitions.get("heroes").early(player, unit)
            if early and not form.anyway then return false, early end
            return fitsSupply(player, unit, unit.pointsCost + math.max(0, Utils.toInt(form.points, 0)))
        end,
        apply = function(_, unit, form)
            local points = math.max(0, Utils.toInt(form.points, 0))
            unit.enhancement = { name = Utils.trim(form.name), pointsCost = points }
            unit.pointsCost = unit.pointsCost + points
            if unit.pendingHonours > 0 then Progression.takeRankHonour(unit) end
            return unit.name .. " takes " .. unit.enhancement.name
        end,
    },
    {
        id = "veterans", name = "Legendary Veterans", timing = "When a unit reaches the XP cap", needsUnit = true,
        describe = function(rules) return "Lift a non-CHARACTER unit's XP cap, allow Heroic and Legendary, and raise its honours to " .. rules.maxHonoursElite .. "." end,
        cost = function(_, _, rules) return rules.rpVeterans end,
        eligible = function(unit, rules)
            if unit.isCharacter then return false, "CHARACTER units do not need this." end
            if unit.hasLegendaryVeterans then return false, unit.name .. " already has it." end
            if not unit.canGainXP then return false, unit.name .. " never gains XP." end
            if rules.xpCap > 0 and unit.experiencePoints < rules.xpCap then return false, "Needs " .. rules.xpCap .. " XP." end
            return true
        end,
        apply = function(_, unit, _, rules)
            unit.hasLegendaryVeterans = true
            Progression.refreshRank(unit, rules)
            return unit.name .. " are Legendary Veterans"
        end,
    },
    {
        id = "rearm", name = "Rearm and Resupply", timing = "Before a battle", needsUnit = true,
        form = { { key = "equipment", label = "New wargear", from = "equipment" }, { key = "points", label = "New points total", number = true, from = "pointsCost" } },
        describe = function() return "Change a unit's wargear. A relic or modification on a weapon you swap out is lost: remove it on the unit's card." end,
        cost = function(_, _, rules) return rules.rpRearm end,
        check = function(player, unit, form) return fitsSupply(player, unit, Utils.toInt(form.points, unit.pointsCost)) end,
        apply = function(_, unit, form)
            unit.equipment = Utils.trim(form.equipment or unit.equipment)
            unit.pointsCost = math.max(0, Utils.toInt(form.points, unit.pointsCost))
            return unit.name .. " rearmed"
        end,
    },
    {
        id = "repair", name = "Repair and Recuperate", timing = "After a battle", needsUnit = true, picksScar = true,
        describe = function(rules) return "Remove one Battle Scar. Costs " .. rules.rpRepair .. " RP plus 1 per Battle Honour (max " .. rules.rpRepairMax .. ")." end,
        cost = function(_, unit, rules) return math.min(rules.rpRepairMax, rules.rpRepair + (unit and #unit.battleHonours or 0)) end,
        range = function(rules) return rules.rpRepair, rules.rpRepairMax end,
        eligible = function(unit)
            if #unit.battleScars == 0 then return false, unit.name .. " has no Battle Scars." end
            return true
        end,
        check = function(_, unit, form)
            for _, s in ipairs(unit.battleScars) do
                if s.id == form.scarId then return true end
            end
            return false, "Choose the scar to remove."
        end,
        apply = function(_, unit, form)
            local scar = Progression.removeScar(unit, form.scarId)
            return unit.name .. " recovered from " .. scar.name
        end,
    },
    {
        id = "recruits", name = "Fresh Recruits", timing = "Any time", needsUnit = true,
        form = { { key = "models", label = "New model count", number = true, from = "modelCount" }, { key = "points", label = "New points total", number = true, from = "pointsCost" } },
        describe = function(rules) return "Add models up to the datasheet maximum. Costs " .. rules.rpRecruits .. " RP plus 1 per 2 Battle Honours, rounding up (max " .. rules.rpRecruitsMax .. ")." end,
        cost = function(_, unit, rules) return math.min(rules.rpRecruitsMax, rules.rpRecruits + (unit and math.ceil(#unit.battleHonours / 2) or 0)) end,
        range = function(rules) return rules.rpRecruits, rules.rpRecruitsMax end,
        check = function(player, unit, form)
            if Utils.toInt(form.models, 0) <= unit.modelCount then return false, "The new model count must be higher than " .. unit.modelCount .. "." end
            return fitsSupply(player, unit, Utils.toInt(form.points, unit.pointsCost))
        end,
        apply = function(_, unit, form)
            unit.modelCount = Utils.toInt(form.models, unit.modelCount)
            unit.pointsCost = math.max(0, Utils.toInt(form.points, unit.pointsCost))
            return unit.name .. " now has " .. unit.modelCount .. " models"
        end,
    },
}

--- "1-3 RP": what a Requisition can cost before a unit is chosen
-- @return string
function Requisitions.priceRange(req, rules)
    if not req.range then return req.cost(nil, nil, rules) .. " RP" end
    local low, high = req.range(rules)
    return (high > low and low .. "-" .. high or math.min(low, high)) .. " RP"
end

--- Get a core Requisition by id
function Requisitions.get(id)
    for _, r in ipairs(Requisitions.LIST) do
        if r.id == id then return r end
    end
    return nil
end

--- Buy a core Requisition
-- @param playerId string Buyer
-- @param id string Requisition id
-- @param unitId string|nil Unit it is used on (must be the buyer's)
-- @param form table Extra fields
-- @return boolean, string Success, and what happened or why not
function Requisitions.purchase(playerId, id, unitId, form)
    local c, req = Store.campaign, Requisitions.get(id)
    local player, unit = c.players[playerId], unitId and c.units[unitId] or nil
    form = form or {}
    if req.needsUnit then
        if not unit or unit.ownerId ~= playerId or unit.isFallen then return false, "Choose one of your units." end
        if req.eligible then
            local ok, reason = req.eligible(unit, c.ruleset)
            if not ok then return false, reason end
        end
    end
    if req.check then
        local ok, reason = req.check(player, unit, form)
        if not ok then return false, reason end
    end
    local cost = req.cost(player, unit, c.ruleset)
    local paid, reason = Campaign.spend(playerId, "RP", cost)
    if not paid then return false, reason end
    local result = req.apply(player, unit, form, c.ruleset)
    Campaign.log("force", player.name .. " bought " .. req.name .. " (" .. cost .. " RP): " .. result .. ".")
    return true, result .. "."
end

--- Buy a ruleset upgrade
-- @param playerId string Buyer
-- @param upgrade table { name, cost, currency, description }
-- @return boolean, string
function Requisitions.purchaseUpgrade(playerId, upgrade)
    local currency = Ruleset.currency(Store.campaign.ruleset, upgrade.currency)
    local player = Store.campaign.players[playerId]
    if not currency then return false, "This campaign has no resource called " .. upgrade.currency .. "." end
    local paid, reason = Campaign.spend(playerId, currency, upgrade.cost or 0)
    if not paid then return false, reason end
    table.insert(player.upgrades, { name = upgrade.name, cost = upgrade.cost or 0, currency = currency })
    Campaign.log("force", player.name .. " bought " .. upgrade.name .. " (" .. (upgrade.cost or 0) .. " " .. currency .. ").")
    return true, player.name .. " gains " .. upgrade.name .. "."
end

--- Take back the latest purchase of an upgrade, with its price
-- @return boolean, string
function Requisitions.returnUpgrade(playerId, name)
    local player = Store.campaign.players[playerId]
    for i = #player.upgrades, 1, -1 do
        local u = player.upgrades[i]
        if u.name == name then
            table.remove(player.upgrades, i)
            local back = u.currency == "RP" and Campaign.addRP(playerId, u.cost)
                or player.resources[u.currency] and Campaign.addResource(playerId, u.currency, u.cost) or 0
            local returned = back .. " " .. u.currency .. " returned"
            Campaign.log("force", player.name .. " gave back " .. name .. " (" .. returned .. ").")
            return true, name .. " was given back: " .. returned .. "."
        end
    end
    return false, player.name .. " does not have " .. name .. "."
end

return Requisitions
