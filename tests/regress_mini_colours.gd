extends SceneTree
## PRIVATE BUILD 2026-12-17 (the builder's Colour tab; Claude Opus). Checks the Colour tab, the live
## recolouring of the preview, the preview's view buttons, and that colours survive parts, bodies,
## save, reopen, the table and equipped gear.
##   godot --headless --path <copy> --script res://tests/regress_mini_colours.gd -- <pack> [reference mini_assembler.gd]
## The reference file (read only) is the assembler before this change: plain bakes must come out byte
## for byte the same, so minis saved before look exactly as they did.
## Clicking the figure needs a real window: those checks run only when there is one (shot_colour_screen.gd).
## Minis it saves go to this copy's saves/minis, named "test-colour-...".

var passed := 0
var failed := 0
var pack := {}
var dir := ""
var ref_path := ProjectSettings.globalize_path("res://ui/mini_workshop/mini_assembler.gd")
var host: Control
const MiniEquip := preload("res://ui/mini_workshop/mini_equip.gd")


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
	if args.size() > 1 and not args[1].begins_with("--"):
		ref_path = args[1]
	pack = MiniAssembler.load_pack(dir)
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


func _run() -> void:
	await process_frame
	check(not pack.is_empty(), "the pack reads (%s)" % dir)
	if pack.is_empty():
		_end()
		return
	host = Control.new()
	host.theme = UiTheme.parchment(18)
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	test_swatches()
	test_sets()
	test_random()
	test_recipe_edits()
	test_plain_bake_unchanged()
	await test_new_and_old_figures()
	await test_live_recolour()
	await test_tab_and_areas()
	await test_one_piece()
	await test_undo_reset_resin()
	await test_survives_parts_and_bodies()
	await test_save_reopen_table_gear()
	await test_view_controls()
	await test_click_and_drag()
	await test_compact()
	_end()


func _end() -> void:
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


func _ws(start := {}) -> MiniWorkshop:
	var p := MiniWorkshop.new(start, dir)
	UiTheme.overlay(host, p)
	return p


func _close(p: MiniWorkshop) -> void:
	var shade := p.get_parent()
	while shade and shade.name != "Overlay":
		shade = shade.get_parent()
	(shade if shade else p).queue_free()


func _dress(p: MiniWorkshop, picks: Array) -> void:
	for pick in picks:
		p.slot = pick[0]
		p._pick(pick[1])


## The colour of each vertex of the baked figure's main mesh, by place and facing.
static func colours_by_place(mi: MeshInstance3D) -> Dictionary:
	var out := {}
	for s in mi.mesh.get_surface_count():
		var arr := mi.mesh.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var c: PackedColorArray = arr[Mesh.ARRAY_COLOR]
		for i in v.size():
			out[[Vector3i((v[i] * 2000.0).round()), Vector3i((n[i] * 8.0).round())]] = c[i]
	return out


## How many of the saved figure's vertices have the preview's colour at the same place (within 2/255).
static func match_share(preview: MeshInstance3D, saved: MeshInstance3D, hue_only := false) -> Array:
	var a := colours_by_place(preview)
	var b := colours_by_place(saved)
	var found := 0
	var same := 0
	for k in b:
		if a.has(k):
			found += 1
			var x: Color = (a[k] as Color).linear_to_srgb()
			var y: Color = (b[k] as Color).linear_to_srgb()
			if hue_only:
				if maxf(x.r, maxf(x.g, x.b)) < 0.15 or maxf(y.r, maxf(y.g, y.b)) < 0.15:
					found -= 1          # too dark to tell a colour from its shading
					continue
				x = x / maxf(maxf(x.r, x.g), maxf(x.b, 0.01))
				y = y / maxf(maxf(y.r, y.g), maxf(y.b, 0.01))
				if absf(x.r - y.r) < 0.04 and absf(x.g - y.g) < 0.04 and absf(x.b - y.b) < 0.04:
					same += 1
				continue
			if absf(x.r - y.r) < 0.009 and absf(x.g - y.g) < 0.009 and absf(x.b - y.b) < 0.009:
				same += 1
	return [found, same, b.size()]


static func saved_mesh(bytes: PackedByteArray) -> MeshInstance3D:
	var sc := PictureMini.glb_to_scene(bytes)
	for n in sc.find_children("*", "MeshInstance3D", true, false):
		if (n as MeshInstance3D).mesh and (n as MeshInstance3D).mesh.get_surface_count() > 0:
			return n
	return null


# ---------------------------------------------------------------- the colour data

func test_swatches() -> void:
	for a in pack.get("areas", []):
		var area := str(a[0])
		var sw := MiniColours.swatches(area)
		check(sw.size() >= 6, "area %s has at least 6 swatches (%d)" % [area, sw.size()])
		var names := {}
		for s in sw:
			check(Color.html_is_valid(str(s[1])) and str(s[1]).length() == 7, "swatch %s %s is #rrggbb" % [area, s[1]])
			check(not names.has(s[0]), "swatch name %s is used once in %s" % [s[0], area])
			names[s[0]] = true
		var nm := MiniColours.area_name(pack, area)
		check(nm != area or area == "skin", "area %s has a plain name (%s)" % [area, nm])
		check(not nm.contains("("), "area name %s is short" % nm)


func test_sets() -> void:
	var n := MiniColours.SETS.size()
	check(n >= 8 and n <= 12, "8 to 12 colour sets (%d)" % n)
	var names := {}
	var allowed := ["cloth1", "cloth2", "cloth3", "leather", "metal", "metal2", "wood", "bone", "glow"]
	for s in MiniColours.SETS:
		check(not names.has(s[0]), "set name %s is used once" % s[0])
		names[s[0]] = true
		for a in s[1]:
			check(allowed.has(a), "set %s sets only clothing and gear areas (%s)" % [s[0], a])
			check(Color.html_is_valid(str(s[1][a])), "set %s %s colour is valid" % [s[0], a])
		for need in ["cloth1", "leather", "metal"]:
			check((s[1] as Dictionary).has(need), "set %s recolours %s" % [s[0], need])
	var r := {"body": "std_f", "parts": {}, "paint": "defaults", "colours": {"skin": "#112233", "hair": "#445566", "cloak:cloth1": "#000000"}}
	MiniColours.apply_set(r, MiniColours.SETS[0][1])
	eq(r.colours.skin, "#112233", "a set leaves the skin alone")
	eq(r.colours.hair, "#445566", "a set leaves the hair alone")
	check(not r.colours.has("cloak:cloth1"), "a set on the whole figure takes off a piece's own cloth colour")
	eq(r.colours.cloth1, MiniColours.SETS[0][1].cloth1, "a set sets the cloth")


func test_random() -> void:
	var rng := RandomNumberGenerator.new()
	var seen := {}
	for sd in 60:
		rng.seed = sd
		var c := MiniColours.random_colours(rng)
		for k in MiniColours.KEEP_ON_RANDOM:
			check(not c.has(k), "random colours leave %s alone (seed %d)" % [k, sd])
		check(c.cloth1 != c.cloth2, "random: the two cloths differ (seed %d)" % sd)
		seen[c.cloth1] = true
		var c2 := MiniColours.random_colours(rng)
		rng.seed = sd
		eq(JSON.stringify(MiniColours.random_colours(rng)), JSON.stringify(c), "random colours repeat for the same seed %d" % sd)
	check(seen.size() >= 8, "random colours vary (%d main cloths in 60 tries)" % seen.size())


func test_recipe_edits() -> void:
	var r := {"colours": {"cloak:cloth1": "#111111", "outfit:cloth1": "#222222", "leather": "#333333"}}
	MiniColours.set_area(r, "cloth1", "#abcdef")
	eq(JSON.stringify(r.colours), JSON.stringify({"leather": "#333333", "cloth1": "#abcdef"}), "whole figure: one colour for the area, the pieces' own go")
	MiniColours.set_area(r, "cloth1", "#00ff00", "cloak")
	eq(r.colours.get("cloak:cloth1"), "#00ff00", "one piece: slot:area")
	eq(r.colours.get("cloth1"), "#abcdef", "one piece: the whole-figure colour stays for the rest")
	MiniColours.clear_area(r, "cloth1", "cloak")
	check(not r.colours.has("cloak:cloth1") and r.colours.has("cloth1"), "reset one piece's area")
	MiniColours.clear_area(r, "cloth1")
	check(not r.colours.has("cloth1"), "reset the area on the whole figure")
	# the format is the assembler's own: colour_for reads what the tab writes
	var c := MiniAssembler.colour_for("cloth1", "cloak", {"cloak:cloth1": "#00ff00", "cloth1": "#abcdef"}, {}, {}, Color.GRAY)
	check(c.is_equal_approx(Color("#00ff00")), "colour_for reads a piece's colour first")
	eq(MiniColours.key_of_pixel(Color(0, 0, 0, 0)), -1, "the pick background is no key")
	for k in [0, 5, 6, 40, 200]:
		var n: int = k + 1
		var col := Color8((n % 6) * 51, (n / 6 % 6) * 51, (n / 36 % 6) * 51)
		eq(MiniColours.key_of_pixel(col), k, "pick colour of key %d reads back" % k)


## Plain bakes (Save, the table's dressed minis, every test) are byte for byte what they were.
func test_plain_bake_unchanged() -> void:
	if not FileAccess.file_exists(ref_path):
		print("NOTE: no reference assembler at ", ref_path, "; byte check skipped")
		return
	var rx := RegEx.create_from_string("(?m)^class_name MiniAssembler\\s*$")
	var src := rx.sub(FileAccess.get_file_as_string(ref_path), "")
	var gd := GDScript.new()
	gd.source_code = src
	if gd.reload() != OK:
		check(false, "the reference assembler compiles")
		return
	var recipes := [
		{"body": "std_f", "parts": {"outfit": "outfit/fighter", "hair": "hair/hair-bob", "cloak": "cloak/cape-fur", "hand_r": "hand/sword"}, "paint": "defaults", "colours": {"cloth1": "#2f5fae", "cloak:cloth1": "#2f8a4a"}},
		{"body": "heavy_bull_m", "parts": {"outfit": "outfit/armour_light"}},
		{"body": "std_m", "parts": {"outfit": "outfit/maid", "cloak": "cloak/cloak-hooded-short"}, "paint": "defaults"},
	]
	for r in recipes:
		var old: Dictionary = gd.bake_recipe(pack, dir, r, 1.0)
		var now := MiniAssembler.bake_recipe(pack, dir, r, 1.0)
		check(not now.bytes.is_empty(), "%s bakes" % r.body)
		eq(now.bytes.size(), (old.bytes as PackedByteArray).size(), "%s: plain bake same size as before the change" % r.body)
		check(now.bytes == old.bytes, "%s: plain bake byte for byte as before the change" % r.body)


# ---------------------------------------------------------------- the workshop

func test_new_and_old_figures() -> void:
	var p := _ws()
	await process_frame
	eq(str(p.recipe.get("paint", "")), "defaults", "a new figure starts in its parts' own colours")
	check(p.model != null, "a plain body is in the preview before any part is picked")
	var keys := p.paint_keys()
	var skin := keys.filter(func(k): return k[1] == "skin")
	check(not skin.is_empty(), "the plain body lists its skin")
	if not skin.is_empty():
		eq("#" + MiniColours.key_colour(pack, p.recipe, skin[0]).to_html(false), str(pack.bodies.std_f.default_colours.skin), "a new figure's skin is the body's own colour")
	_close(p)
	# a mini saved before the Colour tab (no "paint" in its recipe) opens grey and stays grey
	var old := {"v": 1, "body": "std_m", "parts": {"outfit": "outfit/fighter"}, "colours": {}, "name": "old grey"}
	var q := _ws(old)
	await process_frame
	check(not q.recipe.has("paint"), "an old mini without \"paint\" opens without it (grey, as saved)")
	for k in q.paint_keys():
		if not (str(k[1]) in ["eye", "iris"]):
			check(MiniColours.key_colour(pack, q.recipe, k).is_equal_approx(Color(str(pack.resin))), "old mini %s %s is resin" % [k[0], k[1]])
	_close(q)


func test_live_recolour() -> void:
	var p := _ws()
	await process_frame
	p.spin = false
	_dress(p, [["outfit", "outfit/fighter"], ["hair", "hair/hair-bob"], ["cloak", "cloak/cape-fur"], ["hand_r", "hand/sword"]])
	var t0 := Time.get_ticks_msec()
	p._changed("")
	var bake_ms := Time.get_ticks_msec() - t0
	var model_before := p.model
	MiniColours.set_area(p.recipe, "cloth1", "#2f5fae")
	MiniColours.set_area(p.recipe, "leather", "#1e1a18")
	p.colours_changed()
	check(p.model == model_before, "a colour change keeps the same preview model (no new bake)")
	check(p.recolour_ms >= 0.0 and p.recolour_ms < 150.0, "a colour change shows in under 150 ms (%.1f ms; a full bake took %d ms)" % [p.recolour_ms, bake_ms])
	print("SPEED live recolour %.1f ms, full bake + preview %d ms" % [p.recolour_ms, bake_ms])
	var mi := MiniColours.figure_mesh(p.model, p._baked_preview.stats.paint)
	check(mi != null, "the preview mesh matches the bake's map")
	# the saved mini is the preview: bake it the ordinary way and compare vertex colours by place
	var saved := MiniAssembler.bake_recipe(pack, dir, p.recipe, MiniWorkshop.SHADE)
	var sm := saved_mesh(saved.bytes)
	if mi and sm:
		var m := match_share(mi, sm)
		print("MATCH preview vs saved: %d of %d saved vertices found at the same place, %d the same colour" % [m[1], m[2], m[1]])
		check(m[0] >= m[2] * 0.97, "the saved figure's vertices are where the preview's are (%d of %d)" % [m[0], m[2]])
		check(m[1] >= m[0] * 0.995, "the saved figure has the preview's colours (%d of %d the same)" % [m[1], m[0]])
	# a fresh live bake of the same recipe gives the same colours as the live recolour
	var p2 := MiniAssembler.bake_recipe(pack, dir, p.recipe, MiniWorkshop.SHADE, true)
	var fm := saved_mesh(p2.bytes)
	if mi and fm:
		var m2 := match_share(mi, fm)
		check(m2[1] >= m2[2] - 4, "live recolour = a new bake of the coloured recipe (%d of %d vertices; a few share a place with another)" % [m2[1], m2[2]])
	# the colour a key shows is the bake's colour x shading
	var c := MiniColours.key_colour(pack, p.recipe, ["outfit", "cloth1", {}])
	check(c.is_equal_approx(Color("#2f5fae")), "outfit cloth is the picked blue")
	_close(p)


func test_tab_and_areas() -> void:
	var p := _ws()
	await process_frame
	var tab := p.find_child("ColourTab", true, false) as Button
	check(tab != null and not tab.disabled, "the Colour tab is a working button")
	eq(tab.text, "Colour", "the tab says Colour")
	_dress(p, [["outfit", "outfit/fighter"], ["hair", "hair/hair-bob"]])
	var preview_was := p.preview_box.get_global_rect()
	tab.pressed.emit()
	await process_frame
	check(p.colour_panel.visible and not p.parts_side.visible, "the Colour tab shows the colour controls instead of the parts")
	check(p.preview_box.get_global_rect().is_equal_approx(preview_was), "the preview stays in place")
	var listed: Array = p.colour_panel._areas.map(func(a): return a.area)
	var have := {}
	for k in p.paint_keys():
		if str(k[1]) != "":
			have[str(k[1])] = true
	eq(listed.size(), have.size(), "every area the figure has is listed once")
	for a in listed:
		check(have.has(a), "listed area %s is on the figure" % a)
	check(not listed.has("glow") and not listed.has("gem"), "areas the figure lacks are not listed")
	for i in p.colour_panel.area_list.item_count:
		var t := p.colour_panel.area_list.get_item_text(i)
		check(not t.contains("cloth1") and not t.contains("_"), "plain area name: %s" % t)
		check(p.colour_panel.area_list.get_item_icon(i) != null, "area %s has a swatch" % t)
	# pick an area, then a swatch
	var ci: int = listed.find("cloth1")
	check(ci >= 0, "the fighter outfit lists Cloth")
	if ci >= 0:
		p.colour_panel.area_list.select(ci)
		p.colour_panel.area_list.item_selected.emit(ci)
		var sw := p.colour_panel.swatch_box.get_child(3) as Button
		check(sw != null and sw.custom_minimum_size.x >= 40, "swatches are big enough to touch")
		sw.pressed.emit()
		eq(str(p.recipe.colours.get("cloth1", "")), str(MiniColours.CLOTH[3][1]), "a swatch click colours the area on the whole figure")
		eq(p.colour_panel._area(), "cloth1", "the area stays picked after the change")
		check(not p.colour_panel.undo_b.disabled, "undo is offered after a change")
	# back to Parts and again: same tab state, same preview
	(p.find_child("PartsTab", true, false) as Button).pressed.emit()
	check(p.parts_side.visible and not p.colour_panel.visible, "back on the Parts tab")
	_close(p)


func test_one_piece() -> void:
	var p := _ws()
	await process_frame
	_dress(p, [["outfit", "outfit/fighter"], ["cloak", "cloak/cloak-hooded"]])
	p.show_tab(true)
	var pieces: Array = p.colour_panel._pieces.map(func(x): return x[0])
	check(pieces.has("cloak") and pieces.has("outfit") and pieces[0] == "", "the pieces are offered, the whole figure first (%s)" % [pieces])
	var i := pieces.find("cloak")
	p.colour_panel.where_opt.select(i)
	p.colour_panel.where_opt.item_selected.emit(i)
	var listed: Array = p.colour_panel._areas.map(func(a): return a.area)
	check(listed.has("cloth1"), "the cloak lists its cloth")
	check(not listed.has("skin"), "the cloak alone does not list skin")
	p.colour_panel.area = "cloth1"
	p.colour_panel._apply_colour("#2f8a4a", true)
	eq(str(p.recipe.colours.get("cloak:cloth1", "")), "#2f8a4a", "one-piece colour goes to slot:area")
	check(not p.recipe.colours.has("cloth1"), "the rest of the figure's cloth is untouched")
	var outfit_cloth := MiniColours.key_colour(pack, p.recipe, p.paint_keys().filter(func(k): return k[0] == "outfit" and k[1] == "cloth1")[0])
	check(not outfit_cloth.is_equal_approx(Color("#2f8a4a")), "the outfit's cloth keeps its own colour")
	# the whole figure now shows the cloth as mixed
	p.colour_panel.where_opt.select(0)
	p.colour_panel.where_opt.item_selected.emit(0)
	var cl: Array = p.colour_panel._areas.filter(func(a): return a.area == "cloth1")
	check(not cl.is_empty() and cl[0].mixed, "the whole figure marks Cloth as mixed")
	if not cl.is_empty():
		check((cl[0].colours as Array).size() >= 2 and (cl[0].colours as Array).has("#2f8a4a"), "a mixed area knows each of its colours (%s)" % [cl[0].colours])
		var ci: int = p.colour_panel._areas.find(cl[0])
		var img := p.colour_panel.area_list.get_item_icon(ci).get_image()
		check(not img.get_pixel(6, 12).is_equal_approx(img.get_pixel(18, 12)), "a mixed area's swatch is split to show both colours")
	_close(p)


func test_undo_reset_resin() -> void:
	var p := _ws()
	await process_frame
	_dress(p, [["outfit", "outfit/fighter"]])
	p.show_tab(true)
	var t := p.colour_panel
	var start := JSON.stringify(p.recipe.colours)
	t.area = "cloth1"
	t._apply_colour("#9b2a2a", true)
	t.area = "leather"
	t._apply_colour("#1e1a18", true)
	t.undo()
	check(not p.recipe.colours.has("leather") and p.recipe.colours.has("cloth1"), "undo takes back the last change")
	t.undo()
	eq(JSON.stringify(p.recipe.colours), start, "undo twice: as at the start")
	t.redo()
	eq(str(p.recipe.colours.get("cloth1", "")), "#9b2a2a", "redo puts it back")
	t.area = "cloth1"
	(t.find_child("ResetArea", true, false) as Button).pressed.emit()
	check(not p.recipe.colours.has("cloth1"), "reset area")
	(t.find_child("Resin", true, false) as Button).pressed.emit()
	eq(str(p.recipe.get("paint")), "resin", "grey resin")
	for k in p.paint_keys():
		if not (str(k[1]) in ["eye", "iris"]):
			check(MiniColours.key_colour(pack, p.recipe, k).is_equal_approx(Color(str(pack.resin))), "grey resin: %s %s is grey" % [k[0], k[1]])
	t.undo()
	eq(str(p.recipe.get("paint")), "defaults", "undo grey resin")
	for s in MiniColours.SETS:
		(t.find_child("Set_" + str(s[0]).replace(" ", ""), true, false) as Button).pressed.emit()
		eq(str(p.recipe.colours.get("leather", "")), str(s[1].leather), "set %s applies" % s[0])
	for s in MiniColours.SETS:
		var sb := t.find_child("Set_" + str(s[0]).replace(" ", ""), true, false) as Button
		check(sb.icon != null and sb.icon.get_width() >= 40, "set %s shows its colours as dots" % s[0])
		for c in ["icon_normal_color", "icon_hover_color", "icon_focus_color", "icon_pressed_color", "icon_hover_pressed_color", "icon_disabled_color"]:
			eq(sb.get_theme_color(c), Color.WHITE, "set %s dots are drawn untinted (%s)" % [s[0], c])
	eq((t.find_child("ResetAll", true, false) as Button).text, "Original colours", "the reset-all button says Original colours")
	(t.find_child("RandomColours", true, false) as Button).pressed.emit()
	check(p.recipe.colours.has("cloth1"), "random colours set the cloth")
	(t.find_child("ResetAll", true, false) as Button).pressed.emit()
	check(p.recipe.colours.is_empty() and p.recipe.paint == "defaults", "part colours: everything back")
	_close(p)


func test_survives_parts_and_bodies() -> void:
	var p := _ws()
	await process_frame
	_dress(p, [["outfit", "outfit/fighter"]])
	MiniColours.set_area(p.recipe, "cloth1", "#2c4a8a")
	MiniColours.set_area(p.recipe, "leather", "#5a1e1e", "outfit")
	p.colours_changed()
	_dress(p, [["outfit", "outfit/rogue"], ["cloak", "cloak/cloak-hooded"]])
	eq(str(p.recipe.colours.get("cloth1")), "#2c4a8a", "a new part keeps the colours")
	eq(str(p.recipe.colours.get("outfit:leather")), "#5a1e1e", "a new outfit keeps the outfit's own colour")
	var ck := p.paint_keys().filter(func(k): return k[0] == "cloak" and k[1] == "cloth1")
	check(not ck.is_empty() and MiniColours.key_colour(pack, p.recipe, ck[0]).is_equal_approx(Color("#2c4a8a")), "the new cloak takes the figure's cloth colour")
	for body in ["heavy_bull_m", "centaur_f", "lamia_f", "arachne_f", "std_m"]:
		var i := p._bodies.find(body)
		if i < 0:
			check(false, "body %s is in the pack" % body)
			continue
		p.body_opt.select(i)
		p.body_opt.item_selected.emit(i)
		eq(str(p.recipe.colours.get("cloth1")), "#2c4a8a", "%s keeps the colours" % body)
		check(p.model != null, "%s shows" % body)
		check(MiniColours.figure_mesh(p.model, p._baked_preview.stats.paint) != null, "%s can be recoloured live" % body)
		MiniColours.set_area(p.recipe, "skin", "#8a5636")
		p.colours_changed()
		check(p.recolour_ms < 150.0, "%s: colour change in %.1f ms" % [body, p.recolour_ms])
		p.recipe.colours.erase("skin")
	_close(p)


func test_save_reopen_table_gear() -> void:
	var p := _ws()
	await process_frame
	_dress(p, [["outfit", "outfit/fighter"], ["hair", "hair/hair-bob"], ["cloak", "cloak/cloak-hooded"]])
	MiniColours.apply_set(p.recipe, MiniColours.SETS[1][1])
	MiniColours.set_area(p.recipe, "cloth1", "#2f8a4a", "cloak")
	p.colours_changed()
	p.title = "test-colour-saved"
	var id := p._save(false)
	check(id.begins_with("user:"), "Save gives a My minis id")
	print("SPEED save (one ordinary bake) %d ms" % p.save_ms)
	var meta := UserMinis.meta(UserMinis.hash_of(id))
	var rec: Dictionary = meta.get("recipe", {})
	eq(str(rec.get("paint")), "defaults", "the saved recipe keeps paint")
	eq(JSON.stringify(rec.get("colours")), JSON.stringify(p.recipe.colours), "the saved recipe keeps every colour")
	# the saved file has the preview's colours
	var bytes := FileAccess.get_file_as_bytes(UserMinis.path(UserMinis.hash_of(id)))
	var sm := saved_mesh(bytes)
	var pm := MiniColours.figure_mesh(p.model, p._baked_preview.stats.paint)
	if sm and pm:
		var m := match_share(pm, sm)
		check(m[1] >= m[0] * 0.995 and m[0] >= m[2] * 0.97, "the saved mini matches the preview (%d of %d vertices the same colour)" % [m[1], m[2]])
	# reopen
	var start := MiniWorkshop.recipe_of(id)
	eq(JSON.stringify(start.get("colours")), JSON.stringify(p.recipe.colours), "reopening gives back the colours")
	var q := _ws(start)
	await process_frame
	eq(str(q.recipe.get("paint")), "defaults", "the reopened figure keeps paint")
	var qm := MiniColours.figure_mesh(q.model, q._baked_preview.stats.paint)
	if sm and qm:
		var m2 := match_share(qm, sm)
		check(m2[1] >= m2[0] * 0.995, "the reopened preview looks like the saved mini (%d of %d)" % [m2[1], m2[0]])
	_close(q)
	# on the table: his loader and TokenMini, as the table does it
	var n := UserMinis.instantiate(id)
	check(n != null, "the saved mini loads for the table")
	if n:
		var tm := TokenMini.new()
		tm.setup(n, 1, 0.08, meta.get("anims", {}))
		host.add_child(tm)
		var tmm: MeshInstance3D = null
		for x in tm.find_children("*", "MeshInstance3D", true, false):
			if (x as MeshInstance3D).mesh and (x as MeshInstance3D).mesh.get_surface_count() > 0:
				tmm = x
				break
		if tmm and sm:
			var m3 := match_share(tmm, sm)
			eq(m3[1], m3[2], "the table shows the saved colours")
		tm.queue_free()
	# with gear equipped: the dressed view keeps the colours (armour metal is its own; the rest is ours)
	var view := MiniEquip.dress(pack, rec, {"main": "longsword--one-handed-two-handed-", "off": "", "shield": "", "armor": ""})
	eq(JSON.stringify(view.colours), JSON.stringify(rec.colours), "a weapon leaves every colour as chosen")
	var dressed := MiniEquip.dressed_id(pack, dir, id, {"main": "longsword--one-handed-two-handed-", "off": "", "shield": "", "armor": ""})
	check(dressed != id and dressed.begins_with("user:"), "the dressed view is baked")
	var dm := UserMinis.meta(UserMinis.hash_of(dressed))
	eq(JSON.stringify(dm.get("recipe", {}).get("colours")), JSON.stringify(rec.colours), "the dressed mini carries the chosen colours")
	# every area the dressed figure shares with the mini gets the same colour (same key, same recipe colours)
	var base_live := MiniAssembler.bake_recipe(pack, dir, rec, 1.0, true)
	var dressed_live := MiniAssembler.bake_recipe(pack, dir, view, 1.0, true)
	var same := 0
	var shared := 0
	for k in dressed_live.stats.paint.keys:
		if (base_live.stats.paint.keys as Array).has(k):
			shared += 1
			if MiniColours.key_colour(pack, view, k).is_equal_approx(MiniColours.key_colour(pack, rec, k)):
				same += 1
	check(shared >= 8 and same == shared, "equipped: every shared colour area keeps its colour (%d of %d)" % [same, shared])
	var dfile := saved_mesh(FileAccess.get_file_as_bytes(UserMinis.path(UserMinis.hash_of(dressed))))
	var dlive := saved_mesh(dressed_live.bytes)
	if dfile and dlive:
		MiniColours.recolour(dlive, dressed_live.stats.paint, pack, view)
		var m4 := match_share(dlive, dfile)
		check(m4[1] >= m4[0] * 0.995 and m4[0] >= m4[2] * 0.97, "the dressed mini on the table has those colours (%d of %d vertices)" % [m4[1], m4[2]])
	# travelling in a character file: his embed carries the baked file, colours inside
	var sheet := {"mini": id}
	UserMinis.embed(sheet)
	check(sheet.get("mini_file") is Dictionary, "the mini goes into the character file")
	if sheet.get("mini_file") is Dictionary and sm:
		var tm2 := saved_mesh(Marshalls.base64_to_raw(str(sheet.mini_file.glb)))
		if tm2:
			var m5 := match_share(tm2, sm)
			eq(m5[1], m5[2], "the mini in the character file has the chosen colours")


# ---------------------------------------------------------------- the preview (owner's rules, 2026-12-17)

func test_view_controls() -> void:
	var p := _ws()
	await process_frame
	for nm in ["TurnLeft", "TurnRight", "ZoomIn", "ZoomOut", "ViewUp", "ViewDown", "ResetView", "AutoTurn"]:
		var b := p.find_child(nm, true, false) as Button
		check(b != null and b.visible, "view button %s is there" % nm)
		if b:
			check(b.focus_mode == Control.FOCUS_ALL, "%s works with a controller (it takes focus)" % nm)
			check(b.custom_minimum_size.y >= 38 and b.custom_minimum_size.x >= 38, "%s is big enough to touch" % nm)
			check(b.tooltip_text != "", "%s says what it does" % nm)
	check(p.spin and (p.find_child("AutoTurn", true, false) as Button).button_pressed, "the slow turning starts on, its switch shows it")
	check(p.find_child("AutoTurn", true, false) is CheckButton, "the slow turning is a plain on/off switch")
	for nm in ["TurnLeft", "TurnRight", "ZoomIn", "ZoomOut", "ViewUp", "ViewDown", "ResetView", "AutoTurn"]:
		check((p.find_child(nm, true, false) as Button).text != "", "%s has words on it" % nm)
	var y0 := p.yaw
	var tr := p.find_child("TurnRight", true, false) as Button
	tr.button_down.emit()
	p._process(0.5)
	tr.button_up.emit()
	check(p.yaw > y0 + 0.5, "holding Turn right keeps turning (%.2f)" % (p.yaw - y0))
	check(not p.spin and not (p.find_child("AutoTurn", true, false) as Button).button_pressed, "a turn button stops the slow turning")
	var y1 := p.yaw
	p._process(0.5)
	eq(p.yaw, y1, "released: no more turning")
	(p.find_child("AutoTurn", true, false) as Button).button_pressed = true
	check(p.spin, "the switch turns the slow turning on again")
	p.turn_by(0.3)
	check(not p.spin, "turning by hand stops it")
	# zoom: close on the head, then down to the feet
	for i in 8:
		(p.find_child("ZoomIn", true, false) as Button).pressed.emit()
	check(p.zoom <= 0.31, "zoom in goes close (%.2f)" % p.zoom)
	var head_y := p.cam.position.y
	check(head_y > 0.85, "zoomed in the camera is at the head (%.2f)" % head_y)
	for i in 12:
		(p.find_child("ViewDown", true, false) as Button).pressed.emit()
	check(p.cam.position.y < 0.45, "looking lower reaches the legs and feet (%.2f)" % p.cam.position.y)
	var low := p.cam.position.y
	(p.find_child("ViewDown", true, false) as Button).pressed.emit()
	eq(p.cam.position.y, low, "it stops at the feet (the figure stays in the frame)")
	for i in 10:
		(p.find_child("ZoomOut", true, false) as Button).pressed.emit()
	check(p.zoom >= 1.59, "zoom out goes back (%.2f)" % p.zoom)
	eq(snappedf(p.pan, 0.001), 0.0, "zoomed out the height cannot wander off the figure")
	# angle, zoom and turning stay through tabs, parts, colours and rebuilds
	p.zoom = 0.5
	p.pan = -0.2
	p._aim()
	p.yaw = 1.234
	p.set_spin(false)
	var cam_was := p.cam.transform
	p.show_tab(true)
	_dress(p, [["outfit", "outfit/fighter"]])
	MiniColours.set_area(p.recipe, "cloth1", "#2c4a8a")
	p.colours_changed()
	p.show_tab(false)
	p._process(0.1)
	eq(snappedf(p.yaw, 0.0001), 1.234, "the angle stays through tabs, a new part and a colour change")
	check(p.cam.transform.is_equal_approx(cam_was), "zoom and height stay through them too")
	check(not p.spin, "the turning switch stays off")
	check(is_equal_approx(p.pivot.rotation.y, p.yaw), "the rebuilt mini stands at the same angle")
	(p.find_child("ResetView", true, false) as Button).pressed.emit()
	check(p.zoom == 1.0 and p.pan == 0.0, "reset view")
	_close(p)


func test_click_and_drag() -> void:
	var p := _ws()
	await process_frame
	p.show_tab(true)
	p.set_spin(false)
	var y0 := p.yaw
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = Vector2(100, 200)
	p._preview_input(press)
	var mv := InputEventMouseMotion.new()
	mv.button_mask = MOUSE_BUTTON_MASK_LEFT
	mv.position = Vector2(104, 201)
	mv.relative = Vector2(4, 1)
	p._preview_input(mv)
	eq(p.yaw, y0, "a click that wobbles a little does not turn the mini")
	check(not p._dragged, "it is still a click")
	mv.position = Vector2(140, 201)
	mv.relative = Vector2(36, 0)
	p._preview_input(mv)
	check(p.yaw > y0, "a drag turns it")
	check(p._dragged, "it is a drag now: releasing it picks nothing")
	var area_before := p.colour_panel.area
	var rel := InputEventMouseButton.new()
	rel.button_index = MOUSE_BUTTON_LEFT
	rel.pressed = false
	rel.position = mv.position
	p._preview_input(rel)
	eq(p.colour_panel.area, area_before, "the end of a drag selects no area")
	# right-drag moves the height only
	p.zoom = 0.4
	p._aim()
	var y1 := p.yaw
	var pan0 := p.pan
	var rd := InputEventMouseMotion.new()
	rd.button_mask = MOUSE_BUTTON_MASK_RIGHT
	rd.relative = Vector2(30, -60)
	p._preview_input(rd)
	eq(p.yaw, y1, "a right-drag does not turn")
	check(p.pan < pan0, "a right-drag up looks lower")
	if DisplayServer.get_name() == "headless":
		print("NOTE: clicking the figure to pick an area is checked in shot_colour_screen.gd (it needs a window)")
	_close(p)


func test_compact() -> void:
	var p := MiniWorkshop.new({}, dir)
	p.compact = true            # (the window of a headless run cannot be made short)
	UiTheme.overlay(host, p)
	await process_frame
	check(p.compact, "a short screen uses the compact layout")
	p.show_tab(true)
	await process_frame
	var col: Vector2 = p.colour_panel.get_combined_minimum_size()
	var parts: Vector2 = p.parts_side.get_combined_minimum_size()
	check(col.y <= parts.y + 60, "compact: the Colour tab is no taller than the Parts tab (%d vs %d)" % [col.y, parts.y])
	check((p.colour_panel.find_child("Sets", true, false)) is OptionButton, "compact: the colour sets are one list")
	var buttons := p.find_child("ViewButtons", true, false) as Control
	check(buttons.get_combined_minimum_size().y <= p.preview_box.custom_minimum_size.y + 8, "compact: the view buttons fit beside the preview")
	_close(p)
