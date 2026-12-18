extends SceneTree
## PRIVATE BUILD 2026-12-18 (move preview; code: Opus): the move outline offers only squares the click
## then accepts, and every square the click would accept within the move is offered.
## Before the fix a normal move's reach ignored raised ground: the outline showed squares across a rise
## of 10 ft or more, and clicking one gave "A 10 ft rise: ... would need to climb".
## Small maps with rises of 5, 10 and 15 ft, a gap to walk around, walls (20 ft wall height), a ramp of
## 5 ft steps, a drop down from raised ground, a sunken pit, difficult ground on the way round, a Large
## creature, a flyer and a climber. For each map, both ways:
##   1. every offered square: the click's own height test accepts the path the outline would walk;
##   2. every square the click would accept within the move (a cheapest walk found here, square by
##      square, with the click's test on each walk) is offered, at that cost;
##   3. one real click (the move itself) to the farthest offered square ends there.
##   godot --headless --path <copy> --script res://tests/regress_move_preview_rise.gd
## Fails on the game from before the fix (it has no shared test; the click's test is copied below).

const W := 16
const H := 12

var passed := 0
var failed := 0
var table
var shown := 0      # FAIL lines printed for the current map (kept short)


func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		shown += 1
		if shown <= 6:
			print("FAIL: ", label)
		elif shown == 7:
			print("FAIL: ... (more on this map)")


func _initialize() -> void:
	run.call_deferred()


func frames(n: int) -> void:
	for i in n:
		await process_frame


## Fill a rectangle of raised (or sunken) ground.
func area(h: Dictionary, x0: int, y0: int, x1: int, y1: int, ft: int) -> void:
	for x in range(x0, x1 + 1):
		for y in range(y0, y1 + 1):
			h["%d,%d" % [x, y]] = ft


func maps() -> Array:
	var out := []
	var h5 := {}
	area(h5, 6, 0, 9, H - 1, 5)
	out.append({"name": "5 ft rise across the map", "h": h5})
	var h10 := {}
	area(h10, 6, 0, 9, H - 1, 10)
	out.append({"name": "10 ft rise across the map", "h": h10})
	var h15 := {}
	area(h15, 6, 0, 9, 8, 15)
	out.append({"name": "15 ft rise with a gap to walk round", "h": h15})
	out.append({"name": "10 ft rise with a gap, difficult ground in the gap", "h": _gap10(), "difficult": [[6, 9, 9, 11]]})
	var ramp := {}
	area(ramp, 4, 3, 4, 8, 5)
	area(ramp, 5, 3, 5, 8, 10)
	area(ramp, 6, 3, 6, 8, 15)
	area(ramp, 7, 3, 9, 8, 20)
	out.append({"name": "ramp of 5 ft steps up to a 20 ft top", "h": ramp, "start": Vector2i(1, 5)})
	var hw := {}
	area(hw, 4, 4, 5, 7, 10)
	out.append({"name": "walls 20 ft high beside a 10 ft rise", "h": hw, "walls": [[7, 0, 7, 9], [10, 2, 12, 2]], "wall_ft": 20})
	out.append({"name": "drop down from a 10 ft top", "h": h10, "start": Vector2i(7, 6)})
	var pit := {}
	area(pit, 5, 3, 8, 8, -10)
	out.append({"name": "sunken pit 10 ft deep", "h": pit})
	out.append({"name": "Large creature, 10 ft rise with a gap", "h": _gap10(), "size": "Large", "start": Vector2i(1, 4)})
	out.append({"name": "Large creature, 5 ft rise", "h": h5, "size": "Large", "start": Vector2i(1, 4)})
	out.append({"name": "flyer over a 10 ft rise", "h": h10, "extra": {"flying": true}})
	out.append({"name": "climber (Climbing condition) at a 15 ft rise", "h": h15, "extra": {"conditions": {"climbing": {"value": 0}}}})
	return out


func _gap10() -> Dictionary:
	var h := {}
	area(h, 6, 0, 9, 8, 10)
	return h


func run() -> void:
	create_timer(300.0).timeout.connect(func():
		print("FAIL: timed out")
		print("%d passed, %d failed" % [passed, failed + 1])
		quit(1))
	table = load("res://ui/table/table.tscn").instantiate()
	root.add_child(table)
	await frames(4)
	print("shared click test in the game: ", table.has_method("rise_refusal"))
	for mp in maps():
		await one_map(mp)
	print("Move preview and raised ground: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


func one_map(mp: Dictionary) -> void:
	shown = 0
	var m := BattleMap.new(W, H)
	for r in mp.get("walls", []):
		for x in range(r[0], r[2] + 1):
			for y in range(r[1], r[3] + 1):
				m.set_terrain(Vector2i(x, y), BattleMap.T.WALL)
	for r in mp.get("difficult", []):
		for x in range(r[0], r[2] + 1):
			for y in range(r[1], r[3] + 1):
				m.set_terrain(Vector2i(x, y), BattleMap.T.DIFFICULT)
	m.wall_ft = int(mp.get("wall_ft", 10))
	table.state.map = m
	table.state.heights = (mp.h as Dictionary).duplicate()
	table.state.tokens = []
	var start: Vector2i = mp.get("start", Vector2i(2, 6))
	var spec := {"name": "Mover", "kind": "npc", "side": "party", "cell": [start.x, start.y], "size": str(mp.get("size", "Medium")),
		"hp": 10, "max_hp": 10, "speed": 15, "color": "#88aaff"}
	spec.merge(mp.get("extra", {}), true)
	var t: Dictionary = table.state.add_token(spec)
	table._rebuild_map()
	table._rebuild_tokens()
	table.gm_move = false
	table.move_mode = "move"
	table.selected = int(t.id)
	table._recompute_reach()
	var reach: Dictionary = table.reach
	var offered := {}
	for c in reach:
		if c != start and not reach[c].get("pass_only", false):
			offered[c] = int(reach[c].cost)
	var budget := int(table.reach_budget(t, "move", false).budget)
	var want := walk_all(t, start, budget)
	var name := str(mp.name)
	var across := 0
	var bad1 := 0
	for c in offered:
		var path := BattleMap.path_to(reach, c)
		var ok := not path.is_empty() and click_rise(t, path) == 0
		if not ok:
			bad1 += 1
		check(ok, "%s: %s is offered but the click refuses it (a %d ft rise)" % [name, c, click_rise(t, path)])
		if table.state.height_at(c) - table.state.height_at(start) >= 10:
			across += 1
	var bad2 := 0
	for c in want:
		var ok: bool = offered.has(c) and int(offered[c]) == int(want[c])
		if not ok:
			bad2 += 1
		check(ok, "%s: %s is accepted by the click at %d ft but %s" % [name, c, want[c],
			("offered at %d ft" % offered[c]) if offered.has(c) else "not offered"])
	for c in offered:
		check(want.has(c), "%s: %s is offered but no walk the click accepts gets there within %d ft" % [name, c, budget])
	print("%s: offered %d, click accepts %d, offered but refused %d, accepted but missing or wrong cost %d, offered 10 ft or more above the start %d" % [
		name, offered.size(), want.size(), bad1, bad2, across])
	# 3. one real click: the farthest offered square
	var far := start
	for c in offered:
		if far == start or int(offered[c]) > int(offered[far]) or (int(offered[c]) == int(offered[far]) and c < far):
			far = c
	if far != start:
		var path := BattleMap.path_to(reach, far)
		await table._move_token(t, path, reach, "move", false)
		await frames(2)
		check(TableState.cell_of(t) == far, "%s: the real click to %s (offered, %d ft) moves there (ends at %s)" % [name, far, offered[far], TableState.cell_of(t)])
	table.selected = -1


## The click's raised-ground test on `path` (0 = accepted, else the rise that stops it). The game's own
## shared test when it has one; the game from before the fix: its click code, copied unchanged.
func click_rise(t: Dictionary, path: Array) -> int:
	if table.has_method("rise_refusal"):
		return int(table.rise_refusal(t, path, "move", false))
	var fm: Dictionary = t.get("free_move", {})
	var c: Combat = table.cmb()
	if not c.has_cond(t, "climbing") and not c.has_flag(t, "climber") and not t.has("staff") and not c.is_flying(t) and str(fm.get("piece", "")) == "":
		var hprev: int = table.state.height_at(TableState.cell_of(t))
		for pc_ in path:
			var hh: int = table.state.height_at(pc_)
			if hh - hprev >= 10:
				return hh - hprev
			hprev = hh
	return 0


## Every square the click would accept within `budget`: the cheapest walk to it (8 directions, no
## corner cutting past blocked squares, difficult ground 10 ft) whose path the click's test accepts.
## {cell: ft}, without the start.
func walk_all(t: Dictionary, start: Vector2i, budget: int) -> Dictionary:
	var m: BattleMap = table.state.map
	var n := BattleMap.size_cells(str(t.size))
	var ign: Array = table.state._ignore(t)
	var cost := {start: 0}
	var path := {start: [start]}
	var todo := [start]
	while not todo.is_empty():
		var best := 0
		for i in todo.size():
			if int(cost[todo[i]]) < int(cost[todo[best]]):
				best = i
		var cur: Vector2i = todo[best]
		todo.remove_at(best)
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
				Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]:
			var nxt: Vector2i = cur + d
			if not m.passable(nxt, n):
				continue
			if d.x != 0 and d.y != 0 and (not m.passable(cur + Vector2i(d.x, 0), n) or not m.passable(cur + Vector2i(0, d.y), n)):
				continue
			var cst: int = int(cost[cur]) + m.enter_cost(nxt, n, ign)
			if cst > budget or (cost.has(nxt) and cst >= int(cost[nxt])):
				continue
			var p: Array = (path[cur] as Array).duplicate()
			p.append(nxt)
			if click_rise(t, p) != 0:
				continue
			cost[nxt] = cst
			path[nxt] = p
			if not todo.has(nxt):
				todo.append(nxt)
	cost.erase(start)
	return cost
