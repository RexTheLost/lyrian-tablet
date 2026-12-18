extends SceneTree
## PRIVATE BUILD 2026-12-17 (builder pieces, piece 3; Claude Opus). "Try its moves" in the parts builder and in the
## creator's preview: each move plays once and the mini goes back to idle; "All" plays them one by one; the attack
## plays what the table would play for the weapon in hand (the table's attack_roles and the same TokenMini); a move
## the mini does not have is said plainly and nothing else is played in its place.
##   godot --headless --path <copy> --script res://tests/regress_mini_moves.gd -- <pack>

var passed := 0
var failed := 0
var pack := {}
var dir := ""
var host: Control
var Table        # (loaded at run time: the table needs the autoloads)


func check(cond: bool, label: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", label)


func eq(got, want, label: String) -> void:
	check(got == want, "%s (got %s, want %s)" % [label, got, want])


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	dir = args[0] if args.size() > 0 and not args[0].begins_with("--") else OS.get_environment("LYRIAN_MINI_PACK").replace("\\", "/")
	pack = MiniAssembler.load_pack(dir)
	MiniWorkshop.default_pack = dir
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


func _run() -> void:
	await process_frame
	Table = load("res://ui/table/table.gd")
	check(not pack.is_empty(), "the pack reads (%s)" % dir)
	host = Control.new()
	host.theme = UiTheme.parchment(18)
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	test_weapon_reading()
	await test_builder_moves()
	await test_same_as_table()
	await test_all_one_by_one()
	await test_creator_moves()
	print("MINI MOVES: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


func _wait(s: float) -> void:
	await create_timer(s).timeout


func test_weapon_reading() -> void:
	eq(str(MiniMoves.weapon_for_parts({"parts": {}}).name), "Unarmed", "empty hands attack unarmed")
	var w := MiniMoves.weapon_for_parts({"parts": {"hand_r": "hand/sword"}})
	check(str(w.get("group", "")) != "", "a sword part reads back to a rules weapon with its group (%s)" % w.get("group", ""))
	var bow := MiniMoves.weapon_for_parts({"parts": {"hand_l": "hand/bow"}})
	check(bool(bow.get("ranged", false)), "a bow in the left hand is a ranged weapon")
	eq(MiniMoves.roles_for_parts({"parts": {"hand_r": "hand/sword"}}), Table.attack_roles("light", w), "the roles are the table's own attack_roles for it")
	var shield_only := MiniMoves.weapon_for_parts({"parts": {"hand_l": "hand/shield"}})
	eq(str(shield_only.name), "Unarmed", "a shield alone is not a weapon: unarmed")


func _workshop(rec: Dictionary) -> MiniWorkshop:
	var ws := MiniWorkshop.new(rec, dir)
	host.add_child(ws)
	await process_frame
	return ws


func test_builder_moves() -> void:
	var ws := await _workshop({"v": 1, "body": "std_m", "parts": {"outfit": "outfit/fighter", "hand_r": "hand/sword"}, "colours": {}, "paint": "defaults"})
	var mv := ws.find_child("MiniMoves", true, false) as MiniMoves
	check(mv != null, "the builder has Try its moves")
	for m in MiniMoves.MOVES:
		check(ws.find_child("Move_" + str(m[0]), true, false) != null, "with a %s button" % m[1])
	check(ws.find_child("Move_all", true, false) != null, "and All")
	check(mv.model == ws.model, "it moves the figure in the preview")
	var tm: TokenMini = ws.model
	check(tm.anim != null, "the sword fighter is rigged")
	var said := mv.play("attack")
	var roles := MiniMoves.roles_for_parts(ws.recipe)
	var want := ""
	for r in roles:
		if tm.clips.has(str(r)):
			want = str(tm.clips[str(r)])
			break
	if want == "":
		want = str(tm.clips.get("attack", ""))
	check(want != "", "the figure has an attack clip")
	eq(str(tm.anim.current_animation), want, "Attack plays the table's clip for a sword (%s)" % said)
	eq(said, "Attacks with the longsword.", "and says it in plain words, with what")
	check(not said.contains("|") and not said.to_lower().contains(" 1h") and not said.to_lower().contains(" 2h"), "never a clip name")
	await _wait(3.5)
	eq(str(tm.anim.current_animation), str(tm.clips.idle), "then it is back to idle")
	for move in ["hit", "fall", "walk", "idle"]:
		var s := mv.play(move)
		check(s != "" and not s.begins_with("No figure"), "%s plays (%s)" % [move, s])
		if move == "fall":
			check(tm.down, "Fall lays it down")
			await _wait(3.0)
			check(not tm.down, "and it stands up again")
		if move == "walk":
			check(tm.moving, "Walk walks")
			await _wait(2.4)
			check(not tm.moving, "and stops")
	# block and cast: said plainly when missing, nothing else played
	var blk := mv.play("block")
	if not tm.clips.has("block"):
		check(blk.begins_with("Block: it has no block move"), "a missing block is said plainly (%s)" % blk)
		check(tm.anim.current_animation == str(tm.clips.get("idle", "")) or not tm._busy, "and nothing else plays for it")
	else:
		eq(str(tm.anim.current_animation), str(tm.clips.block), "Block plays its block clip")
	var cst := mv.play("cast")
	var cast_roles: Array = Table.ability_roles({"id": ""}, true, false, false, true, {})
	var has_cast := false
	for r in cast_roles:
		if str(r) != "attack" and tm.clips.has(str(r)):
			has_cast = true
	if has_cast:
		eq(cst, "Casts a spell.", "Cast plays its casting move, said plainly")
	else:
		check(cst.contains("no casting move"), "a missing cast is said plainly (%s)" % cst)
	print("builder moves: ", JSON.stringify(mv.last))
	var clip_names := []
	for r in tm.clips:
		var cn := MiniMoves._clip_words(str(tm.clips[r])).to_lower()
		if not cn in ["idle", "walk", "run", "attack", "block", "hit", "cast"]:      # (plain words a sentence may use)
			clip_names.append(cn)
	for m in mv.last:
		var t := str(mv.last[m])
		for cn in clip_names:
			check(not t.to_lower().contains(cn), "%s never shows a clip name (%s in %s)" % [m, cn, t])
		check(not t.contains("|") and not t.contains("_") and not t.to_lower().contains(" 1h") and not t.to_lower().contains(" 2h") and not t.contains("bolt") and not t.contains("recieve"), "%s is said in plain words, never a clip name (%s)" % [m, t])
	# a still figure has no moves, said plainly
	ws.model.anim = null
	check(mv.play("attack").contains("still model"), "a still figure says it has no moves")
	ws.queue_free()
	await process_frame


## The figure saved and put on a TokenMini the way the table makes it (its file and the roles in its .json):
## the same roles give the same clip in both.
func test_same_as_table() -> void:
	for setup in [["std_f", "hand/bow", "hand_l"], ["std_m", "hand/staff", "hand_r"], ["centaur_m", "hand/spear", "hand_r"], ["std_m", "", ""]]:
		var parts := {"outfit": "outfit/fighter_upper" if str(setup[0]).begins_with("centaur") else "outfit/fighter"}
		if setup[1] != "":
			parts[setup[2]] = setup[1]
		var ws := await _workshop({"v": 1, "body": setup[0], "parts": parts, "colours": {}, "paint": "defaults"})
		var mv := ws.find_child("MiniMoves", true, false) as MiniMoves
		var id := ws._save(false)
		var holder := Node3D.new()
		host.add_child(holder)
		var table_mini := TokenMini.new()
		holder.add_child(table_mini)
		table_mini.setup(UserMinis.instantiate(id), 1, 0.08, UserMinis.meta(UserMinis.hash_of(id)).get("anims", {}))
		var roles := MiniMoves.roles_for_parts(ws.recipe)
		table_mini.act(roles, "attack")
		mv.play("attack")
		eq(str(ws.model.anim.current_animation), str(table_mini.anim.current_animation), "%s with %s: the builder plays the table's attack clip" % [setup[0], setup[1] if setup[1] != "" else "nothing"])
		holder.queue_free()
		ws.queue_free()
		await process_frame


func test_all_one_by_one() -> void:
	var ws := await _workshop({"v": 1, "body": "std_f", "parts": {"outfit": "outfit/rogue", "hand_r": "hand/dagger"}, "colours": {}, "paint": "defaults"})
	var mv := ws.find_child("MiniMoves", true, false) as MiniMoves
	var order := []
	var t0 := Time.get_ticks_msec()
	mv.play_all()
	while mv.said.text.find("All its moves played") < 0 and Time.get_ticks_msec() - t0 < 40000:
		if mv.playing != "" and (order.is_empty() or order[-1] != mv.playing):
			order.append(mv.playing)
		await process_frame
	check(mv.said.text.contains("All its moves played"), "All plays every move one by one (%.1f s)" % ((Time.get_ticks_msec() - t0) / 1000.0))
	check(order.size() >= 5, "in turn (%s)" % ", ".join(order))
	check(not ws.model.down and not ws.model.moving, "and ends back at idle")
	eq(mv.last.size(), MiniMoves.MOVES.size(), "every move said what it showed")
	ws.queue_free()
	await process_frame


func test_creator_moves() -> void:
	var cr = load("res://ui/creator/creator.tscn").instantiate()
	host.add_child(cr)
	await process_frame
	var p := CreatorMini.of(cr)
	cr.b.set_race("human")
	cr.b.set_class_steps("fighter", 2)
	cr.b.items["axe--one-handed-"] = 1
	cr.b.equipped = {"main": "axe--one-handed-", "off": "", "shield": "", "armor": ""}
	cr._refresh()
	p.build_now()
	await process_frame
	check(p.moves.model == p.preview.model and p.preview.model != null, "the creator's preview has Try its moves on its mini")
	check(p.find_child("MovePick", true, false) != null, "as one list (the column is narrow)")
	var said: String = p.moves.play("attack")
	var w := MiniMoves.weapon_for_character(cr.b.build(), cr.b.rd)
	var roles: Array = Table.attack_roles("light", w)
	var tm: TokenMini = p.preview.model
	var want := ""
	for r in roles:
		if tm.clips.has(str(r)):
			want = str(tm.clips[str(r)])
			break
	if want == "":
		want = str(tm.clips.get("attack", ""))
	eq(str(tm.anim.current_animation), want, "the creator plays the character's attack as the table would (%s)" % said)
	eq(said, "Attacks with the axe.", "and names the weapon in plain words")
	var pick := p.find_child("MovePick", true, false) as OptionButton
	var words := []
	for i in pick.item_count:
		words.append(pick.get_item_text(i))
	eq(", ".join(words), "Try a move..., Stand, Walk, Attack, Block, Cast a spell, Take a hit, Fall down, All, one by one", "the list says the moves in plain words")
	cr.queue_free()
	await process_frame
