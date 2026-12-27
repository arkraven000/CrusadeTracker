--[[
CRUSADE CAMPAIGN TRACKER - Campaign check
Looks for data that breaks the campaign's own rules. Reports; never edits.
]]

local Store = require("src/core/Store")
local Campaign = require("src/crusade/Campaign")
local Progression = require("src/crusade/Progression")
local Library = require("src/rules/Library")
local Ruleset = require("src/rules/Ruleset")

local Validator = {}

--- Check the live campaign
-- @return table Array of problem descriptions (empty when clean)
function Validator.check()
    local c, issues = Store.campaign, {}
    local rules = c.ruleset
    local function add(text) issues[#issues + 1] = text end
    for n = 3, 5 do
        if rules["rank" .. n] <= rules["rank" .. (n - 1)] then add("Rank thresholds are out of order.") break end
    end
    for _, p in ipairs(Campaign.players()) do
        local used = Campaign.supplyUsed(p.id)
        if used > p.supplyLimit and not Ruleset.isDominatus(rules) then add(p.name .. " is over their Supply Limit (" .. used .. " of " .. p.supplyLimit .. ").") end
        if rules.maxRP > 0 and p.requisitionPoints > rules.maxRP then add(p.name .. " has more than " .. rules.maxRP .. " RP.") end
        if p.battleTally ~= p.victories + p.losses + p.draws then add(p.name .. "'s results do not add up to their battle tally.") end
        if p.agendaCards > rules.agendaMax then add(p.name .. " has more than " .. rules.agendaMax .. " Agenda Achieved cards.") end
        for i, card in ipairs(p.cards) do
            for j = 1, i - 1 do if p.cards[j].name == card.name then add(p.name .. " has the card " .. card.name .. " twice.") end end
        end
        local relics = {}
        for _, u in ipairs(Campaign.roster(p.id)) do
            if #u.battleHonours > Progression.honourCap(u, rules) then add(u.name .. " has too many Battle Honours.") end
            if #u.battleScars > rules.maxScars then add(u.name .. " has too many Battle Scars.") end
            if u.rank ~= Progression.rankFor(u, rules) then add(u.name .. "'s rank does not match its XP.") end
            if not u.canGainXP and #u.battleHonours + #u.battleScars > 0 then add(u.name .. " should not have honours or scars.") end
            for _, h in ipairs(u.battleHonours) do
                if h.category == "Crusade Relic" then
                    if not u.isCharacter then add(u.name .. " carries a relic but is not a CHARACTER.") end
                    if relics[h.name:lower()] then add(h.name .. " appears twice in " .. p.name .. "'s force.") end
                    relics[h.name:lower()] = true
                    local tier = Library.find(Library.RELIC_TIERS, h.tier)
                    if tier and u.rank < tier.rank then add(u.name .. " is below the rank for " .. h.name .. ".") end
                end
            end
        end
    end
    return issues
end

return Validator
