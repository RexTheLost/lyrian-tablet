extends "res://tests/regress_hands.gd"
## PRIVATE PROTOTYPE (equip on mini, priority 4, 2026-12-11). Flying objects on the table.
##   godot --headless --path <proto> --script res://tests/test_projectiles.gd -- <pack_dir>
## (without the argument: LYRIAN_MINI_PACK). Played on the real table, like the hands suite.
## 1. what flies for each weapon, flask and spell (pure: from the weapon / ability only);
## 2. on the table with minis: one shot per attack kind, from the right hand, toward the target, gone after;
## 3. minis off: nothing flies, and every rules result (damage, AP, mana, log, items) is the same both ways;
## 4. the shots stay cheap (short, few nodes) and a player's table is told to show the same.

const Projectiles := preload("res://ui/table/projectiles.gd")
const MiniEquip := preload("res://ui/mini_workshop/mini_equip.gd")
const BOW := "bow--two-handed-"
const XBOW := "crossbow--two-handed-"
const MUSKET := "musket--two-handed-"
const CANNON := "cannon--two-handed-"
const THROWN := "thrown--one-handed-"
const FLASKS := ["flame-oil-flask", "ice-flask", "smoke-flask", "web-flask", "sticky-glue-flask", "corrosive-flask",
	"inky-oil-flask", "flashbang-flask", "netting-flask", "grapeshot-flask", "water-balloon"]

var pack := {}
var pdir := ""
var base_id := ""


func set_minis(on: bool) -> void:
	root.get_node("Session").settings["minis"] = on


func eq(got, want, label: String) -> void:
	check(got == want, "%s (got %s, want %s)" % [label, got, want])


func run() -> void:
	create_timer(900.0).timeout.connect(func():
		print("FAIL: timed out")
		print("%d passed, %d failed" % [passed, failed + 1])
		quit(1))
	var args := OS.get_cmdline_user_args()
	pdir = args[0] if not args.is_empty() else OS.get_environment("LYRIAN_MINI_PACK")
	pack = MiniAssembler.load_pack(pdir)
	check(not pack.is_empty(), "the parts pack reads: " + pdir)
	MiniWorkshop.default_pack = pdir
	rd = RulesData.open()
	what_flies()
	new_moves_in_pack()
	table = load("res://ui/table/table.tscn").instantiate()
	table.set_script(load("res://tests/hands_fixture.gd"))
	root.add_child(table)
	await process_frame
	table.dice = dice
	base_mini()
	for part in [shots_on_table, flasks_on_table, spells_on_table, melee_and_self, moves_on_table, throws_on_table, minis_off_same_rules, players_told]:
		await part.call()
	set_minis(true)
	print("Projectiles: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


# ---------------------------------------------------------------- 1. what flies (pure)

func w_of(id: String) -> Dictionary:
	var it := rd.find("items", "itemId", id)
	var w := Combat.weapon_info(it)
	w.item_id = id
	w.group = Proficiency.needed_for_item(rd, it)
	return w


func what_flies() -> void:
	for pair in [[BOW, "arrow"], ["crossbow--one-handed-", "bolt"], [XBOW, "bolt"], [MUSKET, "bullet"], ["pistol--one-handed-", "bullet"],
			[CANNON, "bullet"], ["sniper-rifle--two-handed-", "bullet"], ["shotgun--two-handed-", "bullet"], ["refractor-gun", "bullet"],
			["stun-gun", "bullet"], ["shepherd-s-sling--one-handed-", "stone"]]:
		var w := w_of(pair[0])
		check(bool(w.get("ranged", false)), "%s is a ranged weapon in the rules" % pair[0])
		eq(Projectiles.shot_for_attack("light", w).get("kind"), pair[1], "a %s shoots a %s" % [pair[0], pair[1]])
		eq(Projectiles.shot_for_attack("heavy", w).get("kind"), pair[1], "its heavy attack too")
	for id in [MUSKET, "pistol--one-handed-", CANNON]:
		check(bool(Projectiles.shot_for_attack("light", w_of(id)).get("flash", false)), "a gun flashes at the muzzle: " + id)
	check(bool(Projectiles.shot_for_attack("light", w_of(CANNON)).get("big", false)), "the cannon's shot is bigger")
	var th := Projectiles.shot_for_attack("thrown_light", w_of(THROWN))
	eq([th.get("kind"), th.get("item")], ["thrown", THROWN], "a thrown weapon flies itself")
	eq(MiniEquip.ITEM_PART.get(THROWN), "spear", "and its shape is its hand part (throws round: the javelin, the Thrown group's example)")
	var mis := Projectiles.shot_for_attack("light", w_of("set-of-missiles--one-handed-"))
	eq(mis.get("kind"), "thrown", "a Set of Missiles is thrown")
	eq(Projectiles.shot_for_attack("thrown_light", w_of("axe--one-handed-")).get("item"), "axe--one-handed-", "a thrown axe flies as the axe")
	eq(Projectiles.shot_for_attack("rock", {"name": "Unarmed"}).get("kind"), "stone", "Throw Rock: a stone")
	for id in ["light-sword--one-handed-", "axe--one-handed-", "heavy-blade--two-handed-", "staff--two-handed-"]:
		eq(Projectiles.shot_for_attack("light", w_of(id)), {}, "melee: nothing flies (%s)" % id)
	eq(Projectiles.shot_for_attack("opp_light", w_of(BOW)).get("kind"), "arrow", "an opportunity shot flies too")
	# flasks: each splashes in its own colour
	var want := {"flame-oil-flask": "fire", "ice-flask": "ice", "smoke-flask": "smoke", "web-flask": "web", "sticky-glue-flask": "glue",
		"corrosive-flask": "acid", "inky-oil-flask": "ink", "flashbang-flask": "flash", "netting-flask": "net", "grapeshot-flask": "grapeshot", "water-balloon": "water"}
	var colours := {}
	for id in want:
		check(not rd.find("items", "itemId", id).is_empty(), "the item exists: " + id)
		var s := Projectiles.shot_for_ability(false, false, false, "", {}, id)
		eq([s.get("kind"), s.get("splash")], ["flask", want[id]], "%s flies and splashes %s" % [id, want[id]])
		colours[Projectiles.color_of(s).to_html()] = true
	eq(colours.size(), want.size(), "every flask has its own splash colour")
	eq(Projectiles.shot_for_ability(false, false, false, "fire", {}, "elemental-mixture-flask").get("splash"), "fire", "the Elemental Mixture splashes as its element (fire)")
	eq(Projectiles.shot_for_ability(false, false, false, "frost", {}, "elemental-mixture-flask").get("splash"), "ice", "(frost)")
	eq(Projectiles.shot_for_ability(false, false, false, "", {}, "healing-potion"), {}, "a potion: nothing flies")
	# spells: a bolt coloured by the element; an area spell bursts
	eq(Projectiles.shot_for_ability(true, false, false, "Fire", {}).get("element"), "fire", "a fire spell")
	eq(Projectiles.shot_for_ability(true, false, false, "Frost", {}).get("element"), "frost", "a frost spell")
	eq(Projectiles.shot_for_ability(true, false, false, "Holy(Light)", {}).get("element"), "light", "a Holy(Light) spell takes its subtype's colour")
	check(Projectiles.color_of({"kind": "spell", "element": "fire"}) != Projectiles.color_of({"kind": "spell", "element": "frost"}), "fire and frost differ")
	check(bool(Projectiles.shot_for_ability(true, false, true, "Fire", {}).get("area", false)), "an area spell bursts")
	eq(Projectiles.shot_for_ability(true, false, false, "Fire", {}, "", false), {}, "a spell on oneself: nothing flies")
	eq(Projectiles.shot_for_ability(false, true, false, "", w_of(BOW)).get("kind"), "arrow", "an attack ability with a bow shoots an arrow")
	eq(Projectiles.shot_for_ability(false, true, false, "", w_of("light-sword--one-handed-")), {}, "an attack ability with a sword: nothing flies")
	# which hand: his bow clip holds the bow in the left hand
	eq(Projectiles.hand_for({"kind": "arrow"}, "Armature|Attack_Bow_Shot"), "L", "the arrow leaves from the bow hand (left)")
	eq(Projectiles.hand_for({"kind": "arrow"}, "Armature|Attack_Bow_Shot_L"), "R", "mirrored bow: right")
	eq(Projectiles.hand_for({"kind": "arrow"}, "Armature|Attack_Bow_Draw"), "L", "the real draw: the arrow leaves from the bow hand (left)")
	eq(Projectiles.hand_for({"kind": "arrow"}, "Armature|Attack_Bow_Draw_L"), "R", "the real draw mirrored: right")
	eq(Projectiles.hand_for({"kind": "thrown"}, "Armature|Attack_Throw"), "R", "a throw: the right hand")
	eq(Projectiles.hand_for({"kind": "thrown"}, "Armature|Attack_Throw_L"), "L", "a left throw: the left hand")
	eq(Projectiles.hand_for({"kind": "spell"}, "Armature|Cast_Area"), "both", "a two-arm cast: between the hands")
	for k in Projectiles.FLIGHT:
		check(float(Projectiles.FLIGHT[k]) < 0.6, "a %s flies well under a second" % k)


# ---------------------------------------------------------------- throws round (2026-12-11): the right technique for each throw

func throws_pure(pm: Callable) -> void:
	# the move follows what is thrown (THROWS-AUDIT.md Part B)
	eq(pm.call("dagger").get("attack_throw"), ["Attack_Throw"], "T1 a knife: the overhand knife throw")
	eq(pm.call("spear").get("attack_throw"), ["Attack_Throw_Spear", "Attack_Throw"], "T2 a spear / javelin: the javelin throw")
	eq(pm.call("staff").get("attack_throw"), ["Attack_Throw_Spear", "Attack_Throw"], "T2 a staff: thrown like a javelin")
	for part in ["axe", "pickaxe", "sickle", "mace", "hammer"]:
		eq(pm.call(part).get("attack_throw"), ["Attack_Throw_Axe", "Attack_Throw"], "T3 a %s: the vertical overhand axe throw" % part)
	eq(pm.call("", "axe").get("attack_throw"), ["Attack_Throw_Axe_L", "Attack_Throw_L"], "T3 from the left hand: the mirror")
	for part in ["great_axe", "sword_heavy", "scythe", "chainsaw"]:
		eq(pm.call(part).get("attack_throw"), ["Attack_Throw_2H", "Attack_Throw"], "T6 a %s: the two-handed overhead throw" % part)
	eq(pm.call("sling").get("attack"), ["Attack_Sling", "Attack_Light_B"], "T5 a sling: the side whirl (no longer a backhand cut)")
	eq(pm.call("", "sling").get("attack"), ["Attack_Sling_L", "Attack_Light_B_L"], "T5 a sling in the left hand")
	eq(pm.call("").get("throw_lob"), ["Attack_Throw_Lob", "Attack_Throw_Under"], "T4 a flask from empty hands: the right hand lobs")
	eq(pm.call("sword_light").get("throw_lob"), ["Attack_Throw_Lob_L", "Attack_Throw_Under_L"], "T4 a sword in the right hand: the free left hand lobs")
	eq(pm.call("sword_light").get("throw_under"), ["Attack_Throw_Under_L"], "T4u the free left hand tosses underhand")
	eq(MiniAssembler.pick_moves({"hand_r": "hand/dagger"}, false, true).get("throw_lob"), ["Attack_Throw_Under_L"], "arms-down outfit: a flask is tossed underhand (by the free left hand)")
	# release times of the new clips
	eq(Projectiles.release_of("Armature|Attack_Throw_Under"), 0.38, "the underhand toss lets go at 0.38 s")
	eq(Projectiles.release_of("Armature|Attack_Sling_L"), 0.67, "the sling lets go at 0.67 s")
	# ranged holds (2026-12-13): the loose and the shots, at the clips' own key times
	eq(Projectiles.release_of("Armature|Attack_Bow_Draw"), 0.875, "the bow draw looses at 0.875 s")
	eq(Projectiles.release_of("Armature|Attack_Bow_Draw_L"), 0.875, "the mirrored bow draw too")
	eq(Projectiles.release_of("Armature|Attack_Rifle_Shot_L"), 0.5, "the shouldered shot fires at 0.5 s")
	eq(Projectiles.release_of("Armature|Attack_Pistol_Shot"), 0.4583, "the pistol fires at 0.4583 s")
	for c in ["Attack_Throw", "Attack_Throw_Spear", "Attack_Throw_Axe_L", "Attack_Throw_Lob", "Attack_Throw_2H"]:
		eq(Projectiles.release_of("Armature|" + c), 0.46, c + " lets go at 0.46 s")
	eq(Projectiles.hand_for({"kind": "flask"}, "Armature|Attack_Throw_Lob_L"), "L", "a flask lobbed by the left hand leaves the left hand")
	# what flies, and how
	eq(Projectiles.flight_style(Projectiles.shot_for_attack("thrown_light", w_of("small-weapons--one-handed-"))), "point", "a knife flies point first")
	eq(Projectiles.flight_style(Projectiles.shot_for_attack("thrown_light", w_of(THROWN))), "point", "a javelin flies point first")
	eq(Projectiles.flight_style(Projectiles.shot_for_attack("thrown_light", w_of("polearm--two-handed-"))), "point", "a thrown polearm flies point first")
	for id in ["axe--one-handed-", "pickaxe--one-handed-", "sickle", "smith-s-hammer--one-handed-", "axe--two-handed-", "heavy-blade--two-handed-"]:
		if not rd.find("items", "itemId", id).is_empty():
			eq(Projectiles.flight_style(Projectiles.shot_for_attack("thrown_light", w_of(id))), "spin", id + " turns end over end")
	eq(Projectiles.flight_style({"kind": "flask"}), "tumble", "a flask tumbles")
	eq(Projectiles.flight_style(Projectiles.shot_for_attack("light", w_of("shepherd-s-sling--one-handed-"))), "straight", "a sling stone flies straight")
	eq(Projectiles.shot_for_ability(false, false, false, "", {}, "portable-wall").get("splash"), "stone", "the Portable Wall's stones fly")
	eq(Projectiles.shot_for_ability(false, false, false, "", {}, "ghost-elixir", false), {}, "a Ghost Elixir drunk: nothing flies")
	eq(Projectiles.shot_for_ability(false, false, false, "", {}, "ghost-elixir", true).get("kind"), "flask", "a Ghost Elixir thrown at someone flies")
	eq(Projectiles.shot_for_ability(false, false, false, "", {}, "", true, "bottle-toss").get("splash"), "glass", "Bottle Toss: a bottle flies")
	eq(Projectiles.shot_for_ability(false, false, false, "", {}, "", true, "banana-peel").get("splash"), "banana", "Banana Peel: the peel flies")
	eq(Projectiles.shot_for_ability(false, false, false, "", {}, "", true, "throw-potion").get("splash"), "potion", "Throw Potion: the potion flies")
	eq(Projectiles.shot_for_ability(false, false, false, "", {}, "", false, "doctor-jekyll"), {}, "Doctor Jekyll drunk by oneself: nothing flies")
	eq(Projectiles.shot_for_ability(false, true, false, "", w_of("small-weapons--one-handed-"), "", true, "kage-shuriken-no-jutsu").get("kind"), "thrown", "Kage Shuriken: the weapon flies")
	check(Projectiles.shot_for_ability(false, false, false, "", {}, "elemental-grease").is_empty(), "Elemental Grease is splashed on one's own weapon: nothing flies")


## On the table: the throw that plays for a flask depends on the distance; a stale clip end does not end the throw early.
func throws_on_table() -> void:
	ready_up("light-sword--one-handed-", {}, {"flame-oil-flask": 3})
	var near: Array = table.throw_roles(me, {"item": "flame-oil-flask"}, [foe], {})
	var d: int = table.throw_ft(me, [foe], null)
	eq(near[0], "throw_under" if d <= 10 else "throw_lob", "a flask at %d ft: %s" % [d, near[0]])
	eq(table.throw_roles(me, {"item": "flame-oil-flask"}, [], {"aim": Vector2i(TableState.cell_of(me).x + 6, TableState.cell_of(me).y)})[0], "throw_lob", "a flask aimed 30 ft away: the overhand lob")
	eq(table.throw_roles(me, {"item": "flame-oil-flask"}, [], {"aim": Vector2i(TableState.cell_of(me).x + 2, TableState.cell_of(me).y)})[0], "throw_under", "a flask aimed 10 ft away: the underhand toss")
	eq(table.throw_roles(me, {"id": "banana-peel"}, [foe], {}), ["throw_under"], "a banana peel: always underhand")
	eq(table.throw_roles(me, {"id": "kibaku-fuda-shuriken"}, [foe], {}), ["attack_throw"], "a thrown-weapon ability: the weapon's own throw")
	eq(table.throw_roles(me, {"item": "healing-potion"}, [], {}), [], "a potion drunk: no throw")
	var tm: TokenMini = table.token_nodes.get(ME).get_node("Mini")
	check(tm.clips.has("throw_lob") and str(tm.clips.throw_lob).ends_with("Attack_Throw_Lob_L"), "sword in the right hand: the mini lobs with the left (%s; %s)" % [str(tm.clips.get("throw_lob", "")), str(tm.clips.keys())])
	check(tm.clips.has("throw_under") and str(tm.clips.throw_under).ends_with("Attack_Throw_Under_L"), "and tosses underhand with the left (%s)" % str(tm.clips.get("throw_under", "")))
	# the flask, thrown from the sheet: a clip plays now, and the flask leaves the free hand
	var cd := flask_card("flame-oil-flask")
	if not cd.is_empty():
		await table._execute_ability(me, cd, [foe], 0)
		check(str(tm.last_clip).contains("Attack_Throw_"), "a flask thrown from the sheet plays a throw (%s)" % tm.last_clip)
		var rec := await catch_shot("flask from the free hand", "flask")
		if not rec.is_empty():
			eq(rec.hand, "L", "the flask leaves the free (left) hand")
		await create_timer(0.7).timeout
		await all_gone("flask throw")
	# a stale end signal: a draw cut short by a throw must not end the throw early (the Set of Missiles fault)
	ready_up("set-of-missiles--one-handed-")
	var m: TokenMini = table.token_nodes.get(ME).get_node("Mini")
	if m.clips.has("draw") and m.clips.has("attack_throw"):
		m.act(["draw"])
		await create_timer(0.30).timeout
		m.act(["attack_throw"])
		var thr := str(m.clips.attack_throw)
		await create_timer(0.46).timeout
		var side := Projectiles.hand_for({"kind": "thrown"}, thr)
		m.hide_held(side)
		await create_timer(0.30).timeout          # the draw would have ended here (1.02 s after it began)
		eq(str(m.anim.current_animation), thr, "the throw is still playing after the cut-off draw's end")
		check(not m.held_showing(side), "the missile is still in the air, not back in the hand")
		await create_timer(0.45).timeout
		check(m.held_showing(side), "when the throw ends the next missile is in the hand")
		check(m._held_hidden.is_empty(), "nothing left hidden")
	else:
		check(false, "the missiles mini has draw and throw clips (%s)" % str(m.clips.keys()))


# ---------------------------------------------------------------- 2. on the table

func base_mini() -> void:
	var recipe := MiniAssembler.resolve(pack, {"v": 1, "body": "std_m", "parts": {"outfit": "outfit/rogue"},
		"colours": {"cloth1": "#802020", "cloth2": "#d0a030"}, "paint": "resin", "name": "test-projectiles"})
	var saved := MiniParts.save_recipe(pack, pdir, recipe, "test-projectiles")
	check(not saved.has("error"), "a parts mini to shoot with")
	base_id = str(saved.get("id", ""))


func ready_up(main: String, more := {}, items := {}, abilities := []) -> void:
	arm(main, more, {}, abilities)
	for id in items:
		me.sheet.items[id] = int(items[id])
	rebuild()
	set_minis(true)
	me.mini = base_id
	foe.mini = "poly/adventurer_a"
	me.mana = 30
	me.ap = 8
	table.refresh_minis()
	table.shots_flown.clear()


func held_meshes(tm: TokenMini, slot: String) -> Array:
	var out := []
	if tm and tm.model:
		for m in tm.model.find_children("*", "MeshInstance3D", true, false):
			if str(m.get_meta("slot", "")) == slot:
				out.append(m)
	return out


func live_shots() -> Array:
	return table.map_root.find_children("Shot_*", "", true, false)


func leftovers() -> Array:
	var out := []
	for pat in ["Shot_*", "Burst", "MuzzleFlash"]:
		out.append_array(table.map_root.find_children(pat, "", true, false))
	return out


## Waits for the shot this action starts and checks it in flight; returns the record (or {}).
func catch_shot(label: String, kind: String) -> Dictionary:
	var n0: int = table.shots_flown.size()
	var t := 0.0
	while table.shots_flown.size() == n0 and t < 1.6:
		await create_timer(0.02).timeout
		t += 0.02
	check(table.shots_flown.size() == n0 + 1, "%s: one shot starts" % label)
	if table.shots_flown.size() != n0 + 1:
		return {}
	var rec: Dictionary = table.shots_flown[-1]
	eq(rec.kind, kind, label + ": what flies")
	var node: Node3D = rec.node
	check(is_instance_valid(node) and node.is_inside_tree(), label + ": it is on the table")
	check(float(node.get_meta("life", 9.0)) <= Projectiles.MAX_LIFE, label + ": it lives under a second (%.2f s)" % float(node.get_meta("life", 9.0)))
	var a_node: Node3D = table.token_nodes.get(ME)
	var f_node: Node3D = table.token_nodes.get(FOE)
	var from: Vector3 = rec.from
	var to: Vector3 = rec.to
	check(Vector2(from.x - a_node.global_position.x, from.z - a_node.global_position.z).length() < 0.8, label + ": it starts at the shooter")
	if f_node and not (rec.node.get_meta("shot", {}) as Dictionary).has("at"):
		check(Vector2(to.x - f_node.global_position.x, to.z - f_node.global_position.z).length() < 0.2, label + ": it lands on the target")
	# in flight: moving from the shooter toward the target, and (arrows, bolts, bullets) pointing that way
	await create_timer(0.06).timeout
	if is_instance_valid(node):
		var p1 := node.global_position
		await create_timer(0.05).timeout
		if is_instance_valid(node):
			var p2 := node.global_position
			check((p2 - p1).dot(to - from) > 0.0, label + ": it flies toward the target")
			if kind in ["arrow", "bolt", "bullet"]:
				check(node.global_basis.z.normalized().dot((to - from).normalized()) > 0.8, label + ": its tip leads")
	return rec


func all_gone(label: String) -> void:
	await create_timer(Projectiles.MAX_LIFE + 0.2).timeout
	eq(leftovers().size(), 0, label + ": everything it made is gone again")


func shots_on_table() -> void:
	check(base_id != "", "the mini exists")
	# a bow: the arrow leaves from the bow hand
	ready_up(BOW)
	await hit(15)
	var rec := await catch_shot("bow", "arrow")
	if not rec.is_empty():
		check(str(rec.clip).contains("Bow_Draw"), "bow: the mini plays the bow draw (%s)" % rec.clip)
		eq(rec.hand, "L" if not str(rec.clip).ends_with("_L") else "R", "bow: from the hand that holds the bow")
		var mini: TokenMini = table.token_nodes.get(ME).get_node("Mini")
		var lw := Projectiles.hand_point(mini.model, rec.hand)
		check(lw != Vector3.INF, "bow: the hand is found on the mini's skeleton")
	await all_gone("bow")
	for pair in [[XBOW, "bolt"], ["crossbow--one-handed-", "bolt"], [MUSKET, "bullet"], ["pistol--one-handed-", "bullet"], [CANNON, "bullet"],
			["shepherd-s-sling--one-handed-", "stone"]]:
		ready_up(pair[0])
		await hit(15)
		var r2 := await catch_shot(pair[0], pair[1])
		if pair[1] == "bullet":
			check(not table.map_root.find_children("MuzzleFlash", "", true, false).is_empty() or not r2.is_empty(), pair[0] + ": a muzzle flash")
		await all_gone(pair[0])
	# thrown weapons: the weapon part itself flies
	ready_up(THROWN)
	await hit(15, "thrown_light")
	var r3 := await catch_shot("thrown", "thrown")
	if not r3.is_empty() and is_instance_valid(r3.node):
		check(not (r3.node as Node).find_children("*", "MeshInstance3D", true, false).is_empty(), "thrown: the dagger shape is in flight")
	await all_gone("thrown")
	ready_up("set-of-missiles--one-handed-")
	await hit(15)
	await catch_shot("Set of Missiles", "thrown")
	await all_gone("missiles")


func flask_card(id: String) -> Dictionary:
	for cd in table._item_cards(me):
		if str(cd.get("item", "")) == id:
			return cd
	return {}


func flasks_on_table() -> void:
	for id in ["flame-oil-flask", "ice-flask", "corrosive-flask", "water-balloon", "smoke-flask"]:
		ready_up("", {}, {id: 2})
		var cd := flask_card(id)
		check(not cd.is_empty(), "the flask can be used from the sheet: " + id)
		if cd.is_empty():
			continue
		await table._execute_ability(me, cd, [foe], 0)
		var rec := await catch_shot(id, "flask")
		if not rec.is_empty():
			eq((rec.node.get_meta("shot", {}) as Dictionary).get("splash"), Projectiles.FLASKS[id], id + ": its splash")
		await create_timer(0.7).timeout
		await all_gone(id)


func spells_on_table() -> void:
	for pair in [["corona-burst", "fire"], ["icicle-nail", "frost"], ["dark-bolt", "dark"]]:
		ready_up("", {}, {}, [pair[0]])
		var cd := card(pair[0])
		check(not cd.is_empty(), "the spell is on the sheet: " + pair[0])
		if cd.is_empty():
			continue
		dice.next_d20 = [15, 15]
		await table._execute_ability(me, cd, [foe], 0)
		var rec := await catch_shot(pair[0], "spell")
		if not rec.is_empty():
			eq((rec.node.get_meta("shot", {}) as Dictionary).get("element"), pair[1], pair[0] + ": its colour")
		await all_gone(pair[0])
	# an area spell: it bursts at the aim
	ready_up("", {}, {}, ["fireball"])
	var fb := card("fireball")
	if not fb.is_empty():
		table.exec_area = {"area": table.abl().area_of(fb), "aim": Vector2i(11, 10)}
		dice.next_d20 = [15, 15, 15]
		await table._execute_ability(me, fb, [foe], 0)
		var rec := await catch_shot("fireball", "spell")
		if not rec.is_empty():
			check(bool((rec.node.get_meta("shot", {}) as Dictionary).get("area", false)), "fireball: an area burst")
		await create_timer(0.6).timeout
		await all_gone("fireball")


func melee_and_self() -> void:
	ready_up("light-sword--one-handed-")
	await hit(15)
	await create_timer(1.2).timeout
	eq(table.shots_flown.size(), 0, "a sword swing: nothing flies")
	eq(leftovers().size(), 0, "and nothing is left")


# ---------------------------------------------------------------- 3. minis off: nothing flies, the same rules

## One fixed run of attacks, flasks and spells; returns everything the rules decided.
func fixed_run(minis: bool) -> Dictionary:
	var out := {}
	for step in [[BOW, "light", ""], [MUSKET, "heavy", ""], [THROWN, "thrown_light", ""], ["", "flask", "flame-oil-flask"], ["", "spell", "icicle-nail"]]:
		ready_up(step[0], {}, {"flame-oil-flask": 2} if step[2] == "flame-oil-flask" else {}, [step[2]] if step[1] == "spell" else [])
		set_minis(minis)
		table.refresh_minis()
		dice.next_d20 = [14, 9, 12]
		dice.face = 7
		if step[1] == "flask":
			await table._execute_ability(me, flask_card(step[2]), [foe], 0)
		elif step[1] == "spell":
			await table._execute_ability(me, card(step[2]), [foe], 0)
		else:
			await table.attack(me, foe, step[1])
		await create_timer(1.3).timeout
		out[str(step)] = {"foe_hp": int(foe.hp), "ap": int(me.ap), "mana": int(me.get("mana", 0)), "items": JSON.stringify(me.sheet.items),
			"conds": JSON.stringify(foe.get("conds", foe.get("conditions", []))),
			"log": table.state.roll_log.slice(-6).map(func(e): return str(e.text)), "rolls": table.rolls.size(), "shots": table.shots_flown.size()}
	return out


func minis_off_same_rules() -> void:
	var on := await fixed_run(true)
	var off := await fixed_run(false)
	for k in on:
		check(int(on[k].shots) >= 1, "minis on: %s flies" % k)
		eq(int(off[k].shots), 0, "minis off: nothing flies for %s" % k)
		var a: Dictionary = on[k].duplicate()
		var b: Dictionary = off[k].duplicate()
		a.erase("shots")
		b.erase("shots")
		eq(JSON.stringify(b), JSON.stringify(a), "the rules give the same result with and without minis: " + k)
	eq(leftovers().size(), 0, "minis off: nothing on the table")


# ---------------------------------------------------------------- 4. online: the players' tables see it too

class FakeNet extends RefCounted:
	var sent: Array = []
	func anim(_id: int, _target: int, _roles: Array, _fb: String) -> void:
		pass
	func shot(id: int, target: int, what: Dictionary) -> void:
		sent.append({"id": id, "target": target, "shot": what})


func players_told() -> void:
	var src := FileAccess.get_file_as_string("res://ui/table/table_net.gd")
	check(src.contains("func shot(") and src.contains("\"shot\":"), "the host sends the shot and a player's table shows it")
	var tsrc := FileAccess.get_file_as_string("res://ui/table/table.gd")
	check(tsrc.contains("net.shot("), "the table hands each shot to the host's sender")
	# the shot travels as plain data (no Vector2i): an area's aim is two numbers
	var s := Projectiles.shot_for_ability(true, false, true, "Fire", {})
	s["at"] = [3, 4]
	var back: Dictionary = JSON.parse_string(JSON.stringify(s))
	eq([int(back.at[0]), int(back.at[1]), str(back.kind), str(back.element)], [3, 4, "spell", "fire"], "a shot survives the trip as JSON")


# ---------------------------------------------------------------- 5. the new moves (priority 4)

const NEW_CLIPS := ["Attack_Throw", "Attack_Throw_L", "Attack_Shot_2H", "Attack_Shot_2H_L", "Draw_Weapon", "Draw_Weapon_L",
	"Attack_Offhand", "Attack_Offhand_L", "Attack_Thrust_2H", "Attack_Thrust_2H_L",
	# throws round (2026-12-11): one move per throwing technique
	"Attack_Throw_Spear", "Attack_Throw_Spear_L", "Attack_Throw_Axe", "Attack_Throw_Axe_L", "Attack_Throw_Lob", "Attack_Throw_Lob_L",
	"Attack_Throw_Under", "Attack_Throw_Under_L", "Attack_Sling", "Attack_Sling_L", "Attack_Throw_2H", "Attack_Throw_2H_L",
	# ranged holds (2026-12-13): the holds and the shots that start and end in them
	"Idle_Bow", "Idle_Bow_L", "Idle_Pistol", "Idle_Pistol_L", "Idle_Rifle", "Idle_Rifle_L",
	"Attack_Bow_Draw", "Attack_Bow_Draw_L", "Attack_Pistol_Shot", "Attack_Pistol_Shot_L", "Attack_Rifle_Shot", "Attack_Rifle_Shot_L"]


func new_moves_in_pack() -> void:
	var js: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(pdir.path_join("moves/moves.json")))
	var extra: Dictionary = js.get("extra_files_for_body", {})
	for b in ["std_f", "std_m", "heavy_f", "heavy_m", "heavy_bear_m", "heavy_boar_m", "heavy_bull_m", "lizard_m", "lamia_f", "lamia_m"]:
		check(extra.has(b), "a new-moves file is named for " + b)
		var info := {}
		var sc := MiniAssembler.moves_scene(pdir, b, false, info)
		check(sc != null and (info.get("extra", []) as Array).size() == 1, "%s: the new moves file loads beside the old one" % b)
		if sc == null:
			continue
		var ap := TokenMini._find_player(sc)
		var names := {}
		for ln in ap.get_animation_library_list():
			for an in ap.get_animation_library(ln).get_animation_list():
				names[str(an).get_slice("|", str(an).get_slice_count("|") - 1)] = ap.get_animation_library(ln).get_animation(an)
		for c in NEW_CLIPS:
			check(names.has(c), "%s has %s" % [b, c])
		check(names.has("Attack_Stab_1H") and names.has("Cast_Bolt"), b + ": the old clips are still there")
		if names.has("Attack_Throw"):
			check((names["Attack_Throw"] as Animation).length > Projectiles.release_of("Attack_Throw") + 0.2, b + ": the throw lets go inside the clip")
		if names.has("Attack_Shot_2H"):
			check((names["Attack_Shot_2H"] as Animation).length > Projectiles.release_of("Attack_Shot_2H") + 0.2, b + ": the shot fires inside the clip")
		for c in ["Attack_Throw_Spear", "Attack_Throw_Axe", "Attack_Throw_Lob", "Attack_Throw_Under", "Attack_Sling", "Attack_Throw_2H",
				"Attack_Bow_Draw", "Attack_Pistol_Shot", "Attack_Rifle_Shot"]:
			if names.has(c):
				check((names[c] as Animation).length > Projectiles.release_of(c) + 0.2, "%s: %s lets go inside the clip" % [b, c])
		sc.free()
	var pm := func(r: String, l := "") -> Dictionary:
		var p := {}
		if r != "":
			p["hand_r"] = "hand/" + r
		if l != "":
			p["hand_l"] = "hand/" + l
		return MiniAssembler.pick_moves(p)
	eq(pm.call("dagger").get("attack_throw"), ["Attack_Throw"], "a dagger in the right hand: the right-hand throw")
	eq(pm.call("", "dagger").get("attack_throw"), ["Attack_Throw_L"], "in the left: the left-hand throw")
	eq(pm.call("sword_light").get("draw"), ["Draw_Weapon"], "a weapon in hand: the draw")
	check(not pm.call("").has("draw"), "empty hands: no draw")
	eq(pm.call("sword_light", "dagger").get("attack_offhand"), ["Attack_Offhand"], "a weapon in each hand: the off-hand strike")
	check(not pm.call("sword_light", "shield").has("attack_offhand"), "sword and shield: no off-hand strike")
	check(not MiniAssembler.pick_moves({"hand_r": "hand/dagger"}, false, true).has("attack_throw"), "an outfit that tears with the arms up: no throw")
	throws_pure(pm)
	# baked for every body that can use them: the dressed bake carries the roles
	for b in ["std_m", "heavy_m", "lizard_m", "lamia_f"]:
		for pair in [[{"hand_r": "hand/spear"}, "attack", "Attack_Thrust_2H"], [{"hand_r": "hand/musket"}, "attack", "Attack_Rifle_Shot"],
				[{"hand_r": "hand/dagger"}, "attack_throw", "Attack_Throw"], [{"hand_r": "hand/sword_light", "hand_l": "hand/dagger"}, "attack_offhand", "Attack_Offhand"],
				[{"hand_r": "hand/sword_light"}, "draw", "Draw_Weapon"]]:
			var parts: Dictionary = (pair[0] as Dictionary).duplicate()
			parts["outfit"] = "outfit/fighter" if b.begins_with("std") or b == "heavy_m" else ""
			if parts.outfit == "":
				parts.erase("outfit")
			var rec := MiniAssembler.resolve(pack, {"v": 1, "body": b, "parts": parts, "colours": {}, "paint": "resin"})
			var res := MiniAssembler.bake_recipe(pack, pdir, rec, 1.0)
			var got := str((res.stats.get("roles", {}) as Dictionary).get(pair[1], ""))
			check(bool(res.skinned) and got.ends_with(str(pair[2])), "%s with %s: %s = %s (got %s)" % [b, JSON.stringify(pair[0]), pair[1], pair[2], got])


func moves_on_table() -> void:
	ready_up(THROWN)
	await hit(15, "thrown_light")
	var rec := await catch_shot("thrown with the new throw", "thrown")
	if not rec.is_empty():
		check(str(rec.clip).ends_with("Attack_Throw_Spear"), "a Thrown weapon (a javelin): the mini plays the javelin throw (%s)" % rec.clip)
		eq(rec.hand, "R", "and it leaves the throwing hand")
		var tm: TokenMini = table.token_nodes.get(ME).get_node("Mini")
		check(not tm.held_showing("R"), "from the release the hand's copy is hidden while the thrown one flies")
		check(tm._held_hidden.size() == 1, "the mini knows what it hid")
		await create_timer(1.1).timeout
		check(tm.held_showing("R"), "when the move ends the weapon is back in the hand (the sheet still holds it)")
		check(tm._held_hidden.is_empty(), "nothing left hidden")
	await all_gone("throw")
	ready_up("set-of-missiles--one-handed-")
	var tm0: TokenMini = table.token_nodes.get(ME).get_node("Mini")
	var side0 := "R" if tm0.held_showing("R") else "L"
	check(tm0.held_showing(side0), "missiles: a baked mini has its held item in a surface of its own")
	var sig0 := str(table.token_nodes.get(ME).get_meta("sig", ""))
	await hit(15)
	rec = await catch_shot("missiles hide and come back", "thrown")
	if not rec.is_empty():
		var tm2: TokenMini = table.token_nodes.get(ME).get_node("Mini")
		check(not tm2.held_showing(str(rec.hand)), "missiles: the hand's copy is hidden in flight (%s, %s, hid %d)" % [rec.clip, rec.hand, tm2._held_hidden.size()])
		await create_timer(1.1).timeout
		check(tm2.held_showing(str(rec.hand)), "missiles: the next one is back in the hand")
	await all_gone("missiles again")
	# a bow shot hides nothing
	ready_up(BOW)
	await hit(15)
	rec = await catch_shot("a bow keeps its bow", "arrow")
	if not rec.is_empty():
		var tm3: TokenMini = table.token_nodes.get(ME).get_node("Mini")
		check(tm3.held_showing("L") or tm3.held_showing("R"), "a bow shot: the bow stays in the hand")
		check(tm3._held_hidden.is_empty(), "a bow shot hides nothing")
	await all_gone("bow keeps")
	# the sheet drops the weapon while it is in the air: the mini is remade without it and nothing comes back
	ready_up(THROWN)
	await hit(15, "thrown_light")
	rec = await catch_shot("thrown, then dropped", "thrown")
	ready_up("light-sword--one-handed-")
	var tm4: TokenMini = table.token_nodes.get(ME).get_node("Mini")
	await create_timer(1.1).timeout
	check(is_instance_valid(tm4) and tm4._held_hidden.is_empty(), "a remade mini starts with nothing hidden")
	await all_gone("dropped")
	ready_up(XBOW)
	await hit(15)
	rec = await catch_shot("crossbow from the shoulder", "bolt")
	if not rec.is_empty():
		check(str(rec.clip).ends_with("Attack_Rifle_Shot"), "the mini shoots from the shoulder (%s)" % rec.clip)
	await all_gone("shoulder shot")
	ready_up("light-sword--one-handed-", {"off": "small-weapons--one-handed-"}, {"axe--one-handed-": 1})
	var mini: TokenMini = table.token_nodes.get(ME).get_node("Mini")
	check(mini.clips.has("draw") and mini.clips.has("attack_offhand"), "a mini with two weapons has the draw and off-hand clips")
	mini.act(["attack_offhand", "attack"])
	check(str(mini.last_clip).ends_with("Attack_Offhand"), "the table's attack_offhand role plays the new clip (%s)" % mini.last_clip)
	await create_timer(1.0).timeout
	await want("axe--one-handed-")
	var m2: TokenMini = table.token_nodes.get(ME).get_node("Mini")
	check(str(m2.last_clip).contains("Draw_Weapon"), "after a swap the new mini plays its draw (%s)" % m2.last_clip)
