extends SceneTree
## PRIVATE BUILD 2026-12-17 (builder pieces; Claude Opus). Pictures in a real window: the creator at several steps
## with its live mini, eight characters with their automatic minis, Edit this mini and back, the short screen, and a
## strip of moves. usage (check.py gives shot_* scripts a window off the screen):
##   check.py feature <label> shot_builder_pieces <out_dir> <pack> <w> <h> <full|short> --no-update-check
## Nothing online is opened: only the creator and the builder.

var out := ""
var dir := ""
var pack := {}
var mode := ""
var host: Control
var cr
var p: CreatorMini
var passed := 0
var failed := 0
var ids := {}             # character -> its saved automatic mini (the table picture uses one)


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
		root.content_scale_size = want
	DisplayServer.window_set_size(want)
	root.size = want
	check(a.has("--no-update-check"), "started with --no-update-check")
	DirAccess.make_dir_recursive_absolute(out)
	pack = MiniAssembler.load_pack(dir)
	MiniWorkshop.default_pack = dir
	create_timer(900.0).timeout.connect(func():
		print("FAIL: timed out")
		print("%d passed, %d failed" % [passed, failed + 1])
		quit(1))
	_go.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _wait(s: float) -> void:
	await create_timer(s).timeout


func _shot(name: String) -> Image:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(out.path_join(name + ".png"))
	print("SHOT ", name, " ", img.get_size())
	return img


func _preview_img() -> Image:
	await RenderingServer.frame_post_draw
	var r := Rect2i(p.preview.preview_box.get_global_rect())
	return root.get_texture().get_image().get_region(r)


func _open() -> void:
	if host:
		host.queue_free()
		await process_frame
	host = Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	cr = load("res://ui/creator/creator.tscn").instantiate()
	host.add_child(cr)
	await _frames(3)
	p = CreatorMini.of(cr)


func _character(nm: String, race: String, sub: String, cls: String, fig: String, look: int, gear := {}) -> void:
	cr.b.name = nm
	cr.b.set_race(race)
	if sub != "":
		cr.b.subrace_id = sub
	for c in cr.b.classes.duplicate():
		cr.b.set_class_steps(str(c.id), 0)
	cr.b.set_class_steps(cls, 2)
	cr.b.items = {}
	cr.b.equipped = {}
	for s in gear:
		cr.b.items[gear[s]] = 1
	if not gear.is_empty():
		cr.b.equipped = {"main": gear.get("main", ""), "off": "", "shield": gear.get("shield", ""), "armor": gear.get("armor", "")}
	p.figure = fig
	p.look = look
	cr._refresh()
	p.build_now()
	print("CHARACTER %s: %s %s" % [nm, p.mode, JSON.stringify(p.shown_recipe.get("parts", {}))])
	p.preview.set_spin(false)
	# the weapon towards the camera: a shield turned aside, a bow (left hand) from the left
	p.preview.yaw = -1.1 if gear.has("shield") else (0.45 if str(gear.get("main", "")).begins_with("bow") else (-0.35 if gear.has("main") else 0.45))
	p.preview._aim()
	await _frames(4)


func _go() -> void:
	await _frames(5)
	print("WINDOW ", DisplayServer.window_get_size(), " viewport ", root.get_visible_rect().size)
	if mode == "short":
		await _short_screen()
	else:
		await _full()
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


func _full() -> void:
	await _open()
	check(p != null and not p.folded, "the creator shows its mini")
	await _character("Mira", "chimera", "catfolk", "fighter", "f", 3)
	cr._show_step(0)
	await _frames(6)
	await _shot("0_early")
	await _shot("01_creator_race_step_with_mini")
	cr.b.set_class_steps("fighter", 0)
	cr.b.set_class_steps("pyromancer", 2)
	cr._refresh()
	p.build_now()
	cr._show_step(cr.STEPS.find("Classes"))
	await _frames(6)
	await _shot("02_creator_classes_step_pyromancer")
	cr.b.items = {"longsword--one-handed-two-handed-": 1, "shield": 1, "armor--light-": 1}
	cr.b.equipped = {"main": "longsword--one-handed-two-handed-", "off": "", "shield": "shield", "armor": "armor--light-"}
	cr._refresh()
	p.build_now()
	cr._show_step(cr.STEPS.find("Equipment"))
	await _frames(6)
	await _shot("03_creator_equipment_step_sword_shield_armour")
	cr._show_step(cr.STEPS.size() - 1)
	await _frames(6)
	await _shot("04_creator_review_step_mini_row")
	# eight characters
	var cast := [
		["Aldo, human fighter", "human", "", "fighter", "m", 2, {"main": "longsword--one-handed-two-handed-", "shield": "shield"}],
		["Suki, catfolk rogue", "chimera", "catfolk", "rogue", "f", 5, {"main": "small-weapons--one-handed-"}],
		["Brann, centaur archer", "chimera", "centaur", "archer", "m", 1, {"main": "bow--two-handed-"}],
		["Ssela, lamia mage", "chimera", "lamiafolk", "pyromancer", "f", 4, {"main": "staff--two-handed-"}],
		["Veyra, spiderfolk priest", "chimera", "spiderfolk", "priest", "f", 2, {}],
		["Grum, bearfolk berserker", "chimera", "bearfolk", "berserker", "m", 3, {"main": "axe--two-handed-"}],
		["Kaede, kitsune monk", "youkai", "kitsune", "monk", "f", 6, {}],
		["Pip, pixie bard", "fae", "pixie", "bard", "f", 1, {}],
		["Hogan, pigfolk (boar) fighter", "chimera", "pigfolk", "fighter", "m", 2, {"main": "axe--one-handed-", "shield": "shield"}],
		["Taurus, bullfolk guardian", "chimera", "bullfolk", "guardian", "m", 4, {"main": "polearm--two-handed-", "armor": "armor--heavy-"}],
		["Ursa, bearfolk ranger", "chimera", "bearfolk", "archer", "m", 5, {"main": "bow--two-handed-"}],
		["Gorou, nio monk (heavy man)", "youkai", "nio", "monk", "m", 2, {}],
	]
	var items := []
	for c in cast:
		await _character(str(c[0]), str(c[1]), str(c[2]), str(c[3]), str(c[4]), int(c[5]), c[6])
		check(p.preview.model != null, "%s shows" % c[0])
		check(str(p.shown_recipe.get("parts", {}).get("outfit", "")) != "", "%s is dressed" % c[0])
		items.append([await _preview_img(), "%s\n%s" % [c[0], MiniAuto.look_of(str(c[3]))]])
	await _sheet("05_twelve_characters_automatic_minis", items, 6, "Automatic starting minis: twelve characters, four on heavy bodies (race, class, what they hold)")
	# one person through five classes (and their gear): the same face, skin and hair; only the clothes change
	var same := []
	var people := []
	for c in [["fighter", {"main": "longsword--one-handed-two-handed-", "shield": "shield"}], ["pyromancer", {"main": "staff--two-handed-"}],
			["rogue", {"main": "small-weapons--one-handed-"}], ["priest", {}], ["archer", {"main": "bow--two-handed-", "armor": "armor--light-"}]]:
		await _character("Mira", "chimera", "catfolk", str(c[0]), "f", 3, c[1])
		p.preview.yaw = 0.3
		p.preview._aim()
		await _frames(3)
		var pr: Dictionary = p.shown_recipe
		people.append(JSON.stringify([pr.body, pr.parts.get("ears"), pr.parts.get("tail"), pr.parts.get("hair"), pr.colours.get("skin"), pr.colours.get("hair"), pr.colours.get("iris")]))
		same.append([await _preview_img(), "%s\n%s" % [str(c[0]).capitalize(), MiniAuto.look_of(str(c[0]))]])
	check(people.count(people[0]) == people.size(), "one person through five classes keeps the same body, ears, tail, hair, skin and eyes")
	await _sheet("12_one_person_five_classes", same, 5, "Mira, catfolk, look 3: five classes, the same person (only clothes, hat and gear change)")
	# Edit this mini, then back
	await _character("Suki", "chimera", "catfolk", "rogue", "f", 5, {"main": "small-weapons--one-handed-"})
	cr._show_step(cr.STEPS.size() - 1)
	await _frames(4)
	var ws: MiniWorkshop = p.edit_mini()
	await _frames(6)
	ws.set_spin(false)
	ws.yaw = 0.45
	ws._aim()
	await _frames(4)
	await _shot("06a_edit_this_mini_opens_the_builder")
	ws.show_tab(true)
	(ws.colour_panel.find_child("Set_SeaRaider", true, false) as Button).pressed.emit()
	await _frames(4)
	await _shot("06b_edit_this_mini_recoloured")
	var made := ws._save(true)
	await _frames(6)
	check(str(cr.keep.get("mini", "")) == made, "the edited mini is the character's own")
	p.build_now()
	p.preview.set_spin(false)
	p.preview.yaw = 0.45
	p.preview._aim()
	await _frames(6)
	await _shot("06c_back_in_the_creator_your_mini")
	# a move strip (the creator's preview, with a sword): a new character, so back to the automatic mini
	p.set_mode("auto")
	await _character("Aldo", "human", "", "fighter", "m", 2, {"main": "longsword--one-handed-two-handed-"})
	await _moves_strip("07_move_strip_creator_sword", "Try its moves: Aldo, human fighter with a longsword (creator preview)")
	# and in the builder, with a bow
	await _builder_strip()


func _moves_strip(name: String, title: String) -> void:
	var strip := []
	p.preview.yaw = 0.9
	p.preview._aim()
	for m in MiniMoves.MOVES:
		var said: String = p.moves.play(str(m[0]))
		await _wait(0.55 if m[0] != "fall" else 1.1)
		strip.append([await _preview_img(), "%s\n%s" % [m[1], _short(said)]])
		await _wait(2.6)
	await _sheet(name, strip, 4, title)


func _builder_strip() -> void:
	host.queue_free()
	await process_frame
	host = Control.new()
	host.theme = UiTheme.parchment(18)
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	host.add_child(UiTheme.wood_backdrop())
	var ws := MiniWorkshop.new({"v": 1, "body": "std_f", "parts": {"outfit": "outfit/rogue", "hair": "hair/hair-ponytail", "hand_l": "hand/bow", "backgear": "backgear/quiver"}, "colours": {}, "paint": "defaults"}, dir)
	UiTheme.overlay(host, ws)
	await _frames(4)
	ws.set_spin(false)
	ws.yaw = 0.9
	ws._aim()
	ws.moves.play("attack")
	await _wait(0.6)
	await _shot("08_builder_try_its_moves_bow")
	var strip := []
	for m in MiniMoves.MOVES:
		var said: String = ws.moves.play(str(m[0]))
		await _wait(0.6 if m[0] != "fall" else 1.1)
		await RenderingServer.frame_post_draw
		strip.append([root.get_texture().get_image().get_region(Rect2i(ws.preview_box.get_global_rect())), "%s\n%s" % [m[1], _short(said)]])
		await _wait(2.6)
	await _sheet("09_move_strip_builder_bow", strip, 4, "Try its moves in the builder: a bow in the left hand")


static func _short(s: String) -> String:
	return s if s.length() <= 46 else s.substr(0, 44) + "..."


func _short_screen() -> void:
	await _open()
	check(p.small and p.folded, "a short screen: the mini is folded away")
	await _character("Mira", "chimera", "catfolk", "fighter", "f", 3)
	cr._show_step(0)
	await _frames(6)
	await _shot("10a_short_screen_creator_mini_folded")
	p.set_folded(false)
	p.build_now()
	p.preview.set_spin(false)
	p.preview.yaw = 0.45
	p.preview._aim()
	await _frames(8)
	await _shot("10b_short_screen_creator_mini_shown")


## Several pictures in one, each with its words under it.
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
	var label_h := 24 * 3
	var view := root.get_visible_rect().size
	var aspect: float = (items[0][0] as Image).get_width() / float((items[0][0] as Image).get_height())
	var cell_h := minf((view.y - 50) / rows - label_h - 6, (view.x - 20 - 8 * cols) / cols / aspect)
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
		l.add_theme_font_size_override("font_size", 16)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.custom_minimum_size.x = cell_h * img.get_width() / float(img.get_height())
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(l)
	await _frames(4)
	await _shot(name)
	layer.queue_free()
	await process_frame
