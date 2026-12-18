class_name TableState
extends RefCounted
## Everything on the table: the map, the tokens and the roll log. Saved as one JSON file.
## The host owns this; in multiplayer (step 8) clients get copies of it.

var map := BattleMap.demo()
## token: {"id", "name", "kind": "pc"|"monster"|"npc", "side": "party"|"enemy"|"neutral",
##   "cell": [x, y], "size": "Medium", "hp", "max_hp", "speed", "color": "#rrggbb",
##   "character": path to a saved sheet (pc), "monster": monsterId (monster)}
var tokens: Array = []
var roll_log: Array = []     # {"text": bbcode, "time": unix}
var next_id := 1
## Combat engine state (rules/combat.gd); empty when no fight is running.
var combat := {}
var rested_recently := false      # the GM asks before a second Rest without an intervening fight
## Skill-encounter events (rules/combat.gd) and the GM's fog of war ("x,y" -> true).
var events: Array = []
var next_event_id := 1
var fog := {}
## Online seats: player key -> {"name", "tokens": [ids]} (who controls what; kept for rejoins).
var seats := {}
## Open trades between characters (rules/trade.gd).
var trades: Array = []
## PRIVATE BUILD (inventory): items put down outside a fight: [{item, n, rec, cell, by}] (picked up next to them).
var ground: Array = []
var zones: Array = []            # lasting ability areas (Combat zones)
var placed: Array = []           # ability terrain on the map: [{name, cells: [[x, y, old terrain]]}]
var terrain_dirty := false      # ability terrain changed by the rules (a mortal wound): redraw the map
var bg := "":                    # map image under the grid (base64 JPEG, or PNG when it has see-through parts), "" = none
	set(v):      # PRIVATE BUILD 2026-12-18 (host load; Claude Opus): count changes, so the host hashes the image only when it changed
		bg = v
		bg_rev += 1
var bg_rev := 0                  # PRIVATE BUILD 2026-12-18 (host load; Claude Opus): +1 each time bg is set
var bg_rect := []                # where the image lies, in squares [x, y, w, h]; [] = over the whole map
var heights := {}                # raised / sunken ground from abilities: "x,y" -> feet (Terracing +10, Fissure -20)
var light := "bright"            # the scene's light: bright (day), dim (weak light, a moon), dark (no light)
var environment := ""            # the scene's ground: forest, city, ruins, cave, plains, swamp ...
var sun := false                 # outdoors in daylight: sunlight burns vampires (Curse of Vampirism)
var cold := 0                    # extreme cold: this much Frost damage at the start of each turn (0 = none)
var vision: Callable             # set by the table: can_see(viewer, target) for hiding tokens in the dark
var move_ignore: Callable        # set by the table: terrain types a token moves through at full speed
var next_trade_id := 1
var rng_seed := 0


func add_token(t: Dictionary) -> Dictionary:
	t = t.duplicate(true)
	t.id = next_id
	next_id += 1
	t.size = t.get("size", "Medium")
	t.side = t.get("side", "party")
	tokens.append(t)
	return t


func token(id: int) -> Dictionary:
	for t in tokens:
		if int(t.id) == id:
			return t
	return {}


func remove_token(id: int) -> void:
	tokens = tokens.filter(func(t): return int(t.id) != id)


static func cell_of(t: Dictionary) -> Vector2i:
	return Vector2i(int(t.cell[0]), int(t.cell[1]))


func cells_of(t: Dictionary) -> Array[Vector2i]:
	return map.footprint(cell_of(t), BattleMap.size_cells(t.size))


## The token standing on `c`, or {} (a rider before the mount under them).
func token_at(c: Vector2i) -> Dictionary:
	var under := {}
	for t in tokens:
		if cells_of(t).has(c):
			if (str(t.get("kind", "")) == "mount" and t.has("rider")) or str(t.get("kind", "")) == "airship":
				under = t
				continue
			return t
	return under


## The mount a rider sits on / the rider on a mount ({} if none).
func mount_of(t: Dictionary) -> Dictionary:
	return token(int(t.get("mount", -1))) if t.has("mount") else {}


func rider_of(m: Dictionary) -> Dictionary:
	return token(int(m.get("rider", -1))) if m.has("rider") else {}


## A rider and their mount are one when moving: they don't block each other.
static func paired(a: Dictionary, b: Dictionary) -> bool:
	return int(a.get("mount", -2)) == int(b.id) or int(b.get("mount", -2)) == int(a.id)


## Airship decks (user's design 2026-12-03): a token standing on an airship has aboard = the
## ship's id. The ship itself never blocks anyone (ground units pass under it); tokens only block
## tokens on the same level (the same deck, or the ground).
static func deck_of(t: Dictionary) -> int:
	return int(t.get("aboard", -1))


static func same_level(a: Dictionary, b: Dictionary) -> bool:
	if str(a.get("kind", "")) == "airship" or str(b.get("kind", "")) == "airship":
		return false
	return deck_of(a) == deck_of(b)


## The (living) airship whose footprint covers `c`, or {}.
func airship_at(c: Vector2i) -> Dictionary:
	for t in tokens:
		if str(t.get("kind", "")) == "airship" and not bool(t.get("dead", false)) and cells_of(t).has(c):
			return t
	return {}


func aboard(ship: Dictionary) -> Array:
	return tokens.filter(func(t): return deck_of(t) == int(ship.id))


## A free deck square for a token of size `n` on `ship`, nearest to `near` ((-1,-1) if the deck is full).
func deck_free_cell(ship: Dictionary, near: Vector2i, n := 1, ignore_id := -1) -> Vector2i:
	var best := Vector2i(-1, -1)
	var bd := 1 << 30
	var deck := cells_of(ship)
	for c in deck:
		var ok := true
		for f in map.footprint(c, n):
			if not deck.has(f):
				ok = false
		if not ok:
			continue
		for o in tokens:
			if int(o.id) == ignore_id or deck_of(o) != int(ship.id) or bool(o.get("dead", false)):
				continue
			for f in map.footprint(c, n):
				if cells_of(o).has(f):
					ok = false
		if ok and (c - near).length_squared() < bd:
			bd = (c - near).length_squared()
			best = c
	return best


## Cells for BattleMap.reachable(): hostile tokens block, everyone else can be passed.
const SIZES := ["Tiny", "Small", "Medium", "Large", "Huge", "Gargantuan"]


func blockers_for(mover: Dictionary) -> Dictionary:
	var enemies := {}
	var others := {}
	var tr_size := -1
	var rider := rider_of(mover)
	if (mover.get("conditions", {}) as Dictionary).has("trample") or (not rider.is_empty() and (rider.get("conditions", {}) as Dictionary).has("trample")):
		var mnt := mount_of(mover)
		var tm: Dictionary = mnt if not mnt.is_empty() else mover
		tr_size = SIZES.find(str(tm.size))      # Trample: ride into enemies at least one size smaller than the mount
		if str(tm.get("custom", {}).get("mount", {}).get("item", "")) == "boar":
			tr_size = maxi(tr_size, SIZES.find("Medium") + 1)    # Boar Charge: "trample enemies the same size as you (Medium)"
	var tiny_mover := is_tiny(mover) and mount_of(mover).is_empty()
	var cat_mover := in_cat_form(mover)
	var tiny_count := {}
	for t in tokens:
		if int(t.id) == int(mover.id) or bool(t.get("dead", false)) or paired(mover, t) or not same_level(mover, t):
			continue   # the dead (and your own mount / rider, and anyone on another level) don't block
		if is_tiny(t) and t.get("mount", null) == null:
			tiny_count[cell_of(t)] = int(tiny_count.get(cell_of(t), 0)) + 1
		var hostile_s: bool = (mover.side == "party" and t.side == "enemy") or (mover.side == "enemy" and t.side == "party")
		var hostile_t: bool = (mover.side == "party" and t.side == "enemy") or (mover.side == "enemy" and t.side == "party")
		if hostile_t and tr_size > 0 and SIZES.find(str(t.size)) < tr_size:
			continue
		if (tiny_mover and not (cat_mover and hostile_s)) or (is_tiny(t) and not (in_cat_form(t) and hostile_s)):
			continue     # Tiny "doesn't occupy any space": it neither blocks nor is blocked (4-per-square cap below);
			             # Cat Form is Tiny but only "able to occupy the same square as an ally"
		var hostile: bool = (mover.side == "party" and t.side == "enemy") or (mover.side == "enemy" and t.side == "party")
		for c in cells_of(t):
			if hostile:
				enemies[c] = true
			else:
				others[c] = true
	if tiny_mover:
		# "No more than 4 tiny character can share the same space": a full square can be passed, not stopped on
		for c in tiny_count:
			if int(tiny_count[c]) >= MAX_TINY:
				others[c] = true
	return {"enemies": enemies, "others": others}


## Rulebook, Creature Sizes: "Tiny: Doesn't occupy any space and can share the same space as an
## ally or enemy. No more than 4 tiny character can share the same space."
const MAX_TINY := 4


static func is_tiny(t: Dictionary) -> bool:
	return str(t.get("size", "")) == "Tiny" or in_cat_form(t)


## Cat Form: "Your size is tiny and you are able to occupy the same square as an ally."
static func in_cat_form(t: Dictionary) -> bool:
	for e in t.get("effects", []):
		if str(e.get("id", "")) == "cat-form":
			return true
	return false


## Everyone standing on `c` (more than one only when Tiny creatures share it). Riders come first.
func tokens_at(c: Vector2i) -> Array:
	var out := []
	for t in tokens:
		if cells_of(t).has(c):
			out.append(t)
	out.sort_custom(func(a, b): return a.has("mount") and not b.has("mount"))
	return out


## A teleport: every free square within `feet` (no path; walls don't matter, but the square must be
## one you can see: no wall square on the straight line to it).
func teleport_reach(t: Dictionary, feet: int) -> Dictionary:
	var start := cell_of(t)
	var n := BattleMap.size_cells(t.size)
	var k := feet / BattleMap.FEET
	var out := {start: {"cost": 0, "from": start}}
	for x in range(start.x - k, start.x + k + 1):
		for y in range(start.y - k, start.y + k + 1):
			var c := Vector2i(x, y)
			if c == start or not map.in_bounds(c) or not can_place(int(t.id), c, n):
				continue
			var seen := true
			var steps := maxi(absi(c.x - start.x), absi(c.y - start.y))
			for i in range(1, steps):
				var p := Vector2(start).lerp(Vector2(c), float(i) / steps).round()
				if map.terrain(Vector2i(p)) == BattleMap.T.WALL:
					seen = false
					break
			if seen:
				out[c] = {"cost": maxi(absi(c.x - start.x), absi(c.y - start.y)) * BattleMap.FEET, "from": start}
	return out


## Squares a token may move to: a teleporting ability move, or walking within `feet`.
## PRIVATE BUILD 2026-12-18 (move preview; Claude Opus): `rises` = this walk may not go up a 10 ft rise
## (the click's test, table.gd rise_refusal), so the reach offers only squares the click accepts.
func move_reach(t: Dictionary, feet: int, mode := "move", free_climb := false, rises := false) -> Dictionary:
	if mode == "free" and bool(t.get("free_move", {}).get("teleport", false)):
		return teleport_reach(t, feet)
	if mode == "free" and str(t.get("free_move", {}).get("piece", "")) != "":
		return piece_reach(t, str(t.free_move.piece))
	if mode == "climb":
		return climb_reach(t, feet, free_climb)
	return reach_for(t, feet, rises)      # PRIVATE BUILD 2026-12-18 (move preview; Claude Opus): rises


## The Climb move: up and down raised ground and onto walls; half speed on each climb step
## unless the token climbs freely (the Climbing condition or a climber such as Spider Climb).
func climb_reach(t: Dictionary, feet: int, free := false) -> Dictionary:
	var bl := blockers_for(t)
	return map.reachable(cell_of(t), feet, BattleMap.size_cells(t.size), bl.enemies, bl.others, _ignore(t), {"h": heights, "free": free})


## Ground height of a square (raised / sunken by abilities), and a token's height (+ any jump).
func height_at(c: Vector2i) -> int:
	return int(heights.get("%d,%d" % [c.x, c.y], 0)) + (map.wall_ft if map.terrain(c) == BattleMap.T.WALL else 0)


## PRIVATE BUILD 2026-12-18 (move preview; Claude Opus): a step from `from` to `to` goes up 10 ft or more,
## so walking it needs the Climb move (going down never counts here). The click and the move preview both use it.
func steep_rise(from: Vector2i, to: Vector2i) -> bool:
	return height_at(to) - height_at(from) >= 10


func height_of(t: Dictionary) -> int:
	return height_at(cell_of(t)) + int(t.get("elev", 0)) + deck_elev(t)


## How high the deck a token stands on is (0 = not aboard).
func deck_elev(t: Dictionary) -> int:
	var sh := token(deck_of(t)) if deck_of(t) >= 0 else {}
	return int(sh.get("elev", 0)) if not sh.is_empty() else 0


## Chess piece moves (Move Piece): Pawn 2 orthogonal / 1 diagonal, Knight's L (jumps over others),
## Bishop 8 diagonal, Rook 8 orthogonal, Queen 8 any line. Lines stop at a wall or an ally; a
## creature in the way is the end of the line (the piece attacks it). {cell: {cost, from, attack}}
func piece_reach(t: Dictionary, kind: String) -> Dictionary:
	var start := cell_of(t)
	var out := {start: {"cost": 0, "from": start}}
	var orth := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var diag := [Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
	if kind == "knight":
		for o in orth:
			for dg in diag:
				if (o.x != 0 and dg.x != o.x) or (o.y != 0 and dg.y != o.y):
					continue
				var c: Vector2i = start + o + dg
				if not map.in_bounds(c) or not map.fits(c, 1):
					continue
				var who := token_at(c)
				if not who.is_empty() and not _piece_foe(t, who):
					continue
				out[c] = {"cost": 15, "from": start, "attack": not who.is_empty()}
		return out
	var lines := []
	match kind:
		"pawn":
			for o in orth:
				lines.append([o, 2])
			for dg in diag:
				lines.append([dg, 1])
		"bishop":
			for dg in diag:
				lines.append([dg, 8])
		"rook":
			for o in orth:
				lines.append([o, 8])
		_:
			for d in orth + diag:
				lines.append([d, 8])
	for ln in lines:
		var prev := start
		for i in range(1, int(ln[1]) + 1):
			var c: Vector2i = start + (ln[0] as Vector2i) * i
			if not map.in_bounds(c) or not map.fits(c, 1):
				break
			var who := token_at(c)
			if not who.is_empty():
				if _piece_foe(t, who):
					out[c] = {"cost": i * 5, "from": prev, "attack": true}
				break
			out[c] = {"cost": i * 5, "from": prev}
			prev = c
	return out


func _piece_foe(piece: Dictionary, other: Dictionary) -> bool:
	return not bool(other.get("dead", false)) and str(other.get("side", "")) != str(piece.get("side", ""))


func reach_for(t: Dictionary, feet: int, rises := false) -> Dictionary:
	# PRIVATE BUILD 2026-12-18 (move preview; Claude Opus): `rises`: no step up a 10 ft rise (steep_rise)
	var ms := (func(a: Vector2i, b: Vector2i) -> bool: return not steep_rise(a, b)) if rises else Callable()
	var bl := blockers_for(t)
	var mount := mount_of(t)
	if not mount.is_empty():
		# riding: the mount's size moves, from the mount's square; some mounts only go straight
		var n := BattleMap.size_cells(mount.size)
		var mb := blockers_for(mount)
		for k in mb.enemies:
			bl.enemies[k] = true
		var r := map.reachable(cell_of(mount), feet, n, bl.enemies, bl.others, _ignore(mount), {}, ms)
		return map.straight_lines(cell_of(mount), r, n, feet, ms) if Mounts.line_only(mount) else r
	var base := map.reachable(cell_of(t), feet, BattleMap.size_cells(t.size), bl.enemies, bl.others, _ignore(t), {}, ms)
	if (t.get("conditions", {}) as Dictionary).has("horse_step"):
		# Horse Step Acceleration: "All of your movement is now Line Movement"
		return map.straight_lines(cell_of(t), base, BattleMap.size_cells(t.size), feet, ms)
	if t.has("staff") and str(t.staff.get("mode", "aerial")) == "aerial":
		# an Aerial Staff: straight lines with a line engine; turning back limits the move to its turn rating
		var st: Dictionary = t.staff
		if bool(st.get("line", false)):
			base = map.straight_lines(cell_of(t), base, 1, feet)
		var ld: Array = st.get("last_dir", [0, 0])
		var last := Vector2(float(ld[0]), float(ld[1]))
		if int(st.get("turn", 0)) > 0 and last != Vector2.ZERO:
			var start := cell_of(t)
			for c in base.keys():
				var d := Vector2(c - start)
				if d != Vector2.ZERO and last.dot(d) < 0.0 and int(base[c].cost) > int(st.turn):
					base.erase(c)
	return base


## Can token `id` stand with its top-left on `c` at size `n` (terrain and other tokens)?
func can_place(id: int, c: Vector2i, n := 1) -> bool:
	var me := token(id)
	if deck_of(me) >= 0:
		for f in map.footprint(c, n):      # on a deck the ground's walls don't matter
			if not map.in_bounds(f):
				return false
	elif not map.fits(c, n):
		return false
	var want := map.footprint(c, n)
	for t in tokens:
		if int(t.id) == id or bool(t.get("dead", false)) or (not me.is_empty() and (paired(me, t) or not same_level(me, t))):
			continue
		for f in cells_of(t):
			if want.has(f):
				return false
	return true


## Change a token's size; if it no longer fits where it is, move it to the nearest free spot.
## Returns false if there is no room anywhere.
func set_size(t: Dictionary, size: String) -> bool:
	var n := BattleMap.size_cells(size)
	var old: String = t.size
	t.size = size
	if can_place(int(t.id), cell_of(t), n):
		return true
	for r in range(1, maxi(map.width, map.height)):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var p := cell_of(t) + Vector2i(dx, dy)
				if can_place(int(t.id), p, n):
					t.cell = [p.x, p.y]
					return true
	t.size = old
	return false


## A free cell near `c` where a token of size `n` fits (for placing new tokens).
func free_cell_near(c: Vector2i, n := 1) -> Vector2i:
	for r in range(0, maxi(map.width, map.height)):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var p := c + Vector2i(dx, dy)
				if not map.fits(p, n):
					continue
				var taken := false
				for f in map.footprint(p, n):
					if not token_at(f).is_empty():
						taken = true
				if not taken:
					return p
	return c


## mask: names in the line players mustn't read (a hidden creature caught by an area).
func add_log(text: String, mask: Array = [], drop := false) -> void:
	var e := {"text": text, "time": int(Time.get_unix_time_from_system())}
	if not mask.is_empty():
		e.mask = mask
	if drop:
		e.drop = true      # only about a creature hidden from players: their copy leaves it out
	roll_log.append(e)


## Does `text` name `who` as a whole name? ("Acolyte" is not in "Acolyte 2" or "Acolytes".)
static func mentions(text: String, who: String) -> bool:
	return who != "" and _name_rx(who).search(text) != null


static func _name_rx(who: String) -> RegEx:
	var esc := ""
	for ch in who:
		esc += ("\\" + ch) if "\\^$.|?*+()[]{}-".contains(ch) else ch
	return RegEx.create_from_string("(?<![\\w])" + esc + "(?![\\w]| \\d)")


## A line that is only about creature `who` (its placing, initiative roll, the start of its turn):
## while it is hidden from players, their copy of the log leaves the line out.
static func only_about(text: String, who: String) -> bool:
	var b := "[b]%s[/b]" % who
	return text.begins_with(b + " initiative:") or text.begins_with("— " + b + "'s turn") 		or (text.begins_with(b + " (") and text.ends_with(" placed."))


## A line for the players' copy of the log, also hiding the creatures hidden from them right now
## (`hidden_now`: names), so a line written before the GM hid one doesn't give it away.
static func player_line_now(e: Dictionary, hidden_now: Array) -> Dictionary:
	if hidden_now.is_empty():
		return player_line(e)
	var txt := str(e.get("text", ""))
	var mask: Array = (e.get("mask", []) as Array).duplicate()
	for n in hidden_now:
		if mentions(txt, n):
			if only_about(txt, n):
				return {}
			if not mask.has(n):
				mask.append(n)
	if mask.is_empty():
		return player_line(e)
	var e2 := e.duplicate()
	e2.mask = mask
	return player_line(e2)


## A log line as players read it: masked names become "someone unseen"; a line only about a
## hidden creature (its initiative roll, the start of its turn) is {} (left out); the order line
## at the start of a fight leaves hidden creatures out.
static func player_line(e: Dictionary) -> Dictionary:
	if bool(e.get("drop", false)):
		return {}
	if not e.has("mask"):
		return e
	var txt := str(e.get("text", ""))
	var names: Array = (e.mask as Array).map(func(n): return str(n))
	names.sort_custom(func(a, b): return a.length() > b.length())      # "Acolyte 2" before "Acolyte"
	for n in names:
		txt = _name_rx(n).sub(txt, "someone unseen", true)
	if txt.contains("starts.[/b] Order: "):
		txt = txt.replace(", someone unseen", "").replace("Order: someone unseen, ", "Order: ")
	var lead := txt.length() - txt.strip_edges(true, false).length()
	for pre in ["", "[b]", "— [b]"]:
		if txt.substr(lead).begins_with(pre + "someone unseen"):
			var at: int = lead + str(pre).length()
			txt = txt.substr(0, at) + "S" + txt.substr(at + 1)
			break
	return {"text": txt, "time": e.get("time", 0)}


func to_dict() -> Dictionary:
	var out := {"map": map.to_dict(), "tokens": tokens, "log": roll_log, "next_id": next_id, "seed": rng_seed,
		"combat": combat, "events": events, "next_event_id": next_event_id, "fog": fog.keys(), "seats": seats,
		"trades": trades, "next_trade_id": next_trade_id, "placed": placed, "bg": bg, "bg_rect": bg_rect, "zones": zones, "heights": heights,
		"light": light, "environment": environment, "cold": cold, "sun": sun, "rested_recently": rested_recently}
	if not ground.is_empty():
		out.ground = ground      # PRIVATE BUILD: only when something lies there, so old tables save the same
	return out


static func from_dict(d: Dictionary) -> TableState:
	var s := TableState.new()
	s.map = BattleMap.from_dict(d.map)
	s.tokens = d.get("tokens", [])
	for t in s.tokens:
		t.id = int(t.id)
		t.cell = [int(t.cell[0]), int(t.cell[1])]
		for k in ["hp", "max_hp", "speed", "ap", "rp", "mana", "temp_hp", "initiative", "downed_count"]:
			if t.has(k):
				t[k] = int(t[k])
	s.roll_log = d.get("log", [])
	s.next_id = int(d.get("next_id", s.tokens.size() + 1))
	s.rng_seed = int(d.get("seed", 0))
	s.combat = d.get("combat", {})
	s.rested_recently = bool(d.get("rested_recently", false))
	s.events = d.get("events", [])
	for ev in s.events:
		for k in ["id", "hp", "max_hp", "hazard", "max_hazard", "dc", "initiative"]:
			ev[k] = int(ev.get(k, 0))
	s.next_event_id = int(d.get("next_event_id", s.events.size() + 1))
	for k in d.get("fog", []):
		s.fog[str(k)] = true
	s.seats = d.get("seats", {})
	s.trades = d.get("trades", [])
	s.ground = d.get("ground", []) if typeof(d.get("ground")) == TYPE_ARRAY else []
	s.placed = d.get("placed", [])
	s.zones = d.get("zones", [])
	s.bg = str(d.get("bg", ""))
	s.bg_rect = d.get("bg_rect", []) if typeof(d.get("bg_rect")) == TYPE_ARRAY and (d.bg_rect as Array).size() == 4 else []
	for k in d.get("heights", {}):
		s.heights[str(k)] = int(d.heights[k])
	s.light = str(d.get("light", "bright"))
	s.environment = str(d.get("environment", ""))
	s.cold = int(d.get("cold", 0))
	s.sun = bool(d.get("sun", false))
	for tr in s.trades:
		tr.id = int(tr.id)
		tr.a = int(tr.a)
		tr.b = int(tr.b)
		for side in tr.give:
			tr.give[side].clim = int(tr.give[side].clim)
			for k in tr.give[side].items:
				tr.give[side].items[k] = int(tr.give[side].items[k])
	s.next_trade_id = int(d.get("next_trade_id", 1))
	for k in s.seats:
		s.seats[k].tokens = (s.seats[k].get("tokens", []) as Array).map(func(x): return int(x))
	if s.combat.has("order"):
		s.combat.order = (s.combat.order as Array).map(func(x): return int(x))
		s.combat.mode = str(s.combat.get("mode", "combat"))
		s.combat.concluded = (s.combat.get("concluded", []) as Array).map(func(x): return int(x))
		s.combat.turn = int(s.combat.turn)
		s.combat.round = int(s.combat.round)
	return s


func fogged(c: Vector2i) -> bool:
	return fog.has("%d,%d" % [c.x, c.y])


func set_fog(c: Vector2i, on: bool) -> void:
	var k := "%d,%d" % [c.x, c.y]
	if on:
		fog[k] = true
	else:
		fog.erase(k)


## Hidden from players: the GM ticked it, or every square it stands on is under fog.
func _ignore(t: Dictionary) -> Array:
	return move_ignore.call(t) if move_ignore.is_valid() else []


func hidden_from_players(t: Dictionary) -> bool:
	if bool(t.get("hidden", false)):
		return true
	# in the dark: an enemy no party member can see (light, darkvision, thermal vision) isn't shown
	if light != "bright" and str(t.get("side", "")) == "enemy" and vision.is_valid():
		var seen := false
		for p in tokens:
			if str(p.get("side", "")) == "party" and not bool(p.get("dead", false)) and vision.call(p, t):
				seen = true
				break
		if not seen:
			return true
	# an enemy in the Hiding state (rulebook Stealth: enemies cannot see it)
	if str(t.get("side", "")) == "enemy" and (t.get("conditions", {}) as Dictionary).has("hiding"):
		return true
	for c in cells_of(t):
		if not fogged(c):
			return false
	return true
