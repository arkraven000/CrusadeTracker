--[[
CRUSADE CAMPAIGN TRACKER - Map, campaign and requisitions
]]

local Kit = require("src/ui/Kit")
local App = require("src/ui/App")
local Utils = require("src/core/Utils")
local Store = require("src/core/Store")
local Library = require("src/rules/Library")
local Ruleset = require("src/rules/Ruleset")
local Campaign = require("src/crusade/Campaign")
local Requisitions = require("src/crusade/Requisitions")
local Battle = require("src/crusade/Battle")
local Map = require("src/crusade/Map")
local Stats = require("src/crusade/Stats")
local Dominatus = require("src/crusade/Dominatus")
local Phases = require("src/crusade/Phases")

local C = Kit.COLOR

-- Map ------------------------------------------------------------------------------------

local MAP_W, MAP_H = 480, 500

local function grid(ctx, selected)
    local m, cells = Store.campaign.ruleset.map, {}
    local w = math.floor(MAP_W / (m.width + 0.5))
    local h = math.min(math.floor(MAP_H / m.height), w)
    for r = 1, m.height do
        for col = 1, m.width do
            local key = Map.key(col, r)
            local hex, playable = Map.peek(key), Map.playable(key)
            local owner = playable and Store.campaign.players[hex.controlledBy or ""]
            local fill = owner and Library.colorHex(owner.color) or playable and "#3A4352" or "#191D25"
            local node = ctx:button(playable and Kit.clip(hex.name ~= "" and hex.name or key, math.max(8, math.floor(w / 4.5))) or "", function() ctx.params.hex = key end,
                { size = w < 56 and 10 or 12, colors = fill .. "|" .. fill .. "|" .. fill .. "|" .. fill, textColor = Kit.onColor(fill), bold = owner ~= nil })
            local a = node.attributes
            for _, k in ipairs({ "minWidth", "preferredWidth", "flexibleWidth", "minHeight", "preferredHeight", "flexibleHeight" }) do a[k] = nil end
            a.width, a.height, a.rectAlignment = w - 4, h - 4, "UpperLeft"
            local x, y = (col - 1) * w + (r % 2 == 0 and math.floor(w / 2) or 0), (r - 1) * h
            a.offsetXY = x .. " " .. -y
            a.textAlignment = "UpperCenter"
            if key == selected then a.outline, a.outlineSize = "#FFFFFF", "3 -3" end
            cells[#cells + 1] = node
            local armies = playable and Map.armiesAt(key) or {}
            local across = math.max(4, math.ceil(#armies / 2)) -- one row of four, or two rows
            for i, p in ipairs(armies) do
                local size, line = math.min(18, math.floor((w - 8) / across) - 2), math.floor((i - 1) / across)
                cells[#cells + 1] = { tag = "Panel", attributes = { width = size, height = size, rectAlignment = "UpperLeft", raycastTarget = "false",
                    offsetXY = (x + 2 + (i - 1) % across * (size + 2)) .. " " .. -(y + h - (size + 2) * (line + 1) - 5), color = Library.colorHex(p.color), outline = "#000000", outlineSize = "2 -2" } }
            end
        end
    end
    return { tag = "Panel", children = cells, attributes = { minWidth = MAP_W, preferredWidth = MAP_W, flexibleWidth = 0, minHeight = MAP_H, preferredHeight = MAP_H, flexibleHeight = 0, raycastTarget = "false" } }
end

App.register("map", {
    title = "Campaign map",
    build = function(ctx)
        if not Map.enabled() then return { Kit.text("The map is switched off. Turn it on under Rules, Campaign.", { h = 30 }) } end
        local c, players = Store.campaign, Campaign.players()
        local key = ctx.params.hex
        if key and not Map.parse(key) then key = nil end
        local side, organise = {}, ctx:canOrganise()
        if not key then
            side[1] = Kit.heading("Pick a hex")
            side[2] = Kit.text("Then set who holds it, move an army there, or start a battle over it. Squares on a hex are armies.", { top = true, h = 76, size = 14, color = C.muted })
            local matchups = Map.matchups()
            side[3] = Kit.heading("Matchups")
            if #matchups == 0 then side[4] = Kit.text("None: no opposing armies are in the same or neighbouring hexes.", { top = true, h = 40, size = 14, color = C.muted }) end
            for i = 1, math.min(5, #matchups) do
                local match = matchups[i]
                side[#side + 1] = ctx:button(Kit.clip(match.a.name, 11) .. " vs " .. Kit.clip(match.b.name, 11) .. (match.played and " (played)" or ""), function()
                    ctx:startBattle({ match.a.id, match.b.id }, match.hex)
                end, { size = 14 })
            end
            side[#side + 1] = Kit.heading("Territory")
            if #players <= 6 then
                for _, p in ipairs(players) do side[#side + 1] = Kit.seat(p, { h = 20, size = 14, text = Kit.clip(p.name, 16) .. ": " .. Kit.count(Map.held(p.id), "hex", "hexes") .. (Map.hasMoved(p) and ", moved" or "") }) end
            else
                for i = 1, #players, 2 do
                    local pair = {}
                    for j = i, i + 1 do
                        local p = players[j]
                        pair[#pair + 1] = p and Kit.seat(p, { h = 20, size = 13, text = Kit.clip(p.name, 9) .. ": " .. Map.held(p.id) }) or Kit.space()
                    end
                    side[#side + 1] = Kit.row(pair, { h = 20 })
                end
            end
        else
            local hex = Map.peek(key)
            local owner = c.players[hex.controlledBy or ""]
            side[1] = Kit.row({ Kit.heading("Hex " .. key), ctx:button("Done", function() ctx.params.hex = nil end, { w = 64, h = 28, size = 13 }) }, { h = 28 })
            if hex.active then
                if ctx.form.hex ~= key then ctx.form.hex, ctx.form.name = key, hex.name end
                side[2] = Kit.row({ ctx:input("name", { id = "hexname", placeholder = "Name this place", limit = 24, h = 32 }), ctx:button("Save", function()
                    Map.rename(key, ctx.form.name)
                end, { w = 56, size = 13, disabled = not organise }) }, { h = 32 })
                side[3] = Kit.row({ Kit.text("Held by " .. (owner and Kit.clip(owner.name, 14) or "no one"), { bold = true, size = 14 }),
                    ctx:button("Release", function() Map.setController(key, nil) Campaign.log("campaign", "No one holds " .. Map.label(key) .. " any more.") end, { w = 70, h = 26, size = 13, disabled = not organise or owner == nil }) }, { h = 26 })
                local function pickers(label, pick, enabled)
                    side[#side + 1] = Kit.text(label, { size = 13, color = C.muted, h = 18 })
                    for i = 1, #players, 3 do
                        local row = {}
                        for j = i, i + 2 do
                            local p = players[j]
                            local fill = p and Library.colorHex(p.color)
                            row[#row + 1] = p and ctx:button(Kit.clip(p.name, 9), function() pick(p) end, { size = 12, h = 24, colors = fill .. "|" .. fill .. "|" .. fill .. "|#333944", textColor = Kit.onColor(fill), disabled = not enabled(p) }) or Kit.space()
                        end
                        side[#side + 1] = Kit.row(row, { h = 24, spacing = 3 })
                    end
                end
                pickers("Give it to", function(p)
                    Map.setController(key, p.id)
                    Campaign.log("campaign", p.name .. " takes " .. Map.label(key) .. ".")
                end, function() return organise end)
                pickers("Move an army here", function(p)
                    local ok, reason = Map.move(p.id, key)
                    if not ok and organise then
                        ctx:confirm(reason .. " Move it anyway?", "Move anyway", function() Map.move(p.id, key, true) end)
                    elseif not ok then
                        ctx:notify(reason)
                    end
                end, function(p) return ctx:canEdit(p.id) end)
                side[#side + 1] = ctx:button("Fight here", function()
                    local ids = {}
                    for _, p in ipairs(Map.armiesAt(key)) do ids[#ids + 1] = p.id end
                    local draft = ctx:draft()
                    if draft and draft.step == 1 and #ids < 2 then
                        draft.hex = key
                        return ctx:go("battle")
                    end
                    ctx:startBattle(ids, key)
                end, { style = "primary" })
            end
            side[#side + 1] = ctx:button(hex.active and "Take out of play" or "Put back in play", function()
                Map.setActive(key, not Map.peek(key).active)
            end, { h = 28, size = 13, disabled = not organise })
        end
        return { Kit.row({ grid(ctx, key), Kit.column(side, { spacing = 6 }) }, { h = MAP_H + 10, spacing = 14 }),
            Kit.row({ Kit.text(c.settings.tableMap and "The map is also drawn on the table." or "You can also draw the map on the table.", { color = C.muted }),
                ctx:button(c.settings.tableMap and "Remove from table" or "Draw on table", function() Campaign.setTableMap(not c.settings.tableMap) end, { w = 170, disabled = not organise }) }, { h = 36 }) }
    end,
})

-- Campaign -------------------------------------------------------------------------------

local tabs = {}

function tabs.players(ctx)
    local c, nodes = Store.campaign, {}
    local resources, organise = c.ruleset.resources, ctx:canOrganise()
    local shown, pager = ctx:page(resources, 3, "resources")
    local head = { { "Player" }, { "Campaign points", 130, "Center" } }
    for _, r in ipairs(shown) do head[#head + 1] = { Kit.clip(r.name, 16), 130, "Center" } end
    nodes[1] = Kit.header(head)
    nodes[1].attributes.padding = "12 8 0 0"
    for _, p in ipairs(Campaign.players()) do
        local cells = { Kit.seat(p, { text = Kit.clip(p.name, 18) }), ctx:stepper(p.campaignPoints, function(d) Campaign.correctCampaignPoints(p.id, d) end, { min = 0, w = 130, disabled = not organise }) }
        for _, r in ipairs(shown) do
            cells[#cells + 1] = ctx:stepper(p.resources[r.name] or 0, function(d) Campaign.correctResource(p.id, r.name, d) end, { min = 0, w = 130, disabled = not ctx:canEdit(p.id) })
        end
        nodes[#nodes + 1] = Kit.row(cells, { h = 38, pad = "12 8 2 2", color = C.card })
    end
    nodes[#nodes + 1] = pager
    if c.ruleset.pointsPerHex > 0 and Map.enabled() then
        nodes[#nodes + 1] = Kit.text("Territory adds " .. c.ruleset.pointsPerHex .. " per hex on top of these in the standings.", { size = 14, color = C.muted })
    end
    if #resources == 0 then nodes[#nodes + 1] = Kit.text("This campaign has no extra resources. Add some under Rules, Lists.", { size = 14, color = C.muted }) end
    return nodes
end

function tabs.teams(ctx)
    local nodes, organise, teams = {}, ctx:canOrganise(), Campaign.teams()
    local f = ctx.form
    local renaming = Store.campaign.alliances[f.renaming or ""]
    nodes[1] = Kit.row({ ctx:input("team", { placeholder = "New team name", limit = 30 }), ctx:button(renaming and "Rename " .. Kit.clip(renaming.name, 14) or "Add team", function()
        local ok, reason = nil
        if renaming then ok, reason = Campaign.renameTeam(renaming.id, f.team) else ok, reason = Campaign.addTeam(f.team) end
        if ok then ctx.view.form = {} else ctx:notify(reason) end
    end, { w = 200, style = renaming and "primary" or "normal", disabled = not organise or (not renaming and #teams >= 6) }) }, { h = 34 })
    local points = {}
    for _, row in ipairs(Stats.teamStandings()) do points[row.team.id] = row.points end
    local dominatus, scores = Dominatus.active(), Phases.scored() and Stats.scores()
    for _, t in ipairs(teams) do -- in a fixed order: by points, rows would change places under the mouse
        nodes[#nodes + 1] = Kit.row({ Kit.text(Kit.clip(t.name, 26) .. ": " .. (dominatus and Kit.count(scores[t.id], "Narrative Point") or Kit.count(points[t.id], "point") .. (scores and ", score " .. scores[t.id] or "")), { bold = true }),
            dominatus and Kit.space({ w = 1 }) or Kit.text("Team bonus", { w = 90, size = 14, color = C.muted, align = "Right" }),
            dominatus and Kit.space({ w = 1 }) or ctx:stepper(t.campaignPoints, function(d) Campaign.correctTeamPoints(t.id, d) end, { min = 0, w = 126, disabled = not organise }),
            ctx:button("Rename", function() ctx.view.form = { renaming = t.id, team = t.name } end, { w = 84, disabled = not organise }),
            ctx:button("Remove", function() ctx:confirm("Remove the team " .. t.name .. "? Its players stay in the campaign.", "Remove team", function() Campaign.removeTeam(t.id) end) end, { w = 84, disabled = not organise }) },
            { h = 38, pad = "12 8 2 2", color = C.card })
    end
    if #teams > 0 then
        nodes[#nodes + 1] = Kit.heading("Players")
        local players = Campaign.players()
        for i = 1, #players, 2 do
            local cells = {}
            for j = i, i + 1 do
                local p = players[j]
                cells[#cells + 1] = p and Kit.seat(p, { text = Kit.clip(p.name, 16) }) or Kit.space()
                cells[#cells + 1] = p and ctx:button(Store.campaign.alliances[p.allianceId or ""] and Kit.clip(Store.campaign.alliances[p.allianceId].name, 18) or "No team", function()
                    local at = 0
                    for n, t in ipairs(teams) do if t.id == p.allianceId then at = n end end
                    Campaign.setTeam(p.id, teams[at + 1] and teams[at + 1].id or nil)
                end, { w = 170, disabled = not organise }) or Kit.space({ w = 170 })
            end
            nodes[#nodes + 1] = Kit.row(cells, { h = 34, spacing = 10 })
        end
    end
    return nodes
end

--- Dominatus: the location of this phase and what it does
function tabs.location(ctx)
    local organise, now, nodes = ctx:canOrganise(), Dominatus.location(), {}
    nodes[1] = Kit.row({ Kit.heading(now and now.name or "No location yet"), ctx:button(now and "Draw another" or "Draw a location", function()
        if not now then return ctx:report(Dominatus.setLocation(nil)) end
        ctx:confirm("Replace " .. now.name .. " by a random location?", "Draw another", function() ctx:report(Dominatus.setLocation(nil)) end)
    end, { w = 160, style = now and "normal" or "primary", disabled = not organise }) }, { h = 34 })
    if now then
        nodes[2] = Kit.card({ Kit.text("Location bonus", { bold = true, h = 20 }), Kit.text(now.bonus or "", { top = true, h = 40, size = 14 }),
            Kit.text("War zone rules in every battle this phase (in short; the card has the exact wording)", { bold = true, h = 20 }), Kit.text(now.description or "", { top = true, h = 60, size = 14 }) }, { spacing = 4 })
    end
    nodes[#nodes + 1] = Kit.text("Or choose the card you drew:", { color = C.muted })
    local items, pager = ctx:page(Dominatus.locations(), 5, "locations")
    for _, l in ipairs(items) do
        nodes[#nodes + 1] = Kit.row({ Kit.column({ Kit.text(l.name, { bold = true, h = 20 }), Kit.text(Kit.clip(l.bonus or "", 100), { size = 13, h = 18, color = C.muted }) }, { spacing = 2 }),
            ctx:button(l == now and "Chosen" or "Choose", function() ctx:report(Dominatus.setLocation(l.name)) end, { w = 90, style = l == now and "active" or "normal", disabled = not organise }) }, { h = 50, pad = "12 8 5 5", color = C.card })
    end
    nodes[#nodes + 1] = pager
    return nodes
end

--- Dominatus: what each alliance can attempt, and the locations taken
function tabs.agendas(ctx)
    local c, nodes = Store.campaign, { Kit.text("The two Force Dispositions decide which of these a player attempts: see the Briefing card.", { color = C.muted }) }
    for i, t in ipairs(Campaign.teams()) do
        local names, held = {}, {}
        for _, a in ipairs(c.ruleset.agendas) do
            if ((a.team or 0) == 0 or a.team == i) and ((a.phase or 0) == 0 or a.phase == c.currentPhase) then names[#names + 1] = a.name end
        end
        for _, l in ipairs(Dominatus.held(t.id)) do held[#held + 1] = l.name end
        nodes[#nodes + 1] = Kit.card({ Kit.text(t.name, { bold = true, size = 17, h = 24 }),
            Kit.text("Agendas: " .. (#names > 0 and Kit.clip(table.concat(names, ", "), 110) or "none in this phase"), { size = 14, h = 20 }),
            Kit.text("Locations held: " .. (#held > 0 and Kit.clip(table.concat(held, ", "), 90) or "none"), { size = 14, h = 20, color = C.muted }) }, { spacing = 3 })
    end
    return nodes
end

function tabs.stances(ctx)
    local list, nodes = Store.campaign.ruleset.stances, {}
    if #list == 0 then return { Kit.text("This campaign has no stances. Add some under Rules, Lists.", { color = C.muted }) } end
    nodes[1] = Kit.text("Each player's stance. It stays until it is changed.", { color = C.muted })
    for _, p in ipairs(Campaign.players()) do
        local at, stance = 0, nil
        for i, s in ipairs(list) do if s.name == p.stance then at, stance = i, s end end
        nodes[#nodes + 1] = Kit.row({ Kit.seat(p, { w = 170, text = Kit.clip(p.name, 14) }),
            ctx:button(stance and stance.name or "Choose", function() Campaign.setStance(p.id, (list[at + 1] or {}).name) end, { w = 160, style = stance and "active" or "normal", disabled = not ctx:canEdit(p.id) }),
            Kit.text(stance and Kit.clip(stance.description, 48) or "", { size = 14, color = C.muted }) }, { h = 38, pad = "12 8 2 2", color = C.card })
    end
    return nodes
end

function tabs.sites(ctx)
    local c, nodes, organise, f = Store.campaign, {}, ctx:canOrganise(), ctx.form
    nodes[1] = Kit.row({ ctx:input("site", { placeholder = "New site name", limit = 30 }), ctx:button("Add site", function()
        if ctx:report(Campaign.addSite(f.site)) then f.site = "" end
    end, { w = 120, disabled = not organise }) }, { h = 34 })
    local teams = Campaign.teams()
    local items, pager = ctx:page(c.sites, 10, "sites")
    for _, s in ipairs(items) do
        local at = 0
        for i, t in ipairs(teams) do if t.id == s.controlledBy then at = i end end
        nodes[#nodes + 1] = Kit.row({ Kit.text(Kit.clip(s.name, 34), { bold = true }), Kit.text("Level", { w = 44, size = 14, color = C.muted }),
            ctx:stepper(s.level, function(d) Campaign.updateSite(s, Utils.clamp(s.level + d, 0, 10), s.controlledBy) end, { min = 0, max = 10, w = 116, disabled = not organise }),
            ctx:button(at > 0 and Kit.clip(teams[at].name, 18) or "Unclaimed", function() Campaign.updateSite(s, s.level, teams[at + 1] and teams[at + 1].id or nil) end, { w = 160, disabled = not organise or #teams == 0 }),
            ctx:button("Remove", function() ctx:confirm("Remove the site " .. s.name .. "?", "Remove", function() Campaign.removeSite(s) end) end, { w = 84, disabled = not organise }) }, { h = 38, pad = "12 8 2 2", color = C.card })
    end
    if #c.sites == 0 then nodes[#nodes + 1] = Kit.text("No sites yet.", { color = C.muted }) end
    nodes[#nodes + 1] = pager
    return nodes
end

App.register("campaign", {
    title = "Campaign",
    build = function(ctx)
        local c, v = Store.campaign, ctx.view
        local r = c.ruleset
        local scored, dominatus = Phases.scored(), Dominatus.active()
        local options = dominatus and { { "location", "Location" }, { "agendas", "Agendas" }, { "teams", "Alliances" } } or { { "players", "Points and resources" }, { "teams", "Teams" } }
        if #r.stances > 0 and not dominatus then options[#options + 1] = { "stances", "Stances" } end
        if (r.useSites == 1 or #c.sites > 0) and not dominatus then options[#options + 1] = { "sites", "Sites" } end
        local tab = options[1][1]
        for _, o in ipairs(options) do if o[1] == v.campaignTab then tab = o[1] end end
        local nodes = {
            Kit.row({ Kit.heading(Ruleset.phaseWord(r) .. " " .. c.currentPhase .. (r.phases > 0 and " of " .. r.phases or "")),
                scored and ctx:button("Close phase " .. c.currentPhase, function() ctx:go("phase") end, { w = 150, disabled = not ctx:canOrganise() or c.finished ~= nil }) or ctx:stepper(c.currentPhase, function(d) Campaign.setPhase(c.currentPhase + d) end, { min = 1, max = r.phases > 0 and r.phases or nil, w = 140, disabled = not ctx:canOrganise() }),
                r.phases == 0 and not c.finished and not scored and ctx:button("Finish campaign", function()
                    ctx:confirm("Finish the campaign? " .. Stats.leader() .. ".", "Finish", function() Campaign.finish(Stats.leader()) end)
                end, { w = 150, disabled = not ctx:canOrganise() or #c.battles == 0 }) or Kit.space({ w = 1 }) }, { h = 36 }),
            c.description ~= "" and Kit.text(Kit.clip(c.description, 140), { color = C.muted, size = 14, h = 36 }) or nil,
        }
        nodes[#nodes + 1] = ctx:choice(options, tab, function(t) v.campaignTab = t end)
        for _, n in ipairs(tabs[tab](ctx)) do nodes[#nodes + 1] = n end
        return nodes
    end,
})

-- Requisitions ----------------------------------------------------------------------------

local function purchaseView(ctx, player, req)
    local f, rules = ctx.form, Store.campaign.ruleset
    local unit = req.needsUnit and Store.campaign.units[ctx.params.unitId or ""] or nil
    if unit and (unit.ownerId ~= player.id or unit.isFallen) then unit = nil end
    local nodes = {
        Kit.row({ Kit.heading(req.name), ctx:button("All requisitions", function() ctx.params.id, ctx.params.unitId, ctx.view.form = nil, nil, {} end, { w = 150 }) }, { h = 34 }),
        Kit.text(req.describe(rules), { h = 38, color = C.muted }),
    }
    if req.needsUnit and not unit then
        nodes[#nodes + 1] = Kit.text("Choose a unit", { bold = true })
        local items, pager = ctx:page(Campaign.roster(player.id), 10, "reqUnits")
        for _, u in ipairs(items) do
            local ok, reason = true, nil
            if req.eligible then ok, reason = req.eligible(u, rules) end
            nodes[#nodes + 1] = Kit.row({ Kit.text(Kit.clip(u.name, 34), { bold = true, w = 270, color = ok and C.text or C.muted }), Kit.text(ok and "" or Kit.clip(reason, 46), { size = 13, color = C.muted }),
                Kit.text(req.cost(player, u, rules) .. " RP", { w = 50 }), ctx:button("Choose", function() ctx.params.unitId, ctx.view.form = u.id, {} end, { w = 84, disabled = not ok }) }, { h = 36, pad = "12 8 2 2", color = C.card })
        end
        if #items == 0 then nodes[#nodes + 1] = Kit.text("This force has no units.", { color = C.muted }) end
        nodes[#nodes + 1] = pager
        return nodes
    end
    local rows, cost = {}, req.cost(player, unit, rules)
    if unit then
        rows[1] = Kit.row({ Kit.text(Kit.clip(unit.name, 40), { bold = true, size = 17 }), ctx:button("Another unit", function() ctx.params.unitId, ctx.view.form = nil, {} end, { w = 130 }) }, { h = 34 })
        rows[2] = Kit.text(unit.pointsCost .. " pts, " .. Kit.count(unit.modelCount, "model") .. ". Supply " .. Campaign.supplyUsed(player.id) .. " of " .. player.supplyLimit .. ".", { size = 14, color = C.muted })
    end
    for _, field in ipairs(req.form or {}) do
        if f[field.key] == nil and field.from then f[field.key] = unit[field.from] end
        rows[#rows + 1] = Kit.row({ Kit.text(field.label, { w = 180 }), ctx:input(field.key, { number = field.number, limit = field.number and 5 or 300 }) }, { h = 36 })
    end
    if req.picksScar and unit then
        for _, s in ipairs(unit.battleScars) do
            rows[#rows + 1] = Kit.row({ ctx:check(s.name, f.scarId == s.id, function() f.scarId = s.id end, { w = 200 }), Kit.text(Kit.clip(s.description, 66), { size = 13, color = C.muted }) }, { h = 36 })
        end
    end
    rows[#rows + 1] = Kit.row({ Kit.text("Costs " .. cost .. " RP. " .. player.name .. " has " .. player.requisitionPoints .. ".", { color = cost > player.requisitionPoints and C.bad or C.text }),
        ctx:button("Buy for " .. cost .. " RP", function()
            local function buy()
                local ok, message = Requisitions.purchase(player.id, req.id, unit and unit.id or nil, f)
                if ok then ctx.params.id, ctx.params.unitId, ctx.view.form = nil, nil, {} end
                ctx:notify(message, ok)
            end
            local early = req.early and req.early(player, unit)
            if not early or Utils.trim(f.name) == "" then return buy() end
            ctx:confirm(early, "Take it anyway", function() f.anyway = true buy() end)
        end, { w = 160, style = "primary", bold = true, disabled = cost > player.requisitionPoints or not ctx:canEdit(player.id) }) }, { h = 38 })
    nodes[#nodes + 1] = Kit.card(rows)
    return nodes
end

App.register("requisitions", {
    title = "Requisitions",
    build = function(ctx)
        local p, c = ctx:selectedPlayer(), Store.campaign
        if not p then return { Kit.text("Add players first.", { h = 30 }) } end
        local edit = ctx:canEdit(p.id)
        local nodes = { ctx:playerTabs(p.id, function(id) ctx.view.playerId, ctx.params.unitId, ctx.view.form, ctx.view.pages = id, nil, {}, {} end) }
        local purse = { p.requisitionPoints .. " RP" }
        for _, r in ipairs(c.ruleset.resources) do purse[#purse + 1] = (p.resources[r.name] or 0) .. " " .. r.name end
        nodes[2] = Kit.text(Kit.clip(p.name .. " has " .. table.concat(purse, ", "), 90), { bold = true, color = C.gold })
        local req = ctx.params.id and Requisitions.get(ctx.params.id)
        if req then
            for _, n in ipairs(purchaseView(ctx, p, req)) do nodes[#nodes + 1] = n end
            return nodes
        end
        local upgrades = { unpack(c.ruleset.upgrades) }
        -- Still theirs, though no longer for sale: it can be given back.
        for _, have in ipairs(p.upgrades) do
            local listed = false
            for _, u in ipairs(upgrades) do listed = listed or u.name == have.name end
            if not listed then upgrades[#upgrades + 1] = { name = have.name, description = "No longer in the campaign's rules.", gone = true } end
        end
        if #upgrades > 0 then
            nodes[#nodes + 1] = ctx:choice({ { false, "Requisitions" }, { true, "Campaign upgrades" } }, ctx.view.upgrades or false, function(u) ctx.view.upgrades = u end)
        end
        if #upgrades > 0 and ctx.view.upgrades then
            local items, pager = ctx:page(upgrades, 6, "upgrades")
            for _, u in ipairs(items) do
                local owned = 0
                for _, have in ipairs(p.upgrades) do if have.name == u.name then owned = owned + 1 end end
                local currency = not u.gone and Ruleset.currency(c.ruleset, u.currency) or nil
                nodes[#nodes + 1] = Kit.row({ Kit.column({ Kit.text(u.name .. (owned > 0 and "  (owned" .. (owned > 1 and " x" .. owned or "") .. ")" or ""), { bold = true, h = 20 }), Kit.text(Kit.clip(u.description, 130), { size = 13, h = 34, top = true, color = C.muted }) }, { spacing = 2 }),
                    owned > 0 and ctx:button("Give back", function() ctx:confirm("Give back " .. u.name .. "? You get back what you paid, up to the RP limit.", "Give back", function() ctx:report(Requisitions.returnUpgrade(p.id, u.name)) end) end, { w = 84, size = 13, disabled = not edit }) or Kit.space({ w = 1 }),
                    u.gone and Kit.space({ w = 184 }) or ctx:button((u.cost or 0) .. " " .. Kit.clip(currency or u.currency, 22), function() ctx:report(Requisitions.purchaseUpgrade(p.id, u)) end,
                        { w = 184, size = 13, disabled = not edit or (currency ~= nil and Campaign.balance(p.id, currency) < (u.cost or 0)) }) }, { h = 64, pad = "12 8 4 4", color = C.card })
            end
            nodes[#nodes + 1] = pager
            return nodes
        end
        for _, r in ipairs(Requisitions.LIST) do
            local range = Requisitions.priceRange(r, c.ruleset)
            nodes[#nodes + 1] = Kit.row({ Kit.column({ Kit.text(r.name, { bold = true, h = 20 }), Kit.text(Kit.clip(r.describe(c.ruleset), 130), { size = 13, h = 34, top = true, color = C.muted }), Kit.text(r.timing, { size = 12, h = 16, color = C.info }) }, { spacing = 1 }),
                Kit.text(range, { w = 64, align = "Center", bold = true }),
                ctx:button("Use", function() ctx.params.id, ctx.view.form = r.id, {} end, { w = 80, disabled = not edit }) }, { h = 84, pad = "12 10 6 6", color = C.card })
        end
        return nodes
    end,
})
