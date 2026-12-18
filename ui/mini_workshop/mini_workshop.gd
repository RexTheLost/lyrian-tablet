class_name MiniWorkshop
extends VBoxContainer
## PRIVATE PROTOTYPE (not the author's code). "Build a mini from parts": pick a part for each slot and
## it snaps onto the figure in the turning preview. Same shape as PictureMiniPanel: a VBoxContainer
## put in the mini picker or in a UiTheme.overlay, with made(id) and closed.
##   Save to My minis / Use this mini bake the figure to one small .glb, stored as an ordinary
##   "My minis" mini (UserMinis) with its recipe in the .json beside it, so it can be edited again.

signal made(id: String)      # "user:<hash>" of the baked mini
signal closed

const PACK_DIR := "res://assets/mini_parts"
const SHADE := 1.0

var dir := PACK_DIR
var pack := {}
var recipe := {"v": 1, "body": "", "parts": {}, "colours": {}}
var slot := "outfit"
var filter_tag := ""
var search := ""
var title := ""
var compact := false          # short screens (phones, 600 tall): one row of slot tabs, a strip of parts
var rng := RandomNumberGenerator.new()
var last_id := ""

var preview: MiniPreview      # the turning preview and its view buttons (one piece, shared with the creator)
var moves: MiniMoves          # "Try its moves" under the preview
var _baked_preview := {}
var _preview_recipe := {}
# the preview's parts and view, by their old names (the tests and the picture scripts use them)
var preview_box: SubViewportContainer:
	get: return preview.preview_box if preview else null
var pivot: Node3D:
	get: return preview.pivot if preview else null
var cam: Camera3D:
	get: return preview.cam if preview else null
var model: TokenMini:
	get: return preview.model if preview else null
var auto_btn: Button:
	get: return preview.auto_btn if preview else null
var _dragged: bool:
	get: return preview._dragged if preview else false
var yaw: float:
	get: return preview.yaw if preview else 0.5
	set(v):
		if preview:
			preview.yaw = v
var zoom: float:
	get: return preview.zoom if preview else 1.0
	set(v):
		if preview:
			preview.zoom = v
var pan: float:
	get: return preview.pan if preview else 0.0
	set(v):
		if preview:
			preview.pan = v
var spin: bool:
	get: return preview.spin if preview else true
	set(v):
		if preview:
			preview.spin = v
var turning: float:
	get: return preview.turning if preview else 0.0
	set(v):
		if preview:
			preview.turning = v
var parts_side: Control       # the slot list and the parts grid (the Parts tab)
var colour_panel: MiniColourTab
var tab_parts: Button
var tab_colour: Button
var recolour_ms := -1.0       # how long the last live colour change took (tests, report)
var save_ms := -1
var _pick_vp: SubViewport
var _pick_cam: Camera3D
var picks_done := 0           # clicks on the figure answered so far (tests wait on it)
const PICK_LAYER := 1 << 19
var slot_box: BoxContainer
var slot_btns := {}
var grid: ItemList
var grid_title: Label
var note: Label
var stats: Label
var name_edit: LineEdit
var body_opt: OptionButton
var _bodies: Array = []
var _grid_ids: Array = []


## Where a panel opened without a folder looks for the pack. (2026-12-18, code: Opus) MiniPackFolder decides it:
## LYRIAN_MINI_PACK, the folder saved in the settings, a lyrian-mini-pack folder, else the stand-in (PACK_DIR).
const MiniPackFolder := preload("res://ui/mini_workshop/mini_pack_folder.gd")
static var default_pack: String = MiniPackFolder.startup()
## "defaults" = a NEW figure starts in its parts' own colours (the Colour tab can still make it grey resin);
## "" = grey resin. A figure opened again keeps what it was saved with (no "paint" = grey, as before).
static var default_paint := "defaults"


func _init(start := {}, pack_dir := "") -> void:
	dir = pack_dir if pack_dir != "" else default_pack
	pack = MiniAssembler.load_pack(dir)
	_bodies = pack.get("bodies", {}).keys()
	if start is Dictionary and start.has("body"):
		recipe = start.duplicate(true)
		title = str(start.get("name", ""))
	elif not _bodies.is_empty():
		recipe.body = "std_f" if _bodies.has("std_f") else _bodies[0]      # the plain body first, not the first by name
		if default_paint != "":
			recipe["paint"] = default_paint
	recipe["pack"] = int(pack.get("pack_version", 0))
	if not recipe.get("colours") is Dictionary:
		recipe["colours"] = {}
	rng.randomize()


## (2026-12-18, code: Opus) A pack folder was chosen in the stand-in notice: the builder starts again with it, in place
## (whoever opened it keeps the same panel and its made / closed connections). A new figure, the name kept.
func use_pack(new_dir: String) -> void:
	dir = new_dir
	pack = MiniAssembler.load_pack(dir)
	_bodies = pack.get("bodies", {}).keys()
	recipe = {"v": 1, "body": "", "parts": {}, "colours": {}}
	if not _bodies.is_empty():
		recipe.body = "std_f" if _bodies.has("std_f") else _bodies[0]
		if default_paint != "":
			recipe["paint"] = default_paint
	recipe["pack"] = int(pack.get("pack_version", 0))
	slot = "outfit"
	filter_tag = ""
	search = ""
	_baked_preview = {}
	_preview_recipe = {}
	slot_btns = {}
	_grid_ids = []
	_pick_vp = null
	_pick_cam = null
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_ready()


## The recipe a "My minis" mini was built from ({} if it was not built here).
static func recipe_of(id: String) -> Dictionary:
	if not id.begins_with("user:"):
		return {}
	var meta := UserMinis.meta(UserMinis.hash_of(id))
	var r = meta.get("recipe")
	if not (r is Dictionary):
		return {}
	# the name box opens with the mini's present name (it may have been renamed in the picker)
	var out: Dictionary = (r as Dictionary).duplicate(true)
	if str(meta.get("name", "")) != "":
		out["name"] = str(meta.name)
	return out


func _ready() -> void:
	compact = compact or get_viewport_rect().size.y < 760      # (a test may ask for the short-screen layout)
	set_process(false)          # the preview turns itself (MiniPreview); _process below only forwards a call by hand
	add_theme_constant_override("separation", 4 if compact else 8)
	if pack.is_empty():
		var l := Label.new()
		l.text = "The parts pack is missing."
		add_child(l)
		add_child(UiTheme.button("Close", "", func(): closed.emit()))
		return
	_build_top()
	var mid := HBoxContainer.new()
	mid.add_theme_constant_override("separation", 10)
	add_child(mid)
	_build_preview(mid)
	if compact:
		var right := VBoxContainer.new()
		right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		parts_side = right
		mid.add_child(right)
		var sc := ScrollContainer.new()
		sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sc.custom_minimum_size = Vector2(440, 52)
		right.add_child(sc)
		slot_box = HBoxContainer.new()
		sc.add_child(slot_box)
		_build_grid(right)
	else:
		var both := HBoxContainer.new()
		both.add_theme_constant_override("separation", 10)
		parts_side = both
		mid.add_child(both)
		var sc2 := ScrollContainer.new()
		sc2.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sc2.custom_minimum_size = Vector2(270, 0)
		both.add_child(sc2)
		slot_box = VBoxContainer.new()
		slot_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot_box.add_theme_constant_override("separation", 3)
		sc2.add_child(slot_box)
		var right2 := VBoxContainer.new()
		both.add_child(right2)
		_build_grid(right2)
	_build_slots()
	colour_panel = MiniColourTab.new(self)
	colour_panel.visible = false
	mid.add_child(colour_panel)
	note = Label.new()
	note.theme_type_variation = "Hint"
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size.x = 400
	add_child(note)
	_build_bottom()
	_changed("")
	if MiniPackFolder.just_chosen != "":
		note.text = MiniPackFolder.just_chosen      # (2026-12-18) said once, after a pack folder was chosen
		MiniPackFolder.just_chosen = ""


# ---------------------------------------------------------------- the pieces of the screen

func _build_top() -> void:
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	add_child(top)
	if not compact:
		var bl := Label.new()
		bl.text = "Body"
		top.add_child(bl)
	body_opt = OptionButton.new()
	body_opt.fit_to_longest_item = false
	for i in _bodies.size():
		body_opt.add_item(str(pack.bodies[_bodies[i]].get("name", _bodies[i])))
		if _bodies[i] == recipe.body:
			body_opt.select(i)
	body_opt.item_selected.connect(func(i):
		recipe.body = _bodies[i]
		# parts that do not fit the new body come off
		for s in recipe.parts.keys():
			if not MiniAssembler.fits(pack, pack.parts.get(recipe.parts[s], {}), recipe.body):
				recipe.parts.erase(s)
		_changed(""))
	top.add_child(body_opt)
	for group in pack.get("filters", {}):
		var tags: Array = pack.filters[group]
		var fo := OptionButton.new()
		fo.fit_to_longest_item = false
		fo.tooltip_text = "Show only the parts for one %s" % str(group).to_lower()
		fo.add_item("Any %s" % str(group).to_lower())
		for t in tags:
			fo.add_item(str(t).capitalize())
		fo.item_selected.connect(func(i):
			filter_tag = "" if i == 0 else str(tags[i - 1])
			_fill_grid())
		top.add_child(fo)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if MiniPackFolder.is_stand_in(dir):
		gap = MiniPackFolder.notice(use_pack)      # (2026-12-18, code: Opus) the stand-in says so, with a folder picker
	top.add_child(gap)
	var dice := UiTheme.button("" if compact else "Randomise", "perspective-dice-six-faces-random", _randomise)
	dice.name = "Randomise"
	MiniColourTab._icon_fit(dice)          # (its stretched icon came out empty on the parchment buttons)
	dice.tooltip_text = "A random figure from the parts that fit this body"
	top.add_child(dice)
	var tabs := ButtonGroup.new()
	tab_parts = UiTheme.button("Parts", "hammer-drop", func(): show_tab(false))
	tab_parts.name = "PartsTab"
	MiniColourTab._icon_fit(tab_parts)
	tab_parts.toggle_mode = true
	tab_parts.button_group = tabs
	tab_parts.button_pressed = true
	tab_parts.tooltip_text = "Choose the body and the parts"
	top.add_child(tab_parts)
	tab_colour = UiTheme.button("Colour", "paint-roller", func(): show_tab(true))
	tab_colour.name = "ColourTab"
	MiniColourTab._icon_fit(tab_colour)
	tab_colour.toggle_mode = true
	tab_colour.button_group = tabs
	tab_colour.tooltip_text = "Colour the figure: the whole figure or one piece, area by area"
	top.add_child(tab_colour)


## The Parts tab or the Colour tab on the right; the preview stays as it is (angle, zoom, turning).
func show_tab(colour: bool) -> void:
	if parts_side == null:
		return
	if colour:
		colour_panel.custom_minimum_size = parts_side.get_combined_minimum_size()
	parts_side.visible = not colour
	colour_panel.visible = colour
	tab_parts.set_pressed_no_signal(not colour)
	tab_colour.set_pressed_no_signal(colour)
	if colour:
		colour_panel.refresh()


func _build_preview(into: Container) -> void:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	into.add_child(col)
	preview = MiniPreview.new(compact, Vector2.ZERO, true, PICK_LAYER)
	preview.preview_box.tooltip_text += "\nOn the Colour tab, click the figure to pick the colour under the pointer."
	preview.clicked.connect(func(pos: Vector2):
		if colour_panel and colour_panel.visible:
			pick_at(pos))          # a click, not a drag: the area under the pointer
	col.add_child(preview)
	moves = MiniMoves.new(compact)
	moves.attack_roles = func() -> Array: return MiniMoves.roles_for_parts(recipe)
	moves.attack_name = func() -> String: return str(MiniMoves.weapon_for_parts(recipe).get("name", ""))
	moves.has_shield = func() -> bool: return str(recipe.get("parts", {}).get("hand_l", "")).contains("shield") or str(recipe.get("parts", {}).get("hand_l", "")) == "hand/buckler"
	moves.on_fall = func(on: bool) -> void:
		if preview:
			preview.fall_view(on)
	col.add_child(moves)


func _build_slots() -> void:
	for s in MiniParts.SLOTS:
		var id: String = s[0]
		var b := Button.new()
		b.name = "Slot_" + id
		b.toggle_mode = true
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = not compact
		b.custom_minimum_size.y = 44 if compact else 34
		if not compact:
			b.custom_minimum_size.x = 250
		b.pressed.connect(func():
			slot = id
			_refresh_slots()
			_fill_grid())
		slot_box.add_child(b)
		slot_btns[id] = b


func _build_grid(into: Container) -> void:
	var head := HBoxContainer.new()
	into.add_child(head)
	grid_title = Label.new()
	grid_title.theme_type_variation = "Heading"
	grid_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(grid_title)
	var se := LineEdit.new()
	se.placeholder_text = "Search parts"
	se.clear_button_enabled = true
	se.custom_minimum_size.x = 150 if compact else 190
	se.text_changed.connect(func(t):
		search = t
		_fill_grid())
	head.add_child(se)
	grid = ItemList.new()
	grid.name = "Parts"
	grid.icon_mode = ItemList.ICON_MODE_TOP
	grid.max_columns = 0 if compact else 3
	grid.same_column_width = true
	grid.fixed_column_width = 110 if compact else 148
	grid.fixed_icon_size = Vector2i(64, 64) if compact else Vector2i(88, 88)
	grid.max_text_lines = 2
	var tall := get_viewport_rect().size.y >= 860      # room to show every slot without scrolling
	grid.custom_minimum_size = Vector2(440, 210) if compact else Vector2(470, 640 if tall else 420)
	grid.item_selected.connect(func(i): _pick(str(_grid_ids[i])))
	into.add_child(grid)


func _build_bottom() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	add_child(row)
	name_edit = LineEdit.new()
	name_edit.placeholder_text = "Name of the mini"
	name_edit.text = title
	name_edit.custom_minimum_size.x = 170 if compact else 240
	name_edit.text_changed.connect(func(t): title = t)
	name_edit.max_length = 48
	name_edit.clear_button_enabled = true
	name_edit.tooltip_text = "Leave it empty and the mini is named after what it wears."
	name_edit.text_submitted.connect(func(_t): _save(false))
	row.add_child(name_edit)
	stats = Label.new()
	stats.theme_type_variation = "Hint"
	stats.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(stats)
	var save := UiTheme.button("Save to My minis", "", func(): _save(false))
	save.name = "Save"
	row.add_child(save)
	var use := UiTheme.button("Use this mini", "chess-knight", func(): _save(true))
	use.name = "Use"
	MiniColourTab._icon_fit(use)
	row.add_child(use)
	var close := UiTheme.button("Close", "", func(): closed.emit())
	close.name = "Close"
	row.add_child(close)


# ---------------------------------------------------------------- what happens

func _pick(id: String) -> void:
	if id == "":
		recipe.parts.erase(slot)
	else:
		recipe.parts[slot] = id
		# a two-handed or same item is not held twice
		if slot.begins_with("hand_"):
			var other := "hand_l" if slot == "hand_r" else "hand_r"
			if bool(pack.parts.get(id, {}).get("two_handed", false)):
				recipe.parts.erase(other)
	_changed(slot)


func _randomise() -> void:
	var r := MiniParts.random_recipe(pack, str(recipe.body), rng, filter_tag)
	recipe.parts = r.parts
	_changed("")


## Something changed: apply the clash rules (the slot just changed wins), then redraw everything.
func _changed(keep_slot: String) -> void:
	var r := MiniAssembler.resolve(pack, recipe, keep_slot)
	recipe.parts = r.parts
	var said: Array = MiniAssembler.notes.duplicate()
	# The table's materials, scale and idle pose. The bake remembers where each colour went, so the
	# Colour tab can recolour the preview without a new bake; Save bakes the figure again (see _save).
	_baked_preview = MiniAssembler.bake_recipe(pack, dir, recipe, SHADE, true)
	_preview_recipe = recipe.duplicate(true)
	var data: PackedByteArray = _baked_preview.bytes
	var source := PictureMini.glb_to_scene(data) if not data.is_empty() else null
	preview.show_model(source, MiniParts.animation_roles(pack, recipe, _baked_preview))
	if moves:
		moves.attach(preview.model)
	if source == null:
		said.append("That figure could not be previewed.")
	var bytes := data.size()
	var tris := int(_baked_preview.stats.get("tris", 0))
	note.text = "\n".join(said)
	note.visible = not said.is_empty()
	var over := bytes > UserMinis.EMBED_MAX
	stats.text = "%d parts · %s triangles · %.2f MB%s" % [recipe.parts.size(), _thousands(tris), bytes / 1048576.0, "  (too big to travel in a character file)" if over else ""]
	if name_edit:
		name_edit.placeholder_text = MiniParts.auto_name(pack, recipe)     # the name it gets if the box stays empty
	_refresh_slots()
	_fill_grid()
	if colour_panel and colour_panel.visible:
		colour_panel.refresh()


## The colour keys of the figure in the preview ([slot, area, part colours], see MiniAssembler._paint_key).
func paint_keys() -> Array:
	return (_baked_preview.get("stats", {}).get("paint", {}) as Dictionary).get("keys", [])


## The Colour tab changed recipe.colours or recipe.paint: recolour the preview in place (no bake).
func colours_changed() -> void:
	var t0 := Time.get_ticks_usec()
	var paint: Dictionary = _baked_preview.get("stats", {}).get("paint", {})
	if model == null or not MiniColours.recolour(model, paint, pack, recipe):
		_changed("")          # (it could not be matched: bake again)
	recolour_ms = (Time.get_ticks_usec() - t0) / 1000.0
	if colour_panel:
		colour_panel.refresh()


static func _thousands(n: int) -> String:
	var s := str(n)
	return s if s.length() < 4 else s.substr(0, s.length() - 3) + "," + s.substr(s.length() - 3)


func _refresh_slots() -> void:
	for s in MiniParts.SLOTS:
		var id: String = s[0]
		var b: Button = slot_btns[id]
		var have := not MiniParts.for_slot(pack, id, str(recipe.body)).is_empty()
		var cur := str(recipe.parts.get(id, ""))
		var what := str(pack.parts.get(cur, {}).get("name", "")) if cur != "" else (MiniParts.none_name(id) if have else "none yet")
		b.text = str(s[1]) if compact else "%s:  %s" % [s[1], what]
		b.tooltip_text = "%s: %s" % [s[1], what]
		b.disabled = not have
		b.button_pressed = id == slot
		if compact:
			b.visible = have
	if slot_btns[slot].disabled:
		for s in MiniParts.SLOTS:
			if not slot_btns[s[0]].disabled:
				slot = s[0]
				slot_btns[slot].button_pressed = true
				break


func _fill_grid() -> void:
	grid.clear()
	_grid_ids.clear()
	grid_title.text = MiniParts.slot_name(slot)
	var cur := str(recipe.parts.get(slot, ""))
	var i := grid.add_item(MiniParts.none_name(slot))
	_grid_ids.append("")
	if cur == "":
		grid.select(i)
	for id in MiniParts.for_slot(pack, slot, str(recipe.body), filter_tag, search, recipe.get("parts", {})):      # (hat fitting 2026-12-17: not a hat that cannot fit these ears)
		i = grid.add_item(str(pack.parts[id].get("name", id)), MiniParts.thumb(pack, dir, id, str(recipe.body)))
		grid.set_item_tooltip(i, str(pack.parts[id].get("tags", "")))
		_grid_ids.append(id)
		if id == cur:
			grid.select(i)


## Bakes the figure and stores it as a "My minis" mini with its recipe. `use` also picks it.
func _save(use: bool) -> String:
	# A caller can edit a nested part directly between UI events (colours are shown live, see colours_changed).
	if is_inside_tree() and (recipe.body != _preview_recipe.get("body") or recipe.parts != _preview_recipe.get("parts")):
		_changed("")
	if model == null:
		return ""
	var nm := title.strip_edges() if title.strip_edges() != "" else MiniParts.auto_name(pack, recipe)
	# The ordinary bake, the same as before the Colour tab: the preview's colours were set live on its own bake.
	var t0 := Time.get_ticks_msec()
	var baked := MiniAssembler.bake_recipe(pack, dir, recipe, SHADE)
	save_ms = Time.get_ticks_msec() - t0
	var res := MiniParts.save_baked(pack, recipe, nm, baked)
	if res.has("error"):
		note.text = str(res.error)
		note.visible = true
		return ""
	last_id = str(res.id)
	note.text = "Saved to My minis as “%s”." % nm
	note.visible = true
	if use:
		made.emit(last_id)
	return last_id


# ---------------------------------------------------------------- the turning preview (MiniPreview)

func _preview_input(ev: InputEvent) -> void:
	preview._preview_input(ev)


func turn_by(a: float) -> void:
	preview.turn_by(a)


func zoom_by(f: float) -> void:
	preview.zoom_by(f)


func set_spin(on: bool) -> void:
	preview.set_spin(on)


func reset_view() -> void:
	preview.reset_view()


func _aim() -> void:
	if preview:
		preview._aim()


## (the preview turns itself; this is here for callers that step it by hand)
func _process(delta: float) -> void:
	if preview:
		preview._process(delta)


# ---------------------------------------------------------------- clicking the figure (Colour tab)

## The colour key under a point of the preview, or [] for none: the figure is drawn once more, off
## screen, with each key in its own flat colour (a copy on its own layer that follows the same skeleton).
func key_at(pos: Vector2) -> Array:
	var keys := paint_keys()
	var mi := MiniColours.figure_mesh(model, _baked_preview.get("stats", {}).get("paint", {}))
	if mi == null or keys.is_empty() or not is_inside_tree():
		return []
	var vp := preview_box.get_child(0) as SubViewport
	if _pick_vp == null:
		_pick_vp = SubViewport.new()
		_pick_vp.name = "PickView"
		_pick_vp.transparent_bg = true
		_pick_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(_pick_vp)
		_pick_vp.world_3d = vp.find_world_3d()
		_pick_cam = Camera3D.new()
		_pick_cam.cull_mask = PICK_LAYER
		_pick_vp.add_child(_pick_cam)
	var copy := mi.get_parent().get_node_or_null("PickCopy") as MeshInstance3D
	if copy == null:
		copy = MeshInstance3D.new()
		copy.name = "PickCopy"
		copy.set_meta("pick", true)
		copy.layers = PICK_LAYER
		copy.transform = mi.transform
		copy.skin = mi.skin
		mi.get_parent().add_child(copy)
		copy.skeleton = copy.get_path_to(mi.get_node(mi.skeleton)) if mi.skeleton != NodePath() and mi.get_node_or_null(mi.skeleton) else NodePath()
		copy.mesh = MiniColours.key_mesh(mi.mesh as ArrayMesh, _baked_preview.stats.paint)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.vertex_color_use_as_albedo = true
		copy.material_override = m
	_pick_vp.size = vp.size
	_pick_cam.fov = cam.fov
	_pick_cam.transform = cam.transform
	_pick_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var img := _pick_vp.get_texture().get_image()
	var p := Vector2i((pos * Vector2(vp.size) / preview_box.size).floor())
	if img == null or not Rect2i(Vector2i.ZERO, img.get_size()).has_point(p):
		return []
	var k := MiniColours.key_of_pixel(img.get_pixelv(p))
	return keys[k] if k >= 0 and k < keys.size() else []


func pick_at(pos: Vector2) -> void:
	var k := await key_at(pos)
	if not k.is_empty() and str(k[1]) != "":
		colour_panel.pick_area(str(k[0]), str(k[1]))
	picks_done += 1
