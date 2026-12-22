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

local C = Kit.COLOR
local STEPS = { "Setup", "Armies", "Results", "Aftermath", "Confirm" }
local RESULT_TEXT = { win = "Win", loss = "Loss", draw = "Draw" }
local RESULT_COLOR = { win = C.good, loss = C.bad, draw = C.info }

local steps = {}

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
            nodes[#nodes + 1] = ctx:button(m.a.name .. " vs " .. m.b.name .. " at " .. Map.label(m.hex) .. (m.contact == "same" and " (same hex)" or " (next to each other)") .. (m.played and " · played" or ""), function()
                while #draft.participants > 0 do Battle.toggleParticipant(draft, draft.participants[1].playerId) end
                Battle.toggleParticipant(draft, m.a.id)
                Battle.toggleParticipant(draft, m.b.id)
                draft.hex = m.hex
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
        ctx:button("Whole force", function() for _, u in ipairs(roster) do if not Utils.indexOf(p.units, u.id) then Battle.toggleUnit(draft, p.playerId, u.id) end end end, { w = 130 }),
        ctx:button("Clear", function() while #p.units > 0 do Battle.toggleUnit(draft, p.playerId, p.units[1]) end end, { w = 90, disabled = #p.units == 0 }),
    }, { h = 34 }) }
    if #roster == 0 then
        nodes[#nodes + 1] = Kit.row({ Kit.text("This player has no units yet."), ctx:button("Go to Forces", function() ctx.view.playerId = p.playerId ctx:go("forces") end, { w = 150 }) }, { h = 34 })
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
        ctx:button("-10", function() vp(-10) end, { again = true, w = 42 }), ctx:button("-1", function() vp(-1) end, { again = true, w = 36 }),
        Kit.text(p.victoryPoints, { w = 46, align = "Center", bold = true, size = 18 }),
        ctx:button("+1", function() vp(1) end, { again = true, w = 36 }), ctx:button("+5", function() vp(5) end, { again = true, w = 38 }), ctx:button("+10", function() vp(10) end, { again = true, w = 42 }),
        ctx:choice({ { "auto", "By VP" }, { "win", "Win" }, { "draw", "Draw" }, { "loss", "Loss" } }, p.result or "auto", function(r) p.result = r ~= "auto" and r or nil end, { size = 13 }),
        Kit.text(RESULT_TEXT[Battle.result(draft, p)], { w = 46, align = "Center", bold = true, color = RESULT_COLOR[Battle.result(draft, p)] }),
    }, { h = 36, spacing = 4 })
    nodes[3] = Kit.row({ Kit.text("Agendas", { w = 104 }), ctx:input("agendas", { form = p, id = "agendas_" .. p.playerId, placeholder = "Agendas and how they went (optional)", limit = 200 }) }, { h = 34 })
    local head = Kit.header({ { "Unit" }, { "Enemy units killed", 126, "Center" }, { "Bonus XP", 116, "Center" }, { "Marked", 84, "Center" }, { "Destroyed", 96, "Center" } })
    head.attributes.padding = "10 8 0 0"
    nodes[4] = head
    local items, pager = ctx:page(p.units, 11, "battle")
    for _, id in ipairs(items) do
        local u, unitId = Store.campaign.units[id], id
        local function count(map) return function(d) map[unitId] = math.max(0, (map[unitId] or 0) + d) if map[unitId] == 0 then map[unitId] = nil end end end
        nodes[#nodes + 1] = Kit.row({
            Kit.text(Kit.clip(u.name, 28), { bold = true, size = 14 }),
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

steps[4] = function(ctx, draft)
    local rules, list = Store.campaign.ruleset, Battle.unitsToTest(draft)
    local nodes = { Kit.row({ Kit.text("Destroyed units test on a D6: " .. rules.outOfActionPass .. "+ passes."),
        ctx:button("Roll all", function() for _, u in ipairs(list) do if not draft.outOfAction[u.id] then Battle.recordTest(draft, u.id, math.random(6)) end end end, { w = 120, style = "primary", disabled = #list == 0 }) }, { h = 34 }) }
    if #list == 0 then nodes[2] = Kit.card({ Kit.text("No units need an Out of Action test.", { h = 30 }) }) end
    local items, pager = ctx:page(list, 4, "tests")
    for _, u in ipairs(items) do
        local test, cells = draft.outOfAction[u.id], {}
        local modifier = Progression.outOfActionModifier(u, rules)
        local owner = Store.campaign.players[u.ownerId]
        local rows = { Kit.row({ Kit.seat(owner, { h = 26, text = Kit.clip(u.name, 26) .. " · " .. Kit.clip(owner.name, 12) }), Kit.text(modifier ~= 0 and Utils.signed(modifier) .. " to the roll" or "", { w = 110, color = C.bad, size = 14 }),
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
                if Battle.canTakeScar(u) then for _, s in ipairs(Progression.availableScars(u, rules)) do options[#options + 1] = { "scar", s.name, s.name } end end
                for _, h in ipairs(u.battleHonours) do options[#options + 1] = { "blow", h.id, "Lose " .. h.name } end
                local at = 1
                for i, o in ipairs(options) do if test.choice == o[1] and test.value == o[2] then at = i end end
                local chosen = test.choice and options[at]
                local function pick(i) i = (i - 1) % #options + 1 Battle.resolveTest(draft, u.id, options[i][1], options[i][2]) end
                rows[3] = Kit.row({ Kit.text("Price", { w = 50, color = C.muted }),
                    ctx:button("<", function() pick(chosen and at - 1 or #options) end, { w = 36 }),
                    Kit.text(chosen and Kit.clip((chosen[1] == "scar" and "Battle Scar: " or "Devastating Blow: ") .. chosen[3], 52) or not Battle.canTakeScar(u) and "Choose an honour to lose" or "Choose a scar" .. (#u.battleHonours > 0 and ", or an honour to lose" or ""), { align = "Center", bold = chosen ~= nil, color = chosen and C.bad or C.gold }),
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
    local rules, nodes = Store.campaign.ruleset, {}
    local rows = {}
    for _, p in ipairs(draft.participants) do
        local player, result = Store.campaign.players[p.playerId], Battle.result(draft, p)
        local gains = { "+" .. (rules.rpPerBattle + (result == "win" and rules.rpWin or 0)) .. " RP" }
        local points = ({ win = rules.pointsWin, draw = rules.pointsDraw, loss = rules.pointsLoss })[result]
        if points > 0 then gains[#gains + 1] = "+" .. points .. " campaign points" end
        for _, r in ipairs(rules.resources) do
            local n = (r.perBattle or 0) + (result == "win" and (r.perWin or 0) or 0)
            if n > 0 then gains[#gains + 1] = "+" .. n .. " " .. r.name end
        end
        nodes[#nodes + 1] = Kit.row({ Kit.seat(player, { w = 210, text = Kit.clip(player.name, 20) }), Kit.text(RESULT_TEXT[result], { w = 50, bold = true, color = RESULT_COLOR[result] }),
            Kit.text(p.victoryPoints .. " VP", { w = 64 }), Kit.text(Kit.clip(table.concat(gains, ", "), 56), { size = 14, color = C.muted }) }, { h = 32, pad = "12 8 2 2", color = C.card })
        for _, id in ipairs(p.units) do
            local u = Store.campaign.units[id]
            local xp, parts = Battle.xpFor(draft, p, u)
            rows[#rows + 1] = { u = u, player = player, xp = xp, why = table.concat(parts, ", ") }
        end
    end
    local items, pager = ctx:page(rows, 9, "review")
    for _, r in ipairs(items) do
        nodes[#nodes + 1] = Kit.row({ Kit.swatch(Library.colorHex(r.player.color), { w = 8 }), Kit.text(Kit.clip(r.u.name, 30), { w = 240, size = 14 }), Kit.text("+" .. r.xp .. " XP", { w = 64, bold = true, color = r.xp > 0 and C.good or C.muted }),
            Kit.text(Kit.clip(r.why, 58), { size = 13, color = C.muted }) }, { h = 28 })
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
        local draft = c.drafts[ctx.color]
        if not draft then
            draft = Battle.newDraft()
            draft.step = 1
            c.drafts[ctx.color] = draft
        end
        Battle.prune(draft)
        if draft.step > 1 and #draft.participants < 2 then draft.step = 1 end
        local progress = {}
        for i, name in ipairs(STEPS) do
            progress[i] = Kit.text(i .. ". " .. name, { align = "Center", bold = i == draft.step, color = i == draft.step and C.gold or i < draft.step and C.good or C.muted })
        end
        local nodes = { Kit.row(progress, { h = 30, color = C.card }) }
        for _, n in ipairs(steps[draft.step](ctx, draft)) do nodes[#nodes + 1] = n end
        nodes[#nodes + 1] = Kit.space()
        nodes[#nodes + 1] = Kit.row({
            ctx:button(draft.step == 1 and "Start again" or "Previous", function()
                if draft.step == 1 then c.drafts[ctx.color] = nil else draft.step, v.pages = draft.step - 1, {} end
            end, { w = 140 }),
            Kit.space(),
            ctx:button(draft.step == #STEPS and "Save battle" or "Next", function()
                if draft.step < #STEPS then
                    local ok, reason = Battle.validate(draft, draft.step)
                    if not ok then return ctx:notify(reason) end
                    for _, p in ipairs(draft.participants) do
                        if draft.step == 1 and not ctx:canEdit(p.playerId) and not ctx:canOrganise() then
                            local own = Campaign.playerForSeat(ctx.color, Player[ctx.color].steam_id)
                            if not own or not Battle.participant(draft, own.id) then return ctx:notify("The campaign is locked: you can only record your own battles.") end
                        end
                    end
                    draft.step, v.pages = draft.step + 1, {}
                    return
                end
                local function save()
                    local record, reason = Battle.commit(draft)
                    if not record then return ctx:notify(reason) end
                    c.drafts[ctx.color] = nil
                    local safe = Vault.backup()
                    v.stack = {}
                    ctx:go("battleDetail", { battleId = record.id })
                    v.stack = {}
                    ctx:notify(safe and "Battle saved." or "Battle saved, but the notebook backup could not be written.", safe)
                    broadcastToAll(Battle.headline(record), { 0.88, 0.72, 0.35 })
                end
                local twin = Battle.duplicateOf(draft)
                if not twin then return save() end
                ctx:confirm("These players already have a battle this round: " .. Battle.headline(twin) .. ". Is this another game?", "Save another", save)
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
        local nodes = { Kit.row({ Kit.text(Kit.count(#list, "battle") .. " recorded", { color = C.muted }), ctx:button("Record battle", function() ctx:go("battle") end, { w = 150, style = "primary" }) }, { h = 36 }) }
        local items, pager = ctx:page(list, 9, "history")
        for _, b in ipairs(items) do
            local scores = {}
            for _, p in ipairs(b.participants) do scores[#scores + 1] = p.name .. " " .. p.victoryPoints end
            nodes[#nodes + 1] = Kit.row({
                Kit.column({ Kit.text(Kit.clip(Battle.headline(b), 70), { bold = true, h = 20 }),
                    Kit.text(Kit.clip(Utils.formatDate(b.date) .. " · Round " .. (b.phase or 1) .. " · " .. (b.size or "") .. ((b.mission or "") ~= "" and " · " .. b.mission or "") .. " · " .. table.concat(scores, ", "), 88), { size = 13, h = 18, color = C.muted }) }, { spacing = 2 }),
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
        local nodes = { Kit.row({ Kit.text(Kit.clip(Utils.formatDate(b.date) .. " · Round " .. (b.phase or 1) .. " · " .. (b.size or "") .. ((b.mission or "") ~= "" and " · " .. b.mission or "") .. place, 80), { color = C.muted }),
            ctx:button("Undo battle", function()
                ctx:confirm("Undo battle " .. (b.number or "") .. "? The XP, tallies, scars, RP and territory it gave are taken back. Purchases, honours and edits made since then stay.", "Undo battle", function() ctx:report(Battle.undoLast()) end)
            end, { w = 130, disabled = not last or not ctx:canOrganise() }) }, { h = 34 }) }
        local rows = {}
        for _, p in ipairs(b.participants) do
            nodes[#nodes + 1] = Kit.row({ Kit.seat({ color = p.color or "Grey", name = p.name }, { w = 220, text = Kit.clip(p.name, 20) }), Kit.text(RESULT_TEXT[p.result], { w = 60, bold = true, color = RESULT_COLOR[p.result] }),
                Kit.text(p.victoryPoints .. " VP", { w = 70 }), Kit.text((p.agendas or "") ~= "" and Kit.clip("Agendas: " .. p.agendas, 50) or "", { size = 13, color = C.muted }) }, { h = 34, pad = "12 8 2 2", color = C.card })
            for _, id in ipairs(p.units) do rows[#rows + 1] = { id = id, color = p.color or "Grey" } end
        end
        if b.captured and c.players[b.captured] then nodes[#nodes + 1] = Kit.text(c.players[b.captured].name .. " captured " .. Map.label(b.hex) .. ".", { color = C.gold }) end
        nodes[#nodes + 1] = Kit.header({ { "", 8 }, { "Unit" }, { "XP", 60, "Center" }, { "Kills", 60, "Center" }, { "Outcome", 330 } })
        local items, pager = ctx:page(rows, 11, "detail")
        for _, r in ipairs(items) do
            local u, id = c.units[r.id], r.id
            local out = b.outOfAction[id]
            local outcome = (b.marked[id] and "Marked for Greatness. " or "") .. (b.destroyed[id] and "Destroyed" .. (out and ": rolled " .. out.roll .. ", " .. out.outcome or "") or "Survived")
            nodes[#nodes + 1] = Kit.row({ Kit.swatch(Library.colorHex(r.color), { w = 8 }),
                ctx:button(Kit.clip(b.unitNames[id] or (u and u.name) or "Unknown unit", 34), function() ctx:go("unit", { unitId = id }) end, { style = "link", align = "Left", size = 14, disabled = u == nil }),
                Kit.text("+" .. (b.xp[id] or 0), { w = 60, align = "Center" }), Kit.text(b.kills[id] or 0, { w = 60, align = "Center" }),
                Kit.text(Kit.clip(outcome, 48), { w = 330, size = 13, color = b.destroyed[id] and C.bad or C.muted }) }, { h = 30 })
        end
        nodes[#nodes + 1] = pager
        if (b.notes or "") ~= "" then nodes[#nodes + 1] = Kit.card({ Kit.text(Kit.clip(b.notes, 330), { top = true, h = 58, size = 14 }) }) end
        return nodes
    end,
})
