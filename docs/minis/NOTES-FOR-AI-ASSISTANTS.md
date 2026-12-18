# Notes for an AI assistant working on this branch

This is a short briefing, written the way you would brief a colleague.

## What this is

This is the author's Lyrian Tablet (Godot 4.7, GDScript) at v0.28.18, plus 3D miniatures and rules fixes made by Verbose Barred. The code was written by Anthropic's Claude models working for Verbose Barred. Every changed block in the author's files is marked with a comment starting `PRIVATE BUILD` or `PRIVATE PROTOTYPE`.

## Where things live

- **Mini code:** `ui/mini_workshop/`. `mini_assembler.gd` is the core.
- **Changes on the table:** `ui/table/token_mini.gd`, `projectiles.gd`, `bow_gear.gd`, `token_nameplates.gd`, `inventory_panel.gd`, `table.gd`, `table_net.gd`.
- **Rules:** `rules/` (`hands.gd`, `inventory.gd`, `weapon_groups.gd`, `equipment_slots.gd`, `mini_height.gd`, `form_size.gd`, `wand_property.gd`, `ability_equipment.gd`), plus changes to `combat.gd`, `abilities.gd`, `character_builder.gd` and others.
- **Data:** `data/item_kinds.json`, `data/weapon_groups.json`, plus changes to `data/ability_effects.json`.
- **The parts pack:** not in the repository. It is a folder holding `pack.json`. `ui/mini_workshop/mini_pack_folder.gd` finds it: `LYRIAN_MINI_PACK`, then a folder the player chose in the game, then a `lyrian-mini-pack` folder beside the project or the program, then the small stand-in pack in `assets/mini_parts/`.
- **Tests:** `tests/`. Runners are in `tools/minis/`.
- **Notes:** `docs/minis/`. HOW-IT-WORKS.md has the pack format.

## Running the tests

Set `GODOT` (the console program), `LYRIAN_MINI_PACK`, and `LT_FIXTURES` (the unpacked `lyrian-test-fixtures` zip from the Releases page). Then:

```
python tools/minis/check.py first-import import
python tools/minis/matrix.py run1
```

Expect 0 failed in every job. Our last full run had 52 jobs and 18,135 passed, including the author's suite (`run_tests`: 2,579 passed). The battery job is skipped unless `LT_BATTERY_IN` is set. TESTS.md lists every job.

## Current issues Verbose Barred is still working on

These are known, they are being worked on, and later updates from Verbose Barred will fix them:

- **Fighter outfits on the five big bodies (bull, bear, heavy woman, heavy man, boar):**
  - saw-tooth or ragged sleeve tops;
  - small tears or chips at the chest, shoulder and skirt slit;
  - the boar's bare fist behind the cuff beside a shield.
- **Two-hand sword moves on the big bodies:**
  - the guard has flared elbows; the boar's right forearm still sinks into the belly;
  - a thin sliver shows at the bull's skirt slit in the thrust;
  - the bull plays the rising cut for every two-hand attack, as a stand-in.
- **Weapon handling:** a few pairs still put an item into another or the body (a thrown blade crossing a held shield, a tower shield + dagger poke, the pickaxe chop); centaur and arachne have no block move. The lantern shows as a blue bottle.

KNOWN-ISSUES.md has the full list. Please do not try to "fix" these by rebuilding, deleting or hand-editing pack files, or by changing `swap_moves` or `no_arms_up` in `pack.json`. The fixes are made in our model tools, and arrive as replaced pack files.

**Code and rules: where the 2026-12-18 fixes live, and what is still open** (each item says fixed, done or open; FIXES.md entries 35 to 43 say what changed, and the `PRIVATE BUILD 2026-12-18` comments mark the code):

- **Move outline** (`rules/table_state.gd` `steep_rise`, `rules/battle_map.gd`, `ui/table/table.gd` `rises_stop` / `rise_refusal`): fixed for normal moves. Open: teleport moves, hand-drawn paths, the AI's move choice (`ai_director.gd`), reactions (`reactions.gd`), swimmers, and Climb picked outside a fight.
- **Laceration Injury** (`Combat.laceration_spent`, called from `spend_ap`): fixed.
- **Sickened** (`Combat.sick_less`): fixed for attacks, saves and ability formulas with dice. Open: Boar Charge, The Final Theorem, one reaction's added Power, a few damage lines in `combat.gd`, and Weight of the Mountain.
- **Two armours with no loadout** (`rules/character_builder.gd`): open, waiting for the author's ruling (QUESTIONS-FOR-THE-AUTHOR.md). Do not pick a rule yourself.
- **Safe saves** (`rules/safe_file.gd`, used by `save_table`, `Campaign.save`, `save_scene`): done. Open: no fall-back to the `.bak` on load; about 40 callers of `Campaign.save()` ignore its returned error; the map editor's save is unchanged.
- **The GM's game when hosting** (`table_net.gd` change check, `campaign_panel.gd` 0.25 s timer, `table.gd` `_rebuild_tokens` / `_rebuild_props`): done. Open: not run between two computers or timed on a phone or headset.
- **Quit leak** (`ui/user_minis.gd`, the `_Held` cache holder): fixed.
- **Character file keeps its mini** (`table.gd` `store_sheet`, `table_net.gd` `_save_my_sheet`, `UserMinis.keep_in_file` / `for_disk`): fixed for new saves. Open: files that already lost their mini cannot be repaired; table paths that store the sheet read from the file still carry the 1.5 MB mini into the token copy, the table save and network messages.
- **Pack finder** (`ui/mini_workshop/mini_pack_folder.gd`): done. Open: the folder-picker window itself was never clicked in a test.
- **Encounter Conclusion** offers two of the rulebook's five actions. This is the author's code and his decision; we did not change it.
- **Bullfolk and Cowfolk automatic minis** (`ui/mini_workshop/mini_auto.json`): open, a question for the author (does the name or the Man / Woman pick decide the body?).
- **Online play with minis:** never tested between two computers.

## What is safe to change, and what our next update will overwrite

- **Will be overwritten by our next update:**
  - the pack (every file in it, `pack.json` included);
  - `ui/mini_workshop/`;
  - our tests in `tests/` (files we added);
  - `tools/minis/` and `docs/minis/`.
- **Yours to change:** everything else, the author's own code included. If you change one of the author's files that we also changed (27 of them; DIFFERENCES-AND-REASONS.md lists them by system), please keep our `PRIVATE BUILD` blocks working, or tell us. Our update will then merge with yours instead of replacing it.
- **Untouched by us:** Quick Play, the updater, the report box and the picture-mini maker. Online play's code is touched only by two 2026-12-18 changes in `ui/table/table_net.gd` (the host's cheaper change check, and the player's own sheet save keeping its mini). We did not test any of these between two computers.

## Reporting a problem back

Write down:

- what you did;
- what you expected and what you saw;
- the job name and log from `LT_WORK/evidence/` if a test failed;
- for a mini, the body id, the parts and the move (the recipe JSON is enough).

Send it to the author, who will pass it on to Verbose Barred.
