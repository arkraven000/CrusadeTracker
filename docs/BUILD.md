# Build and release

`npm run build` bundles `src/core/Global.lua` and everything it requires with
[luabundler](https://github.com/Benjamin-Dobell/luabundler), and writes to `dist/`:

| File | Contents |
|------|----------|
| `Global.bundled.lua` | The whole mod as one script |
| `CrusadeTrackerObject.json` | A Saved Object: one gold block that carries the script and the campaign |
| `CrusadeTracker.json` | `tts_template/save_template.json` (a plain table) with that block on it |

Nothing is downloaded at run time: the block is built into the game and the map is drawn
with lines, so there are no images to host.

The bundle also works pasted into a table's Global script. Use the object unless you own
that script, because Global can hold only one.

## Update a running campaign to a new build

1. In the old tracker: Settings > Save and share > **Export campaign**.
2. Delete the old block and spawn the new one.
3. Press **Load** next to "Crusade Export" on the welcome screen.

Older save formats are upgraded when they load (`Store.migrate`).

## Tests

- `npm test` runs `tests/run.lua` on Lua 5.1 and on MoonSharp 2.0, the interpreter family the game uses, and
  `tests/crawl.lua` on Lua 5.1. All use `tests/harness/tts_mock.lua`, which raises an error for any API member TTS
  does not document. MoonSharp needs mono (`mono-runtime`, `mono-mcs`); its package is downloaded once, checked and
  kept in `.cache/`. Without mono that part is skipped with a warning, and fails in CI.
- Run `npm run build` first, so that the bundle is tested too.
- `npm run screens [folder]` renders every screen with Unity's layout rules
  (`tests/harness/layout.js`), fails if text is cut or elements overflow, and saves pictures.

## Check in the game

The imitation cannot prove these. Go through them in Tabletop Simulator before publishing:

1. Spawn the Saved Object on a busy table. The CRUSADE tab appears and the table's own UI still works.
2. Create a campaign, record a battle, save the game, reload it. Everything is still there.
3. Rewind time (Ctrl+Z) after a change. The tracker shows the earlier state.
4. Two players open their windows at once. Each sees only their own. Another player's click may interrupt typing after
   about a second and a half, but nothing typed is lost.
5. Paste a full New Recruit export into the "Crusade Import" notebook tab and import it.
6. Settings > Export campaign writes a complete "Crusade Export" tab. Load it on another table.
7. Map > Draw on table shows the map at a sensible size and height, also after the block is moved or turned.
8. Load another save, and spawn a second tracker block: the first keeps working and the second says why it does not.
9. Settings > End campaign, save, reload: the ended campaign does not come back.
10. In the chat tab, `/execute print(pcall(table.remove, {}, 1))` prints `false` and an error, and
    `/execute print((("90"):gsub("‹", "<")))` prints `<0`. That confirms the game's Lua behaves like the one tested here.
11. Type a name with accents, Cyrillic or an emoji, and notes with line breaks. They come back unchanged after another player clicks.
12. Put the block in a bag and take it out: the campaign is still there.
13. Start a Dominatus campaign, record a battle, close the phase, choose a Relic, save and reload.
14. Paste a rules file into the "Crusade Rules" tab and press Rules > Load rules.
15. Text is readable, and nothing overlaps at your usual resolution and UI scale.
