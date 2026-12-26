# Review guide

How to review this mod with a team of reviewers (people or agents). What each review found and changed is
recorded in `docs/REVIEW_LOG.md`.

## The brief

> You are reviewing CrusadeTracker, a Tabletop Simulator mod that a group of friends will trust with months of
> campaign history. Look for ways it loses data, computes a wrong number, blocks a player, or shows something
> unreadable. Passing tests are not evidence that it is right: the tests, the imitation of TTS and the code were
> written by the same author and can share the same mistake. Read the code, then try to break it.

Rules for every reviewer:

1. Read `CLAUDE.md`, `docs/ARCHITECTURE.md` and your own section below. Do not start from the review log; check it
   only at the end, to drop what is already recorded as accepted.
2. Do not change the repository. Write probe scripts in your own scratch folder and run them from the repository root.
3. Every finding needs evidence: a probe and its output, or a quoted line with the documentation it contradicts.
   Without that it is a question, and is listed separately.
4. Report: `ID, severity, file:line, what happens, how to reproduce, smallest fix`. No style remarks.
5. List what you checked and found sound. An area nobody lists is an area nobody reviewed.

| Severity | Meaning |
|---|---|
| S1 | Campaign data is lost or corrupted, or the mod does not start |
| S2 | A wrong number, a broken feature, or something a player may do but should not |
| S3 | Confusing or awkward, with a way round it |
| S4 | Maintenance cost only |

## Roles

**Rules auditor.** Compare `Ruleset.lua`, `Library.lua`, `Progression.lua`, `Requisitions.lua` and `Battle.lua` with the
published 11th Edition Crusade rules, line by line: amounts, limits, timing, exceptions. Every ruleset value must also
have an effect when changed.

**Domain developer.** `Battle`, `Campaign`, `Map`, `Stats`, `RosterImport`. Random sequences of operations with
invariants checked after each: totals equal the sum of battles, undo restores, no dangling ids, caps respected.

**Persistence and TTS engineer.** `Global`, `App`, `Kit`, `Store`, `Vault`, `scripts/build.js`. Check every TTS call against
https://api.tabletopsimulator.com/ and MoonSharp's differences from Lua 5.1. Check that `tts_mock.lua` is not kinder than the
real game. Save, load, rewind, old and damaged saves, several players at once, permissions.

**UX reviewer.** Look at every rendered screen as a player who has never seen it. Follow `USER_GUIDE.md` literally. Look for
dead ends, misleading text, missing feedback, unreadable or clipped text, anything the guide promises that is absent.

**Architect.** Boundaries, duplicated rules, hard-coded numbers, state that can disagree with itself, growth over a
long campaign (save size, redraw cost), whether docs match the code, and whether the tests would notice a break
(change a line on a copy and see if a test fails).

**Grader, first pass.** Gets the findings without the reviewers' reasoning. Reproduces each one independently and marks
it confirmed, wrong or duplicate, corrects the severity, and grades how well each role was covered.

**Grader, second pass.** After the fixes, gets the diff and the confirmed findings. Checks that each fix works, that a test
would catch its return, and that nothing else broke. Gives a grade per area.

## Order of work

1. Record the baseline: `npm test` and `node tests/screens.js <new folder>` must pass.
2. Run the five reviewers in parallel, independently.
3. First grader. Only confirmed findings are fixed; rejected ones are logged with the reason.
4. Fix, with a test that fails without the fix.
5. Second grader. Repeat 4 until no S1 or S2 is open.
6. Run the tests and render all screens again. Look at the pictures; a clean layout report is not enough.
7. Update `docs/REVIEW_LOG.md`, and `docs/BUILD.md` if something new can only be checked in the game.
