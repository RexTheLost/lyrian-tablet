extends SceneTree
## Balance runner: real-engine 1v1 duels for class balance (driven by tools/balance_sim.py).
## Each fight is a fresh table scene with two equal-EXP characters made by the game's own
## CharacterBuilder (via AutoBuilder helpers), fought with the real attack / ability / reaction
## code. A full-turn AI (below) picks actions; reactions use the table's automatic picks
## (rulebook: the defender chooses after seeing the roll).
##   godot --headless --path . --script res://tests/balance_runner.gd -- <job.json> <out.json>
## job: {"builds": {key: {"t1": classId, "t2": classId, "role": AutoBuilder role}},
##       "fights": [[keyA, keyB, n], ...], "seed": int, "max_rounds": int}
## out: {"results": [{"a", "b", "n", "a_wins", "b_wins", "draws", "rounds", "errors"}],
##       "builds": {key: {"errors": [...], "abilities": n, "automated": n, "unautomated": [names]}}}

const START_EXP := 700          # on top of the 1000 creation EXP: T1 mastered (800) + T2 mastered (900)
var rd: RulesData
var sheets := {}
var build_info := {}
var max_rounds := 15
var _table: Node3D = null       # one table scene reused for up to 40 fights (loading one costs ~2 s)
var _fights_on_table := 0


func frames(n: int) -> void:
	for i in n:
		await process_frame


func _initialize() -> void:
	Engine.time_scale = float(OS.get_environment("BAL_TIMESCALE")) if OS.has_environment("BAL_TIMESCALE") else 200.0      # tweens / timers (token moves, dice) finish at once
	Engine.max_fps = 0
	OS.low_processor_usage_mode = false      # (project setting: it sleeps ~7 ms a frame)
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		print("usage: -- <job.json> <out.json>")
		quit(2)
		return
	var job: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	if OS.has_environment("BAL_EFFECTS"):
		# test variants: these ability_effects entries replace the real ones for this run only
		var patch = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("BAL_EFFECTS")))
		var tb := Abilities.effects_table()
		for k in (patch if patch is Dictionary else {}):
			tb[k] = patch[k]
	rd = RulesData.open()
	seed(int(job.get("seed", 1)))
	max_rounds = int(job.get("max_rounds", 15))
	for k in job.builds:
		var spec: Dictionary = job.builds[k]
		sheets[k] = make_sheet(spec, k)
	var results := []
	var t0 := Time.get_ticks_msec()
	for f in job.fights:
		var a := str(f[0])
		var b := str(f[1])
		var n := int(f[2])
		var r := {"a": a, "b": b, "n": n, "a_wins": 0, "b_wins": 0, "draws": 0, "rounds": 0.0, "a_hp": 0.0, "b_hp": 0.0}
		for i in n:
			# alternate sides so neither build always gets the same start square
			var flip := i % 2 == 1
			var out: Dictionary = await fight(sheets[b] if flip else sheets[a], sheets[a] if flip else sheets[b])
			var wa := str(out.winner) == ("b" if flip else "a")
			var wb := str(out.winner) == ("a" if flip else "b")
			if wa:
				r.a_wins += 1
			elif wb:
				r.b_wins += 1
			else:
				r.draws += 1
			r.rounds += float(out.rounds) / n
			r.a_hp += float(out.hp_b if flip else out.hp_a) / n
			r.b_hp += float(out.hp_a if flip else out.hp_b) / n
		results.append(r)
		print("FIGHT %s vs %s: %d-%d-%d (%.1fs total)" % [a, b, r.a_wins, r.b_wins, r.draws, (Time.get_ticks_msec() - t0) / 1000.0])
	var f := FileAccess.open(args[1], FileAccess.WRITE)
	f.store_string(JSON.stringify({"results": results, "builds": build_info}, "  "))
	f.close()
	print("DONE %d matchups in %.1fs" % [results.size(), (Time.get_ticks_msec() - t0) / 1000.0])
	quit(0)


# ================================================================ builds

## Human, standard arrays by role, T1 then T2 mastered (all 8 steps), Heart / Soul into the role's
## best stats, a proficient weapon and the best armor it may wear. No breakthroughs, no items.
func make_sheet(spec: Dictionary, key: String) -> Dictionary:
	var a := AutoBuilder.new()
	a.rd = rd
	a.rng.seed = 7
	a.role = AutoBuilder.ROLES.get(str(spec.get("role", "fighter")), AutoBuilder.ROLES.fighter)
	if spec.has("main"):
		a.role = a.role.duplicate()
		a.role.main = spec.main          # main-stat priority for the 5/4/4/3 array and Heart / Soul picks
	if spec.has("groups"):
		a.role = a.role.duplicate()
		a.role.groups = spec.groups + a.role.groups      # weapon groups to pick when a class offers a choice
	a.b = CharacterBuilder.new(rd)
	a.b.awards = {"exp": START_EXP, "ip": 0, "clim": 0, "items": {}}
	a._race("human")
	a._stats()
	a._profs()
	var errs := []
	for id in [str(spec.t1), str(spec.t2)]:
		if a.b.class_data(id).is_empty():
			errs.append("no class " + id)
			continue
		a.b.set_class_steps(id, 8)
		var e := a.b.class_entry(id)
		e.req_ok = true
		var kg := a.b.key_skill_grant(a.b.class_data(id))
		if int(kg.points) > 0:
			e["key_skills"] = {}
			a._spread(e.key_skills, kg.allowed, int(kg.points), 5, false)
		a._class_skills(id, e)
		e.heart = a._best_stat(CharacterBuilder.stats_in(CharacterBuilder.text_of(a.b.class_data(id), "heart")))
		e.soul = a._best_stat(CharacterBuilder.stats_in(CharacterBuilder.text_of(a.b.class_data(id), "soul")))
	a._profs()
	a._free_skills()
	_gear(a, spec)
	a.b.name = key
	var all := a.b.all_errors()
	for k in all:
		for m in all[k]:
			if k != "breakthroughs":
				errs.append("%s: %s" % [k, m])
	var sh := AutoBuilder.sheet(a.b)
	# which of its abilities the app can resolve (the rest are GM-only cards: the AI can't use them)
	var ch := Character.from_dict(sh)
	var names_auto := []
	var names_gm := []
	for idx in ch.abilities:
		var ab := rd.by_index(str(idx))
		if ab.is_empty():
			continue
		var cd := Abilities.card(ab)
		var sp: Dictionary = Abilities.effects_table().get(str(cd.id), {})
		if sp.is_empty() or (sp.size() == 1 and sp.has("note")):
			names_gm.append(str(cd.name))
		else:
			names_auto.append(str(cd.name))
	build_info[key] = {"errors": errs, "automated": names_auto, "gm_only": names_gm,
		"main": a.b.main.duplicate(), "max_hp": ch.max_hp()}
	return sh


## A weapon it is proficient with (the role's favourites, then any weapon item), the heaviest
## armor it may wear (light when it has spells: armor weakens some of them).
func _gear(a: AutoBuilder, spec: Dictionary) -> void:
	var b := a.b
	var wants: Array = []
	if spec.has("weapon"):
		wants.append(str(spec.weapon))
	# the tier-2 / tier-1 classes' own weapon proficiencies first (a Fencer fights with a dueling weapon)
	for cid in [str(spec.get("t2", "")), str(spec.get("t1", ""))]:
		var cl: Dictionary = rd.find("classes", "classId", cid)
		var kt := str(rd.by_index(str(cl.get("keyAbility", ""))).get("benefit1", "")).to_lower()
		if not "proficien" in kt:
			continue
		for it in rd.get_list("items"):
			var need := b.item_needs(str(it.itemId)) if Combat.is_weapon(it) else ""
			if need != "" and need.to_lower() in kt and not wants.has(str(it.itemId)):
				wants.append(str(it.itemId))
	wants.append_array(a.role.weapons)
	for it in rd.get_list("items"):
		if Combat.is_weapon(it):
			wants.append(str(it.itemId))
	for id in wants:
		var need := b.item_needs(id)
		if need != "" and not b.is_proficient(need):
			continue
		if a._buy(id):
			break
	for id in (["armor--light-"] if str(spec.get("role", "")) in ["mage", "healer", "rogue", "face", "ranger"] else ["armor--heavy-", "armor--medium-", "armor--light-"]):
		var need := b.item_needs(id)
		if (need == "" or b.is_proficient(need)) and a._buy(id):
			break


# ================================================================ one fight

func fight(sa: Dictionary, sb: Dictionary) -> Dictionary:
	var p0 := Time.get_ticks_msec()
	if _table == null or _fights_on_table >= 40:
		if _table != null:
			_table.queue_free()
			await frames(1)
		_table = load("res://ui/table/table.tscn").instantiate()
		root.add_child(_table)
		await frames(1)
		_fights_on_table = 0
	_fights_on_table += 1
	var t: Node3D = _table
	# a clean table: no tokens, zones, combat or log from the last fight
	t.state.combat = {}
	for o in t.state.tokens.duplicate():
		t.state.remove_token(int(o.id))
	t.characters.clear()
	t.state.zones = []
	t.state.roll_log = []
	t.weapon_choice = {}
	t._rebuild_tokens()
	var p1 := Time.get_ticks_msec()
	if OS.has_environment("BAL_PROF"):
		var f0 := Time.get_ticks_msec()
		await frames(50)
		print(" 50 frames with the table: %dms" % (Time.get_ticks_msec() - f0))
		p1 = Time.get_ticks_msec()
	t.auto_party = true
	t.auto_enemies = true
	t.sim_fast = true
	if OS.has_environment("BAL_NOPROC"):
		for n in t.find_children("*", "Control", true, false):
			n.process_mode = Node.PROCESS_MODE_DISABLED
	var ta: Dictionary = t.add_character_sheet(sa.duplicate(true), "a")
	var tb: Dictionary = t.add_character_sheet(sb.duplicate(true), "b")
	tb.side = "enemy"
	ta.cell = [4, 4]
	tb.cell = [8, 4]          # 20 ft apart
	t._rebuild_tokens()
	t.start_combat([], -1)
	t.begin_round()
	for tok in [ta, tb]:
		var ws: Array = t.cmb().profile(tok).weapons
		var best := 0
		for wi in ws.size():
			if not bool(ws[wi].get("unarmed", false)):
				best = wi
				break
		t.weapon_choice[int(tok.id)] = best
	var c: Combat = t.cmb()
	var guard := 0
	while t.in_combat() and _up(ta) and _up(tb) and int(t.state.combat.get("round", 0)) <= max_rounds and guard < 400:
		guard += 1
		var cur := int(c.current_id())
		var tok: Dictionary = t.state.token(cur)
		if not tok.is_empty() and c.phase() == "turns":
			var q0 := Time.get_ticks_msec()
			await take_turn(t, tok)
			if OS.has_environment("BAL_PROF"):
				print("  turn %s r%d: %dms" % [tok.name, int(t.state.combat.get("round", 0)), Time.get_ticks_msec() - q0])
		if t.in_combat() and int(c.current_id()) == cur and not t.busy:
			t._end_turn()
		await frames(1)
	var out := {"winner": "a" if _up(ta) and not _up(tb) else ("b" if _up(tb) and not _up(ta) else "draw"),
		"rounds": int(t.state.combat.get("round", 0)),
		"hp_a": float(ta.hp) / maxf(1.0, float(ta.max_hp)), "hp_b": float(tb.hp) / maxf(1.0, float(tb.max_hp))}
	if str(out.winner) == "draw" and _up(ta) and _up(tb):
		# out of rounds: the healthier side (by HP share) takes it
		out.winner = "a" if out.hp_a > out.hp_b + 0.05 else ("b" if out.hp_b > out.hp_a + 0.05 else "draw")
	if OS.has_environment("BAL_LOG"):
		var lf := FileAccess.open(OS.get_environment("BAL_LOG"), FileAccess.WRITE)
		for e in t.state.roll_log:
			lf.store_line(RegEx.create_from_string("\\[[^\\]]*\\]").sub(str(e.get("text", "")), "", true))
		lf.close()
	if OS.has_environment("BAL_PROF"):
		print(" setup %dms, fight %dms" % [p1 - p0, Time.get_ticks_msec() - p1])
	return out


func _up(tok: Dictionary) -> bool:
	return int(tok.get("hp", 0)) > 0 and not bool(tok.get("downed", false)) and not bool(tok.get("dead", false))


# ================================================================ the full-turn AI

const COND_VALUE := {"prone": 6.0, "stun": 25.0, "daze": 6.0, "unbalanced": 4.0, "toxic": 8.0, "bleeding": 8.0,
	"burning": 6.0, "stagger": 2.0, "weakened": 12.0, "shaken": 5.0, "slow": 1.0, "root": 3.0, "blinded": 6.0,
	"sunder": 6.0, "expose": 2.0, "soaked": 0.5, "scorpion_venom": 7.0, "challenge": 0.5, "fear": 2.0,
	"petrified": 30.0, "calcification": 4.0, "sickened": 3.0, "charm": 6.0, "silenced": 3.0}


## Spend the whole turn: repeat the best-scoring legal option until nothing useful is left.
func take_turn(t: Node3D, tok: Dictionary) -> void:
	var c: Combat = t.cmb()
	for step in 10:
		if not t.in_combat() or int(c.current_id()) != int(tok.id) or not _up(tok):
			return
		if step == 0:
			t.ai_gm.stand_up_if_prone(tok)      # the game's own rule: knocked down, it gets up first
		var k0 := Time.get_ticks_usec()
		var opts: Array = t.ai_gm.enemy_options(tok)
		# the game's AI offers "move toward" only when nothing else reaches; a melee build with a
		# weak ranged poke must still be able to close in, so it is always on the menu here
		for f in t.state.tokens:
			if Combat.hostile(tok, f) and t.cmb().alive(f) and not bool(f.get("downed", false)) \
					and not opts.any(func(o): return bool(o.get("move", false)) and int(o.get("target", -1)) == int(f.id)) \
					and not bool(t.cmb().attack_check(tok, f, "light", t._weapon_of(tok)).ok):
				opts.append({"label": "Move toward %s" % f.name, "kind": "light", "target": int(f.id), "move": true})
		var k1 := Time.get_ticks_usec()
		var best := {}
		var best_s := 0.0
		for o in opts:
			var s := score(t, tok, o)
			if s > best_s:
				best_s = s
				best = o
		if best.is_empty():
			return
		var snap0 := _snap(t, tok)
		var k2 := Time.get_ticks_usec()
		await act(t, tok, best)
		if OS.has_environment("BAL_PROF"):
			print("    opts %dus  score %dus  act %dus  (%s)" % [k1 - k0, k2 - k1, Time.get_ticks_usec() - k2, str(best.get("label", ""))])
		if _snap(t, tok) == snap0:
			return       # nothing happened (refused or cancelled): don't loop on it


## What an action can change on the actor: AP, mana, RP, square, abilities used, conditions, effects.
func _snap(t: Node3D, tok: Dictionary) -> String:
	return JSON.stringify([tok.get("ap", 0), tok.get("mana", 0), tok.get("rp", 0), tok.get("cell", []), tok.get("used", {}),
		t.cmb().conds(tok).keys(), (tok.get("effects", []) as Array).size(), t.state.roll_log.size()])


func _card(t: Node3D, tok: Dictionary, id: String) -> Dictionary:
	for x in t.abl().list_for(tok):
		if str(x.id) == id:
			return x
	return {}


func score(t: Node3D, tok: Dictionary, o: Dictionary) -> float:
	var c: Combat = t.cmb()
	var p := c.profile(tok)
	var target: Dictionary = t.state.token(int(o.get("target", (o.get("targets", [-1]) as Array)[0] if not (o.get("targets", []) as Array).is_empty() else -1)))
	if o.has("ability"):
		var cd := _card(t, tok, str(o.ability))
		if cd.is_empty():
			return 0.0
		var sp: Dictionary = t.abl().spec(cd)
		var v := 0.0
		if sp.has("attack"):
			var at: Dictionary = sp.attack
			var kind := str(at.get("kind", "light"))
			var cnt := float(int(str(at.get("count", "1")))) if str(at.get("count", "1")).is_valid_int() else 1.0
			var dmg := (5.0 + int(p.power)) if kind == "light" else (14.0 + 2.0 * int(p.power))
			if at.has("expr") and str(at.expr).is_valid_int():
				dmg = float(int(str(at.expr)))
			v += dmg * cnt
		for list_key in ["on_damage", "on_hit"]:
			for e in sp.get(list_key, []):
				v += _effect_value(t, tok, target, e)
		if sp.has("save"):
			for e in (sp.save as Dictionary).get("on_fail", []):
				v += 0.6 * _effect_value(t, tok, target, e)
		for e in sp.get("effects", []):
			v += _effect_value(t, tok, target if str(sp.get("target", "")) != "self" else tok, e)
		for e in sp.get("self", []):
			v += _effect_value(t, tok, tok, e)
		if sp.has("effect") and int(t.state.combat.get("round", 0)) <= 2:
			v += 6.0         # stances / songs / concentrations: worth it early
		if v <= 0.0:
			v = 2.0          # something the app resolves but this AI can't value: a last resort
		var ap := maxi(1, int(cd.ap) + (1 if c.has_cond(tok, "unbalanced") and sp.has("attack") else 0))
		return v / ap - 1.2 * int(cd.mana) / ap
	if str(o.get("kind", "")) in ["light", "heavy"] and not target.is_empty():
		var kind := str(o.kind)
		var bv := (5.0 + int(p.power)) if kind == "light" else (14.0 + 2.0 * int(p.power)) / 2.0
		# moving in to attack: worth nearly the attack itself, so melee builds close the gap
		# instead of plinking with weak ranged abilities
		return 0.9 * bv if bool(o.get("move", false)) else bv
	return 0.0


func _effect_value(t: Node3D, tok: Dictionary, target: Dictionary, e: Dictionary) -> float:
	var c: Combat = t.cmb()
	var v := 0.0
	if e.has("cond"):
		var n := str(e.cond)
		if not target.is_empty() and target != tok:
			if c.has_cond(target, n):
				return 0.0
			v += float(COND_VALUE.get(n, 1.0))
		else:
			v += 3.0 if int(t.state.combat.get("round", 0)) <= 2 or not c.has_cond(tok, n) else 0.0
	if e.get("prone", false) and not target.is_empty() and not bool(target.get("prone", false)):
		v += COND_VALUE.prone
	for k in ["heal", "heal_self"]:
		if e.has(k):
			var miss := int(tok.max_hp) - int(tok.hp)
			v += minf(12.0, miss * 0.5) if miss * 2 > int(tok.max_hp) else 0.0
	if e.has("dmg"):
		v += 6.0
	if e.has("temp_hp"):
		v += 6.0
	if e.has("save_or"):
		for e2 in e.save_or:
			v += 0.6 * _effect_value(t, tok, target, e2)
	if e.has("hp_cost_div"):
		# paying HP: never into a knockout, never into an attack the target can still Dodge
		var cost := int(tok.max_hp) / int(e.hp_cost_div)
		if int(tok.hp) <= cost + 5 or (not target.is_empty() and target != tok and c.rp_now(target) >= 2):
			v -= 100.0
		else:
			v -= cost * 0.5
	return v


func act(t: Node3D, tok: Dictionary, opt: Dictionary) -> void:
	if opt.has("ability"):
		var cd := _card(t, tok, str(opt.ability))
		var targets: Array = (opt.get("targets", []) as Array).map(func(i): return t.state.token(int(i))).filter(func(o): return not o.is_empty())
		if not cd.is_empty() and t.abl().check(tok, cd, {"x": int(opt.get("x", 0))}).ok:
			await t._execute_ability(tok, cd, targets, int(opt.get("x", 0)))
		return
	var target: Dictionary = t.state.token(int(opt.get("target", -1)))
	if target.is_empty():
		return
	if bool(opt.get("move", false)):
		var rb: Dictionary = t.reach_budget(tok, "move")
		if int(rb.budget) > 0:
			var rch: Dictionary = t.state.reach_for(tok, int(rb.budget))
			var tc := TableState.cell_of(target)
			var best := Vector2i(-1, -1)
			var best_d := 999
			for cell in rch:
				var d := maxi(absi(cell.x - tc.x), absi(cell.y - tc.y))
				if d >= 1 and d < best_d and t.state.token_at(cell).is_empty():
					best_d = d
					best = cell
			if best != Vector2i(-1, -1):
				var path := BattleMap.path_to(rch, best)
				if not path.is_empty():
					await t._move_token(tok, path, rch, str(rb.mode), false)
	var kind := str(opt.get("kind", ""))
	if kind != "" and t.in_combat() and bool(t.cmb().attack_check(tok, target, kind, t._weapon_of(tok)).ok):
		await t.attack(tok, target, kind)
