# 3D minis for Lyrian Tablet: hand-over notes

This branch adds 3D miniatures to Lyrian Tablet, and fixes a number of rules bugs found while building them.

- The game and its original code are by RexTheLost.
- This branch starts from his release v0.28.18.
- The minis, the mini builder content and these notes are by Verbose Barred.

**Working with an AI assistant?** Give it [NOTES-FOR-AI-ASSISTANTS.md](NOTES-FOR-AI-ASSISTANTS.md) first.

This is a working copy, not a finished one. Some models and outfits still have visible faults. Verbose Barred is working on them; see [KNOWN-ISSUES.md](KNOWN-ISSUES.md).

## What it adds, in one breath

You can build a 3D mini from parts: bodies, outfits, hair, hats, cloaks and weapons, with a colour screen.

- A new character gets a mini made automatically from its race, class and gear, and you can watch it update live in the character creator.
- On the table, the mini holds what the character holds and moves to match it: it attacks, blocks, casts, takes hits, throws and shoots.
- The mini's recipe is saved inside the character file, so it travels with the character to another computer.
- There is also an inventory with equipped gear, weapon cards on the table, and about 40 rules fixes.

## Get it running in ten minutes

1. **Godot 4.7** (the project says `4.7` in `project.godot`; we used 4.7.2 stable). Use the normal or console build for your system.
2. **Get the parts pack.** It is a folder of about 477 MB that holds `pack.json`. It is too big to keep in git, so it comes as a separate zip, `lyrian-mini-pack.zip` (about 176 MB). Download it from the Releases page of the repository this branch came from; no account is needed. `lyrian-mini-pack.zip.manifest.txt` lists the zip's SHA-256 and every file in it. To check an unzipped copy, run `python tools/minis/pack_release.py check <pack folder>`.
3. **Put the pack where the game finds it by itself.** Either:
   - name the unzipped pack folder `lyrian-mini-pack` and put it beside the game's folder (beside the project folder, or beside the game's program for an exported game), or
   - skip this and choose the folder once inside the game (step 5).
   The pack folder is the one that holds `pack.json`.
4. **Start the game normally:** F5 in Godot, or the exported program. Nothing else is needed: no command line and no environment variable.
5. **Open the builder:** Main menu > **Make a mini** > **Build from parts**. You can also reach it from the character creator's mini panel, or from the mini picker on the table.
   - If it says "Small stand-in parts pack in use", press **Choose pack folder...** and pick the pack folder. It is checked, remembered and used at once. A wrong folder gives a plain message and changes nothing.
   - To open the builder alone, run: `godot --path . res://tests/mini_builder_launcher.tscn -- --no-update-check --pack=<pack folder>`

**How to tell it worked:**

- Open the builder. The **Body** list should offer 15 bodies, including the heavy bull, centaur and Arachne. The **Outfit** grid should show over a dozen outfits.
- If you see only one plain body and two outfits, a notice "Small stand-in parts pack in use", and a bare figure in the creator, the game is using the small stand-in pack inside the repository (`assets/mini_parts/`). Press **Choose pack folder...**, or check that the `lyrian-mini-pack` folder sits beside the game and holds `pack.json`.

**For testers and tools:** the environment variable `LYRIAN_MINI_PACK` still names a pack for one run, and it wins over everything else (Windows: `set LYRIAN_MINI_PACK=%USERPROFILE%\lyrian-mini-pack`; Linux or macOS: `export LYRIAN_MINI_PACK=~/lyrian-mini-pack`). `godot --path . --script res://tools/private_play.gd` also still works: it reads `LYRIAN_MINI_PACK` and opens the normal main menu, and stops with "The mini parts pack is missing" if it is not set. Runs started with `--script` do not look for the pack themselves.

## The other notes

| File | What is in it |
|---|---|
| [WHAT-WE-ADDED.md](WHAT-WE-ADDED.md) | Every change a player or GM sees, with pictures |
| [DIFFERENCES-AND-REASONS.md](DIFFERENCES-AND-REASONS.md) | For each change to his code: what his build did, what ours does, and why |
| [FIXES.md](FIXES.md) | Bugs fixed in the original code, and how to see each one |
| [HOW-IT-WORKS.md](HOW-IT-WORKS.md) | Pack format, how a mini is put together, moves, recipe, colours |
| [PROCESS.md](PROCESS.md) | How we worked: outfits, moves, checks, installs |
| [TESTS.md](TESTS.md) | How to run his tests and ours, and the totals to expect |
| [KNOWN-ISSUES.md](KNOWN-ISSUES.md) | What is still wrong or unfinished |
| [QUESTIONS-FOR-THE-AUTHOR.md](QUESTIONS-FOR-THE-AUTHOR.md) | Rules questions only the author can answer |
| [NOTES-FOR-AI-ASSISTANTS.md](NOTES-FOR-AI-ASSISTANTS.md) | A short briefing for an AI coding assistant |
| [CREDITS.md](CREDITS.md) | Who made what |
| [IDEAS-AND-SUGGESTIONS.md](IDEAS-AND-SUGGESTIONS.md) | Ideas for you to take or leave, with how hard each is and who it helps |
| [patches/](patches/) | `start-combat-scroll_for-0.28.18.patch`: only the Start combat window fix, for your untouched 0.28.18. `2026-12-18/`: the per-file diffs of that day's fixes to your files, as a record (see FIXES.md) |

The test runners and pack tools are in `tools/minis/`.
