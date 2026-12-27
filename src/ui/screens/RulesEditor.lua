--[[
CRUSADE CAMPAIGN TRACKER - Rules editor
Edits every number and list in a ruleset. Used twice: in the setup wizard on a
ruleset that is not in play yet, and on the Rules screen on the live one.
]]

local Kit = require("src/ui/Kit")
local Utils = require("src/core/Utils")
local Library = require("src/rules/Library")
local Ruleset = require("src/rules/Ruleset")
local Map = require("src/crusade/Map")

local RulesEditor = {}

local GROUPS = { "Force", "Experience", "Ranks", "Casualties", "Requisitions", "Dominatus", "Campaign", "Scoring", "Lists", "Notes" }

-- Groups that hold something in this kind of campaign.
local function groups(rules)
    local list = {}
    for _, g in ipairs(GROUPS) do
        local used = g == "Lists" or g == "Notes"
        for _, f in ipairs(Ruleset.FIELDS) do used = used or (f.group == g and Ruleset.applies(f, rules.mode)) end
        if used then list[#list + 1] = g end
    end
    return list
end

local function fields(ctx, rules, group, setField, readOnly)
    local nodes = {}
    for _, f in ipairs(Ruleset.FIELDS) do
        if f.group == group and Ruleset.applies(f, rules.mode) then
            local value, control = rules[f.key], nil
            local function change(new)
                local ok, reason = setField(f.key, new)
                if not ok then ctx:notify(reason) end
            end
            if f.toggle then
                control = ctx:choice({ { 1, "On" }, { 0, "Off" } }, value, function(v) change(v) end, { w = 190, disabled = readOnly })
            else
                control = ctx:stepper(value, function(d) change(rules[f.key] + d) end,
                    { step = f.step, min = f.min, max = f.max, w = 190, disabled = readOnly })
            end
            nodes[#nodes + 1] = Kit.row({ Kit.text(f.label), control }, { h = 38, pad = "12 8 2 2", color = Kit.COLOR.card })
        end
    end
    return nodes
end

local function listEditor(ctx, rules, state, changed, readOnly)
    local def, lists = nil, {}
    for _, l in ipairs(Ruleset.LISTS) do if Ruleset.applies(l, rules.mode) then lists[#lists + 1] = l end end
    for _, l in ipairs(lists) do if l.key == state.list then def = l end end
    def = def or lists[1]
    local tabs, nodes = { {}, {} }, {}
    for i, l in ipairs(lists) do
        local row = tabs[i <= 4 and 1 or 2]
        row[#row + 1] = ctx:button(l.label .. " (" .. #rules[l.key] .. ")", function()
            state.list, state.index, state.entry = l.key, nil, nil
        end, { style = l == def and "active" or "normal", size = 14 })
    end
    nodes[1], nodes[2] = Kit.row(tabs[1], { h = 32, spacing = 4 }), Kit.row(tabs[2], { h = 32, spacing = 4 })

    if readOnly then state.entry = nil end -- the campaign was locked meanwhile
    if state.entry then
        local rows = { Kit.heading((state.index and "Edit " or "New ") .. def.singular) }
        for _, f in ipairs(def.fields) do
            local field = nil
            if f.pick then
                -- Chosen from a list: something typed might match nothing.
                local options, at = Ruleset.choices(rules, f.pick), 1
                for i, o in ipairs(options) do if o:lower() == Utils.trim(state.entry[f.key]):lower() then at = i end end
                state.entry[f.key] = options[at]
                field = Kit.row({ ctx:button("<", function() state.entry[f.key] = options[(at - 2) % #options + 1] end, { w = 36, disabled = #options < 2 }),
                    Kit.text(options[at], { align = "Center", bold = true, w = 240 }), ctx:button(">", function() state.entry[f.key] = options[at % #options + 1] end, { w = 36, disabled = #options < 2 }), Kit.space() }, { h = 34 })
            end
            rows[#rows + 1] = Kit.row({ Kit.text(f.label, { w = 160 }),
                field or ctx:input(f.key, { form = state.entry, id = "rule_" .. def.key .. "_" .. f.key, number = f.number, limit = (f.key == "description" or f.key == "bonus") and 200 or 60 }) }, { h = 34 })
        end
        rows[#rows + 1] = Kit.row({ Kit.space(),
            ctx:button("Cancel", function() state.entry, state.index = nil, nil end, { w = 120 }),
            ctx:button("Save", function()
                local entry = {}
                for _, f in ipairs(def.fields) do
                    entry[f.key] = f.number and math.max(0, Utils.toInt(state.entry[f.key], 0)) or Utils.trim(state.entry[f.key])
                end
                -- Someone else may have changed the list meanwhile, so look the entry up again.
                local at = state.index and Utils.indexOf(rules[def.key], state.index)
                if state.index and not at then
                    state.entry, state.index = nil, nil
                    return ctx:notify("Someone else has just changed or removed this " .. def.singular .. ". Yours was not saved.")
                end
                if entry.name == "" then return ctx:notify("Give the " .. def.singular .. " a name.") end
                for i, e in ipairs(rules[def.key]) do
                    if i ~= at and e.name:lower() == entry.name:lower() then return ctx:notify("There is already a " .. def.singular .. " called " .. entry.name .. ".") end
                end
                -- A copy of a core scar would lose the effects the tracker applies for it.
                local core = ({ scars = Library.SCARS, traits = Library.TRAITS, relics = Library.RELICS })[def.key]
                for _, e in ipairs(core or {}) do
                    if e.name:lower() == entry.name:lower() then return ctx:notify(e.name .. " is already in the standard list.") end
                end
                local before = state.index -- the entry being edited
                if before then rules[def.key][at] = entry else table.insert(rules[def.key], entry) end
                if before and def.key == "resources" then
                    for _, u in ipairs(rules.upgrades) do if (u.currency or ""):lower() == before.name:lower() then u.currency = entry.name end end
                end
                changed(def.key, before and before.name, entry)
                state.entry, state.index = nil, nil
            end, { w = 120, style = "primary", bold = true }) }, { h = 36 })
        nodes[#nodes + 1] = Kit.card(rows)
        return nodes
    end

    local hint = ({ traits = "Added to the generic traits.", relics = "Added to the generic relics.", scars = "Added to the six core scars.",
        phaseAwards = "What a phase is worth. The last one counts for every later phase." })[def.key]
    nodes[#nodes + 1] = Kit.row({ Kit.text(hint or "", { color = Kit.COLOR.muted, size = 14 }),
        ctx:button("Add " .. def.singular, function() state.entry, state.index = {}, nil end, { w = 170, style = "primary", disabled = readOnly }) }, { h = 34 })
    if #rules[def.key] == 0 then
        nodes[#nodes + 1] = Kit.card({ Kit.text("Nothing here yet.", { color = Kit.COLOR.muted, h = 30 }) })
    end
    local items, pager = ctx:page(rules[def.key], 6, "rules_" .. def.key)
    for _, entry in ipairs(items) do
        local detail = {}
        for _, f in ipairs(def.fields) do
            if f.key ~= "name" and entry[f.key] ~= nil and entry[f.key] ~= "" then
                detail[#detail + 1] = f.key == "description" and entry[f.key] or (f.label:gsub("%s*%(.*", "") .. " " .. entry[f.key])
            end
        end
        nodes[#nodes + 1] = Kit.row({
            Kit.column({ Kit.text(entry.name, { bold = true, h = 20 }), Kit.text(Kit.clip(table.concat(detail, " · "), 78), { size = 13, h = 18, color = Kit.COLOR.muted }) }, { spacing = 2 }),
            ctx:button("Edit", function() state.entry, state.index = Utils.deepCopy(entry), entry end, { w = 70, disabled = readOnly }),
            ctx:button("Remove", function()
                if def.key == "resources" then
                    for _, u in ipairs(rules.upgrades) do
                        if Ruleset.currency(rules, u.currency) == entry.name then return ctx:notify(u.name .. " is paid in " .. entry.name .. ". Change that upgrade first.") end
                    end
                end
                ctx:confirm("Remove the " .. def.singular .. " " .. entry.name .. "?", "Remove", function() if Utils.removeValue(rules[def.key], entry) then changed(def.key) end end)
            end, { w = 84, disabled = readOnly }),
        }, { h = 50, pad = "12 8 5 5", color = Kit.COLOR.card })
    end
    nodes[#nodes + 1] = pager
    return nodes
end

--- Build the editor
-- @param ctx table Screen context
-- @param rules table Ruleset to edit
-- @param state table Editor state (kept by the caller)
-- @param o table { setField = function(key, value), changed = function(listKey, oldName, entry), readOnly = boolean }
-- @return table Array of nodes
function RulesEditor.build(ctx, rules, state, o)
    local options = {}
    local list = groups(rules)
    if not Utils.indexOf(list, state.group) then state.group = list[1] end
    for _, g in ipairs(list) do options[#options + 1] = { g, g } end
    local nodes = { ctx:choice(options, state.group, function(g) state.group, state.entry = g, nil end, { size = #list > 8 and 13 or nil }) }
    if state.group == "Notes" then
        nodes[2] = Kit.text("Rules the tracker has no number for: write or paste them here. They are saved with the rules.", { size = 14, color = Kit.COLOR.muted })
        nodes[3] = o.readOnly and Kit.card({ Kit.text(rules.notes ~= "" and rules.notes or "No notes.", { top = true, size = 14, h = 400 }) })
            or Kit.row({ ctx:input("notes", { form = rules, multiline = true, limit = Ruleset.NOTES_LIMIT, size = 14, placeholder = "Rules text, matchups, prizes..." }) }, { h = 400 })
        return nodes
    end
    local body = state.group == "Lists" and listEditor(ctx, rules, state, o.changed or function() end, o.readOnly)
        or fields(ctx, rules, state.group, o.setField, o.readOnly)
    for _, n in ipairs(body) do nodes[#nodes + 1] = n end
    if state.group == "Campaign" then
        local m = rules.map
        nodes[#nodes + 1] = Kit.row({ Kit.text("Campaign map"),
            ctx:choice({ { true, "On" }, { false, "Off" } }, m.enabled, function(v) Map.configure(rules, v, m.width, m.height) end, { w = 190, disabled = o.readOnly }) },
            { h = 38, pad = "12 8 2 2", color = Kit.COLOR.card })
        if m.enabled then
            nodes[#nodes + 1] = Kit.row({ Kit.text("Map size"),
                Kit.text("Columns", { w = 70, align = "Right", color = Kit.COLOR.muted }),
                ctx:stepper(m.width, function(d) Map.configure(rules, true, rules.map.width + d, rules.map.height) end, { min = 3, max = 10, w = 130, disabled = o.readOnly }),
                Kit.text("Rows", { w = 50, align = "Right", color = Kit.COLOR.muted }),
                ctx:stepper(m.height, function(d) Map.configure(rules, true, rules.map.width, rules.map.height + d) end, { min = 3, max = 9, w = 130, disabled = o.readOnly }),
            }, { h = 38, pad = "12 8 2 2", color = Kit.COLOR.card })
        end
    end
    return nodes
end

return RulesEditor
