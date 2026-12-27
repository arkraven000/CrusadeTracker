--[[
CRUSADE CAMPAIGN TRACKER - Campaign service
The only place that changes players, teams, units, resources and phases.
The UI calls these functions; it never edits the campaign directly.
]]

local Utils = require("src/core/Utils")
local Store = require("src/core/Store")
local DataModel = require("src/core/DataModel")
local Library = require("src/rules/Library")
local Ruleset = require("src/rules/Ruleset")
local Progression = require("src/crusade/Progression")

local Campaign = {}

local MAX_LOG = 400

--- Append to the campaign log (bounded)
-- @param kind string "battle" | "unit" | "force" | "campaign"
-- @param text string Message
function Campaign.log(kind, text)
    local c = Store.campaign
    if not c then return end
    table.insert(c.log, { date = os.time(), kind = kind, text = text })
    while #c.log > MAX_LOG do table.remove(c.log, 1) end
    Store.touch()
end

--- Log a change made with +/- buttons. Clicks on the same thing within two
--- minutes become one entry showing the total.
function Campaign.logChange(kind, key, amount, describe)
    if amount == 0 then return end
    local log = Store.campaign.log
    local last = log[#log]
    if last and last.key == key and os.time() - last.date < 120 then
        last.total = last.total + amount
        last.text = describe .. " " .. Utils.signed(last.total) .. "."
        if last.total == 0 then table.remove(log) end
        Store.touch()
        return
    end
    Campaign.log(kind, describe .. " " .. Utils.signed(amount) .. ".")
    last = log[#log]
    last.key, last.total = key, amount
end

--- "Ana's Line Squad": unit names repeat between forces
function Campaign.unitLabel(u)
    local owner = Store.campaign.players[u.ownerId]
    return (owner and owner.name .. "'s " or "") .. u.name
end

--- Create a campaign and make it live
-- @param setup table { name, description, rules, players = { {name,color,faction,team=index,...} } }
-- @return table Campaign
function Campaign.create(setup)
    local c = DataModel.createCampaign(setup.name, setup.rules)
    c.description = setup.description or ""
    Store.set(c)
    local teamIds = {}
    for i, name in ipairs(c.ruleset.teams) do
        local a = DataModel.createAlliance(name)
        a.order = i
        c.alliances[a.id] = a
        teamIds[i] = a.id
    end
    for _, p in ipairs(setup.players or {}) do
        local data = Utils.deepCopy(p)
        data.allianceId = teamIds[p.team or 0]
        Campaign.addPlayer(data)
    end
    Campaign.log("campaign", "Campaign started: " .. c.name .. " (" .. c.ruleset.name .. ")")
    return c
end

-- Lookups ---------------------------------------------------------------------

--- Players sorted by join order (stable for display)
-- @return table Array of players
function Campaign.players()
    local list = {}
    for _, p in pairs(Store.campaign.players) do list[#list + 1] = p end
    table.sort(list, function(a, b)
        if a.joinedDate ~= b.joinedDate then return a.joinedDate < b.joinedDate end
        if (a.order or 0) ~= (b.order or 0) then return (a.order or 0) < (b.order or 0) end
        return a.id < b.id
    end)
    return list
end

--- Teams in creation order
-- @return table Array of alliances
function Campaign.teams()
    local list = {}
    for _, a in pairs(Store.campaign.alliances) do list[#list + 1] = a end
    table.sort(list, function(a, b)
        if (a.order or 0) ~= (b.order or 0) then return (a.order or 0) < (b.order or 0) end
        return a.id < b.id
    end)
    return list
end

--- Living units of a player, in roster order
-- @param playerId string Player id
-- @return table Array of units
function Campaign.roster(playerId)
    local c, list = Store.campaign, {}
    for _, id in ipairs(c.players[playerId].orderOfBattle) do list[#list + 1] = c.units[id] end
    return list
end

--- Permanently destroyed units of a player
-- @param playerId string Player id
-- @return table Array of units
function Campaign.fallen(playerId)
    local list = {}
    for _, u in pairs(Store.campaign.units) do
        if u.ownerId == playerId and u.isFallen then list[#list + 1] = u end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

--- Supply used: always recalculated, never tracked incrementally
-- @param playerId string Player id
-- @return number Points
function Campaign.supplyUsed(playerId)
    local total = 0
    for _, u in ipairs(Campaign.roster(playerId)) do total = total + u.pointsCost end
    return total
end

--- Find the player record for a seat: by Steam id, else by colour when the
--- record has no Steam id. Someone else sitting in an absent player's seat is
--- not that player.
-- @param color string Seat colour
-- @param steamId string|nil Steam id
-- @return table|nil Player
function Campaign.playerForSeat(color, steamId)
    local byColor, byAccount = nil
    for _, p in ipairs(Campaign.players()) do
        if steamId and p.steamId == steamId then
            if p.color == color then return p end -- in hotseat every seat has the same id
            byAccount = byAccount or p
        end
        if p.color == color and (p.steamId == nil or steamId == nil) then byColor = byColor or p end
    end
    return byAccount or byColor
end

--- Which player, other than `except`, a Steam account belongs to
-- @return table|nil Player
function Campaign.playerForAccount(steamId, except)
    for _, p in ipairs(Campaign.players()) do
        if p ~= except and p.steamId == steamId then return p end
    end
    return nil
end

-- Players and teams -------------------------------------------------------------

--- Add a player
-- @param data table See DataModel.createPlayer
-- @return table|nil, string Player, or nil and the reason
function Campaign.addPlayer(data)
    local c = Store.campaign
    data.name = Utils.trim(data.name)
    if data.name == "" then return nil, "The player needs a name." end
    local count = 0
    for _, p in pairs(c.players) do
        count = count + 1
        if p.color == data.color then return nil, data.color .. " is already used by " .. p.name .. "." end
    end
    local p = DataModel.createPlayer(data, c.ruleset)
    p.order = count + 1
    c.players[p.id] = p
    Campaign.log("force", p.name .. " joined the crusade.")
    return p
end

--- First seat colour that no player uses
-- @param players table Array of { color }
-- @return string|nil
function Campaign.freeColor(players)
    for _, c in ipairs(Library.COLORS) do
        local used = false
        for _, p in ipairs(players) do used = used or p.color == c.name end
        if not used then return c.name end
    end
    return nil
end

--- Update a player's descriptive fields (steamId = false unlinks the account)
-- @param playerId string Player id
-- @param data table Fields to change
-- @return boolean, string
function Campaign.updatePlayer(playerId, data)
    local c = Store.campaign
    if data.name and Utils.trim(data.name) == "" then return false, "The player needs a name." end
    if data.color then
        for id, p in pairs(c.players) do
            if id ~= playerId and p.color == data.color then return false, data.color .. " is already used by " .. p.name .. "." end
        end
    end
    local p = c.players[playerId]
    local other = data.steamId and data.steamId ~= p.steamId and Campaign.playerForAccount(data.steamId, p)
    if other then return false, "That Steam account already plays as " .. other.name .. "." end
    for k, v in pairs(data) do p[k] = type(v) == "string" and Utils.trim(v) or v end
    if p.steamId == false then p.steamId = nil end
    Store.touch()
    return true
end

--- Remove a player, their units and their hold on the map
-- @param playerId string Player id
function Campaign.removePlayer(playerId)
    local c = Store.campaign
    if not c.players[playerId] then return end -- someone else was quicker
    local name = c.players[playerId].name
    for id, u in pairs(c.units) do
        if u.ownerId == playerId then c.units[id] = nil end
    end
    for _, hex in pairs(c.hexes) do
        if hex.controlledBy == playerId then hex.controlledBy = nil end
    end
    c.players[playerId] = nil
    Campaign.log("force", name .. " left the crusade.")
end

--- Put a player in a team
-- @param playerId string Player id
-- @param allianceId string|nil Team id, nil for none
function Campaign.setTeam(playerId, allianceId)
    Store.campaign.players[playerId].allianceId = allianceId
    Store.touch()
end

--- Add a team
-- @param name string Team name
-- @return table|nil, string
function Campaign.addTeam(name)
    name = Utils.trim(name)
    if name == "" then return nil, "The team needs a name." end
    local a = DataModel.createAlliance(name)
    a.order = #Campaign.teams() + 1
    Store.campaign.alliances[a.id] = a
    Campaign.log("campaign", "Team created: " .. name)
    return a
end

--- Rename a team
-- @return boolean, string
function Campaign.renameTeam(allianceId, name)
    name = Utils.trim(name)
    if name == "" then return false, "The team needs a name." end
    local a = Store.campaign.alliances[allianceId]
    if a.name ~= name then Campaign.log("campaign", a.name .. " is now called " .. name .. ".") end
    a.name = name
    return true
end

--- Remove a team; its players become unaligned
-- @param allianceId string Team id
function Campaign.removeTeam(allianceId)
    local c = Store.campaign
    for i, t in ipairs(Campaign.teams()) do if t.id == allianceId then Ruleset.dropTeam(c.ruleset, i) break end end
    for _, p in pairs(c.players) do
        if p.allianceId == allianceId then p.allianceId = nil end
    end
    for _, s in ipairs(c.sites) do
        if s.controlledBy == allianceId then s.controlledBy = nil end
    end
    Campaign.log("campaign", "Team removed: " .. c.alliances[allianceId].name)
    c.alliances[allianceId] = nil
end

--- Are two players on the same team?
function Campaign.sameTeam(idA, idB)
    local a, b = Store.campaign.players[idA], Store.campaign.players[idB]
    return a and b and a.allianceId ~= nil and a.allianceId == b.allianceId or false
end

-- Requisition points and resources ------------------------------------------------

--- How much of an RP gain or loss the player can take
-- @return number
function Campaign.rpRoom(playerId, amount)
    local rules, before = Store.campaign.ruleset, Store.campaign.players[playerId].requisitionPoints
    local cap = rules.maxRP > 0 and math.max(rules.maxRP, before) or nil
    return Utils.clamp(before + amount, 0, cap) - before
end

--- Add or spend RP, respecting the cap
-- @param playerId string Player id
-- @param amount number Change
-- @return number Change actually applied
function Campaign.addRP(playerId, amount)
    local p = Store.campaign.players[playerId]
    amount = Campaign.rpRoom(playerId, amount)
    p.requisitionPoints = p.requisitionPoints + amount
    Store.touch()
    return amount
end

--- Change a custom resource (never below zero)
-- @param playerId string Player id
-- @param name string Resource name
-- @param amount number Change
-- @return number Change actually applied
function Campaign.addResource(playerId, name, amount)
    local p = Store.campaign.players[playerId]
    local before = p.resources[name] or 0
    p.resources[name] = math.max(0, before + amount)
    Store.touch()
    return p.resources[name] - before
end

--- Change a player's campaign points
function Campaign.addCampaignPoints(playerId, amount)
    local p = Store.campaign.players[playerId]
    p.campaignPoints = math.max(0, p.campaignPoints + amount)
    Store.touch()
end

--- Corrections made by hand. Unlike the functions above they are logged, so the
--- log can explain the standings.
function Campaign.correctRP(playerId, amount)
    Campaign.logChange("force", "rp" .. playerId, Campaign.addRP(playerId, amount), Store.campaign.players[playerId].name .. "'s RP corrected by")
end

function Campaign.correctResource(playerId, name, amount)
    Campaign.logChange("force", "res" .. playerId .. name, Campaign.addResource(playerId, name, amount), Store.campaign.players[playerId].name .. "'s " .. name .. " corrected by")
end

function Campaign.correctCampaignPoints(playerId, amount)
    local p = Store.campaign.players[playerId]
    local before = p.campaignPoints
    Campaign.addCampaignPoints(playerId, amount)
    Campaign.logChange("campaign", "cp" .. playerId, p.campaignPoints - before, p.name .. "'s campaign points corrected by")
end

function Campaign.correctTeamPoints(allianceId, amount)
    local a = Store.campaign.alliances[allianceId]
    local before = a.campaignPoints
    a.campaignPoints = math.max(0, before + amount)
    Campaign.logChange("campaign", "team" .. allianceId, a.campaignPoints - before, a.name .. "'s team bonus changed by")
end

--- Choose a player's stance (nil for none)
function Campaign.setStance(playerId, name)
    local p = Store.campaign.players[playerId]
    p.stance = name
    Campaign.log("force", p.name .. (name and "'s stance is " .. name or " has no stance") .. ".")
end

--- Balance of a currency: "RP" or a resource name
function Campaign.balance(playerId, currency)
    local p = Store.campaign.players[playerId]
    if currency == "RP" then return p.requisitionPoints end
    return p.resources[currency] or 0
end

--- Spend RP or a resource, refusing when short
-- @return boolean, string
function Campaign.spend(playerId, currency, cost)
    local have = Campaign.balance(playerId, currency)
    if have < cost then return false, "That costs " .. cost .. " " .. currency .. "; you have " .. have .. "." end
    if currency == "RP" then Campaign.addRP(playerId, -cost) else Campaign.addResource(playerId, currency, -cost) end
    return true
end

--- Make every player hold every resource in the ruleset (after editing it)
function Campaign.syncResources()
    local c = Store.campaign
    for _, p in pairs(c.players) do
        for _, r in ipairs(c.ruleset.resources) do
            if p.resources[r.name] == nil then p.resources[r.name] = r.start or 0 end
        end
    end
    Store.touch()
end

--- An entry in one of the ruleset's lists was renamed or reworded: bring
--- everything recorded under the old name along.
-- @param listKey string Ruleset list, e.g. "resources"
-- @param old string Name before
-- @param entry table The entry as it is now
function Campaign.renameListEntry(listKey, old, entry)
    local c, new = Store.campaign, entry.name
    local function move(t) if old ~= new and t[old] ~= nil then t[new], t[old] = t[old], nil end end
    local function reword(list, category)
        for _, x in ipairs(list) do
            if x.name == old and (category == nil or x.category == category) then x.name, x.description, x.tier = new, entry.description, entry.tier or x.tier end
        end
    end
    for _, p in pairs(c.players) do
        if listKey == "resources" then
            move(p.resources)
            if p.resources[new] == nil then p.resources[new] = 0 end
            for _, u in ipairs(p.upgrades) do if u.currency == old then u.currency = new end end
        elseif listKey == "stances" and p.stance == old then
            p.stance = new
        elseif listKey == "upgrades" then
            for _, u in ipairs(p.upgrades) do if u.name == old then u.name = new end end
        elseif listKey == "cards" then
            for _, card in ipairs(p.cards) do if card.name == old then card.name, card.kind, card.description = new, entry.kind, entry.description end end
            for i, name in ipairs(p.relicDraw and p.relicDraw.options or {}) do if name == old then p.relicDraw.options[i] = new end end
        end
    end
    for _, u in pairs(c.units) do
        if listKey == "unitTallies" then move(u.combatTallies.custom)
        elseif listKey == "scars" then reword(u.battleScars)
        elseif listKey == "traits" then reword(u.battleHonours, "Battle Trait")
        elseif listKey == "relics" then reword(u.battleHonours, "Crusade Relic") end
    end
    if listKey == "locations" then
        if c.location == old then c.location = new end
        for _, e in ipairs(c.phaseResults) do if e.location == old then e.location = new end end
    end
    if listKey == "resources" then
        for _, b in ipairs(c.battles) do
            for _, change in pairs(b.undo and b.undo.players or {}) do move(change.resources) end
        end
    end
    if old ~= new then Campaign.log("campaign", old .. " is now called " .. new .. ".") end
    Store.touch()
end

-- Units ---------------------------------------------------------------------------

-- Crusade cards need unique names within a force.
local function nameTaken(playerId, name, except)
    for _, u in ipairs(Campaign.roster(playerId)) do
        if u.id ~= except and u.name:lower() == name:lower() then return true end
    end
    return false
end

-- "Terminators" becomes "Terminators 2".
local function freeName(playerId, base, except)
    local name, n = base, 1
    while nameTaken(playerId, name, except) do
        n = n + 1
        name = base .. " " .. n
    end
    return name
end

--- Would units worth this many points take the force over its Supply Limit?
-- @return number Points over (0 when it fits)
function Campaign.overSupply(playerId, points)
    if Ruleset.isDominatus(Store.campaign.ruleset) then return 0 end -- armies are mustered for each battle
    return math.max(0, Campaign.supplyUsed(playerId) + points - Store.campaign.players[playerId].supplyLimit)
end

--- Add a unit to an Order of Battle
-- @param playerId string Player id
-- @param data table See DataModel.createUnit
-- @return table|nil, string Unit, or nil and the reason
function Campaign.addUnit(playerId, data)
    local c = Store.campaign
    data.name = Utils.trim(data.name)
    if data.name == "" then return nil, "The unit needs a name." end
    data.name = freeName(playerId, data.name)
    local u = DataModel.createUnit(playerId, data)
    c.units[u.id] = u
    table.insert(c.players[playerId].orderOfBattle, u.id)
    Campaign.log("unit", c.players[playerId].name .. " added " .. u.name .. " (" .. u.pointsCost .. " pts).")
    return u
end

--- Edit a unit's card
-- @param unitId string Unit id
-- @param data table Fields to change
-- @return boolean, string
function Campaign.updateUnit(unitId, data)
    local u, rules = Store.campaign.units[unitId], Store.campaign.ruleset
    if data.name ~= nil and Utils.trim(data.name) == "" then return false, "The unit needs a name." end
    if data.name ~= nil and not u.isFallen and nameTaken(u.ownerId, Utils.trim(data.name), unitId) then
        return false, "There is already a unit called " .. Utils.trim(data.name) .. " in this force."
    end
    for k, v in pairs(data) do u[k] = type(v) == "string" and Utils.trim(v) or v end
    if u.isEpicHero then u.canGainXP = false end
    Progression.refreshRank(u, rules)
    Store.touch()
    return true
end

--- Delete a unit entirely (a mistake, or leaving the force)
-- @param unitId string Unit id
function Campaign.deleteUnit(unitId)
    local c = Store.campaign
    local u = c.units[unitId]
    if not u then return end
    Utils.removeValue(c.players[u.ownerId].orderOfBattle, unitId)
    c.units[unitId] = nil
    Campaign.log("unit", u.name .. " was removed from " .. c.players[u.ownerId].name .. "'s force.")
end

--- Take a unit off the roster but keep its card
-- @param unitId string Unit id
-- @param retired boolean It left the force; otherwise it was permanently destroyed
function Campaign.killUnit(unitId, retired)
    local c = Store.campaign
    local u = c.units[unitId]
    u.isFallen, u.isRetired = true, retired or nil
    Utils.removeValue(c.players[u.ownerId].orderOfBattle, unitId)
    Campaign.log("unit", Campaign.unitLabel(u) .. (retired and " retired." or " was permanently destroyed."))
end

--- Put a destroyed or retired unit back on the roster
-- @param unitId string Unit id
function Campaign.returnUnit(unitId)
    local c = Store.campaign
    local u = c.units[unitId]
    if not u.isFallen then return end
    u.name = freeName(u.ownerId, u.name)
    u.isFallen, u.isRetired = false, nil
    table.insert(c.players[u.ownerId].orderOfBattle, unitId)
    Progression.refreshRank(u, c.ruleset)
    Campaign.log("unit", Campaign.unitLabel(u) .. " is back on the roster.")
end

--- Is a relic already carried by any unit in the player's force?
-- @return table|nil Unit carrying it
function Campaign.relicHolder(playerId, relicName)
    for _, u in ipairs(Campaign.roster(playerId)) do
        for _, h in ipairs(u.battleHonours) do
            if h.category == "Crusade Relic" and h.name:lower() == relicName:lower() then return u end
        end
    end
    return nil
end

--- Give an honour to a unit
-- @param unitId string Unit id
-- @param honour table Honour data
-- @param bonus boolean Awarded outside a rank-up
-- @return boolean, string
function Campaign.addHonour(unitId, honour, bonus)
    local c = Store.campaign
    local u = c.units[unitId]
    if honour.category == "Crusade Relic" then
        local holder = Campaign.relicHolder(u.ownerId, Utils.trim(honour.name))
        if holder then return false, holder.name .. " already carries " .. honour.name .. "." end
    end
    local ok, reason = Progression.addHonour(u, honour, c.ruleset, bonus)
    if ok then Campaign.log("unit", Campaign.unitLabel(u) .. " gained " .. honour.name .. " (" .. honour.category .. ").") end
    return ok, reason
end

--- Remove an honour from a unit
-- @param refund boolean Give the rank-up choice back (it was picked by mistake).
-- Without it the honour is lost, as when its weapon is replaced.
function Campaign.removeHonour(unitId, honourId, refund)
    local u = Store.campaign.units[unitId]
    local h = Progression.removeHonour(u, honourId)
    if h and refund and h.fromRank then
        u.honoursTaken = math.max(0, u.honoursTaken - 1)
        Progression.refreshRank(u, Store.campaign.ruleset)
    end
    if h then Campaign.log("unit", Campaign.unitLabel(u) .. " lost " .. h.name .. ".") end
end

--- Give a scar to a unit
-- @return boolean, string
function Campaign.addScar(unitId, scarName)
    local u = Store.campaign.units[unitId]
    local ok, reason = Progression.addScar(u, scarName, Store.campaign.ruleset)
    if ok then Campaign.log("unit", Campaign.unitLabel(u) .. " gained the scar " .. scarName .. ".") end
    return ok, reason
end

--- Remove a scar from a unit
function Campaign.removeScar(unitId, scarId)
    local u = Store.campaign.units[unitId]
    local s = Progression.removeScar(u, scarId)
    if s then Campaign.log("unit", Campaign.unitLabel(u) .. " recovered from " .. s.name .. ".") end
end

--- Manual XP change (agenda rewards, corrections)
function Campaign.adjustXP(unitId, amount)
    local u = Store.campaign.units[unitId]
    local applied, ranks = Progression.addXP(u, amount, Store.campaign.ruleset)
    Campaign.logChange("unit", "xp" .. unitId, applied, Campaign.unitLabel(u) .. " had its XP corrected by")
    if ranks > 0 then Campaign.log("unit", Campaign.unitLabel(u) .. " is now " .. Progression.rankName(u) .. ".") end
    Store.touch()
    return applied
end

--- Manual tally change. key is "unitsDestroyed", "battlesParticipated", "timesDestroyed" or a custom tally name
-- @return string|nil Something the player should know
function Campaign.adjustTally(unitId, key, amount, custom)
    local u = Store.campaign.units[unitId]
    local t = custom and u.combatTallies.custom or u.combatTallies
    local before = t[key] or 0
    t[key] = math.max(0, before + amount)
    local label = ({ unitsDestroyed = "kills", battlesParticipated = "battles", timesDestroyed = "times destroyed" })[key]
    Campaign.logChange("unit", "tally" .. unitId .. key, t[key] - before, Campaign.unitLabel(u) .. ": " .. (not custom and label or key))
    local rules = Store.campaign.ruleset
    if key == "unitsDestroyed" and not custom and u.canGainXP and math.floor(t[key] / rules.killsPerXP) ~= math.floor(before / rules.killsPerXP) then
        return "That passes a kill milestone (every " .. rules.killsPerXP .. "). Corrections give no XP: use Adjust XP if it is owed."
    end
end

--- Take a unit's Enhancement away, with its points
function Campaign.removeEnhancement(unitId)
    local u = Store.campaign.units[unitId]
    if not u.enhancement then return end
    Campaign.log("unit", Campaign.unitLabel(u) .. " no longer has " .. u.enhancement.name .. ".")
    u.pointsCost = math.max(0, u.pointsCost - (u.enhancement.pointsCost or 0))
    u.enhancement = nil
end

--- Units with a rank-up honour still to choose
-- @return table Array of units
function Campaign.unitsAwaitingHonours()
    local list = {}
    for _, p in ipairs(Campaign.players()) do
        for _, u in ipairs(Campaign.roster(p.id)) do
            if u.pendingHonours > 0 then list[#list + 1] = u end
        end
    end
    return list
end

--- Pass up a rank-up honour (the unit is at its maximum, or declines)
function Campaign.skipHonour(unitId)
    local u = Store.campaign.units[unitId]
    if u.pendingHonours > 0 then
        Progression.takeRankHonour(u)
        Campaign.log("unit", Campaign.unitLabel(u) .. " passed up a Battle Honour.")
    end
end

--- Change one rule mid-campaign and bring every unit's rank into line
-- @return boolean, string
function Campaign.setRule(key, value)
    local c = Store.campaign
    if key == "phases" and value > 0 and value < c.currentPhase then return false, Ruleset.phaseWord(c.ruleset) .. " " .. c.currentPhase .. " has already begun." end
    local ok, reason = Ruleset.setField(c.ruleset, key, value)
    if ok then
        for _, u in pairs(c.units) do
            if not u.isFallen then Progression.refreshRank(u, c.ruleset) end
        end
        Store.touch()
    end
    return ok, reason
end

--- Put another ruleset into the campaign being played. Teams, players, units and
--- results stay; what players already bought or earned stays too.
-- @param rules table Complete ruleset (from Ruleset.read or Ruleset.create)
-- @return boolean, string
function Campaign.replaceRules(rules)
    local c = Store.campaign
    if rules.mode ~= c.ruleset.mode then return false, "Those rules are for another kind of campaign. Start a new campaign with them." end
    if rules.phases > 0 and rules.phases < c.currentPhase then return false, "Those rules end after " .. rules.phases .. ", but " .. c.currentPhase .. " has already begun." end
    rules = Utils.deepCopy(rules)
    if #Campaign.teams() > 0 then
        rules.teams = {}
        for i, t in ipairs(Campaign.teams()) do rules.teams[i] = t.name end
    end
    c.ruleset = rules
    for _, u in pairs(c.units) do if not u.isFallen then Progression.refreshRank(u, rules) end end
    Campaign.syncResources()
    Campaign.log("campaign", "The rules were replaced by \"" .. rules.name .. "\".")
    return true, "The campaign now uses \"" .. rules.name .. "\"."
end

-- Phases and sites ------------------------------------------------------------------

--- Move to another round / phase
function Campaign.setPhase(phase)
    local c = Store.campaign
    local max = c.ruleset.phases > 0 and c.ruleset.phases or nil
    phase = Utils.clamp(phase, 1, max)
    if phase ~= c.currentPhase then
        c.currentPhase = phase
        Campaign.log("campaign", Ruleset.phaseWord(c.ruleset) .. " " .. phase .. " begins.")
    end
end

--- Add a strategic site
function Campaign.addSite(name)
    name = Utils.trim(name)
    if name == "" then return false, "The site needs a name." end
    table.insert(Store.campaign.sites, { id = Utils.newId("site"), name = name, level = 1, controlledBy = nil })
    Store.touch()
    return true
end

--- Change a site's level or the team holding it
-- @param site table Site
-- @param level number Level 0-10
-- @param allianceId string|nil Holder
function Campaign.updateSite(site, level, allianceId)
    local c = Store.campaign
    if allianceId ~= site.controlledBy then
        Campaign.log("campaign", site.name .. (allianceId and " is held by " .. c.alliances[allianceId].name or " is unclaimed") .. ".")
    end
    Campaign.logChange("campaign", "site" .. site.id, level - site.level, site.name .. " level")
    site.level, site.controlledBy = level, allianceId
    Store.touch()
end

--- Remove a strategic site
function Campaign.removeSite(site)
    if Utils.removeValue(Store.campaign.sites, site) then Campaign.log("campaign", site.name .. " was removed.") end
end

-- The campaign itself ------------------------------------------------------------------

--- Rename or describe the campaign
-- @return boolean, string
function Campaign.setDetails(name, description)
    name = Utils.trim(name)
    if name == "" then return false, "The campaign needs a name." end
    Store.campaign.name, Store.campaign.description = name, Utils.trim(description)
    Store.touch()
    return true
end

--- Limit players to their own force, or let everyone change everything
function Campaign.setLocked(locked)
    if Store.campaign.settings.locked == locked then return end
    Store.campaign.settings.locked = locked
    Campaign.log("campaign", locked and "The campaign was locked." or "The campaign was unlocked.")
end

--- Draw the map on the table too, or stop
function Campaign.setTableMap(on)
    Store.campaign.settings.tableMap = on
    Store.touch()
end

--- Close the campaign with its result, or reopen it (result = nil)
-- @param result string|nil e.g. "Team One wins"
function Campaign.finish(result)
    Store.campaign.finished = result
    Campaign.log("campaign", result and "Campaign finished: " .. result .. "." or "The campaign was reopened.")
end

--- Relics on offer: the ruleset's own first, then the generic ones
function Campaign.relics()
    local list = {}
    for _, r in ipairs(Store.campaign.ruleset.relics) do list[#list + 1] = r end
    for _, r in ipairs(Library.RELICS) do list[#list + 1] = r end
    return list
end

return Campaign
