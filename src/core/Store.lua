--[[
CRUSADE CAMPAIGN TRACKER - Store
Owns the one live campaign and its saved form.

The whole campaign is the script state TTS saves with the table: no field
whitelist and no helper objects, so nothing can be dropped. TTS asks for that
state about every 10 seconds (rewind checkpoints), so the encoded text is cached
and only rebuilt after a change.
]]

local Utils = require("src/core/Utils")
local DataModel = require("src/core/DataModel")
local Ruleset = require("src/rules/Ruleset")

local Store = {
    campaign = nil,
    loadError = nil,   -- set when saved data could not be read
    onFailure = nil,   -- called once when the campaign cannot be encoded
}

local cached = ""      -- last good encoded state
local dirty = false
local EMPTY = '{"app":"CrusadeTracker"}'

--- Mark the campaign as changed since it was last encoded
function Store.touch() dirty = true end

--- Make a campaign the live one (new, loaded or imported)
-- @param campaign table|nil Campaign
function Store.set(campaign)
    Store.campaign = campaign
    Store.loadError = nil
    dirty = true
end

--- Encode a campaign in the envelope used by saves, backups and exports
-- @param campaign table Campaign
-- @return string|nil JSON
function Store.encode(campaign)
    local ok, text = pcall(JSON.encode, { app = "CrusadeTracker", schema = DataModel.SCHEMA, campaign = campaign })
    return ok and text or nil
end

--- State string for TTS onSave. Never returns less than was last saved:
--- unreadable data is handed back untouched rather than being overwritten.
-- @return string
function Store.serialize()
    if Store.loadError or not dirty then return cached end
    if not Store.campaign then
        -- Not "": an empty answer might leave the ended campaign in the save.
        cached = EMPTY
    else
        local text = Store.encode(Store.campaign)
        if not text then
            log("Crusade Tracker: the campaign could not be encoded; the last good save is kept.")
            if Store.onFailure then Store.onFailure() Store.onFailure = nil end
            return cached
        end
        cached = text
    end
    dirty = false
    return cached
end

--- Decode a save, backup or export
-- @param text string JSON text
-- @return table|nil, string Campaign, or nil and the reason
function Store.decode(text)
    text = Utils.trim(text)
    if text == "" then return nil, "There is no campaign data." end
    local ok, data = pcall(JSON.decode, text)
    if not ok or type(data) ~= "table" then return nil, "The text is not valid campaign data." end
    local campaign = data.campaign or data
    if type(campaign) ~= "table" or type(campaign.name) ~= "string" or type(campaign.players) ~= "table" then
        return nil, "The data does not contain a campaign."
    end
    campaign.schema = tonumber(campaign.schema) or tonumber(data.schema) or 1
    if campaign.schema > DataModel.SCHEMA then
        return nil, "This campaign was saved by a newer version of Crusade Tracker."
    end
    local migrated, result = pcall(Store.migrate, campaign)
    if not migrated then return nil, "The campaign data is damaged." end
    return result
end

--- Load state passed to onLoad
-- @param text string|nil Saved state
-- @return boolean True when a campaign is live
function Store.load(text)
    Store.campaign, Store.loadError, dirty = nil, nil, false
    cached = text or ""
    if cached == "" or cached == EMPTY then return false end
    local campaign, reason = Store.decode(cached)
    if not campaign then
        Store.loadError = reason
        return false
    end
    Store.campaign = campaign
    return true
end

--- The saved text exactly as it was loaded or last written
function Store.raw() return cached end

--- Give up on unreadable data so a new campaign can be started
function Store.discardUnreadable()
    Store.loadError = nil
    dirty = true
end

--- Upgrade any older or partial campaign to the current shape, in place.
-- Every step says which version it upgrades from; later ones go after it as
-- `if from < 3 then`. Fields that only need a default need no step.
-- @param c table Campaign
-- @return table Campaign
function Store.migrate(c)
    local from = c.schema or 1
    local old = from < 2
    if old then
        c.ruleset = Ruleset.create(({ tyrannic_war = "tyrannic", pariah_nexus = "pariah", nachmund = "nachmund", armageddon = "armageddon" })[c.crusadeSupplement] or "core11")
        c.ruleset.teams = {}
        c.currentPhase = c.currentCampaignPhase or 1
        if type(c.mapConfig) == "table" then
            local d = c.mapConfig.dimensions or {}
            c.ruleset.map = { enabled = true, width = Utils.clamp(d.width or 7, 3, 10), height = Utils.clamp(d.height or 6, 3, 9) }
            c.hexes = {}
            for key, hex in pairs(c.mapConfig.hexes or {}) do
                if type(hex) == "table" then
                    c.hexes[key] = { name = hex.name or "", active = hex.active ~= false, controlledBy = hex.controlledBy, notes = hex.notes or "" }
                end
            end
        end
        c.mapConfig, c.crusadeSupplement, c.supplementConfig, c.missionPackResources = nil, nil, nil, nil
    end
    c.ruleset = Ruleset.complete(c.ruleset)
    Utils.fillDefaults(c, DataModel.createCampaign(c.name, c.ruleset))

    local playerDefaults = DataModel.createPlayer({ name = "Player", color = "White" }, c.ruleset)
    playerDefaults.id, playerDefaults.resources = nil, nil
    for id, p in pairs(c.players) do
        Utils.fillDefaults(p, playerDefaults)
        p.id, p.resources = id, p.resources or {}
        for _, r in ipairs(c.ruleset.resources) do
            p.resources[r.name] = tonumber(p.resources[r.name]) or r.start or 0
        end
        if old then
            for _, name in ipairs(p.crusadeBlessings or {}) do table.insert(p.upgrades, { name = name, cost = 0, currency = "RP" }) end
            p.crusadeBlessings = nil
        end
        if p.allianceId and not c.alliances[p.allianceId] then p.allianceId = nil end
    end
    for id, a in pairs(c.alliances) do
        a.id, a.campaignPoints = id, a.campaignPoints or 0
        if old then
            for _, playerId in ipairs(a.members or {}) do
                if c.players[playerId] then c.players[playerId].allianceId = id end
            end
            a.members = nil
        end
    end

    local unitDefaults = DataModel.createUnit("", { name = "Unit" })
    unitDefaults.id, unitDefaults.ownerId = nil, nil
    for id, u in pairs(c.units) do
        if type(u.equipment) == "table" then
            local names = {}
            for _, e in ipairs(u.equipment) do names[#names + 1] = type(e) == "table" and tostring(e.name or "") or tostring(e) end
            u.equipment = table.concat(names, ", ")
        end
        if old then
            if u.pendingHonourSelection then u.pendingHonours = 1 end
            u.honoursTaken = math.max(0, (u.rank or 1) - 1 - (u.pendingHonours or 0))
            if type(u.combatTallies) == "table" then u.combatTallies.custom, u.combatTallies.customTallies = u.combatTallies.customTallies or {}, nil end
            u.pendingHonourSelection, u.weaponModifications, u.crusadeRelics = nil, nil, nil
        end
        Utils.fillDefaults(u, unitDefaults)
        u.id = id
        for _, h in ipairs(u.battleHonours) do
            h.id, h.weapon = h.id or Utils.newId("h"), h.weapon or h.weaponName
        end
        for _, s in ipairs(u.battleScars) do s.id = s.id or Utils.newId("s") end
    end

    -- Rosters must list exactly the living units their owner has.
    for id, p in pairs(c.players) do
        local seen, roster = {}, {}
        for _, unitId in ipairs(p.orderOfBattle) do
            local u = c.units[unitId]
            if u and not u.isFallen and u.ownerId == id and not seen[unitId] then
                seen[unitId] = true
                roster[#roster + 1] = unitId
            end
        end
        for unitId, u in pairs(c.units) do
            if u.ownerId == id and not u.isFallen and not seen[unitId] then roster[#roster + 1] = unitId end
        end
        p.orderOfBattle = roster
    end
    for id, u in pairs(c.units) do
        if not c.players[u.ownerId] then c.units[id] = nil end
    end
    if old then
        for n, b in ipairs(c.battles) do
            local participants = {}
            b.number, b.date, b.size, b.hex = n, b.timestamp, b.battleSize, b.hexLocation
            b.kills, b.destroyed, b.marked = {}, {}, {}
            for id, t in pairs(b.combatTallies or {}) do if (tonumber(t.killsThisBattle) or 0) > 0 then b.kills[id] = tonumber(t.killsThisBattle) end end
            for _, list in pairs(b.destroyedUnits or {}) do for _, id in ipairs(list) do b.destroyed[id] = true end end
            for _, id in pairs(b.markedForGreatness or {}) do b.marked[id] = true end
            b.combatTallies, b.destroyedUnits, b.markedForGreatness, b.outOfAction = nil, nil, nil, nil
            for _, part in ipairs(b.participants or {}) do
                local p = c.players[part.playerId]
                local result = b.winner == nil and "draw" or (b.winner == part.playerId and "win" or "loss")
                participants[#participants + 1] = { playerId = part.playerId, name = p and p.name or "Unknown",
                    color = p and p.color, result = result, victoryPoints = (b.victoryPoints or {})[part.playerId] or 0, units = part.unitsDeployed or {}, agendas = "" }
            end
            b.participants, b.mission, b.notes = participants, b.missionType or "", b.narrativeNotes or ""
        end
        -- Version 1 kept victories only: count draws from the battles, the rest were losses.
        for id, p in pairs(c.players) do
            p.draws, p.victories = 0, math.min(p.victories, p.battleTally)
            for _, b in ipairs(c.battles) do
                for _, part in ipairs(b.participants) do if part.playerId == id and part.result == "draw" then p.draws = p.draws + 1 end end
            end
            p.draws = math.min(p.draws, p.battleTally - p.victories)
            p.losses = p.battleTally - p.victories - p.draws
        end
        c.log = {}
    end
    local participantDefaults = { name = "Unknown", result = "draw", victoryPoints = 0, units = {}, agendas = "" }
    for _, b in ipairs(c.battles) do
        Utils.fillDefaults(b, DataModel.createBattle())
        b.id = b.id or Utils.newId("b")
        for _, p in ipairs(b.participants) do Utils.fillDefaults(p, participantDefaults) end
    end
    for _, d in pairs(c.drafts) do
        Utils.fillDefaults(d, DataModel.createDraft())
        for _, p in ipairs(d.participants) do Utils.fillDefaults(p, { units = {}, victoryPoints = 0, agendas = "" }) end
    end
    for _, hex in pairs(c.hexes) do
        Utils.fillDefaults(hex, DataModel.createHex())
        if hex.controlledBy and not c.players[hex.controlledBy] then hex.controlledBy = nil end
    end
    for _, e in ipairs(c.phaseResults) do
        Utils.fillDefaults(e, { phase = 1, rows = {}, before = { players = {}, teams = {} } })
        for _, r in ipairs(e.rows) do Utils.fillDefaults(r, { id = "", name = "Unknown", award = 0 }) end
    end
    for _, s in ipairs(c.sites) do Utils.fillDefaults(s, { name = "Site", level = 1 }) end
    c.undo = nil
    c.schema = DataModel.SCHEMA
    return c
end

return Store
