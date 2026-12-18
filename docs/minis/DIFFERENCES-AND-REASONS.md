# Differences from v0.28.18, and why

For every system we added, and every change to the author's code, this file gives three parts: **his build**, **ours**, and **why**. The numbers were measured with git against tag v0.28.18, with line endings ignored.

## The size of the change

- **334 files differ:** 310 are new, 24 of his are changed, and none are removed.
- **GDScript:** his 155 files hold 58,855 lines; ours hold 289 files and 87,925 lines.
  - 134 script files are new, with 26,413 lines.
  - 110 of the new scripts are tests, with 18,081 lines.
- **His 24 changed files:** +3,106 / -370 lines. The biggest are:
  - `ui/table/table.gd` +1,125 / -105
  - `rules/combat.gd` +732 / -92
  - `rules/abilities.gd` +282 / -17
  - `ui/table/token_mini.gd` +272 / -8
  - `data/ability_effects.json` +132 / -53
  - `ui/creator/creator.gd` +110 / -11
  - `ui/sheet/sheet_pages.gd` +102 / -16
  - `ui/menu/menu.gd` +57 / -4
- **Comments in our code:** every changed block in his files carries a comment that starts `PRIVATE BUILD` (with a date and what it is for) or `PRIVATE PROTOTYPE`. Search for those words to find our code.
- **Left untouched:** his `.import` and `.uid` files. Godot rewrites them on import, but those changes are not part of this branch.

## 1. Character creator ↔ mini builder ↔ sheet ↔ saves ↔ table (the interface)

- **His build:** the creator ends with an 11-line mini row. A character's mini is a finished `.glb` file. The `mini_file` field in the character file holds that model: a picture standee, a 3D model, or one of his own minis. Nothing knows how a mini was made.
- **Ours:**
  - The creator has a live mini panel (`ui/mini_workshop/creator_mini.gd`, attached in `ui/creator/creator.gd`). It builds an automatic mini from the race, figure, class and gear (`mini_auto.gd`, with its table in `mini_auto.json`), and redraws it as choices change.
  - **Edit this mini** opens the builder (`mini_workshop.gd`) on that mini, holding the sheet's weapons.
  - The automatic body follows body-changing breakthroughs named in `mini_auto.json` (a Spiderfolk becomes an Arachne only with the Arachne breakthrough).
  - Saving the character bakes the mini as before, and also writes its recipe into `mini_file.recipe` (`mini_recipe_file.gd`).
  - On the table, a parts mini is dressed in the sheet's equipped gear (`mini_equip.gd`) and plays moves (`token_mini.gd`).
  - The sheet's gear comes from the new equipped-slot data (`rules/equipment_slots.gd`, `rules/inventory.gd`).
- **Why:** players wanted a mini that matches their character without extra work, and that stays right when the gear changes. Keeping the finished `.glb` as before means his game, his Sheet Maker and older saves all still work. The recipe is extra data that his unchanged 0.28.18 ignores; we tested this.

## 2. Tokens on the table as 3D minis

- **His build:** a token shows its mini (standee or model) and plays his six clips from his rig.
- **Ours:**
  - Our minis are baked onto his own rig. His `assets/rig/person.glb` skeleton is used, and his clip names are kept, so his `TokenMini` finds everything as before.
  - Height comes from race and size (`rules/mini_height.gd`), with the feet on the base.
  - Large races take their squares (`rules/form_size.gd`).
  - Tokens get nameplates (`ui/table/token_nameplates.gd`).
- **Why:** building on his rig and clip names means his table code needed only small changes. Heights had been set per model, so a pixie and a bull could stand the same height.

## 3. Equipment showing on the mini

- **His build:** a mini is one fixed model; whatever the sheet says the character holds, the model never changes.
- **Ours:** the table re-dresses a parts mini in the equipped armour, weapons, shield and cloak (`mini_equip.gd`). It is re-dressed when the gear changes.
- **Why:** on a table, what a mini holds tells everyone at a glance what that character can do.

## 4. The moves system

- **His build:** six clips from his rig (Idle, Walk, Run, Sword_Slash, HitRecieve, Death).
- **Ours:** our own clip library per body shape lives in the pack (`moves/`, listed in `moves/moves.json`), keyed on his 62-bone skeleton.
  - `MiniAssembler.pick_moves` chooses each role (idle, walk, attack, block, dodge, miss, cast, hit, throw...) from what the hands hold.
  - A worn part can say it cannot follow raised-arm moves (`no_arms_up`), or name gentler stand-ins (`swap_moves`).
  - Hand rules decide which hand acts: a pole in the right hand is held still (`_PH` clips) while the left attacks; beside a shield the left hand throws; a light (torch, lantern, flask) never attacks or throws, and beside a gun its arm stays down (`light_keep`); two shields never throw; a light is never the guard hand; a shield or light beside a left-hand throw is held as at rest; giant scissors and twinblades are never drawn one-handed. An arm a clip does not move keeps the mini's own idle pose.
  - His Sword_Slash is kept where it fits.
  - Hosts send the move to players (`ui/table/table_net.gd`: `anim` messages). Swarms accept the same calls (`ui/table/swarm_mini.gd`).
- **Why:** one slash for every weapon looked wrong for a bow, a staff or a shield. The hand rules stop the wrong item from being swung or thrown (a shield thrown, a lantern used as a club) and stop a spear passing through the legs. Choosing moves from the hands needs no new data in character files.

## 5. Flying projectiles

- **His build:** an attack is a log line and a number.
- **Ours:**
  - `ui/table/projectiles.gd` flies the arrow, bolt, bullet, thrown weapon or flask from attacker to target. `bow_gear.gd` draws the bowstring.
  - The thrown item is hidden in the hand while its copy flies.
  - Players see the same shots (`shot` messages).
- **Why:** it makes ranged and thrown attacks readable on the table.

## 6. Combat and ability rule fixes

- **His build:** about 40 ability entries, the Girtablilu stinger, armour penalties, the Longsword grip, Armor Pierce and the wand element behaved differently from the rulebook text he ships.
- **Ours:** each follows the text. See FIXES.md for the list. The changes are in `data/ability_effects.json`, `data/reaction_triggers.json`, `rules/abilities.gd`, `rules/combat.gd`, `rules/checks.gd`, `ui/table/reactions.gd` and `ui/table/ai_director.gd` (the AI respects the new area rules).
- **Why:** players noticed the differences at the table. Each fix has a test that fails on his version and passes on ours.

## 7. Inventory, equipped gear, weapon groups and attack cards

- **His build:**
  - Items are a list on the character, and every carried armour adds its penalty.
  - Attacks are a dropdown and a grid.
  - Crafted items have no record of their own.
- **Ours:**
  - Equipped slots (main hand, off hand, shield, armour), and a hands model of what is drawn (`rules/hands.gd`).
  - Weapon groups and their properties (`rules/weapon_groups.gd`, `data/weapon_groups.json`) and item kinds (`data/item_kinds.json`).
  - Per-copy items and an Inventory panel (`rules/inventory.gd`, `ui/table/inventory_panel.gd`), with items dropped on the map saved with the table (`rules/table_state.gd`).
  - Weapon cards on the table (`table.gd`) and an Attacks box on the printed sheet (`sheet_pages.gd`).
  - Crafting and rest handle copies, servings and Small Shells (`rules/crafting.gd`, `rules/rest.gd`).
  - Old character files load and save as before (`rules/character.gd` adds two fields).
- **Why:** the minis need to know what is in each hand, and the rulebook's weapon properties depend on it. The same data fixed the stacked-armour bug.

## 8. Menu, logging and GM tools

- **Menu** (`ui/menu/menu.gd`, `ui/mini_picker.gd`):
  - His build had a single "Make a mini from a picture" button.
  - Ours has a **Make a mini** button that offers **Build from parts** or **From a picture**. The mini picker gains **Build from parts…**.
  - Why: one door for both ways of making a mini.
- **Logging** (`ui/app_log.gd`):
  - His scrub matched the account name only in its exact case.
  - Ours also catches other cases, encoded paths and 8.3 short names.
  - Why: shared logs must never carry a player's account name.
- **GM tools** (`gm_tools.gd`, `campaign_panel.gd`):
  - His vendor auto-sold at half price, and gathering tools gave no number.
  - Ours: selling takes the price typed by the GM, there is a GM gathering bonus box (-20 to +30) and a missing-tool warning, a flask's element is fixed when bought, there is a sniper-scope Perception box, and Small Shell making at rest.
  - Why: the item texts give no numbers for these, so the GM decides. We did not invent a rule.
- **Start combat window** (`ui/table/table.gd`, `_start_combat_dialog`):
  - His build listed one "surprised" box per token with no height limit, so with many tokens the start button went off the screen.
  - Ours puts the boxes in a scroll area, at most half the screen high; with few tokens it looks the same.
  - Why: combat could not be started with 17 or more tokens on a 900-pixel-high screen. A stand-alone patch for his 0.28.18 is in `patches/`.
