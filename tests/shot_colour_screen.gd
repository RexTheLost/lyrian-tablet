extends SceneTree
## PRIVATE BUILD 2026-12-17 (the builder's Colour tab; Claude Opus). Pictures of the Colour tab in a
## real window, and the checks that need one (clicking the figure picks the area under the pointer).
## usage (through check.py, which gives shot_* scripts a window off the screen):
##   check.py feature <label> shot_colour_screen <out_dir> <pack> <w> <h> <mode> --no-update-check
## mode: full (1600x900: most pictures) | big (1920x1080) | short (a short screen, compact layout)
## Nothing online is reachable: only the builder panel is opened, on a plain backdrop.

var out := ""
var dir := ""
var pack := {}
var mode := ""
var host: Control
var p: MiniWorkshop
var passed := 0
var failed := 0


func check(cond: bool, label: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", label)


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	out = a[0]
	dir = a[1]
	mode = a[4]
	var want := Vector2i(int(a[2]), int(a[3]))
	if mode == "short":
		root.content_scale_size = want        # a phone-sized screen, as the game's Android settings give it
	DisplayServer.window_set_size(want)
	root.size = want
	check(a.has("--no-update-check"), "started with --no-update-check")
	DirAccess.make_dir_recursive_absolute(out)
	pack = MiniAssembler.load_pack(dir)
	create_timer(420.0).timeout.connect(func():
		print("FAIL: timed out")
		print("%d passed, %d failed" % [passed, failed + 1])
		quit(1))
	_go.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> Image:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(out.path_join(name + ".png"))
	print("SHOT ", name, " ", img.get_size())
	return img


## The preview's picture alone (from the next frame).
func _preview() -> Image:
	await RenderingServer.frame_post_draw
	var r := Rect2i(p.preview_box.get_global_rect())
	return root.get_texture().get_image().get_region(r)


func _open(start := {}) -> void:
	if host:
		host.queue_free()
		await process_frame
	host = Control.new()
	host.theme = UiTheme.parchment(18)
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	host.add_child(UiTheme.wood_backdrop())
	p = MiniWorkshop.new(start, dir)
	UiTheme.overlay(host, p)
	await _frames(3)
	p.set_spin(false)
	p.yaw = 0.45
	p._aim()


func _dress(picks: Array) -> void:
	for pick in picks:
		p.slot = pick[0]
		p._pick(pick[1])


func _body(b: String) -> void:
	var i := p._bodies.find(b)
	p.body_opt.select(i)
	p.body_opt.item_selected.emit(i)


func _area(a: String) -> void:
	var t := p.colour_panel
	for i in t._areas.size():
		if t._areas[i].area == a:
			t.area_list.select(i)
			t.area_list.item_selected.emit(i)


## Several pictures in one, each with its name under it, shown in the window and saved.
func _sheet(name: String, items: Array, cols: int, title: String) -> void:
	var layer := ColorRect.new()
	layer.color = Color("2a1d12")
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.theme = UiTheme.parchment(18)
	root.add_child(layer)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.add_theme_constant_override("separation", 6)
	layer.add_child(v)
	var t := Label.new()
	t.text = title
	t.theme_type_variation = "OnWood"
	t.add_theme_font_size_override("font_size", 24)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var g := GridContainer.new()
	g.columns = cols
	g.add_theme_constant_override("h_separation", 8)
	g.add_theme_constant_override("v_separation", 4)
	g.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(g)
	var rows := ceili(items.size() / float(cols))
	var label_h := 30 * (1 + str(items[0][1]).count("\n"))
	var view := root.get_visible_rect().size
	var aspect: float = (items[0][0] as Image).get_width() / float((items[0][0] as Image).get_height())
	# as big as fits both ways: the rows (with their names) in the height, the columns in the width
	var cell_h := minf((view.y - 50) / rows - label_h - 4, (view.x - 20 - 8 * cols) / cols / aspect)
	for it in items:
		var img: Image = it[0]
		var box := VBoxContainer.new()
		g.add_child(box)
		var tr := TextureRect.new()
		tr.texture = ImageTexture.create_from_image(img)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.custom_minimum_size = Vector2(cell_h * img.get_width() / float(img.get_height()), cell_h)
		box.add_child(tr)
		var l := Label.new()
		l.text = str(it[1])
		l.theme_type_variation = "OnWood"
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(l)
	await _frames(4)
	await _shot(name)
	layer.queue_free()
	await process_frame


func _go() -> void:
	await _frames(5)
	print("WINDOW ", DisplayServer.window_get_size(), " viewport ", root.get_visible_rect().size)
	if mode == "big":
		await _open()
		_dress([["outfit", "outfit/fighter"], ["hair", "hair/hair-bob"], ["cloak", "cloak/cloak-hooded"], ["hand_r", "hand/sword"]])
		p.show_tab(true)
		_area("cloth1")
		await _frames(6)
		await _shot("02_colour_tab_1920x1080")
	elif mode == "short":
		await _open()
		check(p.compact, "a short screen gets the compact layout")
		_dress([["outfit", "outfit/fighter"], ["hair", "hair/hair-bob"], ["cloak", "cloak/cloak-hooded"]])
		await _frames(4)
		await _shot("03a_short_screen_parts_tab")
		p.show_tab(true)
		_area("cloth1")
		await _frames(6)
		await _shot("03b_short_screen_colour_tab")
		await _click_check("short")
	else:
		await _full()
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


func _full() -> void:
	await _open()
	_dress([["outfit", "outfit/fighter"], ["hair", "hair/hair-bob"], ["cloak", "cloak/cloak-hooded"], ["hand_r", "hand/sword"]])
	p.show_tab(true)
	_area("cloth1")
	await _frames(6)
	await _shot("0_early")
	await _shot("01_colour_tab_1600x900")
	# a swatch being picked: focused (as by a controller or the Tab key), then pressed
	var sw := p.colour_panel.swatch_box.get_node("Swatch_Royalblue") as Button
	sw.grab_focus()
	await _frames(3)
	await _shot("04a_swatch_focused_before_pick")
	sw.pressed.emit()
	await _frames(4)
	await _shot("04b_swatch_picked_royal_blue")
	check(str(p.recipe.colours.get("cloth1")) == "#2c4a8a", "the swatch coloured the cloth")
	# one piece only: the cloak's cloth
	var pieces: Array = p.colour_panel._pieces.map(func(x): return x[0])
	var ci := pieces.find("cloak")
	p.colour_panel.where_opt.select(ci)
	p.colour_panel.where_opt.item_selected.emit(ci)
	_area("cloth1")
	(p.colour_panel.swatch_box.get_node("Swatch_Crimson") as Button).pressed.emit()
	p.yaw = 2.1
	p._aim()
	await _frames(6)
	await _shot("05_one_piece_cloak_cloth_only")
	check(str(p.recipe.colours.get("cloak:cloth1")) == "#9b2a2a" and str(p.recipe.colours.get("cloth1")) == "#2c4a8a", "the cloak alone is green, the outfit stays blue")
	# every ready-made set on one figure
	p.colour_panel.where_opt.select(0)
	p.colour_panel.where_opt.item_selected.emit(0)
	p.yaw = 0.45
	p.zoom = 0.7
	p._aim()
	var items := []
	(p.colour_panel.find_child("ResetAll", true, false) as Button).pressed.emit()
	await _frames(3)
	items.append([await _preview(), "Original colours (start)"])
	for s in MiniColours.SETS:
		(p.colour_panel.find_child("Set_" + str(s[0]).replace(" ", ""), true, false) as Button).pressed.emit()
		await _frames(3)
		items.append([await _preview(), str(s[0])])
	(p.colour_panel.find_child("Resin", true, false) as Button).pressed.emit()
	await _frames(3)
	items.append([await _preview(), "Grey resin"])
	var rnd := p.colour_panel.find_child("RandomColours", true, false) as Button
	(p.colour_panel.find_child("ResetAll", true, false) as Button).pressed.emit()
	p.colour_panel.rng.seed = 3
	rnd.pressed.emit()
	await _frames(3)
	items.append([await _preview(), "Random colours"])
	await _sheet("06_colour_sets_on_one_figure", items, 8, "The ready-made colour sets (skin, hair and eyes stay)")
	await _shot("06b_set_buttons_after_random")
	# several bodies, each in the Royal Court set
	items = []
	var looks := {"std_f": [["outfit", "outfit/fighter"], ["hair", "hair/hair-bob"]],
		"heavy_bull_m": [["outfit", "outfit/armour_light"]],
		"centaur_f": [["outfit", "outfit/fighter_upper"], ["hair", "hair/hair-bob"]],
		"lamia_f": [["outfit", "outfit/fighter_upper"], ["hair", "hair/hair-ponytail"]],
		"arachne_f": [["outfit", "outfit/acolyte_upper"], ["hair", "hair/hair-bob"]],
		"std_m": [["outfit", "outfit/rogue"], ["cloak", "cloak/cape-fur"]]}
	for b in looks:
		await _open()
		_body(b)
		p.recipe.parts = {}
		_dress(looks[b])
		p.show_tab(true)
		p.zoom = 0.8
		p._aim()
		await _frames(3)
		items.append([await _preview(), "%s\noriginal colours" % pack.bodies[b].name])
		(p.colour_panel.find_child("Set_RoyalCourt", true, false) as Button).pressed.emit()
		await _frames(3)
		items.append([await _preview(), "%s\nRoyal Court set" % pack.bodies[b].name])
		if b == "centaur_f":
			_area("body2")
			await _frames(4)
			await _shot("07b_centaur_colour_tab")
	await _sheet("07_bodies_part_colours_and_a_set", items, 6, "Bodies: original colours, then the Royal Court set")
	# a saved mini beside its preview (same camera, same lights)
	await _open()
	_dress([["outfit", "outfit/rogue"], ["hair", "hair/hair-ponytail"], ["cloak", "cloak/cloak-hooded"], ["hand_r", "hand/staff"]])
	p.show_tab(true)
	(p.colour_panel.find_child("Set_ForestWarden", true, false) as Button).pressed.emit()
	MiniColours.set_area(p.recipe, "hair", "#b5602e")
	MiniColours.set_area(p.recipe, "cloth1", "#9b2a2a", "cloak")
	p.colours_changed()
	p.title = "test-colour-beside"
	var id := p._save(false)
	print("SAVED ", id, " save bake ", p.save_ms, " ms")
	var prev := await _preview()
	var live := p.model
	p.pivot.remove_child(live)
	var meta := UserMinis.meta(UserMinis.hash_of(id))
	var tm := TokenMini.new()
	tm.setup(UserMinis.instantiate(id), 1, 0.08, meta.get("anims", {}))
	p.pivot.add_child(tm)
	await _frames(3)
	var saved := await _preview()
	tm.queue_free()
	p.pivot.add_child(live)
	var diff := _image_diff(prev, saved)
	print("PREVIEW vs SAVED picture: mean channel difference %.4f" % diff)
	check(diff < 0.02, "the saved mini looks like the preview (mean difference %.4f)" % diff)
	await _sheet("08_saved_mini_beside_its_preview", [[prev, "Preview (coloured live)"], [saved, "Saved mini (baked on Save)"]], 2, "Saved mini beside its preview")
	var f := FileAccess.open(out.path_join("saved_id.txt"), FileAccess.WRITE)
	f.store_string(id)
	f.close()
	await _views()
	await _click_check("full")


func _image_diff(a: Image, b: Image) -> float:
	if a.get_size() != b.get_size():
		return 1.0
	var sum := 0.0
	var n := 0
	for y in range(0, a.get_height(), 3):
		for x in range(0, a.get_width(), 3):
			var c1 := a.get_pixel(x, y)
			var c2 := b.get_pixel(x, y)
			sum += absf(c1.r - c2.r) + absf(c1.g - c2.g) + absf(c1.b - c2.b)
			n += 3
	return sum / n


## The owner's view rules: default, turned, close on the head, close on the legs, on both tabs.
func _views() -> void:
	await _open()
	_dress([["outfit", "outfit/fighter"], ["hair", "hair/hair-bob"], ["cloak", "cloak/cape-fur"], ["hand_r", "hand/sword"]])
	var items := []
	for tab in ["Parts", "Colour"]:
		p.show_tab(tab == "Colour")
		if tab == "Colour":
			_area("cloth1")
		p.reset_view()
		await _frames(3)
		await _shot("09_%s_view_default" % tab.to_lower())
		items.append([await _preview(), tab + ": default"])
		var tr := p.find_child("TurnRight", true, false) as Button
		tr.button_down.emit()
		await create_timer(0.8).timeout
		tr.button_up.emit()
		await _frames(2)
		await _shot("09_%s_view_turned" % tab.to_lower())
		items.append([await _preview(), tab + ": turned"])
		for i in 6:
			(p.find_child("ZoomIn", true, false) as Button).pressed.emit()
		p.yaw = 0.3
		p._aim()
		await _frames(3)
		await _shot("09_%s_view_zoom_head" % tab.to_lower())
		items.append([await _preview(), tab + ": close on the head"])
		for i in 12:
			(p.find_child("ViewDown", true, false) as Button).pressed.emit()
		await _frames(3)
		await _shot("09_%s_view_zoom_legs" % tab.to_lower())
		items.append([await _preview(), tab + ": close on the legs"])
	await _sheet("09_views_both_tabs", items, 4, "The view on both tabs: default, turned, close on the head, close on the legs")


## Clicking the figure picks the area under the pointer; clicking beside it picks nothing; a drag picks nothing.
func _click_check(tag: String) -> void:
	await _open()
	_dress([["outfit", "outfit/fighter"], ["hair", "hair/hair-bob"]])
	p.show_tab(true)
	p.yaw = 0.0
	p._aim()
	await _frames(4)
	var hits := {}
	var r := p.preview_box.get_global_rect()
	for fy in [0.12, 0.2, 0.3, 0.42, 0.55, 0.7, 0.85]:
		for fx in [0.4, 0.5, 0.6]:
			var k: Array = await p.key_at(Vector2(r.size.x * fx, r.size.y * fy))
			if not k.is_empty():
				hits["%s:%s" % [k[0], k[1]]] = int(hits.get("%s:%s" % [k[0], k[1]], 0)) + 1
	print("PICK %s grid: %s" % [tag, hits])
	check(hits.size() >= 3, "%s: clicking over the figure finds several areas (%s)" % [tag, hits.keys()])
	var corner: Array = await p.key_at(Vector2(6, 6))
	check(corner.is_empty(), "%s: clicking beside the figure finds nothing" % tag)
	# a real click on the middle of the figure, through the preview's own input
	p.colour_panel.area = "iris"
	p.colour_panel.refresh()
	var at := Vector2(r.size.x * 0.5, r.size.y * 0.55)
	var want: Array = await p.key_at(at)
	var y0 := p.yaw
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = at
		p._preview_input(e)
	for i in 60:
		if p.picks_done > 0:
			break
		await process_frame
	print("PICK %s click answered: %s, area now %s" % [tag, p.picks_done, p.colour_panel.area])
	check(p.yaw == y0, "%s: a click does not turn the mini" % tag)
	check(not want.is_empty() and p.colour_panel.area == str(want[1]), "%s: a click picks the area under the pointer (%s, picked %s)" % [tag, want, p.colour_panel.area])
	await _shot("10_%s_click_picked_%s" % [tag, p.colour_panel.area])
