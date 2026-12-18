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

The full pack is about 477 MB, which is eight times the size of the repository. How would you like it kept: as a release download, a separate repository, or something else? Should the game have a setting for the pack folder, instead of the `LYRIAN_MINI_PACK` variable?
