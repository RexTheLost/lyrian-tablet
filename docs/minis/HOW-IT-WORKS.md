# How it works

The code lives in `ui/mini_workshop/`. The main pieces are:

- `mini_assembler.gd`: loads a pack, assembles and bakes a mini, and picks its moves.
- `mini_workshop.gd`: the builder window.
- `mini_parts.gd`: what fits where.
- `mini_colours.gd` and `mini_colour_tab.gd`: colours.
- `mini_equip.gd`: dressing a mini in the sheet's gear.
- `mini_auto.gd`: the automatic mini.
- `creator_mini.gd`: the panel in the creator.
- `mini_moves.gd`: Try its moves.
- `mini_recipe_file.gd`: the recipe in the character file.

## Finding the pack

- `MiniWorkshop.default_pack` takes its first value from `ui/mini_workshop/mini_pack_folder.gd` (added 2026-12-18). It checks, in order: the environment variable `LYRIAN_MINI_PACK`; the folder saved in the game's user data (`user://mini_pack.cfg`); a `lyrian-mini-pack` folder holding `pack.json`, beside the project folder, beside the program, or in user data; and last the small stand-in pack inside the repository, `res://assets/mini_parts`. A folder counts only if its `pack.json` reads, lists bodies, and has pack version 0 to 2.
- Runs started with `--script` (tests and tools) keep the stand-in and name their pack themselves.
- While the stand-in is in use, the builder and the creator's mini column show a notice and a **Choose pack folder...** button. A chosen folder is checked, saved to `user://mini_pack.cfg` and used at once.
- `tools/private_play.gd` still sets the pack from `LYRIAN_MINI_PACK` and then opens the normal main menu.
- The test launcher `tests/mini_builder_launcher.tscn` takes `--pack=<folder>`.
- Tests read `LYRIAN_MINI_PACK`, or the pack path given as an argument.
- A pack is any folder with a `pack.json` in it.

## The pack format

A pack is a folder made of:

- `pack.json`: the catalogue (below);
- `body/`, `outfit/`, `addon/`, `item/`, `hand/`, `head/`: static model files (`.glb`), one per body they fit;
- `skinned/`: the same parts bound to the body's skeleton, so they move with it (named `<kind>__<part>.<body>.glb`, plus one skinned file per body);
- `moves/`: our clip library (`moves.json` plus one `moves_*.glb` per body shape);
- `fx/`: projectiles;
- `thumbs/`: picture tiles for the builder;
- `PACK-MANIFEST.txt`: sha256, size and path of every file, used to check a copy is complete. `tools/minis/pack_release.py check <pack>` checks it; `... manifest <pack>` rewrites it.
- `PACK-BUILD.json`: a short record of when and how the copy was made.

`pack.json` holds these keys:

- `pack_version` (2 at present), `pack_name`.
- `areas`: the colour areas, as `[id, label]` pairs: skin, body2 (scales, legs, horse coat), hair, fur, eye, iris, cloth1-3, leather, metal, metal2, wood, bone, gem, glow.
- `resin`, `resin_options`, `region_defaults`: the grey "unpainted" look and the default eye colours.
- `bodies`: one entry per body id (`std_f`, `std_m`, `heavy_m`, `heavy_f`, `heavy_bull_m`, `heavy_bear_m`, `heavy_boar_m`, `lizard_m`, `lamia_f/m`, `centaur_f/m`, `arachne_f/m`, `spider_f`). Each has:
  - `name` and `file`;
  - `pieces`: head, torso, arms, hands, legs, feet;
  - `attach`: named points such as `head_top`, `forehead` and `hair`, each with a position and up and forward directions;
  - `regions` and `default_colours`;
  - `skinned`: its rigged file;
  - for some bodies, `template` (`person` or `quad`) and `anims`.
- `parts`: one entry per part id, written `<slot>/<name>` (for example `outfit/fighter` or `hand/sword`). Common keys:
  - `slot`: where it goes (outfit, hair, headgear, cloak, hand, ears, horns, tail, wings, belt, backgear...).
  - `fits`: the body ids it is made for (`"*"` = any).
  - `file`, `skinned`, `skinned_side`: model files per body, and per hand for held items.
  - `attach`: what it hangs on (`body`, `hand`, an attach point).
  - `regions` and `default_colours`: the colour areas it has.
  - `tris`: its triangle count per body.
  - `needs_hand`: the hand shape a held item needs (for example `grip`).
  - `hides`, `hides_areas`, `not_on`, `clash`, `replaces`, `bald`: rules for what cannot be shown together. For example, a helmet hides ears and horns, and a hair style can go bald under a hat.
  - `fit_hair`: per-hair fitting of a hat.
  - `no_arms_up`: the outfit cannot follow raised-arm moves on the listed bodies (or on all, if `true`), so gentler moves are played.
  - `swap_moves`: `{body_id: {clip: replacement clip}}` for moves an outfit's cloth cannot follow on that body. A key ending `_G` applies only beside a raised shield, `_RE` only while the right hand is empty, and `_G_RE` both.
  - `tags`: words that the automatic mini and the builder's filters use.
- `rig_templates`: `person` (his rig file) and `quad` (the four-legged centaur rig).

## How a mini is put together

1. A **recipe** says what to build:
   ```
   {"v": 1, "pack": 2, "body": "std_f",
    "parts": {"outfit": "outfit/fighter", "hair": "hair/hair-bob", "hand_r": "hand/sword"},
    "paint": "defaults", "colours": {"cloth1": "#2f5fae", "cloak:cloth1": "#2f8a4a"}}
   ```
2. `MiniAssembler.resolve` checks the recipe against the pack: what fits this body, what hides what, and the hand shapes items need.
3. `assemble_skinned` loads the body's skinned file and each part's skinned file for that body. They all share the body's skeleton, which is his `assets/rig/person.glb` skeleton with its bones moved to fit our body.
4. `bake_skinned` merges everything into one skinned mesh. Colour and shading go into the vertex colours. His template scene supplies the skeleton and his clips, so the result plays on his table like one of his own rigged minis.
   - If any part has no skinned file, a static bake is used instead.
5. The baked `.glb` is saved to `user://` as one of **My minis**, with its recipe kept beside it.

## How moves are chosen

`MiniAssembler.pick_moves(parts, quad, no_up, swaps)` looks at what each hand holds and returns, for each role, a list of clip names to try in order. The roles are idle, walk, attack, attack_off, block, dodge, miss, cast, hit, death, throw, lob and others.

- The item kinds are grouped in the code: one-hand swords, two-hand blades, stabbing blades, staff-like, chopping, bows, shooters, shoulder guns, pistols, swings (flask, sling), shields and bucklers.
- With a one-hand sword the mini idles in a low guard. With a shield the shield is presented. A two-hand blade gets its own guard and cuts. A bow draws and shoots.
- If a worn part is `no_arms_up` on that body, raised-arm moves are left out: a two-hand blade alternates thrust and rising cut, and casting uses the bolt.
- `swap_moves` from worn parts then replace single clips.
- Centaurs (`quad`) have their own small set.
- `moves/moves.json` says which clip file serves which body (`file_for_body`), and which attack goes with which weapon kind (`choose_attack`). His own Sword_Slash is kept where it fits.
- On the table, `token_mini.gd` plays the role for the action. The host sends `anim` and `shot` messages, so players see the same thing.

## How the recipe travels in the character file

- His character file already has `mini_file`, which holds the finished model. We add `mini_file.recipe`, plus a note of how an automatic mini was picked.
- `MiniRecipeFile.clean()` treats a recipe read from a file as untrusted:
  - Only known keys are kept: part ids of the form `slot/name`, colours of the form `#rrggbb`, paint `defaults` or `resin`.
  - There are size limits: 8 KB of text, 24 parts, 64 colours.
  - A newer format number is ignored.
  - Anything damaged is dropped, and the mini still shows as it was saved.
- His unchanged 0.28.18 opens such a file and ignores the recipe. The test `author_recipe_file.gd` proved this on an untouched copy of his game; it is not in this branch.

## How colours work

- Every part has colour **areas** (`regions`).
- The recipe's `colours` maps an area to a colour for the whole figure (`"cloth1": "#..."`), or for one piece (`"cloak:cloth1": "#..."`).
- `paint` says what lies under unset areas: the parts' own colours (`defaults`) or grey resin (`resin`).
- The builder's preview recolours live, without a new bake. Saving bakes the colours into the vertex colours. `MiniAssembler.colour_for` is the one place that decides a colour.
- The swatches and the 15 colour sets are in `mini_colours.gd`.

## The automatic mini

- `MiniAuto` builds a recipe through one table, `ui/mini_workshop/mini_auto.json`. No race or class name is written in the code.
- The person comes only from race, figure and a look number: body, skin, hair, eyes, ears, horns, tail and wings. Class and gear choose the clothes, hat and colours.
- What the character holds and wears is not in the recipe. The table dresses the mini from the sheet's gear (`mini_equip.gd`).
- The same inputs always give the same mini. The character's name is never used.
