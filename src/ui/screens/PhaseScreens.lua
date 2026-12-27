--[[
CRUSADE CAMPAIGN TRACKER - Closing a phase, and the Dominatus cards
]]

local Kit = require("src/ui/Kit")
local App = require("src/ui/App")
local Store = require("src/core/Store")
local Deck = require("src/rules/DominatusDeck")
local Library = require("src/rules/Library")
local Dominatus = require("src/crusade/Dominatus")
local Phases = require("src/crusade/Phases")
local Vault = require("src/persistence/Vault")

local C = Kit.COLOR
local KIND_COLOR = { [Deck.HONOUR] = C.gold, [Deck.SKILL] = C.info, [Deck.RELIC] = C.good }

App.register("phase", {
    section = "dashboard",
    title = function() return "Close phase " .. Store.campaign.currentPhase end,
    build = function(ctx)
        local c, f, organise = Store.campaign, ctx.form, ctx:canOrganise()
        if not Phases.scored() then return { Kit.text("This campaign does not score its phases one by one. Switch it on under Rules, Scoring.", { h = 30 }) } end
        local dominatus, phase, last = Dominatus.active(), c.currentPhase, Phases.isLast()
        -- Corrections belong to the phase they were made for.
        if f.phase ~= phase then f.phase, f.awards, f.controller = phase, {}, nil end
        if c.finished then return { Kit.text("This campaign is finished: " .. c.finished .. ".", { h = 30, bold = true }), Kit.text("Reopen it on the dashboard to change the last phase.", { color = C.muted }) } end

        local result, nodes = Phases.preview(f.controller), {}
        local location = Dominatus.location()
        if dominatus then
            nodes[1] = Kit.card({
                Kit.text(location and "Fought over " .. location.name or "No location was drawn for this phase.", { bold = true, h = 22 }),
                Kit.text(location and "Bonus: " .. location.bonus or "Draw one on the Campaign screen.", { size = 14, color = C.muted, h = 38, top = true }),
            }, { spacing = 2 })
            if last and location then nodes[2] = Kit.text("If its bonus gives Agenda Achieved cards, add them on the Cards screen before you close.", { size = 14, color = C.info }) end
        else
            nodes[1] = Kit.text("Points start again at 0. Each side keeps the score it is awarded here.", { color = C.muted })
        end
        local head = dominatus and { { "Alliance" }, { "Honours", 66, "Center" }, { "in all", 50, "Center" }, { "Agendas", 66, "Center" }, { "Location", 110, "Center" }, { "Ascendant", 76, "Center" }, { "Narrative Points", 126, "Center" } }
            or { { "Side" }, { "Points", 80, "Center" }, { "Battles won", 90, "Center" }, { "Score awarded", 130, "Center" } }
        nodes[#nodes + 1] = Kit.header(head)
        nodes[#nodes].attributes.padding = "12 8 0 0"
        local items, pager = ctx:page(result.rows, 7, "phaseRows")
        for _, r in ipairs(items) do
            local id, awarded = r.id, f.awards[r.id] or r.award
            local cells = { Kit.text(Kit.clip(r.name, 26), { bold = true }) }
            local function cell(value, w, color) cells[#cells + 1] = Kit.text(value, { w = w, align = "Center", color = color }) end
            if dominatus then
                cell(r.honours, 66) cell(r.allHonours, 50, C.muted) cell(r.agendas, 66)
                cells[#cells + 1] = ctx:check(r.control and "Takes it" or "Give", r.control, function() f.controller, f.awards = id, {} end, { w = 110, size = 14, disabled = not organise })
                cell(r.ascendant and "Yes" or "-", 76, r.ascendant and C.good or C.muted)
            else
                cell(r.points, 80) cell(r.wins, 90)
            end
            cells[#cells + 1] = ctx:stepper(awarded, function(d) f.awards[id] = math.max(0, (f.awards[id] or r.award) + d) end, { min = 0, w = 126, disabled = not organise })
            nodes[#nodes + 1] = Kit.row(cells, { h = 40, pad = "12 8 3 3", color = C.card })
        end
        nodes[#nodes + 1] = pager
        if result.tied and dominatus and not result.controller then
            nodes[#nodes + 1] = Kit.text("Level on Battle Honours, in this phase and in all. Decide together who takes the location, or leave it open.", { color = C.gold, h = 24 })
        elseif result.tied then
            nodes[#nodes + 1] = Kit.text("The lead is shared, so nobody is awarded it. Use + and - if your rules break the tie.", { color = C.gold, h = 24 })
        end
        if dominatus and not last then
            nodes[#nodes + 1] = Kit.text("Then each player draws one Relic for every Agenda Achieved card they hold, keeps one, and discards the agendas.", { size = 14, color = C.muted, h = 24 })
        end

        local function close(finish)
            local text = last and "Close the last phase and finish the campaign?" or finish and "Close this phase and finish the campaign?" or "Close phase " .. phase .. " and start phase " .. (phase + 1) .. "?"
            if dominatus and not result.controller then text = text .. " Nobody takes the location." end
            local todo = Phases.unfinished()
            if #todo > 0 then text = text .. " Still open: " .. Kit.clip(table.concat(todo, ", "), 150) .. "." end
            ctx:confirm(text, "Close phase", function()
                local ok, message = Phases.close(phase, { controller = f.controller, awards = f.awards, finish = finish })
                if ok then Vault.backup() ctx.view.stack = {} ctx:go(#Dominatus.waiting() > 0 and "cards" or "dashboard") ctx.view.stack = {} end
                ctx:notify(message, ok)
            end)
        end
        local open = c.ruleset.phases == 0
        local before = Phases.reopenable()
        nodes[#nodes + 1] = Kit.row({
            before and ctx:button("Reopen phase " .. before.phase, function()
                ctx:confirm("Open phase " .. before.phase .. " again? Its points and cards come back, and Relics taken for it go back to the deck.", "Reopen", function()
                    local ok, message = Phases.reopen(before.phase)
                    ctx:notify(message, ok)
                end)
            end, { w = 170, disabled = not organise }) or Kit.space({ w = 1 }),
            Kit.space(),
            open and ctx:button("Close and finish", function() close(true) end, { w = 160, disabled = not organise or #c.battles == 0 }) or Kit.space({ w = 1 }),
            ctx:button(last and "Close and finish" or "Close phase " .. phase, function() close(false) end, { w = 180, style = "primary", bold = true, disabled = not organise or #result.rows == 0 }),
        }, { h = 40 })
        return nodes
    end,
})

-- Dominatus cards -----------------------------------------------------------------------

local function cardRow(card, extra, tall)
    return Kit.row({ Kit.column({
        Kit.text(card.name, { bold = true, h = 20 }), Kit.text(Kit.clip(card.description or "", tall and 125 or 105), { size = 13, h = tall and 34 or 18, top = tall, color = C.muted }) }, { spacing = 2 }),
        extra }, { h = tall and 66 or 50, pad = "12 8 5 5", color = C.card })
end

App.register("cards", {
    title = "Cards",
    build = function(ctx)
        if not Dominatus.active() then return { Kit.text("Only Dominatus campaigns have cards.", { h = 30 }) } end
        local p, rules = ctx:selectedPlayer(), Store.campaign.ruleset
        if not p then return { Kit.text("Add players first.", { h = 30 }), Kit.row({ ctx:button("Add players", function() ctx:go("settings") end, { w = 160, style = "primary" }), Kit.space() }) } end
        local edit, team = ctx:canEdit(p.id), Store.campaign.alliances[p.allianceId or ""]
        local nodes = { ctx:playerTabs(p.id, function(id) ctx.view.playerId, ctx.view.pages = id, {} end),
            Kit.row({ Kit.seat(p, { text = Kit.clip(p.name .. (team and " · " .. team.name or " · no alliance"), 44) }), Kit.text("Agenda Achieved", { w = 130, align = "Right", color = C.muted }),
                ctx:stepper(p.agendaCards, function(d) Dominatus.correctAgendas(p.id, d) end, { min = 0, max = rules.agendaMax, w = 130, disabled = not edit }) }, { h = 42, pad = "12 8 4 4", color = C.card }) }
        if p.relicDraw then
            nodes[#nodes + 1] = Kit.row({ Kit.heading("Keep one of these Relics"), ctx:button("Keep none", function()
                ctx:confirm("Put all the drawn Relics back?", "Keep none", function() ctx:report(Dominatus.takeRelic(p.id, nil)) end) end, { w = 120, disabled = not edit }) }, { h = 34 })
            local items, pager = ctx:page(p.relicDraw.options, 5, "relics")
            for _, name in ipairs(items) do
                nodes[#nodes + 1] = cardRow(Library.find(rules.cards, name) or { name = name }, ctx:button("Keep", function() ctx:report(Dominatus.takeRelic(p.id, name)) end, { w = 90, style = "primary", disabled = not edit }))
            end
            nodes[#nodes + 1] = pager
        end
        local held = Dominatus.held(p.allianceId)
        if #held > 0 then
            local names = {}
            for _, l in ipairs(held) do names[#names + 1] = l.name end
            nodes[#nodes + 1] = Kit.text(Kit.clip("Locations held: " .. table.concat(names, ", "), 100), { size = 14, color = C.info })
        end
        nodes[#nodes + 1] = Kit.row({ Kit.heading("Upgrade cards (" .. #p.cards .. ")"), ctx:button("Add a card", function() ctx:go("addCard", { playerId = p.id }) end, { w = 130, disabled = not edit }) }, { h = 34 })
        if #p.cards == 0 then nodes[#nodes + 1] = Kit.text("None yet. They are drawn after battles and at the end of a phase.", { color = C.muted }) end
        local items, pager = ctx:page(p.cards, p.relicDraw and 3 or 6, "cards")
        for _, card in ipairs(items) do
            nodes[#nodes + 1] = cardRow(card, Kit.row({ Kit.text(card.kind, { w = 100, size = 14, color = KIND_COLOR[card.kind] or C.muted }), Kit.text("Phase " .. card.gained, { w = 64, size = 14, color = C.muted }),
                ctx:button("Discard", function() ctx:confirm("Take " .. card.name .. " away from " .. p.name .. "?", "Discard", function() Dominatus.discard(p.id, card.id) end) end, { w = 84, size = 14, disabled = not edit }) }, { h = 54, w = 260 }), true)
        end
        nodes[#nodes + 1] = pager
        return nodes
    end,
})

App.register("addCard", {
    section = "cards", title = "Add a card", edits = true,
    build = function(ctx)
        local p, v = Store.campaign.players[ctx.params.playerId or ""], ctx.view
        if not p then return { Kit.text("This player has left the campaign.", { h = 30 }) } end
        v.cardKind = v.cardKind or Deck.HONOUR
        local options = {}
        for _, k in ipairs(Deck.KINDS) do options[#options + 1] = { k, k } end
        local list = Dominatus.available(p.id, v.cardKind)
        local function give(name)
            local card, reason = Dominatus.grant(p.id, name)
            if not card then return ctx:notify(reason) end
            ctx:back()
            ctx:notify(p.name .. " gains " .. name .. ".", true)
        end
        local nodes = {
            Kit.text("For bonuses and corrections. Battles and closed phases give their cards themselves.", { size = 14, color = C.muted }),
            Kit.row({ ctx:choice(options, v.cardKind, function(k) v.cardKind, v.pages.addCard = k, 1 end),
                ctx:button("Draw one", function() give(Dominatus.draw(list, 1)[1]) end, { w = 120, style = "primary", disabled = #list == 0 }) }, { h = 34 }),
        }
        local items, pager = ctx:page(list, 9, "addCard")
        for _, card in ipairs(items) do nodes[#nodes + 1] = cardRow(card, ctx:button("Add", function() give(card.name) end, { w = 80 })) end
        if #list == 0 then nodes[#nodes + 1] = Kit.text(p.name .. " already has every card of this kind.", { color = C.muted }) end
        nodes[#nodes + 1] = pager
        return nodes
    end,
})
