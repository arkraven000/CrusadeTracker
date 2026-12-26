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
local Map = require("src/crusade/Map")
local Stats = require("src/crusade/Stats")

local RESULT = {
    win = { "W", "#2F6B3B" }, loss = { "L", "#7A2E2A" }, draw = { "D", "#465166" },
}

local function roundText(c)
    -- Points can still be corrected after the end, so say who leads now.
    if c.finished then return "Finished: " .. Kit.clip(Stats.leader(), 30) end
    return "Round " .. c.currentPhase .. (c.ruleset.phases > 0 and " of " .. c.ruleset.phases or "")
end

-- What players usually still have to do before the round closes.
local function unfinished(c)
    local open = {}
    if Map.enabled() then
        local games, still, absent = 0, 0, 0
        for _, m in ipairs(Map.matchups()) do if not m.played then games = games + 1 end end
        for _, p in pairs(c.players) do
            if not p.mapHex or not Map.playable(p.mapHex) then absent = absent + 1 elseif not Map.hasMoved(p) then still = still + 1 end
        end
        if absent > 0 then open[#open + 1] = Kit.count(absent, "army", "armies") .. " not on the map" end
        if games > 0 then open[#open + 1] = Kit.count(games, "matchup") .. " not played" end
        if still > 0 then open[#open + 1] = Kit.count(still, "army", "armies") .. " not moved" end
    end
    local waiting = #Campaign.unitsAwaitingHonours()
    if waiting > 0 then open[#open + 1] = Kit.count(waiting, "honour") .. " to pick" end
    return #open > 0 and " Still open: " .. table.concat(open, ", ") .. "." or ""
end

App.register("dashboard", {
    title = function() return Kit.clip(Store.campaign.name, 40) end,
    build = function(ctx)
        local c = Store.campaign
        local last = c.ruleset.phases > 0 and c.currentPhase >= c.ruleset.phases
        local nodes = {
            Kit.row({
                Kit.text(roundText(c) .. "  ·  " .. Kit.count(#c.battles, "battle") .. "  ·  " .. c.ruleset.name, { color = Kit.COLOR.muted }),
                ctx:button(c.finished and "Reopen" or last and "Finish campaign" or "Next round", function()
                    if c.finished then
                        Campaign.finish(nil)
                    elseif last then
                        ctx:confirm("Finish the campaign? " .. Stats.leader() .. "." .. unfinished(c), "Finish", function() Campaign.finish(Stats.leader()) end)
                    else
                        local from = c.currentPhase
                        ctx:confirm("Start round " .. (from + 1) .. "?" .. unfinished(c), "Start round", function()
                            if c.currentPhase ~= from then return ctx:notify("Someone has already changed the round.") end
                            Campaign.setPhase(from + 1)
                        end)
                    end
                end, { w = 140, disabled = not ctx:canOrganise() or #c.battles == 0 and last }),
                ctx:button("Record battle", function() ctx:go("battle") end, { w = 140, style = "primary", bold = true, disabled = c.finished ~= nil }),
            }, { h = 36 }),
        }

        local teams = Stats.teamStandings()
        if #teams > 0 then
            local cells, across = {}, #teams > 4 and 3 or #teams
            for _, t in ipairs(teams) do
                local members = {}
                for _, p in ipairs(t.members) do members[#members + 1] = Kit.clip(p.name, math.max(6, math.floor(84 / across / #t.members) - 2)) end
                cells[#cells + 1] = Kit.card({
                    Kit.text(Kit.clip(t.team.name, 20), { bold = true, h = 20 }),
                    Kit.text(Kit.count(t.points, "point"), { size = 20, bold = true, color = Kit.COLOR.gold, h = 26 }),
                    Kit.text(#members > 0 and Kit.clip(table.concat(members, ", "), math.floor(90 / across)) or "No players", { size = 13, color = Kit.COLOR.muted, h = 18 }),
                }, { spacing = 2 })
            end
            for i = 1, #cells, across do
                local row = {}
                for j = i, i + across - 1 do row[#row + 1] = cells[j] or Kit.space() end
                nodes[#nodes + 1] = Kit.row(row, { h = 86, spacing = 8 })
            end
        end

        local rows = Stats.standings()
        nodes[#nodes + 1] = Kit.heading("Standings")
        if #rows == 0 then
            nodes[#nodes + 1] = Kit.row({ Kit.text("No players yet."), ctx:button("Add players", function() ctx:go("settings") end, { w = 140 }) }, { h = 44, pad = "12 8 5 5", color = Kit.COLOR.card })
        else
            local map = c.ruleset.map.enabled
            local columns = { { "Player" }, { "Points", 60, "Center" }, { "W-D-L", 74, "Center" }, { "Units", 50, "Center" }, { "XP", 50, "Center" }, { "Crusade", 56, "Center" }, { "Kills", 50, "Center" }, { "RP", 40, "Center" } }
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
                if map then table.insert(cells, 4, Kit.text(r.hexes, { w = 54, align = "Center" })) end
                nodes[#nodes + 1] = Kit.row(cells, { h = 34, pad = "10 10 2 2", color = Kit.COLOR.card })
            end
            nodes[#nodes + 1] = pager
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
        for i = #c.battles, math.max(1, #c.battles - (#teams > 4 and 1 or #teams > 0 and 2 or 4)), -1 do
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

function tabs.time(ctx)
    local nodes = { Kit.text("Result, victory points and force XP earned after each battle (latest 12).", { color = Kit.COLOR.muted }) }
    local players, highest = Campaign.players(), 1
    for _, p in ipairs(players) do
        local t = Stats.timeline(p.id)
        if #t > 0 then highest = math.max(highest, t[#t].totalXP) end
    end
    local items, pager = ctx:page(players, 4, "time")
    for _, p in ipairs(items) do
        local rows, cells = Stats.timeline(p.id), {}
        for i = math.max(1, #rows - 11), #rows do
            local r = rows[i]
            local height = math.max(2, math.floor(44 * r.totalXP / highest + 0.5))
            cells[#cells + 1] = Kit.column({
                Kit.space(),
                Kit.text(r.totalXP, { size = 12, h = 16, align = "Center" }),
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
    v.metric = v.metric or "xp"
    local nodes = { ctx:choice({ { "xp", "Experience" }, { "kills", "Kills" }, { "crusadePoints", "Crusade Points" }, { "battles", "Battles" } }, v.metric, function(m) v.metric = m end) }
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
        local nodes = { ctx:choice({ { "players", "Players" }, { "time", "Over time" }, { "units", "Top units" }, { "versus", "Head to head" } }, v.statTab, function(t) v.statTab = t end) }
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

