class_name BattleMap
extends RefCounted
## The battle grid: 5 ft squares, one terrain type per square, plus movement rules.
##
## Rulebook (0.13.3): moving costs 1 AP for up to your speed; difficult terrain costs double;
## you may move through friendly/neutral characters but not enemies, and may not end in an
## occupied space; Large = 10x10 ft (2x2), Huge = 15x15 ft (3x3).
## ASSUMPTION: a diagonal step costs 5 ft like a straight one (the rulebook doesn't say), and you
## can't cut a corner past a wall or high cover.

const FEET := 5

enum T { FLOOR, WALL, DIFFICULT, LOW_COVER, HIGH_COVER, DOOR, DOOR_OPEN, WATER, SHALLOW }
const NAMES := ["Floor", "Wall", "Difficult terrain", "Low cover", "High cover", "Door (closed)", "Door (open)", "Deep water", "Shallow water"]
## Low cover (crates, a chest-high wall) can be climbed over: passable, counts as difficult.
## High cover and walls block movement.
const BLOCKING := [T.WALL, T.HIGH_COVER, T.DOOR]
const COSTLY := [T.DIFFICULT, T.LOW_COVER, T.WATER, T.SHALLOW]   # deep water: half speed unless you swim; shallow: difficult
const DEFAULT_DEPTH := 10            # a deep-water square with no depth set is 10 ft deep

const SIZE_CELLS := {"Tiny": 1, "Small": 1, "Medium": 1, "Large": 2, "Huge": 3, "Gargantuan": 4}   # Gargantuan (airships): "Huge: 15x15ft or more" -> 20x20 ft

const MAX_SIZE := 100               # the largest map side (squares)

var width := 0
var height := 0
var tiles := PackedByteArray()
var ground := PackedByteArray()      # the ground texture per square (0 = the default for its terrain)
var walls := PackedByteArray()       # the look of walls / pillars per square (0 = plain)
## Props the map editor places (3D models): {id, x, y, size, turn, rule, tint, under}. The prop's
## rule paints its squares (difficult / low cover / high cover / blocks = wall; "none" leaves them);
## `under` keeps what was there so taking the prop away puts it back.
var props: Array = []
const PROP_RULES := {"none": -1, "difficult": T.DIFFICULT, "low": T.LOW_COVER, "high": T.HIGH_COVER, "block": T.WALL}
var starts := {"party": [], "enemy": []}   # start squares the editor marks: [[x, y], ...]
var name := "Untitled map"
var wall_ft := 10                    # how high walls are for climbing onto them (GM sets per map)
## Water depth (user's design 2026-12-03): {"x,y": ft} for deep-water squares (10, 20, 30 ...);
## unset = DEFAULT_DEPTH. Shallow water has no depth (difficult terrain, you wade).
var depth := {}


func _init(w := 20, h := 14) -> void:
	width = clampi(w, 1, MAX_SIZE)
	height = clampi(h, 1, MAX_SIZE)
	tiles.resize(width * height)
	tiles.fill(T.FLOOR)
	ground.resize(width * height)
	ground.fill(0)
	walls.resize(width * height)
	walls.fill(0)


func wall_at(c: Vector2i) -> int:
	return walls[c.y * width + c.x] if in_bounds(c) else 0


func set_wall(c: Vector2i, w: int) -> void:
	if in_bounds(c):
		walls[c.y * width + c.x] = w


func ground_at(c: Vector2i) -> int:
	return ground[c.y * width + c.x] if in_bounds(c) else 0


func set_ground(c: Vector2i, g: int) -> void:
	if in_bounds(c):
		ground[c.y * width + c.x] = g


## The squares a prop covers (size x size around its square).
static func prop_cells(p: Dictionary) -> Array:
	var s := clampi(int(p.get("size", 1)), 1, 5)
	var o := Vector2i(int(p.x), int(p.y)) - Vector2i((s - 1) / 2, (s - 1) / 2)
	var out := []
	for dy in s:
		for dx in s:
			out.append(o + Vector2i(dx, dy))
	return out


## The prop covering a square (or {}).
func prop_at(c: Vector2i) -> Dictionary:
	for p in props:
		if c in prop_cells(p):
			return p
	return {}


## Places a prop; its rule paints its squares. False when a square is taken or off the map.
func add_prop(id: String, c: Vector2i, size := 1, rule := "none", turn := 0.0, tint := "") -> bool:
	var p := {"id": id, "x": c.x, "y": c.y, "size": clampi(size, 1, 5), "turn": turn, "rule": rule, "tint": tint, "under": []}
	for pc in prop_cells(p):
		if not in_bounds(pc) or not prop_at(pc).is_empty():
			return false
	var tv := int(PROP_RULES.get(rule, -1))
	if tv >= 0:
		for pc in prop_cells(p):
			(p.under as Array).append([pc.x, pc.y, terrain(pc)])
			set_terrain(pc, tv)
	props.append(p)
	return true


## Takes away the prop covering a square and puts back what was under it.
func remove_prop(c: Vector2i) -> bool:
	var p := prop_at(c)
	if p.is_empty():
		return false
	for u in p.get("under", []):
		var uc := Vector2i(int(u[0]), int(u[1]))
		if in_bounds(uc):
			set_terrain(uc, int(u[2]))
	props.erase(p)
	return true


## Changes a placed prop (size / rule / tint / turn): taken away and put back with the changes;
## when the new size doesn't fit it stays as it was. Returns the prop as it now is ({} if none).
func change_prop(c: Vector2i, changes: Dictionary) -> Dictionary:
	var old := prop_at(c)
	if old.is_empty():
		return {}
	var q: Dictionary = old.duplicate(true)
	q.merge(changes, true)
	remove_prop(c)
	if add_prop(str(q.id), Vector2i(int(q.x), int(q.y)), int(q.size), str(q.rule), float(q.turn), str(q.tint)):
		return props[-1]
	add_prop(str(old.id), Vector2i(int(old.x), int(old.y)), int(old.size), str(old.rule), float(old.turn), str(old.tint))
	return {}


## A copy with squares added (positive) or cut (negative) on each side; what's painted stays put.
func resized(left: int, right: int, top: int, bottom: int) -> BattleMap:
	var m := BattleMap.new(width + left + right, height + top + bottom)
	m.name = name
	m.wall_ft = wall_ft
	for y in height:
		for x in width:
			var nc := Vector2i(x + left, y + top)
			if m.in_bounds(nc):
				m.set_terrain(nc, terrain(Vector2i(x, y)))
				m.set_ground(nc, ground_at(Vector2i(x, y)))
				m.set_wall(nc, wall_at(Vector2i(x, y)))
	for side in starts:
		for p in starts[side]:
			var nc := Vector2i(int(p[0]) + left, int(p[1]) + top)
			if m.in_bounds(nc):
				(m.starts[side] as Array).append([nc.x, nc.y])
	for p in props:
		var q: Dictionary = p.duplicate(true)
		q.x = int(p.x) + left
		q.y = int(p.y) + top
		q.under = []
		for u in p.get("under", []):
			(q.under as Array).append([int(u[0]) + left, int(u[1]) + top, int(u[2])])
		if prop_cells(q).all(func(pc): return m.in_bounds(pc)):
			m.props.append(q)
	return m


func in_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < width and c.y < height


func terrain(c: Vector2i) -> int:
	return tiles[c.y * width + c.x] if in_bounds(c) else T.WALL


func set_terrain(c: Vector2i, t: int) -> void:
	if in_bounds(c):
		tiles[c.y * width + c.x] = t


static func size_cells(size: String) -> int:
	return SIZE_CELLS.get(size, 1)


## Squares covered by a creature whose top-left square is `c`.
func footprint(c: Vector2i, n := 1) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for dy in n:
		for dx in n:
			out.append(c + Vector2i(dx, dy))
	return out


func fits(c: Vector2i, n := 1) -> bool:
	for f in footprint(c, n):
		if not in_bounds(f) or terrain(f) in BLOCKING:
			return false
	return true


## Squeezing (rulebook Size): a creature can squeeze into a space one size smaller (a Large one
## through a 5 ft gap), as difficult terrain. True when the full footprint at `c` doesn't fit but a
## one-size-smaller square inside it does (the whole footprint still on the map).
func squeezes(c: Vector2i, n := 1) -> bool:
	if n < 2 or fits(c, n):
		return false
	for f in footprint(c, n):
		if not in_bounds(f):
			return false
	for oy in 2:
		for ox in 2:
			if fits(c + Vector2i(ox, oy), n - 1):
				return true
	return false


## Can a creature of size `n` be at `c` while moving: it fits, or squeezes in.
func passable(c: Vector2i, n := 1) -> bool:
	return fits(c, n) or squeezes(c, n)


## Climbing: walls are passable (you stand on top); high cover and closed doors still block.
func fits_climb(c: Vector2i, n := 1) -> bool:
	for f in footprint(c, n):
		if not in_bounds(f) or terrain(f) in [T.HIGH_COVER, T.DOOR]:
			return false
	return true


## Ground height under a footprint for climbing: raised ground (`h`: "x,y" -> ft) plus wall tops.
func climb_height(c: Vector2i, n: int, h: Dictionary) -> int:
	var best := -9999
	for f in footprint(c, n):
		var v := int(h.get("%d,%d" % [f.x, f.y], 0)) + (wall_ft if terrain(f) == T.WALL else 0)
		best = maxi(best, v)
	return best


## How deep the water is on `c` (0 = not deep water).
func depth_at(c: Vector2i) -> int:
	if not in_bounds(c) or terrain(c) != T.WATER:
		return 0
	return int(depth.get("%d,%d" % [c.x, c.y], DEFAULT_DEPTH))


func set_depth(c: Vector2i, ft: int) -> void:
	if ft <= 0 or ft == DEFAULT_DEPTH:
		depth.erase("%d,%d" % [c.x, c.y])
	else:
		depth["%d,%d" % [c.x, c.y]] = ft


## Feet to enter the footprint at `c` (10 if any square of it is difficult).
func enter_cost(c: Vector2i, n := 1, ignore := []) -> int:
	if n >= 2 and not fits(c, n):
		return FEET * 2       # squeezing through a smaller space: difficult terrain
	for f in footprint(c, n):
		if terrain(f) in COSTLY and not ignore.has(terrain(f)):
			return FEET * 2
	return FEET


## Squares reachable from `start` within `budget_ft`.
## `enemy_cells`: squares held by hostile creatures (can't enter);
## `other_cells`: squares held by anyone else (can pass, can't stop there).
## Returns {cell: {"cost": ft, "from": previous cell}} including start (cost 0).
## `climb` (the Climb move): {"h": {"x,y": ft} raised ground, "free": no half speed}. Walls can then be
## climbed onto (wall_ft high) and walked along; a step up or down 10 ft or more costs double.
## PRIVATE BUILD 2026-12-18 (move preview; Claude Opus): `may_step` (from, to) -> bool, when given, says
## whether a step may be taken (a walk that may not go up a 10 ft rise, TableState.steep_rise).
func reachable(start: Vector2i, budget_ft: int, n := 1, enemy_cells := {}, other_cells := {}, ignore := [], climb := {}, may_step := Callable()) -> Dictionary:
	var cl := not climb.is_empty()
	var best := {start: {"cost": 0, "from": start, "len": 0.0}}
	# cheapest first: costs are multiples of 5 ft, so buckets by cost (fast on 100x100 maps)
	var buckets := {0: [start]}
	var cost_now := 0
	var done := {}
	while cost_now <= budget_ft:
		if not buckets.has(cost_now) or (buckets[cost_now] as Array).is_empty():
			buckets.erase(cost_now)
			if buckets.is_empty():
				break
			cost_now = int(buckets.keys().min())
			continue
		var cur: Vector2i = (buckets[cost_now] as Array).pop_back()
		if done.has(cur) or int(best[cur].cost) != cost_now:
			continue
		done[cur] = true
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
				Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]:
			var nxt: Vector2i = cur + d
			if not (fits_climb(nxt, n) if cl else passable(nxt, n)):
				continue
			if d.x != 0 and d.y != 0:   # no corner cutting past blocking squares
				if cl:
					if not fits_climb(cur + Vector2i(d.x, 0), n) or not fits_climb(cur + Vector2i(0, d.y), n):
						continue
				elif not passable(cur + Vector2i(d.x, 0), n) or not passable(cur + Vector2i(0, d.y), n):
					continue
			var blocked := false
			for f in footprint(nxt, n):
				if enemy_cells.has(f):
					blocked = true
			if blocked:
				continue
			if may_step.is_valid() and not may_step.call(cur, nxt):
				continue      # PRIVATE BUILD 2026-12-18 (move preview; Claude Opus): a rise the click refuses
			var step := enter_cost(nxt, n, ignore)
			if cl and not bool(climb.get("free", false)) and absi(climb_height(nxt, n, climb.h) - climb_height(cur, n, climb.h)) >= 10:
				step *= 2      # climbing: half speed
			var cost: int = best[cur].cost + step
			if cost > budget_ft:
				continue
			# equal cost: keep the shorter-looking path (straight steps over diagonal zig-zags)
			var ln: float = float(best[cur].get("len", 0.0)) + (1.414 if d.x != 0 and d.y != 0 else 1.0)
			if best.has(nxt) and cost == int(best[nxt].cost) and not done.has(nxt) and ln < float(best[nxt].get("len", 0.0)) - 0.001:
				best[nxt]["from"] = cur
				best[nxt]["len"] = ln
				continue
			if not best.has(nxt) or cost < best[nxt].cost:
				best[nxt] = {"cost": cost, "from": cur, "len": ln}
				if not buckets.has(cost):
					buckets[cost] = []
				(buckets[cost] as Array).append(nxt)
	# you may pass through others but not stop on them
	for c in best.keys():
		if c == start:
			continue
		for f in footprint(c, n):
			if other_cells.has(f) or enemy_cells.has(f):
				best[c]["pass_only"] = true
	return best


## The path start -> goal from a reachable() result, or [] if goal isn't a valid stop.
## Line Movement: only the squares straight out from `start` (8 directions), each reached along
## its own line within `budget_ft` (so its path is the straight line). `reach` is the normal
## reachable() result (it says which squares can be entered and which are pass-only).
## PRIVATE BUILD 2026-12-18 (move preview; Claude Opus): `may_step` as in reachable(): a line stops at a step it refuses.
func straight_lines(start: Vector2i, reach: Dictionary, n := 1, budget_ft := 9999, may_step := Callable()) -> Dictionary:
	var out := {start: {"cost": 0, "from": start}}
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
			Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]:
		var prev: Vector2i = start
		var c: Vector2i = start + d
		var cost := 0
		while reach.has(c):
			if may_step.is_valid() and not may_step.call(prev, c):
				break      # PRIVATE BUILD 2026-12-18 (move preview; Claude Opus)
			cost += enter_cost(c, n)
			if cost > budget_ft:
				break
			out[c] = {"cost": cost, "from": prev}
			if reach[c].get("pass_only", false):
				out[c]["pass_only"] = true
			prev = c
			c += d
	return out


static func path_to(reach: Dictionary, goal: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if not reach.has(goal) or reach[goal].get("pass_only", false):
		return out
	var c := goal
	out.append(c)
	while reach[c].from != c:
		c = reach[c].from
		out.push_front(c)
	return out


## Checks a hand-drawn path (manual movement): `cells` are the squares after `start`, each one
## step (8 directions) from the last, no corner cutting past blocked squares, never into an enemy,
## and the last square a legal stop. Returns {ok, why, cost, costs} (costs[i] = ft spent up to cells[i]).
func check_path(start: Vector2i, cells: Array, n := 1, enemy_cells := {}, other_cells := {}, ignore := []) -> Dictionary:
	var costs: Array[int] = []
	var cur := start
	var total := 0
	for v in cells:
		var nxt: Vector2i = v
		var d := nxt - cur
		if maxi(absi(d.x), absi(d.y)) != 1:
			return {"ok": false, "why": "the path skips a square", "cost": total, "costs": costs}
		if not passable(nxt, n):
			return {"ok": false, "why": "something blocks the way", "cost": total, "costs": costs}
		if d.x != 0 and d.y != 0 and (not passable(cur + Vector2i(d.x, 0), n) or not passable(cur + Vector2i(0, d.y), n)):
			return {"ok": false, "why": "can't cut the corner there", "cost": total, "costs": costs}
		for f in footprint(nxt, n):
			if enemy_cells.has(f):
				return {"ok": false, "why": "an enemy is in the way", "cost": total, "costs": costs}
		total += enter_cost(nxt, n, ignore)
		costs.append(total)
		cur = nxt
	if not cells.is_empty():
		for f in footprint(cur, n):
			if other_cells.has(f) or enemy_cells.has(f):
				return {"ok": false, "why": "can't stop on another creature", "cost": total, "costs": costs}
	return {"ok": true, "why": "", "cost": total, "costs": costs}


## Cheapest stretch from `start` to `goal` within `budget_ft` (squares after `start`; [] if none).
## Unlike path_to the goal may be a square you can only pass through (a waypoint on an ally).
func segment(start: Vector2i, goal: Vector2i, budget_ft: int, n := 1, enemy_cells := {}, other_cells := {}, ignore := []) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if goal == start or budget_ft <= 0:
		return out
	var r := reachable(start, budget_ft, n, enemy_cells, other_cells, ignore)
	if not r.has(goal):
		return out
	var c := goal
	while c != start:
		out.push_front(c)
		c = r[c].from
	return out


## Move actions (1 AP each) needed to cover `feet` at `speed`.
static func move_actions(feet: int, speed: int) -> int:
	return 0 if feet <= 0 else int(ceil(float(feet) / maxi(1, speed)))


func to_dict() -> Dictionary:
	return {"name": name, "width": width, "height": height, "tiles": Marshalls.raw_to_base64(tiles),
		"ground": Marshalls.raw_to_base64(ground), "walls": Marshalls.raw_to_base64(walls), "starts": starts, "props": props, "wall_ft": wall_ft, "depth": depth}


static func from_dict(d: Dictionary) -> BattleMap:
	var m := BattleMap.new(int(d.width), int(d.height))
	m.name = str(d.get("name", "Untitled map"))
	m.wall_ft = int(d.get("wall_ft", 10))
	var dp = d.get("depth", {})
	if dp is Dictionary:
		for k in dp:
			m.depth[str(k)] = int(dp[k])
	var raw := Marshalls.base64_to_raw(str(d.get("tiles", "")))
	if raw.size() == m.tiles.size():
		m.tiles = raw
	var gr := Marshalls.base64_to_raw(str(d.get("ground", "")))
	if gr.size() == m.ground.size():
		m.ground = gr
	var wl := Marshalls.base64_to_raw(str(d.get("walls", "")))
	if wl.size() == m.walls.size():
		m.walls = wl
	var pr = d.get("props", [])
	if pr is Array:
		for p in pr:
			if p is Dictionary and p.has("id"):
				m.props.append((p as Dictionary).duplicate(true))
	var st = d.get("starts", {})
	if st is Dictionary:
		for side in ["party", "enemy"]:
			for p in st.get(side, []):
				(m.starts[side] as Array).append([int(p[0]), int(p[1])])
	return m


## A small test arena: walls around a courtyard, crates (low cover), pillars (high cover),
## and a muddy patch (difficult terrain).
static func demo() -> BattleMap:
	var m := BattleMap.new(24, 16)
	m.name = "Courtyard"
	for x in m.width:
		m.set_terrain(Vector2i(x, 0), T.WALL)
		m.set_terrain(Vector2i(x, m.height - 1), T.WALL)
	for y in m.height:
		m.set_terrain(Vector2i(0, y), T.WALL)
		m.set_terrain(Vector2i(m.width - 1, y), T.WALL)
	for y in [6, 7, 8, 9]:   # gates in the side walls
		m.set_terrain(Vector2i(0, y), T.FLOOR)
		m.set_terrain(Vector2i(m.width - 1, y), T.FLOOR)
	for x in range(9, 15):   # inner wall with a gap
		if x != 12:
			m.set_terrain(Vector2i(x, 4), T.WALL)
	for c in [Vector2i(6, 6), Vector2i(17, 9), Vector2i(6, 11), Vector2i(17, 3)]:
		m.set_terrain(c, T.HIGH_COVER)
	for c in [Vector2i(10, 8), Vector2i(11, 8), Vector2i(13, 10), Vector2i(4, 3), Vector2i(19, 12), Vector2i(20, 12)]:
		m.set_terrain(c, T.LOW_COVER)
	for y in range(10, 14):
		for x in range(9, 13):
			m.set_terrain(Vector2i(x, y), T.DIFFICULT)
	return m
