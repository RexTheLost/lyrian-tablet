# Known issues

This is a working copy. Below is an honest list of what is still wrong or unfinished.

## Models, outfits and moves

**Verbose Barred is actively working on the models and outfits. They are listed here so that you know about them, not for you to fix.** Each later update replaces the affected pack files.

*This section changes with every update. Items marked "round 3" may already be gone.*

| Where | What you will see | Status |
|---|---|---|
| Bull, fighter outfit | All two-hand attacks play the low rising cut for now. This is a stand-in, because the other cuts tore the cloth. | Still being worked on by Verbose Barred |
| Bull, fighter outfit | In the two-hand guard (about 0.5 s) and the rising cut (0.75-0.8 s), the sleeve ring rises to a red point at the chest. There are small white chips at the top of the skirt slit. The cause is the left arm sitting 25-30 mm inside the chest in those poses. | Still being worked on (sword moves, round 3) |
| Bull, fighter outfit | A small step in the sleeve ring in the lob and underhand throws (left hand). | Still being worked on |
| Bear, fighter outfit (older version) | Saw-tooth sleeve tops on both arms in every frame. White shards at the right shoulder in the walk and the sword hit reaction. Small white tears on the chest at idle. This outfit plays no raised-arm moves. | Still being worked on by Verbose Barred |
| Heavy woman, fighter outfit (older version) | Saw-tooth sleeve tops, a torn shirt hem at the belt, pinholes in the right sleeve, ragged sleeve ends in the area cast and the cheer, and a red wedge at the left chest in the descending two-hand cut. The chest is always covered. | Still being worked on by Verbose Barred |
| Heavy man, fighter outfit (older version) | Ragged sleeve tops, a torn hem, gaps above the boots. | Still being worked on by Verbose Barred |
| Boar, fighter outfit | Beside a shield (light attack with guard, hit reaction), the bare right fist shows behind the cuff, by up to about 5 cm. | Still being worked on (cuff fix ready, not yet in) |
| All five big bodies | The two-hand thrust now has a shorter step and higher hips, so the knees no longer tear the bull's fighter skirt. A thin pale sliver still shows at the top of the skirt slit above the front knee (right hand, about 0.4 and 0.6 s). With the left hand the guard stance itself pokes the skirt slightly (under 1 cm). Only the bull in the fighter outfit was measured; the other four bodies in their own outfits were not checked with the new thrust. The bull does not play the thrust at present. | Still being worked on by Verbose Barred |
| All five big bodies | In the two-hand guard and every move that starts or ends in it (guard walk, block, hit, draw, two-hand cast, miss, two-hand throw), the left upper arm and forearm sink into the chest and belly by about 3 to 6 cm. The left-hand versions show the same with the right arm. | Still being worked on by Verbose Barred |
| All five big bodies | In the wind-up of the heavy cut and the sweep (about 0.17-0.42 s), the left forearm passes through the chest. | Still being worked on by Verbose Barred |
| Bull, fighter outfit | The two-hand sweep, cast, heavy cut, hit and block push the skirt out by about 1 to 1.5 cm (measured only, not looked at). | Still being worked on by Verbose Barred |
| Any body, shield in the right hand | While the left hand throws, the shield sits inside the chest. Measured, not looked at by eye; the pictures at two moments show the shield held in front. | Still being worked on by Verbose Barred |
| Any body, pole or light in the right hand | The left hand drawing a big weapon (giant scissors, twinblade) beside it: the weapon passes into the body. Measured, not looked at by eye. | Still being worked on by Verbose Barred |
| Any body, flask or lantern beside a gun or hand cannon | In the shot the flask sits inside the body. The bow, crossbow and pistol looked right; the cannon was not pictured. | Still being worked on by Verbose Barred |
| Any body, a light or shield beside a weapon | Some other moves (mostly the hit reaction) measure worse than before the hand changes. Likely cause: the held arm now takes the mini's own idle pose; not proven. | Still being worked on by Verbose Barred |
| Any body, two shields | The cast move puts one shield through the other. | Still being worked on by Verbose Barred |
| Spider woman | A spear or staff top passes through her back spider legs in the held moves. | Still being worked on by Verbose Barred |
| Bull, armour plate | A twinblade's lower blade sits inside the plate in the held moves. | Still being worked on by Verbose Barred |
| Lamia | In the death move the spear shaft crosses the tail. The man's walk lets a left-hand axe hang in front of the tail. | Still being worked on by Verbose Barred |
| Any body, musket | At rest, the muzzle reaches the ground by the foot. | Still being worked on by Verbose Barred |
| Lantern | The lantern item shows as a blue bottle. | Still being worked on by Verbose Barred |
| Any body | Holds for some weapons are still simple: an axe, mace or dagger just hangs at rest. | Planned |
| Centaur, Arachne | No sword move into the horse body yet; Arachne's strike and down pose are basic. | Planned |

What each big body plays with a two-hand blade in the fighter outfit today:

- Bull: rising cut for every attack.
- Bear: thrust and rising cut in turn, because the outfit plays no raised-arm moves.
- Heavy woman, heavy man, boar: descending cut, level cut and thrust.

## Code and data

| Where | What | Status |
|---|---|---|
| Normal start (F5) | The game uses the small stand-in pack unless it is started through `tools/private_play.gd` with `LYRIAN_MINI_PACK` set. A setting inside the game for the pack folder would be friendlier. | Open: the author may prefer his own way |
| Rest: make a Small Shell | Costs 50 Magical Fuel. The item text says "its cost in Magical Fuel" without a number, so 50 is our stand-in. | Question for the author |
| GM tools | The gathering bonus (-20 to +30) and the typed sale price are GM choices, because the item texts give no numbers. | By design; open to the author's ruling |
| Stinger card | Not checked: whether the Girtablilu card still shows 5 ft while the engine uses 10. | Not checked |
| Recipe in his unchanged game | Proven once on an untouched copy of his 0.28.18 (8 checks). That test is not in this branch, because it needs a second copy of his game. | Done; not repeatable from this branch alone |
| Battery test | The 27-character battery needs character files that are not shipped. Without them the job is skipped. | By design |
| `ui/mini_workshop/mini_auto.json` | This table is written by one of our scripts from our judging records. Neither the script nor the records are in this branch, so edit the JSON by hand. | Open |
| Builder: Edit this mini | Opens the builder with both hands empty. The weapon from the sheet is not passed in, so "Try its moves" attacks with fists. After "Use this mini" the creator shows the weapon again. | Being fixed |
| Automatic mini: Spiderfolk | A plain Spiderfolk, without the Arachne breakthrough, gets the half-spider Arachne body instead of the two-legged spider body. There is no male two-legged spider body yet. | Being fixed |
| Builder pictures | 25 of the 34 hand parts (great axe, musket, great shield, flask, pistol...) and 2 heavy-armour outfits show only a text name in the grid, with no picture. | Still being worked on by Verbose Barred |
| Quit after the table | About 546 objects are reported as leaked at Quit after a table with parts minis was open. No effect was seen in play. It may grow over a long session that goes back and forth to the table. | Open |
| Online play | Never tested with minis between two computers. The move and shot messages are tested only inside one game. | Not tested |
