# User guide

Open or close your window with the gold **CRUSADE** tab at the right edge of the screen, by
typing `!crusade` in chat, or by right-clicking the gold block. **Move** docks the window
in the centre, on the right or on the left. Each player has their own window.

## Start a campaign

1. **Campaign**: name it, choose Crusade or [Dominatus](#dominatus), and pick a starting point.
2. **Players**: press *Add everyone seated*, or add people by hand. Click the colour to change the seat.
3. **Teams**: rename, add or remove teams, and click a player's team to change it.
4. **Rules**: change any number, or add your own resources, upgrades, traits and so on.
5. **Review**: create the campaign.

All of it can be changed later under Settings, Campaign and Rules.

## Build your force

**Forces > Add unit** adds one unit. **Import list** reads a whole army:

1. Export the list from New Recruit (JSON or text) or the Warhammer 40,000 app (text).
2. Open the notebook at the top of the screen, find the tab **Crusade Import** and paste the export there.
   Everyone shares that tab, so take turns. It is emptied once a list has been added.
3. Press *Read notebook*, untick anything you do not want, and press *Add*.

Units already in your force are left unticked, so importing an updated list adds only what is new.
Plain text lists do not always say which units are Epic Heroes, Swarms or Fortifications. Switch *Gains XP* off for those
before adding, and check model counts and keywords afterwards. Enhancements in the list are added without paying RP.
You are asked first if the list or unit goes over your Supply Limit.

Click a unit to open its card: XP, tallies, honours, scars, Enhancement and wargear. *History and notes* shows its battles and
everything written about it. Removing an honour asks whether it was lost for good or picked by mistake; after a mistake the
unit chooses again. *Leaves the force* retires a unit or marks it destroyed; *Left the force* on the roster lists them, and
*Return to roster* on the card brings one back.
Click an honour or scar to read its full text. The + and - buttons are for corrections and for rewards the tracker does not know about.

## Record a battle

Pick your opponents (you are already in), the size and, on a map campaign, the hex. Then:

- **Armies**: tick the units that took part, or press *Last army* or *Whole force*.
- **Results**: victory points, enemy units each unit destroyed, bonus XP from agendas, who was Marked for
  Greatness, and which units were lost. The winner follows from victory points unless you choose a result.
  Teammates' points are added together. If only teammates play, each is on their own side.
- **Aftermath**: roll Out of Action tests here or enter your own dice. A failed test costs a Battle Scar or a
  Battle Honour.
- **Confirm**: check rewards, scars, losses and rank-ups, add notes, and save.

Nothing changes until you save, and a half-entered battle survives closing the window or reloading.
The latest battle can be undone from its page under **Battles**, then the one before it, up to ten back. Only what the
battle gave is taken back; purchases, honours and edits made since then stay, and you are told if something no longer fits.
*Undo and correct it* reopens the entries so you can change and save them again. If both players enter the same game,
the second is asked at step 1 whether it really is another game.

Units that rank up show *Pick honour* on the roster and appear on the dashboard; *All* there, or *Pick honours* on the battle's
page, lists every one. A unit with three scars and no honours cannot be lost while such an honour is still waiting.

## Map

Click a hex to name it, give it to a player, move an army there or start a battle over it.
**Matchups** lists opposing armies in the same or neighbouring hexes; click one to start that battle.
By default the winner takes the hex, and each army moves one hex per round after its first placement. Both can be
changed under Rules > Campaign, and an organiser can always allow an extra move. When neighbouring armies fight, choose
whose hex is at stake in step 1 of the battle.
*Draw on table* outlines the map on the table itself.

## Rounds

**Next round** on the dashboard lists what is still open: unplayed matchups, armies that have not moved, honours to pick.
In the last round it becomes **Finish campaign**, which records the winner. A finished campaign takes no more
battles until it is reopened. An open-ended campaign is finished from the Campaign screen.

### Campaigns scored by phase

Pariah Nexus, Armageddon and the presets for Play On seasons 1 and 2 score each phase by itself. The button is then **Close phase**.
It shows each side's points and battles won, and the score the phase is worth. Correct that with + and - if your group broke
a tie another way. Closing records the result and sets the points back to 0; the score decides the campaign.
**Reopen phase** on the same screen undoes this, as long as no battle of the next phase has been saved.
Results are kept under Statistics > Phases. Everything about it can be changed under Rules > Scoring.

Armageddon gives points for meeting a narrative goal: tick *Narrative goal met* in the Results step.

## Dominatus

Dominatus is the narrative campaign deck from the Armageddon box: two or three alliances, five battles each over three phases.
Units gain no XP, scars or Requisition Points; players collect cards. You need the deck or its rules at hand, because
the tracker holds card names and a short reminder, not the full wording.

![Dominatus dashboard](images/dominatus.png)

1. **Start of a phase**: Campaign > Location draws one of the phase's three locations, or choose the card you drew.
2. **Record a battle**: in *Results* choose the agenda and how many Agenda Achieved cards it earned, and which CHARACTER had which upgrade card
   (up to three an army). In *Cards* each player draws: the winner a Battle Honour, the other a Battle Skill, both a Skill after a
   draw, and one more to choose from when an agenda was achieved. Draw here, or pick the card drawn from your own deck. In the
   last phase only the winner gains a card. Units are optional; without them only kills and upgrades go untracked.
3. **Close phase**: the alliance with the most Battle Honours of the phase takes the location, and the one with the most
   Agenda Achieved cards is in ascendancy. If the honours are level, you decide. Location bonuses are shown, not carried out:
   add or swap those cards on the **Cards** screen.
4. **Relics**: after phases 1 and 2 each player with Agenda Achieved cards draws Relics and keeps one, on the **Cards** screen. The next phase
   cannot be closed before that.

The rules give each alliance its own ending and name no single winner. When the campaign is finished, the tracker names the
alliance with the most Narrative Points in the last phase, then in all. That is this tracker's own convention.

## Custom rules

Renaming a list entry brings along what players already have under the old name. **Rules** changes the campaign you are playing. New numbers apply from now on; past battles keep their results.
Under **Lists**:

| List | What it adds |
|------|--------------|
| Resources | A currency each player holds, with automatic income per battle and per win |
| Upgrades | Things to buy with RP or a resource, on the Requisitions screen. They can be given back |
| Battle traits, relics, scars | Choices added to the standard ones |
| Extra unit tallies | A counter on every unit card |
| Strategic stances | A choice per player, on the Campaign screen. It stays until changed |

Under **Notes** you can write up to 2,000 characters of rules the tracker has no number for.

*Save for reuse* writes the rules to the notebook tab "Crusade Rules". They then show up as a starting point
for new campaigns on any table with that tab. *Load rules* replaces the rules of the campaign you are playing with the ones in that
tab. You can also write the tab yourself: see [Adding rules](RULES_PACKS.md).

## Saving, moving and sharing

- The campaign is part of the table. **Save your game** in Tabletop Simulator as usual.
- To use it on another table, right-click the gold block > *Save Object*, and spawn it there. Or use
  Settings > Save and share > *Export campaign*, and paste the text into "Crusade Import" on the other table.
- Two rotating backups are kept in the notebook after every battle. Load them from the same page.
- *End campaign* keeps a copy in a notebook tab of its own, "Crusade Archive: (name)".
- *Write rosters* puts readable Orders of Battle in the notebook.
- Exports and backups contain players' names and Steam ids. Keep that in mind before posting one publicly.

If saved data cannot be read, the tracker keeps the original and offers your backups. It never overwrites it by itself, and
when you choose one or start over, the unreadable data goes to the notebook tab "Crusade Unreadable".

If another script wipes the screen, type `!crusade` to bring the tracker back.

## Who can change what

Everyone, at first. **Settings > Campaign > Locked** limits players to their own force and their own battles.
The host and promoted players can always change everything, and only they can lock or unlock.
A force belongs to a Steam account, whatever seat that player takes. *Edit force* can give it to someone else. *Unlink* there
removes the account; the force then belongs to whoever sits in its colour.
Spectators (Grey) have to take a seat to open a window.
