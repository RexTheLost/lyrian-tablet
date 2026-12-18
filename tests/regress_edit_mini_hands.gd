extends "res://tests/regress_mini_auto.gd"
## BUG FIX 2026-12-18 (Claude Opus): "Edit this mini" opens the mini builder with the hands the mini shows.
## Before the fix the builder started from the automatic recipe, which has no hand slots, so every hero's
## hands read Empty and Try its moves attacked with fists, although the creator preview and the table show
## the sheet's weapon. Checked for a two-handed weapon, a sword and shield, a bow and an empty loadout,
## for an automatic mini and for a mini the player saved before; saving from the builder keeps the hands.
##   godot --headless --path <copy> --script res://tests/regress_edit_mini_hands.gd -- <pack>
## Fails check by check on the game from before the fix.

const CASES := [
	# [what, race, sub-race, class, items, equipped, right hand, left hand]
	["a two-handed blade", "human", "", "fighter", {"heavy-blade--two-handed-": 1},
		{"main": "heavy-blade--two-handed-"}, "hand/sword_heavy", ""],
	["a sword and a shield", "chimera", "lamiafolk", "fighter", {"light-sword--one-handed-": 1, "shield": 1},
		{"main": "light-sword--one-handed-", "shield": "shield"}, "hand/sword_light", "hand/shield"],
	["a bow", "human", "", "ranger", {"bow--two-handed-": 1}, {"main": "bow--two-handed-"}, "", "hand/bow"],
	["a staff", "fae", "pixie", "mage", {"staff--one-handed-": 1}, {"main": "staff--one-handed-"}, "hand/staff", ""],
]


func _run() -> void:
	await process_frame
	check(not pack.is_empty(), "the pack reads (%s)" % dir)
	if pack.is_empty():
		_end_hands()
		return
	host = Control.new()
	host.theme = UiTheme.parchment(18)
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	for c in CASES:
		await test_hands(c)
	await test_no_loadout()
	_end_hands()


func _end_hands() -> void:
	print("EDIT MINI HANDS: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


func _hands(rec: Dictionary) -> Array:
	var p: Dictionary = rec.get("parts", {})
	return [str(p.get("hand_r", "")), str(p.get("hand_l", ""))]


func _close(ws: Node) -> void:
	var shade := ws.get_parent()
	if shade and shade != host:
		shade.queue_free()
	else:
		ws.queue_free()
	await process_frame


func test_hands(c: Array) -> void:
	var what := str(c[0])
	var cr = await _creator()
	var p := CreatorMini.of(cr)
	cr.b.name = "Hands Test %d" % OS.get_process_id()
	_make(cr, c[1], c[2], c[3])
	cr.b.items = (c[4] as Dictionary).duplicate()
	cr.b.equipped = (c[5] as Dictionary).duplicate()
	cr._refresh()
	cr._show_step(cr.STEPS.size() - 1)
	await process_frame
	eq(p.mode, "auto", what + ": a new character has the automatic mini")
	var want := [str(c[6]), str(c[7])]
	eq(_hands(p.view_recipe()), want, what + ": the creator preview shows it in the hands")
	# 1. Edit this mini on the automatic mini
	var ws: MiniWorkshop = p.edit_mini()
	await process_frame
	eq(_hands(ws.recipe), want, what + ": the builder opens with the same hands")
	var w := MiniMoves.weapon_for_parts(ws.recipe)
	check(str(w.get("name", "")) != "Unarmed", what + ": Try its moves attacks with the weapon, not the fists (%s)" % w.get("name", ""))
	var auto: Dictionary = MiniAuto.recipe(pack, p.inputs(), rd).recipe
	eq(str(ws.recipe.body), str(auto.body), what + ": the body is still the automatic one")
	for s in auto.parts:
		eq(str(ws.recipe.parts.get(s, "")), str(auto.parts[s]), what + ": the automatic mini's %s is kept" % s)
	# 2. saving from the builder keeps the hands in the saved recipe
	var made := ws._save(true)
	await process_frame
	check(made != "", what + ": Use this mini saves it")
	var saved: Dictionary = UserMinis.meta(UserMinis.hash_of(made)).get("recipe", {})
	eq(_hands(saved), want, what + ": the saved mini keeps the hands")
	eq(p.mode, "chosen", what + ": the edited mini is the player's own")
	eq(_hands(p.view_recipe()), want, what + ": the creator preview still shows them")
	# 3. Edit this mini again, now on the player's own mini
	var ws2: MiniWorkshop = p.edit_mini()
	await process_frame
	eq(_hands(ws2.recipe), want, what + ": editing the saved mini opens with the hands too")
	await _close(ws2)
	cr.queue_free()
	await process_frame


## A sheet without a chosen loadout: the builder opens exactly as the recipe is (nothing added, nothing taken).
func test_no_loadout() -> void:
	var cr = await _creator()
	var p := CreatorMini.of(cr)
	cr.b.name = "No Loadout Test %d" % OS.get_process_id()
	_make(cr, "human", "", "fighter")
	cr.b.equipped = {}
	cr._refresh()
	await process_frame
	var ws: MiniWorkshop = p.edit_mini()
	await process_frame
	var auto: Dictionary = MiniAuto.recipe(pack, p.inputs(), rd).recipe
	eq(JSON.stringify(ws.recipe.parts), JSON.stringify(auto.parts), "no loadout: the builder opens with the automatic recipe as it is")
	await _close(ws)
	cr.queue_free()
	await process_frame
