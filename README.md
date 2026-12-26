# Crusade Campaign Tracker for Tabletop Simulator

Track a Warhammer 40,000 Crusade campaign inside Tabletop Simulator: rosters,
experience, honours, scars, requisitions, battles, teams and a hex map. The
campaign is saved with the table, so statistics build up from session to session.

Version 2.1.0, for 11th Edition Crusade, with editable rules.

![Dashboard](docs/images/dashboard.png)

## Add it to your table

You need [Node.js](https://nodejs.org) 18 or later once, to build the files:

```bash
npm ci
npm run build
```

Copy one of the files from `dist/` into Tabletop Simulator's folder
(`Documents/My Games/Tabletop Simulator` on Windows,
`~/Library/Tabletop Simulator` on macOS, `~/.local/share/Tabletop Simulator` on Linux):

| File | Copy to | Use it when |
|------|---------|-------------|
| `CrusadeTrackerObject.json` | `Saves/Saved Objects/` | You already have a table you like. Load that table, then spawn **Crusade Tracker** from Objects > Saved Objects. |
| `CrusadeTracker.json` | `Saves/` | You want a plain table with the tracker already on it. |

Click the gold **CRUSADE** tab at the right edge of the screen, or type
`!crusade` in chat. The [user guide](docs/USER_GUIDE.md) covers the rest.

## What it does

- **Eight starting points**: 11th Edition Crusade, a team campaign in the style of
  Play On Tabletop's Crusade show, a blank custom campaign, Tyrannic War, Pariah
  Nexus, Nachmund Gauntlet, Armageddon and 10th Edition.
- **Custom rules**: change XP, ranks, RP, requisition prices, honours, scars, scoring and rounds; add your own
  resources, upgrades, traits, relics, scars, tallies and stances; save the set for reuse.
- **List import**: New Recruit JSON, or plain text from New Recruit or the Warhammer 40,000 app.
- **Battle recording**: armies, victory points, kills, Marked for Greatness, Out of Action
  tests and rewards in five steps, with undo and correct.
- **Map**: territory, army moves, and the matchups they lead to.
- **Statistics**: standings, progress battle by battle, top units, head to head, and each
  unit's battle history.
- **A window for each player**, so several people can work at the same time.
- **Safety**: backups in the notebook after every battle, export and import, and an optional
  lock so players can change only their own force.

### About the Play On preset

It copies the *format* seen in the show: three teams, army tokens on a map that decide
the matchups, and a roundtable between rounds. Play On Tabletop's written campaign rules
were not available when it was made, so its scoring numbers are suggestions, not theirs.
Change them under Rules. This project is not affiliated with Play On Tabletop.

## Development

```bash
npm test          # headless tests, also on the game's Lua interpreter, and a crawler that presses
                  # every button (needs lua5.1 and mono)
npm run screens   # lays out and photographs every screen (needs playwright)
npm run build
```

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains the code.
[docs/REVIEW_LOG.md](docs/REVIEW_LOG.md) records what each review found and changed.
[docs/TTS_SCRIPTING_REFERENCE.md](docs/TTS_SCRIPTING_REFERENCE.md) collects notes on the TTS API.

The tests use MoonSharp, the interpreter inside the game, but a strict imitation of the TTS API, not the game itself. Before a
Workshop release, go through [the in-game checklist](docs/BUILD.md#check-in-the-game).

## License

This is a fan-made tool for Warhammer 40,000. All Warhammer 40,000 content is © Games Workshop Limited.
