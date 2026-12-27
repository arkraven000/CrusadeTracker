--[[ What the window lets people do, and what it must not. Loaded by run.lua. ]]
return function(t)
local test, eq, quiet, Mock, Driver, Scenario = t.test, t.eq, t.quiet, t.Mock, t.Driver, t.Scenario
local W, R = "White", "Red"
local function start(battles) Driver.boot() return Scenario.build(battles or 0) end
local function click(...) for _, label in ipairs({ ... }) do if type(label) == "table" then Driver.click(W, label[1], label[2]) else Driver.click(W, label) end end end
local function can(color, label) for _, b in ipairs(Driver.buttons(color)) do if b.text == label or b.text == "√ " .. label then return b end end return nil end
local function player(name) for _, p in ipairs(require("src/crusade/Campaign").players()) do if p.name == name then return p end end end

test("locking stops questions, forms and battles already open", function()
    local c = start()
    local function lock(on) c.settings.locked = on require("src/ui/App").requestRender() Mock.step(120) end
    -- An open question.
    Driver.menu(R, "Settings") Driver.click(R, "Remove") local yes = can(R, "Remove player") c.settings.locked = true
    Driver.press(R, yes) eq(#require("src/crusade/Campaign").players(), 6) Mock.step() eq(can(R, "Cancel"), nil)
    -- A rules entry.
    lock(false) Driver.menu(R, "Rules") Driver.click(R, "Lists") Driver.click(R, "Add resource") Driver.type(R, "_name", "Loot") local save = can(R, "Save") c.settings.locked = true
    Driver.press(R, save) for _, r in ipairs(c.ruleset.resources) do assert(r.name ~= "Loot") end Mock.step() eq(can(R, "Save"), nil)
    -- Someone else's battle.
    lock(false) Driver.menu(R, "Record battle") Driver.click(R, "Bo") Driver.click(R, "Ana") Driver.click(R, "Eli") Driver.click(R, "Next") Driver.click(R, "Whole force") Driver.click(R, "Eli") Driver.click(R, "Whole force") Driver.click(R, "Next") Driver.click(R, "Next") Driver.click(R, "Next")
    lock(true) Mock.step() Driver.click(R, "Save battle") eq(#c.battles, 0) assert(Driver.has(R, "only record your own battles"))
end)
test("a player who is no longer an organiser loses the buttons at once", function()
    local c = start()
    c.settings.locked = true
    Mock.seat({ { color = W, steam_name = "Ana", host = true }, { color = R, steam_name = "Bo", admin = true } })
    Driver.menu(R, "Settings") Driver.click(R, "Remove") local yes = can(R, "Remove player")
    Mock.seat({ { color = W, steam_name = "Ana", host = true }, { color = R, steam_name = "Bo" } })
    Driver.press(R, yes) eq(#require("src/crusade/Campaign").players(), 6)
end)
test("a late click cannot hit the row that moved up", function()
    local c = start()
    local C = require("src/crusade/Campaign")
    for i = 1, 3 do C.addSite("Site " .. i) end
    Driver.menu(W, "Campaign") click("Sites") local old = can(W, "Remove")
    local n = #c.sites C.removeSite(c.sites[1]) C.addSite("New") Driver.menu(R, "Log") require("src/ui/App").requestRender() Mock.step()
    Driver.press(W, old) eq(can(W, "Cancel"), nil, "a question about another row") eq(#c.sites, n)
end)
test("a half-entered battle belongs to its author and is not lost by accident", function()
    local c = start()
    Driver.menu(W, "Record battle") click("Bo", "Next", "Whole force")
    -- Ana moves to Pink; a stranger takes White.
    Mock.seat({ { color = "White", steam_name = "Gus", steam_id = "999", host = true }, { color = "Pink", steam_name = "Ana", steam_id = "7656White" } })
    onPlayerChangeColor("White") Mock.step()
    Driver.menu("Pink", "Record battle") assert(Driver.has("Pink", "Whole force"), "Ana's battle") Driver.menu(W, "Record battle") eq(can(W, "Whole force"), nil)
    local count = 0 for _ in pairs(c.drafts) do count = count + 1 end eq(count, 2)
    Driver.click("Pink", "Previous") Driver.click("Pink", "Start again") assert(Driver.has("Pink", "Clear everything entered")) Driver.click("Pink", "Cancel")
end)
test("starting from the map asks before replacing a battle", function()
    local c = start()
    player("Ana").mapHex, player("Bo").mapHex = "3,3", "3,3"
    Driver.menu(W, "Record battle") click("Next") -- refused: one player
    click("Bo", "Next", "Whole force") local _, draft = next(c.drafts)
    Driver.menu(W, "Map") for _, b in ipairs(Driver.buttons(W)) do if b.text:find("Ana vs Bo", 1, true) then Driver.press(W, b) break end end
    assert(Driver.has(W, "Throw that one away")) click("Continue the other") eq(select(2, next(c.drafts)), draft)
end)
test("the header Back button steps back inside the set-up wizard", function()
    Driver.boot() Driver.menu(W) click("Start a campaign") Driver.type(W, "_name", "Long name") click("Next", "‹ Back")
    local kept = false Driver.walk(W, function(n, a) if n.tag == "InputField" and a.text == "Long name" then kept = true end end) eq(kept, true)
end)
test("quick clicks on a counter all count", function()
    start()
    local ana = player("Ana") Driver.menu(W, "Forces") local minus, rp = can(W, "-"), ana.requisitionPoints
    for _ = 1, 3 do crusadeTrackerClick(Player.White, "-1", minus.id) Mock.step(2) end Mock.step() eq(ana.requisitionPoints, rp - 3)
end)
test("typed victory points show their result without stopping the next field", function()
    local c = start()
    Driver.menu(W, "Record battle") click("Bo", "Next", "Whole force", "Bo", "Whole force", "Next")
    Driver.type(W, "vp_", "900") local calls = Mock.setXmlCalls Mock.step(60) eq(Mock.setXmlCalls, calls, "a redraw at once") Mock.step(60) eq(Mock.setXmlCalls, calls + 1)
    local _, draft = next(c.drafts) eq(math.max(draft.participants[1].victoryPoints, draft.participants[2].victoryPoints), 900)
end)
test("choosing the same rules again keeps edited numbers", function()
    Driver.boot() Driver.menu(W) click("Start a campaign") Driver.type(W, "_name", "X") local preset = nil
    for _, b in ipairs(Driver.buttons(W)) do if b.text:find("Core", 1, true) and not preset then preset = b.text:gsub("^√ ", "") end end
    click("Next", "Next", "Next", "+") local f = require("src/ui/App").views[W].form local before = Mock.encode(f.rules, {}) click("Previous", "Previous", "Previous", preset) eq(Mock.encode(f.rules, {}), before)
end)
test("a rules entry being typed is not dropped by Next", function()
    Driver.boot() Driver.menu(W) click("Start a campaign") Driver.type(W, "_name", "X") click("Next", "Next", "Next", "Lists", "Add resource") Driver.type(W, "_name", "Loot") click("Next")
    assert(Driver.has(W, "Save or cancel the entry")) quiet()
end)
test("a new seat colour keeps the owner; giving the force away is explicit", function()
    start()
    local bo = player("Bo")
    Mock.seat({ { color = W, steam_name = "Ana", steam_id = "7656White", host = true }, { color = "Pink", steam_name = "Zed", steam_id = "999" } })
    Driver.menu(W, "Forces") click("Bo", "Edit force", "Pink", "Save") eq(bo.color, "Pink") eq(bo.steamId, "7656Red")
    click("Edit force", "Give to Zed", "Save") eq(bo.steamId, "999")
end)
test("unreadable data is copied to the notebook before anything replaces it", function()
    Driver.boot({ state = "{broken" }) Driver.menu(W) click("Start over", "Start over")
    eq(Mock.tabs[1].title, "Crusade Unreadable") eq(Mock.tabs[1].body, "{broken") assert(Driver.has(W, "Start a campaign"))
end)
test("a save that fails is reported once", function()
    local c = start()
    local good = onSave() c.oops = { [1] = "a", x = "b" } require("src/core/Store").touch()
    eq(onSave(), good) require("src/core/Store").touch() onSave() eq(#Mock.messages, 1) Mock.logs = {}
end)
test("line breaks in notes survive another player's redraw", function()
    local c = start()
    Driver.menu(W, "Record battle") click("Bo", "Next", "Whole force", "Bo", "Whole force", "Next", "Next", "Next") local _, draft = next(c.drafts)
    Driver.type(W, "notes", "one\ntwo") Driver.menu(R) Mock.step(120) Driver.menu(R, "Log")
    Driver.walk(W, function(n, a) if n.tag == "InputField" and a.id:find("notes", 1, true) then eq(a.text, "one\ntwo") crusadeTrackerInput(Player.White, "one two", a.id) end end)
    eq(draft.notes, "one\ntwo")
end)
test("web pages that are not lists are refused with a reason", function()
    start() Driver.menu(W, "Forces") click("Import list")
    Driver.type(W, "url", "http://example.com/a") click("Download") assert(not Driver.has(W, "Found"))
    Mock.web["https://example.com/a"] = { text = "Not found (80 pts)", is_error = false, response_code = 404 }
    Driver.type(W, "url", "https://example.com/a") click("Download") Mock.step(10) assert(Driver.has(W, "404")) quiet()
end)
test("a battle can be undone and corrected from its page", function()
    local c = start(2)
    Driver.menu(W, "Battles") click("Open", "Undo battle", "Undo and correct it") eq(#c.battles, 1) assert(Driver.has(W, "Correct it and save it again"))
    click("Next", "Next", "Save battle") eq(#c.battles, 2) quiet()
end)
test("honours can be lost or put back from the card", function()
    start(6)
    local unit = nil
    for _, u in ipairs(require("src/crusade/Campaign").roster(player("Ana").id)) do if u.battleHonours[1] and u.battleHonours[1].fromRank then unit = unit or u end end
    local had, waiting = #unit.battleHonours, unit.pendingHonours
    Driver.menu(W, "Forces") for _, b in ipairs(Driver.buttons(W)) do if b.text == unit.name or b.text == "♦ " .. unit.name then Driver.press(W, b) break end end
    click("X", "Picked by mistake") eq(#unit.battleHonours, had - 1) eq(unit.pendingHonours, waiting + 1) quiet()
end)
test("a question answered late does nothing to something else", function()
    local c = start(3)
    Driver.menu(W, "Battles") click("Open", "Undo battle") Driver.menu(R, "Battles") Driver.click(R, "Open") Driver.click(R, "Undo battle")
    click({ "Undo battle", 1 }) Driver.click(R, "Undo battle", 1) eq(#c.battles, 2) assert(Driver.has(R, "no longer the latest"))
    c.currentPhase = 1 Driver.menu(W, "Dashboard") click("Next round") Driver.menu(R, "Dashboard") Driver.click(R, "Next round")
    click("Start round") Driver.click(R, "Start round") eq(c.currentPhase, 2)
end)
test("two people editing one rules list do not overwrite each other", function()
    local c = start()
    c.ruleset.resources = {} for _, n in ipairs({ "AA", "BB", "CC" }) do table.insert(c.ruleset.resources, { name = n, start = 0, perBattle = 0, perWin = 0 }) end
    require("src/crusade/Campaign").syncResources() player("Ana").resources.CC = 7
    Driver.menu(W, "Rules") click("Lists", { "Edit", 2 }) Driver.menu(R, "Rules") Driver.click(R, "Lists") Driver.click(R, "Remove") Driver.click(R, "Remove", 1)
    eq(#c.ruleset.resources, 2) Driver.type(W, "_name", "BB two") click("Save") eq(c.ruleset.resources[1].name, "BB two") eq(c.ruleset.resources[2].name, "CC") eq(player("Ana").resources.CC, 7)
    click({ "Edit", 2 }) table.remove(c.ruleset.resources, 2) Driver.type(W, "_name", "Lost") click("Save") eq(#c.ruleset.resources, 1) assert(Driver.has(W, "Yours was not saved"))
end)
test("team rows stay in place while their bonus changes", function()
    local c = start()
    Driver.menu(W, "Campaign") click("Teams") local teams = require("src/crusade/Campaign").teams()
    for _ = 1, 6 do click({ "+", 3 }) end eq(teams[2].campaignPoints, 6) eq(teams[1].campaignPoints, 0)
end)
test("clicks on their way still reach the right counter, and no other button", function()
    local c = start()
    local C = require("src/crusade/Campaign") c.sites = {} for _, n in ipairs({ "1st Array", "2nd Array" }) do C.addSite(n) end
    Driver.menu(W, "Campaign") click("Sites") local old = can(W, "Remove") C.removeSite(c.sites[1]) C.addSite("3rd Array")
    require("src/ui/App").requestRender() Mock.step() Driver.press(W, old) eq(can(W, "Cancel"), nil)
    Driver.menu(W, "Record battle") click("Bo", "Next", "Whole force", "Bo", "Whole force", "Next") local plus = can(W, "+1")
    for _ = 1, 3 do crusadeTrackerClick(Player.White, "-1", plus.id) end Mock.step(2) crusadeTrackerClick(Player.White, "-1", plus.id) Mock.step()
    local _, draft = next(c.drafts) eq(draft.participants[1].victoryPoints + draft.participants[2].victoryPoints, 4)
    crusadeTrackerClick(Player.White, "-1", plus.id) Mock.step() eq(draft.participants[1].victoryPoints + draft.participants[2].victoryPoints, 4, "a very old one")
end)
test("a stranger in the seat cannot use the last player's buttons", function()
    start()
    local ana = player("Ana") Driver.menu(W, "Forces") local plus, rp = can(W, "+"), ana.requisitionPoints
    Mock.seat({ { color = W, steam_name = "Gus", steam_id = "999" } }) crusadeTrackerClick(Player.White, "-1", plus.id) eq(ana.requisitionPoints, rp)
end)
test("archives of one campaign can be told apart, and old upgrades given back", function()
    local c = start()
    local V = require("src/persistence/Vault") V.archive() c.description = "x" V.archive() local seen = {}
    for _, s in ipairs(V.saved()) do eq(seen[s.label], nil, s.label) seen[s.label] = true end assert(seen.Archive)
    c.ruleset.upgrades = {} player("Ana").upgrades = { { name = "Old Forge", cost = 1, currency = "RP" } }
    Driver.menu(W, "Requisitions") click("Campaign upgrades", "Give back", { "Give back", 1 }) eq(#player("Ana").upgrades, 0) quiet()
end)
end
