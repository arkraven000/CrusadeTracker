--[[
CRUSADE CAMPAIGN TRACKER - Vault
Second copies of the campaign, kept as tabs in the TTS notebook. A tab is plain
text the players can copy out, paste into another table, or paste a list into.
]]

local Utils = require("src/core/Utils")
local Store = require("src/core/Store")
local Campaign = require("src/crusade/Campaign")
local Ruleset = require("src/rules/Ruleset")
local Progression = require("src/crusade/Progression")

local Vault = {}

Vault.EXPORT_TAB = "Crusade Export"
Vault.IMPORT_TAB = "Crusade Import"
Vault.ROSTER_TAB = "Crusade Rosters"
Vault.RULES_TAB = "Crusade Rules"
Vault.BACKUP_TABS = { "Crusade Backup 1", "Crusade Backup 2" }
Vault.ARCHIVE_PREFIX = "Crusade Archive: "
Vault.UNREADABLE_TAB = "Crusade Unreadable"

local function findTab(title)
    for _, tab in ipairs(Notes.getNotebookTabs() or {}) do
        if tab.title == title then return tab end
    end
    return nil
end

--- Create or replace a notebook tab
-- @param title string Tab title
-- @param body string Tab text
-- @return boolean True when the tab now holds exactly this text
function Vault.write(title, body)
    local ok = pcall(function()
        local tab = findTab(title)
        if tab then
            Notes.editNotebookTab({ index = tab.index, title = title, body = body })
        else
            Notes.addNotebookTab({ title = title, body = body, color = "Grey" })
        end
    end)
    -- Read it back: a tab can fail to appear or be cut short without an error.
    local written = ok and Vault.read(title)
    return written ~= nil and written ~= false and (written:gsub("\r", "")) == (body:gsub("\r", ""))
end

--- Read a notebook tab
-- @return string|nil Text
function Vault.read(title)
    local tab = findTab(title)
    return tab and tab.body or nil
end

--- Keep a copy of saved data that could not be read, before it is replaced
-- @return boolean Success (also when there is nothing to keep)
function Vault.keepUnreadable()
    if not Store.loadError or Utils.trim(Store.raw()) == "" then return true end
    return Vault.write(Vault.UNREADABLE_TAB, Store.raw())
end

--- Make sure the tab players paste into exists
function Vault.prepareImportTab()
    if not findTab(Vault.IMPORT_TAB) then Vault.write(Vault.IMPORT_TAB, "") end
end

--- Write the campaign to the export tab
-- @return boolean, string
function Vault.export()
    local text = Store.encode(Store.campaign)
    if not text or not Vault.write(Vault.EXPORT_TAB, text) then return false, "The export could not be written to the notebook." end
    return true, "Copied to the notebook tab \"" .. Vault.EXPORT_TAB .. "\"."
end

--- Keep a second copy; the two backup tabs take turns
-- @return boolean Success
function Vault.backup()
    local c = Store.campaign
    if not c then return false end
    c.backupSlot = (c.backupSlot or 2) % 2 + 1
    Store.touch()
    local text = Store.encode(c)
    if not text then return false end
    return Vault.write(Vault.BACKUP_TABS[c.backupSlot], text)
end

-- Screens list the saved campaigns on every redraw; decoding one is slow, so
-- remember what each tab's text turned out to be.
local known = {}

-- What tells saves of one campaign apart: "Archive 2" for "Crusade Archive: Vigilus 2".
local function label(title, name)
    if title:sub(1, #Vault.ARCHIVE_PREFIX) ~= Vault.ARCHIVE_PREFIX then return (title:gsub("^Crusade ", "")) end
    local rest = title:sub(#Vault.ARCHIVE_PREFIX + 1)
    if rest:sub(1, #name) == name then rest = rest:sub(#name + 1) end
    return "Archive" .. rest
end

--- Campaigns present in this table's notebook
-- @return table Array of { title, name, battles }
function Vault.saved()
    local list, titles = {}, { Vault.BACKUP_TABS[1], Vault.BACKUP_TABS[2], Vault.EXPORT_TAB, Vault.IMPORT_TAB }
    local order = {}
    for i, title in ipairs(titles) do order[title] = i end
    for _, tab in ipairs(Notes.getNotebookTabs() or {}) do
        if order[tab.title] or tab.title:sub(1, #Vault.ARCHIVE_PREFIX) == Vault.ARCHIVE_PREFIX then
            local memo = known[tab.title]
            if not memo or memo.body ~= tab.body then
                memo = { body = tab.body }
                known[tab.title] = memo
                local campaign = Utils.trim(tab.body):sub(1, 1) == "{" and Store.decode(tab.body)
                if campaign then memo.entry = { title = tab.title, label = label(tab.title, campaign.name), name = campaign.name, battles = #campaign.battles } end
            end
            if memo.entry then list[#list + 1] = memo.entry end
        end
    end
    table.sort(list, function(a, b)
        local x, y = order[a.title] or 9, order[b.title] or 9
        if x ~= y then return x < y end
        return a.title < b.title
    end)
    return list
end

--- Read one of those tabs in full
-- @return table|nil, string Campaign, or nil and the reason
function Vault.load(title) return Store.decode(Vault.read(title)) end

--- Keep a finished campaign in a tab of its own, which later campaigns do not overwrite
-- @return boolean, string Success, and the tab's title
function Vault.archive()
    local base = Vault.ARCHIVE_PREFIX .. Store.campaign.name
    local title, n = base, 1
    while findTab(title) do
        n = n + 1
        title = base .. " (" .. n .. ")"
    end
    local text = Store.encode(Store.campaign)
    return text ~= nil and Vault.write(title, text), title
end

--- Save a ruleset for reuse in another campaign
-- @return boolean, string
function Vault.exportRules(rules)
    rules = Utils.deepCopy(rules)
    if Store.campaign and #Campaign.teams() > 0 then
        rules.teams = {} -- they may have been renamed since the campaign began
        for i, t in ipairs(Campaign.teams()) do rules.teams[i] = t.name end
    end
    if not Vault.write(Vault.RULES_TAB, JSON.encode({ app = "CrusadeTracker", rules = rules })) then return false, "The rules could not be written to the notebook." end
    return true, "Rules saved to the notebook tab \"" .. Vault.RULES_TAB .. "\"."
end

--- Ruleset saved in this table's notebook
-- @return table|nil, string Ruleset, or nil and the reason
function Vault.savedRules()
    local text = Vault.read(Vault.RULES_TAB)
    if not text then return nil, "The notebook has no tab \"" .. Vault.RULES_TAB .. "\". Press Save for reuse to make one." end
    return Ruleset.read(text)
end

--- Write readable Orders of Battle to the notebook
-- @return boolean, string
function Vault.writeRosters()
    local c, out = Store.campaign, {}
    local function add(s) out[#out + 1] = s end
    local dominatus = Ruleset.isDominatus(c.ruleset)
    add(c.name .. " - " .. Ruleset.phaseWord(c.ruleset):lower() .. " " .. c.currentPhase)
    for _, p in ipairs(Campaign.players()) do
        add("")
        add("=== " .. p.name .. (p.faction ~= "" and " (" .. p.faction .. ")" or "") .. " ===")
        for _, card in ipairs(p.cards) do add("* " .. card.name .. " (" .. card.kind .. ")") end
        add(dominatus and "Agenda Achieved cards " .. p.agendaCards .. "   Record " .. p.victories .. "W " .. p.draws .. "D " .. p.losses .. "L" or "Supply " .. Campaign.supplyUsed(p.id) .. "/" .. p.supplyLimit .. "   RP " .. p.requisitionPoints ..
            "   Record " .. p.victories .. "W " .. p.draws .. "D " .. p.losses .. "L")
        for _, u in ipairs(Campaign.roster(p.id)) do
            add("- " .. u.name .. ", " .. u.pointsCost .. " pts, " .. (dominatus and "" or Progression.rankName(u) .. ", " .. u.experiencePoints .. " XP, " ..
                Progression.crusadePoints(u) .. " Crusade Points, ") .. u.combatTallies.unitsDestroyed .. " kills")
            local extra = {}
            for _, h in ipairs(u.battleHonours) do extra[#extra + 1] = h.name end
            if u.enhancement then extra[#extra + 1] = u.enhancement.name end
            if #extra > 0 then add("    Honours: " .. table.concat(extra, ", ")) end
            local scars = {}
            for _, s in ipairs(u.battleScars) do scars[#scars + 1] = s.name end
            if #scars > 0 then add("    Scars: " .. table.concat(scars, ", ")) end
        end
    end
    if not Vault.write(Vault.ROSTER_TAB, table.concat(out, "\n")) then return false, "The rosters could not be written to the notebook." end
    return true, "Rosters written to the notebook tab \"" .. Vault.ROSTER_TAB .. "\"."
end

return Vault
