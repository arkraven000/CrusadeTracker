# CLAUDE.md

CrusadeTracker is a Tabletop Simulator (TTS) mod, written in Lua, for tracking Warhammer 40,000 Crusade campaigns
(11th Edition, with fully editable custom rules). Read `docs/ARCHITECTURE.md` before changing code.

## Commands

```bash
npm ci
npm test                      # headless tests plus a crawler that presses every button (needs lua5.1), about 1 minute
lua5.1 tests/run.lua          # the quick part, under 2 seconds
node tests/screens.js out/    # renders every screen, fails on layout problems, saves pictures (needs playwright)
npm run build                 # dist/: bundle, droppable object, full save
```

After any UI change, run the screens and look at the pictures. After any change, run `npm test`.
Nothing here runs the real game: say so when reporting, and see the checklist in `docs/BUILD.md`.

## Rules that must hold

- Crusade Points = Battle Honours (+1 each, +2 if TITANIC; relics +1/+2/+3 by tier) minus Battle Scars. XP does not count.
  Totals can be negative; do not clamp them.
- Non-CHARACTER units: 3 honours, rank 3 and 30 XP at most, unless they have Legendary Veterans (then 6, rank 5, no cap).
- XP: 1 per battle, 1 per 3rd enemy unit destroyed over the unit's life, 3 for Marked for Greatness.
- RP: 5 to start, 1 after every battle whatever the result, at most 10.
- Out of Action: fails on a 1. Then a scar or the loss of an honour; at 3 scars it must be an honour; with none left the unit is gone.
- One Weapon Modification honour gives two different modifications to one weapon.
- Epic Heroes, Fortifications, Swarms and summoned units never gain XP and never test.

These are defaults in `src/rules/Ruleset.lua`. Read them from `campaign.ruleset`; never hard-code them.

## Conventions

- Modules return a table; `camelCase` functions, `UPPER_SNAKE_CASE` constants, `PascalCase` modules, LuaDoc comments on public functions.
- Create entities through `DataModel`, change them through the services in `src/crusade/`, draw through `Kit` and `ctx`.
- Service functions return `ok, reason`, with a reason that can be shown to a player.
- `unit.enhancement` is one object or nil. `campaign.alliances`, `players` and `units` are keyed by id (`pairs`). Hexes use `controlledBy`.
- Stored data must be JSON-safe: string keys or dense arrays, never both in one table.

## TTS pitfalls

- Lua 5.1 syntax only; no file access. Use `JSON`, `Wait`, `Notes`, `UI`, `WebRequest`.
- `UI.setXmlTable` replaces the whole UI and applies on a later frame. Only `App` may call `UI.*`.
- There is no "Notebook" object; notebook tabs are reached through `Notes`.
- If you use a new TTS call, check https://api.tabletopsimulator.com/ and add it to `tests/harness/tts_mock.lua`
  with its documented behaviour.
