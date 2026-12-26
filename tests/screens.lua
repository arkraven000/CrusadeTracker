--[[ Opens every screen with realistic data and prints the UI tables as JSON
lines, for tests/screens.js to lay out, check and photograph. ]]
package.path = "./?.lua;" .. package.path
local Mock = require("tests/harness/tts_mock")
local Driver = require("tests/harness/driver")
local Scenario = require("tests/harness/scenario")
local W = "White"

local function shot(name) Mock.print(Mock.encode({ name = name, viewer = W, ui = Mock.liveUI() }, {})) end
local function click(...) for _, t in ipairs({ ... }) do if type(t) == "table" then Driver.click(W, t[1], t[2]) else Driver.click(W, t) end end end
local function menu(...) Driver.menu(W, "Dashboard") click(...) end

Mock.seat(Scenario.seats)
Driver.boot()
shot("00-closed")
Driver.menu(W) shot("01-welcome")
click("Start a campaign") Driver.type(W, "_name", "The Vigilus Campaign") click("Play On Style Team Crusade") shot("02-setup-campaign")
click("Next", "Add everyone seated") shot("03-setup-players")
click("Next", "Split evenly") shot("04-setup-teams")
click("Next") for _, g in ipairs({ "Force", "Experience", "Ranks", "Casualties", "Requisitions", "Campaign", "Lists" }) do click(g) shot("05-setup-rules-" .. g:lower()) end
click("Next") shot("06-setup-review")

Driver.boot()
Scenario.build()
Driver.menu(W) shot("10-dashboard")
menu("Forces") shot("11-forces")
click("♦ Warlord Prime") shot("12-unit") click("History and notes") shot("13-unit-history") click("Show card", "Edit card") shot("14-unit-form")
menu("Forces", "♦ Warlord Prime", "Delete") shot("15-confirm")
menu("Forces", "Add unit") shot("16-unit-new")
do
    local C, S = require("src/crusade/Campaign"), require("src/core/Store")
    local hero = C.roster(C.players()[1].id)[1]
    C.adjustXP(hero.id, 60)
    for i, h in ipairs({ { category = "Weapon Modification", weapon = "Master-crafted power weapon", name = "Brutal & Precise", description = "+1 Strength. Critical Wounds have [PRECISION]." },
        { category = "Crusade Relic", tier = "Legendary", name = "Eternal Aegis", description = "The bearer has a 2+ invulnerable save and Feel No Pain 4+." } }) do C.addHonour(hero.id, h, true) end
    while #hero.battleHonours < 6 and C.addHonour(hero.id, { category = "Battle Trait", name = "Trait number " .. #hero.battleHonours, description = "An effect that runs to about sixty characters or so, really." }, true) do end
    for _, s in ipairs({ "Fatigued", "Deep Scars", "Mark of Shame" }) do C.addScar(hero.id, s) end
    S.touch()
end
menu("Forces", "♦ Warlord Prime") shot("17-unit-full") click("Mark of Shame") shot("17b-unit-detail")
menu("Next round") shot("10b-next-round")
menu("Forces", "Line Squad") for _, b in ipairs(Driver.buttons(W)) do if b.text:match("^Choose") or b.text == "Add bonus" then Driver.press(W, b) break end end
shot("18-honour-trait") click("Weapon Modification", "Roll two") shot("19-honour-weapon")
menu("Forces", "♦ Warlord Prime") for _, b in ipairs(Driver.buttons(W)) do if b.text:match("^Choose") or b.text == "Add bonus" then Driver.press(W, b) break end end
click("Crusade Relic") shot("20-honour-relic")
menu("Forces", "Line Squad", "Add scar") shot("21-scar")
menu("Forces", "Edit force") shot("22-edit-force")
menu("Forces", "Import list") shot("23-import")
do local f = io.open("docs/Great Saga Balanced.json") Mock.tabs = { { title = "Crusade Import", body = f:read("*a"), color = "Grey" } } f:close() end
click("Read notebook") shot("24-import-preview")
menu("Map") shot("30-map") click("Hive Primus") shot("31-map-hex")
menu("Record battle") shot("40-battle-setup") click("Bo", "Next") shot("40b-battle-again") click("Another game", "Ana", "Whole force", "Bo", "Whole force") shot("41-battle-armies")
click("Next", "Ana") Driver.type(W, "vp_", "25") click("Marked", { "+", 3 }, "Lost") click({ "Lost", 2 }) click("Bo", "+5", "Lost", { "Lost", 3 }, { "Lost", 4 }) shot("42-battle-results")
click("Next", { "1", 1 }, { "1", 2 }, { "4", 3 }) shot("43-battle-aftermath")
click({ "›", 1 }, { "Random scar", 1 }, "Roll all") shot("43b-battle-aftermath-resolved") click("Next") shot("44-battle-confirm")
menu("Battles") shot("45-battles") click("Open") shot("46-battle-detail")
click("Undo battle") shot("47-battle-undo")
menu("Campaign") shot("50-campaign") click("Teams") shot("51-campaign-teams") click("Stances") shot("52-campaign-stances") click("Sites") shot("53-campaign-sites")
menu("Requisitions") shot("54-requisitions") click({ "Use", 2 }) shot("55-requisition-unit") menu("Requisitions", { "Use", 1 }) shot("56-requisition-buy")
menu("Requisitions", { "Use", 4 }, "Choose") shot("57-requisition-form")
menu("Requisitions", "Campaign upgrades") shot("58-upgrades")
menu("Statistics") shot("60-stats-players") click("Over time") shot("61-stats-time") click("Top units") shot("62-stats-units") click("Head to head") shot("63-stats-versus")
menu("Log") shot("64-log")
menu("Rules") shot("70-rules") click("Lists") shot("71-rules-lists") click("Edit") shot("72-rules-edit")
menu("Settings") shot("80-settings") require("src/persistence/Vault").export() click("Save and share") shot("81-settings-data") click({ "Campaign", 2 }) shot("82-settings-campaign")

-- As full as a campaign gets: ten players with long names, big forces, 3v3, everything filled in.
Scenario.crowd()
menu("Dashboard") shot("a0-crowd-dashboard") click("All") shot("a1-crowd-honours")
menu("Forces") shot("a2-crowd-forces") click({ "Page ›", 1 }) shot("a3-crowd-forces-page-2")
menu("Forces") for _, b in ipairs(Driver.buttons(W)) do if b.text:find("Venerable", 1, true) then Driver.press(W, b) break end end
shot("a4-crowd-unit") click("History and notes") shot("a5-crowd-unit-history")
menu("Forces", "Import list") do for i = #Mock.tabs, 1, -1 do if Mock.tabs[i].title == "Crusade Import" then table.remove(Mock.tabs, i) end end local f = io.open("docs/Great Saga Balanced.json") table.insert(Mock.tabs, { title = "Crusade Import", body = f:read("*a"), color = "Grey" }) f:close() end
click("Read notebook") shot("a6-crowd-import")
menu("Record battle") shot("b0-crowd-setup")
do
    local names = {}
    for _, p in ipairs(require("src/crusade/Campaign").players()) do names[#names + 1] = p.name end
    local function pick(i) for _, b in ipairs(Driver.buttons(W)) do local t = b.text if t:sub(1, #"√ ") == "√ " then t = t:sub(#"√ " + 1) end if t:sub(-#"…") == "…" then t = t:sub(1, -#"…" - 1) end if b.id:find("ctBtn") and #t > 3 and names[i]:sub(1, #t) == t then Driver.press(W, b) return end end error("no button for " .. names[i]) end
    for i = 2, 6 do pick(i) end click("Next")
    for i = 1, 6 do pick(i) click("Whole force") end shot("b1-crowd-armies") click("Next")
    for i = 1, 6 do pick(i) if i == 1 then shot("b2-crowd-results") end for n = 1, 6 do click({ "Lost", n }) end end shot("b3-crowd-results") click("Next")
    shot("b4-crowd-aftermath")
    while true do click("Roll all") local more = false for _, b in ipairs(Driver.buttons(W)) do more = more or b.text == "Page ›" end if not more then break end click("Page ›") end
    for _ = 1, 60 do
        click("Next")
        if Driver.has(W, "Save battle") then break end
        for _ = 1, 4 do pcall(Driver.click, W, "Random scar", 1) for n = 1, 4 do if Driver.has(W, "Choose") then pcall(Driver.click, W, "›", n) end end end
    end
    shot("b5-crowd-confirm") Driver.type(W, "notes", string.rep("The line held. ", 40)) click("Save battle") shot("b6-crowd-detail") click("Notes and agendas") shot("b7-crowd-notes")
end
menu("Battles") shot("b8-crowd-battles")
menu("Map") shot("c0-crowd-map") click("3,3") shot("c1-crowd-map-hex")
menu("Campaign", "Teams") shot("c2-crowd-teams") click("Stances") shot("c3-crowd-stances") click("Sites") shot("c4-crowd-sites")
menu("Requisitions", "Campaign upgrades") shot("c5-crowd-upgrades")
menu("Statistics") shot("d0-crowd-stats") click("Over time") shot("d1-crowd-time") click("Head to head") shot("d2-crowd-versus")
menu("Rules", "Lists") shot("d3-crowd-lists") menu("Rules", "Requisitions") shot("d4-rules-requisitions")
menu("Settings") shot("d5-crowd-players") click("Save and share") shot("d6-crowd-saves")
click({ "Campaign", 2 }, "End campaign", "End campaign") Mock.step(20) shot("d7-crowd-welcome")

Mock.seat({ { color = "White", steam_name = "Ana", host = true } })
Driver.boot() require("src/crusade/Campaign").create({ name = "Quiet Beginnings", rules = require("src/rules/Ruleset").create("core11") })
Driver.menu(W) shot("90-empty-dashboard") menu("Forces") shot("91-empty-forces") menu("Statistics") shot("92-empty-stats")
Mock.tabs = {}
Driver.boot({ state = "{broken" }) Driver.menu(W) shot("93-recovery")
if #Mock.logs > 0 then error(table.concat(Mock.logs, "\n")) end
