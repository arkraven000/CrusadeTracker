--[[ Presses every different button on every screen, each time from a fresh copy
of a busy campaign, and checks that nothing errors or breaks the campaign.
Usage: lua5.1 tests/crawl.lua "Menu entry" [dominatus | phases]   (scripts/test.js runs all of them at once) ]]
package.path = "./?.lua;" .. package.path
local Mock = require("tests/harness/tts_mock")
local Driver = require("tests/harness/driver")
local Scenario = require("tests/harness/scenario")
local start = assert(arg[1], "menu entry required")
local MAX_DEPTH = 5

Mock.seat(Scenario.seats)
Driver.boot()
if arg[2] == "dominatus" then Scenario.dominatus() elseif arg[2] == "phases" then Scenario.build(8, "playon1") else Scenario.build(8) end
local state, sharedTabs = onSave(), nil
do
    local V = require("src/persistence/Vault")
    V.export() V.backup() V.prepareImportTab()
    sharedTabs = Mock.copy(Mock.tabs)
end
-- Reloading modules for each press is slow and tests nothing new: boot once and swap the campaign.
local Store, App, Validator = require("src/core/Store"), require("src/ui/App"), require("src/crusade/Validator")

local function strip(text) return text:sub(1, #"√ ") == "√ " and text:sub(#"√ " + 1) or text end
local function replay(path)
    Mock.tabs = Mock.copy(sharedTabs)
    Mock.logs = {}
    Store.load(state)
    App.views = {}
    math.randomseed(3)
    Driver.menu("White", start)
    for _, t in ipairs(path) do Driver.click("White", t[1], t[2]) end
end

local menu = { Dashboard = 1, Forces = 1, ["Record battle"] = 1, Battles = 1, Map = 1, Campaign = 1, Requisitions = 1, Cards = 1, Statistics = 1, Log = 1, Rules = 1, Settings = 1, Move = 1, Close = 1 }
local seen, queue, presses, screens = {}, { {} }, 0, 0
while #queue > 0 do
    local path = table.remove(queue, 1)
    replay(path)
    screens = screens + 1
    local counts, buttons = {}, Driver.buttons("White")
    local title = Driver.screen("White"):match("\n([^\n]*)\nMove\n") or "?"
    for _, b in ipairs(buttons) do
        local label = strip(b.text)
        counts[label] = (counts[label] or 0) + 1
        local nth = counts[label]
        -- One of each kind per screen: "Hex 3,4" and "Hex 5,1" do the same thing.
        local key = title:gsub("%d", "") .. "|" .. label:gsub("%d+", "#") .. "|" .. math.min(nth, 2)
        if b.id ~= "ctLauncher" and not (menu[label] and #path > 0) and not seen[key] then
            seen[key] = true
            presses = presses + 1
            replay(path)
            Driver.click("White", label, nth)
            local trail = { start }
            for _, t in ipairs(path) do trail[#trail + 1] = t[1] end
            trail[#trail + 1] = label
            local where = table.concat(trail, " > ")
            if #Mock.logs > 0 then error(where .. ": " .. table.concat(Mock.logs, "\n"), 0) end
            if Driver.has("White", "could not be drawn") then error(where .. ": screen failed", 0) end
            local saved = onSave()
            if Store.campaign then assert(Store.decode(saved), where .. ": saved state is unreadable") end
            -- Tightening a rule can legitimately put existing units outside it.
            if Store.campaign and start ~= "Rules" then
                local issues = Validator.check()
                if #issues > 0 then error(where .. ": " .. issues[1], 0) end
            end
            if #path < MAX_DEPTH and not menu[label] then
                local longer = {}
                for i, t in ipairs(path) do longer[i] = t end
                longer[#longer + 1] = { label, nth }
                queue[#queue + 1] = longer
            end
        end
    end
end
Mock.print(string.format("%-14s %4d buttons pressed on %4d screens", (arg[2] and arg[2] .. ": " or "") .. start, presses, screens))
