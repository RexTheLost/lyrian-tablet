extends SceneTree
## Checks for the action-role hook: the table names what happens (attack_bow, heavy, cast...), a mini
## plays the first of those roles it has a clip for, and everything else does what it did before.
## Run: godot --headless --path . -s tests/action_hook.gd

var passed := 0
var failed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)


func eq(a, b, what: String) -> void:
	check(a == b, "%s (got %s, want %s)" % [what, str(a), str(b)])


func mk_mini(clip_names: Array, overrides: Dictionary) -> TokenMini:
	var src := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = BoxMesh.new()
	src.add_child(mi)
	var ap := AnimationPlayer.new()
	var lib := AnimationLibrary.new()
	for n in clip_names:
		var a := Animation.new()
		a.length = 0.5
		lib.add_animation(n, a)
	ap.add_animation_library("", lib)
	src.add_child(ap)
	var m := TokenMini.new()
	root.add_child(m)
	m.setup(src, 1, 0.08, overrides)
	return m


func _initialize() -> void:
	var Table = load("res://ui/table/table.gd")
	check(Table != null, "table.gd loads")
	check(load("res://ui/table/table_net.gd") != null, "table_net.gd loads")
	check(load("res://ui/table/swarm_mini.gd") != null, "swarm_mini.gd loads")

	# ---- role names for basic attacks
	var bow := {"name": "Bow (Two-Handed)", "ranged": true, "group": "Bow"}
	var blade := {"name": "Greatsword", "ranged": false, "group": "Heavy Blades"}
	var none := {"name": "Unarmed", "ranged": false}
	var old := {"name": "Sword", "ranged": false}
	eq(Table.attack_roles("light", bow), ["attack_bow"], "light with a bow")
	eq(Table.attack_roles("heavy", bow), ["heavy_bow", "heavy", "attack_bow"], "heavy with a bow")
	eq(Table.attack_roles("precise", blade), ["attack_heavy_blades"], "precise with a heavy blade")
	eq(Table.attack_roles("opp_heavy", blade), ["heavy_heavy_blades", "heavy", "attack_heavy_blades"], "an opportunity heavy attack")
	eq(Table.attack_roles("thrown_light", blade), ["attack_throw"], "thrown")
	eq(Table.attack_roles("rock", none), ["attack_throw"], "a thrown rock")
	eq(Table.attack_roles("light", none), ["attack_unarmed"], "unarmed")
	eq(Table.attack_roles("light", old), [], "a weapon with no group: no extra role (plain attack)")
	eq(Table.attack_roles("heavy", old), ["heavy"], "a heavy attack with no group")

	# ---- role names for abilities
	var ab := {"id": "magic-missile"}
	eq(Table.ability_roles(ab, true, true, false, true, bow), ["attack_magic_missile", "cast"], "a Spell at a target")
	eq(Table.ability_roles(ab, true, false, true, true, bow), ["attack_magic_missile", "cast_area", "cast"], "a Spell on an area")
	eq(Table.ability_roles(ab, true, false, false, false, bow), ["attack_magic_missile", "cast_self", "cast"], "a Spell on yourself")
	eq(Table.ability_roles({"id": "power-strike"}, false, true, false, true, blade), ["attack_power_strike", "attack_heavy_blades"], "an attack ability uses the weapon's role")
	eq(Table.ability_roles({"id": "track"}, false, false, false, false, bow), ["attack_track", "ability_self"], "another ability on yourself")
	eq(Table.ability_roles({"id": "provoke"}, false, false, false, true, bow), ["attack_provoke", "ability"], "another ability at someone")

	# ---- the weapon keeps its group
	var rd := RulesData.open()
	var ch := Character.new()
	ch.items = {"bow--two-handed-": 1}
	var ws := Combat.weapons_for(ch, rd)
	check(ws.size() == 2 and str(ws[0].get("group", "")) != "", "an owned bow carries its weapon group (%s)" % str(ws[0].get("group", "")))
	eq(str(ws[1].name), "Unarmed", "Unarmed is still offered last")

	# ---- a mini with extra clips plays them; the five roles are untouched
	var rich := mk_mini(["Idle", "Walk", "Sword_Slash", "HitRecieve", "Death", "Cast_Bolt", "Attack_Heavy_2H"],
		{"attack": "Sword_Slash", "cast": "Cast_Bolt", "heavy": "Attack_Heavy_2H", "block": "Missing_Clip"})
	# (his own matching takes the first clip with "attack" in its name, so a mini that brings
	# clips named Attack_... must say which one is the plain attack; the builder writes it)
	eq(str(rich.clips.get("attack", "")), "Sword_Slash", "the attack role is still his clip")
	eq(str(rich.clips.get("cast", "")), "Cast_Bolt", "the cast role is taken from the mini's map")
	check(not rich.clips.has("block"), "a role whose clip is missing is not added")
	eq(rich.anim.get_animation("Cast_Bolt").loop_mode, Animation.LOOP_NONE, "an extra role does not loop")
	rich.act(["cast_area", "cast"])
	eq(str(rich.anim.assigned_animation), "Cast_Bolt", "cast_area falls to cast")
	rich._on_finished(&"Cast_Bolt")
	# a second light attack takes turns with the plain one; a mini without it never changes
	var two := mk_mini(["Idle", "Walk", "Sword_Slash", "HitRecieve", "Death", "Attack_Light_B", "React_Miss"],
		{"attack": "Sword_Slash", "attack_b": "Attack_Light_B", "miss": "React_Miss"})
	var seen := []
	for i in 4:
		two.act(["attack_swords"])
		seen.append(str(two.anim.assigned_animation))
		two._on_finished(StringName(seen[-1]))
	eq(seen, ["Sword_Slash", "Attack_Light_B", "Sword_Slash", "Attack_Light_B"], "plain attacks alternate with attack_b")
	two.act(["miss"], "")
	eq(str(two.anim.assigned_animation), "React_Miss", "the miss role plays the mini's flinch")
	two._on_finished(&"React_Miss")
	rich.act([])
	var first := str(rich.anim.assigned_animation)
	rich._on_finished(StringName(first))
	rich.act([])
	eq([first, str(rich.anim.assigned_animation)], ["Sword_Slash", "Sword_Slash"], "a mini without attack_b repeats its attack")
	rich._on_finished(&"Sword_Slash")
	rich.act(["miss"], "")
	check(str(rich.anim.assigned_animation) != "React_Miss" and not rich._busy, "no miss clip: nothing plays")
	rich.act(["heavy_bow", "heavy", "attack_bow"])
	eq(str(rich.anim.assigned_animation), "Attack_Heavy_2H", "heavy is played when the mini has it")
	rich._on_finished(&"Attack_Heavy_2H")
	rich.act(["attack_bow"])
	eq(str(rich.anim.assigned_animation), "Sword_Slash", "an unknown role falls back to the plain attack")
	rich._on_finished(&"Sword_Slash")
	eq(str(rich.anim.assigned_animation), "Idle", "back to idle afterwards")
	rich.act(["block"], "")
	eq(str(rich.anim.assigned_animation), "Idle", "no clip and no fallback: nothing plays")
	rich.attack()
	eq(str(rich.anim.assigned_animation), "Sword_Slash", "attack() itself is unchanged")
	rich.set_down(true)
	rich.act(["cast"])
	check(str(rich.anim.assigned_animation) == "Death", "a downed mini does not act")

	# ---- a mini with only his five roles behaves exactly as before
	var plain := mk_mini(["Idle", "Walk", "Sword_Slash", "HitRecieve", "Death"], {})
	eq(plain.clips.size(), 5, "five roles, no more")
	plain.act(["cast_area", "cast"])
	eq(str(plain.anim.assigned_animation), "Sword_Slash", "a plain mini swings for a spell")
	# ---- a model with no clips at all still lunges (no error)
	var bare := mk_mini([], {"cast": "Cast_Bolt"})
	bare.act(["cast"])
	check(bare.clips.is_empty(), "no clips: the lunge path")
	# ---- a swarm keeps its own attack
	var sw = load("res://ui/table/swarm_mini.gd").new()
	sw.act(["cast"], "attack")
	check(sw.attack_t > 0.0, "a swarm's act() runs its own attack")
	sw.attack_t = 0.0
	sw.act(["block"], "")
	check(sw.attack_t == 0.0, "a swarm does nothing without a fallback")
	sw.free()

	print("ACTION HOOK: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
