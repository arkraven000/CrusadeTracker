# Review log

What each review found, what was changed, and what was left as it is. How reviews are done: `REVIEW_GUIDE.md`.
None of this has been run in the real game; what still has to be checked there is listed in `BUILD.md`.

## Version 2.2.0, December 2026

Corrections after checking the published rules, and a new mode. Not reviewed by a second team yet.

- **Armageddon** had the wrong length and team names: it now has four phases and Gatebreakers, Desecrators and Marauders.
- **Pariah Nexus and Armageddon** added all points up over the whole campaign. Each phase is now scored by itself, as in the
  books, and can be closed, corrected and reopened. Pariah Nexus points now also depend on the battle size. Its book gives two different
  numbers for an Incursion win; the table's 2 is used.
- **Play On** was one preset with invented scoring. There are now three. Seasons 1 and 2 use the scoring of the books they were played with.
  Season 3 is still a stand-in, and says so.
- **Rules files and notes**, so that season 3 can be added without code. Names the tracker does not know are reported.
- **Dominatus**, as a separate mode. Card effects are short reminders in our own words.
- Found while testing: closing a phase with a Relic still to choose merged two draws into one, so that a player lost a Relic.
  The phase now waits for the choice.

A random test played 105 scored campaigns on Lua 5.1: 1,833 battles, 603 undone, 175 phases closed, 76 reopened. Undo and reopen put
back exactly what was there every time.

## Review 2, December 2026

Five reviewers (rules, domain, persistence and TTS, UX, architecture) worked separately. A first grader reproduced their
findings, a second pair of graders attacked the fixes. Severity: S1 data lost or the mod does not start, S2 wrong
number or broken feature, S3 awkward, S4 maintenance.

### Changed: the game's own Lua

The game runs MoonSharp, which differs from the standard Lua the tests used. None of these showed up before.

| Severity | Was | Now |
|---|---|---|
| S1 | Every 9 and `:` typed was corrupted, and many accented letters vanished | Characters are handled one by one (`Utils.mapChars`) |
| S1 | Map and Record battle failed to open when the map was on | Fixed |
| S2 | Tests ran on standard Lua only | `npm test` also runs them on MoonSharp |
| S2 | Shortening a name could cut a character in half and spoil the window | `Utils.clip` |
| S2 | Text lists with long lines, a New Recruit header or a long bracket could not be imported (partly caused by an earlier fix in this review) | Fixed |
| S3 | Some Cyrillic letters and "č" were dropped from names | Fixed |

### Changed: battles and rules

| Severity | Was | Now |
|---|---|---|
| S1 | A battle could save halfway if a unit's card changed while it was entered | Everything is worked out before anything is changed |
| S2 | A unit could be destroyed for good while it still had an honour to pick | Refused until the honour is picked |
| S2 | Hand-set results could leave a game without a winner, or teammates playing each other with the wrong result | Results are checked per side |
| S2 | Imported Epic Heroes, Swarms and Fortifications gained XP | Switched off, with a "Gains XP" button for plain text lists |
| S2 | Removing an honour always gave the pick back | Asks: lost, or picked by mistake |
| S2 | Non-CHARACTER units could not have an Enhancement | They can ("Upgrade" Enhancements) |
| S2 | Renowned Heroes could be bought at any time | Asks first when it is not the published moment |
| S2 | "Undo and correct it" (new in this review) paid RP and resources twice if they had been spent | What was spent, or lost to the RP cap, is not paid again |
| S3 | Requisition prices were fixed in the code | Under Rules, Requisitions |
| S3 | The confirm step promised XP and RP beyond the caps | Preview and saving use the same functions |
| S3 | No way to retire a unit or bring one back | "Leaves the force", "Return to roster" |
| S3 | Teams could not be renamed; upgrades could not be given back | Both possible, and the log says what was really returned |
| S3 | Finished campaigns took more battles; the leader ignored players without a team; allies' draws counted head to head | Fixed |
| S3 | Going over the Supply Limit gave no warning | Asks first |

### Changed: several people at one table

| Severity | Was | Now |
|---|---|---|
| S2 | Windows opened before the campaign was locked still worked | Buttons and questions check again when pressed |
| S2 | Changing a player's seat colour gave their force to whoever sat there | Forces belong to a Steam account |
| S2 | A late click could hit another row | Button ids change whenever the rows do |
| S2 | Two people answering "Undo battle" undid two battles; the same with "Next round" | Only the battle or round that was asked about |
| S2 | Two people editing one rules list could overwrite each other's entries and players' resources | The later one is refused with a message |
| S2 | Starting a battle from the map threw away a half-entered one | Asks first |
| S3 | A half-entered battle belonged to the seat | It belongs to the person |
| S3 | Team rows changed places while points were being added | Fixed order |

### Changed: windows

| Severity | Was | Now |
|---|---|---|
| S2 | Next and Save were pushed out of the window with 10 or more units, or in 3v3 | Lists have pages |
| S2 | An upgrade's currency was typed freely, so a typo made it impossible to buy | Chosen from a list |
| S3 | Many lists overflowed or cut names in big campaigns | Pages and more room, tested with ten players |
| S3 | Fixing a mistake meant entering the battle again | "Undo and correct it" |
| S3 | Victory points only by buttons | Can be typed |
| S3 | Honours to pick were easy to miss | A list of all of them, and a button on the battle's page |

### Changed: saving

- S3: unreadable data goes to the notebook tab "Crusade Unreadable" before anything replaces it, and a failed save is reported.
- S3: `!crusade` redraws the tracker if another script has wiped the screen.
- S3: archives of one campaign can be told apart.

### Changed: tests and tools

- 46 tests became 121, on both interpreters. The imitation of TTS now refuses what MoonSharp refuses.
- The screens include a campaign as full as it gets, with 3v3 battles.
- CI installs mono, pins Playwright and may only read the repository. `npm audit` reports nothing.

### Left as it is

- An unlinked force belongs to whoever sits in its colour, also when the campaign is locked. The window says so.
- Setup keeps typed text while stepping back, but leaving it from step 1 starts over.
- Going over the Supply Limit and buying Renowned Heroes early are questions, not refusals: house rules differ.
- An Enhancement in a BattleScribe style text list stays in the wargear text.
- Very long names of players, teams or units are shortened. Names that differ only at the end can then look alike.
- `scripts/generate-map.js` and `assets/map_scene.svg` are not used by the mod. They were there before and do no harm.
- Some one-line changes to the code still go unnoticed by the tests. Those that would change a stored number were covered first.
- The scoring of the Play On preset is a suggestion, because Play On Tabletop's written rules were not available. (Changed in 2.2.0 for seasons 1 and 2.)

### Grades

Before the last fixes: domain B+, engine B-, tests C+, windows B+, permissions A-, persistence B. Everything the graders
rated S1 or S2 was then fixed and given a test. The grader's random test found no fault in about 3,500 battles afterwards.
