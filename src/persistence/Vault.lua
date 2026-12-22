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

local function findTab(title)
    for _, tab in ipairs(Notes.getNotebookTabs() or {}) do
        if tab.title == title then return tab end
    end
    return nil
end

--- Create or replace a notebook tab
-- @param title string Tab title
-- @param body string Tab text
-- @return boolean Success
function Vault.write(title, body)
    local tab = findTab(title)
    if tab then
        Notes.editNotebookTab({ index = tab.index, title = title, body = body })
    else
        Notes.addNotebookTab({ title = title, body = body, color = "Grey" })
    end
    return true
end

--- Read a notebook tab
-- @return string|nil Text
function Vault.read(title)
    local tab = findTab(title)
    return tab and tab.body or nil
end

--- Make sure the tab players paste into exists
function Vault.prepareImportTab()
    if not findTab(Vault.IMPORT_TAB) then Vault.write(Vault.IMPORT_TAB, "") end
end

--- Write the campaign to the export tab
-- @return boolean, string
function Vault.export()
    local text = Store.encode(Store.campaign)
    if not text then return false, "The campaign could not be exported." end
    Vault.write(Vault.EXPORT_TAB, text)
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

--- Backups and exports present in this table's notebook
-- @return table Array of { title, name, battles, campaign }
function Vault.saved()
    local list = {}
    for _, title in ipairs({ Vault.BACKUP_TABS[1], Vault.BACKUP_TABS[2], Vault.EXPORT_TAB, Vault.IMPORT_TAB }) do
        local text = Vault.read(title)
        if text and text:sub(1, 1) == "{" then
            local campaign = Store.decode(text)
            if campaign then list[#list + 1] = { title = title, name = campaign.name, battles = #campaign.battles, campaign = campaign } end
        end
    end
    return list
end

--- Save a ruleset for reuse in another campaign
-- @return string Message
function Vault.exportRules(rules)
    Vault.write(Vault.RULES_TAB, JSON.encode({ app = "CrusadeTracker", rules = rules }))
    return "Rules saved to the notebook tab \"" .. Vault.RULES_TAB .. "\"."
end

--- Ruleset saved in this table's notebook
-- @return table|nil Ruleset
function Vault.savedRules()
    local ok, data = pcall(JSON.decode, Vault.read(Vault.RULES_TAB) or "")
    if not ok or type(data) ~= "table" or type(data.rules) ~= "table" then return nil end
    local complete, rules = pcall(Ruleset.complete, data.rules)
    return complete and rules or nil
end

--- Write readable Orders of Battle to the notebook
-- @return string Message
function Vault.writeRosters()
    local c, out = Store.campaign, {}
    local function add(s) out[#out + 1] = s end
    add(c.name .. " - round " .. c.currentPhase)
    for _, p in ipairs(Campaign.players()) do
        add("")
        add("=== " .. p.name .. (p.faction ~= "" and " (" .. p.faction .. ")" or "") .. " ===")
        add("Supply " .. Campaign.supplyUsed(p.id) .. "/" .. p.supplyLimit .. "   RP " .. p.requisitionPoints ..
            "   Record " .. p.victories .. "W " .. p.draws .. "D " .. p.losses .. "L")
        for _, u in ipairs(Campaign.roster(p.id)) do
            add("- " .. u.name .. ", " .. u.pointsCost .. " pts, " .. Progression.rankName(u) .. ", " .. u.experiencePoints .. " XP, " ..
                Progression.crusadePoints(u) .. " CP, " .. u.combatTallies.unitsDestroyed .. " kills")
            local extra = {}
            for _, h in ipairs(u.battleHonours) do extra[#extra + 1] = h.name end
            if u.enhancement then extra[#extra + 1] = u.enhancement.name end
            if #extra > 0 then add("    Honours: " .. table.concat(extra, ", ")) end
            local scars = {}
            for _, s in ipairs(u.battleScars) do scars[#scars + 1] = s.name end
            if #scars > 0 then add("    Scars: " .. table.concat(scars, ", ")) end
        end
    end
    Vault.write(Vault.ROSTER_TAB, table.concat(out, "\n"))
    return "Rosters written to the notebook tab \"" .. Vault.ROSTER_TAB .. "\"."
end

return Vault
