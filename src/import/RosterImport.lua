--[[
CRUSADE CAMPAIGN TRACKER - Roster import
Reads army lists into unit data. Two inputs are understood:
  * New Recruit / BattleScribe JSON
  * plain text lists (the Warhammer 40,000 app, New Recruit text exports)
]]

local Utils = require("src/core/Utils")

local RosterImport = {}

local function hasCategory(selection, name)
    for _, cat in ipairs(selection.categories or {}) do
        if cat.name == name then return true end
    end
    return false
end

local function ownPoints(selection)
    for _, cost in ipairs(selection.costs or {}) do
        if cost.name == "pts" then return tonumber(cost.value) or 0 end
    end
    return 0
end

local function isEnhancement(selection)
    return tostring(selection.group or ""):match("^Enhancement") ~= nil
end

--- Walk a unit's selections, totalling points, models, wargear and enhancement
local function collect(selection, unit, gear, order)
    unit.pointsCost = unit.pointsCost + ownPoints(selection)
    if selection.type == "model" then unit.modelCount = unit.modelCount + (tonumber(selection.number) or 1) end
    for _, child in ipairs(selection.selections or {}) do
        if isEnhancement(child) then
            unit.pointsCost = unit.pointsCost + ownPoints(child)
            unit.enhancement = { name = child.name, pointsCost = ownPoints(child) }
        else
            local leaf = #(child.selections or {}) == 0
            if leaf and child.type ~= "model" and child.name ~= "Warlord" then
                if not gear[child.name] then order[#order + 1] = child.name end
                gear[child.name] = (gear[child.name] or 0) + (tonumber(child.number) or 1)
            end
            collect(child, unit, gear, order)
        end
    end
end

local function unitFromSelection(selection)
    local unit = { name = selection.name, unitType = selection.name, pointsCost = 0, modelCount = 0 }
    local gear, order = {}, {}
    collect(selection, unit, gear, order)
    unit.modelCount = math.max(1, unit.modelCount)
    local parts = {}
    for _, name in ipairs(order) do
        parts[#parts + 1] = gear[name] > 1 and (gear[name] .. "x " .. name) or name
    end
    unit.equipment = table.concat(parts, ", ")
    unit.isEpicHero = hasCategory(selection, "Epic Hero")
    unit.isCharacter = unit.isEpicHero or hasCategory(selection, "Character")
    unit.isBattleline = hasCategory(selection, "Battleline")
    unit.isTitanic = hasCategory(selection, "Titanic")
    unit.isFortification = hasCategory(selection, "Fortification")
    unit.isSwarm = hasCategory(selection, "Swarm")
    return unit
end

local function parseJSON(text)
    local ok, data = pcall(JSON.decode, text)
    if not ok or type(data) ~= "table" then return nil, "The list is not valid JSON. Paste the whole export." end
    local roster = data.roster or data
    local result = { units = {} }
    local function readForce(force)
        if type(force.catalogueName) == "string" and not result.faction then
            result.faction = Utils.trim(force.catalogueName:match("([^%-]+)$") or force.catalogueName)
        end
        for _, s in ipairs(force.selections or {}) do
            if hasCategory(s, "Configuration") then
                if s.name == "Detachment" and s.selections and s.selections[1] then result.detachment = s.selections[1].name end
            elseif s.type == "unit" or s.type == "model" then
                result.units[#result.units + 1] = unitFromSelection(s)
            end
        end
        for _, f in ipairs(force.forces or {}) do readForce(f) end
    end
    for _, force in ipairs(type(roster.forces) == "table" and roster.forces or {}) do readForce(force) end
    if #result.units == 0 then return nil, "No units were found in that list." end
    return result
end

local SECTIONS = {
    ["CHARACTERS"] = "character", ["CHARACTER"] = "character", ["EPIC HEROES"] = "epic", ["EPIC HERO"] = "epic",
    ["BATTLELINE"] = "battleline", ["SWARM"] = "swarm", ["SWARMS"] = "swarm",
    ["FORTIFICATION"] = "fortification", ["FORTIFICATIONS"] = "fortification",
}
local BULLETS = { "•", "◦", "*", "-", "+" }

local function stripBullet(line)
    for _, b in ipairs(BULLETS) do
        if line:sub(1, #b) == b then return Utils.trim(line:sub(#b + 1)), b end
    end
    return line, nil
end

-- "ALLIED UNITS": an unbulleted line in capitals, without points, starts a section.
local function isHeading(line)
    return line:match("%u%u%u") ~= nil and not line:match("[%l%d]") and not line:match("^WARLORD$")
end

local function parseText(text)
    local result, section, current, titleLike, inSection = { units = {}, plain = true }, nil, nil, false, false
    local function finish()
        if not current then return end
        if current.isTitle then
            current = nil
            return
        end
        current.unit.equipment = table.concat(current.gear, ", ")
        if not current.unit.modelCount then
            current.unit.modelCount = current.nested and current.outer > 0 and current.outer or 1
        end
        result.units[#result.units + 1] = current.unit
        -- The first line of an app export, "My army (1995 points)", looks like a unit.
        if #result.units == 1 and not current.section and not current.listed then titleLike = true end
        current = nil
    end
    for _, raw in ipairs(Utils.lines(text)) do
        raw = Utils.trim(raw)
        local line, bullet = stripBullet(raw)
        -- BattleScribe style headings: "+ Epic Hero +", "++ Army Roster ++".
        local plus = raw:sub(1, 1) == "+" and raw:sub(-1) == "+" and raw:match("^%++([^%+]+)%++$") or nil
        if plus then line, bullet = Utils.trim(plus), nil end
        local from, to, points = line:find("[%(%[]%s*%+?([%d,%.]+)%s*[Pp][Oo]?[Ii]?[Nn]?[Tt][Ss]?%s*[%)%]]:?")
        local head, rest = from and Utils.trim(line:sub(1, from - 1)), from and Utils.trim(line:sub(to + 1))
        if rest and rest:sub(1, 1) == ":" then rest = Utils.trim(rest:sub(2)) end
        local heading = line:upper():gsub("^#+%s*", ""):gsub("%s*[%(%[].*$", "")
        if line == "" or line:match("^Exported with") then
            -- blank lines and the app's footer carry no meaning
        elseif not bullet and (SECTIONS[heading] or plus or line:sub(1, 1) == "#" or (not head and isHeading(line))) then
            finish()
            section, inSection = SECTIONS[heading], true
        elseif head and not bullet and head ~= "" and not head:match("^Strike Force") and not head:match("^Incursion") and not head:match("^Onslaught") and not head:match("^Combat Patrol") and not head:match("^Enhancement") then
            finish()
            local name, isChar = head, section == "character" or section == "epic"
            local tagged = name:match("^Char%d+:%s*(.+)$")
            if tagged then name, isChar = tagged, true end
            local count, bare = name:match("^(%d+)x (.+)$") -- not %s+: it would eat a Cyrillic first letter
            bare = bare and Utils.trim(bare)
            local unit = { name = bare or name, unitType = bare or name, pointsCost = tonumber((points:gsub("[,%.]", ""))) or 0,
                           isCharacter = isChar, isEpicHero = section == "epic", isBattleline = section == "battleline",
                           isSwarm = section == "swarm", isFortification = section == "fortification" }
            if count then unit.modelCount = tonumber(count) end
            current = { unit = unit, isTitle = false, gear = {}, outer = 0, nested = false, section = inSection, listed = rest ~= "" }
            if rest ~= "" then current.gear[1] = rest end
        elseif head and not bullet and not head:match("^Enhancement") then
            -- "Strike Force (2000 points)": only the army's title comes before it.
            if current and #result.units == 0 and not inSection then current.isTitle = true end
        elseif current then
            current.listed = current.listed or bullet ~= nil
            local enhancement = line:match("^Enhancements?:%s*(.+)$")
            if enhancement then
                local cost = tonumber(enhancement:match("%+(%d+)") or 0)
                current.unit.enhancement = { name = Utils.trim((enhancement:gsub("%b()", ""):gsub("%b[]", ""))), pointsCost = cost }
            elseif line ~= "Warlord" then
                if bullet == "◦" then
                    -- The bullets above these were models, not wargear.
                    if not current.nested then current.nested, current.gear = true, {} end
                    current.gear[#current.gear + 1] = line
                else
                    current.outer = current.outer + (tonumber(line:match("^(%d+)x")) or 0)
                    if not current.nested then current.gear[#current.gear + 1] = line end
                end
            end
        end
    end
    finish()
    -- It is the title only if it is worth about as much as everything after it.
    if titleLike and #result.units > 1 then
        local total = 0
        for n = 2, #result.units do total = total + result.units[n].pointsCost end
        if math.abs(result.units[1].pointsCost - total) <= total * 0.05 then table.remove(result.units, 1) end
    end
    if #result.units == 0 then return nil, "No units were found. Each unit needs its points, e.g. \"Captain (80 pts)\"." end
    return result
end

--- Read an army list
-- @param text string JSON or plain text
-- @return table|nil, string { units, faction, detachment }, or nil and the reason
function RosterImport.parse(text)
    -- Web pages and some editors add non-breaking spaces and a byte order mark.
    text = Utils.trim(Utils.mapChars(text, { ["\194\160"] = " ", ["\239\187\191"] = "", ["\r"] = "", [Utils.WIDE and "\160" or ""] = " " }))
    if Utils.WIDE and #text > 0 and string.unicode(text, 1) == 0xFEFF then text = text:sub(2) end
    if text == "" then return nil, "Paste an army list first." end
    local first = text:sub(1, 1)
    local ok, result, reason = pcall(first == "{" and parseJSON or parseText, text)
    if not ok then return nil, "That list could not be read." end
    return result, reason
end

return RosterImport
