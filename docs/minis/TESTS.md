# Tests

All tests are GDScript files in `tests/`. They run headless, with no window, except those named `shot_*`, which draw pictures in a window placed off the screen. No test goes online.

## Running them

Set these first:

| Variable | What it is |
|---|---|
| `GODOT` | The Godot 4.7 console program |
| `LYRIAN_MINI_PACK` | The parts-pack folder |
| `LT_FIXTURES` | The unpacked `lyrian-test-fixtures` folder (a second zip on the Releases page, about 18 MB). It holds saved characters, tables and the saved minis those tables name, which many of our tests read from `saves/` (git ignores `saves/`). The runner copies them in when missing and never overwrites your own saves |
| `LT_WORK` | Optional. Where logs and each job's own Godot user data go. Default: `../lt-work` beside the project |

Then run, from the project folder:

```
python tools/minis/check.py first-import import              # import the project once (a few minutes)
python tools/minis/matrix.py run1                            # every job, his and ours
python tools/minis/matrix.py run1 --only upstream            # one job; results merge into run1-matrix.json
python tools/minis/check.py one-off regress_hat_fit "$LYRIAN_MINI_PACK"   # one script by hand
```

Each job gets its own user-data folder, so tests never share saves and never touch your own Godot settings. A job that runs over 8 minutes is stopped and counted as failed.

**On a fresh checkout,** his own suite reports 2,578 passed rather than 2,579. His `test_app_log_privacy` crashes before it counts, because it expects a log folder that a fresh checkout does not have. This is the same on his untouched 0.28.18.

**Only his suite:** `godot --headless --path . --script res://tests/run_tests.gd`. This is his own runner and is unchanged.

## What each job proves, and the totals to expect

These totals come from our last full run (44 jobs: 12,551 passed, 0 failed, with the 81 battery rows included). Counts move when tests are added. The edit-mini-hands count moves by a few from run to run (it picks some loadouts at random). What matters is **0 failed** and no job "not ok".

**His suites** (his files, unchanged):

| Job | Script | Checks | What it proves |
|---|---|---|---|
| upstream | run_tests | 2,579 | His whole suite still passes with our changes |
| characters, table, remaining, sheet-store, creator-save | regress_*_patch | 28, 27, 17, 9, 8 | Our earlier fix package, which he took into 0.28.16, still holds |
| basic | test_basic_attack_fixes | 56 | Basic attack fixes from that package |
| class-expertise | regress_class_expertise_patch | 19 | Class expertise rules |
| thrown-ranges | test_thrown_ranges | 51 | Thrown weapon ranges |
| edge | battery_dump on `tests/edge_cases` | 54 rows | His 54 edge-case characters all build, with no errors |
| battery | battery_dump | 27 rows | 27 real characters build. Optional: needs `LT_BATTERY_IN`, because our character files are not shipped |

**Ours, rules and gear:**

| Job | Script | Checks | What it proves |
|---|---|---|---|
| class-abilities | regress_class_ability_rules | 96 | The class-ability fixes in FIXES.md |
| conditional-cards | regress_conditional_cards | 48 | Keywords only when their condition holds |
| scorpionfolk | regress_scorpionfolk_rules | 48 | Stinger, venom and Sand Ambush |
| armor-pierce | regress_weapon_armor_pierce | 37 | Armor Pierce |
| wand | regress_wand_property | 32 | The wand's element |
| weapon-groups | regress_weapon_groups | 178 | Weapon-group properties |
| hands | regress_hands | 158 | What is drawn in each hand; draw and sheathe |
| inventory | regress_inventory | 92 | Per-copy items, containers, crafting, rest |
| loadout | test_equipment_features | 19 | Equipped slots and armour penalties |
| ability-gear | test_ability_equipment | 35 | Abilities that need gear |
| attacks | regress_attack_options | 56 | Attack cards |
| log-privacy | regress_log_privacy | 17 | The account-name scrub (made-up names) |
| nameplates | regress_token_nameplates | 8 | Token nameplates |
| table-fixes | regress_table_fixes | 81 | Turn bar, area line, card ink, Snatch, sizes |
| menu | test_private_menu | 5 | The Make a mini choice; no update check, nothing online |

**Ours, minis:**

| Job | Script | Checks | What it proves |
|---|---|---|---|
| mini-parts | test_mini_parts | 311 | Pack loading, fits, recipes, the bake |
| templates | e2e_templates | 39 | Built minis load on the table end to end |
| action-hook | action_hook | 40 | Table actions reach the mini |
| moves | moves_bake | 603 | Every body and hand pair gets the right moves, and every clip exists |
| equip-on-mini | test_equip_on_mini | 141 | The sheet's gear appears on the mini |
| projectiles | test_projectiles | 930 | Every shot and throw flies, and the thrown item hides in the hand |
| mini-sizing | regress_mini_sizing | 140 | Height by race and size |
| feet-on-base | regress_feet_on_base | 181 | Every body's feet are on its base, in the preview and on the table |
| mini-colours | regress_mini_colours | 1,492 | The colour screen, sets, live recolour; plain bakes unchanged byte for byte |
| mini-auto | regress_mini_auto | 721 | The automatic mini is the same for the same inputs, never uses the name, and never replaces a player's pick |
| creator-preview | regress_creator_preview | 42 | The live preview in the creator |
| mini-moves | regress_mini_moves | 179 | Try its moves |
| recipe-file | regress_recipe_file | 88 | The recipe in the character file, including damaged and hostile files |
| hat-fit | regress_hat_fit | 1,018 | Every hat on every hair and body |
| weapon-handling | regress_weapon_handling | 1,192 | A pole in the right hand is held still while the left hand attacks; beside a shield the left hand throws; a held arm with no track in a move keeps its idle pose |
| weapon-hands-2 | regress_weapon_hands_2 | 1,576 | A light (torch, lantern, flask) never draws, attacks, throws or guards; a gun beside a light keeps the light arm down; a shield or light beside a left-hand throw stays held; no one-hand draw of giant scissors or a twinblade; two shields never throw |
| edit-mini-hands | regress_edit_mini_hands | 53-57 | "Edit this mini" opens the builder holding the sheet's weapons, through preview, builder, Try its moves, save and edit again |
| start-combat-window | shot_start_combat_many | 18 | Your Start combat window with 17 and 40 tokens: the buttons stay on the screen, the list scrolls, combat starts. **This job opens a real window**, placed far off the screen (it measures real screen positions, so it cannot run headless) |

A job is "ok" only when its exit code is 0, it failed nothing, and it passed something. Any "Node not inside tree" engine error also fails a job.

## Picture scripts (`shot_*`, `dump_*`)

These draw sheets or dump poses for a person to look at. They are not pass or fail. Each one gives its usage in its first lines.

## How we tested the game itself (not only the minis)

- **After every install,** the full matrix ran on the main copy, including his whole suite and his 54 edge-case characters.
- **Click-throughs** were done by scripts inside Godot that drive the real screens: menu, creator steps, builder, table, fights with every attack type, reactions, save and load. Each one took pictures, and a person checked the pictures at full size.
- **A click-through bug sweep (2026-12-18)** ran in the real game window on this build and on an untouched copy of 0.28.18, driven by scripted clicks. Everything below was walked through with no fault:
  - **Main menu:** every main-menu button.
  - **Ten heroes created, saved and re-saved:** all kinds of gunner, Scorpionfolk, Bullfolk, Centaur, Arachne, Lamia and Pixie, with names containing spaces and apostrophes, Back and re-choosing steps, changing sub-race, and printing to PDF.
  - **The builder:** the automatic mini for every hero, part and colour changes, every Try its moves button, and two-hand sword moves on the bull and bear.
  - **Another PC:** every hero reopened in a fresh user folder with its mini.
  - **The table:**
    - attacks with bow, wand, musket, crossbow, the Venom Stinger and two-hand melee;
    - monster attacks with Block, Dodge and Take it;
    - an opportunity attack;
    - HP set to 0;
    - a Healing Potion;
    - removing a token mid-fight;
    - End combat;
    - save, quit, reopen and load: all 12 tokens came back in place.
  - **Not covered in that sweep:**
    - Finish encounter;
    - casting from a spell list;
    - a thrown-weapon attack on the table;
    - going down at 0 HP through damage;
    - four pixies in one square.
- **A recorded tutorial run** went through getting in, building a character and its mini, and a small fight.
- **Never tested, by rule:** Play online, Quick Play (the AI GM), the self-updater, online key boxes, the bug-report Send button, and the picture-mini Make button. These reach the internet or someone else's service. Our changes do not touch their code paths, apart from the menu button that leads to them.
