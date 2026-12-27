--[[
CRUSADE CAMPAIGN TRACKER - Rules, players, data and table settings
]]

local Kit = require("src/ui/Kit")
local App = require("src/ui/App")
local Utils = require("src/core/Utils")
local Store = require("src/core/Store")
local Library = require("src/rules/Library")
local Dominatus = require("src/crusade/Dominatus")
local Campaign = require("src/crusade/Campaign")
local Validator = require("src/crusade/Validator")
local Vault = require("src/persistence/Vault")
local RulesEditor = require("src/ui/screens/RulesEditor")

local C = Kit.COLOR

App.register("rules", {
    title = "Rules",
    build = function(ctx)
        local rules, organise = Store.campaign.ruleset, ctx:canOrganise()
        ctx.view.rules = ctx.view.rules or {}
        local nodes = {
            Kit.row({ Kit.text("Based on " .. rules.name .. ". Changes apply from now on; recorded battles keep their results.", { size = 14, color = C.muted }),
                ctx:button("Save for reuse", function() ctx:report(Vault.exportRules(rules)) end, { w = 130, size = 14 }),
                ctx:button("Load rules", function()
                    local loaded, reason = Vault.savedRules()
                    if not loaded then return ctx:notify(reason) end
                    reason = reason and " " .. reason or ""
                    ctx:confirm("Replace this campaign's rules with \"" .. loaded.name .. "\" from the notebook tab \"" .. Vault.RULES_TAB .. "\"? Teams, players, units and results stay." .. reason, "Load rules", function()
                        ctx:afterBackup(Vault.backup(), function()
                            if ctx:report(Campaign.replaceRules(loaded)) then ctx.view.rules = nil end
                        end)
                    end)
                end, { w = 110, size = 14, disabled = not organise }) }, { h = 40 }),
        }
        for _, n in ipairs(RulesEditor.build(ctx, rules, ctx.view.rules, {
            readOnly = not organise,
            setField = function(key, value) return Campaign.setRule(key, value) end,
            changed = function(key, oldName, entry)
                if oldName then Campaign.renameListEntry(key, oldName, entry) end
                if key == "resources" then Campaign.syncResources() end
            end,
        })) do nodes[#nodes + 1] = n end
        return nodes
    end,
})

local tabs = {}

function tabs.players(ctx)
    local organise, players, nodes = ctx:canOrganise(), Campaign.players(), {}
    nodes[1] = Kit.row({
        ctx:button("Add everyone seated", function()
            local added, moved = 0, {}
            for _, seat in ipairs(Player.getPlayers()) do
                if Library.find(Library.COLORS, seat.color) and not Campaign.playerForSeat(seat.color, seat.steam_id) then
                    local list, taken = Campaign.players(), false
                    for _, p in ipairs(list) do taken = taken or p.color == seat.color end
                    -- The seat's colour can belong to someone who is away tonight.
                    local color = taken and Campaign.freeColor(list) or seat.color
                    local p = Campaign.addPlayer({ name = seat.steam_name or seat.color, color = color, steamId = seat.steam_id })
                    if p then added = added + 1 end
                    if p and taken then moved[#moved + 1] = p.name .. " is " .. color end
                end
            end
            ctx:notify(added > 0 and "Added " .. Kit.count(added, "player") .. "." .. (#moved > 0 and " " .. table.concat(moved, ", ") .. ", as the seat's colour is taken." or "") or "Everyone seated is already in the campaign.", added > 0)
        end, { w = 210, style = "primary", disabled = not organise }),
        ctx:button("Add a player", function() ctx:go("playerForm") end, { w = 150, disabled = not organise or #players >= #Library.COLORS }),
        Kit.space() }, { h = 36 })
    for _, p in ipairs(players) do
        nodes[#nodes + 1] = Kit.row({ Kit.seat(p, { w = 220, text = Kit.clip(p.name, 20) }), Kit.text(Kit.clip(p.faction ~= "" and p.faction or "No faction set", 36), { size = 14, color = C.muted }),
            ctx:button("Edit", function() ctx:go("playerForm", { playerId = p.id }) end, { w = 70, disabled = not ctx:canEdit(p.id) }),
            ctx:button("Remove", function() ctx:confirm("Remove " .. p.name .. " with their units, campaign points and hexes? Someone who may come back can simply stay listed.", "Remove player", function() ctx:afterBackup(Vault.backup(), function() Campaign.removePlayer(p.id) end) end) end, { w = 84, disabled = not organise }) },
            { h = 38, pad = "12 8 2 2", color = C.card })
    end
    if #players == 0 then nodes[#nodes + 1] = Kit.text("No players yet.", { color = C.muted }) end
    return nodes
end

function tabs.data(ctx)
    local organise = ctx:canOrganise()
    local nodes = {
        Kit.text("The campaign is saved with the table. Save your game in Tabletop Simulator as usual to keep it.", { h = 24 }),
        Kit.row({ ctx:button("Export campaign", function() local ok, m = Vault.export() ctx:notify(m, ok) end),
            ctx:button("Back up now", function() ctx:report(Vault.backup(), "The backup could not be written to the notebook.", "Backup written to the notebook.") end),
            ctx:button("Write rosters", function() ctx:report(Vault.writeRosters()) end) }, { h = 38 }),
        Kit.text("All three go to tabs in the notebook, where you can read or copy them. A backup is also made after every battle.", { size = 14, color = C.muted, h = 24 }),
        Kit.row({ Kit.heading("Load from the notebook"), ctx:button("Make import tab", function() Vault.prepareImportTab() ctx:notify("Paste an export into the tab \"" .. Vault.IMPORT_TAB .. "\".", true) end, { w = 160 }) }, { h = 34 }),
    }
    local saved = Vault.saved()
    local items, pager = ctx:page(saved, 4, "saved")
    for _, s in ipairs(items) do
        nodes[#nodes + 1] = Kit.row({ Kit.text(Kit.clip(s.name, 44) .. " · " .. Kit.count(s.battles, "battle"), { bold = true }), Kit.text(Kit.clip(s.label, 34), { w = 150, size = 14, color = C.muted }),
            ctx:button("Load", function() ctx:confirm("Replace the current campaign with \"" .. s.name .. "\" (" .. Kit.count(s.battles, "battle") .. ")?", "Load it", function()
                -- Read it first: the backup may replace the very tab being loaded.
                local loaded, reason = Vault.load(s.title)
                if not loaded then return ctx:notify(reason) end
                ctx:afterBackup(Vault.backup(), function()
                    Store.set(loaded)
                    Campaign.log("campaign", "Campaign loaded from the notebook (" .. s.title .. ").")
                    App.resetViews()
                end)
            end) end, { w = 80, disabled = not organise }) }, { h = 38, pad = "12 8 2 2", color = C.card })
    end
    nodes[#nodes + 1] = pager
    if #saved == 0 then nodes[#nodes + 1] = Kit.text("Nothing saved there yet.", { color = C.muted }) end
    local issues = Validator.check()
    nodes[#nodes + 1] = Kit.heading("Campaign check")
    if #issues == 0 then nodes[#nodes + 1] = Kit.text("No problems found.", { color = C.good }) end
    for i = 1, math.min(5, #issues) do nodes[#nodes + 1] = Kit.text(Kit.clip(issues[i], 95), { size = 14, color = C.bad }) end
    if #issues > 5 then nodes[#nodes + 1] = Kit.text("and " .. (#issues - 5) .. " more.", { size = 14, color = C.muted }) end
    return nodes
end

function tabs.table(ctx)
    local c, f, organise = Store.campaign, ctx.form, ctx:canOrganise()
    if f.name == nil then f.name, f.description = c.name, c.description end
    return {
        Kit.card({
            Kit.row({ Kit.text("Campaign name", { w = 140 }), ctx:input("name", { limit = 50 }) }, { h = 34 }),
            Kit.row({ Kit.text("Description", { w = 140 }), ctx:input("description", { limit = 140 }) }, { h = 34 }),
            Kit.row({ Kit.space(), ctx:button("Save", function()
                ctx:report(Campaign.setDetails(f.name, f.description), "The campaign needs a name.", "Saved.")
            end, { w = 110, style = "primary", disabled = not organise }) }, { h = 34 }),
        }),
        Kit.card({
            Kit.row({ Kit.heading("Who can make changes?"), ctx:choice({ { false, "Everyone" }, { true, "Locked" } }, c.settings.locked, function(v) if App.isOrganiser(ctx.color) then Campaign.setLocked(v) end end, { w = 220, disabled = not App.isOrganiser(ctx.color) }) }, { h = 34 }),
            Kit.text(c.settings.locked and "Players can change only their own force and record their own battles. The host and promoted players can change everything."
                or "Everyone at the table can change everything.", { h = 40, top = true, color = C.muted }),
            App.isOrganiser(ctx.color) and Kit.space({ h = 1 }) or Kit.text("Only the host can change this.", { size = 14, color = C.muted }),
        }),
        Kit.card({
            Kit.heading("End this campaign"),
            Kit.text("Keeps a copy in the notebook first, then clears the tracker so a new campaign can start.", { color = C.muted }),
            Kit.row({ ctx:button("End campaign", function()
                ctx:confirm("End \"" .. c.name .. "\"? A copy stays in the notebook, in a tab of its own.", "End campaign", function()
                    ctx:afterBackup(Vault.archive(), function()
                        Store.set(nil)
                        App.resetViews()
                    end)
                end)
            end, { w = 160, style = "danger", disabled = not App.isOrganiser(ctx.color) }), Kit.space() }, { h = 34 }),
        }),
        Kit.text("Type !crusade in chat to open or close your window.", { color = C.muted }),
    }
end

App.register("settings", {
    title = "Settings",
    build = function(ctx)
        local v = ctx.view
        v.settingsTab = v.settingsTab or "players"
        local nodes = { ctx:choice({ { "players", "Players" }, { "data", "Save and share" }, { "table", "Campaign" } }, v.settingsTab, function(t) v.settingsTab = t end) }
        for _, n in ipairs(tabs[v.settingsTab](ctx)) do nodes[#nodes + 1] = n end
        return nodes
    end,
})

App.register("playerForm", {
    section = "forces", edits = true,
    title = function(ctx) return ctx.params.playerId and "Edit force" or "Add a player" end,
    build = function(ctx)
        local f, p = ctx.form, Store.campaign.players[ctx.params.playerId or ""]
        if ctx.params.playerId and not p then return { Kit.text("This player has left the campaign.", { h = 30 }) } end
        if not f.ready then
            for _, k in ipairs({ "name", "color", "faction", "forceName", "detachment", "steamId" }) do f[k] = p and p[k] or nil end
            f.supplyLimit = p and p.supplyLimit
            f.ready = true
        end
        local used = {}
        for _, q in ipairs(Campaign.players()) do if q ~= p then used[q.color] = true end end
        local function line(label, key, placeholder) return Kit.row({ Kit.text(label, { w = 150 }), ctx:input(key, { placeholder = placeholder, limit = 40 }) }, { h = 36 }) end
        local nodes = { line("Player", "name", "Player name"), line("Faction", "faction", "e.g. Space Wolves"), line("Crusade force", "forceName", "e.g. The Hounds of Morkai"), line("Detachment", "detachment", "Optional") }
        if p and not Dominatus.active() then nodes[#nodes + 1] = Kit.row({ Kit.text("Supply limit", { w = 150 }), ctx:input("supplyLimit", { number = true, limit = 6, w = 120 }), Kit.text("Correction only: the Requisition raises it for RP.", { size = 14, color = C.muted }) }, { h = 36 }) end
        nodes[#nodes + 1] = Kit.text("Seat colour", { bold = true })
        for i = 1, #Library.COLORS, 5 do
            local cells = {}
            for j = i, i + 4 do
                local col = Library.COLORS[j]
                cells[#cells + 1] = ctx:button((f.color == col.name and "√ " or "") .. col.name, function() f.color = col.name end,
                    { colors = col.hex .. "|" .. col.hex .. "|" .. col.hex .. "|#2A2F3A", textColor = Kit.onColor(col.hex), bold = f.color == col.name, disabled = used[col.name] })
            end
            nodes[#nodes + 1] = Kit.row(cells, { h = 38 })
        end
        -- A new colour is only a new chair. Handing the force to another person is a separate choice.
        local seat = f.color and Player[f.color]
        local sitting = seat and seat.seated and seat.steam_id ~= f.steamId and not Campaign.playerForAccount(seat.steam_id, p) and seat or nil
        if p then
            nodes[#nodes + 1] = Kit.row({ Kit.text(f.steamId and "Belongs to one Steam account, whatever seat it takes." or "Belongs to whoever sits in this colour.", { size = 14, color = C.muted }),
                sitting and ctx:button("Give to " .. Kit.clip(sitting.steam_name or f.color, 16), function() f.steamId = sitting.steam_id end, { w = 210 }) or Kit.space({ w = 1 }),
                f.steamId and ctx:button("Unlink", function() f.steamId = nil end, { w = 90 }) or Kit.space({ w = 1 }) }, { h = 34 })
        end
        nodes[#nodes + 1] = Kit.row({ Kit.space(), ctx:button(p and "Save" or "Add player", function()
            local data = { name = f.name or "", color = f.color, faction = f.faction or "", forceName = f.forceName or "", detachment = f.detachment or "" }
            if not data.color then return ctx:notify("Pick a seat colour.") end
            if p then data.steamId = f.steamId or false else data.steamId = sitting and sitting.steam_id or nil end
            if p then
                data.supplyLimit = math.max(0, Utils.toInt(f.supplyLimit, p.supplyLimit))
                local ok, reason = Campaign.updatePlayer(p.id, data)
                if not ok then return ctx:notify(reason) end
            else
                local added, reason = Campaign.addPlayer(data)
                if not added then return ctx:notify(reason) end
            end
            ctx:back()
            ctx:notify("Saved.", true)
        end, { w = 160, style = "primary", bold = true }) }, { h = 40 })
        return nodes
    end,
})
