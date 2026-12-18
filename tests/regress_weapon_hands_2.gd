extends SceneTree
## PRIVATE BUILD 2026-12-17 (weapon handling 2; Claude Opus). Regressions for three wrong-hand faults of pick_moves:
##  1. a flask or lantern in one hand and a weapon in the other: the flask or lantern hand drew (58 pairs), struck (the pole
##     beside a flask or lantern, 8 + 8 pairs) or joined a two-weapon attack. Now the weapon's hand does the work with that
##     weapon's one-hand move, as beside a shield, and draws it; the pole is not held still then (it is the weapon).
##  2. a shield in each hand: the other shield hand threw. Now there is no throw role (the table falls back to the kick); the
##     casts stay as on main (helper 3, 2026-12-18: both two-arm casts put one shield through the other).
## usage: godot --headless --path <copy> --script res://tests/regress_weapon_hands_2.gd -- <pack_dir>

const LIGHTS := ["flask", "lantern"]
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
				check(dr != "" and _side(dr) == hand and dr.begins_with("Draw_Weapon"), "%s: the %s hand draws, one hand (%s)" % [what, hand, dr])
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
				var guns := ["wand", "crossbow", "musket", "cannon"]
				var lk = m.get("light_keep")
				check((w in guns) == (lk is Dictionary) and (not (lk is Dictionary) or str(lk.get("side")) == ("L" if hand == "R" else "R")), "%s: the %s arm is kept at the side in a gun's shot, only for a gun (%s)" % [what, light, str(lk)])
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
	print("WEAPON HANDS 2: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)

