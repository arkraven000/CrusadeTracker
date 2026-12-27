--[[
CRUSADE CAMPAIGN TRACKER - UI application
One window per seat, each with its own screen, so players can use the tracker at
the same time without moving each other around.

There is a single render path: screens return a table built from the campaign,
and the App sends the whole tree once per frame at most. setXmlTable applies on a
later frame and reads are stale until UI.loading clears, so nothing else in the
mod may touch UI.*. Elements belonging to the host table are preserved.
]]

local Kit = require("src/ui/Kit")
local Store = require("src/core/Store")
local Campaign = require("src/crusade/Campaign")
local Battle = require("src/crusade/Battle")
local Dominatus = require("src/crusade/Dominatus")
local Ruleset = require("src/rules/Ruleset")

local App = { screens = {}, views = {}, clicks = {}, inputs = {}, prefix = "" }

local ROOT = "crusadeTrackerRoot"
local WIDTH, HEIGHT = 940, 790
local pending = false
local removed = false
local typing = {} -- seat colour -> Time.time of the last keystroke

local NAV = {
    { "dashboard", "Dashboard" }, { "forces", "Forces" }, { "battle", "Record battle" }, { "history", "Battles" },
    { "map", "Map" }, { "campaign", "Campaign" }, { "requisitions", "Requisitions", mode = "crusade" }, { "cards", "Cards", mode = "dominatus" }, { "stats", "Statistics" },
    { "log", "Log" }, { "rules", "Rules" }, { "settings", "Settings" },
}

--- Register a screen
-- @param name string Screen name
-- @param screen table { title = string|function(ctx), build = function(ctx) -> array of nodes, public = usable without a campaign }
function App.register(name, screen) App.screens[name] = screen end

--- Is this seat allowed to run the campaign (host or promoted)?
function App.isOrganiser(color)
    local p = Player[color]
    return p ~= nil and (p.host or p.admin or p.promoted) and true or false
end

-- What this seat may do right now. Buttons and questions remember it, so one
-- drawn before the host locked the campaign, demoted the player or gave their
-- force to someone else does nothing.
local function rights(color)
    local c = Store.campaign
    local locked = c and c.settings.locked
    local seat = Player[color]
    local own = locked and Campaign.playerForSeat(color, seat and seat.steam_id or nil)
    return (locked and "locked" or "open") .. (App.isOrganiser(color) and "+" or "") .. (own and own.id or "")
end

-- Context handed to screens -------------------------------------------------------

local Context = {}
Context.__index = Context

--- Clickable button. fn runs on click; the window redraws afterwards.
-- Until then the window ignores further clicks, so a double click cannot buy or
-- save twice. o.again = true allows quick repeats (counters).
function Context:button(label, fn, o)
    local node = Kit.button(label, o)
    self.sig[#self.sig + 1] = node.attributes.text .. node.attributes.interactable
    if not (o and o.disabled) then self.buttons[#self.buttons + 1] = { node = node, fn = fn, again = o and o.again } end
    return node
end

--- Text input bound to form[key]
-- o.parse(text) turns what was typed into the stored value; o.redraw updates the
-- window once the player has finished typing.
function Context:input(key, o)
    o = o or {}
    local form = o.form or self.form
    local node = Kit.input(form[key], o)
    -- A cleared form gets new ids, so a late event from the old field cannot refill it.
    local v = self.view
    if v.boundForm ~= v.form then v.boundForm, v.formSerial = v.form, (v.formSerial or 0) + 1 end
    local id = "ctIn_" .. self.color .. "_" .. v.formSerial .. "_" .. (self.view.screen .. "_" .. (o.id or key)):gsub("[^%w]", "_") -- ids and keys are ours, so ASCII
    local shown = node.attributes.text
    node.attributes.id = id
    node.attributes.onValueChanged = App.prefix .. "crusadeTrackerInput"
    node.attributes.onEndEdit = App.prefix .. "crusadeTrackerInput"
    App.inputs[id] = { color = self.color, fn = function(value)
        -- TTS also reports a field nobody edited; what it shows is not quite what was typed (Kit.safe).
        -- It may also report line breaks as spaces.
        if shown and (value == shown or Kit.safe(value) == Kit.safe(shown)) then return end
        shown = nil
        form[key] = Kit.restore(value)
        if o.parse then form[key] = o.parse(form[key]) end
        return o.redraw
    end }
    return node
end

--- [-] value [+] control
function Context:stepper(value, change, o)
    o = o or {}
    local step, size = o.step or 1, o.bw or 34
    return Kit.row({
        self:button("-", function() change(-step) end, { again = true, w = size, h = o.h, disabled = o.disabled or (o.min and value <= o.min) }),
        Kit.text(o.text or value, { align = "Center", bold = true, w = o.vw, h = o.h }),
        self:button("+", function() change(step) end, { again = true, w = size, h = o.h, disabled = o.disabled or (o.max and value >= o.max) }),
    }, { h = o.h or 34, w = o.w, flex = o.flex, spacing = 2 })
end

--- Row of mutually exclusive choices. options: array of { value, label }
function Context:choice(options, current, pick, o)
    o = o or {}
    local cells = {}
    for _, opt in ipairs(options) do
        cells[#cells + 1] = self:button(opt[2], function() pick(opt[1]) end,
            { style = opt[1] == current and "active" or "normal", bold = opt[1] == current, size = o.size, h = o.h, w = o.bw, disabled = o.disabled })
    end
    if o.bw then cells[#cells + 1] = Kit.space() end
    return Kit.row(cells, { h = o.h or 34, spacing = o.spacing or 4, w = o.w, flex = o.flex })
end

--- On/off button
function Context:check(label, on, fn, o)
    o = o or {}
    o.style, o.align = on and "active" or "normal", o.align or "Center"
    return self:button((on and "√ " or "") .. label, fn, o)
end

--- One page of a list plus its pager row
-- @return table, table Items on this page, pager node (nil when one page)
function Context:page(list, perPage, key)
    key = key or "page"
    local pages = math.max(1, math.ceil(#list / perPage))
    local page = math.min(self.view.pages[key] or 1, pages)
    self.view.pages[key] = page
    local items = {}
    for i = (page - 1) * perPage + 1, math.min(#list, page * perPage) do items[#items + 1] = list[i] end
    if pages == 1 then return items, nil end
    return items, Kit.row({
        self:button("‹ Page", function() self.view.pages[key] = page - 1 end, { w = 90, disabled = page == 1 }),
        Kit.text("Page " .. page .. " of " .. pages, { align = "Center", color = Kit.COLOR.muted }),
        self:button("Page ›", function() self.view.pages[key] = page + 1 end, { w = 90, disabled = page == pages }),
    }, { h = 34 })
end

--- Row of player buttons to pick whose force is shown
function Context:playerTabs(current, pick)
    local cells = {}
    local players = Campaign.players()
    for _, p in ipairs(players) do
        cells[#cells + 1] = self:button(Kit.clip(p.name, #players > 6 and 8 or 14), function() pick(p.id) end,
            { style = p.id == current and "active" or "normal", bold = p.id == current, size = #players > 6 and 12 or 14 })
    end
    return Kit.row(cells, { h = 34, spacing = 4 })
end

--- The player whose force this window shows: remembered, else the viewer's own
function Context:selectedPlayer()
    local c = Store.campaign
    local id = self.view.playerId
    if id and c.players[id] then return c.players[id] end
    local seat = Player[self.color]
    local own = Campaign.playerForSeat(self.color, seat and seat.steam_id or nil)
    return own or Campaign.players()[1]
end

--- Units with a rank-up honour to pick, the viewer's own first
function Context:waiting()
    local seat, own, rest = Player[self.color], {}, {}
    local me = Campaign.playerForSeat(self.color, seat and seat.steam_id or nil)
    for _, u in ipairs(Campaign.unitsAwaitingHonours()) do
        local list = me and u.ownerId == me.id and own or rest
        list[#list + 1] = u
    end
    for _, u in ipairs(rest) do own[#own + 1] = u end
    return own
end

--- Open a screen (clears the form)
function Context:go(screen, params) App.show(self.color, screen, params) end

--- Return to the previous screen
function Context:back()
    local last = table.remove(self.view.stack)
    if last then
        self.view.screen, self.view.params, self.view.form = last.screen, last.params, last.form
    else
        self.view.screen, self.view.params, self.view.form = "dashboard", {}, {}
    end
end

--- Show a message in this window
function Context:notify(text, good)
    if text then self.view.notice = { text = text, good = good } end
end

--- Report a service call: returns ok so callers can branch on it
function Context:report(ok, message, success)
    if ok then self:notify(success or (type(message) == "string" and message) or nil, true) else self:notify(message, false) end
    return ok
end

--- Ask before doing something that cannot be taken back
-- @param other table|nil A second way to go on: { label, fn }
function Context:confirm(question, label, fn, other)
    self.view.confirm = { text = question, label = label, fn = fn, other = other, rights = rights(self.color) }
end

-- The battle a player is entering is kept in the campaign, so it survives a
-- reload. It belongs to the person: the next one in that seat does not see it.
local function draftKey(color)
    local seat = Player[color]
    local id = seat and seat.steam_id
    if not id or id == "" then return color end
    local drafts, own = Store.campaign.drafts, id .. "@" .. color
    if not drafts[own] then
        for key, draft in pairs(drafts) do
            local owner, from = key:match("^(.-)@(.+)$")
            -- Follow a player who changed seats. In hotseat every seat has the same id.
            local moved = owner == id and not (Player[from].seated and Player[from].steam_id == id)
            if moved or key == color then
                drafts[own], drafts[key] = draft, nil
                break
            end
        end
    end
    return own
end

--- The battle this player is entering
-- @return table|nil Draft
function Context:draft() return Store.campaign.drafts[draftKey(self.color)] end

--- Replace it (nil when done)
function Context:setDraft(draft)
    Store.campaign.drafts[draftKey(self.color)] = draft
    Store.touch()
end

--- Start entering a battle, asking first if another one is half entered
-- @param ids table Player ids
-- @param hex string|nil Hex fought over
function Context:startBattle(ids, hex)
    local function begin()
        self:setDraft(Battle.newDraft(ids, hex))
        self:go("battle")
    end
    if not Battle.isStarted(self:draft()) then return begin() end
    self:confirm("You are still entering another battle. Throw that one away?", "Start this one", begin,
        { "Continue the other", function() self:go("battle") end })
end

--- May this seat change this player's force?
function Context:canEdit(playerId)
    local c = Store.campaign
    if not c.settings.locked or App.isOrganiser(self.color) then return true end
    local seat = Player[self.color]
    local own = Campaign.playerForSeat(self.color, seat and seat.steam_id or nil)
    return own ~= nil and own.id == playerId
end

--- May this seat change campaign-wide things?
function Context:canOrganise()
    return not Store.campaign or not Store.campaign.settings.locked or App.isOrganiser(self.color)
end

-- Windows ---------------------------------------------------------------------------

local function steamIdAt(color)
    local seat = Player[color]
    return seat and seat.seated and seat.steam_id or nil
end

local function view(color)
    if not App.views[color] then
        App.views[color] = { steamId = steamIdAt(color), open = false, screen = "dashboard", params = {}, form = {}, stack = {}, pages = {}, dock = "MiddleCenter", serial = 0 }
    end
    return App.views[color]
end

--- Show a screen in a seat's window
function App.show(color, screen, params)
    local v = view(color)
    if v.open and v.screen ~= screen and App.screens[v.screen] then
        table.insert(v.stack, { screen = v.screen, params = v.params, form = v.form })
        if #v.stack > 12 then table.remove(v.stack, 1) end
    end
    v.open, v.screen, v.params, v.form, v.pages, v.confirm = true, screen, params or {}, {}, {}, nil
    App.requestRender()
end

--- Open or close a seat's window
function App.toggle(color)
    if color == "Grey" then
        -- Every spectator is Grey, so they would all share one window.
        broadcastToColor("Take a seat to use the Crusade Tracker.", "Grey", { 1, 0.85, 0.5 })
        return
    end
    -- A window belongs to the person who opened it, not to whoever sits there next.
    if App.views[color] and App.views[color].steamId ~= steamIdAt(color) then App.views[color] = nil end
    local v = view(color)
    v.open = not v.open
    App.requestRender(color)
end

--- Chat command: like the tab, but if another script has wiped the screen it
--- draws the tracker again instead of "closing" a window nobody can see.
function App.summon(color)
    if color ~= "Grey" and not UI.loading and not UI.getAttribute(ROOT, "id") then view(color).open = false end
    App.toggle(color)
end

--- Run something only once a backup is safely in the notebook, or on the
--- player's say-so when it could not be written.
function Context:afterBackup(written, fn)
    if written then return fn() end
    self:confirm("The backup could not be written to the notebook, so this could not be reversed. Continue anyway?", "Continue anyway", fn)
end

--- Return every window to a valid screen after the campaign is swapped
function App.resetViews()
    for _, v in pairs(App.views) do
        v.rules = nil
        v.screen, v.params, v.form, v.stack, v.pages, v.confirm, v.playerId = "dashboard", {}, {}, {}, {}, nil, nil
    end
    App.requestRender()
end

local function currentScreen(v)
    local screen = App.screens[v.screen]
    if not Store.campaign and not (screen and screen.public) then return App.screens.welcome, "welcome" end
    return screen or App.screens.dashboard, v.screen
end

-- Screens with `edits` change one force. Checked on every redraw, because the
-- campaign can be locked while such a screen is open.
local function locked(ctx, screen)
    if not screen.edits or not Store.campaign then return false end
    local unit = Store.campaign.units[ctx.params.unitId or ""]
    local owner = unit and unit.ownerId or ctx.params.playerId
    if owner then return not ctx:canEdit(owner) end
    return not ctx:canOrganise()
end

local function buildWindow(color, v)
    local ctx = setmetatable({ color = color, view = v, form = v.form, params = v.params, buttons = {}, sig = {} }, Context)
    local screen, name = currentScreen(v)
    local ok, body = nil
    if locked(ctx, screen) then
        ok, body = true, { Kit.text("The campaign is locked, so you can only change your own force.", { h = 30 }) }
    else
        ok, body = pcall(screen.build, ctx)
    end
    if not ok then
        log("Crusade Tracker: " .. name .. " screen failed: " .. tostring(body))
        ctx.buttons = {}
        body = { Kit.text("This screen could not be drawn.", { bold = true, color = Kit.COLOR.bad }),
                 Kit.text(Kit.clip(body, 300), { top = true, h = 90, color = Kit.COLOR.muted }),
                 ctx:button("Back to the dashboard", function() v.stack = {} ctx:back() end, { w = 220 }) }
    end
    local title = type(screen.title) == "function" and screen.title(ctx) or screen.title

    local header = Kit.row({
        #v.stack > 0 and ctx:button("< Back", function() if not (screen.back and screen.back(ctx)) then ctx:back() end end, { w = 80, h = 32 }) or Kit.space({ w = 4 }),
        Kit.text(title, { size = 21, bold = true, color = Kit.COLOR.gold }),
        ctx:button("Move", function()
            v.dock = ({ MiddleCenter = "MiddleRight", MiddleRight = "MiddleLeft", MiddleLeft = "MiddleCenter" })[v.dock]
        end, { w = 64, h = 32, size = 13 }),
        ctx:button("Close", function() v.open = false end, { w = 64, h = 32, size = 13 }),
    }, { h = 48, pad = "12 10 8 8", color = Kit.COLOR.nav, spacing = 8 })

    local columns = {}
    if Store.campaign and not screen.wide then
        local links = {}
        for _, item in ipairs(NAV) do
            if (item[1] ~= "map" or Store.campaign.ruleset.map.enabled) and Ruleset.applies(item, Store.campaign.ruleset.mode) then
                local here = item[1] == name or screen.section == item[1]
                links[#links + 1] = ctx:button(item[2], function()
                    v.stack = {}
                    App.show(color, item[1])
                    v.stack = {}
                end, { style = here and "active" or "nav", bold = here, align = "Left", h = 38 })
            end
        end
        columns[1] = Kit.column(links, { w = 150, spacing = 2, pad = "8 8 10 10", color = Kit.COLOR.nav })
    end
    if v.confirm and v.confirm.rights ~= rights(color) then v.confirm = nil end
    if v.confirm then
        local ask = v.confirm
        local other = ask.other
        body = { Kit.space({ h = 160 }), Kit.card({
            Kit.text(ask.text, { size = 17, h = 100, align = "Center" }),
            Kit.row({ Kit.space(), ctx:button("Cancel", function() v.confirm = nil end, { w = 150 }),
                other and ctx:button(other[1], function() v.confirm = nil other[2]() end, { w = 200, bold = true }) or Kit.space({ w = 1 }),
                ctx:button(ask.label, function() v.confirm = nil ask.fn() end, { w = 200, style = "danger", bold = true }), Kit.space() }, { h = 38 }),
        }, { h = 180 }) }
    end
    columns[#columns + 1] = Kit.column(body, { pad = "16 16 12 6", spacing = 8 })

    local parts = { header, Kit.row(columns, { h = HEIGHT - 48 - 32, spacing = 0 }) }
    local notice = v.notice
    parts[#parts + 1] = Kit.row({ Kit.text(notice and notice.text or "", {
        size = 14, bold = true, color = notice and (notice.good and Kit.COLOR.good or Kit.COLOR.bad) or Kit.COLOR.muted }) },
        { h = 32, pad = "16 16 0 0", color = Kit.COLOR.nav })

    -- Keep button ids while the window's content is unchanged, so another
    -- player's action does not invalidate a click already on its way. Change them
    -- when it does change, so a late click can never hit a different button.
    -- Rows can have the same buttons, so what the rows say counts too, apart from
    -- plain figures. Counters keep working under their old id for one more redraw
    -- (see App.build): what they change is fixed, and quick clicks must all count.
    local function say(node)
        local text = node.tag == "Text" and node.attributes.text
        if text and not text:match("^[%+%-]?%d+$") then ctx.sig[#ctx.sig + 1] = text end
        for _, child in ipairs(node.children or {}) do say(child) end
    end
    for _, node in ipairs(columns) do say(node) end
    local signature = name .. table.concat(ctx.sig, "|")
    if signature ~= v.signature then v.serial, v.signature = v.serial + 1, signature end
    for i, b in ipairs(ctx.buttons) do
        local id = "ctBtn_" .. color .. "_" .. v.serial .. "_" .. i
        b.node.attributes.id = id
        b.node.attributes.onClick = App.prefix .. "crusadeTrackerClick"
        App.clicks[id] = { color = color, fn = b.fn, again = b.again, rights = rights(color), steamId = v.steamId, screen = name }
    end
    return { tag = "VerticalLayout", children = parts, attributes = {
        id = "ctWindow_" .. color, visibility = color, width = WIDTH, height = HEIGHT, rectAlignment = v.dock,
        offsetXY = v.dock == "MiddleRight" and "-60 0" or v.dock == "MiddleLeft" and "10 0" or "0 0",
        color = Kit.COLOR.window, spacing = 0, outline = Kit.COLOR.gold, outlineSize = "1 -1",
        childForceExpandWidth = "true", childForceExpandHeight = "false" } }
end

--- Build the complete UI tree
function App.build()
    local before = App.clicks
    App.clicks, App.inputs = {}, {}
    if App.locate then App.prefix = App.locate() end
    for color, v in pairs(App.views) do
        if v.steamId ~= steamIdAt(color) then App.views[color] = nil end -- they left the seat
    end
    local children = {}
    local waiting = Store.campaign and #Campaign.unitsAwaitingHonours() + #Dominatus.waiting() or 0
    children[1] = { tag = "Button", attributes = {
        id = "ctLauncher", onClick = App.prefix .. "crusadeTrackerLauncher", rectAlignment = "MiddleRight", offsetXY = "-6 0",
        width = 46, height = 150, text = "C\nR\nU\nS\nA\nD\nE" .. (waiting > 0 and "\n•" or ""), fontSize = 14, fontStyle = "Bold",
        colors = "#C79A3A|#E0B85A|#A17B2B|#4A422C", textColor = "#17130A", textAlignment = "MiddleCenter",
        tooltip = "Crusade Tracker", tooltipPosition = "Left" } }
    for color, v in pairs(App.views) do
        if v.open then children[#children + 1] = buildWindow(color, v) end
    end
    for id, a in pairs(before) do
        local v = App.views[a.color]
        if a.again and not a.old and not App.clicks[id] and v and v.open and v.screen == a.screen and not v.confirm then
            a.old = true
            App.clicks[id] = a
        end
    end
    return { tag = "Panel", attributes = { id = ROOT, raycastTarget = "false" }, children = children }
end

-- Everything on screen that is not ours, so other mods keep their UI. While TTS
-- is still applying an update it reports the old UI, so use the last good copy.
local lastHost = nil
local function hostTree()
    if UI.loading and lastHost then return lastHost end
    local tree = {}
    for _, node in ipairs(UI.getXmlTable() or {}) do
        if not (node.attributes and node.attributes.id == ROOT) then tree[#tree + 1] = node end
    end
    lastHost = tree
    return tree
end

-- tries: a host image that never loads could keep UI.loading set for ever, so
-- stop waiting after about five seconds.
local function flush(tries)
    tries = tries or 0
    if UI.loading and tries < 150 then
        Wait.frames(function() flush(tries + 1) end, 2)
        return
    end
    pending = false
    if removed then return end
    local tree = { unpack(hostTree()) }
    tree[#tree + 1] = App.build()
    UI.setXmlTable(tree)
    if App.afterRender then App.afterRender() end
end

--- Redraw soon; any number of requests in a frame cost one update.
-- Replacing the UI drops keyboard focus, so while another seat is typing the
-- update waits for a short pause (at most a second and a half).
-- @param color string|nil Seat the update is for
function App.requestRender(color)
    if pending then return end
    pending = true
    local started = Time.time
    local function attempt()
        local now = Time.time
        for seat, at in pairs(typing) do
            if seat ~= color and now - at < 0.7 and now - started < 1.5 then
                Wait.frames(attempt, 15)
                return
            end
        end
        flush()
    end
    Wait.frames(attempt, 1)
end

--- Take the tracker's UI off the screen (its object was deleted)
function App.remove()
    removed = true
    UI.setXmlTable(hostTree())
end

-- Entry points called by the XML -----------------------------------------------------

--- Button click from the XML UI
function App.onClick(player, id)
    local action = App.clicks[id]
    if not action or action.color ~= player.color then return end
    if action.steamId ~= steamIdAt(player.color) then return App.requestRender(player.color) end -- drawn for whoever sat here before
    local v = view(player.color)
    v.notice = nil
    if action.rights ~= rights(player.color) then
        v.notice = { text = "What you may change has just changed. Try again.", good = false }
        App.requestRender(player.color)
        return
    end
    if not action.again then
        for other, a in pairs(App.clicks) do
            if a.color == player.color then App.clicks[other] = nil end
        end
    end
    local ok, err = pcall(action.fn)
    if not ok then
        log("Crusade Tracker: action failed: " .. tostring(err))
        v.notice = { text = "Something went wrong; nothing more was changed. Details are in the log.", good = false }
    end
    typing[player.color] = nil
    Store.touch()
    App.requestRender(player.color)
end

--- Typed text from the XML UI. Stored only: redrawing here would steal focus.
function App.onInput(player, value, id)
    local input = App.inputs[id]
    if input and input.color == player.color then
        typing[player.color] = Time.time
        local redraw = input.fn(value)
        Store.touch() -- battle drafts live in the campaign
        if redraw then
            -- Not at once: a redraw takes the keyboard away. Not at all if they typed on.
            local at = typing[player.color]
            Wait.time(function() if typing[player.color] == at and App.inputs[id] == input then App.requestRender(player.color) end end, 1.2)
        end
    end
end

--- Launcher button
function App.onLauncher(player)
    App.toggle(player.color)
end

return App
