extends SceneTree
## PRIVATE BUILD 2026-12-17 (weapon handling; Claude Opus). Regressions for two weapon-handling faults of the built minis:
##  1. a pole (staff, spear, scythe, twinblade) in the right hand beside a one-hand weapon in the left: the left weapon's moves swung
##     the right arm, and the pole, down through the thigh and knee. Now the right arm is held from a pole hold in every clip but the
##     pole's own (its throw; the casts when it is a staff), on every body that uses the person moves.
##  2. a shield, buckler or tower shield in the right hand and a weapon in the left: the throw was given to the right (shield) hand,
##     whose arm the guard holds, so nobody threw. Now the left hand throws its own item, and the table reads the left hand from the
##     guard copy's name ("..._L_G") for the flying copy and the draw.
## usage: godot --headless --path <copy> --script res://tests/regress_weapon_handling.gd -- <pack_dir>

const POLES := ["staff", "spear", "scythe", "twinblade"]
const LONG_NO_DRAW := ["giant_scissors", "twinblade"]      # weapon fix 3 (2026-12-18): not drawn one-handed (as mini_assembler.gd)
const SHIELDS := ["shield", "buckler", "tower_shield"]
const ITEMS := ["axe", "bow", "cannon", "chainsaw", "crossbow", "dagger", "flask", "giant_scissors", "great_axe", "hammer", "hand_crossbow",
	"katana", "lantern", "mace", "musket", "pickaxe", "pistol", "rapier", "sickle", "sling", "sword", "sword_heavy", "sword_light",
	"sword_long", "torch", "wand", "whip"]
const BODIES := ["std_m", "std_f", "heavy_m", "heavy_f", "heavy_bull_m", "heavy_bear_m", "heavy_boar_m", "lizard_m", "spider_f",
	"lamia_m", "lamia_f", "centaur_m", "centaur_f", "arachne_m", "arachne_f"]

var passed := 0
var failed := 0


const PROJ := preload("res://ui/table/projectiles.gd")


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)


func eq(a, b, what: String) -> void:
	check(a == b, "%s (got %s, want %s)" % [what, str(a), str(b)])


func _initialize() -> void:
	_go.call_deferred()


func pm(r: String, l: String, quad := false, no_up := false) -> Dictionary:
	var p := {}
	if r != "":
		p["hand_r"] = "hand/" + r
	if l != "":
		p["hand_l"] = "hand/" + l
	return MiniAssembler.pick_moves(p, quad, no_up)


func _short(c: String) -> String:
	return c.get_slice("|", c.get_slice_count("|") - 1)


func _go() -> void:
	var dir: String = OS.get_cmdline_user_args()[0]
	var pack := MiniAssembler.load_pack(dir)
	# ---- 1, the rules: every pole on the right with every one-hand item on the left
	for r in POLES:
		for l in ITEMS:
			if l in ["flask", "lantern"]:
				continue        # PRIVATE BUILD 2026-12-17 (weapon handling 2): no hold beside a light (regress_weapon_hands_2)
			var m := pm(r, l)
			var ah = m.get("arm_hold")
			check(ah is Dictionary and str(ah.side) == "R" and str(ah.from) == str(MiniAssembler.pole_hold[0]), "%s + %s: the right (pole) arm is held from the pole hold" % [r, l])
			if not (ah is Dictionary):
				continue
			eq(ah.get("turn"), MiniAssembler.pole_hold[2], "%s + %s: the hold's extra turns (arm out from the body) go with it" % [r, l])
			check((ah.own as Array).has("attack_throw"), "%s + %s: the pole's own throw keeps its arm" % [r, l])
			eq((ah.own as Array).has("cast"), r == "staff", "%s + %s: the casts keep the arm only when the pole is the casting staff" % [r, l])
			eq(m.get("draw"), null if l in LONG_NO_DRAW else ["Draw_Weapon_L"], "%s + %s: the left hand draws its own weapon (weapon fix 3: giant scissors / twinblade: no one-hand draw)" % [r, l])
			check(str((m.get("attack", ["_L"]) as Array)[0]).ends_with("_L") or str((m.get("attack", [""]) as Array)[0]).begins_with("Attack_Bow"), "%s + %s: the left weapon still attacks (%s)" % [r, l, str(m.get("attack"))])
			check(not pm(r, l, false, true).has("draw") and pm(r, l, false, true).has("arm_hold"), "%s + %s, arms-down outfit: the arm is held too" % [r, l])
	# ...and nowhere else
	for r in POLES:
		check(not pm(r, "").has("arm_hold"), "%s alone: both hands on the shaft, no hold" % r)
		check(not pm("", r).has("arm_hold"), "%s in the left alone: no hold" % r)
		for s in SHIELDS:
			check(not pm(r, s).has("arm_hold"), "%s beside a %s: the shield guard, no pole hold" % [r, s])
		for r2 in POLES:
			check(not pm(r, r2).has("arm_hold"), "%s + %s: two poles, no hold" % [r, r2])
	for l in ITEMS:
		check(not pm(l, "staff").has("arm_hold"), "%s + left staff: no hold (the right weapon attacks)" % l)
		check(not pm(l, "").has("arm_hold") and not pm("", l).has("arm_hold"), "%s alone: no hold" % l)
	check(not pm("staff", "sword", true).has("arm_hold"), "a long body (whole-body moves): no hold")
	eq(pm("staff", "rapier").get("attack"), ["Attack_Stab_1H_L"], "unchanged: a staff right and a blade left, the blade attacks")
	# ---- 2, the rules: a right shield with a left weapon: the LEFT hand throws its own item
	for s in SHIELDS:
		for l in ITEMS + POLES:
			var m2 := pm(s, l)
			var th := str((m2.get("attack_throw", [""]) as Array)[0])
			check(th.ends_with("_L"), "%s right + %s left: the left hand throws (%s)" % [s, l, th])
			if l in ["axe", "mace", "hammer", "pickaxe", "sickle"]:
				eq(th, "Attack_Throw_Axe_L", "%s right + %s left: the axe throw from the left" % [s, l])
		eq(str((pm(s, "").get("attack_throw", [""]) as Array)[0]), "Attack_Throw_L", "unchanged: %s right, left hand empty: the left hand throws" % s)
		for r in ITEMS:
			check(not str((pm(r, s).get("attack_throw", ["x_L"]) as Array)[0]).ends_with("_L"), "unchanged: %s right + %s left: the right hand throws" % [r, s])
	eq(pm("dagger", "").get("attack_throw"), ["Attack_Throw"], "unchanged: a right dagger alone")
	eq(pm("", "dagger").get("attack_throw"), ["Attack_Throw_L"], "unchanged: a left dagger alone")
	# the guard copy keeps the acting hand for the table
	eq(PROJ.hand_for({"kind": "thrown"}, "CharacterArmature|Attack_Throw_Axe_L_G"), "L", "a guard copy of a left throw lets go from the left hand")
	eq(PROJ.hand_for({"kind": "thrown"}, "CharacterArmature|Attack_Throw_Axe_G"), "R", "a guard copy of a right throw: the right hand")
	eq(PROJ.hand_for({"kind": "bullet"}, "CharacterArmature|Attack_Pistol_Shot_L_G"), "L", "a guard copy of a left shot: the left hand")
	eq(PROJ.hand_for({"kind": "thrown"}, "CharacterArmature|Attack_Throw_L"), "L", "unchanged: a plain left throw")
	eq(TokenMini.draw_side("CharacterArmature|Draw_Weapon_L_G"), "L", "a guard copy of the left draw hides the left item")
	eq(TokenMini.draw_side("CharacterArmature|Draw_Weapon_G"), "R", "a guard copy of the right draw hides the right item")
	eq(TokenMini.draw_side("CharacterArmature|Draw_Weapon_PH_L"), "L", "a pole-hold copy of the left draw hides the left item")
	# ---- 1 and 2 in the saved minis, on every body
	for body in BODIES:
		var quad := str(pack.bodies[body].get("template", "person")) != "person"
		var rec := {"body": body, "parts": {"hand_r": "hand/staff", "hand_l": "hand/sword"}, "paint": "defaults"}
		var res := MiniParts.save_recipe(pack, dir, rec, "wh test pole " + body, 1.0)
		check(not res.has("error") and bool(res.get("skinned", false)), "%s, staff + sword: saved rigged" % body)
		if res.has("error"):
			continue
		var an: Dictionary = UserMinis.info(str(res.id)).get("anims", {})
		if quad:
			check(not str(an.get("attack", "")).contains("_PH"), "%s (long body): whole-body moves, no hold copies" % body)
		else:
			for role in ["idle", "walk", "attack", "attack_b", "hit", "miss", "draw", "cheer"]:
				check(str(an.get(role, "")).contains("_PH"), "%s, staff + sword: %s is the pole-hold copy (%s)" % [body, role, str(an.get(role, ""))])
			check(_short(str(an.get("attack", ""))).ends_with("_L"), "%s: the attack copy still ends in _L (%s)" % [body, str(an.get("attack", ""))])
			for role in ["attack_throw", "cast"]:
				check(an.has(role) and not str(an.get(role, "")).contains("_PH"), "%s, staff + sword: %s keeps the pole arm (%s)" % [body, role, str(an.get(role, ""))])
			# the held arm does not move: its upper arm turns the same at every moment of the attack copy
			_arm_still(res, body, str(an.get("attack", "")))
		# 2: a right buckler with a left axe: the left hand throws, through the guard copy
		var res2 := MiniParts.save_recipe(pack, dir, {"body": body, "parts": {"hand_r": "hand/buckler", "hand_l": "hand/axe"}, "paint": "defaults"}, "wh test throw " + body, 1.0)
		check(not res2.has("error"), "%s, buckler + axe: saved" % body)
		if res2.has("error") or quad:
			continue
		var an2: Dictionary = UserMinis.info(str(res2.id)).get("anims", {})
		var th2 := _short(str(an2.get("attack_throw", "")))
		check(th2.trim_suffix("_G").ends_with("_L") and th2.begins_with("Attack_Throw"), "%s, buckler + axe: the left-hand throw (%s)" % [body, th2])
		eq(PROJ.hand_for({"kind": "thrown"}, str(an2.get("attack_throw", ""))), "L", "%s, buckler + axe: the axe flies from the left hand" % body)
	print("WEAPON HANDLING: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func _arm_still(res: Dictionary, body: String, clip: String) -> void:
	var model := UserMinis.instantiate(str(res.id))
	root.add_child(model)
	var ap := TokenMini._find_player(model)
	var sk: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0] if not model.find_children("*", "Skeleton3D", true, false).is_empty() else null
	if ap == null or sk == null or not ap.has_animation(clip):
		check(false, "%s: the attack copy plays (%s)" % [body, clip])
		model.queue_free()
		return
	var ub := sk.find_bone("UpperArm_R")
	if ub < 0:
		ub = sk.find_bone("UpperArm.R")
	var lb := sk.find_bone("UpperArm_L")
	if lb < 0:
		lb = sk.find_bone("UpperArm.L")
	ap.play(clip)
	var ln := ap.get_animation(clip).length
	var q0 := Quaternion()
	var ql0 := Quaternion()
	var most := 0.0
	var most_l := 0.0
	for i in 9:
		ap.seek(ln * i / 8.0 * 0.999, true)
		var q := sk.get_bone_pose_rotation(ub)
		var ql := sk.get_bone_pose_rotation(lb)
		if i == 0:
			q0 = q
			ql0 = ql
		most = maxf(most, rad_to_deg(q0.angle_to(q)))
		most_l = maxf(most_l, rad_to_deg(ql0.angle_to(ql)))
	check(most < 0.5, "%s: the right upper arm is held through the attack (turns %.1f deg)" % [body, most])
	check(most_l > 10.0, "%s: the left arm still swings (%.1f deg)" % [body, most_l])
	model.queue_free()
