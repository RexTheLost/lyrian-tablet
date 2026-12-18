# How we worked

This file is written down so that others can carry on the same way.

## The ground rules

- **One main copy, changed only by installs.** Every piece of work was done in its own copy of the game and the pack. It went into the main copy only after its pictures had been judged and its tests passed.
- **Nothing online.** We never used online play, Quick Play, the updater, online key boxes or the report Send button.
- **The rulebook is followed literally.** Where the text says something, the game does it. Where the text is silent, his behaviour stays. Open questions go to the author (see QUESTIONS-FOR-THE-AUTHOR.md).

## How an outfit is built and fitted to a body

1. **Measure the body first.** Take the neck, collar, belt, hem, boot top, ankle and sole heights, and the elbow, in that body's own units.
2. **Grow the garment from the hidden bare body.** It is one closed surface, pushed out along the body's normals and cut into colour areas. Raised bands (cuffs, collar, belt) are joined by walls, so no edge is ever open. A skirt is a separate closed solid hung from under the belt.
3. **Every point of the garment keeps the body's own skin weights** from the place it grew from, so the cloth follows the body in every move.
4. **Make a skinned file per body,** add it to `pack.json` (`fits`, `file`, `skinned`, `regions`, `tris`), and update the manifest.
5. **Where cloth truly cannot follow one of the moves,** flag it with `no_arms_up`, or list a gentler move in `swap_moves`. We never change the author's clips, and we never add bones.

## How a move is made

1. **Watch a reference.** This is a real person doing the action: a fencer's cut, an archer's draw, a throw. Note what makes it read: the weight shift, the step, where the hands are, and where the blade ends.
2. **Make our own version on our rig,** keyed on the author's 62-bone skeleton. Every bone is keyed, and the move starts and ends in his idle, so it blends with his clips.
3. **Nothing is copied** from the author's clips or from anyone else's files. A reference is only something to look at.
4. **Add the clip to the body's moves file and to `moves/moves.json`,** and tell `pick_moves` which hand contents use it.

## The checks (a fault in any of these is a plain reject)

- **Pictures of every frame.** For each move: at least five evenly spaced frames plus the most extreme one, from the front, three-quarter, side, top and table view, with close-ups of the shoulders, armpits and wrists. These are judged at full size, never as thumbnails.
- **Measured poke-through.** Scripts measure how far any body point comes through the cloth, any hand or item goes into the body, face or shield, and how far cloth stands off the body. They run on dumped poses of every frame, and the numbers go into the report.
- **Plain rejects:**
  - Anatomy: a wrong limb count, a limb through the body, a broken joint.
  - Cloth fit: any hole, spike, fin, ragged edge, poke-through, or cloth standing visibly off the body.
  - Weapon grip:
    - the wrong hand does the action;
    - the item is upside down;
    - the hand is open on the handle;
    - the item goes through the face, the body or the shield;
    - the move no longer reads as what it stands for.
  - Female bodies always wear the chest band or clothing.
- **Sword handling** follows real sword handling. Both hands go on the grip of a two-hand sword, the hands never cross, and the blade never rests along the leg. A one-hand sword idles in a low guard. Every new or changed move is judged with every weapon that can reach it. Sword and shield, the most common pair, is always checked.

## How installs are verified

1. Write the install as a script that names every file it copies or patches, with its expected checksum. Back up whatever it replaces first.
2. Take the shared lock, so that only one heavy job runs at a time.
3. Install into the main copy, then:
   - re-import the project;
   - run the full matrix (TESTS.md);
   - check the pack manifest (`pack_release.py check`).
4. **Pass** = import exit 0, matrix exit 0, 0 failed in every job, manifest 0 failed. Record the totals with the install. If any of these fails, the backup goes back.

## Rebuilding or checking the pack

- `tools/minis/pack_release.py copy <pack> <new folder>` makes a clean copy. It leaves out backups (`_*` folders, `*.before-*`) and build leftovers, writes a fresh manifest, and lists what it left out.
- `tools/minis/pack_release.py check <pack>` confirms a copy is complete and unchanged.
- Our model-building scripts (the outfit grower, the pose dumper's measuring scripts, the move-keying tools) are not in this branch. They depend on our working folders and Blender set-up. This file describes the method instead.
