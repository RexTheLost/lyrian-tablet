class_name MiniPicker
extends VBoxContainer
## Choose a 3D mini: a group filter and search, the list, and a turning live preview that cycles
## through the mini's animations (idle, walk, attack, hit). "Automatic" = match the race / type.
## Used by the table (a token's Mini... button) and the character creator.

signal picked(id: String)      # "" = automatic

static var _catalog: Array = []

var current := ""
var group := "All"
var search := ""
var list: ItemList
var preview_root: Node3D
var preview: TokenMini
var label: Label
var _t := 0.0
var _role_i := 0
var user_box: VBoxContainer      # rename / animations / delete for one of your own minis
var shown_id := ""


static func catalog() -> Array:
	if _catalog.is_empty():
		var j = JSON.parse_string(FileAccess.get_file_as_string("res://data/minis.json"))
		_catalog = j if j is Array else []
	return _catalog


static func info(id: String) -> Dictionary:
	if id.begins_with("user:"):
		return UserMinis.info(id)
	for p in catalog():
		if str(p.id) == id:
			return p
	return {}


static func groups() -> Array:
	var out := ["All", "My minis"]
	for p in catalog():
		if not out.has(str(p.group)):
			out.append(str(p.group))
	return out


func _init(cur := "") -> void:
	current = cur
	add_theme_constant_override("separation", 6)
	var top := HBoxContainer.new()
	add_child(top)
	var go := OptionButton.new()
	var gs := groups()
	for i in gs.size():
		go.add_item(str(gs[i]))
	go.item_selected.connect(func(i):
		group = str(gs[i])
		_fill())
	top.add_child(go)
	var se := LineEdit.new()
	se.placeholder_text = "Search minis"
	se.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	se.clear_button_enabled = true
	se.text_changed.connect(func(t):
		search = t
		_fill())
	top.add_child(se)
	var mid := HBoxContainer.new()
	add_child(mid)
	list = ItemList.new()
	list.custom_minimum_size = Vector2(260, 320)
	list.item_selected.connect(func(i): _show(str(list.get_item_metadata(i))))
	list.item_activated.connect(func(i): picked.emit(str(list.get_item_metadata(i))))
	mid.add_child(list)
	var pv := SubViewportContainer.new()
	pv.custom_minimum_size = Vector2(280, 320)
	pv.stretch = true
	mid.add_child(pv)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.size = Vector2i(280, 320)
	pv.add_child(vp)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.12, 0.13, 0.17)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.75, 0.75, 0.8)
	env.environment = e
	vp.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 30, 0)
	vp.add_child(sun)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 0.75, 2.1)
	cam.rotation_degrees.x = -12
	cam.fov = 40
	vp.add_child(cam)
	var base := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.42
	cyl.bottom_radius = 0.44
	cyl.height = 0.08
	base.mesh = cyl
	base.position.y = 0.04
	vp.add_child(base)
	preview_root = Node3D.new()
	vp.add_child(preview_root)
	label = Label.new()
	add_child(label)
	user_box = VBoxContainer.new()
	add_child(user_box)
	var row := HBoxContainer.new()
	add_child(row)
	var imp := Button.new()
	imp.text = "Import .glb…"
	imp.tooltip_text = "Your own mini: a .glb or .gltf (up to 10 MB). Online it's sent to the other players. Leave any base off the model: the table gives it one, and a fallen mini without a death animation tips over, base and all."
	imp.pressed.connect(_import_dialog)
	row.add_child(imp)
	var fp := Button.new()
	fp.text = "From picture…"
	fp.tooltip_text = "Make a mini from a picture: a standee, or a 3D model (on this PC or online with your own key), static or rigged."
	fp.pressed.connect(open_picture_panel)
	row.add_child(fp)
	var bp := Button.new()        # PROTOTYPE HOOK 1 of 2: the parts builder
	bp.name = "BuildFromParts"
	bp.text = "Build from parts…"
	bp.tooltip_text = "Pick a body, outfit, hair and gear, then colour it"
	bp.pressed.connect(open_workshop_panel)
	row.add_child(bp)
	var auto := Button.new()
	auto.text = "Automatic (match race / type)"
	auto.pressed.connect(func(): picked.emit(""))
	row.add_child(auto)
	var use := Button.new()
	use.text = "Use this mini"
	use.pressed.connect(func():
		var sel := list.get_selected_items()
		picked.emit(str(list.get_item_metadata(sel[0])) if not sel.is_empty() else current))
	row.add_child(use)
	_fill()


## Swaps the picker for the "make from a picture" panel; back again when it's done or closed.
func open_picture_panel() -> PictureMiniPanel:
	var hidden := []
	for c in get_children():
		if c is Control and (c as Control).visible:
			(c as Control).visible = false
			hidden.append(c)
	var panel := PictureMiniPanel.new()
	add_child(panel)
	var restore := func():
		panel.queue_free()
		for c in hidden:
			if is_instance_valid(c):
				c.visible = true
	panel.closed.connect(restore)
	panel.made.connect(func(id: String):
		restore.call()
		current = id
		group = "All"
		search = ""
		_fill())
	return panel


## PROTOTYPE HOOK 2 of 2: swaps the picker for the parts builder (the same way as the picture
## panel); a mini that was built from parts opens with its parts already chosen.
func open_workshop_panel() -> MiniWorkshop:
	var hidden := []
	for c in get_children():
		if c is Control and (c as Control).visible:
			(c as Control).visible = false
			hidden.append(c)
	var panel := MiniWorkshop.new(MiniWorkshop.recipe_of(shown_id))
	add_child(panel)
	# The overlay sized its scroll box for the picker; the builder is bigger, so grow it while open.
	var scroll := get_parent() as ScrollContainer
	var was := scroll.custom_minimum_size if scroll else Vector2.ZERO
	if scroll:
		var room := get_viewport_rect().size * 0.92 - Vector2(24, 24)
		var want := panel.get_combined_minimum_size() + Vector2(16, 8)
		scroll.custom_minimum_size = Vector2(minf(want.x, room.x), minf(want.y, room.y))
	var restore := func():
		panel.queue_free()
		if scroll and is_instance_valid(scroll):
			scroll.custom_minimum_size = was
		for c in hidden:
			if is_instance_valid(c):
				c.visible = true
	panel.closed.connect(restore)
	panel.made.connect(func(id: String):
		restore.call()
		current = id
		group = "All"
		search = ""
		_fill())
	return panel


func _fill() -> void:
	list.clear()
	var words := search.to_lower().strip_edges().split(" ", false)
	for p in UserMinis.list() + catalog():
		if group != "All" and str(p.group) != group:
			continue
		var hay := ("%s %s %s" % [p.name, p.group, p.get("tags", "")]).to_lower()
		var ok := true
		for w in words:
			if not hay.contains(w):
				ok = false
		if not ok:
			continue
		var i := list.add_item(str(p.name))
		list.set_item_metadata(i, str(p.id))
		list.set_item_tooltip(i, str(p.group))
		if str(p.id) == current:
			list.select(i)
	var sel := list.get_selected_items()
	if not sel.is_empty():
		_show(str(list.get_item_metadata(sel[0])))
	elif list.item_count > 0:
		list.select(0)
		_show(str(list.get_item_metadata(0)))
	else:
		_show("")      # nothing matches: no old preview left standing
		label.text = "No minis match that search."


func _show(id: String) -> void:
	if preview:
		preview.queue_free()
		preview = null
	shown_id = id
	var inf := info(id)
	label.text = "%s — %s" % [inf.get("name", "?"), inf.get("group", "")] if not inf.is_empty() else ""
	if inf.is_empty():
		_user_tools(id)
		return
	var model: Node3D = null
	if id.begins_with("user:"):
		model = UserMinis.instantiate(id)
	else:
		var ps: PackedScene = load(str(inf.file))
		model = ps.instantiate() if ps else null
	if model == null:
		_user_tools(id)
		return
	preview = TokenMini.new()
	preview_root.add_child(preview)
	preview.setup(model, 1, 0.08, inf.get("anims", {}))
	_user_tools(id)
	_t = 0.0
	_role_i = 0


## Your own mini: its name, which of its animations plays for each role, and Delete.
func _user_tools(id: String) -> void:
	for c in user_box.get_children():
		c.queue_free()
	if not id.begins_with("user:"):
		return
	var h := UserMinis.hash_of(id)
	var m := UserMinis.meta(h)
	var nr := HBoxContainer.new()
	user_box.add_child(nr)
	var nl := Label.new()
	nl.text = "Name"
	nr.add_child(nl)
	var ne := LineEdit.new()
	ne.text = str(m.get("name", ""))
	ne.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ne.text_submitted.connect(func(t):
		m.name = t
		UserMinis.save_meta(h, m)
		_fill())
	ne.focus_exited.connect(func():
		if ne.text != str(m.get("name", "")):
			m.name = ne.text
			UserMinis.save_meta(h, m))
	nr.add_child(ne)
	var del := Button.new()
	del.text = "Delete"
	del.pressed.connect(func():
		UserMinis.delete(id)
		_fill())
	nr.add_child(del)
	var names := UserMinis.animations(id)
	if names.is_empty():
		var nb := Label.new()
		nb.text = "No animations in this file: it moves with simple motions."
		user_box.add_child(nb)
		return
	var g := GridContainer.new()
	g.columns = 5
	user_box.add_child(g)
	var cur: Dictionary = preview.clips if preview else {}
	var anims: Dictionary = m.get("anims", {})
	for role in ["idle", "walk", "attack", "hit", "down"]:
		var vb := VBoxContainer.new()
		g.add_child(vb)
		var rl := Label.new()
		rl.text = role.capitalize()
		vb.add_child(rl)
		var ob := OptionButton.new()
		ob.add_item("(simple motion)")
		ob.fit_to_longest_item = false
		ob.custom_minimum_size.x = 100
		var want := str(anims.get(role, cur.get(role, "")))
		for i in names.size():
			ob.add_item(str(names[i]).get_slice("|", str(names[i]).get_slice_count("|") - 1))
			if str(names[i]) == want:
				ob.select(i + 1)
		var rr: String = role
		ob.item_selected.connect(func(i):
			var a: Dictionary = m.get("anims", {})
			if i == 0:
				a[rr] = "-"
			else:
				a[rr] = str(names[i - 1])
			m.anims = a
			UserMinis.save_meta(h, m)
			_show(id))
		vb.add_child(ob)


func _import_dialog() -> void:
	var fd := FileDialog.new()
	fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.filters = PackedStringArray(["*.glb, *.gltf ; 3D models"])
	fd.use_native_dialog = true
	add_child(fd)
	fd.file_selected.connect(func(p):
		import_path(p)
		fd.queue_free())
	fd.canceled.connect(func(): fd.queue_free())
	fd.popup_centered_ratio(0.6)


## Imports a file and selects it (its animations matched; change them below if they're wrong).
func import_path(p: String) -> String:
	var r := UserMinis.import_file(p)
	if r.has("why"):
		label.text = str(r.why)
		return ""
	current = str(r.id)
	group = "All"
	search = ""
	_fill()
	return current


func _process(delta: float) -> void:
	if preview == null:
		return
	preview.rotation.y += delta * 0.6
	_t += delta
	if _t > 2.2:
		_t = 0.0
		_role_i = (_role_i + 1) % 4
		match _role_i:
			0: preview.set_moving(false)
			1: preview.set_moving(true)
			2:
				preview.set_moving(false)
				preview.attack()
			3: preview.hit()
