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
23. (Not checked: whether the stinger card still shows 5 ft for a Girtablilu while the engine uses 10.)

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

## Bugs we found in your game, not changed here

1. **Start combat with many tokens: FIXED in this package.** With 17 tokens on a 1600x900 screen, the Start combat window grew taller than the screen, and the "Roll initiative and start" button ended up off the bottom edge, so combat could not start. Stock 0.28.18 does the same.
   - Fix (`_start_combat_dialog` in `ui/table/table.gd`, 8 lines added, 1 changed): the "surprised" boxes sit in a scroll area, at most half the screen high. With few tokens the window looks exactly as before.
   - If you want only this fix: `docs/minis/patches/start-combat-scroll_for-0.28.18.patch` applies to your untouched 0.28.18 (`git apply`, offset -283 lines). It depends on nothing of ours and also adds its window test.
   - Test: `tests/shot_start_combat_many.gd` (17 and 40 tokens, two screen sizes).
2. **Renaming a saved hero writes a second file** (`save_path_for` in `ui/creator/creator.gd`). Both files then show in the list. This may be intended.
3. **18 objects and 16 textures are reported as leaked at Quit** from the main menu. Stock prints the same lines. It is log noise only.

## Earlier fixes he already took

His 0.28.16 (commit e159d8e) already includes our first fix package, about 20 fixes and 8 test files (`tests/regress_*_patch.gd`, `tests/test_basic_attack_fixes.gd`, `tests/test_thrown_ranges.gd`). They are not repeated here.
