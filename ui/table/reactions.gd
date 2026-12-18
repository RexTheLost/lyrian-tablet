class_name TableReactions
extends RefCounted
## Reaction windows (rulebook, "Reactions"): any ability that only costs RP can be used during an
## encounter in response to an action or reaction from another character. First in, last out: the
## reaction resolves before the action it answers, and an action that is no longer valid afterwards
## (the target moved out of range, hid, the user was stunned...) is cancelled and refunded.
##
## The table opens a window when an action is declared, before anything is paid or rolled:
##   attack_window   a basic attack (table.attack)
##   ability_window  an ability (table._execute_ability; attacks inside it count as attacks)
##   move_window     a move (table._move_token, and every reaction move made here)
## and offers follow-ups at the moments their texts name: leaving reach (_walk_path), the
## opportunity attack options, after an attack (after_attack).
## Which card answers which event: data/reaction_triggers.json (legend inside). Cards without a
## trigger in their text are listed only when a token's Reactions setting is "every enemy action".
## Each token's setting (token.react_pref): "fits" (default: cards whose trigger fits), "all"
## (also any other usable reaction at every enemy action), "off" (never asked; the panel still works).
## The host runs every window; questions go to whoever controls the token (TableNet.ask_remote),
## automatic characters decide by the card's "ai" rule. A reaction is an action too, so it opens a
## window of its own (nested up to MAX_DEPTH deep).

const MAX_DEPTH := 3
const MAX_PER_WINDOW := 8
const ELEMENTS := ["arcane", "water", "earth", "wind", "lightning", "frost", "dark", "fire", "holy"]
const PREFS := {"fits": "when a card fits", "all": "at every enemy action", "off": "never (panel only)"}
## Specs other parts of the table already offer at the right moment (attack box, dice tricks,
## Counterspell, Duplicate, flags with their own hooks): never listed again here.
const HANDLED := ["reaction", "trick", "counter_spell", "duplicate_spell", "flags", "odd", "sense", "as_action"]

var tb    # the table (ui/table/table.gd)
var depth := 0
var answering := -1      # who the reaction being used answers, for _execute_ability (Call to Grace)
static var _rt := {}


func _init(table) -> void:
	tb = table


static func triggers() -> Dictionary:
	if _rt.is_empty():
		var f := FileAccess.open("res://data/reaction_triggers.json", FileAccess.READ)
		if f:
			var d = JSON.parse_string(f.get_as_text())
			if d is Dictionary:
				_rt = d
	return _rt


func c() -> Combat:
	return tb.cmb()


func a() -> Abilities:
	return tb.abl()


static func pref(t: Dictionary) -> String:
	var p := str(t.get("react_pref", "fits"))
	return p if PREFS.has(p) else "fits"


# ================================================================ windows

## A basic attack was declared (nothing rolled or paid yet).
func attack_window(att: Dictionary, def: Dictionary, kind: String, w: Dictionary, ranged: bool) -> Dictionary:
	var aname: String = Combat.ATTACK_NAMES.get(kind, kind)
	var ev := {"kind": "attacked", "actor": att, "subjects": [def], "ranged": ranged,
		"label": "[b]%s[/b] attacks [b]%s[/b] (%s, %s)." % [att.name, def.name, aname, "ranged" if ranged else "melee"],
		"valid": func(s: Dictionary) -> bool: return c().can_act(att) and c().attack_check(att, s, kind, w).ok}
	return await window(ev)


## An ability was declared on `targets` (before it's paid). area: {area, aim} when it was aimed
## with a template (a target that steps out of it is no longer valid).
func ability_window(user: Dictionary, ab: Dictionary, targets: Array, w: Dictionary, area: Dictionary) -> Dictionary:
	var sp := a().spec(ab)
	var subjects := targets.filter(func(o): return int(o.id) != int(user.id))
	var names := subjects.map(func(o): return str(o.name))
	var ev := {"kind": "attacked" if sp.has("attack") and not sp.has("stars") else "targeted", "actor": user, "subjects": subjects,
		"ranged": int(a().range_for(user, ab, w)) > 5 and not a().reach_melee(ab), "ab": ab,
		"label": "[b]%s[/b] uses [b]%s[/b]%s." % [user.name, ab.name, (" on " + ", ".join(names)) if not names.is_empty() else ""]}
	ev.valid = func(s: Dictionary) -> bool:
		if not c().can_act(user):
			return false
		if int(s.id) == int(user.id):
			return true
		if not area.is_empty():
			return a().area_hits(user, ab, area.area, area.aim).any(func(o): return int(o.id) == int(s.id))
		return a().valid_target(user, s, ab, w).ok
	ev.pre = targets.filter(func(o): return ev.valid.call(o)).map(func(o): return int(o.id))
	return await window(ev)


## A move was declared along `path` (before it's paid). Returns {cancel, why, path}: the path is
## cut short if a reaction slowed the mover; cancelled (nothing spent) if it can't move any more.
func move_window(t: Dictionary, path: Array[Vector2i], rch: Dictionary, mode: String) -> Dictionary:
	var out := {"cancel": false, "why": "", "path": path}
	if path.size() < 2:
		return out
	var end := path[-1]
	var was_prone := c().flag(t, "prone")
	var ev := {"kind": "enemy_move", "actor": t, "subjects": [t], "end": end, "path": path,
		"label": "[b]%s[/b] moves %d ft." % [t.name, int(rch[end].cost) if rch.has(end) else (path.size() - 1) * BattleMap.FEET],
		"valid": func(_s: Dictionary) -> bool: return true}
	await window(ev)
	close(ev)
	if not c().can_act(t) or c().flag(t, "dead"):
		out.cancel = true
		out.why = "can't act"
	elif c().has_cond(t, "stun"):
		out.cancel = true
		out.why = "stunned"
	elif c().has_cond(t, "root"):
		out.cancel = true
		out.why = "rooted"
	elif t.has("stop_move"):
		t.erase("stop_move")
		out.cancel = true
		out.why = "stopped"
	elif c().flag(t, "prone") and not was_prone and mode != "crawl":
		out.cancel = true
		out.why = "knocked prone"
	if out.cancel:
		return out
	if mode in ["free", "gm"] or not c().is_current(t):
		return out
	var budget := c().move_budget(t, mode)
	var p: Array[Vector2i] = path.duplicate()
	while p.size() > 1 and (not rch.has(p[-1]) or int(rch[p[-1]].cost) > budget or bool(rch[p[-1]].get("pass_only", false))):
		p.pop_back()
	if p.size() < 2:
		out.cancel = true
		out.why = "can't move that far any more"
	elif p.size() < path.size():
		tb._log("   %s can only get %d ft now." % [t.name, int(rch[p[-1]].cost)])
	out.path = p
	return out


## Runs a window: asks everyone who can answer, in turn, until all pass (or MAX_PER_WINDOW
## reactions). Each reaction resolves at once (with its own nested window): last in, first out.
## Returns the event; call close() once the action is over (undoes "for this attack" effects).
func window(ev: Dictionary) -> Dictionary:
	ev.after = []
	if not c().active() or depth >= MAX_DEPTH or tb.is_client():
		return ev
	depth += 1
	var passed := {}      # decider -> what was offered when they passed
	var used := 0
	while used < MAX_PER_WINDOW:
		var groups := _groups(offers(ev))
		var acted := false
		for key in groups:
			var sig := ",".join((groups[key] as Array).map(func(o): return "%d:%s:%d" % [int(o.u.id), str(o.cd.id), int(o.tgt.get("id", -1))]))
			if str(passed.get(key, "")) == sig:
				continue
			var pick: Dictionary = await _decide(key, groups[key], ev)
			if pick.is_empty():
				passed[key] = sig
				continue
			await use(pick, ev)
			used += 1
			acted = true
			break
		if not acted:
			break
	depth -= 1
	return ev


## The action is over: undo what lasted "for this attack" (Power Word: Reinforce).
func close(ev: Dictionary) -> void:
	for af in ev.get("after", []):
		match str(af.get("kind", "")):
			"temp_back":
				var t: Dictionary = tb.state.token(int(af.id))
				if not t.is_empty() and int(t.get("temp_hp", 0)) > int(af.before):
					t.temp_hp = int(af.before)
					tb._log("   %s's temporary HP goes back to %d." % [t.name, int(af.before)])
	ev.after = []


# ================================================================ who can answer

## Every reaction that could answer `ev` now: [{u, cd, rt, subj, tgt, fits}].
func offers(ev: Dictionary) -> Array:
	var out := []
	var actor: Dictionary = ev.actor
	for u in tb.state.tokens:
		if int(u.id) == int(actor.id) or not c().alive(u) or not c().can_act(u) or not Combat.hostile(u, actor):
			continue
		if c().rp_now(u) <= 0 and not _has_free_card(u):
			continue
		var auto: bool = tb._auto_for(u)
		var pf := pref(u)
		if pf == "off" and not auto:
			continue
		var seen := {}
		for cd in a().list_for(u):
			if str(cd.kind) != "reaction" or _handled(cd):
				continue
			if not a().check(u, cd, {"x": 1} if (cd.x_ap or cd.x_mana or cd.x_rp) else {}).ok:
				continue
			var rt: Dictionary = triggers().get(str(cd.id), {})
			var subs: Array = ev.subjects if not (ev.subjects as Array).is_empty() else [actor]
			for subj in subs:
				var o := {}
				if (rt.get("on", []) as Array).has(str(ev.kind)) and _fits(u, cd, rt, ev, subj):
					o = {"u": u, "cd": cd, "rt": rt, "subj": subj, "fits": true}
				elif pf == "all" and not auto and _any_time(rt):
					o = {"u": u, "cd": cd, "rt": rt, "subj": subj, "fits": false}
				if o.is_empty():
					continue
				var tgt := _target(u, cd, rt, ev, subj)
				if tgt.is_empty():
					continue
				o.tgt = tgt
				var k := "%s:%d" % [str(cd.id), int(tgt.get("id", -1))]
				if seen.has(k):
					continue
				seen[k] = true
				if a().spec(cd).has("move") and _move_cells(u, cd, rt, ev, subj).is_empty():
					continue      # nowhere to go
				out.append(o)
	return out


## Listed at any enemy action in the "every enemy action" mode: cards with no trigger in their
## text, the any_time ones, and those whose trigger is an action (not a follow-up moment such as
## "after your attack hits", which only makes sense then).
func _any_time(rt: Dictionary) -> bool:
	if rt.is_empty() or rt.get("any_time", false):
		return true
	if rt.get("strict", false):
		return false
	for e in rt.get("on", []):
		if str(e) in ["attacked", "targeted", "enemy_move"]:
			return true
	return false


func _has_free_card(u: Dictionary) -> bool:
	return a().list_for(u).any(func(cd): return str(cd.kind) == "reaction" and int(cd.rp) == 0 and not cd.x_rp)


func _handled(cd: Dictionary) -> bool:
	var sp := a().spec(cd)
	for k in HANDLED:
		if sp.has(k):
			return true
	return sp.has("summon") or str(a().target_kind(cd)) == "multi"


func _fits(u: Dictionary, cd: Dictionary, rt: Dictionary, ev: Dictionary, subj: Dictionary) -> bool:
	var actor: Dictionary = ev.actor
	match str(rt.get("who", "enemy")):
		"self":
			if int(u.id) != int(subj.id):
				return false
		"ally":
			if int(u.id) == int(subj.id) or Combat.hostile(u, subj):
				return false
		"ally_or_self":
			if Combat.hostile(u, subj):
				return false
	if rt.get("melee", false) and ev.get("ranged", false):
		return false
	if rt.get("ranged", false) and not ev.get("ranged", false):
		return false
	match str(rt.get("needs", "")):
		"temp_hp":
			if int(subj.get("temp_hp", 0)) <= 0:
				return false
		"actor_sanctify":
			# "An enemy within range that inflicted with Sanctify is attacking an ally"
			if not c().has_cond(actor, "sanctify") or c().distance_ft(u, actor) > int(a().range_for(u, cd, tb._weapon_of(u))):
				return false
		"cover_from_actor":
			if c().cover_between(actor, u) == "none":
				return false
		"airborne":
			if int(actor.get("elev", 0)) <= 0 and not c().is_flying(actor):
				return false
		"ends_in_reach":
			# "an enemy is planning to move into a space in which it can melee attack you"
			var r := int(c().profile(actor).reach)
			var e: Vector2i = ev.get("end", TableState.cell_of(actor))
			if c().distance_ft(actor, u, e) > r or c().distance_ft(actor, u) <= r:
				return false
	return true


## What the card is used on: the attacker / mover, the one attacked, or the user.
func _target(u: Dictionary, cd: Dictionary, rt: Dictionary, ev: Dictionary, subj: Dictionary) -> Dictionary:
	var actor: Dictionary = ev.actor
	var want := str(rt.get("target", ""))
	var tk := str(a().target_kind(cd))
	if want == "":
		match tk:
			"self", "none":
				want = "self"
			"enemy", "any", "enemies_in_range":
				want = "actor"
			"ally":
				want = "subject" if int(subj.id) != int(u.id) and not Combat.hostile(u, subj) else ""
			"ally_or_self", "allies_in_range":
				want = "subject" if not Combat.hostile(u, subj) else "self"
	var tgt := {}
	match want:
		"self":
			return u
		"actor":
			tgt = actor
		"subject":
			tgt = subj
	if tgt.is_empty():
		return {}
	if int(tgt.id) == int(u.id):
		return u
	if tk in ["enemies_in_range", "allies_in_range"]:
		return tgt if a().area_targets(u, cd, tb._weapon_of(u)).any(func(o): return int(o.id) == int(tgt.id)) else {}
	return tgt if a().valid_target(u, tgt, cd, tb._weapon_of(u)).ok else {}


## One question per decider: a connected player, the GM's PC, or each automatic character alone.
func _groups(offs: Array) -> Dictionary:
	var g := {}
	for o in offs:
		var key := _decider(o.u)
		if not g.has(key):
			g[key] = []
		(g[key] as Array).append(o)
	return g


func _decider(u: Dictionary) -> String:
	if tb._auto_for(u):
		return "auto:%d" % int(u.id)
	if tb.net and tb.net.role == "host":
		var peer: int = tb.net.peer_for_token(int(u.id))
		if peer > 0:
			return "peer:%d" % peer
	return "local"


func _decide(key: String, offs: Array, ev: Dictionary) -> Dictionary:
	if key.begins_with("auto:"):
		return _auto_pick(offs, ev)
	var buttons := [{"id": "-1", "label": "No reaction"}]
	for i in offs.size():
		buttons.append({"id": str(i), "label": label(offs[i])})
	var body: String = str(ev.label) + "\nReact first? A reaction resolves before the action it answers; if the action is no longer valid afterwards, it's cancelled and refunded."
	var who: Dictionary = offs[0].u
	var pick := int(await tb._ask_for(who, "Reaction", body, buttons))
	return offs[pick] if pick >= 0 and pick < offs.size() else {}


func label(o: Dictionary) -> String:
	var cd: Dictionary = o.cd
	var cost: String = tb._cost_text(cd)
	var on := ""
	if int(o.tgt.id) != int(o.u.id):
		on = " on %s" % o.tgt.name
	var what := str(a().spec(cd).get("note", ""))
	if what == "":
		what = str(cd.text)
	what = what.get_slice(". ", 0).strip_edges()
	if what.length() > 70:
		what = what.substr(0, 67) + "..."
	return "%s: %s%s (%s) — %s" % [o.u.name, cd.name, on, cost if cost != "" else "free", what]


## Automatic characters: the card's "ai" rule (escape first, then shields, then hitting back).
func _auto_pick(offs: Array, ev: Dictionary) -> Dictionary:
	var order := ["escape", "low_hp", "half_hp", "always", "hit_back", "mana"]
	var best := {}
	var best_i := 99
	for o in offs:
		if not o.fits:
			continue
		var u: Dictionary = o.u
		var cd: Dictionary = o.cd
		if not tb.auto_spends(u) and (int(cd.mana) > 0 or cd.x_mana):
			continue      # automatic party members keep their mana (the player decides those)
		var rule := str(o.rt.get("ai", ""))
		var i := order.find(rule)
		if i < 0 or i >= best_i:
			continue
		var subj: Dictionary = o.subj
		var use := false
		match rule:
			"escape":
				if a().spec(cd).has("move"):
					for cl in _move_cells(u, cd, o.rt, ev, subj):
						if _escapes(u, cl, ev):
							o.cell = cl
							use = true
							break
				else:
					use = ev.get("ranged", false)      # hiding from a ranged attack
			"low_hp":
				use = int(subj.get("hp", 0)) * 100 < int(subj.get("max_hp", 1)) * 35
			"half_hp":
				use = int(subj.get("hp", 0)) * 2 < int(subj.get("max_hp", 1))
			"always":
				use = true
			"hit_back":
				use = c().rp_now(u) >= int(cd.rp) + 1     # keeps 1 RP for Dodge / Block
			"mana":
				use = int(u.get("mana", 0)) >= int(cd.mana) + 2
		if use:
			best = o
			best_i = i
	return best


## Would standing on `cell` make the action no longer valid against `u`?
func _escapes(u: Dictionary, cell: Vector2i, ev: Dictionary) -> bool:
	if not ev.has("valid") or not (ev.subjects as Array).any(func(s): return int(s.id) == int(u.id)):
		return false
	var keep: Array = u.cell
	u.cell = [cell.x, cell.y]
	var still: bool = ev.valid.call(u)
	u.cell = keep
	return not still


# ================================================================ using a reaction

func use(o: Dictionary, ev: Dictionary) -> void:
	var u: Dictionary = o.u
	var cd: Dictionary = o.cd
	var tgt: Dictionary = o.tgt
	var sp := a().spec(cd)
	var x := 0
	if cd.x_ap or cd.x_mana or cd.x_rp:
		x = 1 if tb._auto_for(u) else await tb._ask_x(u, cd)
		if x <= 0:
			return
	tb._log("[color=#%s]↳ %s reacts to: %s.[/color]" % [tb.C_DIM.to_html(false), u.name, str(ev.label).trim_suffix(".").replace("[b]", "").replace("[/b]", "")])
	if str(cd.id) == "power-word--reinforce":
		(ev.after as Array).append({"kind": "temp_back", "id": int(tgt.id), "before": int(tgt.get("temp_hp", 0))})
	if sp.has("move"):
		await _move_reaction(o, ev, x)
		return
	var targets := [tgt]
	if str(a().target_kind(cd)) in ["enemies_in_range", "allies_in_range"]:
		targets = a().area_targets(u, cd, tb._weapon_of(u))
	var was_busy: bool = tb.busy
	answering = int(ev.actor.id)
	await tb._execute_ability(u, cd, targets, x)
	answering = -1
	tb.busy = was_busy


## Squares a move card can reach now, filtered by how it moves (a step, away from the actor, to a
## square next to its target).
func _move_cells(u: Dictionary, cd: Dictionary, rt: Dictionary, ev: Dictionary, subj: Dictionary, feet := -1) -> Array:
	var sp := a().spec(cd)
	var mv: Dictionary = sp.get("move", {})
	if feet < 0:
		feet = int(a().eval_expr(str(mv.get("feet", "5")), u).value)
	var tele := bool(mv.get("teleport", false))
	var reach: Dictionary = tb.state.teleport_reach(u, feet) if tele else tb.state.reach_for(u, feet)
	var here := TableState.cell_of(u)
	var ref: Dictionary = ev.actor if int(ev.actor.id) != int(u.id) else subj
	var how := str(rt.get("move", "free"))
	var out := []
	for cl in reach:
		if cl == here or bool(reach[cl].get("pass_only", false)):
			continue
		var at := {"cell": [cl.x, cl.y], "size": u.size}
		match how:
			"away":
				if c().distance_ft(at, ref) <= c().distance_ft(u, ref):
					continue
			"toward":
				if c().distance_ft(at, ref) > BattleMap.FEET:
					continue
		out.append(cl)
	return out


const DIRS := ["east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east"]


func _dir_name(from: Vector2i, to: Vector2i) -> String:
	var d := Vector2(to - from)
	if d.length() < 0.01:
		return "here"
	var i := int(round(atan2(d.y, d.x) / (PI / 4.0))) % 8
	return DIRS[(i + 8) % 8]


## A move card used as a reaction: pick a square (the player from up to 8 choices, one per
## direction; automatic characters the one that dodges the action), let the other side answer
## the move, then walk it (a sidestep draws no opportunity attacks; a teleport just lands).
func _move_reaction(o: Dictionary, ev: Dictionary, x: int) -> void:
	var u: Dictionary = o.u
	var cd: Dictionary = o.cd
	var sp := a().spec(cd)
	var mv: Dictionary = sp.get("move", {})
	var feet := int(a().eval_expr(str(mv.get("feet", "5")), u, {"x": x}).value)
	var extra_rp := 0
	var extra_mana := 0
	if str(cd.id) == "can-t-escape-death" and c().rp_now(u) >= 1 and not tb._auto_for(u):
		if await tb._ask_for(u, str(cd.name), "Move up to your speed, or double it for 1 RP?", [{"id": "1", "label": "Speed (%d ft)" % feet}, {"id": "2", "label": "Double speed (%d ft, 1 RP)" % (feet * 2)}]) == "2":
			feet *= 2
			extra_rp = 1
	if str(cd.id) == "aurora-blade-style--rimestep" and int(u.get("mana", 0)) >= 1 and not tb._auto_for(u):
		if await tb._ask_for(u, str(cd.name), "Overcharge for 1 mana: three times your speed?", [{"id": "no", "label": "Speed (%d ft)" % feet}, {"id": "yes", "label": "Triple speed (%d ft, 1 mana)" % (feet * 3)}]) == "yes":
			feet *= 3
			extra_mana = 1
	var cells := _move_cells(u, cd, o.rt, ev, o.subj, feet)
	if cells.is_empty():
		tb._log("   %s has nowhere to move." % u.name)
		return
	var tele := bool(mv.get("teleport", false))
	var side := bool(mv.get("sidestep", false)) or tele
	var reach: Dictionary = tb.state.teleport_reach(u, feet) if tele else tb.state.reach_for(u, feet)
	var here := TableState.cell_of(u)
	# one choice per direction: the farthest square that way (toward: the nearest one next to it)
	var by_dir := {}
	for cl in cells:
		var dn := _dir_name(here, cl)
		var best = by_dir.get(dn)
		var cost := int(reach[cl].cost)
		if best == null or (cost < int(reach[best].cost) if str(o.rt.get("move", "")) == "toward" else cost > int(reach[best].cost)):
			by_dir[dn] = cl
	var picks: Array = by_dir.values()
	var dest: Vector2i = picks[0]
	if o.has("cell"):
		dest = o.cell
	elif tb._auto_for(u):
		for cl in picks:
			if _escapes(u, cl, ev):
				dest = cl
				break
	else:
		var buttons := []
		for i in picks.size():
			var cl: Vector2i = picks[i]
			var note := " — out of its reach" if _escapes(u, cl, ev) else ""
			buttons.append({"id": str(i), "label": "%d ft %s%s" % [int(reach[cl].cost), _dir_name(here, cl), note]})
		dest = picks[int(await tb._ask_for(u, str(cd.name), "Where does %s go?" % u.name, buttons))]
	var before := {"ap": int(u.get("ap", 0)), "rp": int(u.get("rp", 0)), "mana": int(u.get("mana", 0)), "used": (u.get("used", {}) as Dictionary).duplicate()}
	for l in a().pay(u, cd, {"x": x}):
		tb._log(l)
	u.rp = int(u.get("rp", 0)) - extra_rp
	if u.has("mana"):
		u.mana = int(u.mana) - extra_mana
	var path: Array[Vector2i] = []
	if tele:
		path.append(here)
		path.append(dest)
	else:
		path = BattleMap.path_to(reach, dest)
	# the move is an action too: the other side may answer it (first in, last out)
	var mev := {"kind": "enemy_move", "actor": u, "subjects": [u], "end": dest, "path": path,
		"label": "[b]%s[/b] moves (%s)." % [u.name, cd.name], "valid": func(_s: Dictionary) -> bool: return true}
	await window(mev)
	close(mev)
	if not c().can_act(u) or c().has_cond(u, "stun") or c().has_cond(u, "root") or u.has("stop_move"):
		u.erase("stop_move")
		u.ap = int(before.ap)
		u.rp = int(before.rp)
		if u.has("mana"):
			u.mana = int(before.mana)
		u.used = before.used
		tb._log("   %s's %s is no longer possible — cancelled and refunded." % [u.name, cd.name])
		return
	var from := here
	if tele:
		u.cell = [dest.x, dest.y]
		if tb.token_nodes.has(int(u.id)):
			(tb.token_nodes[int(u.id)] as Node3D).position = tb._token_pos(u)
	else:
		await tb._walk_path(u, path, side)
	tb._log("   %s %s %d ft %s." % [u.name, "teleports" if tele else ("sidesteps" if side else "moves"), int(reach[dest].cost), _dir_name(from, TableState.cell_of(u))])
	for l in c().zone_leave(u, path.slice(0, path.find(TableState.cell_of(u)) + 1)) + c().zone_enter(u, from):
		tb._log(l)
	tb._draw_zones()


# ================================================================ follow-ups

## One card offered at a moment its text names (after an attack, leaving reach): asks its user.
func offer_card(u: Dictionary, cd: Dictionary, tgt: Dictionary, title: String, body: String, rt: Dictionary, ev := {}) -> bool:
	if not c().active() or depth >= MAX_DEPTH or not c().alive(u) or not c().can_act(u):
		return false
	if not a().check(u, cd, {"x": 1} if (cd.x_ap or cd.x_mana or cd.x_rp) else {}).ok:
		return false
	if int(tgt.id) != int(u.id) and not a().valid_target(u, tgt, cd, tb._weapon_of(u)).ok and str(rt.get("move", "")) == "":
		return false
	var o := {"u": u, "cd": cd, "rt": rt, "subj": tgt, "tgt": tgt, "fits": true}
	if ev.is_empty():
		ev = {"kind": "follow_up", "actor": tgt, "subjects": [tgt], "label": body, "after": []}
	if a().spec(cd).has("move") and _move_cells(u, cd, rt, ev, tgt).is_empty():
		return false
	var yes := false
	if tb._auto_for(u):
		yes = not _auto_pick([o], ev).is_empty()
	elif pref(u) != "off":
		yes = await tb._ask_for(u, title, body + "\n[b]%s[/b]?" % label(o), [{"id": "no", "label": "No"}, {"id": "yes", "label": "Use %s" % cd.name}]) == "yes"
	if not yes:
		return false
	depth += 1
	await use(o, ev)
	depth -= 1
	return true


func _card(u: Dictionary, id: String) -> Dictionary:
	for cd in a().list_for(u):
		if str(cd.id) == id:
			return cd
	return {}


func _cards_on(u: Dictionary, event: String) -> Array:
	var out := []
	for cd in a().list_for(u):
		var rt: Dictionary = triggers().get(str(cd.id), {})
		if (rt.get("on", []) as Array).has(event):
			out.append(cd)
	return out


## After an attack resolved: the attacker's follow-ups (Elemental Burst on a hit, Ignite after
## Fire damage, Aftershock on a miss, Rimestep after a Frost slow), the defender's Riposte after a
## Parry and Vital Drive II after taking damage. ctx: {multi (one of several targets), keywords}.
func after_attack(att: Dictionary, def: Dictionary, roll: Dictionary, rr: Dictionary, res: Dictionary, ctx := {}) -> void:
	if not c().active() or tb.is_client():
		return
	await triumph()
	var dmain := DamageTypes.main_of(str(roll.get("dtype", "")))
	var kws: Array = ctx.get("keywords", [])
	var hit := bool(res.get("hit", false))
	var dmg := int(res.get("damage", 0))
	var what := "%s's attack on %s" % [att.name, def.name]
	for cd in _cards_on(att, "own_hit"):
		if hit and dmg > 0 and dmain in ELEMENTS:
			await offer_card(att, cd, def, str(cd.name), "%s hit (%s damage)." % [what, dmain.capitalize()], triggers()[str(cd.id)])
	for cd in _cards_on(att, "own_fire"):
		if hit and dmg > 0 and (dmain == "fire" or kws.has("Fire")) and c().alive(def):
			await offer_card(att, cd, def, str(cd.name), "%s dealt Fire damage." % what, triggers()[str(cd.id)])
	if not hit and not ctx.get("multi", false) and not bool(roll.get("ranged", false)):
		await aftershock(att, def, str(rr.get("reaction", "none")) == "dodge")
	if not hit and c().alive(def):
		if rr.get("extra", {}).has("on_miss"):
			for l in a().apply_effects(def, att, rr.extra.on_miss, {}):
				tb._log(l)
		if str(rr.get("reaction", "none")) == "dodge" and c().has_flag(def, "harlequin_motley"):
			# Harlequin's Motley: after a successful Dodge the next attack is a Trick Attack
			for l in c().add_condition(def, "next_trick", 0, c().until_end_of_next(int(def.id)), int(def.id)):
				tb._log(l)
	for cd in _cards_on(att, "own_frost_slow"):
		var sl: Dictionary = c().conds(def).get("slow", {})
		if hit and (dmain == "frost" or kws.has("Frost")) and int(sl.get("source", -1)) == int(att.id):
			await offer_card(att, cd, def, str(cd.name), "%s slowed %s with Frost." % [att.name, def.name], triggers()[str(cd.id)])
	if int(rr.get("extra", {}).get("parried", -1)) == int(def.id) and c().alive(def):
		for cd in _cards_on(def, "parried"):
			if await offer_card(def, cd, att, str(cd.name), "%s parried %s's attack." % [def.name, att.name], triggers()[str(cd.id)]):
				break
	if hit and dmg > 0 and c().alive(def) and not c().flag(def, "downed"):
		await vital_drive(def, dmg)


## Thread of Triumph: its bearer scored a critical (Combat.resolve notes who gave the thread): the giver
## may spend 1 RP to give them Haste (+2 AP for the rest of this turn, once per turn).
func triumph() -> void:
	if tb.is_client():
		return
	for t in tb.state.tokens.duplicate():
		if not t.has("triumph_by"):
			continue
		var by: Dictionary = tb.state.token(int(t.triumph_by))
		t.erase("triumph_by")
		if not c().active() or by.is_empty() or not c().alive(t) or not c().can_act(by) or c().flag(by, "downed") or c().rp_now(by) < 1 or c().has_cond(t, "haste"):
			continue
		var yes := false
		if tb._auto_for(by):
			yes = c().is_current(t) and c().rp_now(by) >= 2      # keeps 1 RP for Dodge / Block
		else:
			yes = await tb._ask_for(by, "Thread of Triumph", "[b]%s[/b] scored a critical hit. Spend 1 RP to give them Haste (+2 AP this turn)?%s" % [t.name, "" if c().is_current(t) else " It isn't their turn now."],
				[{"id": "no", "label": "No"}, {"id": "yes", "label": "Haste (1 RP)"}]) == "yes"
		if not yes:
			continue
		by.rp = int(by.get("rp", 0)) - 1
		tb._log("   [b]%s[/b] pulls the Thread of Triumph (1 RP)." % by.name)
		for l in c().rp_spent(by) + a().apply_effects(by, t, [{"cond": "haste", "until": "target_end_this"}, {"ap": "2"}]):
			tb._log(l)


## Aftershock (0 RP, 1 mana) when your melee attack misses: Half Pierce Physical damage equal to
## your Power to the target (half if it Dodged) and every enemy within 5 ft of it.
func aftershock(att: Dictionary, def: Dictionary, dodged: bool) -> void:
	var cd := _card(att, "aftershock")
	if cd.is_empty() or not a().check(att, cd).ok or not c().alive(def):
		return
	var yes := false
	if tb._auto_for(att):
		yes = tb.auto_spends(att) and int(att.get("mana", 0)) >= 3
	elif pref(att) != "off":
		yes = await tb._ask_for(att, "Aftershock", "%s's attack on %s missed. Aftershock (1 mana): Power damage to %s and every enemy within 5 ft?" % [att.name, def.name, def.name],
			[{"id": "no", "label": "No"}, {"id": "yes", "label": "Aftershock"}]) == "yes"
	if not yes:
		return
	for l in a().pay(att, cd):
		tb._log(l)
	var pw := int(c().profile(att).power)
	var hit := [def]
	for o in tb.state.tokens:
		if int(o.id) != int(def.id) and Combat.hostile(att, o) and c().alive(o) and c().distance_ft(o, def) <= BattleMap.FEET:
			hit.append(o)
	for o in hit:
		var n := pw / 2 if (dodged and int(o.id) == int(def.id)) else pw
		var guard := int(c().profile(o).get("guard", 0)) / 2      # Half Pierce: half the Guard counts
		var d := maxi(0, n - guard)
		var tm := c().type_mult(o, "physical")
		d = int(floor(d * tm))
		tb._log("   Aftershock: %s takes %d (Power %d%s, half Guard %d)." % [o.name, d, n, ", halved: it Dodged" if n != pw else "", guard])
		for l in c().apply_damage(o, d):
			tb._log(l)


## Vital Drive II (0 RP, X mana) after an attack damaged you: heal 5 x the mana spent, no more
## than the damage that attack did.
func vital_drive(def: Dictionary, dmg: int) -> void:
	var cd := _card(def, "vital-drive-ii")
	if cd.is_empty() or not a().check(def, cd, {"x": 1}).ok:
		return
	var most := mini(int(def.get("mana", 0)), int(ceil(dmg / 5.0)))
	if most <= 0:
		return
	var x := 0
	if tb._auto_for(def):
		x = most if tb.auto_spends(def) and int(def.get("mana", 0)) >= most + 2 else 0
	elif pref(def) != "off":
		var opts := [{"id": "0", "label": "No"}]
		for i in range(1, most + 1):
			opts.append({"id": str(i), "label": "X = %d: heal %d (%d mana)" % [i, mini(5 * i, dmg), i]})
		x = int(await tb._ask_for(def, "Vital Drive II", "%s took %d damage. Heal with Vital Drive II?" % [def.name, dmg], opts))
	if x <= 0:
		return
	for l in a().pay(def, cd, {"x": x}):
		tb._log(l)
	for l in c().heal(def, mini(5 * x, dmg)):
		tb._log(l)


## Can't Escape Death: after an enemy that left your melee reach finishes moving, sidestep toward it.
func after_left(mover: Dictionary, left: Array) -> void:
	if not c().active() or tb.is_client():
		return
	for id in left:
		var r: Dictionary = tb.state.token(int(id))
		if r.is_empty() or not c().alive(mover):
			continue
		for cd in _cards_on(r, "left_reach_after"):
			await offer_card(r, cd, mover, str(cd.name), "%s left %s's reach and stopped moving." % [mover.name, r.name], triggers()[str(cd.id)],
				{"kind": "follow_up", "actor": mover, "subjects": [mover], "label": "", "after": []})


## Opportunity-attack options from cards (No getting past!, Scorching Reprisal, Unrelenting
## Assault): [{id, label, ok, why, cd, kind, rp}]. only_unrelenting: the mover isn't provoking
## (sidestep, Disengage) but Unrelenting Assault still works on a willing move.
func opportunity_cards(att: Dictionary, def: Dictionary, only_unrelenting := false) -> Array:
	var out := []
	for cd in a().list_for(att):
		var id := str(cd.id)
		if only_unrelenting and id != "unrelenting-assault":
			continue
		if not id in ["no-getting-past-", "scorching-reprisal", "unrelenting-assault"]:
			continue
		var chk := a().check(att, cd)
		var tv := a().valid_target(att, def, cd, tb._weapon_of(att))
		if id == "no-getting-past-":
			out.append({"id": "card:%s:light" % id, "label": "No getting past! Light, Sure Hit (0 RP)", "ok": chk.ok and tv.ok, "why": chk.why if not chk.ok else tv.why, "cd": cd, "kind": "light", "rp": 0})
			out.append({"id": "card:%s:heavy" % id, "label": "No getting past! Heavy, Sure Hit (1 RP)", "ok": chk.ok and tv.ok and c().rp_now(att) >= 1, "why": chk.why if not chk.ok else (tv.why if not tv.ok else "needs 1 RP"), "cd": cd, "kind": "heavy", "rp": 1})
		else:
			out.append({"id": "card:%s:heavy" % id, "label": "%s: Heavy (%s)" % [cd.name, tb._cost_text(cd)], "ok": chk.ok and tv.ok, "why": chk.why if not chk.ok else tv.why, "cd": cd, "kind": "heavy", "rp": 0})
	return out


## The attack of a card picked as an opportunity attack: pay it, then roll, react and resolve
## like any attack (its keywords, on-damage effects; Scorching Reprisal makes the next basic one
## against the same target free).
func card_attack(att: Dictionary, def: Dictionary, o: Dictionary) -> void:
	var cd: Dictionary = o.cd
	for l in a().pay(att, cd):
		tb._log(l)
	att.rp = int(att.get("rp", 0)) - int(o.get("rp", 0))
	var w: Dictionary = tb._weapon_of(att)
	var mods := a().attack_mods(att, cd, w)
	var sp := a().spec(cd)
	await tb._ask_armor(a().attack_props(att, cd, w), def)
	var roll := c().roll_attack(att, str(o.kind), w, mods)
	roll.hold_miss = true
	var tr: Dictionary = await tb._attack_tricks(att, def, roll, "none")
	if tr.get("negated", false):
		return
	def = tr.get("target", def)
	var rr: Dictionary = await tb._choose_reaction(att, def, roll, "none")
	await tb._crit_tricks(att, def, roll, rr, "none")
	var res := c().resolve(att, def, roll, str(rr.reaction), "none", rr.extra)
	for l in res.lines:
		tb._log(l)
	tb._poison_hit(att, def, res)
	if res.hit and int(res.damage) > 0 and sp.has("on_damage"):
		var eff: Array = sp.on_damage
		if str(cd.id) == "no-getting-past-" and c().has_cond(def, "slow"):
			eff = [{"cond": "root", "until": "target_end_this"}]      # "If the target is already Slowed, they become Rooted"
		for l in a().apply_effects(att, def, eff, {}):
			tb._log(l)
	if str(cd.id) == "scorching-reprisal":
		for l in c().add_condition(att, "free_opp", 0, c().until_start_of(int(att.id)), int(def.id)):
			tb._log(l)
	res = await tb._fix_miss(att, def, roll, rr, res, "none")
	await tb._miss_tricks(att, def, roll, res)
	await after_attack(att, def, roll, rr, res, {"keywords": cd.keywords})
	if await tb._group_followups(att, def, roll, res):
		await tb._sweeping_arc(att, def, w)
