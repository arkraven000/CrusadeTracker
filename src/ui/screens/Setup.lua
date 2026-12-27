--[[
CRUSADE CAMPAIGN TRACKER - Welcome, recovery and campaign setup
]]

local Kit = require("src/ui/Kit")
local App = require("src/ui/App")
local Utils = require("src/core/Utils")
local Store = require("src/core/Store")
local Library = require("src/rules/Library")
local Ruleset = require("src/rules/Ruleset")
local Campaign = require("src/crusade/Campaign")
local Vault = require("src/persistence/Vault")
local RulesEditor = require("src/ui/screens/RulesEditor")

local STEPS = { "Campaign", "Players", "Teams", "Rules", "Review" }

local function restoreList(ctx)
    local nodes, saved = {}, Vault.saved()
    local items, pager = ctx:page(saved, 5, "saved")
    for _, s in ipairs(items) do
        nodes[#nodes + 1] = Kit.row({
            Kit.text(Kit.clip(s.name, 44) .. " · " .. Kit.count(s.battles, "battle"), { bold = true }),
            Kit.text(Kit.clip(s.label, 40), { w = 170, color = Kit.COLOR.muted, size = 14 }),
            ctx:button("Load", function()
                local loaded, reason = Vault.load(s.title)
                if not loaded then return ctx:notify(reason) end
                ctx:afterBackup(Vault.keepUnreadable(), function()
                    Store.set(loaded)
                    Campaign.log("campaign", "Campaign loaded from the notebook (" .. s.title .. ").")
                    App.resetViews()
                end)
            end, { w = 90, style = "good", disabled = Store.loadError and not App.isOrganiser(ctx.color) or false }),
        }, { h = 42, pad = "12 8 4 4", color = Kit.COLOR.card })
    end
    nodes[#nodes + 1] = pager
    if #saved == 0 then nodes[1] = Kit.text("No saved campaigns in this table's notebook.", { color = Kit.COLOR.muted }) end
    return nodes
end

App.register("welcome", {
    title = "Crusade Tracker", public = true, wide = true,
    build = function(ctx)
        local nodes = nil
        if Store.loadError then
            local organiser = App.isOrganiser(ctx.color)
            nodes = {
                Kit.heading("The saved campaign could not be read", { color = Kit.COLOR.bad, size = 20 }),
                Kit.text(Store.loadError, { h = 24 }),
                Kit.text("The original data is untouched and stays in the table until you load a backup or start over.", { h = 24, color = Kit.COLOR.muted }),
                Kit.heading("Load a backup"),
            }
            for _, n in ipairs(restoreList(ctx)) do nodes[#nodes + 1] = n end
            nodes[#nodes + 1] = Kit.space({ h = 10 })
            nodes[#nodes + 1] = Kit.row({ ctx:button("Start over", function()
                ctx:confirm("Start again without the unreadable campaign? Its data goes to the notebook tab \"" .. Vault.UNREADABLE_TAB .. "\", in case someone can repair it.", "Start over", function()
                    ctx:afterBackup(Vault.keepUnreadable(), Store.discardUnreadable)
                end)
            end, { w = 180, style = "danger", disabled = not organiser }),
                Kit.text(organiser and "" or "Only the host can start over.", { color = Kit.COLOR.muted }) }, { h = 38 })
            return nodes
        end
        nodes = {
            Kit.space({ h = 16 }),
            Kit.text("Track a Crusade campaign from first muster to last battle.", { size = 20, bold = true, h = 30 }),
            Kit.text("Rosters, experience, honours, scars, requisitions, battles and the map are saved with this table, so statistics build up from session to session.",
                { h = 44, color = Kit.COLOR.muted, size = 16 }),
            Kit.row({ ctx:button("Start a campaign", function() Vault.prepareImportTab() ctx:go("setup") end, { w = 260, h = 48, style = "primary", bold = true, size = 18 }), Kit.space() }, { h = 48 }),
            Kit.space({ h = 20 }),
            Kit.heading("Continue a campaign from another table"),
            Kit.text("Press Make import tab, paste an export into the notebook tab \"" .. Vault.IMPORT_TAB .. "\", then press Check again.", { h = 24, color = Kit.COLOR.muted }),
        }
        for _, n in ipairs(restoreList(ctx)) do nodes[#nodes + 1] = n end
        nodes[#nodes + 1] = Kit.row({ ctx:button("Make import tab", function() Vault.prepareImportTab() ctx:notify("The notebook now has a tab \"" .. Vault.IMPORT_TAB .. "\".", true) end, { w = 160 }),
            ctx:button("Check again", function() end, { w = 160 }), Kit.space() }, { h = 34 })
        return nodes
    end,
})

local function start(form)
    form.step, form.name, form.description, form.players = 1, "", "", {}
    form.rules, form.presetId, form.editor, form.mode = Ruleset.create("core11"), "core11", {}, "crusade"
end

local function choosePreset(form, preset)
    form.presetId = preset.id
    form.rules = preset.rules and Utils.deepCopy(preset.rules) or Ruleset.create(preset.id)
    form.editor = {}
    for _, q in ipairs(form.players) do if not form.rules.teams[q.team or 0] then q.team = nil end end
end

-- Dominatus cards belong to an alliance by its number, so they follow when one is removed.
local function removeTeam(form, i)
    table.remove(form.rules.teams, i)
    for _, p in ipairs(form.players) do
        if p.team == i then p.team = nil elseif p.team and p.team > i then p.team = p.team - 1 end
    end
    Ruleset.dropTeam(form.rules, i)
end

local steps = {}

steps[1] = function(ctx, form)
    local saved, reason = Vault.savedRules()
    local options = {}
    for _, p in ipairs(Ruleset.PRESETS) do if Ruleset.applies({ mode = p.mode or "crusade" }, form.mode) then options[#options + 1] = p end end
    if saved and saved.mode == form.mode then
        options[#options + 1] = { id = "saved", name = "Saved: " .. Kit.clip(saved.name, 24), rules = saved,
            description = "The rules in the notebook tab \"" .. Vault.RULES_TAB .. "\", saved from another campaign." }
    end
    local nodes = {
        Kit.row({ Kit.text("Campaign name", { w = 150 }), ctx:input("name", { placeholder = "e.g. The Vigilus Campaign", limit = 50 }) }, { h = 36 }),
        Kit.row({ Kit.text("Description", { w = 150 }), ctx:input("description", { placeholder = "Optional", limit = 140 }) }, { h = 36 }),
        Kit.row({ Kit.text("Kind of campaign", { w = 150 }), ctx:choice(Ruleset.MODES, form.mode, function(mode)
            if mode == form.mode then return end
            form.mode = mode
            for _, p in ipairs(Ruleset.PRESETS) do if (p.mode or "crusade") == mode then return choosePreset(form, p) end end
        end) }, { h = 36 }),
        Kit.heading(form.mode == "dominatus" and "Which Dominatus campaign?" or "Which Crusade are you playing?"),
    }
    local chosen = nil
    for i = 1, #options, 3 do
        local cells = {}
        for j = i, i + 2 do
            local p = options[j]
            if p then
                if p.id == form.presetId then chosen = p end
                cells[#cells + 1] = ctx:button(p.name, function()
                    if p.id == form.presetId then return end -- keep the numbers already edited
                    choosePreset(form, p)
                end, { style = p.id == form.presetId and "active" or "normal", bold = p.id == form.presetId, h = 44 })
            else
                cells[#cells + 1] = Kit.space()
            end
        end
        nodes[#nodes + 1] = Kit.row(cells, { h = 44 })
    end
    -- A rules file someone pasted should not just be missing from the list.
    if reason and Vault.read(Vault.RULES_TAB) then nodes[#nodes + 1] = Kit.text(Kit.clip("Notebook tab \"" .. Vault.RULES_TAB .. "\": " .. reason, 110), { size = 14, color = Kit.COLOR.gold })
    elseif saved and saved.mode ~= form.mode then nodes[#nodes + 1] = Kit.text("The rules in the notebook are for the other kind of campaign.", { size = 14, color = Kit.COLOR.muted }) end
    nodes[#nodes + 1] = Kit.card({ Kit.text(chosen and chosen.name or "Your saved rules", { bold = true, size = 17 }), Kit.text(chosen and chosen.description or "Their notebook tab is gone, but the numbers read from it are kept here.", { h = 60, top = true, size = 15 }) }, { h = 106 })
    nodes[#nodes + 1] = Kit.text("Every number can be changed in step 4, and again later.", { color = Kit.COLOR.muted })
    return nodes
end

steps[2] = function(ctx, form)
    local nodes = { Kit.row({
        ctx:button("Add everyone seated", function()
            local added = 0
            for _, seat in ipairs(Player.getPlayers()) do
                local known = false
                for _, p in ipairs(form.players) do known = known or p.color == seat.color end
                if not known and Library.find(Library.COLORS, seat.color) then
                    form.players[#form.players + 1] = { name = seat.steam_name or seat.color, color = seat.color, steamId = seat.steam_id, faction = "" }
                    added = added + 1
                end
            end
            ctx:notify(added > 0 and "Added " .. Kit.count(added, "player") .. "." or "Everyone seated is already listed.", added > 0)
        end, { style = "primary", w = 210 }),
        ctx:button("Add a player", function()
            local color = Campaign.freeColor(form.players)
            if color then form.players[#form.players + 1] = { name = "", color = color, faction = "" } end
        end, { w = 150, disabled = #form.players >= #Library.COLORS }),
        Kit.text("Up to 10. More can join later.", { color = Kit.COLOR.muted }),
    }, { h = 36 }) }
    if #form.players > 0 then nodes[#nodes + 1] = Kit.header({ { "Seat", 96 }, { "Name" }, { "Faction" }, { "Team", 180 }, { "", 84 } }) end
    local teams = form.rules.teams
    for i, p in ipairs(form.players) do
        nodes[#nodes + 1] = Kit.row({
            ctx:button(p.color, function()
                local at = 1
                for k, c in ipairs(Library.COLORS) do if c.name == p.color then at = k end end
                for step = 1, #Library.COLORS do
                    local name, used = Library.COLORS[(at + step - 1) % #Library.COLORS + 1].name, false
                    for _, q in ipairs(form.players) do used = used or q.color == name end
                    if not used then p.color = name return end
                end
            end, { w = 96, colors = Library.colorHex(p.color) .. "|" .. Library.colorHex(p.color) .. "|" .. Library.colorHex(p.color) .. "|#444444", textColor = Kit.onColor(Library.colorHex(p.color)) }),
            ctx:input("name", { form = p, id = "player" .. i .. "name", placeholder = "Player name", limit = 30 }),
            ctx:input("faction", { form = p, id = "player" .. i .. "faction", placeholder = "Faction", limit = 40 }),
            ctx:button(teams[p.team or 0] or "No team", function()
                p.team = (p.team or 0) + 1
                if p.team > #teams then p.team = nil end
            end, { w = 180, disabled = #teams == 0 }),
            ctx:button("Remove", function() table.remove(form.players, i) end, { w = 84 }),
        }, { h = 38 })
    end
    return nodes
end

steps[3] = function(ctx, form)
    local teams, nodes = form.rules.teams, {}
    nodes[1] = Kit.row({ Kit.heading("Teams"), ctx:button("Add a team", function() teams[#teams + 1] = "Team " .. (#teams + 1) end, { w = 150, disabled = #teams >= 6 }) }, { h = 34 })
    if #teams == 0 then nodes[2] = Kit.text("No teams: everyone plays for themselves.", { color = Kit.COLOR.muted }) end
    for i in ipairs(teams) do
        nodes[#nodes + 1] = Kit.row({ ctx:input(i, { form = teams, id = "team" .. i, limit = 30 }),
            ctx:button("Remove", function() removeTeam(form, i) end, { w = 100 }) }, { h = 36 })
    end
    if #teams > 0 and #form.players > 0 then
        nodes[#nodes + 1] = Kit.heading("Who is where")
        for i = 1, #form.players, 2 do
            local cells = {}
            for j = i, i + 1 do
                local p = form.players[j]
                cells[#cells + 1] = p and Kit.seat(p, { text = p.name == "" and p.color or Kit.clip(p.name, 16) }) or Kit.space()
                cells[#cells + 1] = p and ctx:button(teams[p.team or 0] or "No team", function()
                    p.team = (p.team or 0) + 1
                    if p.team > #teams then p.team = nil end
                end, { w = 200 }) or Kit.space({ w = 200 })
            end
            nodes[#nodes + 1] = Kit.row(cells, { h = 34, spacing = 12 })
        end
        nodes[#nodes + 1] = Kit.row({ ctx:button("Split evenly", function()
            for i, p in ipairs(form.players) do p.team = (i - 1) % #teams + 1 end
        end, { w = 150 }), Kit.space() }, { h = 34 })
    end
    return nodes
end

steps[4] = function(ctx, form)
    return RulesEditor.build(ctx, form.rules, form.editor, { setField = function(k, v) return Ruleset.setField(form.rules, k, v) end })
end

steps[5] = function(_, form)
    local r = form.rules
    local function line(a, b) return Kit.row({ Kit.text(a, { w = 200, color = Kit.COLOR.muted }), Kit.text(b) }, { h = 24 }) end
    local names = {}
    for _, p in ipairs(form.players) do
        names[#names + 1] = Utils.trim(p.name) .. (p.team and " (" .. r.teams[p.team] .. ")" or "")
    end
    local lists = {}
    for _, l in ipairs(Ruleset.LISTS) do
        if #r[l.key] > 0 and Ruleset.applies(l, r.mode) then lists[#lists + 1] = #r[l.key] .. " " .. l.label:lower() end
    end
    local scoring = Ruleset.scoresPhases(r) and " Each phase is scored by itself." or ""
    local dominatus = Ruleset.isDominatus(r)
    return { Kit.card({
        Kit.heading(Utils.trim(form.name), { size = 20 }),
        line("Rules", r.name),
        line("Teams", #r.teams > 0 and table.concat(r.teams, ", ") or "None"),
        dominatus and line("Battles", r.battlesPerPhase .. " per player in a phase, " .. r.battlesLastPhase .. " in the last") or line("Starting force", r.startingSupply .. " supply, " .. r.startingRP .. " RP" .. (r.maxRP > 0 and " (cap " .. r.maxRP .. ")" or "")),
        dominatus and line("Cards", "Up to " .. r.upgradesPerBattle .. " upgrade cards an army, " .. r.agendaMax .. " Agenda Achieved cards a player") or line("XP", r.xpBattle .. " per battle, " .. r.xpKills .. " per " .. r.killsPerXP .. " kills, " .. r.xpMarked .. " if marked"),
        dominatus and line("Narrative Points", r.narrativeControl .. " for the location (" .. r.narrativeControlLast .. " for the last), " .. r.narrativeAscendancy .. " for ascendancy")
            or line("Campaign points", r.pointsWin .. " win, " .. r.pointsDraw .. " draw, " .. r.pointsLoss .. " loss, " .. r.pointsPerHex .. " per hex" .. (r.pointsGoal > 0 and ", " .. r.pointsGoal .. " for a goal" or "")),
        line(Ruleset.phaseWord(r) .. "s", (r.phases > 0 and r.phases .. "." or "Open-ended.") .. scoring),
        line("Map", r.map.enabled and r.map.width .. " x " .. r.map.height .. " hexes" or "Off"),
        line("Extra lists", #lists > 0 and table.concat(lists, ", ") or "None"),
        Kit.row({ Kit.text("Players", { w = 200, color = Kit.COLOR.muted, top = true }), Kit.text(#names > 0 and table.concat(names, ", ") or "None yet. Add them from Settings.", { top = true }) }, { h = 64 }),
    }), Kit.text("Next: each player adds units, or imports an army list, from the Forces screen.", { color = Kit.COLOR.muted }) }
end

local function check(form)
    if form.step == 1 and Utils.trim(form.name) == "" then return "Name the campaign first." end
    if form.step == 2 then
        for _, p in ipairs(form.players) do
            if Utils.trim(p.name) == "" then return "Give the " .. p.color .. " player a name, or remove them." end
        end
    end
    if form.step == 3 then
        for i, name in ipairs(form.rules.teams) do
            form.rules.teams[i] = Utils.trim(name)
            if form.rules.teams[i] == "" then return "Name every team, or remove it." end
        end
        if Ruleset.isDominatus(form.rules) then
            if #form.rules.teams < 2 then return "Dominatus needs at least two alliances." end
            for _, p in ipairs(form.players) do if not p.team then return "Put " .. Utils.trim(p.name) .. " in an alliance." end end
        end
    end
    if form.step == 4 and form.editor.entry then return "Save or cancel the entry you are editing first." end
    return nil
end

App.register("setup", {
    title = "New campaign", public = true, wide = true,
    back = function(ctx)
        if (ctx.form.step or 1) < 2 then return false end
        ctx.form.step = ctx.form.step - 1
        return true
    end,
    build = function(ctx)
        local form = ctx.form
        if not form.step then start(form) end
        local progress = {}
        for i, name in ipairs(STEPS) do
            progress[#progress + 1] = Kit.text(i .. ". " .. name, { align = "Center", bold = i == form.step, size = 15,
                color = i == form.step and Kit.COLOR.gold or i < form.step and Kit.COLOR.good or Kit.COLOR.muted })
        end
        local nodes = { Kit.row(progress, { h = 34, color = Kit.COLOR.card }) }
        for _, n in ipairs(steps[form.step](ctx, form)) do nodes[#nodes + 1] = n end
        nodes[#nodes + 1] = Kit.space()
        nodes[#nodes + 1] = Kit.row({
            ctx:button(form.step == 1 and "Cancel" or "Previous", function()
                if form.step == 1 then ctx:back() else form.step = form.step - 1 end
            end, { w = 150 }),
            Kit.space(),
            ctx:button(form.step == #STEPS and "Create campaign" or "Next", function()
                local problem = check(form)
                if problem then return ctx:notify(problem) end
                if form.step < #STEPS then form.step = form.step + 1 return end
                if Store.campaign then return ctx:notify("Another player has already created a campaign.") end
                Campaign.create({ name = Utils.trim(form.name), description = Utils.trim(form.description), rules = form.rules, players = form.players })
                App.resetViews()
                ctx:notify("Campaign created.", true)
            end, { w = 200, style = "primary", bold = true }),
        }, { h = 42 })
        return nodes
    end,
})
