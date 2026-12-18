# Fixes to bugs in the original code (v0.28.18)

Every fix below has a test in `tests/` (see TESTS.md). Each entry gives the file, what was wrong, how a player sees it, and what we changed. Line numbers are left out because they move between versions.

Some fixes came from reading the rulebook text that ships with the game (`data/rules/0.13.3/`). Where the rulebook is silent, we left his behaviour alone.

## Class abilities (`data/ability_effects.json`, `rules/abilities.gd`, `rules/combat.gd`, `rules/checks.gd`)

1. **Unmoving Mountain** never worked.
   - Wrong: its entry pointed at the id `earth-stance` instead of `steadfast-earth-stance`. Also, an unblocked hit always did at least 1 damage, so Guard could never bring it to 0.
   - Changed: the id is corrected, and a `no_floor` option lets Guard alone reduce such a hit to 0.
2. **Ki Sense** made every hidden creature within 40 ft visible.
   - Changed: they stay hidden. The user learns a rough direction, and those creatures lose Trick Attack and stealth bonuses against the user.
3. **Delayed Hit** landed at once, with a note to undo it by hand.
   - Changed: the hit is held and lands at the start of the user's next turn.
4. **Devil's Blow** always had Full Pierce, and a natural 1 did not backfire.
   - Changed: on a natural 1 the user takes the damage roll as full-pierce damage.
5. **Vengeance**, **Deckbreaker**, **Tsubame Gaeshi**, **Divine Smite**, **Divine Judgement** and **Dark Bolt** got conditional keywords (Lock On, Sure Hit, Full Pierce, maximum damage) all the time.
   - Changed: each gets them only when its text's condition holds, or, for Dark Bolt, when the cost is paid.
6. **Call to Grace** worked as a self-reaction whenever you had Sanctify.
   - Changed: it answers a Sanctified enemy attacking an ally (`data/reaction_triggers.json`). It heals 3 + Focus, and the attacker loses 1 Sanctify.
7. **Molten Domain** triggered on ending a turn inside it.
   - Changed: it triggers on willingly leaving or passing through, as its text says.
8. **Starfall**, **Purification Circle**, **Radiant Halo** and **Lightning Lariat** were resolved by hand or as "pick targets".
   - Changed: they are placed on the map. Starfall's attacks land at the start of the caster's next turn. Lariat runs in a straight line to the target.
9. **Secret Art: Beaver Timber Fang** was a Light hit plus Prone as plain effects.
   - Changed: a Heavy attack, then a Sure Hit Light attack that knocks the target Prone.
10. **Offbeat Recovery** used a flat 60 ft range.
    - Changed: it uses the user's Idol Song range.
11. **Rapid Correction** and **Offbeat Recovery** were offered after any miss, wasting RP.
    - Changed: they are offered only when they could turn the miss into a hit.
12. **Unbalanced** was ignored on ability attacks and on the free dual-wield Light attack.
    - Changed: +1 AP, shown on the card.
13. **Summon Animal** had no lockout when the animal died.
    - Changed: it cannot be used again that encounter.

## Weapons and armour (`rules/combat.gd`, `rules/character_builder.gd`, `rules/wand_property.gd`)

14. **Two owned armours added both penalties.**
    - Changed: only the worn armour (and shield) counts.
    - Still open: when a sheet owns two armours and no loadout is chosen, both penalties still add up. The rulebook does not say which armour counts then; see QUESTIONS-FOR-THE-AUTHOR.md.
15. **The Longsword (one- or two-handed) was always two-handed.**
    - Changed: Versatile grip. One hand gives +4 Block; two hands give the Heavy damage.
16. **Armor Pierce** (musket, crossbows) was not applied.
    - Changed: ranged attacks within range ignore that many Guard points.
17. **A wand's element** came from the weapon, ignoring its built-in and mastered elements.
    - Changed: the wand fires a chosen built-in or mastered element. A thrown wand is physical.
18. **Opportunity attacks** used the character's general reach and allowed a ranged weapon.
    - Changed: they use the held melee weapon's real reach.
19. **Artifice reload** cost 1 AP and used no shell.
    - Changed: 2 AP and a Small Shell. Artifice guns deal their stated damage type.

## Scorpionfolk / Girtablilu (new in his 0.28.16 and 0.28.17)

20. **The 10 ft Venom Stinger counted as a ranged attack.** It provoked opportunity attacks even against an adjacent target, and weapon-poison handling was skipped.
    - Changed: it is melee with 10 ft reach.
21. **Venom** did not respect Poison resistance (the strike's own damage was typed poison instead). Stung on its own turn, a target took the tick at the end of that same turn.
    - Changed: both follow the text.
22. **Sand Ambush** was allowed while engaged and did not end on moving.
    - Changed: both follow the text.
    - The Girtablilu's -10 also applies to climbing, not only to swimming.
23. **The stinger card** was checked on 2026-12-18 and is already right: it shows 10 ft for a Girtablilu and 5 ft for a plain Scorpionfolk, the same numbers the engine uses (test: scorpionfolk). Nothing was changed.

## Reactions (`ui/table/reactions.gd`)

24. Reaction moves skipped "leave" zones (Molten Domain).
25. A reach-melee strike was called ranged.
26. Thread of Triumph never used up the thread on a critical hit, and never offered its giver Haste.

## Privacy of shared logs (`ui/app_log.gd`)

27. The account-name scrub missed the name in other letter cases, in `%`-encoded paths and `file:///` links, and in Windows 8.3 short names (for example `NAME~1`). Those forms could leak the Windows user name into a shared log.
    - Changed: all of these are scrubbed.
    - The test `tests/regress_log_privacy.gd` uses made-up names.

## Table and sheet (`ui/table/table.gd`, `ui/sheet/sheet_pages.gd`)

28. **The turn bar** kept the old table's names after loading another table, and showed no bar for a loaded fight.
    - Changed: it is refreshed on load.
29. **Placing an area ability**: the top line said "choose targets, then Confirm" and never named the area.
    - Changed: it gives the shape, the size and who is affected.
30. **Weapon-card text** was pale and hard to read on the parchment.
    - Changed: it is now brown ink.
31. **Snatch** could steal any carried item.
    - Changed: only a one-handed item that is being drawn or sheathed.
32. **"-0 accuracy" lines** were logged.
    - Changed: they are no longer logged.
33. **The printed sheet** listed only items bought in the creator, not GM gifts. Long ability lists could also run past the footer.
    - Changed: both are fixed.
34. **Large races** (Arachne, Centaur, Lamia) were placed at their listed size instead of Large.
    - Changed: `rules/form_size.gd` sets the size, and loaded tables grow such tokens.

## Fixes made on 2026-12-18

These came from a reading of the code (2026-12-17) and two click-through bug sweeps (2026-12-18). Each entry says what was wrong, how to see it, what changed, the test, and what was not done. Every changed block in your files is marked `PRIVATE BUILD 2026-12-18`. The code was written by Claude Opus, except entry 43 (Claude Fable).

The per-file diffs of today's changes to your files are in `patches/2026-12-18/` (see "Today's diffs" at the end of this section).

35. **The blue move outline offered squares the click then refused.** (`rules/table_state.gd`, `rules/battle_map.gd`, `ui/table/table.gd`)
    - Wrong: the outline for a normal move ignored raised ground. It showed squares across a rise of 10 ft or more, and clicking one gave "A 10 ft rise: ... would need to climb".
    - How to see it: on a map with a 10 ft band of raised ground, select a walker and look at the outline. In our test picture, 36 of the 131 offered squares were on the rise.
    - Changed: the click's height test now lives in one place (`steep_rise` in `table_state.gd`; `rises_stop` and `rise_refusal` in `table.gd`), and the outline uses it. The path search goes around a rise instead of across it, so a square you can reach by a detour is still offered, at the detour's cost. The click allows exactly what it allowed before and gives the same message. A joined player's move gets the same outline.
    - Unchanged: flyers, the Climbing condition, climbers, a staff, chess-piece moves, the Climb move and the GM are not limited, as before. Going down is never refused. Climbing costs, difficult ground, the drawing and saves are untouched.
    - Test: `tests/regress_move_preview_rise.gd` (12 small maps; every offered square must be accepted by the click, and every square the click accepts must be offered at the right cost). Old code: 883 failed. New code: 5,217 passed, 0 failed.
    - Not done: teleport moves (the click tests their straight path; their outline is not changed), hand-drawn paths, the AI's move choice and reactions (they still use the plain reach, so an AI walking at a 10 ft rise can still be refused, as before), and swimmers (the click does not exempt them, so neither does the outline). An older mismatch is left alone: outside a fight, Climb picked in the Move list shows the climb outline, but the click then moves as a normal move.
36. **Laceration Injury opens when the last AP is spent.** (`rules/combat.gd`, `rules/abilities.gd`, `ui/table/table.gd`)
    - Wrong: the rulebook says you "immediately" take 1d6 true damage when you use all of your available AP in a turn. `rules/combat.gd` checked this at the end of the turn instead, and also when AP had dropped to 0 through Daze or Stun.
    - How to see it: give a character a Laceration Injury in a fight and spend its last AP on an attack. Before, nothing happened until the end of the turn.
    - Changed: `spend_ap` and the ability cost in `rules/abilities.gd` call `laceration_spent`, which deals the 1d6 the moment a paid action spends the last AP, once per turn. Free actions and reactions spend no AP, so they never open it; neither does AP taken away by an effect, nor an upkeep paid at the start of the turn. Three extra-AP choices in `ui/table/table.gd` (Heavy or Precise on a 1 AP ability, Overcharge) now pay through `spend_ap` too, and `cmb()` hands the combat object the table's log so the line shows up.
    - Our readings: a reaction uses only RP, so it cannot open it. "In a turn" is read as once per turn: one 1d6 even if AP comes back and is spent again.
    - Test: `tests/regress_rules_bugs_1218.gd` (job rules-bugs-1218, 42 checks, shared with entry 37).
37. **Sickened now lowers rolls.** (`rules/combat.gd`, `rules/abilities.gd`, `ui/table/table.gd`)
    - Wrong: the keyword says Focus, Power, Agility and Toughness are treated as 1 lower when making a roll that uses them. The game only showed a label.
    - How to see it: make a character Sickened and attack. The accuracy and damage were the same as without it.
    - Changed: attacks roll 1 lower to hit (2 for Precise) and 1 lower damage (2 for Heavy) where Power is in the roll. Saves (2d10 + Toughness) are 1 lower, in the fight and on the GM's Roll save button. Ability formulas with dice use the lower stats. Monsters too. HP, mana, RP, Evasion, Dodge, Guard, Block, Initiative, Potency and skill checks do not change, as they are not rolls of those four stats.
    - Test: `tests/regress_rules_bugs_1218.gd`. Old code: 15 failed. New code: 42 passed, 0 failed.
    - Not done: Boar Charge's extra Power, The Final Theorem's Power x levels, the Power added by one reaction, and a few other damage lines in `rules/combat.gd` do not take Sickened yet. Weight of the Mountain while Sickened removes the full Focus from accuracy, so the user loses 1 accuracy too many and gains 1 damage it should not.
38. **Saves are written safely.** (`rules/campaign.gd`, `ui/table/table.gd`, `ui/table/campaign_panel.gd`, `tests/run_tests.gd`; new `rules/safe_file.gd`)
    - Wrong: the table and campaign files were written straight over the old file. A crash or a failed write during a save could leave a broken file. A failed campaign save was dropped silently, and the 20-second autosave rewrote both campaign files even when nothing had changed.
    - How to see it: hard to see in play; the test makes the write fail on purpose (cannot open, short write, rename fails).
    - Changed: the new `rules/safe_file.gd` writes to a temporary file beside the target, checks every byte was written, copies the current file to `<name>.bak` (one backup, refreshed each save), then renames the temporary file over the target, as your creator already does. On a failure the old file is left untouched and the reason is kept. `save_table` uses it and logs the reason. `Campaign.save` and `save_scene` use it and now return an Error. The autosave skips files that have not changed, and a failed campaign save goes to the table log once, not every 20 seconds.
    - Your test suite: your campaign test removes `campaign.json` and then its folder. It now also removes `campaign.json.bak`, otherwise the folder stays and the next run fails. One line added in `tests/run_tests.gd`.
    - Test: `tests/regress_safe_saves.gd`. Old code: 20 failed. New code: 49 passed, 0 failed.
    - Not done: loading does not fall back to the `.bak` if the main file is broken (the `.bak` is there for the GM to restore by hand). About 40 other callers of `Campaign.save()` ignore the returned error; only the panel's save logs it. The map editor's own save and other writers are unchanged. On Windows, Godot's rename over an existing file may not be one step; if power is cut in that instant the target can be missing, but the `.bak` and the complete temporary file are both on disk. Not tried by hand in a game window.
39. **The GM's game does less work when hosting** (two parts). (`ui/table/table_net.gd`, `ui/table/campaign_panel.gd`, `rules/table_state.gd`, `ui/table/table.gd`)
    - Wrong, part 1: when hosting, every 0.25 s the GM's game turned the whole table, map picture included, into text and hashed it, just to see whether anything had changed. The map picture can be megabytes. The campaign's public view was also rebuilt and hashed every frame.
    - Wrong, part 2: after each action the GM's table made every token node and mini again, and reloaded every prop model, even when nothing about them had changed. A player's table already kept unchanged tokens (`apply_snapshot`).
    - Changed, part 1: the map picture is hashed again only when it is set again (`TableState.bg_rev`, counted by a setter on `bg`) or the table is swapped, and the change check leaves the picture out. The campaign's public view is checked on the same 0.25 s timer instead of every frame; a change can reach the players up to 0.25 s later than before.
    - Changed, part 2 (`table.gd`, three marked blocks): `_rebuild_tokens()` keeps the node and mini of every token whose signature (mini, size, side, name, held weapons, height and so on) did not change, and only moves and updates it (label, HP bar, rings, down state). Changed tokens are made again; removed tokens are freed. This is the same rule your player-side code already uses. `_rebuild_props()` makes the prop models again only when the prop list changed; otherwise only the fog visibility is refreshed.
    - **What the GM will see:** after an attack, the attacker's mini stays turned toward its target instead of snapping back to face forward; and a mini that loses HP plays its hit reaction on the GM's table. Players' tables already did both.
    - Measured in our copy (part 1): one change check with a 4 MB picture went from about 19.5 ms to about 0.19 ms; 60 frames of the campaign check went from 33.1 ms to 2.2 ms, and the campaign view is built 4 times a second instead of 60.
    - Tests: `tests/regress_host_load.gd` (job host-load; no network, the host's link is a stand-in that records what would be sent). Old code: 3 failed. New code: 24 passed, 0 failed. `tests/shot_host_keep.gd` (job host-keep; an off-screen window, a builder-made mini with sword and shield; start, move, attack, add and remove tokens, place and remove props). Old code: 142 passed, 4 failed (the "kept its node" and "props not remade" checks). New code: 146 passed, 0 failed.
    - Not done: your online two-game tests (`capture_net*.gd`) were not run, as they need a local relay server; nothing was tried between two computers. The hitch was not timed on a phone or headset; only correctness was checked. If new prop models are added to the catalogue during a session without the prop list changing, they show after the next prop change.
40. **Minis were never freed, so they leaked at Quit.** (`ui/user_minis.gd`)
    - Wrong: `UserMinis` keeps each generated model in a cache, as a node outside the tree, and nothing freed it. Every mini shown stayed in memory until the end.
    - How to see it: open a table with parts minis, go back to the main menu, press Quit, and read the output. With 8 minis, 294 objects were reported as leaked; with 24 minis over 3 visits to the table, 1,184.
    - Changed: two small marked edits. A small holder frees the cached model when the cache lets it go, and the cache is emptied when the program closes (Godot checks for leaks before it lets go of static variables). The cache and what it shows are unchanged.
    - Test: `tests/regress_quit_leak.gd`. Old code: 2 failed. New code: 13 passed, 0 failed. After the fix the same runs report 0 leak lines.
    - Not done: in our full run one extra object appeared once, on the second visit to the table, and none after that (2,161, then 2,162, then 2,162). We did not track down what it is. The test therefore measures growth from the second visit on; a leak on every visit would still fail it. A real click on the Quit button was not tried (the runs use the same quit call).
41. **A plain launch now finds the full parts pack.** (ours only: new `ui/mini_workshop/mini_pack_folder.gd`, `mini_workshop.gd`, `creator_mini.gd`)
    - Wrong: F5 in the editor, or the exported game, quietly used the small stand-in pack. The creator showed a bare mini and the builder had only 2 outfits.
    - Changed: the game looks, in this order, at the `LYRIAN_MINI_PACK` variable, the folder saved in its own user data, a `lyrian-mini-pack` folder (beside the project folder, beside the program, or in user data), and only then the stand-in. A folder counts only if its `pack.json` reads, lists bodies, and has pack version 0 to 2. While the stand-in is in use, the builder and the creator's mini column say "Small stand-in parts pack in use" and offer a **Choose pack folder...** button. A good folder is checked, saved and used at once, with no restart; a wrong one gives a plain reason and changes nothing. Runs started with `--script` (tests and tools) keep the stand-in, as before. No file of yours is changed.
    - Test: `tests/regress_pack_folder.gd`. Old code: 1 failed. New code: 50 passed, 0 failed.
    - Not done: the folder picker window itself was never clicked in a test; the test answers it through the same handler the window calls. The creator's notice is tested but has no picture.
42. **Character files keep their own mini when the table saves them.** (`ui/table/table.gd`, `ui/table/table_net.gd`, `ui/user_minis.gd`)
    - Wrong: a character file can carry its own mini (`mini_file`: the model and the recipe it was made from). The table took that mini off the token's copy of the sheet, on purpose. Every later save of the character file (using up an item, equipping, end-of-encounter awards, interlude actions, crafting, shopping, spending EXP) then wrote the sheet without it. The file shrank from about 1.5 MB to about 4 KB, and on another computer the hero became a bare stand-in token. Every token rebuild also printed `Parse JSON failed` for the missing mini.
    - How to see it: put a hero whose file carries its mini on the table, start a fight and drink a Healing Potion from the turn panel. The file is rewritten at once without the mini.
    - Changed: the table's sheet store (`store_sheet`, 1 line added and 1 changed) and the online "your sheet was updated" save (`_save_my_sheet`, 1 line changed) put the file's own mini back before writing, with the same bytes and recipe. A file that names a mini this computer does not have no longer prints `Parse JSON failed`; it shows the plain token with one line in the log.
    - Test: `tests/regress_mini_kept_on_sheet_write.gd`. Old code: 8 failed. New code: 43 passed, 0 failed.
    - Not done: files that already lost their mini are not repaired. The recipe lived inside `mini_file`, so nothing is left to rebuild the mini from. `Encounter.adjust_file` (no caller in the game) would still drop it.
43. **The campaign's Craft tab printed an engine error each time it opened.** (`ui/table/campaign_panel.gd`, our GM gathering bonus row)
    - Wrong: "Can't add child ... already has a parent". Our row was added to the panel twice. The row still showed and worked.
    - Changed: the second add was dropped (one line). Code: Claude Fable.
    - Test: none of its own.

**Today's diffs.** `patches/2026-12-18/` holds one folder per fix above that touches your files, with the per-file diffs exactly as they were made. Each diff was made against this branch at that moment, and the files in this branch already carry all of them. They are a record of each change, not stand-alone patches for your untouched 0.28.18: none was tried on it. The diffs for `table.gd`, `user_minis.gd` and some others keep CRLF line ends, so apply them with `patch --binary`. The mini-keep diffs name their files under an extra top folder (`feature/`), so they need `-p2`.

## Bugs we found in your game, not changed here

1. **Start combat with many tokens: FIXED in this package.** With 17 tokens on a 1600x900 screen, the Start combat window grew taller than the screen, and the "Roll initiative and start" button ended up off the bottom edge, so combat could not start. Stock 0.28.18 does the same.
   - Fix (`_start_combat_dialog` in `ui/table/table.gd`, 8 lines added, 1 changed): the "surprised" boxes sit in a scroll area, at most half the screen high. With few tokens the window looks exactly as before.
   - If you want only this fix: `docs/minis/patches/start-combat-scroll_for-0.28.18.patch` applies to your untouched 0.28.18 (`git apply`, offset -283 lines). It depends on nothing of ours and also adds its window test.
   - Test: `tests/shot_start_combat_many.gd` (17 and 40 tokens, two screen sizes).
2. **Renaming a saved hero writes a second file** (`save_path_for` in `ui/creator/creator.gd`). Both files then show in the list. This may be intended.
3. **18 objects and 16 textures are reported as leaked at Quit** from the main menu. Stock prints the same lines. It is log noise only.
   - On 2026-12-18 a real game start (menu, 400 frames, then Quit) in our copy printed no leak lines, so we could not reproduce it there. We made no patch for it. The much larger leak after a table with minis came from the model cache in `ui/user_minis.gd`, which our parts minis fill, and is fixed (entry 40).
4. **Encounter Conclusion offers only two of the rulebook's five conclusion actions** (found 2026-12-18; same code and text on stock 0.28.18).
   - How to see it: start a fight, press End combat, and look at the Encounter Conclusion panel. Each hero gets only Second Wind and Draw Mana, and the note says "one conclusion action (Second Wind or Draw Mana)".
   - The rulebook's Encounter Conclusion Actions list five: Draw Mana, Gather Parts, Scavenge, Second Wind and Treat Conditions. As a hero gets only one conclusion action, a player who wants Gather Parts, Scavenge or Treat Conditions has no button, and the GM must handle it by hand, outside the one-action limit.
   - Not changed by us. It may be your choice to leave these to the GM; see QUESTIONS-FOR-THE-AUTHOR.md.

## Earlier fixes he already took

His 0.28.16 (commit e159d8e) already includes our first fix package, about 20 fixes and 8 test files (`tests/regress_*_patch.gd`, `tests/test_basic_attack_fixes.gd`, `tests/test_thrown_ranges.gd`). They are not repeated here.
