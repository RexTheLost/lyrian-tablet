# Ideas and suggestions

These are ideas for you to take or leave. None of them is a request, and there is no hurry. You know what you want Lyrian Tablet to be; we only wrote down what we noticed while working in your code.

They come from a reading of your code on 2026-12-17. The ratings for "use to players" and "use to the GM" are our judgment, not measurements.

**Terrain, wall heights, raised ground, roofs and floors:** every idea below that touches these is only an idea for you to decide. They could change what you want the board to be, so we built none of it.

How to read the columns:

- **Difficulty:** Small = a few functions and a test. Medium = a new file, or about a week of work. Hard = it changes the core of the game.
- **Risk:** how likely it is to break something that works today.
- **Use:** High, Medium, Low or None, for the people at the table.

## Part 1. Sensible suggestions (clear gain, small cost)

These fix something that is wrong or fragile today. They do not change how the game plays.

| # | What | Difficulty | Risk | Use to players | Use to the GM | Where it stands |
|---|---|---|---|---|---|---|
| 1 | Safe saving: write a temporary file, swap it in, keep one backup, skip the autosave when nothing changed, report a failed save | Small | Low | Low (they never see it) | High (a crash during a save cannot destroy the campaign) | Done in this package (FIXES.md, entry 38) |
| 2 | Walls drawn at the map's own wall height, and minis standing on top of walls and raised ground at the real height | Small | Low to medium (drawing) | High (the picture would match the rules) | High | An idea for you. It is the first step of terrain, so we left it alone |
| 3 | The move outline stops offering squares behind a rise of 10 ft or more, which the click then refuses | Small | Low | High (no more "why can't I go there") | Medium | Done in this package (FIXES.md, entry 35) |
| 4 | The GM's game stops packing the whole table, picture included, four times a second just to see whether it changed | Small | Low | Low | Medium (High on a phone or headset host) | Done in this package (FIXES.md, entry 39) |
| 5 | The GM's game stops remaking every mini and prop after each action | Small to medium | Low to medium | Low to medium (fewer hitches) | Medium (High with many minis) | Done in this package (FIXES.md, entry 39) |
| 6 | Failed actions say why, instead of failing silently | Small | Low | Medium | Medium | An idea |
| 7 | A text-size slider, and colours that are safe for colour-blind players | Small to medium | Low | High for those who need it, None for the rest | Same | An idea |
| 8 | Dark maps redraw faster | Small to medium | Low (the picture stays the same) | Medium on dark maps | Medium | An idea. Worth measuring first: it may not be slow enough to matter |
| 9 | Fit the map picture to the grid ("this picture is N squares wide", scale, offset) | Small to medium | Low | Low | High (today the map must be made the picture's exact size first) | An idea |

## Part 2. Useful, but they are your decisions, not fixes

These would work and be useful, but each one changes something a GM would notice, or needs a ruling.

| # | What | Difficulty | Risk | Use to players | Use to the GM | Note |
|---|---|---|---|---|---|---|
| 10 | A GM "Undo last action" | Medium | Medium (character sheets, half-finished questions) | Medium | High at a live table | It fits best inside your own code |
| 11 | 3D terrain, stage 1: a height for every square, stepped blocks, a height brush, minis standing on them | Easy to medium (600 to 900 lines, mostly new files) | Medium (drawing and clicking are core) | High | High | Idea 2 is its first step. The rules barely change. Your decision; we built none of it |
| 12 | 3D terrain, stage 2: slopes under 10 ft, ramps, stairs, flatten, smooth, ready-made hills | Medium | Medium | Medium | High (map building) | Needs stage 1. Your decision; we built none of it |
| 13 | Roofs with Show, Hide and Auto, and see-through for the GM | Medium | Low to medium | High (buildings read as buildings) | Medium | Needs stage 1. Your decision; we built none of it |
| 14 | Simple enemies take their own turn | Medium | Medium | Low | High (solo play and big fights) | From an older wish list; not re-checked against 0.28.18 |

## Part 3. Brainstorming (could be done; not a suggestion yet)

| # | What | Difficulty | Practical? | Use to players | Use to the GM | Why it is only an idea |
|---|---|---|---|---|---|---|
| 15 | Rules follow the shape of the ground: uphill costs more, distance counts height, cliffs block sight | Medium | Only with rulings | High | Medium | It changes fight results, and the rulebook is silent on slopes, so it needs your ruling first. We built none of it |
| 16 | Real upper floors in buildings | Hard | Only if you want it | High | High | It changes core movement, cover, fog and clicking. We built none of it |
| 17 | A map scanner: drop in a map picture, and it finds the grid and guesses walls, floor and water | Medium (1 to 2 days for the grid, about a week with square guessing; an estimate) | Yes, as a separate tool that changes nothing in the game | None directly | High if it works (maps in minutes) | Unproven. It would need a test on about ten maps first. Heights cannot be read from a flat picture |
| 18 | Better heads for the minis (sculpted face, eyelids, hair locks) | Medium | Yes, with care | Low at table size, High in the builder's close view | Low | On the minis side, so ours to do; not now. The triangle budget and the 225 fitted hat files would need care |
| 19 | Players do not receive the map under the fog | Medium | Best done by you | Low between friends | Medium for public tables | It needs a separate copy of the map for each player |
| 20 | A first-time guide for new players | Medium | Best done by you | High for newcomers | Medium | It should be in your game's own voice |
| 21 | Splitting the one big table file into smaller files | Hard | Best done by you | None | None (High for whoever maintains the code) | Only you can do it without breaking every merge |
| 22 | Checks on real phones and headsets | Small, but needs the devices | Needs the hardware | High for those players | Medium | You built this support; we have not tried it on real devices |
