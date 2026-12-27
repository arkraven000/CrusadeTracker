--[[
CRUSADE CAMPAIGN TRACKER - Forces, unit cards, honours and list import
]]

local Kit = require("src/ui/Kit")
local App = require("src/ui/App")
local Utils = require("src/core/Utils")
local Store = require("src/core/Store")
local Library = require("src/rules/Library")
local Ruleset = require("src/rules/Ruleset")
local Progression = require("src/crusade/Progression")
local Campaign = require("src/crusade/Campaign")
local Stats = require("src/crusade/Stats")
local RosterImport = require("src/import/RosterImport")
local Vault = require("src/persistence/Vault")
local Dominatus = require("src/crusade/Dominatus")

local C = Kit.COLOR
local RESULT_COLOR = { win = C.good, loss = C.bad, draw = C.muted }

local function noPlayers(ctx)
    return { Kit.card({ Kit.text("Add players before building forces.", { h = 30 }),
        Kit.row({ ctx:button("Add players", function() ctx:go("settings") end, { w = 160, style = "primary" }), Kit.space() }, { h = 34 }) }) }
end

local function tags(u)
    local t = {}
    if u.isEpicHero then t[#t + 1] = "EPIC HERO" elseif u.isCharacter then t[#t + 1] = "CHARACTER" end
    if u.isBattleline then t[#t + 1] = "BATTLELINE" end
    if u.isTitanic then t[#t + 1] = "TITANIC" end
    if u.hasLegendaryVeterans then t[#t + 1] = "LEGENDARY VETERANS" end
    if not u.canGainXP and not Dominatus.active() then t[#t + 1] = "NO XP" end
    return table.concat(t, " · ")
end

App.register("forces", {
    title = "Forces",
    build = function(ctx)
        local p = ctx:selectedPlayer()
        if not p then return noPlayers(ctx) end
        local rules, edit, dominatus = Store.campaign.ruleset, ctx:canEdit(p.id), Dominatus.active()
        local used, roster = Campaign.supplyUsed(p.id), Campaign.roster(p.id)
        local fallen = Campaign.fallen(p.id)
        local subtitle = {}
        for _, s in ipairs({ p.forceName, p.faction, p.detachment }) do if s ~= "" then subtitle[#subtitle + 1] = s end end
        local team = Store.campaign.alliances[p.allianceId or ""]
        if team then subtitle[#subtitle + 1] = team.name end
        local nodes = {
            ctx:playerTabs(p.id, function(id) ctx.view.playerId, ctx.view.pages = id, {} end),
            dominatus and Kit.card({
                Kit.row({ Kit.seat(p, { size = 19, flex = 2, text = Kit.clip(p.name, 24) }), Kit.text(Kit.count(#roster, "unit") .. ", " .. used .. " pts", { w = 170, align = "Right" }),
                    Kit.text(p.victories .. "W " .. p.draws .. "D " .. p.losses .. "L", { w = 110, align = "Right" }) }, { h = 34 }),
                Kit.text(#subtitle > 0 and Kit.clip(table.concat(subtitle, " · "), 90) or "No faction set", { color = C.muted, size = 14, h = 20 }),
            }, { spacing = 4 }) or Kit.card({
                Kit.row({ Kit.seat(p, { size = 19, flex = 2, text = Kit.clip(p.name, 24) }),
                    Kit.text("Requisition", { w = 86, color = C.muted, align = "Right" }),
                    ctx:stepper(p.requisitionPoints, function(d) Campaign.correctRP(p.id, d) end, { min = 0, max = rules.maxRP > 0 and rules.maxRP or nil, w = 130, disabled = not edit }),
                    Kit.text(p.victories .. "W " .. p.draws .. "D " .. p.losses .. "L", { w = 110, align = "Right" }) }, { h = 34 }),
                Kit.text(#subtitle > 0 and Kit.clip(table.concat(subtitle, " · "), 90) or "No faction set", { color = C.muted, size = 14, h = 20 }),
                Kit.row({ Kit.text("Supply " .. used .. " / " .. p.supplyLimit, { w = 170, bold = true, color = used > p.supplyLimit and C.bad or C.text }),
                    Kit.column({ Kit.space(), Kit.bar(used, p.supplyLimit, { h = 10, color = used > p.supplyLimit and C.bad or C.gold }), Kit.space() }, { spacing = 0 }) }, { h = 24 }),
            }, { spacing = 4 }),
            Kit.row({
                ctx:button("Add unit", function() ctx:go("unitForm", { playerId = p.id }) end, { style = "primary", disabled = not edit }),
                ctx:button("Import list", function() Vault.prepareImportTab() ctx:go("import", { playerId = p.id }) end, { disabled = not edit }),
                dominatus and ctx:button("Cards (" .. #p.cards .. ")", function() ctx:go("cards") end) or ctx:button("Requisitions", function() ctx:go("requisitions") end),
                ctx:button("Edit force", function() ctx:go("playerForm", { playerId = p.id }) end, { disabled = not edit }),
                ctx:button(ctx.view.showFallen and "Show active" or "Left the force (" .. #fallen .. ")", function() ctx.view.showFallen = not ctx.view.showFallen ctx.view.pages = {} end,
                    { disabled = #fallen == 0 and not ctx.view.showFallen }),
            }, { h = 36 }),
        }
        local list = ctx.view.showFallen and fallen or roster
        if #list == 0 then
            nodes[#nodes + 1] = Kit.card({ Kit.text(ctx.view.showFallen and "No units have been lost or retired." or "No units yet. Add them one at a time, or import a list from New Recruit or the app.", { h = 30, color = C.muted }) })
            return nodes
        end
        local head = Kit.header({ { "Unit" }, { "Pts", 50, "Center" }, { "Rank", 116, "Center" }, { "XP", 40, "Center" }, { "Crusade", 54, "Center" }, { "Kills", 44, "Center" }, { "Honours", 62, "Center" }, { "Scars", 46, "Center" } })
        if dominatus then head = Kit.header({ { "Unit" }, { "Pts", 60, "Center" }, { "Battles", 70, "Center" }, { "Kills", 60, "Center" }, { "Destroyed", 80, "Center" } }) end
        head.attributes.padding = "10 10 0 0"
        nodes[#nodes + 1] = head
        local items, pager = ctx:page(list, 10, "roster")
        for _, u in ipairs(dominatus and items or {}) do
            local t = u.combatTallies
            nodes[#nodes + 1] = Kit.row({
                ctx:button((u.isCharacter and "♦ " or "") .. Kit.clip(u.name, 44), function() ctx:go("unit", { unitId = u.id }) end, { style = "link", align = "Left", bold = true }),
                Kit.text(u.pointsCost, { w = 60, align = "Center" }), Kit.text(t.battlesParticipated, { w = 70, align = "Center" }),
                Kit.text(t.unitsDestroyed, { w = 60, align = "Center" }), Kit.text(t.timesDestroyed, { w = 80, align = "Center" }),
            }, { h = 34, pad = "10 10 2 2", color = C.card })
        end
        for _, u in ipairs(dominatus and {} or items) do
            local honours = #u.battleHonours
            nodes[#nodes + 1] = Kit.row({
                ctx:button((u.isCharacter and "♦ " or "") .. Kit.clip(u.name, 34), function() ctx:go("unit", { unitId = u.id }) end, { style = "link", align = "Left", bold = true }),
                Kit.text(u.pointsCost, { w = 50, align = "Center" }),
                Kit.text(u.pendingHonours > 0 and "Pick honour" or Progression.rankName(u), { w = 116, align = "Center", size = 14, bold = u.pendingHonours > 0, color = u.pendingHonours > 0 and C.gold or C.text }),
                Kit.text(u.canGainXP and u.experiencePoints or "-", { w = 40, align = "Center" }),
                Kit.text(Progression.crusadePoints(u), { w = 54, align = "Center" }),
                Kit.text(u.combatTallies.unitsDestroyed, { w = 44, align = "Center" }),
                Kit.text(honours, { w = 62, align = "Center", color = honours > 0 and C.good or C.muted }),
                Kit.text(#u.battleScars, { w = 46, align = "Center", color = #u.battleScars > 0 and C.bad or C.muted }),
            }, { h = 34, pad = "10 10 2 2", color = C.card })
        end
        nodes[#nodes + 1] = pager
        return nodes
    end,
})

-- Unit card ----------------------------------------------------------------------------

local function unitOf(ctx)
    local u = Store.campaign.units[ctx.params.unitId or ""]
    return u, u and Store.campaign.players[u.ownerId]
end

local function gone(ctx)
    return { Kit.text("This unit is no longer in the campaign.", { h = 30 }), Kit.row({ ctx:button("Back to forces", function() ctx.view.stack = {} ctx:go("forces") ctx.view.stack = {} end, { w = 160 }), Kit.space() }) }
end

-- Everything written about the unit in full, and its battles, latest first.
local function historyTab(ctx, u)
    local rows = Stats.unitHistory(u.id)
    local nodes = { Kit.card({ Kit.text("Wargear: " .. (u.equipment ~= "" and u.equipment or "not recorded"), { size = 13, h = 66, top = true }),
        Kit.text("Notes: " .. (u.notes ~= "" and u.notes or "none"), { size = 13, h = 50, top = true, color = C.muted }) }, { spacing = 4 }) }
    if #rows == 0 then nodes[2] = Kit.text("No battles recorded for this unit.", { color = C.muted }) return nodes end
    local items, pager = ctx:page(rows, 10, "unitHistory")
    for _, r in ipairs(items) do
        local foes = {}
        for _, p in ipairs(r.battle.participants) do
            if p.playerId ~= u.ownerId and not (p.team and p.team == r.team) then foes[#foes + 1] = Kit.clip(p.name, 14) end
        end
        nodes[#nodes + 1] = Kit.row({
            ctx:button("Battle " .. (r.battle.number or "?"), function() ctx:go("battleDetail", { battleId = r.battle.id }) end, { w = 86, h = 26, size = 13 }),
            Kit.text(r.result:sub(1, 1):upper() .. r.result:sub(2), { w = 44, color = RESULT_COLOR[r.result], bold = true, size = 14 }),
            Kit.text("vs " .. Kit.clip(table.concat(foes, ", "), 26), { size = 14 }),
            Dominatus.active() and Kit.text(r.upgrade or "", { w = 170, size = 13, color = C.gold }) or Kit.text("+" .. r.xp .. " XP", { w = 56, size = 14 }),
            Kit.text(Kit.count(r.kills, "kill"), { w = 56, size = 14 }),
            Kit.text(r.destroyed and Kit.clip(r.outcome and r.outcome ~= "Passed" and r.outcome or "Destroyed", 32) or "Survived", { w = Dominatus.active() and 90 or 220, size = 14, color = r.destroyed and C.bad or C.muted }),
        }, { h = 32, pad = "8 8 3 3", color = C.card })
    end
    nodes[#nodes + 1] = pager
    return nodes
end

-- Units with a rank-up honour to pick; the viewer's own first
App.register("honours", {
    section = "forces", title = "Honours to pick",
    build = function(ctx)
        local nodes = {}
        local items, pager = ctx:page(ctx:waiting(), 12, "waiting")
        for _, u in ipairs(items) do
            nodes[#nodes + 1] = Kit.row({ Kit.seat(Store.campaign.players[u.ownerId], { w = 200, text = Kit.clip(Store.campaign.players[u.ownerId].name, 18) }),
                Kit.text(Kit.clip(u.name, 34), { bold = true }), Kit.text(Progression.rankName(u), { w = 120, color = C.gold }),
                ctx:button("Choose", function() ctx:go("honour", { unitId = u.id, bonus = false }) end, { w = 90, disabled = not ctx:canEdit(u.ownerId) }) }, { h = 38, pad = "12 8 2 2", color = C.card })
        end
        if #items == 0 then nodes[1] = Kit.text("Every honour has been picked.", { h = 30 }) end
        nodes[#nodes + 1] = pager
        return nodes
    end,
})

App.register("unit", {
    section = "forces",
    title = function(ctx) local u = unitOf(ctx) return u and Kit.clip(u.name, 36) or "Unit" end,
    build = function(ctx)
        local u, owner = unitOf(ctx)
        if not u then return gone(ctx) end
        local rules, t = Store.campaign.ruleset, u.combatTallies
        local edit = ctx:canEdit(u.ownerId) and not u.isFallen
        local nextAt, kind = Progression.nextRankAt(u, rules), tags(u)
        local nodes = { Kit.row({
            Kit.seat(owner, { w = 170, text = Kit.clip(owner.name, 14) }),
            Kit.text(Kit.clip((u.unitType ~= "" and u.unitType ~= u.name and u.unitType .. " · " or "") .. u.pointsCost .. " pts · " .. Kit.count(u.modelCount, "model") .. (kind ~= "" and " · " .. kind or ""), 72), { size = 14, color = C.muted }),
        }, { h = 26 }) }
        if u.isFallen then nodes[#nodes + 1] = Kit.text((u.isRetired and "Retired." or "Permanently destroyed.") .. " The card is kept for the record.", { color = C.bad, bold = true }) end
        nodes[#nodes + 1] = Kit.row({
            ctx:button("Edit card", function() ctx:go("unitForm", { unitId = u.id, playerId = u.ownerId }) end, { disabled = not edit }),
            not Dominatus.active() and ctx:button(ctx.params.history and "Show card" or "History and notes", function() ctx.params.history = not ctx.params.history end) or Kit.space({ w = 1 }),
            not Dominatus.active() and ctx:button("Requisition", function() ctx.view.playerId = u.ownerId ctx:go("requisitions", { unitId = u.id }) end, { disabled = not edit }) or Kit.space({ w = 1 }),
            u.isFallen and ctx:button("Return to roster", function() Campaign.returnUnit(u.id) end, { disabled = not ctx:canEdit(u.ownerId) })
                or ctx:button("Leaves the force", function() ctx:confirm(u.name .. " leaves the roster; its card and history are kept. Did it retire, or was it permanently destroyed?", "Destroyed", function() Campaign.killUnit(u.id) end,
                    { "Retired", function() Campaign.killUnit(u.id, true) end }) end, { disabled = not edit }),
            ctx:button("Delete", function() ctx:confirm("Delete " .. u.name .. "? Use this for mistakes: its card and history are erased.", "Delete unit", function() Campaign.deleteUnit(u.id) ctx:back() end) end, { disabled = not ctx:canEdit(u.ownerId) }),
        }, { h = 34 })
        if ctx.params.history then
            for _, n in ipairs(historyTab(ctx, u)) do nodes[#nodes + 1] = n end
            return nodes
        end

        local function tally(label, key, custom)
            local value = custom and (t.custom[key] or 0) or t[key]
            return Kit.row({ Kit.text(label, { size = 14 }), ctx:stepper(value, function(d) ctx:notify(Campaign.adjustTally(u.id, key, d, custom), true) end, { min = 0, w = 116, h = 28, bw = 30, disabled = not edit }) }, { h = 28 })
        end
        if Dominatus.active() then
            local rows = { Kit.heading("Record"), tally("Battles", "battlesParticipated"), tally("Units destroyed", "unitsDestroyed"), tally("Times destroyed", "timesDestroyed") }
            for i = 1, math.min(6, #rules.unitTallies) do rows[#rows + 1] = tally(Kit.clip(rules.unitTallies[i].name, 40), rules.unitTallies[i].name, true) end
            nodes[#nodes + 1] = Kit.card(rows, { spacing = 6 })
            for _, n in ipairs(historyTab(ctx, u)) do nodes[#nodes + 1] = n end
            return nodes
        end
        local left = {
            Kit.row({ Kit.heading(Progression.rankName(u)), Kit.text("Crusade Points " .. Progression.crusadePoints(u), { w = 160, align = "Right", bold = true }) }, { h = 26 }),
            Kit.text(not u.canGainXP and "This unit never gains XP." or u.experiencePoints .. " XP" .. (nextAt and " · next rank at " .. nextAt or " · top rank reached"), { size = 14, color = C.muted, h = 20 }),
            Kit.bar(u.experiencePoints, nextAt or math.max(1, u.experiencePoints), { h = 8 }),
        }
        if u.canGainXP then
            local cells = { Kit.text("Adjust XP", { size = 14 }) }
            for _, d in ipairs({ -5, -1, 1, 5 }) do
                cells[#cells + 1] = ctx:button(Utils.signed(d), function() Campaign.adjustXP(u.id, d) end, { again = true, w = 42, h = 28, disabled = not edit })
            end
            left[#left + 1] = Kit.row(cells, { h = 28, spacing = 4 })
        end
        left[#left + 1] = tally("Battles", "battlesParticipated")
        left[#left + 1] = tally("Units destroyed", "unitsDestroyed")
        left[#left + 1] = tally("Times destroyed", "timesDestroyed")
        local extra, morePager = ctx:page(rules.unitTallies, 4, "tallies")
        for _, x in ipairs(extra) do left[#left + 1] = tally(Kit.clip(x.name, 20), x.name, true) end
        left[#left + 1] = morePager

        -- Name of an honour or scar; a click shows its full text below the card.
        local detail = nil
        local function entry(x, name, summary)
            local open = ctx.params.detail == x.id
            if open then detail = { name = name, text = summary } end
            local title = ctx:button(Kit.clip(name, 38), function() ctx.params.detail = not open and x.id or nil end, { style = "link", align = "Left", bold = true, size = 14, h = 18, textColor = open and C.gold or nil })
            title.attributes.padding = "0 6 0 0"
            return Kit.column({ title, Kit.text(Kit.clip(summary, 58), { size = 12, color = C.muted, h = 16 }) }, { spacing = 0 })
        end
        local right = { Kit.row({ Kit.heading("Honours " .. #u.battleHonours .. " / " .. Progression.honourCap(u, rules)),
            ctx:button(u.pendingHonours > 0 and "Choose (" .. u.pendingHonours .. ")" or "Add bonus", function() ctx:go("honour", { unitId = u.id, bonus = u.pendingHonours < 1 }) end,
                { w = 118, h = 28, size = 14, style = u.pendingHonours > 0 and "primary" or "normal", disabled = not edit or not u.canGainXP }) }, { h = 28 }) }
        -- A long card is paged so that everything stays on screen.
        local long = #u.battleHonours + #u.battleScars > 9
        local honours, honourPager = ctx:page(u.battleHonours, long and 4 or 99, "cardHonours")
        local scars, scarPager = ctx:page(u.battleScars, long and 3 or 99, "cardScars")
        local enhancement = nil
        if u.enhancement then
            enhancement = Kit.row({ Kit.column({ Kit.text(Kit.clip(u.enhancement.name, 34), { bold = true, size = 14, h = 18 }), Kit.text("Enhancement · " .. (u.enhancement.pointsCost or 0) .. " pts", { size = 12, color = C.muted, h = 16 }) }, { spacing = 0 }),
                ctx:button("X", function() ctx:confirm("Remove " .. u.enhancement.name .. "? Its points come off the unit.", "Remove", function() Campaign.removeEnhancement(u.id) end) end, { w = 30, h = 28, disabled = not edit }) }, { h = 36 })
        end
        for _, h in ipairs(honours) do
            local what = h.category == "Weapon Modification" and h.weapon .. ": " .. h.name or h.name
            right[#right + 1] = Kit.row({ entry(h, what, (h.tier and h.tier .. " relic. " or "") .. (h.description or "")),
                ctx:button("X", function()
                    if not h.fromRank then return ctx:confirm("Remove " .. h.name .. " from " .. u.name .. "?", "Remove", function() Campaign.removeHonour(u.id, h.id) end) end
                    ctx:confirm("Has " .. u.name .. " lost " .. h.name .. " (its weapon was replaced, or a new honour takes its place), or was it picked by mistake? After a mistake the unit chooses again.",
                        "It was lost", function() Campaign.removeHonour(u.id, h.id) end, { "Picked by mistake", function() Campaign.removeHonour(u.id, h.id, true) end })
                end, { w = 30, h = 28, disabled = not edit }) }, { h = 36 })
        end
        right[#right + 1] = honourPager
        right[#right + 1] = enhancement
        if #u.battleHonours == 0 and not u.enhancement then right[#right + 1] = Kit.text("None yet", { size = 14, color = C.muted, h = 20 }) end
        right[#right + 1] = Kit.row({ Kit.heading("Scars " .. #u.battleScars .. " / " .. rules.maxScars, { color = C.bad }),
            ctx:button("Add scar", function() ctx:go("scar", { unitId = u.id }) end, { w = 118, h = 28, size = 14, disabled = not edit or not u.canGainXP or #u.battleScars >= rules.maxScars }) }, { h = 28 })
        for _, s in ipairs(scars) do
            right[#right + 1] = Kit.row({ entry(s, s.name, s.description or ""),
                ctx:button("X", function() ctx:confirm("Remove " .. s.name .. " for free? Repair and Recuperate removes one for RP.", "Remove", function() Campaign.removeScar(u.id, s.id) end) end, { w = 30, h = 28, disabled = not edit }) }, { h = 36 })
        end
        right[#right + 1] = scarPager
        if #u.battleScars == 0 then right[#right + 1] = Kit.text("None", { size = 14, color = C.muted, h = 20 }) end

        left[#left + 1], right[#right + 1] = Kit.space(), Kit.space()
        local h = 118 + 42 * (#honours + #scars + (u.enhancement and 1 or 0) + (honourPager and 1 or 0) + (scarPager and 1 or 0))
        if morePager then h = math.max(h, 346) end
        nodes[#nodes + 1] = Kit.row({ Kit.card(left, { spacing = 6, flex = 0.8 }), Kit.card(right, { spacing = 6 }) }, { h = math.min(540, math.max(304, h)), spacing = 8 })
        nodes[#nodes + 1] = detail and Kit.card({ Kit.text(detail.name .. ": " .. (detail.text ~= "" and detail.text or "no effect written down."), { size = 14, h = 54, top = true }) }, { pad = "12 12 6 6" }) or Kit.card({ Kit.text(Kit.clip("Wargear: " .. (u.equipment ~= "" and u.equipment or "not recorded"), 190), { size = 13, h = 34, top = true, color = C.muted }),
            Kit.text(Kit.clip("Notes: " .. (u.notes ~= "" and u.notes or "none"), 95), { size = 13, h = 18, color = C.muted }) }, { spacing = 2, pad = "12 12 6 6" })
        return nodes
    end,
})

App.register("scar", {
    section = "forces", title = "Add a Battle Scar", edits = true,
    build = function(ctx)
        local u = unitOf(ctx)
        if not u then return gone(ctx) end
        local list = Progression.availableScars(u, Store.campaign.ruleset)
        local function give(s) if ctx:report(Campaign.addScar(u.id, s.name)) then ctx:back() ctx:notify(u.name .. " gains " .. s.name .. ".", true) end end
        local nodes = { Kit.row({ Kit.text("Choose a scar for " .. Kit.clip(u.name, 40) .. ", or roll for one."),
            ctx:button("Roll", function() if #list > 0 then give(list[math.random(#list)]) end end, { w = 120, style = "primary", disabled = #list == 0 }) }, { h = 34 }) }
        local items, pager = ctx:page(list, 9, "scars")
        for _, s in ipairs(items) do
            nodes[#nodes + 1] = Kit.row({ Kit.column({ Kit.text(s.name, { bold = true, h = 20 }), Kit.text(Kit.clip(s.description, 92), { size = 13, h = 18, color = C.muted }) }, { spacing = 2 }),
                ctx:button("Choose", function() give(s) end, { w = 90 }) }, { h = 50, pad = "12 8 5 5", color = C.card })
        end
        nodes[#nodes + 1] = pager
        return nodes
    end,
})

-- Unit form ----------------------------------------------------------------------------

App.register("unitForm", {
    section = "forces", edits = true,
    title = function(ctx) return ctx.params.unitId and "Edit unit" or "Add a unit" end,
    build = function(ctx)
        local f, u = ctx.form, unitOf(ctx)
        if ctx.params.unitId and not u then return gone(ctx) end
        if not f.ready then
            local from = u or { name = "", unitType = "", pointsCost = "", modelCount = 1, equipment = "", notes = "" }
            for _, k in ipairs({ "name", "unitType", "pointsCost", "modelCount", "equipment", "notes", "isCharacter", "isEpicHero", "isBattleline", "isTitanic" }) do f[k] = from[k] end
            f.canGainXP = u == nil or u.canGainXP
            f.ready = true
        end
        local function line(label, node, h) return Kit.row({ Kit.text(label, { w = 130, top = h ~= nil }), node }, { h = h or 36 }) end
        local function flag(label, key) return ctx:check(label, f[key], function()
            f[key] = not f[key]
            if key == "isEpicHero" then
                f.canGainXP = not f.isEpicHero
                if f.isEpicHero then f.isCharacter = true end
            end
        end, { size = 14 }) end
        local function save(again)
            local data = { name = f.name, unitType = f.unitType, pointsCost = math.max(0, Utils.toInt(f.pointsCost, 0)), modelCount = math.max(1, Utils.toInt(f.modelCount, 1)),
                equipment = f.equipment, notes = f.notes, isCharacter = f.isCharacter or false, isEpicHero = f.isEpicHero or false, isBattleline = f.isBattleline or false, isTitanic = f.isTitanic or false, canGainXP = f.canGainXP }
            if u then
                if ctx:report(Campaign.updateUnit(u.id, data)) then ctx:back() ctx:notify("Unit saved.", true) end
                return
            end
            local function add()
                local unit, reason = Campaign.addUnit(ctx.params.playerId, data)
                if not unit then return ctx:notify(reason) end
                if again then ctx.view.form = {} else ctx:back() end
                ctx:notify("Added " .. unit.name .. ".", true)
            end
            local over = Campaign.overSupply(ctx.params.playerId, data.pointsCost)
            if over == 0 or Utils.trim(data.name) == "" then return add() end
            ctx:confirm("That puts the force " .. over .. " pts over its Supply Limit. Add it anyway?", "Add anyway", add)
        end
        return {
            line("Unit name", ctx:input("name", { placeholder = "e.g. Brother-Captain Thane", limit = 50 })),
            line("Datasheet", ctx:input("unitType", { placeholder = "e.g. Intercessor Squad", limit = 50 })),
            Kit.row({ Kit.text("Points", { w = 130 }), ctx:input("pointsCost", { number = true, limit = 5, w = 120 }), Kit.text("Models", { w = 90, align = "Right" }), ctx:input("modelCount", { number = true, limit = 3, w = 120 }), Kit.space() }, { h = 36 }),
            Kit.row({ Kit.text("Keywords", { w = 130 }), flag("Character", "isCharacter"), flag("Epic Hero", "isEpicHero"), flag("Battleline", "isBattleline"), flag("Titanic", "isTitanic") }, { h = 36 }),
            Dominatus.active() and Kit.space({ h = 1 }) or Kit.row({ Kit.text("Experience", { w = 130 }), ctx:check("Can gain XP", f.canGainXP, function() if not f.isEpicHero then f.canGainXP = not f.canGainXP end end, { w = 160, size = 14 }),
                Kit.text("Off for Epic Heroes, Fortifications, Swarms and summoned units", { size = 13, color = C.muted }) }, { h = 36 }),
            line("Wargear", ctx:input("equipment", { multiline = true, limit = 400 }), 110),
            line("Notes", ctx:input("notes", { multiline = true, limit = 300 }), 80),
            Kit.row({ Kit.space(),
                u and Kit.space({ w = 10 }) or ctx:button("Save and add another", function() save(true) end, { w = 190 }),
                ctx:button(u and "Save" or "Add unit", function() save(false) end, { w = 150, style = "primary", bold = true }) }, { h = 40 }),
        }
    end,
})

-- Honour picker ------------------------------------------------------------------------

App.register("honour", {
    section = "forces", title = "Battle Honour", edits = true,
    build = function(ctx)
        local u = unitOf(ctx)
        if not u then return gone(ctx) end
        local f, rules = ctx.form, Store.campaign.ruleset
        f.category = f.category or "Battle Trait"
        f.picks = f.picks or {}
        local bonus = ctx.params.bonus
        local function give(honour)
            honour.category = f.category
            if ctx:report(Campaign.addHonour(u.id, honour, bonus)) then
                ctx:back()
                ctx:notify(u.name .. " gains " .. honour.name .. ".", true)
            end
        end
        local options = { { "Battle Trait", "Battle Trait" }, { "Weapon Modification", "Weapon Modification" } }
        if u.isCharacter then options[3] = { "Crusade Relic", "Crusade Relic" } end
        local nodes = {
            Kit.text(Kit.clip(u.name, 40) .. (bonus and ": bonus honour (mission or agenda reward)" or " reached " .. Progression.rankName(u) .. ": choose one honour"), { bold = true }),
            ctx:choice(options, f.category, function(c) f.category, f.picks = c, {} end),
        }
        if #u.battleHonours >= Progression.honourCap(u, rules) then
            nodes[#nodes + 1] = Kit.text("This unit has its maximum number of honours. To swap, remove one on its card as lost" .. (bonus and "." or ", or pass this one up."), { color = C.bad })
        end

        if f.category == "Weapon Modification" then
            nodes[#nodes + 1] = Kit.row({ Kit.text("Weapon", { w = 90 }), ctx:input("weapon", { placeholder = "Weapon being modified", limit = 40 }) }, { h = 36 })
            nodes[#nodes + 1] = Kit.row({ Kit.text("Choose two, or roll. Use the CHARACTER's or Unit Champion's weapon if there is one, and not a relic's or an Enhancement's.", { size = 13 }),
                ctx:button("Roll two", function()
                    local a = math.random(#Library.WEAPON_MODS)
                    f.picks = { a, (a + math.random(#Library.WEAPON_MODS - 1) - 1) % #Library.WEAPON_MODS + 1 }
                end, { w = 120 }) }, { h = 36 })
            for i, m in ipairs(Library.WEAPON_MODS) do
                local on = Utils.indexOf(f.picks, i) ~= nil
                nodes[#nodes + 1] = Kit.row({ ctx:check(m.name, on, function()
                    if not Utils.removeValue(f.picks, i) then
                        f.picks[#f.picks + 1] = i
                        if #f.picks > 2 then table.remove(f.picks, 1) end
                    end
                end, { w = 200 }), Kit.text(m.description, { color = C.muted }) }, { h = 38, pad = "8 8 2 2", color = C.card })
            end
            nodes[#nodes + 1] = Kit.row({ Kit.space(), ctx:button("Modify weapon", function()
                if #f.picks < 2 then return ctx:notify("Choose two different modifications.") end
                local a, b = Library.WEAPON_MODS[f.picks[1]], Library.WEAPON_MODS[f.picks[2]]
                give({ name = a.name .. " and " .. b.name, description = a.description .. " " .. b.description, weapon = Utils.trim(f.weapon) })
            end, { w = 180, style = "primary", bold = true }) }, { h = 38 })
        else
            local relic = f.category == "Crusade Relic"
            local list = {}
            for _, h in ipairs(relic and Campaign.relics() or Ruleset.traits(rules)) do
                local tier = relic and Library.find(Library.RELIC_TIERS, h.tier)
                if not relic or (tier and u.rank >= tier.rank) then list[#list + 1] = h end
            end
            local items, pager = ctx:page(list, 5, "honours")
            for _, h in ipairs(items) do
                nodes[#nodes + 1] = Kit.row({ Kit.column({ Kit.text(h.name .. (relic and " (" .. h.tier .. ")" or ""), { bold = true, h = 20 }), Kit.text(Kit.clip(h.description, 165), { size = 13, h = 34, top = true, color = C.muted }) }, { spacing = 2 }),
                    ctx:button("Choose", function() give({ name = h.name, description = h.description, tier = h.tier }) end, { w = 90 }) }, { h = 64, pad = "12 8 4 4", color = C.card })
            end
            nodes[#nodes + 1] = pager
            local rows = { Kit.text(relic and "From your codex" or "From your codex or faction rules", { bold = true, color = C.gold }),
                Kit.row({ ctx:input("name", { placeholder = "Name", limit = 50, w = 240 }), ctx:input("effect", { placeholder = "Effect (optional)", limit = 200 }) }, { h = 34 }) }
            f.tier = f.tier or "Artificer"
            local tiers = {}
            for _, t in ipairs(Library.RELIC_TIERS) do if u.rank >= t.rank then tiers[#tiers + 1] = { t.name, t.name } end end
            rows[3] = Kit.row({ relic and ctx:choice(tiers, f.tier, function(t) f.tier = t end, { w = 120 * #tiers }) or Kit.space({ w = 1 }), Kit.space(),
                ctx:button("Add", function() give({ name = f.name, description = Utils.trim(f.effect), tier = relic and f.tier or nil }) end, { w = 120, style = "primary" }) }, { h = 34 })
            nodes[#nodes + 1] = Kit.card(rows)
        end
        if not bonus then
            nodes[#nodes + 1] = Kit.row({
                ctx:button("Pass it up", function() ctx:confirm("Pass up this honour? " .. u.name .. " will not be asked again for this rank.", "Pass it up", function() Campaign.skipHonour(u.id) ctx:back() end) end, { w = 120 }),
                Kit.space(),
                ctx:button("Take an Enhancement instead (Renowned Heroes)", function() ctx.view.playerId = u.ownerId ctx:go("requisitions", { id = "heroes", unitId = u.id }) end, { w = 380, size = 14, disabled = not Progression.canTakeEnhancement(u, rules) }),
            }, { h = 34 })
        end
        return nodes
    end,
})

-- Import -------------------------------------------------------------------------------

local FREE_ENHANCEMENTS = "Enhancements in the list are added without paying RP."

local function gains(u) return not (u.isEpicHero or u.isSwarm or u.isFortification) and u.canGainXP ~= false end

local function readList(ctx, text)
    local f = ctx.view.form
    local list, reason = RosterImport.parse(text)
    if not list then return ctx:notify(reason) end
    f.list, f.skip = list, {}
    local have = {}
    for _, u in ipairs(Campaign.roster(ctx.params.playerId)) do have[u.unitType .. "|" .. u.pointsCost] = (have[u.unitType .. "|" .. u.pointsCost] or 0) + 1 end
    local same = 0
    for i, u in ipairs(list.units) do
        local k = u.unitType .. "|" .. u.pointsCost
        if (have[k] or 0) > 0 then have[k], f.skip[i], same = have[k] - 1, true, same + 1 end
    end
    ctx:notify("Found " .. Kit.count(#list.units, "unit") .. (same > 0 and ". " .. same .. " already in the force, so left out." or "."), true)
end

App.register("import", {
    section = "forces", title = "Import an army list", edits = true,
    build = function(ctx)
        local f, p = ctx.form, Store.campaign.players[ctx.params.playerId or ""]
        if not p then return noPlayers(ctx) end
        if f.list then
            local total, count = 0, 0
            for i, u in ipairs(f.list.units) do if not f.skip[i] then total, count = total + u.pointsCost, count + 1 end end
            local after = Campaign.supplyUsed(p.id) + total
            local limit = not Dominatus.active() and p.supplyLimit or math.huge -- no Supply Limit there
            local nodes = { Kit.text((f.list.faction or "Army list") .. (f.list.detachment and " · " .. f.list.detachment or "") .. "  into  " .. p.name .. "'s force", { bold = true }),
                Kit.text(f.list.plain and "Text lists do not always mark Epic Heroes, Swarms and Fortifications: switch \"Gains XP\" off for them. " .. FREE_ENHANCEMENTS or FREE_ENHANCEMENTS, { h = 36, size = 13, color = C.info, top = true }),
                Kit.text(count .. " units, " .. total .. " pts." .. (limit < math.huge and " Supply will be " .. after .. " of " .. limit .. (after > limit and ": over the limit." or ".") or ""), { color = after > limit and C.bad or C.muted }) }
            local items, pager = ctx:page(f.list.units, 10, "import")
            for n, u in ipairs(items) do
                local i = ((ctx.view.pages.import or 1) - 1) * 10 + n
                nodes[#nodes + 1] = Kit.row({ ctx:check(f.skip[i] and "Skip" or "Add", not f.skip[i], function() f.skip[i] = not f.skip[i] or nil end, { w = 84 }),
                    Kit.text(Kit.clip(u.name, u.isCharacter and 21 or 27) .. (u.isEpicHero and " (Epic)" or u.isCharacter and " (Char)" or ""), { bold = true }),
                    Kit.text(u.enhancement and Kit.clip(u.enhancement.name, 20) or "", { w = 150, size = 13, color = C.gold }),
                    ctx:check("Gains XP", gains(u), function() u.canGainXP = not gains(u) if u.canGainXP then u.isSwarm, u.isFortification, u.isEpicHero = nil, nil, nil end end, { w = 88, h = 28, size = 13 }),
                    Kit.text(Kit.count(u.modelCount, "model"), { w = 80, size = 14, color = C.muted }), Kit.text(u.pointsCost .. " pts", { w = 70, align = "Right" }) }, { h = 34, pad = "8 12 2 2", color = C.card })
            end
            nodes[#nodes + 1] = pager
            nodes[#nodes + 1] = Kit.row({ ctx:button("Choose another list", function() f.list = nil end, { w = 190 }), Kit.space(),
                ctx:button("Add " .. Kit.count(count, "unit"), function()
                    local function add()
                    Vault.backup()
                    for i, u in ipairs(f.list.units) do if not f.skip[i] then Campaign.addUnit(p.id, Utils.deepCopy(u)) end end
                    local change = {}
                    if p.faction == "" and f.list.faction then change.faction = f.list.faction end
                    if p.detachment == "" and f.list.detachment then change.detachment = f.list.detachment end
                    Campaign.updatePlayer(p.id, change)
                    -- Leave the shared tab empty for the next player.
                    if f.fromTab then Vault.write(Vault.IMPORT_TAB, "") end
                    ctx:back()
                    ctx:notify("Added " .. Kit.count(count, "unit") .. " to " .. p.name .. "'s force.", true)
                    end
                    if after <= limit then return add() end
                    ctx:confirm("That puts the force " .. (after - limit) .. " pts over its Supply Limit. Add them anyway?", "Add anyway", add)
                end, { w = 190, style = "primary", bold = true, disabled = count == 0 }) }, { h = 40 })
            return nodes
        end
        return {
            Kit.text("Works with New Recruit JSON and with plain text exports from New Recruit or the Warhammer 40,000 app.", { h = 24 }),
            Kit.card({ Kit.heading("Paste into the notebook (best for full lists)"),
                Kit.text("Open the notebook at the top of the screen, find the tab \"" .. Vault.IMPORT_TAB .. "\", paste the whole export there, then press Read notebook. Everyone shares that tab, so take turns; it is emptied once a list is added.", { h = 42, top = true, color = C.muted }),
                Kit.row({ ctx:button("Read notebook", function()
                    Vault.prepareImportTab()
                    local text = Vault.read(Vault.IMPORT_TAB)
                    if Utils.trim(text) == "" then return ctx:notify("The tab \"" .. Vault.IMPORT_TAB .. "\" is empty. Paste your list there first.") end
                    f.fromTab = true
                    readList(ctx, text)
                end, { w = 180, style = "primary" }), Kit.space() }, { h = 36 }) }),
            Kit.card({ Kit.heading("Download from a link"), Kit.text("A direct link to the raw text or JSON file.", { color = C.muted }),
                Kit.row({ ctx:input("url", { placeholder = "https://", limit = 400 }), ctx:button("Download", function()
                    local url, color, form = Utils.trim(f.url), ctx.color, f
                    if url:sub(1, 8):lower() ~= "https://" or #url < 12 or url:find(" ", 1, true) then return ctx:notify("Enter a link that starts with https://") end
                    ctx:notify("Downloading...", true)
                    WebRequest.get(url, function(request)
                        -- The player may have moved on while this was downloading.
                        if ctx.view.form ~= form then return end
                        -- "Not found" pages are not an error to TTS.
                        local code = tonumber(request.response_code) or 200
                        if request.is_error then ctx:notify("Download failed: " .. tostring(request.error))
                        elseif code >= 400 then ctx:notify("Download failed: the site answered " .. code .. ".")
                        else f.fromTab = nil readList(ctx, request.text) end
                        App.requestRender(color)
                    end)
                end, { w = 130 }) }, { h = 36 }) }),
            Kit.card({ Kit.heading("Paste here (short lists)"), ctx:input("text", { multiline = true, limit = 20000, h = 170, placeholder = "Paste a list" }),
                Kit.row({ Kit.space(), ctx:button("Read list", function() f.fromTab = nil readList(ctx, f.text) end, { w = 130 }) }, { h = 34 }) }),
        }
    end,
})
