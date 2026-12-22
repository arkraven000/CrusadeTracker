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
click("Next") for _, g in ipairs({ "Force", "Experience", "Ranks", "Casualties", "Campaign", "Lists" }) do click(g) shot("05-setup-rules-" .. g:lower()) end
click("Next") shot("06-setup-review")

Driver.boot()
Scenario.build()
Driver.menu(W) shot("10-dashboard")
menu("Forces") shot("11-forces")
click("♦ Warlord Prime") shot("12-unit") click("Battle history") shot("13-unit-history") click("Show card", "Edit card") shot("14-unit-form")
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
menu("Record battle") shot("40-battle-setup") click("Ana", "Bo", "Next", "Whole force", "Bo", "Whole force") shot("41-battle-armies")
click("Next", "Ana", "+10", "+10", "+5", "Marked", { "+", 3 }, "Lost") click({ "Lost", 2 }) click("Bo", "+10", "Lost", { "Lost", 3 }, { "Lost", 4 }) shot("42-battle-results")
click("Next", { "1", 1 }, { "1", 2 }, { "4", 3 }) shot("43-battle-aftermath")
click({ "›", 1 }, { "Random scar", 1 }, "Roll all") shot("43b-battle-aftermath-resolved") click("Next") shot("44-battle-confirm")
menu("Battles") shot("45-battles") click("Open") shot("46-battle-detail")
menu("Campaign") shot("50-campaign") click("Teams") shot("51-campaign-teams") click("Stances") shot("52-campaign-stances") click("Sites") shot("53-campaign-sites")
menu("Requisitions") shot("54-requisitions") click({ "Use", 2 }) shot("55-requisition-unit") menu("Requisitions", { "Use", 1 }) shot("56-requisition-buy")
menu("Requisitions", { "Use", 4 }, "Choose") shot("57-requisition-form")
menu("Requisitions", "Campaign upgrades") shot("58-upgrades")
menu("Statistics") shot("60-stats-players") click("Over time") shot("61-stats-time") click("Top units") shot("62-stats-units") click("Head to head") shot("63-stats-versus")
menu("Log") shot("64-log")
menu("Rules") shot("70-rules") click("Lists") shot("71-rules-lists") click("Edit") shot("72-rules-edit")
menu("Settings") shot("80-settings") require("src/persistence/Vault").export() click("Save and share") shot("81-settings-data") click({ "Campaign", 2 }) shot("82-settings-campaign")

Mock.seat({ { color = "White", steam_name = "Ana", host = true } })
Driver.boot() require("src/crusade/Campaign").create({ name = "Quiet Beginnings", rules = require("src/rules/Ruleset").create("core11") })
Driver.menu(W) shot("90-empty-dashboard") menu("Forces") shot("91-empty-forces") menu("Statistics") shot("92-empty-stats")
Mock.tabs = {}
Driver.boot({ state = "{broken" }) Driver.menu(W) shot("93-recovery")
if #Mock.logs > 0 then error(table.concat(Mock.logs, "\n")) end
