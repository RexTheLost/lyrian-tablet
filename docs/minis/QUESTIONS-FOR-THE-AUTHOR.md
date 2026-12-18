# Questions for the author

These are questions only you can answer. We have not built anything for them.

## 1. Initiative ties

**What the rules data in the game says** (0.13.3, Initiative):

- Every participant rolls 1d4 and adds their initiative bonus, ranked from high to low.
- A player character acts before a grunt or heroic enemy on a tie.
- Tied player characters, or tied bosses, "may decide amongst themselves who acts first". They roll only if they are opposed or cannot agree.
- Heroic humanoid NPCs may be treated as player characters for this, if the GM sees fit.

**What the game does** (`rules/combat.gd`, `start`):

- It rolls the 1d4 as written, and puts the first shot at the top.
- On a tie, a player character goes before any non-player, bosses included.
- Every other tie is broken at once by a hidden d20.
- A character can lower its own place with Delay.

**Questions:**

1. Is the automatic d20 a deliberate choice, so the table does not stall?
2. Would a GM option help? Our suggestion: tied heroes choose their own order, and the GM can move anyone up or down the order by hand. This is only a suggestion; we have not built it and do not plan to.
3. Should a player character also beat a **boss** on a tie? The text names only grunts and heroic enemies.
4. Should heroic humanoid NPCs be able to count as player characters here, as the text allows?

## 2. Make a Small Shell at rest

The Artificer's Kit text says a shell costs "its cost in Magical Fuel". We charge 50 as a stand-in. What should it be?

## 3. Scorpionfolk

1. Does an enemy within reach (but not adjacent) count as "engaged" for Sand Ambush?
2. Does weapon poison apply to the tail sting?
3. Is "can't be Dodged" for the first attack out of Sand Ambush only?
4. Should homebrew races, such as Scorpionfolk, appear in random builds? Today 7 in 200 random Chimera builds came out Scorpionfolk, and there is no switch to turn homebrew off.

## 4. Two older rules questions

1. Can Laceration be used at 0 AP?
2. How does the Spiritual Sync refund work?

## 5. The parts pack

The full pack is about 477 MB, which is eight times the size of the repository. How would you like it kept: as a release download, a separate repository, or something else?

(The game now finds the pack by itself, from a `lyrian-mini-pack` folder beside the game or a folder chosen once with **Choose pack folder...**; `LYRIAN_MINI_PACK` still wins when it is set. If you would rather do this your own way, say so.)

## 6. Two armours and no loadout

A sheet can own two armours. When one is chosen in the loadout, only that one counts. When **no loadout is chosen**, the game still adds both penalties: in our test, a Light and a Heavy armour owned and nothing equipped gave Initiative -4 and Evasion -8, and Guard came from the last one in the list. The builder already says "Only one armour can be worn."

The rulebook says one armour at a time, but not which one counts when none is chosen. Which should it be: the first in the list, the one with the best Guard, or none until one is chosen? It is about 3 lines in `rules/character_builder.gd` once you decide.

## 7. Encounter Conclusion actions

The rulebook's Encounter Conclusion Actions list five: Draw Mana, Gather Parts, Scavenge, Second Wind and Treat Conditions. The Encounter Conclusion panel offers only Second Wind and Draw Mana (stock 0.28.18 is the same). To see it, start a fight, press End combat and look at the panel.

As a hero gets only one conclusion action, a player who wants one of the other three has no button, and the GM handles it by hand. Is leaving Gather Parts, Scavenge and Treat Conditions to the GM your choice, or would you like buttons for them? (Gather Parts would need a Survival check against the monster's tier, and Treat Conditions a kit in the inventory.) We have not changed anything here.

## 8. Bullfolk and Cowfolk minis

The race text describes Bullfolk and Cowfolk as one sub-race with "extreme sexual dimorphism": Bullfolk are the big males and Cowfolk the short, curvy females. The creator still lets a player pick Man or Woman for either name.

Our automatic mini follows the Man or Woman pick: Man gets the big bull body, Woman the standard female body with short horns, whichever name was picked.

1. Should the name decide the body instead (Bullfolk always big, Cowfolk always short), or the Man or Woman pick, as now?
2. Should the creator offer Woman for Bullfolk and Man for Cowfolk at all?
