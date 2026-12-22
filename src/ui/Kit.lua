--[[
CRUSADE CAMPAIGN TRACKER - UI kit
Builders for TTS XML UI tables. Everything the UI draws goes through here so the
engine's layout rules are handled in one place:
  * width/height are ignored inside layouts, so sizes are preferred*/flexible*.
  * preferredWidth is always set, or columns would shift with their text.
  * colours are #RRGGBB(AA); rgba() channels are 0-1 and easy to get wrong.
  * alignment is always explicit (Text defaults to centre, Button to upper left).
]]

local Library = require("src/rules/Library")

local Kit = {}

Kit.COLOR = {
    window = "#12151BF7", nav = "#0C0E13FF", card = "#1D222CFF", cardAlt = "#242B37FF", line = "#39414FFF",
    text = "#E9E6DF", muted = "#A9AFBA", gold = "#E0B85A", good = "#7CCB7F", bad = "#F08A7E", info = "#8CBBE8",
}

local BUTTONS = {
    normal  = { "#323A48|#465166|#262D38|#20252E99", "#F0EEE8" },
    primary = { "#C79A3A|#E0B85A|#A17B2B|#4A422C99", "#17130A" },
    good    = { "#2F6B3B|#3D8A4D|#24522D|#25352999", "#FFFFFF" },
    danger  = { "#7A2E2A|#9C3D37|#5E221F|#3A272699", "#FFFFFF" },
    active  = { "#5A4A22|#6E5B2B|#453819|#45381999", "#FFE3A0" },
    nav     = { "#0C0E13|#242B37|#1D222C|#0C0E13", "#C9CDD5" },
    link    = { "#1D222C|#323A48|#262D38|#1D222C", "#E9E6DF" },
}

--- Make user text safe for the XML parser and for TTS rich text
-- @param s any Text
-- @return string
function Kit.safe(s)
    s = tostring(s == nil and "" or s):gsub("&", "＆"):gsub("<", "‹"):gsub(">", "›")
    s = s:gsub('^"', "“"):gsub('([%s%(])"', "%1“"):gsub('"', "”")
    return (s:gsub("[%z\1-\31]", " "))
end

--- Turn the lookalikes from Kit.safe back into what was typed
function Kit.restore(s)
    return (tostring(s or ""):gsub("＆", "&"):gsub("‹", "<"):gsub("›", ">"):gsub("“", '"'):gsub("”", '"'))
end

-- TTS runs MoonSharp, where strings may count characters instead of bytes.
local CHARACTERS = #"é" == 1

--- Shorten text to a number of characters, without splitting a UTF-8 character
function Kit.clip(s, max)
    s = tostring(s or "")
    local count, i = 0, 1
    while i <= #s do
        count = count + 1
        if count > max then return s:sub(1, i - 1):gsub("%s+$", "") .. "…" end
        local b = s:byte(i)
        i = i + ((CHARACTERS or b < 0x80) and 1 or b < 0xE0 and 2 or b < 0xF0 and 3 or 4)
    end
    return s
end

-- Size an element for its place in a row (w = fixed px, flex = share of the
-- space left) and in a column (h = fixed px).
local function sized(attributes, o)
    if o.w then
        attributes.minWidth, attributes.preferredWidth, attributes.flexibleWidth = o.w, o.w, 0
    else
        attributes.minWidth, attributes.preferredWidth, attributes.flexibleWidth = 0, 0, o.flex or 1
    end
    if o.h then
        attributes.minHeight, attributes.preferredHeight, attributes.flexibleHeight = o.h, o.h, 0
    end
    return attributes
end

--- Text. o: size, color, bold, italic, align ("Left"|"Center"|"Right"), top, h, w, flex
function Kit.text(s, o)
    o = o or {}
    local size = o.size or 15
    return { tag = "Text", attributes = sized({
        text = Kit.safe(s), fontSize = size, color = o.color or Kit.COLOR.text,
        fontStyle = o.bold and "Bold" or o.italic and "Italic" or "Normal",
        alignment = (o.top and "Upper" or "Middle") .. (o.align or "Left"),
        horizontalOverflow = "Wrap", verticalOverflow = "Truncate", raycastTarget = "false",
    }, { w = o.w, flex = o.flex, h = o.h or (not o.top and math.floor(size * 1.5)) or nil }) }
end

--- Section heading
function Kit.heading(s, o)
    o = o or {}
    o.size, o.bold, o.color = o.size or 17, true, o.color or Kit.COLOR.gold
    return Kit.text(s, o)
end

--- Horizontal row. o: h (required for predictable height), spacing, pad, color
function Kit.row(children, o)
    o = o or {}
    -- A child's own minimum would push it out of a shorter row.
    local _, _, top, bottom = (o.pad or "0 0 0 0"):match("(%d+) (%d+) (%d+) (%d+)")
    local inner = (o.h or 34) - top - bottom
    for _, child in ipairs(children) do
        local a = child.attributes
        if a.minHeight and a.minHeight > inner then a.minHeight, a.preferredHeight = inner, inner end
    end
    return { tag = "HorizontalLayout", children = children, attributes = sized({
        spacing = o.spacing or 6, padding = o.pad or "0 0 0 0", color = o.color,
        childForceExpandWidth = "false", childForceExpandHeight = "true", childAlignment = "MiddleLeft",
    }, { w = o.w, flex = o.flex, h = o.h or 34 }) }
end

--- Vertical column. o: h, w, flex, spacing, pad, color, fill (take spare height)
function Kit.column(children, o)
    o = o or {}
    local node = { tag = "VerticalLayout", children = children, attributes = sized({
        spacing = o.spacing or 6, padding = o.pad or "0 0 0 0", color = o.color,
        childForceExpandWidth = "true", childForceExpandHeight = "false", childAlignment = "UpperLeft",
    }, o) }
    if o.fill then node.attributes.flexibleHeight = 1 end
    return node
end

--- Card: a column on a panel colour
function Kit.card(children, o)
    o = o or {}
    o.color, o.pad = o.color or Kit.COLOR.card, o.pad or "12 12 8 8"
    return Kit.column(children, o)
end

--- Empty element that soaks up spare space (o.w / o.h for a fixed gap)
function Kit.space(o)
    o = o or {}
    local node = { tag = "Panel", attributes = sized({ raycastTarget = "false" }, o) }
    if not o.h then node.attributes.flexibleHeight = 1 end
    return node
end

--- Flat block of colour, used for seat colours and bars
function Kit.swatch(color, o)
    o = o or {}
    return { tag = "Panel", attributes = sized({ color = color, raycastTarget = "false" }, o) }
end

--- Horizontal bar showing value / max
function Kit.bar(value, max, o)
    o = o or {}
    local fraction = max > 0 and math.max(0, math.min(1, value / max)) or 0
    return Kit.row({
        Kit.swatch(o.color or Kit.COLOR.gold, { flex = math.max(0.0001, fraction) }),
        Kit.swatch(Kit.COLOR.line, { flex = math.max(0.0001, 1 - fraction) }),
    }, { h = o.h or 8, spacing = 0, w = o.w, flex = o.flex })
end

--- Button node. The App assigns id and onClick. o: style, w, flex, h, size, bold, disabled, colors, textColor, align
function Kit.button(label, o)
    o = o or {}
    local style = BUTTONS[o.style or "normal"]
    return { tag = "Button", attributes = sized({
        text = Kit.safe(label), fontSize = o.size or 15, fontStyle = o.bold and "Bold" or "Normal",
        colors = o.colors or style[1], textColor = o.disabled and "#8A909B" or o.textColor or style[2],
        textAlignment = "Middle" .. (o.align or "Center"), padding = o.align == "Left" and "10 6 0 0" or "2 2 0 0",
        interactable = o.disabled and "false" or "true",
    }, { w = o.w, flex = o.flex, h = o.h or 34 }) }
end

--- Text input node. The App assigns id and handler. o: placeholder, w, flex, h, limit, number, multiline, size
function Kit.input(value, o)
    o = o or {}
    return { tag = "InputField", attributes = sized({
        text = Kit.safe(value), placeholder = o.placeholder and Kit.safe(o.placeholder) or " ",
        fontSize = o.size or 15, colors = "#0B0D12|#141821|#141821|#0B0D1299", textColor = "#FFFFFF",
        caretColor = "#FFFFFF", characterLimit = o.limit or 60, alignment = o.multiline and "UpperLeft" or "MiddleLeft",
        lineType = o.multiline and "MultiLineNewLine" or "SingleLine",
        characterValidation = o.number and "Integer" or "None", outline = Kit.COLOR.line,
    }, { w = o.w, flex = o.flex, h = o.h or 34 }) }
end

--- Readable text colour for a coloured background
-- @param hex string "#RRGGBB"
-- @return string "#RRGGBB"
function Kit.onColor(hex)
    local function channel(i)
        local v = tonumber(hex:sub(i, i + 1), 16) / 255
        return v <= 0.03928 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4
    end
    local light = 0.2126 * channel(2) + 0.7152 * channel(4) + 0.0722 * channel(6)
    return light > 0.18 and "#000000" or "#FFFFFF"
end

--- "1 unit" / "3 units"
function Kit.count(n, singular, plural) return n .. " " .. (n == 1 and singular or plural or singular .. "s") end

--- Seat colour chip followed by a name
function Kit.seat(player, o)
    o = o or {}
    return Kit.row({
        Kit.column({ Kit.space(), Kit.swatch(Library.colorHex(player.color), { h = 14 }), Kit.space() }, { w = 14, spacing = 0 }),
        Kit.text(o.text or player.name, { bold = true, size = o.size, color = o.color }),
    }, { h = o.h or 28, w = o.w, flex = o.flex, spacing = 8 })
end

--- Table header row. columns: { { "Name", w or nil, align } }
function Kit.header(columns)
    local cells = {}
    for _, c in ipairs(columns) do cells[#cells + 1] = Kit.text(c[1], { w = c[2], align = c[3], size = 13, color = Kit.COLOR.muted }) end
    return Kit.row(cells, { h = 20 })
end

return Kit
