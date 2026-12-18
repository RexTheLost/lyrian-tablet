# What we added (what a player or GM sees)

Each section gives a short description, and a picture where we have a good one. All pictures come from the game itself, captured by test scripts.

## 1. The mini builder

Open it from Main menu > **Make a mini** > **Build from parts**. It is also on the mini picker (**Build from parts…**) and in the character creator (**Edit this mini**).

- Pick a body (15 in the full pack), then an outfit, armour, hair, ears, horns, tail, wings, cloak, hat, back gear, belt, and what each hand holds.
- Parts that cannot go together are kept apart. For example, a helmet hides long hair instead of letting it poke through.
- You can save to **My minis**, or use the mini on a token straight away.

![The builder's parts tab, with Try its moves](pictures/builder-parts-try-moves.png)

## 2. Turn, zoom and Try its moves

The mini stays in view on the left the whole time, with Left, Right, Closer, Farther, Look up, Look down, Reset and Spin buttons.

**Try its moves** plays Stand, Walk, Attack, Block, Cast a spell, Take a hit and Fall down. The moves follow what the hands hold: in the picture above, a bow is held in the left hand, so the mini shoots the bow.

## 3. The colour screen

The **Colour** tab paints each area of the mini: skin, hair, eyes, cloth (two or three), leather, metal (two), wood, bone, gem and glow. You can paint the whole figure or one piece.

- There are swatches for each kind of area, a custom colour, Undo and Redo.
- There are 15 ready-made colour sets, plus Random colours, Original colours and Grey resin.
- The colours show on the table exactly as in the builder.

![The colour screen](pictures/colour-screen.png)

## 4. An automatic starting mini, live in the character creator

A new character gets a mini without anyone opening the builder. The mini is built from race and sub-race, figure, main class and gear.

- It shows on the right of the creator at every step and changes as you choose.
- **Different look** gives another person of the same race.
- **Edit this mini** opens the builder with that mini in it.
- **Try a move…** plays its moves.
- Anything the player picked by hand is never replaced automatically.

![The creator with its live mini](pictures/creator-live-mini.png)

![Twelve characters and the minis they got automatically](pictures/automatic-minis.png)

## 5. The mini's recipe travels inside the character file

A mini built from parts saves its recipe inside the character file: the parts, colours and pack version.

- On another computer, the mini can be shown, dressed in the character's gear, edited and recoloured.
- The author's unchanged game still opens such a file; it simply ignores the recipe.

## 6. Minis on the table hold their gear and move

On the table, a parts mini wears the character's equipped armour and holds its weapons and shield.

- When it attacks, blocks, dodges, misses, casts or is hit, it plays a move that fits what it holds: one-hand sword, two-hand sword, sword and shield, spear, staff, axe, bow, pistol, musket, wand, flask, and others.
- A host's table sends the moves to the players' tables.
- The hands follow simple rules. A spear or staff in the right hand is held upright at the side while the left hand attacks. Beside a shield, the left hand throws. A torch, lantern or flask is never swung, thrown or raised as a guard; the weapon in the other hand moves instead, and the light stays low. Two shields never throw.

![A mini with sword and shield on the table](pictures/table-mini-sword-shield.png)

## 7. Throws and flying shots

Arrows, crossbow bolts, bullets, thrown weapons and flasks fly from the attacker to the target.

- A thrown weapon leaves the hand while its copy is in the air.
- Bows show their string.

## 8. Hats that fit every hair

The circlet, goggles, headband, open helmet, travel hat and wizard hat are fitted to every hair style and to the bald head. They also fit ears, horns and the long bodies.

- The open helmet hides hair that would poke through it.

![Every hair with every hat, from the front](pictures/hats-every-hair.png)

## 9. Two-hand sword moves on the big bodies

The heavy man, heavy woman, bull, bear and boar have their own two-hand sword set: guard, walk, descending cut, level cut, rising cut, thrust, parry and hit.

- The thrust has a short step and high hips, so the knees stay inside a skirt.
- Some outfits cannot follow some of these moves yet. Those outfits play a gentler move instead; see KNOWN-ISSUES.

## 10. Minis sized by race

Mini height follows race and size category, from the pixie (about a third of a human) up to the centaur and Arachne. Feet stand on the base, in the preview and on the table.

- Large races such as Arachne, Centaur and Lamia take their 2x2 squares.
- Tokens get nameplates.

## 11. Inventory, equipped gear and weapon cards

- Characters equip their main hand, off hand, shield and armour, in the creator and at the table.
- Only the worn armour counts toward penalties.
- The table shows weapon cards, which replace the dropdown. Weapon-group properties (Versatile grip, Keen, Overpower, Armor Pierce and others) apply, and each card says so.
- An **Inventory** panel groups items by kind, keeps crafted copies with their own mods, and lets items be dropped on the map and picked up.
- The printed sheet gets an Attacks box.
- GM tools gain a gathering bonus box, Small Shell making at rest, and selling at a typed price.

## 12. Table fixes and clearer cards

- The turn bar refreshes when a table is loaded.
- Placing an area ability says its shape, size and who it hits.
- Weapon-card text uses a readable brown ink.

![The top line while placing an area ability](pictures/table-area-ability.png)

## 13. Rules fixes

About 40 class-ability cards and several reactions now follow their rule text, and the log's privacy scrub is stronger. See FIXES.md.

## 14. Added on 2026-12-18

- **The game finds the full parts pack by itself.** Put the pack folder, named `lyrian-mini-pack`, beside the game, or choose it once inside the game. While the small stand-in pack is in use, the builder and the creator's mini column say so and offer **Choose pack folder...**. The choice is checked, remembered and used at once. New file: `ui/mini_workshop/mini_pack_folder.gd`.
- **Safer saves.** The table and campaign files are written to a temporary file first and then swapped in, and one backup is kept beside each (`<name>.bak`). If the game ever leaves a broken file, the GM can restore the `.bak` by hand. The campaign autosave skips files that have not changed, and a failed save shows once in the table log. New file: `rules/safe_file.gd`.
- **The move outline matches the click.** The blue outline no longer offers squares across a rise of 10 ft or more that the click would refuse; it goes around the rise instead.
- **Laceration Injury and Sickened work as written.** See FIXES.md, entries 36 and 37.
- **The GM's table when hosting** does less work, and now shows the same as the players' tables: an attacker stays turned toward its target, and a mini that loses HP plays its hit reaction.
- **A character keeps its mini** when the table saves its file, so the hero still has its mini on another computer.
- **No leak at Quit** after the table, and no engine error on the campaign's Craft tab.

New tests (see TESTS.md): `regress_move_preview_rise`, `regress_rules_bugs_1218`, `regress_safe_saves`, `regress_host_load`, `shot_host_keep`, `regress_pack_folder`, `regress_quit_leak`, `regress_mini_kept_on_sheet_write`. Picture scripts and a scripted run, for a person to use: `shot_move_preview_rise`, `shot_pack_folder`, `shot_quit_leak`, `quit_leak_run`.
