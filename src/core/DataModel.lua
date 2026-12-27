--[[
CRUSADE CAMPAIGN TRACKER - Data model
Factories for every stored entity. All state is plain JSON-safe data:
keyed tables use string keys, arrays are dense.
]]

local Utils = require("src/core/Utils")
local Ruleset = require("src/rules/Ruleset")

local DataModel = {}

--- Bump when the stored shape changes; Store.migrate upgrades older data.
DataModel.SCHEMA = 2

--- Create a campaign
-- @param name string Campaign name
-- @param rules table Ruleset (from Ruleset.create)
-- @return table Campaign
function DataModel.createCampaign(name, rules)
    return {
        id = Utils.newId("c"),
        schema = DataModel.SCHEMA,
        name = name,
        description = "",
        createdDate = os.time(),
        ruleset = rules,
        currentPhase = 1,
        phaseResults = {}, -- array of closed phases (see Phases.close), oldest first
        location = nil,  -- Dominatus: name of the location fought over in this phase
        players = {},    -- keyed by player id
        alliances = {},  -- keyed by alliance id (teams)
        units = {},      -- keyed by unit id (includes fallen units)
        battles = {},    -- array, oldest first
        log = {},        -- array, oldest first
        sites = {},      -- array of strategic sites
        drafts = {},     -- battle being entered, keyed by seat colour (survives a reload)
        hexes = {},      -- keyed "column,row"
        settings = { locked = false, tableMap = false },
    }
end

--- Create a player's Crusade force
-- @param data table name, color, faction, forceName, detachment, steamId, allianceId
-- @param rules table Ruleset
-- @return table Player
function DataModel.createPlayer(data, rules)
    local player = {
        id = Utils.newId("p"),
        name = data.name,
        color = data.color,
        steamId = data.steamId,
        faction = data.faction or "",
        forceName = data.forceName or "",
        detachment = data.detachment or "",
        allianceId = data.allianceId,
        supplyLimit = rules.startingSupply,
        requisitionPoints = rules.startingRP,
        battleTally = 0, victories = 0, draws = 0, losses = 0,
        campaignPoints = 0,
        resources = {},      -- keyed by resource name
        upgrades = {},       -- array of { name, cost, currency }
        stance = nil,
        cards = {},          -- Dominatus: upgrade cards, array of { id, name, kind, description, phase, gained }
        agendaCards = 0,     -- Dominatus: Agenda Achieved cards in this phase
        relicDraw = nil,     -- Dominatus: { phase, options } to choose a Relic from
        mapHex = nil,        -- "column,row" of the army token
        movedRound = nil,    -- round in which the army last moved
        orderOfBattle = {},  -- array of unit ids
        joinedDate = os.time(),
    }
    for _, r in ipairs(rules.resources) do player.resources[r.name] = r.start or 0 end
    return player
end

--- Create a unit (Crusade card)
-- @param ownerId string Player id
-- @param data table Unit fields
-- @return table Unit
function DataModel.createUnit(ownerId, data)
    local neverGainsXP = data.isEpicHero or data.isFortification or data.isSwarm or false
    return {
        id = Utils.newId("u"),
        ownerId = ownerId,
        name = data.name,
        unitType = data.unitType or "",
        pointsCost = data.pointsCost or 0,  -- total, including any Enhancement
        modelCount = data.modelCount or 1,
        equipment = data.equipment or "",
        notes = data.notes or "",
        isCharacter = data.isCharacter or false,
        isTitanic = data.isTitanic or false,
        isEpicHero = data.isEpicHero or false,
        isBattleline = data.isBattleline or false,
        canGainXP = not neverGainsXP and data.canGainXP ~= false,
        experiencePoints = 0,
        rank = 1,
        pendingHonours = 0,  -- rank-ups with no honour chosen yet
        honoursTaken = 0,    -- rank-ups already spent
        hasLegendaryVeterans = false,
        combatTallies = { battlesParticipated = 0, unitsDestroyed = 0, timesDestroyed = 0, custom = {} },
        battleHonours = {},  -- array of { id, category, name, description, tier, weapon }
        battleScars = {},    -- array of { id, name, description }
        enhancement = data.enhancement,  -- one object { name, pointsCost } or nil, never an array
        isFallen = false,    -- permanently destroyed; kept for history
        createdDate = os.time(),
    }
end

--- Create a team
-- @param name string Team name
-- @return table Alliance
function DataModel.createAlliance(name)
    return { id = Utils.newId("a"), name = name, campaignPoints = 0, createdDate = os.time() }
end

--- Create a map hex
-- @return table Hex
function DataModel.createHex()
    return { name = "", active = true, controlledBy = nil, notes = "" }
end

--- Create an empty battle draft (see Battle.newDraft)
-- @return table Draft
function DataModel.createDraft()
    return { step = 1, size = "Strike Force", mission = "", notes = "", participants = {},
             kills = {}, destroyed = {}, marked = {}, bonusXP = {}, outOfAction = {}, upgrades = {} }
end

--- Create an empty battle record. Also fills gaps in records from older saves.
-- @return table Battle
function DataModel.createBattle()
    return { size = "", mission = "", notes = "", phase = 1, participants = {}, kills = {}, destroyed = {}, marked = {},
             xp = {}, outOfAction = {}, unitNames = {}, upgrades = {} }
end

return DataModel
