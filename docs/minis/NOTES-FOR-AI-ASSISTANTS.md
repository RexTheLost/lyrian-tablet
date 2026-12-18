# Notes for an AI assistant working on this branch

This is a short briefing, written the way you would brief a colleague.

## What this is

This is the author's Lyrian Tablet (Godot 4.7, GDScript) at v0.28.18, plus 3D miniatures and rules fixes made by Verbose Barred. The code was written by Anthropic's Claude models working for Verbose Barred. Every changed block in the author's files is marked with a comment starting `PRIVATE BUILD` or `PRIVATE PROTOTYPE`.

## Where things live

- **Mini code:** `ui/mini_workshop/`. `mini_assembler.gd` is the core.
- **Changes on the table:** `ui/table/token_mini.gd`, `projectiles.gd`, `bow_gear.gd`, `token_nameplates.gd`, `inventory_panel.gd`, `table.gd`, `table_net.gd`.
- **Rules:** `rules/` (`hands.gd`, `inventory.gd`, `weapon_groups.gd`, `equipment_slots.gd`, `mini_height.gd`, `form_size.gd`, `wand_property.gd`, `ability_equipment.gd`), plus changes to `combat.gd`, `abilities.gd`, `character_builder.gd` and others.
- **Data:** `data/item_kinds.json`, `data/weapon_groups.json`, plus changes to `data/ability_effects.json`.
- **The parts pack:** not in the repository. It is a folder holding `pack.json`, found through the environment variable `LYRIAN_MINI_PACK`. A small stand-in pack is in `assets/mini_parts/`.
- **Tests:** `tests/`. Runners are in `tools/minis/`.
- **Notes:** `docs/minis/`. HOW-IT-WORKS.md has the pack format.

## Running the tests

Set `GODOT` (the console program), `LYRIAN_MINI_PACK`, and `LT_FIXTURES` (the unpacked `lyrian-test-fixtures` zip from the Releases page). Then:

```
python tools/minis/check.py first-import import
python tools/minis/matrix.py run1
```

Expect 0 failed in every job. Our last full run had 44 jobs and 12,009 passed, including the author's suite (`run_tests`: 2,579 passed). The battery job is skipped unless `LT_BATTERY_IN` is set. TESTS.md lists every job.

## Current issues Verbose Barred is still working on

These are known, they are being worked on, and later updates from Verbose Barred will fix them:

- **Fighter outfits on the five big bodies (bull, bear, heavy woman, heavy man, boar):**
  - saw-tooth or ragged sleeve tops;
  - small tears or chips at the chest, shoulder and skirt slit;
  - the boar's bare fist behind the cuff beside a shield.
- **Two-hand sword moves on the big bodies:**
  - the left arm sinks into the chest in the guard and the raised cuts;
  - a thin sliver shows at the bull's skirt slit in the thrust;
  - the bull plays the rising cut for every two-hand attack, as a stand-in.
- **Weapon handling:** some hand pairs put an item inside the body (looked at by eye: a shield in left-hand throws, a lantern or flask beside a gun or as the guard hand, giant scissors drawn into the hip); centaur and arachne have no block move. The lantern shows as a blue bottle.

KNOWN-ISSUES.md has the full list. Please do not try to "fix" these by rebuilding, deleting or hand-editing pack files, or by changing `swap_moves` or `no_arms_up` in `pack.json`. The fixes are made in our model tools, and arrive as replaced pack files.

## What is safe to change, and what our next update will overwrite

- **Will be overwritten by our next update:**
  - the pack (every file in it, `pack.json` included);
  - `ui/mini_workshop/`;
  - our tests in `tests/` (files we added);
  - `tools/minis/` and `docs/minis/`.
- **Yours to change:** everything else, the author's own code included. If you change one of the author's files that we also changed (the 24 listed in DIFFERENCES-AND-REASONS.md), please keep our `PRIVATE BUILD` blocks working, or tell us. Our update will then merge with yours instead of replacing it.
- **Untouched by us:** online play, Quick Play, the updater, the report box and the picture-mini maker. We did not test them with these changes.

## Reporting a problem back

Write down:

- what you did;
- what you expected and what you saw;
- the job name and log from `LT_WORK/evidence/` if a test failed;
- for a mini, the body id, the parts and the move (the recipe JSON is enough).

Send it to the author, who will pass it on to Verbose Barred.
