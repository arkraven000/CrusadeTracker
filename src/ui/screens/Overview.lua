--[[
CRUSADE CAMPAIGN TRACKER - Dashboard, statistics and log
]]

local Kit = require("src/ui/Kit")
local App = require("src/ui/App")
local Utils = require("src/core/Utils")
local Store = require("src/core/Store")
local Library = require("src/rules/Library")
local Progression = require("src/crusade/Progression")
local Campaign = require("src/crusade/Campaign")
local Battle = require("src/crusade/Battle")
local Stats = require("src/crusade/Stats")
local Ruleset = require("src/rules/Ruleset")
local Dominatus = require("src/crusade/Dominatus")
local Phases = require("src/crusade/Phases")

local C = Kit.COLOR
local RESULT = {
    win = { "W", "#2F6B3B" }, loss = { "L", "#7A2E2A" }, draw = { "D", "#465166" },
}

local function roundText(c)
    -- Points can still be corrected after the end, so say who leads now.
    if c.finished then return "Finished: " .. Kit.clip(Stats.leader(), 30) end
    return Ruleset.phaseWord(c.ruleset) .. " " .. c.currentPhase .. (c.ruleset.phases > 0 and " of " .. c.ruleset.phases or "")
end

local function unfinished()
    local open = Phases.unfinished()
    return #open > 0 and " Still open: " .. table.concat(open, ", ") .. "." or ""
end

App.register("dashboard", {
    title = function() return Kit.clip(Store.campaign.name, 40) end,
    build = function(ctx)
        local c = Store.campaign
        local last = c.ruleset.phases > 0 and c.currentPhase >= c.ruleset.phases
        local scored, dominatus = Phases.scored(), Dominatus.active()
        local nodes = {
            Kit.row({
                Kit.text(roundText(c) .. "  ·  " .. Kit.count(#c.battles, "battle") .. "  ·  " .. c.ruleset.name, { color = Kit.COLOR.muted }),
                ctx:button(c.finished and "Reopen" or scored and "Close phase " .. c.currentPhase or last and "Finish campaign" or "Next round", function()
                    if scored then
                        local closed = c.finished and Phases.reopenable()
                        if not c.finished then ctx:go("phase")
                        elseif closed then ctx:confirm("Open phase " .. closed.phase .. " again and go on with the campaign?", "Reopen", function() ctx:notify(select(2, Phases.reopen(closed.phase)), true) end)
                        else Campaign.finish(nil) end
                    elseif c.finished then
                        Campaign.finish(nil)
                    elseif last then
                        ctx:confirm("Finish the campaign? " .. Stats.leader() .. "." .. unfinished(), "Finish", function() Campaign.finish(Stats.leader()) end)
                    else
                        local from = c.currentPhase
                        ctx:confirm("Start round " .. (from + 1) .. "?" .. unfinished(), "Start round", function()
                            if c.currentPhase ~= from then return ctx:notify("Someone has already changed the round.") end
                            Campaign.setPhase(from + 1)
                        end)
                    end
                end, { w = 140, disabled = not ctx:canOrganise() or not scored and #c.battles == 0 and last }),
                ctx:button("Record battle", function() ctx:go("battle") end, { w = 140, style = "primary", bold = true, disabled = c.finished ~= nil }),
            }, { h = 36 }),
        }

        if dominatus then
            local l = Dominatus.location()
            nodes[#nodes + 1] = Kit.row({ Kit.text(l and Kit.clip("Fought over " .. l.name .. ". " .. l.bonus, 84) or "No location drawn for this phase yet.", { size = 14, color = l and C.text or C.gold }),
                ctx:button(l and "Location" or "Draw it", function() ctx.view.campaignTab = "location" ctx:go("campaign") end, { w = 100, size = 14 }) }, { h = 34, pad = "12 8 2 2", color = C.card })
        end

        local teams, scores, tally = Stats.teamStandings(), scored and Stats.scores() or {}, {}
        if dominatus then
            for _, r in ipairs(Dominatus.tally().rows) do tally[r.id] = r end
            table.sort(teams, function(a, b) return (a.team.order or 0) < (b.team.order or 0) end)
        end
        if #teams > 0 then
            local cells, across = {}, #teams > 4 and 3 or #teams
            for _, t in ipairs(teams) do
                local members = {}
                for _, p in ipairs(t.members) do members[#members + 1] = Kit.clip(p.name, math.max(6, math.floor(84 / across / #t.members) - 2)) end
                local lines = { Kit.text(Kit.clip(t.team.name, 20), { bold = true, h = 20 }),
                    Kit.text(dominatus and Kit.count(scores[t.team.id], "Narrative Point") or Kit.count(t.points, "point") .. (scored and " · score " .. scores[t.team.id] or ""),
                        { size = scored and across > 3 and 15 or 20, bold = true, color = Kit.COLOR.gold, h = 26 }) }
                if dominatus then lines[3] = Kit.text(Kit.count(tally[t.team.id].honours, "honour") .. ", " .. Kit.count(tally[t.team.id].agendas, "agenda") .. " this phase", { size = 13, h = 18 }) end
                lines[#lines + 1] = Kit.text(#members > 0 and Kit.clip(table.concat(members, ", "), math.floor(90 / across)) or "No players", { size = 13, color = Kit.COLOR.muted, h = 18 })
                cells[#cells + 1] = Kit.card(lines, { spacing = 2 })
            end
            for i = 1, #cells, across do
                local row = {}
                for j = i, i + across - 1 do row[#row + 1] = cells[j] or Kit.space() end
                nodes[#nodes + 1] = Kit.row(row, { h = dominatus and 106 or 86, spacing = 8 })
            end
        end

        local rows = Stats.standings()
        nodes[#nodes + 1] = Kit.heading("Standings")
        if #rows == 0 then
            nodes[#nodes + 1] = Kit.row({ Kit.text("No players yet."), ctx:button("Add players", function() ctx:go("settings") end, { w = 140 }) }, { h = 44, pad = "12 8 5 5", color = Kit.COLOR.card })
        else
            local map = c.ruleset.map.enabled
            local columns = { { "Player" }, { "Points", 60, "Center" }, { "W-D-L", 74, "Center" }, { "Units", 50, "Center" }, { "XP", 50, "Center" }, { "Crusade", 56, "Center" }, { "Kills", 50, "Center" }, { "RP", 40, "Center" } }
            local fought, planned = nil, nil
            if dominatus then
                fought, planned = Dominatus.schedule()
                columns = { { "Player" }, { "This phase", 80, "Center" }, { "W-D-L", 74, "Center" }, { "Average VP", 80, "Center" }, { "Cards", 56, "Center" }, { "Agendas", 64, "Center" }, { "Kills", 50, "Center" } }
            end
            if map then table.insert(columns, 3, { "Hexes", 54, "Center" }) end
            local head = Kit.header(columns)
            head.attributes.padding = "10 10 0 0"
            nodes[#nodes + 1] = head
            local items, pager = ctx:page(rows, #teams > 4 and 4 or 6, "standings")
            for _, r in ipairs(items) do
                local p, muted = r.player, Kit.COLOR.muted
                local cells = {
                    Kit.column({ Kit.space(), Kit.swatch(Library.colorHex(p.color), { h = 14 }), Kit.space() }, { w = 14, spacing = 0 }),
                    ctx:button(Kit.clip(p.name .. (p.faction ~= "" and " · " .. p.faction or ""), 24), function() ctx.view.playerId = p.id ctx:go("forces") end, { style = "link", align = "Left", bold = true }),
                    Kit.text(r.points, { w = 60, align = "Center", bold = true, color = Kit.COLOR.gold }),
                    Kit.text(r.wins .. "-" .. r.draws .. "-" .. r.losses, { w = 74, align = "Center" }),
                    Kit.text(r.units, { w = 50, align = "Center" }),
                    Kit.text(r.xp, { w = 50, align = "Center" }),
                    Kit.text(r.crusadePoints, { w = 56, align = "Center" }),
                    Kit.text(r.kills, { w = 50, align = "Center" }),
                    Kit.text(p.requisitionPoints, { w = 40, align = "Center", color = muted }),
                }
                if dominatus then
                    cells = { cells[1], cells[2],
                        Kit.text(fought[p.id] .. " of " .. planned, { w = 80, align = "Center", color = fought[p.id] >= planned and C.good or C.text }), cells[4],
                        Kit.text(r.averageVP, { w = 80, align = "Center" }), Kit.text(r.cards, { w = 56, align = "Center" }), Kit.text(p.agendaCards, { w = 64, align = "Center" }), cells[8] }
                end
                if map then table.insert(cells, 4, Kit.text(r.hexes, { w = 54, align = "Center" })) end
                nodes[#nodes + 1] = Kit.row(cells, { h = 34, pad = "10 10 2 2", color = Kit.COLOR.card })
            end
            nodes[#nodes + 1] = pager
        end

        local drawing = Dominatus.waiting()
        if #drawing > 0 then
            local cells = {}
            for i = 1, math.min(5, #drawing) do
                local p = drawing[i]
                cells[i] = ctx:button(Kit.clip(p.name, 14), function() ctx.view.playerId = p.id ctx:go("cards") end, { style = "active", size = 14 })
            end
            nodes[#nodes + 1] = Kit.row({ Kit.text(Kit.count(#drawing, "Relic") .. " to pick", { w = 150, bold = true, color = Kit.COLOR.gold }), unpack(cells) }, { h = 34 })
        end
        local waiting = ctx:waiting()
        if #waiting > 0 then
            local cells = {}
            for i = 1, math.min(3, #waiting) do
                local u = waiting[i]
                cells[i] = ctx:button(Kit.clip(c.players[u.ownerId].name, 9) .. ": " .. Kit.clip(u.name, 15), function() ctx:go("unit", { unitId = u.id }) end, { style = "active", size = 14 })
            end
            cells[#cells + 1] = ctx:button("All", function() ctx:go("honours") end, { w = 60 })
            nodes[#nodes + 1] = Kit.row({ Kit.text(Kit.count(#waiting, "honour") .. " to pick", { w = 150, bold = true, color = Kit.COLOR.gold }), unpack(cells) }, { h = 34 })
        end

        nodes[#nodes + 1] = Kit.heading("Latest battles")
        if #c.battles == 0 then nodes[#nodes + 1] = Kit.text("None recorded yet.", { color = Kit.COLOR.muted }) end
        for i = #c.battles, math.max(1, #c.battles - (#teams > 4 and 1 or dominatus and 1 or #teams > 0 and 2 or 4)), -1 do
            local b = c.battles[i]
            nodes[#nodes + 1] = ctx:button(Battle.headline(b, 84), function() ctx:go("battleDetail", { battleId = b.id }) end, { style = "link", align = "Left", h = 30 })
        end
        return nodes
    end,
})

-- Statistics ------------------------------------------------------------------------

local function tile(label, value)
    return Kit.card({ Kit.text(value, { size = 24, bold = true, align = "Center", h = 32, color = Kit.COLOR.gold }), Kit.text(label, { size = 13, align = "Center", h = 18, color = Kit.COLOR.muted }) },
        { spacing = 0, pad = "4 4 8 6" })
end

local tabs = {}

function tabs.players()
    local o, nodes = Stats.overview(), {}
    if Dominatus.active() then
        local cards, agendas, rows = 0, 0, Stats.standings()
        for _, r in ipairs(rows) do cards, agendas = cards + r.cards, agendas + r.agendas end
        nodes[1] = Kit.row({ tile("Battles", o.battles), tile("Average VP", o.averageVP), tile("Kills", o.kills), tile("Agendas achieved", agendas), tile("Upgrade cards", cards) }, { h = 66 })
        nodes[2] = Kit.header({ { "Player" }, { "Battles", 66, "Center" }, { "Win rate", 72, "Center" }, { "Average VP", 80, "Center" }, { "Kills", 56, "Center" }, { "Agendas", 70, "Center" }, { "Cards", 56, "Center" } })
        nodes[2].attributes.padding = "10 10 0 0"
        for _, r in ipairs(rows) do
            local function cell(v, w) return Kit.text(v, { w = w, align = "Center" }) end
            nodes[#nodes + 1] = Kit.row({ Kit.seat(r.player, { text = Kit.clip(r.player.name, 24) }), cell(r.battles, 66), cell(r.battles > 0 and math.floor(100 * r.wins / r.battles + 0.5) .. "%" or "-", 72),
                cell(r.averageVP, 80), cell(r.kills, 56), cell(r.agendas, 70), cell(r.cards, 56) }, { h = 34, pad = "10 10 2 2", color = Kit.COLOR.card })
        end
        return nodes
    end
    nodes[1] = Kit.row({ tile("Battles", o.battles), tile("Units", o.units), tile("Lost units", o.fallen), tile("Total XP", o.xp), tile("Kills", o.kills), tile("Honours", o.honours), tile("Average VP", o.averageVP) }, { h = 66 })
    nodes[2] = Kit.header({ { "Player" }, { "Battles", 66, "Center" }, { "Win rate", 72, "Center" }, { "XP", 56, "Center" }, { "Kills", 56, "Center" }, { "Crusade", 60, "Center" }, { "Honours", 70, "Center" }, { "Scars", 56, "Center" } })
    nodes[2].attributes.padding = "10 10 0 0"
    for _, r in ipairs(Stats.standings()) do
        local function cell(v, w) return Kit.text(v, { w = w, align = "Center" }) end
        nodes[#nodes + 1] = Kit.row({ Kit.seat(r.player, { text = Kit.clip(r.player.name, 24) }), cell(r.battles, 66), cell(r.battles > 0 and math.floor(100 * r.wins / r.battles + 0.5) .. "%" or "-", 72),
            cell(r.xp, 56), cell(r.kills, 56), cell(r.crusadePoints, 60), cell(r.honours, 70), cell(r.scars, 56) }, { h = 34, pad = "10 10 2 2", color = Kit.COLOR.card })
    end
    return nodes
end

--- How each closed phase ended
function tabs.phases(ctx)
    local c, nodes = Store.campaign, {}
    local dominatus = Dominatus.active()
    if #c.phaseResults == 0 then return { Kit.text("No phase has been closed yet.", { color = Kit.COLOR.muted }) } end
    local scores, total = Stats.scores(), {}
    for _, s in ipairs(Stats.sides()) do total[#total + 1] = Kit.clip(s.name, 18) .. " " .. scores[s.id] end
    nodes[1] = Kit.text((dominatus and "Narrative Points in all: " or "Score in all: ") .. Kit.clip(table.concat(total, ", "), 84), { bold = true, color = Kit.COLOR.gold })
    local items, pager = ctx:page(c.phaseResults, 3, "phaseResults")
    for _, e in ipairs(items) do
        local rows = { Kit.row({ Kit.text("Phase " .. e.phase .. (e.location and ": " .. e.location or ""), { bold = true, size = 17 }), Kit.text(Utils.formatDate(e.date), { w = 150, size = 13, align = "Right", color = Kit.COLOR.muted }) }, { h = 24 }) }
        for i = 1, math.min(5, #e.rows) do
            local r, said = e.rows[i], {}
            if dominatus then
                said = { Kit.count(r.honours or 0, "Battle Honour"), Kit.count(r.agendas or 0, "agenda") }
                if e.controller == r.id then said[#said + 1] = "took the location" end
                if r.ascendant then said[#said + 1] = "in ascendancy" end
            else
                said = { Kit.count(r.points or 0, "point"), Kit.count(r.wins or 0, "battle") .. " won" }
            end
            rows[#rows + 1] = Kit.row({ Kit.text(Kit.clip(r.name, 24), { w = 220 }), Kit.text(table.concat(said, ", "), { size = 14, color = Kit.COLOR.muted }), Kit.text("+" .. r.award, { w = 50, align = "Right", bold = true, color = r.award > 0 and Kit.COLOR.gold or Kit.COLOR.muted }) }, { h = 24 })
        end
        nodes[#nodes + 1] = Kit.card(rows, { spacing = 3 })
    end
    nodes[#nodes + 1] = pager
    return nodes
end

function tabs.time(ctx)
    local dominatus = Dominatus.active()
    local nodes = { Kit.text(dominatus and "Result and victory points of each battle; the bars add the points up (latest 12)." or "Result, victory points and force XP earned after each battle (latest 12).", { color = Kit.COLOR.muted }) }
    local measure = dominatus and "totalVP" or "totalXP"
    local players, highest = Campaign.players(), 1
    for _, p in ipairs(players) do
        local t = Stats.timeline(p.id)
        if #t > 0 then highest = math.max(highest, t[#t][measure]) end
    end
    local items, pager = ctx:page(players, 4, "time")
    for _, p in ipairs(items) do
        local rows, cells = Stats.timeline(p.id), {}
        for i = math.max(1, #rows - 11), #rows do
            local r = rows[i]
            local height = math.max(2, math.floor(44 * r[measure] / highest + 0.5))
            cells[#cells + 1] = Kit.column({
                Kit.space(),
                Kit.text(r[measure], { size = 12, h = 16, align = "Center" }),
                Kit.swatch(Library.colorHex(p.color), { h = height }),
                Kit.row({ Kit.text(RESULT[r.result][1] .. " " .. r.victoryPoints, { size = 12, align = "Center", bold = true, color = "#FFFFFF" }) }, { h = 20, color = RESULT[r.result][2] }),
            }, { w = 44, spacing = 2 })
        end
        if #cells == 0 then cells[1] = Kit.text("No battles yet.", { color = Kit.COLOR.muted }) else cells[#cells + 1] = Kit.space() end
        nodes[#nodes + 1] = Kit.row({
            Kit.column({ Kit.seat(p, { text = Kit.clip(p.name, 12) }), Kit.text(p.victories .. "W " .. p.draws .. "D " .. p.losses .. "L", { size = 13, color = Kit.COLOR.muted, h = 18 }), Kit.space() }, { w = 150, spacing = 2 }),
            Kit.row(cells, { h = 98, spacing = 4 }),
        }, { h = 114, pad = "12 8 8 8", color = Kit.COLOR.card })
    end
    nodes[#nodes + 1] = pager
    return nodes
end

function tabs.units(ctx)
    local v = ctx.view
    local options = Dominatus.active() and { { "kills", "Kills" }, { "battles", "Battles" }, { "destroyed", "Times destroyed" } }
        or { { "xp", "Experience" }, { "kills", "Kills" }, { "crusadePoints", "Crusade Points" }, { "battles", "Battles" } }
    local known = false
    for _, o in ipairs(options) do known = known or o[1] == v.metric end
    if not known then v.metric = options[1][1] end
    local nodes = { ctx:choice(options, v.metric, function(m) v.metric = m end) }
    local rows = Stats.topUnits(v.metric)
    local best = rows[1] and math.max(1, rows[1].value) or 1
    local items, pager = ctx:page(rows, 11, "units")
    for i, r in ipairs(items) do
        local u, owner = r.unit, Store.campaign.players[r.unit.ownerId]
        nodes[#nodes + 1] = Kit.row({
            Kit.text((ctx.view.pages.units - 1) * 11 + i, { w = 26, align = "Center", color = Kit.COLOR.muted }),
            ctx:button(Kit.clip(u.name, 30) .. (u.isFallen and " (lost)" or ""), function() ctx:go("unit", { unitId = u.id }) end, { style = "link", align = "Left", w = 270 }),
            Kit.seat(owner, { w = 150, text = Kit.clip(owner.name, 14), size = 14 }),
            Kit.column({ Kit.space(), Kit.bar(math.max(0, r.value), best, { color = Library.colorHex(owner.color), h = 12 }), Kit.space() }, { spacing = 0 }),
            Kit.text(r.value, { w = 44, align = "Right", bold = true }),
        }, { h = 38, pad = "4 12 2 2", color = Kit.COLOR.card })
    end
    if #rows == 0 then nodes[#nodes + 1] = Kit.text("No units yet.", { color = Kit.COLOR.muted }) end
    nodes[#nodes + 1] = pager
    return nodes
end

function tabs.versus()
    local players = Campaign.players()
    local w = math.floor(560 / math.max(1, #players))
    local nodes = { Kit.text("Each row's record against each column: wins - draws - losses.", { color = Kit.COLOR.muted }) }
    local head = { Kit.space({}) }
    for _, p in ipairs(players) do head[#head + 1] = Kit.text(Kit.clip(p.name, math.max(5, math.floor(w / 9))), { w = w, align = "Center", size = 13, bold = true }) end
    nodes[2] = Kit.row(head, { h = 28, spacing = 0, pad = "10 0 0 0" })
    for _, a in ipairs(players) do
        local cells = { Kit.seat(a, { text = Kit.clip(a.name, 16), size = 14 }) }
        for _, b in ipairs(players) do
            local text = "·"
            if a ~= b then
                local win, loss, draw = Stats.headToHead(a.id, b.id)
                if win + loss + draw > 0 then text = win .. "-" .. draw .. "-" .. loss end
            end
            cells[#cells + 1] = Kit.text(text, { w = w, align = "Center", color = text == "·" and Kit.COLOR.muted or nil })
        end
        nodes[#nodes + 1] = Kit.row(cells, { h = 36, spacing = 0, pad = "10 0 2 2", color = Kit.COLOR.card })
    end
    return nodes
end

App.register("stats", {
    title = "Statistics",
    build = function(ctx)
        local v = ctx.view
        v.statTab = v.statTab or "players"
        local options = { { "players", "Players" }, { "time", "Over time" }, { "units", "Top units" }, { "versus", "Head to head" } }
        if Phases.scored() then options[#options + 1] = { "phases", "Phases" } elseif v.statTab == "phases" then v.statTab = "players" end
        local nodes = { ctx:choice(options, v.statTab, function(t) v.statTab = t end) }
        for _, n in ipairs(tabs[v.statTab](ctx)) do nodes[#nodes + 1] = n end
        return nodes
    end,
})

App.register("log", {
    title = "Campaign log",
    build = function(ctx)
        local v, list = ctx.view, {}
        v.logKind = v.logKind or "all"
        for i = #Store.campaign.log, 1, -1 do
            local e = Store.campaign.log[i]
            if v.logKind == "all" or e.kind == v.logKind then list[#list + 1] = e end
        end
        local nodes = { ctx:choice({ { "all", "Everything" }, { "battle", "Battles" }, { "unit", "Units" }, { "force", "Forces" }, { "campaign", "Campaign" } }, v.logKind,
            function(k) v.logKind, v.pages.log = k, 1 end) }
        local items, pager = ctx:page(list, 16, "log")
        for i, e in ipairs(items) do
            nodes[#nodes + 1] = Kit.row({ Kit.text(Utils.formatDate(e.date), { w = 150, size = 13, color = Kit.COLOR.muted }), Kit.text(Kit.clip(e.text, 78), { size = 14 }) },
                { h = 28, pad = "10 8 2 2", color = i % 2 == 0 and Kit.COLOR.card or Kit.COLOR.cardAlt })
        end
        if #list == 0 then nodes[#nodes + 1] = Kit.text("Nothing recorded yet.", { color = Kit.COLOR.muted }) end
        nodes[#nodes + 1] = pager
        return nodes
    end,
})

