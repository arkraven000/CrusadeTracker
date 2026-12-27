# Adding rules

Use this when you have rules the tracker does not ship, such as the ones for Play On Tabletop's third season.
There are two ways, and neither needs any Lua.

## By hand, in the game

Open **Rules** in a campaign, or step 4 of a new one. Change the numbers and lists, and write anything the tracker has no
number for under **Notes** (2,000 characters). **Save for reuse** puts the rules in the notebook tab "Crusade Rules".

## As a rules file

A rules file is JSON text in a notebook tab called exactly `Crusade Rules`.

- **New campaign:** it shows up in step 1 as "Saved: ...".
- **Running campaign:** **Rules**, then **Load rules**. A backup is made first. Teams, players, units and results stay. Rules for
  Crusade cannot replace Dominatus rules, or the other way round.

You only write what differs. `presetId` says what to start from; leave it out to start from 11th Edition Crusade.
This example shows the form. **Its numbers are made up.** They are not Play On's rules.

```json
{
  "presetId": "playon",
  "name": "Our Ullanor Rules",
  "phases": 4,
  "phaseScoring": 1,
  "lastPhaseDecides": 0,
  "pointsWin": 3,
  "pointsDraw": 2,
  "pointsLoss": 1,
  "pointsPerHex": 1,
  "teams": ["Team One", "Team Two", "Team Three"],
  "phaseAwards": [
    { "name": "Phase 1", "win": 2, "second": 1 },
    { "name": "Phase 2 and later", "win": 3, "second": 1 }
  ],
  "resources": [
    { "name": "Relic Shards", "perBattle": 1, "perWin": 1 }
  ],
  "map": { "enabled": true, "width": 7, "height": 6 },
  "notes": "Matchups are chosen by the team in last place."
}
```

- A list replaces the whole list of the preset. A number outside its limits is moved to the nearest one allowed.
- On/off rules are 1 and 0.
- A name the tracker does not know is ignored. **Load rules** lists such names before you confirm, so a typing mistake shows.
- To see every name, press **Save for reuse** and read the notebook tab. The limits are in `src/rules/Ruleset.lua`.

Starting points (`presetId`): `core11`, `playon` (season 3), `playon1`, `playon2`, `custom`, `tyrannic`, `pariah`, `nachmund`,
`armageddon`, `core10`, `dominatus`.

## Making it a built-in preset

Add an entry to `Ruleset.PRESETS` in `src/rules/Ruleset.lua` with the same names, then run `npm test` and `npm run build`.
