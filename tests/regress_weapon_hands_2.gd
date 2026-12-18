extends SceneTree
## PRIVATE BUILD 2026-12-17 (weapon handling 2; Claude Opus). Regressions for three wrong-hand faults of pick_moves:
##  1. a flask or lantern in one hand and a weapon in the other: the flask or lantern hand drew (58 pairs), struck (the pole
##     beside a flask or lantern, 8 + 8 pairs) or joined a two-weapon attack. Now the weapon's hand does the work with that
##     weapon's one-hand move, as beside a shield, and draws it; the pole is not held still then (it is the weapon).
##  2. a shield in each hand: the other shield hand threw. Now there is no throw role (the table falls back to the kick); the
##     casts stay as on main (helper 3, 2026-12-18: both two-arm casts put one shield through the other).
## usage: godot --headless --path <copy> --script res://tests/regress_weapon_hands_2.gd -- <pack_dir>

const LIGHTS := ["flask", "lantern"]
const LONG_NO_DRAW := ["giant_scissors", "twinblade"]      # weapon fix 3 (2026-12-18): not drawn one-handed (as mini_assembler.gd)
const SHIELDS := ["shield", "buckler", "tower_shield"]
const WEAPONS := ["axe", "chainsaw", "dagger", "giant_scissors", "great_axe", "hammer", "hand_crossbow", "katana", "mace",
	"pickaxe", "pistol", "rapier", "scythe", "sickle", "sling", "spear", "staff", "sword", "sword_heavy", "sword_light", "sword_long",
	"torch", "twinblade", "wand", "whip", "bow", "crossbow", "musket", "cannon"]

var passed := 0
var failed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)


func pm(r: String, l: String, no_up := false) -> Dictionary:
	var p := {}
	if r != "":
		p["hand_r"] = "hand/" + r
	if l != "":
		p["hand_l"] = "hand/" + l
	return MiniAssembler.pick_moves(p, false, no_up)


func _side(clip: String) -> String:
	var c := clip.trim_suffix("_G").replace("_PH_L", "_L").trim_suffix("_PH")
	return "L" if c.ends_with("_L") else "R"


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	for light in LIGHTS:
		for w in WEAPONS:
			for pair in [[light, w, "L"], [w, light, "R"]]:
				var m := pm(pair[0], pair[1])
				var hand: String = pair[2]          # the weapon's hand
				var what := "%s right + %s left" % [pair[0], pair[1]]
				var att := str((m.get("attack", [""]) as Array)[0])
				check(att != "Attack_Dual", "%s: no two-weapon attack (%s)" % [what, att])
				check(att != "" and _side(att) == hand, "%s: the %s hand (the weapon) attacks (%s)" % [what, hand, att])
				var dr := str((m.get("draw", [""]) as Array)[0])
				if w in LONG_NO_DRAW:
					# weapon fix 3 (2026-12-18): giant scissors / twinblade are not drawn one-handed from the hip (blade through the hip)
					check(not m.has("draw"), "%s: no one-hand draw of the %s (%s)" % [what, w, str(m.get("draw"))])
				else:
					check(dr != "" and _side(dr) == hand and dr.begins_with("Draw_Weapon"), "%s: the %s hand draws, one hand (%s)" % [what, hand, dr])
				# weapon fix 1 (2026-12-18): the light is never the guard hand: the block clip (it raises the light's arm) keeps that arm as
				# his Idle holds it (light_keep "block"); the weapon arm is not raised either (raised, the weapon went into the body)
				var bs := ""
				for c in (m.get("block", []) as Array):
					if str(c).begins_with("Block_Shield"):
						bs = str(c)
				var lkg = m.get("light_keep")
				var b0 := str((m.get("block", [""]) as Array)[0])
				if b0.begins_with("Block_Shield"):
					check(bs == ("Block_Shield_L" if hand == "L" else "Block_Shield") and lkg is Dictionary and (lkg.get("roles", []) as Array).has("block") and str(lkg.get("side")) == ("L" if hand == "R" else "R"), "%s: the %s arm is kept still in the block (%s, %s)" % [what, light, str(m.get("block")), str(lkg)])
				else:
					# the one-hand sword's own guard block (Block_Blade): the light arm was never raised there, so it is not kept either
					check(b0.begins_with("Block_Blade") and not (lkg is Dictionary and (lkg.get("roles", []) as Array).has("block")), "%s: the blade's own block, the %s arm left as it is (%s, %s)" % [what, light, str(m.get("block")), str(lkg)])
				# weapon fix 2 (2026-12-18): a left-hand throw beside a light in the right hand keeps the light's arm
				var tk = m.get("throw_keep")
				if hand == "L":
					check(tk is Dictionary and str(tk.get("side")) == "R" and (tk.get("roles", []) as Array).has("attack_throw") and (tk.get("roles", []) as Array).has("throw_under"), "%s: the %s arm is kept in the left-hand throws (%s)" % [what, light, str(tk)])
				else:
					check(tk == null, "%s: right-hand throws, nothing kept (%s)" % [what, str(tk)])
				# weapon fix 4 (2026-12-18): the cannon beside a light shoots from the shoulder (the one-hand shot hung it through the thigh)
				if w == "cannon":
					check(str((m.get("attack", [""]) as Array)[0]) == "Attack_Rifle_Shot" + ("_L" if hand == "L" else ""), "%s: the cannon's shoulder shot (%s)" % [what, str(m.get("attack"))])
				check(not m.has("attack_offhand"), "%s: no off-hand strike with the %s" % [what, light])
				check(not m.has("arm_hold"), "%s: the weapon arm is not held still" % what)
				# helper 3 (2026-12-18): the light's hand never joins the weapon: no two-hand hold, walk, guard reaction or free-hand cast
				var two := []
				for role in ["idle", "walk", "block", "hit", "miss", "cast", "cast_area", "cast_self", "channel"]:
					for c in (m.get(role, []) if m.get(role) is Array else [m.get(role, "")]):
						for t in ["Idle_2H", "Walk_Guard_2H", "Block_2H", "Hit_2H", "React_Miss_2H", "Cast_Bolt_2HB", "Idle_Rifle"]:
							if str(c).begins_with(t):
								two.append(str(c))
				check(two.is_empty(), "%s: no two-hand hold with a %s in one hand (%s)" % [what, light, str(two)])
				var guns := ["wand", "crossbow", "musket", "cannon", "pistol", "hand_crossbow"]      # weapon fix 4: pistols too
				var lk = m.get("light_keep")
				check((lk is Dictionary) == (w in guns or str((m.get("block", [""]) as Array)[0]).begins_with("Block_Shield")) and (not (lk is Dictionary) or (w in guns) == (lk.get("roles", []) as Array).has("attack")) and (not (lk is Dictionary) or str(lk.get("side")) == ("L" if hand == "R" else "R")), "%s: the %s arm is kept at the side in a gun's shot, only for a gun, and in the block (%s)" % [what, light, str(lk)])
				if m.has("attack_b"):
					check(_side(str(m.attack_b[0])) == hand, "%s: the second attack is the weapon hand's too (%s)" % [what, str(m.attack_b[0])])
				var mu := pm(pair[0], pair[1], true)
				check(not mu.has("draw") or _side(str(mu.draw[0])) == hand, "%s, arms-down outfit: the weapon hand draws" % what)
	# unchanged: a light alone, a light beside a shield, the pole beside a blade
	for light in LIGHTS:
		check(not str((pm(light, "").get("attack", ["x"]) as Array)[0]).ends_with("_L"), "unchanged: a %s alone in the right hand" % light)
		for s in SHIELDS:
			check((pm(s, light).get("block", []) as Array).has("Block_Shield_L"), "unchanged: %s right + %s left: the right shield blocks (%s)" % [s, light, str(pm(s, light).get("block"))])
	check(str((pm("staff", "rapier").get("attack", [""]) as Array)[0]) == "Attack_Stab_1H_L", "unchanged: a staff right and a blade left, the blade attacks")
	check(pm("staff", "sword").has("arm_hold"), "unchanged: a staff right and a sword left: the staff arm is held")
	# 2: a shield in each hand
	for a in SHIELDS:
		for b in SHIELDS:
			var m := pm(a, b)
			for role in ["cast", "cast_area", "cast_self", "channel"]:
				check(not str((m.get(role, [""]) as Array)[0]).begins_with("Cast_Bolt_2H"), "%s + %s: %s: no two-arm cast (the shields would pass through each other) (%s)" % [a, b, role, str(m.get(role))])
			for role in ["attack_throw", "throw_lob", "throw_under"]:
				check(not m.has(role), "%s + %s: no %s (no free hand)" % [a, b, role])
			check(str((m.get("attack", [""]) as Array)[0]) == "Attack_Kick", "%s + %s: the kick stays the attack" % [a, b])
		check(str((pm(a, "").get("cast", [""]) as Array)[0]) == "Cast_Bolt_L", "unchanged: %s right, left hand empty: the left hand casts" % a)
	# weapon fix 2 (2026-12-18): a right shield with a left weapon held in a sword hold (Idle_Shield_L / Idle_Buckler_L) or a
	# pistol hold: the shield arm is kept in the left-hand throws (it folded onto the chest, the shield sank into it). In Guard_*
	# it is kept already (no throw_keep then). The common right-hand pairs get nothing new.
	for s in SHIELDS:
		for w in WEAPONS:
			var m := pm(s, w)
			var tk = m.get("throw_keep")
			var guard := str((m.get("idle", [""]) as Array)[0]).begins_with("Guard_")
			if guard:
				check(tk == null, "%s right + %s left: Guard hold, the shield arm is kept already, no throw_keep (%s)" % [s, w, str(tk)])
			else:
				check(tk is Dictionary and str(tk.get("side")) == "R" and (tk.get("roles", []) as Array).has("attack_throw"), "%s right + %s left: the shield arm is kept in the left-hand throws (%s, idle %s)" % [s, w, str(tk), str(m.get("idle"))])
			var mr := pm(w, s)
			check(not mr.has("throw_keep"), "unchanged: %s right + %s left: nothing kept in the throws" % [w, s])
			check(not mr.has("throw_keep") and not pm(w, "").has("throw_keep") and not pm("", w).has("throw_keep"), "unchanged: %s alone or beside a left shield: no throw_keep" % w)
	for pair in [["sword", "shield"], ["axe", "shield"], ["spear", "shield"], ["sword", "buckler"], ["sword", ""], ["bow", ""], ["sword", "dagger"]]:
		var m := pm(pair[0], pair[1])
		check(not m.has("throw_keep") and not m.has("light_keep"), "unchanged: %s + %s: no new arm keeps" % [pair[0], pair[1]])
	check(str((pm("flask", "cannon").get("attack", [""]) as Array)[0]) == "Attack_Rifle_Shot_L", "flask + cannon: the left shoulder shot")
	check(str((pm("shield", "cannon").get("attack", [""]) as Array)[0]) == "Attack_Gun_Shot_L", "unchanged: shield + cannon: the one-hand shot")
	# weapon fix 4: the shoulder shot put the cannon into the heavy body: heavy bodies keep the one-hand shot, std_m gets the shoulder shot
	var cp := {"hand_r": "hand/flask", "hand_l": "hand/cannon"}
	var ma: Variant = MiniAssembler      # untyped: the call below must still parse on main's code, where the function is missing
	var has_cf := (MiniAssembler as Script).get_script_method_list().any(func(md): return str(md.name) == "_cannon_shot_for_body")
	check(has_cf, "the per-body cannon shot is there (_cannon_shot_for_body)")
	var heavy_att := str((ma.call("_cannon_shot_for_body", MiniAssembler.pick_moves(cp), cp, "heavy_m").get("attack", [""]) as Array)[0]) if has_cf else ""
	var std_att := str((ma.call("_cannon_shot_for_body", MiniAssembler.pick_moves(cp), cp, "std_m").get("attack", [""]) as Array)[0]) if has_cf else ""
	check(heavy_att == "Attack_Gun_Shot_L", "heavy_m, flask + cannon: the one-hand shot (the shoulder shot put the cannon into the body)")
	check(std_att == "Attack_Rifle_Shot_L", "std_m, flask + cannon: the shoulder shot")
	# weapon fix 1: a worn part's move swaps no longer turn the light_keep Dictionary into a list (the keep was lost)
	for pr in [["crossbow", "lantern"], ["flask", "whip"]]:
		var ms := MiniAssembler.pick_moves({"hand_r": "hand/" + pr[0], "hand_l": "hand/" + pr[1]}, false, false, {"No_Such_Clip": "Attack_Kick"})
		check(ms.get("light_keep") is Dictionary, "%s + %s with move swaps: the light's arm keep survives (%s)" % [pr[0], pr[1], str(ms.get("light_keep"))])
	# the baked minis: the kept throw is a guard-style copy ("..._L_G"), and the thrown item still leaves the LEFT hand
	var dir := OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else ""
	if dir != "" and FileAccess.file_exists(dir.path_join("pack.json")):
		var pack := MiniAssembler.load_pack(dir)
		for pr in [["shield", "rapier"], ["lantern", "sword"], ["flask", "staff"]]:
			for body in ["std_m", "heavy_m"]:
				var res := MiniParts.save_recipe(pack, dir, {"body": body, "parts": {"outfit": "outfit/fighter", "hand_r": "hand/" + pr[0], "hand_l": "hand/" + pr[1]}, "paint": "defaults"}, "wf test throw %s %s %s" % [body, pr[0], pr[1]], 1.0)
				check(not res.has("error"), "%s, %s + %s: saved (%s)" % [body, pr[0], pr[1], str(res.get("error", ""))])
				if res.has("error"):
					continue
				var an: Dictionary = UserMinis.info(str(res.id)).get("anims", {})
				var th := str(an.get("attack_throw", ""))
				check(th.ends_with("_L_G"), "%s, %s + %s: the throw is the kept copy (%s)" % [body, pr[0], pr[1], th])
				check(load("res://ui/table/projectiles.gd").hand_for({"kind": "thrown"}, th) == "L", "%s, %s + %s: the item flies from the left hand (%s)" % [body, pr[0], pr[1], th])
				check(str(an.get("throw_under", "")).ends_with("_L_G"), "%s, %s + %s: the underhand throw is kept too (%s)" % [body, pr[0], pr[1], str(an.get("throw_under", ""))])
		# weapon fix 1: a long weapon or gun beside a light: the block is the kept copy (the light's arm held still)
		for pr in [["lantern", "twinblade"], ["crossbow", "flask"], ["flask", "whip"]]:
			var rb := MiniParts.save_recipe(pack, dir, {"body": "std_m", "parts": {"outfit": "outfit/fighter", "hand_r": "hand/" + pr[0], "hand_l": "hand/" + pr[1]}, "paint": "defaults"}, "wf test block %s %s" % [pr[0], pr[1]], 1.0)
			check(not rb.has("error"), "std_m, %s + %s: saved (%s)" % [pr[0], pr[1], str(rb.get("error", ""))])
			if not rb.has("error"):
				var bl := str((UserMinis.info(str(rb.id)).get("anims", {}) as Dictionary).get("block", ""))
				check(bl.ends_with("_G"), "std_m, %s + %s: the block keeps the light's arm (%s)" % [pr[0], pr[1], bl])
	else:
		check(false, "no pack folder given: the baked-mini checks did not run")
	print("WEAPON HANDS 2: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)

