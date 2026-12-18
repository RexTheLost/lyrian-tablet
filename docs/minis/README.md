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
2. **Get the parts pack.** It is a folder of about 477 MB that holds `pack.json`. It is too big to keep in git, so it comes as a separate zip, `lyrian-mini-pack.zip` (about 176 MB). Download it from the Releases page of the repository this branch came from; no account is needed. Unzip it anywhere, for example next to this repository. `lyrian-mini-pack.zip.manifest.txt` lists the zip's SHA-256 and every file in it. To check an unzipped copy, run `python tools/minis/pack_release.py check <pack folder>`.
3. **Tell the game where the pack is.** Set the environment variable `LYRIAN_MINI_PACK` to that folder.
   - Windows: `set LYRIAN_MINI_PACK=D:\games\lyrian-mini-pack`
   - Linux or macOS: `export LYRIAN_MINI_PACK=~/lyrian-mini-pack`
4. **Start the game with the full pack:**
   ```
   godot --path . --script res://tools/private_play.gd
   ```
   This script reads `LYRIAN_MINI_PACK`, points the builder at it, and opens the normal main menu.
5. **Open the builder:** Main menu > **Make a mini** > **Build from parts**. You can also reach it from the character creator's mini panel, or from the mini picker on the table.
   - To open the builder alone, run: `godot --path . res://tests/mini_builder_launcher.tscn -- --no-update-check --pack=<pack folder>`

**How to tell it worked:**

- Open the builder. The **Body** list should offer 15 bodies, including the heavy bull, centaur and Arachne. The **Outfit** grid should show over a dozen outfits.
- If you see only one plain body and two outfits, and the creator shows a bare figure, the game is using the small stand-in pack. That means it was not started through `tools/private_play.gd`, or `LYRIAN_MINI_PACK` does not point at the folder that holds `pack.json`.

**Important: a normal launch does not use the pack.** A plain F5 in the editor, or a start without `LYRIAN_MINI_PACK`, uses the small stand-in pack inside the repository, `assets/mini_parts/`. Everything else works as in his game. If you use `tools/private_play.gd` with no pack set, it stops with "The mini parts pack is missing".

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
| [patches/](patches/) | `start-combat-scroll_for-0.28.18.patch`: only the Start combat window fix, for your untouched 0.28.18 |

The test runners and pack tools are in `tools/minis/`.
