--[[
CRUSADE CAMPAIGN TRACKER - Recording battles and looking back at them
The draft is kept in the campaign per seat, so closing the window or reloading
the table half way through does not lose it.
]]

local Kit = require("src/ui/Kit")
local App = require("src/ui/App")
local Utils = require("src/core/Utils")
local Store = require("src/core/Store")
local Library = require("src/rules/Library")
local Progression = require("src/crusade/Progression")
local Campaign = require("src/crusade/Campaign")
local Battle = require("src/crusade/Battle")
local Map = require("src/crusade/Map")
local Vault = require("src/persistence/Vault")
local Ruleset = require("src/rules/Ruleset")
local Dominatus = require("src/crusade/Dominatus")

local C = Kit.COLOR
local TESTS_PER_PAGE = 4
local STEPS = { "Setup", "Armies", "Results", "Aftermath", "Confirm" }
local RESULT_TEXT = { win = "Win", loss = "Loss", draw = "Draw" }
local RESULT_COLOR = { win = C.good, loss = C.bad, draw = C.info }

local steps, dominatus = {}, {}

-- "this round" or "this phase"
local function stretch() return Ruleset.phaseWord(Store.campaign.ruleset):lower() end

steps[1] = function(ctx, draft)
    local nodes = { Kit.heading("Who is fighting?") }
    local players = Campaign.players()
    for i = 1, #players, 4 do
        local cells = {}
        for j = i, i + 3 do
            local p = players[j]
            cells[#cells + 1] = p and ctx:check(Kit.clip(p.name, 16), Battle.participant(draft, p.id) ~= nil, function() Battle.toggleParticipant(draft, p.id) end) or Kit.space()
        end
        nodes[#nodes + 1] = Kit.row(cells, { h = 38 })
    end
    local sizes = {}
    for _, s in ipairs(Library.BATTLE_SIZES) do sizes[#sizes + 1] = { s.name, s.name .. " (" .. s.points .. ")" } end
    nodes[#nodes + 1] = Kit.row({ Kit.text("Battle size", { w = 120 }), ctx:choice(sizes, draft.size, function(s) draft.size = s end) }, { h = 36 })
    nodes[#nodes + 1] = Kit.row({ Kit.text("Mission", { w = 120 }), ctx:input("mission", { form = draft, placeholder = "Optional", limit = 60 }) }, { h = 36 })
    if Map.enabled() then
        local matchups = Map.matchups()
        nodes[#nodes + 1] = Kit.row({ Kit.text("Fought over", { w = 120 }), Kit.text(draft.hex and Map.label(draft.hex) or "Nowhere on the map", { bold = true }),
            ctx:button("Clear", function() draft.hex = nil end, { w = 80, disabled = draft.hex == nil }),
            ctx:button("Pick on the map", function() ctx:go("map") end, { w = 160 }) }, { h = 34 })
        local a, b = draft.participants[1], draft.participants[2]
        local pa, pb = a and Store.campaign.players[a.playerId], b and Store.campaign.players[b.playerId]
        if #draft.participants == 2 and pa.mapHex and pb.mapHex and pa.mapHex ~= pb.mapHex then
            -- Neighbours can fight over either hex; the players decide who attacks.
            local options = { { pa.mapHex, Kit.clip(pa.name, 14) .. "'s: " .. Kit.clip(Map.label(pa.mapHex), 18) }, { pb.mapHex, Kit.clip(pb.name, 14) .. "'s: " .. Kit.clip(Map.label(pb.mapHex), 18) } }
            nodes[#nodes + 1] = Kit.row({ Kit.text("Whose hex?", { w = 120 }), ctx:choice(options, draft.hex, function(k) draft.hex = k end) }, { h = 34 })
        end
        if #matchups > 0 then nodes[#nodes + 1] = Kit.heading("Matchups on the map") end
        for i = 1, math.min(5, #matchups) do
            local m = matchups[i]
            nodes[#nodes + 1] = ctx:button(Kit.clip(m.a.name, 18) .. " vs " .. Kit.clip(m.b.name, 18) .. " at " .. Kit.clip(Map.label(m.hex), 20) .. (m.contact == "same" and " (same hex)" or " (next to each other)") .. (m.played and " · played" or ""), function()
                local a, b = Battle.participant(draft, m.a.id), Battle.participant(draft, m.b.id)
                if a and b and #draft.participants == 2 then draft.hex = m.hex return end
                ctx:startBattle({ m.a.id, m.b.id }, m.hex)
            end, { align = "Left" })
        end
    end
    return nodes
end

local function participantTabs(ctx, draft)
    local v = ctx.view
    local current = Battle.participant(draft, v.battlePlayer or "") or draft.participants[1]
    v.battlePlayer = current.playerId
    local cells = {}
    for _, p in ipairs(draft.participants) do
        local player = Store.campaign.players[p.playerId]
        cells[#cells + 1] = ctx:button(Kit.clip(player.name, 18), function() v.battlePlayer, v.pages.battle = p.playerId, 1 end, { style = p == current and "active" or "normal", bold = p == current })
    end
    return current, Kit.row(cells, { h = 36, spacing = 4 })
end

steps[2] = function(ctx, draft)
    local p, tabs = participantTabs(ctx, draft)
    local limit, points = Library.find(Library.BATTLE_SIZES, draft.size).points, Battle.armyPoints(p)
    local roster = Campaign.roster(p.playerId)
    local nodes = { tabs, Kit.row({
        Kit.text(Kit.count(#p.units, "unit") .. ", " .. points .. " of " .. limit .. " pts", { bold = true, color = points > limit and C.bad or C.text }),
        ctx:button("Last army", function() if not Battle.repeatArmy(draft, p.playerId) then ctx:notify("This player has no earlier battle.") end end, { w = 110 }),
        ctx:button("Whole force", function() for _, u in ipairs(roster) do if not Utils.indexOf(p.units, u.id) then Battle.toggleUnit(draft, p.playerId, u.id) end end end, { w = 130 }),
        ctx:button("Clear", function() while #p.units > 0 do Battle.toggleUnit(draft, p.playerId, p.units[1]) end end, { w = 90, disabled = #p.units == 0 }),
    }, { h = 34 }) }
    if #roster == 0 then
        nodes[#nodes + 1] = Kit.row({ Kit.text(Dominatus.active() and "No units yet. You can go on without them, but kills and upgrades are then not tracked." or "This player has no units yet."), ctx:button("Go to Forces", function() ctx.view.playerId = p.playerId ctx:go("forces") end, { w = 150 }) }, { h = 34 })
    end
    local items, pager = ctx:page(roster, 24, "battle")
    for i = 1, #items, 2 do
        local cells = {}
        for j = i, i + 1 do
            local u = items[j]
            cells[#cells + 1] = u and ctx:check(Kit.clip(u.name, 30) .. "  " .. u.pointsCost, Utils.indexOf(p.units, u.id) ~= nil, function() Battle.toggleUnit(draft, p.playerId, u.id) end, { align = "Left", size = 14 }) or Kit.space()
        end
        nodes[#nodes + 1] = Kit.row(cells, { h = 32 })
    end
    nodes[#nodes + 1] = pager
    return nodes
end

steps[3] = function(ctx, draft)
    local p, tabs = participantTabs(ctx, draft)
    local nodes = { tabs }
    local function vp(d) p.victoryPoints = Utils.clamp(p.victoryPoints + d, 0, 999) end
    nodes[2] = Kit.row({
        Kit.text("Victory points", { w = 104 }),
        ctx:button("-1", function() vp(-1) end, { again = true, w = 36 }),
        ctx:input("victoryPoints", { form = p, id = "vp_" .. p.playerId, number = true, limit = 3, w = 70, size = 17, redraw = true,
            parse = function(text) return Utils.clamp(Utils.toInt(text, 0), 0, 999) end }),
        ctx:button("+1", function() vp(1) end, { again = true, w = 36 }), ctx:button("+5", function() vp(5) end, { again = true, w = 38 }),
        ctx:choice({ { "auto", "By VP" }, { "win", "Win" }, { "draw", "Draw" }, { "loss", "Loss" } }, p.result or "auto", function(r) p.result = r ~= "auto" and r or nil end, { size = 13 }),
        Kit.text(RESULT_TEXT[Battle.result(draft, p)], { w = 46, align = "Center", bold = true, color = RESULT_COLOR[Battle.result(draft, p)] }),
    }, { h = 36, spacing = 4 })
    if Dominatus.active() then return dominatus.results(ctx, draft, p, nodes) end
    local goal = Store.campaign.ruleset.pointsGoal
    nodes[3] = Kit.row({ Kit.text("Agendas", { w = 104 }), ctx:input("agendas", { form = p, id = "agendas_" .. p.playerId, placeholder = "Agendas and how they went (optional)", limit = 200 }),
        goal > 0 and ctx:check("Narrative goal met (+" .. goal .. ")", p.goalMet, function() p.goalMet = not p.goalMet or nil end, { w = 220, size = 14 }) or nil }, { h = 34 })
    local head = Kit.header({ { "Unit" }, { "Enemy units killed", 126, "Center" }, { "Bonus XP", 116, "Center" }, { "Marked", 84, "Center" }, { "Destroyed", 96, "Center" } })
    head.attributes.padding = "10 8 0 0"
    nodes[4] = head
    local items, pager = ctx:page(p.units, 8, "battle")
    for _, id in ipairs(items) do
        local u, unitId = Store.campaign.units[id], id
        local function count(map) return function(d) map[unitId] = math.max(0, (map[unitId] or 0) + d) if map[unitId] == 0 then map[unitId] = nil end end end
        nodes[#nodes + 1] = Kit.row({
            Kit.text(Kit.clip(u.name, 34), { bold = true, size = 14 }),
            ctx:stepper(draft.kills[id] or 0, count(draft.kills), { min = 0, w = 126 }),
            ctx:stepper(draft.bonusXP[id] or 0, count(draft.bonusXP), { min = 0, w = 116, disabled = not u.canGainXP }),
            ctx:check("Marked", draft.marked[id], function() ctx:report(Battle.toggleMarked(draft, p, unitId)) end, { w = 84, size = 13, disabled = not Progression.canBeMarked(u, Store.campaign.ruleset) }),
            ctx:check("Lost", draft.destroyed[id], function()
                draft.destroyed[unitId] = not draft.destroyed[unitId] or nil
                draft.outOfAction[unitId] = nil
            end, { w = 96, size = 13 }),
        }, { h = 38, pad = "10 8 2 2", color = C.card })
    end
    nodes[#nodes + 1] = pager
    return nodes
end

-- Dominatus: the agenda, and for every unit its kills, its upgrade card and whether it was lost.
function dominatus.results(ctx, draft, p, nodes)
    local rules, player = Store.campaign.ruleset, Store.campaign.players[p.playerId]
    local agendas, at = Dominatus.agendas(p.playerId, draft.phase or Store.campaign.currentPhase), 0
    for i, a in ipairs(agendas) do if a.name == p.agenda then at = i end end
    nodes[3] = Kit.row({ Kit.text("Agenda", { w = 104 }),
        ctx:button(p.agenda or "None attempted", function()
            p.agenda = (agendas[at + 1] or {}).name
            if not p.agenda then p.agendaGained = nil end
        end, { w = 250, style = p.agenda and "active" or "normal", disabled = #agendas == 0 }),
        Kit.text("Agenda Achieved cards", { align = "Right", color = C.muted }),
        ctx:stepper(p.agendaGained or 0, function(d) p.agendaGained = Utils.clamp((p.agendaGained or 0) + d, 0, rules.agendaMax) end, { min = 0, max = math.max(0, rules.agendaMax - player.agendaCards), w = 126, disabled = not p.agenda }) }, { h = 34 })
    local used = Battle.upgradesUsed(draft, p)
    nodes[4] = Kit.text(p.agenda and "Usually 1 card for 35 or more VP from the agenda's mission, or for meeting its other condition. See the card." or "Click the agenda to choose the one this player attempted.", { size = 13, color = C.muted, h = 20 })
    if #p.units == 0 then return nodes end
    local head = Kit.header({ { "Unit" }, { "Enemy units killed", 126, "Center" }, { "Upgrade card (" .. used .. " of " .. Dominatus.upgradeLimit() .. ")", 230, "Center" }, { "Destroyed", 96, "Center" } })
    head.attributes.padding = "10 8 0 0"
    nodes[5] = head
    local items, pager = ctx:page(p.units, 8, "battle")
    for _, id in ipairs(items) do
        local u, unitId = Store.campaign.units[id], id
        nodes[#nodes + 1] = Kit.row({
            Kit.text(Kit.clip(u.name, 34), { bold = true, size = 14 }),
            ctx:stepper(draft.kills[id] or 0, function(d) local n = math.max(0, (draft.kills[unitId] or 0) + d) draft.kills[unitId] = n > 0 and n or nil end, { min = 0, w = 126 }),
            -- The cards say "one CHARACTER model".
            u.isCharacter and ctx:button(draft.upgrades[id] or "None", function() ctx:report(Battle.cycleUpgrade(draft, p, unitId)) end, { w = 230, size = 13, style = draft.upgrades[id] and "active" or "normal", disabled = #player.cards == 0 })
                or Kit.text("CHARACTERS only", { w = 230, size = 13, align = "Center", color = C.muted }),
            ctx:check("Lost", draft.destroyed[id], function() draft.destroyed[unitId] = not draft.destroyed[unitId] or nil end, { w = 96, size = 13 }),
        }, { h = 38, pad = "10 8 2 2", color = C.card })
    end
    nodes[#nodes + 1] = pager
    return nodes
end

-- Dominatus: the card each player draws after the battle.
function dominatus.cards(ctx, draft)
    local nodes = { Kit.text("Draw here, or choose the card you drew from your own deck with < and >.", { color = C.muted }) }
    local items, pager = ctx:page(draft.participants, 3, "spoils")
    for _, p in ipairs(items) do
        local player, result = Store.campaign.players[p.playerId], Battle.result(draft, p)
        local due = Dominatus.spoils(draft, p, result)
        local rows = { Kit.row({ Kit.seat(player, { h = 26, text = Kit.clip(player.name, 24) }), Kit.text(RESULT_TEXT[result], { w = 60, bold = true, color = RESULT_COLOR[result] }),
            Kit.text(due and "Keeps 1 of " .. due.count .. " " .. due.kind .. (due.count == 1 and " card" or " cards") or "No card", { w = 260, align = "Right", bold = true, color = due and C.gold or C.muted }) }, { h = 26 }) }
        if due then
            local cells = { ctx:button(p.drawn and "Draw again" or "Draw", function() Battle.drawSpoils(draft, p) end, { w = 110, style = p.drawn and "normal" or "primary" }) }
            for _, name in ipairs(p.drawn or {}) do
                cells[#cells + 1] = ctx:button(Kit.clip(name, 22), function() p.card = name end, { size = 14, style = p.card == name and "active" or "normal", bold = p.card == name })
            end
            cells[#cells + 1] = not p.drawn and Kit.space() or nil
            rows[2] = Kit.row(cells, { h = 34 })
            local at = 0
            for i, card in ipairs(due.cards) do if card.name == p.card then at = i end end
            local function pick(i) p.card = due.cards[(i - 1) % #due.cards + 1].name end
            local chosen = due.cards[at]
            rows[3] = Kit.row({ ctx:button("<", function() pick(at > 0 and at - 1 or #due.cards) end, { w = 36 }),
                Kit.text(chosen and Kit.clip(chosen.name .. ": " .. (chosen.description or ""), 104) or p.drawn and "Choose one of the drawn cards" or "Nothing chosen yet", { align = "Center", size = chosen and 14 or 15, bold = chosen ~= nil, color = chosen and C.text or C.muted }),
                ctx:button(">", function() pick(at + 1) end, { w = 36 }) }, { h = 34 })
        else
            rows[2] = Kit.text(Dominatus.isLast(draft.phase) and "Only the victor gains a card in the last phase." or "This player already has every card that could be drawn.", { size = 14, color = C.muted, h = 24 })
        end
        nodes[#nodes + 1] = Kit.card(rows, { spacing = 5 })
    end
    nodes[#nodes + 1] = pager
    return nodes
end

steps[4] = function(ctx, draft)
    if Dominatus.active() then return dominatus.cards(ctx, draft) end
    local rules, list = Store.campaign.ruleset, Battle.unitsToTest(draft)
    local nodes = { Kit.row({ Kit.text("Destroyed units test on a D6: " .. rules.outOfActionPass .. "+ passes."),
        ctx:button("Roll all", function() for _, u in ipairs(list) do if not draft.outOfAction[u.id] then Battle.recordTest(draft, u.id, math.random(6)) end end end, { w = 120, style = "primary", disabled = #list == 0 }) }, { h = 34 }) }
    if #list == 0 then nodes[2] = Kit.card({ Kit.text("No units need an Out of Action test.", { h = 30 }) }) end
    local items, pager = ctx:page(list, TESTS_PER_PAGE, "tests")
    for _, u in ipairs(items) do
        local test, cells = draft.outOfAction[u.id], {}
        local modifier = Progression.outOfActionModifier(u, rules)
        local owner = Store.campaign.players[u.ownerId]
        local rows = { Kit.row({ Kit.seat(owner, { h = 26, text = Kit.clip(u.name, 30) .. " · " .. Kit.clip(owner.name, 10) }), Kit.text(modifier ~= 0 and Utils.signed(modifier) .. " to the roll" or "", { w = 110, color = C.bad, size = 14 }),
            Kit.text(test and "Rolled " .. test.roll .. (test.passed and ": recovered" or ": failed") or "Roll here, or enter your dice", { w = 230, align = "Right", bold = test ~= nil, color = test and (test.passed and C.good or C.bad) or C.muted }) }, { h = 26 }) }
        cells[1] = ctx:button("Roll", function() Battle.recordTest(draft, u.id, math.random(6)) end, { w = 90, style = "primary", disabled = test ~= nil })
        for n = 1, 6 do cells[#cells + 1] = ctx:button(n, function() Battle.recordTest(draft, u.id, n) end, { w = 44, style = test and test.roll == n and "active" or "normal" }) end
        cells[#cells + 1] = Kit.space()
        rows[2] = Kit.row(cells, { h = 32 })
        if test and not test.passed then
            if test.choice == "lost" then
                rows[3] = Kit.text("No scar slots and no honours left: this unit is permanently destroyed.", { color = C.bad, bold = true, h = 32 })
            else
                local options = {}
                if Battle.canTakeScar(u) then for _, s in ipairs(Progression.availableScars(u, rules)) do options[#options + 1] = { "scar", s.name, "Battle Scar: " .. s.name .. ". " .. (s.description or "") } end end
                for _, h in ipairs(u.battleHonours) do options[#options + 1] = { "blow", h.id, "Devastating Blow: lose " .. h.name .. (h.weapon and " on the " .. h.weapon or "") } end
                local at = 1
                for i, o in ipairs(options) do if test.choice == o[1] and test.value == o[2] then at = i end end
                local chosen = test.choice and options[at]
                local function pick(i) i = (i - 1) % #options + 1 Battle.resolveTest(draft, u.id, options[i][1], options[i][2]) end
                rows[3] = Kit.row({ Kit.text("Price", { w = 50, color = C.muted }),
                    ctx:button("<", function() pick(chosen and at - 1 or #options) end, { w = 36 }),
                    Kit.text(chosen and Kit.clip(chosen[3], 105) or not Battle.canTakeScar(u) and "Choose an honour to lose" or "Choose a scar" .. (#u.battleHonours > 0 and ", or an honour to lose" or ""), { align = "Center", bold = chosen ~= nil, size = chosen and 13 or 15, color = chosen and C.bad or C.gold }),
                    ctx:button(">", function() pick(chosen and at + 1 or 1) end, { w = 36 }),
                    ctx:button("Random scar", function()
                        local scars = Progression.availableScars(u, rules)
                        Battle.resolveTest(draft, u.id, "scar", scars[math.random(#scars)].name)
                    end, { w = 120, size = 14, disabled = not Battle.canTakeScar(u) }) }, { h = 32 })
            end
        else
            rows[3] = Kit.text(test and "Back in the fight." or "", { color = C.muted, h = 32 })
        end
        nodes[#nodes + 1] = Kit.card(rows, { spacing = 4 })
    end
    nodes[#nodes + 1] = pager
    return nodes
end

steps[5] = function(ctx, draft)
    local rules, nodes, captor = Store.campaign.ruleset, {}, Battle.captor(draft)
    local rows = {}
    for _, p in ipairs(draft.participants) do
        local player, r = Store.campaign.players[p.playerId], Battle.rewards(draft, p)
        local result = r.result
        local spent = draft.owed and draft.owed[p.playerId] and draft.owed[p.playerId].rp > 0
        local gains = {}
        if Dominatus.active() then
            if p.card then gains[1] = p.card end
            if p.agenda then gains[#gains + 1] = p.agenda .. ": " .. (r.agendas > 0 and Kit.count(r.agendas, "Agenda Achieved card") or "not achieved") end
        else
            gains[1] = Utils.signed(r.rp) .. " RP" .. (spent and " (already counted)" or r.rp == 0 and rules.rpPerBattle > 0 and " (at the cap)" or "")
        end
        if captor == player then gains[#gains + 1] = "takes " .. Map.label(draft.hex) end
        if r.campaignPoints ~= 0 then gains[#gains + 1] = (r.campaignPoints > 0 and "+" or "") .. Kit.count(r.campaignPoints, "campaign point") end
        for _, res in ipairs(rules.resources) do
            if r.resources[res.name] then gains[#gains + 1] = Utils.signed(r.resources[res.name]) .. " " .. res.name end
        end
        nodes[#nodes + 1] = Kit.row({ Kit.seat(player, { w = 210, text = Kit.clip(player.name, 20) }), Kit.text(RESULT_TEXT[result], { w = 50, bold = true, color = RESULT_COLOR[result] }),
            Kit.text(p.victoryPoints .. " VP", { w = 64 }), Kit.text(Kit.clip(table.concat(gains, ", "), 56), { size = 14, color = C.muted }) }, { h = 32, pad = "12 8 2 2", color = C.card })
        for _, id in ipairs(p.units) do
            local u = Store.campaign.units[id]
            local xp, parts = Battle.xpFor(draft, p, u)
            local fate = Battle.outcome(draft, u)
            if fate == "Passed" then fate = nil end
            local rank = Progression.rankFor({ experiencePoints = u.experiencePoints + xp, isCharacter = u.isCharacter, hasLegendaryVeterans = u.hasLegendaryVeterans }, rules)
            if rank > u.rank then table.insert(parts, 1, "becomes " .. Library.RANKS[rank]) end
            rows[#rows + 1] = { u = u, player = player, xp = xp, fate = fate, up = rank > u.rank, why = table.concat(parts, ", ") }
        end
    end
    local items, pager = ctx:page(rows, math.max(2, math.min(9, math.floor((480 - 40 * #draft.participants) / 36))), "review")
    for _, r in ipairs(items) do
        local id = r.u.id
        nodes[#nodes + 1] = Dominatus.active() and Kit.row({ Kit.swatch(Library.colorHex(r.player.color), { w = 8 }), Kit.text(Kit.clip(r.u.name, 34), { w = 280, size = 14 }), Kit.text(Kit.count(draft.kills[id] or 0, "kill"), { w = 70, size = 14 }),
            Kit.text(draft.destroyed[id] and "Destroyed" or "Survived", { w = 90, size = 14, color = draft.destroyed[id] and C.bad or C.muted }), Kit.text(draft.upgrades[id] or "", { size = 14, color = C.gold }) }, { h = 28 })
            or Kit.row({ Kit.swatch(Library.colorHex(r.player.color), { w = 8 }), Kit.text(Kit.clip(r.u.name, 30), { w = 240, size = 14 }), Kit.text("+" .. r.xp .. " XP", { w = 64, bold = true, color = r.xp > 0 and C.good or C.muted }),
            r.fate and Kit.text(Kit.clip(r.fate, 28), { w = 186, size = 13, bold = true, color = C.bad }) or Kit.space({ w = 1 }),
            Kit.text(Kit.clip(r.why, r.fate and 32 or 58), { size = 13, color = r.up and C.gold or C.muted }) }, { h = 28 })
    end
    nodes[#nodes + 1] = pager
    nodes[#nodes + 1] = Kit.row({ Kit.text("Battle notes", { w = 104, top = true }), ctx:input("notes", { form = draft, multiline = true, limit = 600, placeholder = "What happened? (optional)" }) }, { h = 70 })
    return nodes
end

App.register("battle", {
    title = "Record a battle",
    build = function(ctx)
        local c, v = Store.campaign, ctx.view
        if #Campaign.players() < 2 then
            return { Kit.text("A battle needs at least two players.", { h = 30 }), Kit.row({ ctx:button("Add players", function() ctx:go("settings") end, { w = 160, style = "primary" }), Kit.space() }) }
        end
        if c.finished then
            return { Kit.text("This campaign is finished: " .. c.finished .. ".", { h = 30, bold = true }), Kit.text("Reopen it on the dashboard to record more battles.", { h = 30, color = C.muted }) }
        end
        local draft = ctx:draft()
        if not draft then
            local own = Campaign.playerForSeat(ctx.color, Player[ctx.color].steam_id)
            draft = Battle.newDraft(own and { own.id } or {})
            ctx:setDraft(draft)
        end
        -- When locked, players record only battles they fought in.
        local function allowed()
            if ctx:canOrganise() then return true end
            local own = Campaign.playerForSeat(ctx.color, Player[ctx.color].steam_id)
            if own and Battle.participant(draft, own.id) then return true end
            ctx:notify("The campaign is locked: you can only record your own battles.")
            return false
        end
        local function forward() draft.step, v.pages = draft.step + 1, {} end
        Battle.prune(draft)
        if draft.step > 1 and #draft.participants < 2 then draft.step = 1 end
        local progress = {}
        for i, name in ipairs(STEPS) do
            progress[i] = Kit.text(i .. ". " .. (i == 4 and Dominatus.active() and "Cards" or name), { align = "Center", bold = i == draft.step, color = i == draft.step and C.gold or i < draft.step and C.good or C.muted })
        end
        local nodes = { Kit.row(progress, { h = 30, color = C.card }) }
        for _, n in ipairs(steps[draft.step](ctx, draft)) do nodes[#nodes + 1] = n end
        nodes[#nodes + 1] = Kit.space()
        nodes[#nodes + 1] = Kit.row({
            ctx:button(draft.step == 1 and "Start again" or "Previous", function()
                if draft.step > 1 then draft.step, v.pages = draft.step - 1, {} return end
                if not Battle.isStarted(draft) then return ctx:setDraft(nil) end
                ctx:confirm("Clear everything entered for this battle?", "Clear it", function() ctx:setDraft(nil) end)
            end, { w = 140 }),
            Kit.space(),
            ctx:button(draft.step == #STEPS and "Save battle" or "Next", function()
                if draft.step < #STEPS then
                    local ok, reason, unitId = Battle.validate(draft, draft.step)
                    if not ok then
                        for i, u in ipairs(Battle.unitsToTest(draft)) do
                            if u.id == unitId then v.pages.tests = math.ceil(i / TESTS_PER_PAGE) end
                        end
                        return ctx:notify(reason)
                    end
                    if not allowed() then return end
                    -- Both players may record the same game. Ask now, before the typing.
                    local twin = draft.step == 1 and Battle.duplicateOf(draft)
                    if not twin or draft.twin == twin.id then return forward() end
                    return ctx:confirm("These players already have a battle this " .. stretch() .. ": " .. Battle.headline(twin, 90) .. ". Is this another game?", "Another game", function() draft.twin = twin.id forward() end)
                end
                if not allowed() then return end
                local function save()
                    local record, reason = Battle.commit(draft)
                    if not record then return ctx:notify(reason) end
                    ctx:setDraft(nil)
                    local safe = Vault.backup()
                    v.stack = {}
                    ctx:go("battleDetail", { battleId = record.id })
                    v.stack = {}
                    ctx:notify(safe and "Battle saved." or "Battle saved, but the notebook backup could not be written.", safe)
                    broadcastToAll(Battle.headline(record), { 0.88, 0.72, 0.35 })
                end
                local twin = Battle.duplicateOf(draft)
                if not twin or draft.twin == twin.id then return save() end
                ctx:confirm("These players already have a battle this " .. stretch() .. ": " .. Battle.headline(twin, 90) .. ". Is this another game?", "Save another", save)
            end, { w = 160, style = "primary", bold = true }),
        }, { h = 42 })
        return nodes
    end,
})

App.register("history", {
    title = "Battles",
    build = function(ctx)
        local c, list = Store.campaign, {}
        for i = #c.battles, 1, -1 do list[#list + 1] = c.battles[i] end
        local nodes = { Kit.row({ Kit.text(Kit.count(#list, "battle") .. " recorded", { color = C.muted }), ctx:button("Record battle", function() ctx:go("battle") end, { w = 150, style = "primary", disabled = c.finished ~= nil }) }, { h = 36 }) }
        local items, pager = ctx:page(list, 9, "history")
        for _, b in ipairs(items) do
            local scores = {}
            for _, p in ipairs(b.participants) do scores[#scores + 1] = Kit.clip(p.name, math.max(5, math.floor(56 / #b.participants) - 5)) .. " " .. p.victoryPoints end
            nodes[#nodes + 1] = Kit.row({
                Kit.column({ Kit.text(Battle.headline(b, 72), { bold = true, h = 20 }),
                    Kit.text(Kit.clip(table.concat(scores, ", ") .. " · " .. Ruleset.phaseWord(Store.campaign.ruleset) .. " " .. (b.phase or 1) .. " · " .. Utils.formatDate(b.date) .. ((b.mission or "") ~= "" and " · " .. b.mission or ""), 92), { size = 13, h = 18, color = C.muted }) }, { spacing = 2 }),
                ctx:button("Open", function() ctx:go("battleDetail", { battleId = b.id }) end, { w = 80 }),
            }, { h = 52, pad = "12 8 6 6", color = C.card })
        end
        nodes[#nodes + 1] = pager
        return nodes
    end,
})

App.register("battleDetail", {
    section = "history",
    title = function(ctx)
        for _, b in ipairs(Store.campaign.battles) do if b.id == ctx.params.battleId then return "Battle " .. (b.number or "?") end end
        return "Battle"
    end,
    build = function(ctx)
        local c, b = Store.campaign, nil
        for _, x in ipairs(c.battles) do if x.id == ctx.params.battleId then b = x end end
        if not b then return { Kit.text("This battle has been undone.", { h = 30 }) } end
        local last = Battle.canUndo(b)
        local place = b.hex and Map.enabled() and " · " .. Map.label(b.hex) or ""
        local nodes = { Kit.row({ Kit.text(Kit.clip(Utils.formatDate(b.date) .. " · " .. Ruleset.phaseWord(Store.campaign.ruleset) .. " " .. (b.phase or 1) .. " · " .. (b.size or "") .. ((b.mission or "") ~= "" and " · " .. b.mission or "") .. place, 80), { color = C.muted }),
            ctx:button("Undo battle", function()
                local function leave() ctx:go("history") ctx.view.stack = {} end
                ctx:confirm("Undo battle " .. (b.number or "") .. "? The " .. (Dominatus.active() and "cards and tallies" or "XP, tallies, scars, RP and territory") .. " it gave are taken back. Purchases, honours and edits made since then stay.", "Undo battle",
                    function() if ctx:report(Battle.undoLast(b.id)) then leave() end end,
                    b.undo.draft and not c.finished and { "Undo and correct it", function()
                        if Battle.isStarted(ctx:draft()) then return ctx:notify("Finish or clear the battle you are entering first.") end
                        local draft, message = Battle.reopen(b.id)
                        if not draft then return ctx:notify(message) end
                        ctx:setDraft(draft)
                        leave()
                        ctx:go("battle")
                        ctx:notify(message .. " Correct it and save it again.", true)
                    end } or nil)
            end, { w = 130, disabled = not last or not ctx:canOrganise() }) }, { h = 34 }) }
        local rows, waiting, written = {}, {}, (b.notes or "") ~= ""
        for _, p in ipairs(b.participants) do
            written = written or (p.agendas or "") ~= ""
            for _, id in ipairs(p.units) do
                local u = c.units[id]
                if u and u.pendingHonours > 0 and not u.isFallen then waiting[#waiting + 1] = u end
            end
        end
        if written or #waiting > 0 then
            nodes[#nodes + 1] = Kit.row({
                written and ctx:choice({ { false, "Units" }, { true, "Notes and agendas" } }, ctx.params.notes or false, function(on) ctx.params.notes = on end, { w = 330 }) or Kit.space({ w = 1 }),
                Kit.space(),
                #waiting > 0 and ctx:button("Pick honours (" .. #waiting .. ")", function() ctx:go("honours") end, { w = 170, style = "primary" }) or Kit.space({ w = 1 }) }, { h = 34 })
        end
        if ctx.params.notes and written then
            if (b.notes or "") ~= "" then nodes[#nodes + 1] = Kit.card({ Kit.heading("Notes"), Kit.text(b.notes, { top = true, h = 130, size = 14 }) }) end
            local noted = {}
            for _, p in ipairs(b.participants) do if (p.agendas or "") ~= "" then noted[#noted + 1] = p end end
            local items, pager = ctx:page(noted, 5, "agendas")
            for _, p in ipairs(items) do
                nodes[#nodes + 1] = Kit.card({ Kit.text("Agendas: " .. p.name, { bold = true, size = 14, h = 20 }), Kit.text(p.agendas, { top = true, size = 13, h = 34, color = C.muted }) }, { pad = "12 12 4 4", spacing = 2 })
            end
            nodes[#nodes + 1] = pager
            return nodes
        end
        for _, p in ipairs(b.participants) do
            nodes[#nodes + 1] = Kit.row({ Kit.seat({ color = p.color or "Grey", name = p.name }, { w = 220, text = Kit.clip(p.name, 20) }), Kit.text(RESULT_TEXT[p.result], { w = 60, bold = true, color = RESULT_COLOR[p.result] }),
                Kit.text(p.victoryPoints .. " VP", { w = 70 }), Kit.text(Dominatus.active() and Kit.clip((p.card or "No card") .. (p.agenda and " · " .. p.agenda .. ((p.agendaGained or 0) > 0 and " achieved (" .. p.agendaGained .. ")" or ", not achieved") or ""), 60) or Utils.signed(p.rp or 0) .. " RP" .. ((p.campaignPoints or 0) > 0 and ", +" .. Kit.count(p.campaignPoints, "campaign point") or ""), { size = 13, color = C.muted }) }, { h = 34, pad = "12 8 2 2", color = C.card })
            for _, id in ipairs(p.units) do rows[#rows + 1] = { id = id, color = p.color or "Grey" } end
        end
        if b.captured and c.players[b.captured] then nodes[#nodes + 1] = Kit.text(c.players[b.captured].name .. " captured " .. Map.label(b.hex) .. ".", { color = C.gold }) end
        if #rows > 0 then nodes[#nodes + 1] = Kit.header({ { "", 8 }, { "Unit" }, { Dominatus.active() and "" or "XP", 60, "Center" }, { "Kills", 60, "Center" }, { "Outcome", 330 } }) end
        local items, pager = ctx:page(rows, math.max(3, math.min(11, math.floor((508 - 42 * #b.participants) / 38))), "detail")
        for _, r in ipairs(items) do
            local u, id = c.units[r.id], r.id
            local out = b.outOfAction[id]
            local outcome = (b.destroyed[id] and (out and (out.outcome == "Passed" and "Destroyed, recovered" or out.outcome) .. " (rolled " .. out.roll .. ")" or "Destroyed") or "Survived") .. (b.marked[id] and ". Marked for Greatness" or "") .. (b.upgrades[id] and ", with " .. b.upgrades[id] or "")
            nodes[#nodes + 1] = Kit.row({ Kit.swatch(Library.colorHex(r.color), { w = 8 }),
                ctx:button(Kit.clip(b.unitNames[id] or (u and u.name) or "Unknown unit", 34), function() ctx:go("unit", { unitId = id }) end, { style = "link", align = "Left", size = 14, disabled = u == nil }),
                Kit.text(Dominatus.active() and "" or "+" .. (b.xp[id] or 0), { w = 60, align = "Center" }), Kit.text(b.kills[id] or 0, { w = 60, align = "Center" }),
                Kit.text(Kit.clip(outcome, 48), { w = 330, size = 13, color = b.destroyed[id] and C.bad or C.muted }) }, { h = 30 })
        end
        nodes[#nodes + 1] = pager
        return nodes
    end,
})
