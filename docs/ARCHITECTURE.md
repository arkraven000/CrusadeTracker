# Architecture

```
src/
  core/         Global (entry point), Store (the live campaign and its saved form), DataModel (factories), Utils
  rules/        Ruleset (editable numbers, lists, presets, rules files), DominatusDeck (its locations, agendas, cards), Library (scars, weapon modifications, generic traits and relics)
  crusade/      Campaign (players, teams, units), Progression (one unit), Battle, Requisitions, Map, Phases (closing and reopening), Dominatus, Stats, Validator
  import/       RosterImport (New Recruit JSON and plain text)
  persistence/  Vault (notebook tabs: backups, exports, pasted text, saved rules)
  ui/           Kit (element builders), App (windows, clicks, rendering), screens/
tests/          run.lua (rules.lua, modes.lua, window.lua), crawl.lua, screens.lua, screens.js, harness/ (TTS imitation, MoonSharp host)
```

Lower layers never call the UI. Screens read the campaign and change it through the services in `crusade/`.

## State

`Store.campaign` is the only state that matters, and all of it is plain JSON data:

```
campaign  id, schema, name, description, ruleset, currentPhase, settings {locked, tableMap}
  players[id]    name, color, steamId, faction, supplyLimit, requisitionPoints, results, campaignPoints,
                 resources{}, upgrades[], stance, mapHex, orderOfBattle[unit ids], allianceId, cards[], agendaCards, relicDraw
  units[id]      ownerId, name, pointsCost, modelCount, keywords, experiencePoints, rank, pendingHonours, honoursTaken,
                 combatTallies{}, battleHonours[], battleScars[], enhancement (one object or nil), isFallen, isRetired
  alliances[id]  teams            hexes["col,row"]  name, active, controlledBy
  battles[]      full records     log[]  last 400 events     sites[]     drafts["steam id@seat"]     finished
  phaseResults[] closed phases, with what Phases.reopen puts back        location  Dominatus: name of this phase's location
```

- `onSave` returns `Store.serialize()`. TTS calls it about every 10 seconds, so the text is cached and
  rebuilt only after `Store.touch()`.
- Text that cannot be decoded is kept and returned unchanged until someone loads a backup or starts over.
- To change the stored shape: add the field to the `DataModel` factory (missing fields are filled with
  defaults on load), and if old data must be converted, raise `SCHEMA` and extend `Store.migrate`.

Totals that can be calculated are calculated: supply used, Crusade Points, standings, honours waiting.

## Rules as data

Each campaign owns a copy of its ruleset. `Ruleset.FIELDS` and `Ruleset.LISTS` describe what can be edited, and
the editor is generated from them. To add a rule number, add a `FIELDS` entry and read `rules.<key>` where it applies.
What an honour is worth in Crusade Points and the relic tiers are fixed in `Library` and `Progression`.
To add a preset, add a `PRESETS` entry; `set` holds only what differs from the baseline.
`Ruleset.read` turns a rules file (`RULES_PACKS.md`) into a complete ruleset and reports names it does not know.

`ruleset.mode` is "crusade" or "dominatus". Fields, lists and presets with a `mode` exist only there (`Ruleset.applies`). Screens ask
`Dominatus.active()`. Campaigns with a result per phase (`Ruleset.scoresPhases`, always true for Dominatus) end a phase through
`Phases.close`, never `Campaign.setPhase`. In Dominatus the `team` of a card or agenda is the alliance's place in the list, 0 for all.

## Battles

A battle is a draft until `Battle.commit`, which validates everything, works out all the rewards, and only then
changes the campaign. The preview uses the same functions (`Battle.results`, `rewards`, `xpFor`, `outcome`, `captor`), so it
promises exactly what is saved. `battle.undo` holds what the battle changed (not a snapshot), so `Battle.undoLast` can take back
exactly that after other edits. `Battle.reopen` turns it back into a draft; `draft.owed` holds what the
players had already spent, so saving again does not pay it twice. The last ten battles keep it.

## UI

There is one render path. Every click changes state and calls `App.requestRender`; one frame later `App.build`
turns each open window into a UI table and `UI.setXmlTable` is called once. Elements that are not ours are read
back and kept.

- A screen is `App.register(name, { title, build = function(ctx) return { nodes } end })`. A build that errors shows
  a message instead of breaking the window.
- `ctx:button(label, fn, options)` binds a closure. Ids contain a serial that changes when the window's buttons or
  texts change, so a late click cannot hit a different button. Plain numbers do not count. Counters (`again = true`)
  keep working under their old id for one more redraw, so quick clicks all count.
- A question that acts on "the latest" of something remembers which one it asked about, because another player may
  have answered the same question first.
- A button also remembers what its seat was allowed to do. If that has changed when it is pressed, nothing happens.
- After a click the window ignores further clicks until it is redrawn, so nothing is bought or saved twice. Counters
  pass `again = true` to allow quick repeats.
- Screens that change one force set `edits = true`; the App checks the lock again on every redraw.
- `ctx:input(key)` stores text in `ctx.form[key]` and does not redraw, because a redraw drops keyboard focus.
- The battle being entered belongs to a person: use `ctx:draft`, `ctx:setDraft` and `ctx:startBattle`.
- Permissions: `ctx:canEdit(playerId)` and `ctx:canOrganise()`.
- Build elements with `Kit` only. It encodes the layout rules that are easy to get wrong: `width` and `height`
  are ignored inside layout groups, `rgba()` channels run from 0 to 1, alignment has to be explicit, and
  `&`, `<`, `>` and `"` in user text are replaced with lookalikes.
- Long lists use `ctx:page`. The window has a fixed size, and `npm run screens` fails when something does not fit.

## Object or Global

The same bundle runs in both places. On an object, handler names are written as `guid/function`, the campaign is
saved in the object, and a second tracker on the same table stays asleep.
