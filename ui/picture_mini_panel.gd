class_name PictureMiniPanel
extends VBoxContainer
## "Make a mini from a picture" (DESIGN.txt "TOKEN MINIS FROM A PICTURE"), shown inside the mini
## picker (so the table, the creator and the Sheet Maker all have it).
## Pick a picture -> choose how (standee / 3D on this PC / 3D from a PC at the table / 3D online with
## your own key) and the body (static / rigged person / rigged animal) -> Make -> preview (turn it,
## try its moves) -> Save. Emits made(id) with the new "user:<hash>" mini, or closed().

signal made(id: String)
signal closed

## Set by the table while online on a device that can't run meshforge: func(png: PackedByteArray,
## done: Callable) asks a PC at the table to make the model; done receives {"bytes"} or {"why"}.
static var remote_forge: Callable

const ROUTES := ["standee", "forge", "remote", "tripo", "meshy", "sorceress"]
const BODIES := ["static", "biped", "quad"]

var src_img: Image
var pic: Image             # cut out (at most PictureMini.MAX_SIDE)
var pic_hi: Image          # the same cut-out up to SERVICE_SIDE, for the online services
var route := "standee"
var body := "static"
var title := ""
var raw: PackedByteArray   # the model as it came (before turning / rigging)
var yaw := 0.0
var final_scene: Node3D
var job: ModelJob

var pick_btn: Button
var thumb: TextureRect
var name_edit: LineEdit
var route_opt: OptionButton
var body_opt: OptionButton
var key_row: HBoxContainer
var sorc_opt: OptionButton    # which of Sorceress' 3D makers (one can be down)
var key_edit: LineEdit
var note: Label
var make_btn: Button
var cancel_btn: Button
var bar: ProgressBar
var status: Label
var pv_root: Node3D
var preview: TokenMini
var after_row: HFlowContainer
var _routes_shown: Array = []


func _init() -> void:
	add_theme_constant_override("separation", 6)
	var top := HBoxContainer.new()
	add_child(top)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 300
	left.add_theme_constant_override("separation", 6)
	top.add_child(left)
	var pr := HBoxContainer.new()
	left.add_child(pr)
	pick_btn = Button.new()
	pick_btn.text = "Choose picture…"
	pick_btn.tooltip_text = "A picture of the character: whole body, facing you, on a plain background works best. PNG with transparency is used as is."
	pick_btn.pressed.connect(_pick_dialog)
	pr.add_child(pick_btn)
	thumb = TextureRect.new()
	thumb.custom_minimum_size = Vector2(64, 64)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pr.add_child(thumb)
	name_edit = LineEdit.new()
	name_edit.placeholder_text = "Name of the mini"
	name_edit.text_changed.connect(func(t): title = t)
	left.add_child(name_edit)
	left.add_child(_label("Make it as"))
	route_opt = OptionButton.new()
	route_opt.fit_to_longest_item = false
	route_opt.item_selected.connect(func(i):
		route = str(_routes_shown[i])
		_update())
	left.add_child(route_opt)
	key_row = HBoxContainer.new()
	left.add_child(key_row)
	key_edit = LineEdit.new()
	key_edit.secret = true
	key_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	key_edit.placeholder_text = "Your API key"
	key_edit.text_changed.connect(func(t): _save_key(t))
	key_row.add_child(key_edit)
	sorc_opt = OptionButton.new()
	sorc_opt.fit_to_longest_item = false
	sorc_opt.tooltip_text = "Sorceress' 3D maker. If one won't start, try another."
	for m in ModelJob.SORCERESS_MODELS:
		sorc_opt.add_item("%s (%d credits)" % [m.label, m.credits])
	sorc_opt.item_selected.connect(func(i):
		var se := _session()
		if se:
			se.settings["sorceress_model"] = ModelJob.SORCERESS_MODELS[i].id
			se.save_settings()
		_update())
	left.add_child(sorc_opt)
	left.add_child(_label("Body"))
	body_opt = OptionButton.new()
	body_opt.fit_to_longest_item = false
	body_opt.add_item("Static (simple moves)")
	body_opt.add_item("Rigged person (walks, swings, falls)")
	body_opt.add_item("Rigged animal, four legs")
	body_opt.item_selected.connect(func(i):
		body = str(BODIES[i])
		if raw.size() > 0:
			if body == "quad":
				_guess_yaw()
			_build_final())
	left.add_child(body_opt)
	note = Label.new()
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size.x = 300
	left.add_child(note)
	var mr := HBoxContainer.new()
	left.add_child(mr)
	make_btn = Button.new()
	make_btn.text = "Make"
	make_btn.pressed.connect(_make)
	mr.add_child(make_btn)
	cancel_btn = Button.new()
	cancel_btn.text = "Stop"
	cancel_btn.visible = false
	cancel_btn.pressed.connect(_stop)
	mr.add_child(cancel_btn)
	bar = ProgressBar.new()
	bar.visible = false
	bar.custom_minimum_size.x = 280
	left.add_child(bar)
	status = Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size.x = 300
	left.add_child(status)

	var right := VBoxContainer.new()
	top.add_child(right)
	var pv := SubViewportContainer.new()
	pv.custom_minimum_size = Vector2(280, 320)
	pv.stretch = true
	right.add_child(pv)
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
	pv_root = Node3D.new()
	vp.add_child(pv_root)
	after_row = HFlowContainer.new()
	after_row.custom_minimum_size.x = 280
	right.add_child(after_row)
	var turn := Button.new()
	turn.text = "Turn"
	turn.tooltip_text = "Turn the model a quarter so it faces forward (the way it walks)."
	turn.pressed.connect(func():
		yaw = fmod(yaw + 90.0, 360.0)
		_build_final())
	after_row.add_child(turn)
	for m in [["Walk", "walk"], ["Attack", "attack"], ["Hit", "hit"], ["Down", "down"]]:
		var b := Button.new()
		b.text = m[0]
		var role: String = m[1]
		b.pressed.connect(func(): _try(role))
		after_row.add_child(b)
	after_row.visible = false

	var bottom := HBoxContainer.new()
	add_child(bottom)
	var save := Button.new()
	save.text = "Save mini"
	save.pressed.connect(_save)
	bottom.add_child(save)
	var back := Button.new()
	back.text = "Back"
	back.pressed.connect(func():
		_stop()
		closed.emit())
	bottom.add_child(back)
	_fill_routes()
	_update()


## The Session autoload (looked up, not named: this script may compile before autoloads exist).
func _session() -> Node:
	return get_node_or_null("/root/Session")


func _keys() -> Dictionary:
	var se := _session()
	return se.settings.get("model_keys", {}) if se else {}


func _label(t: String) -> Label:
	var l := Label.new()
	l.text = t
	return l


func _fill_routes() -> void:
	route_opt.clear()
	_routes_shown.clear()
	var names := {
		"standee": "Standee (flat picture on a base, instant)",
		"forge": "3D on this PC (free, about 20 s)",
		"remote": "3D made by a PC at the table (free)",
		"tripo": "3D online: Tripo (your key)",
		"meshy": "3D online: Meshy (your key)",
		"sorceress": "3D online: Sorceress (your key)",
	}
	for r in ROUTES:
		if r == "forge" and not ModelJob.forge_supported():
			continue
		if r == "remote" and (ModelJob.forge_supported() or not remote_forge.is_valid()):
			continue
		route_opt.add_item(names[r])
		_routes_shown.append(r)
	route = str(_routes_shown[0])


func _update() -> void:
	var online: bool = route in ModelJob.SERVICES
	key_row.visible = online
	sorc_opt.visible = route == "sorceress"
	if route == "sorceress":
		sorc_opt.select(_sorc_index())
	body_opt.disabled = route == "standee"
	if route == "standee":
		body_opt.select(0)
		body = "static"
	var t := ""
	match route:
		"standee":
			t = "The picture, cut out, as a flat figure on a base. Works everywhere."
		"forge":
			t = "Made on this PC, nothing sent anywhere."
			if not ModelJob.forge_installed():
				t += " The first time, the 3D maker (%d MB) is downloaded." % ModelJob.FORGE_MB
		"remote":
			t = "A PC at the table makes it and sends it back."
		_:
			var s: Dictionary = ModelJob.SERVICES[route]
			key_edit.text = str(_keys().get(route, ""))
			var price: String = s.price
			if route == "sorceress":
				var m: Dictionary = ModelJob.SORCERESS_MODELS[_sorc_index()]
				price = "%d credits with %s, only when it's made" % [m.credits, m.label]
			t = "Sent to %s with your own key (get one at %s). It costs your account %s. The key stays on this device." % [s.name, s.site, price]
	if body == "biped" and route != "standee":
		t += " Rigged person: use a full-body picture facing you in a T-pose or A-pose (arms held out from the body, empty hands). The rig brings the arms down to the sides for standing and walking. Arms already against the body or holding things come out messy."
	elif body == "quad" and route != "standee":
		t += " Rigged animal: works best for an animal seen from the side, standing on all four legs."
	note.text = t
	make_btn.disabled = src_img == null


func _sorc_index() -> int:
	var se := _session()
	var want := str(se.settings.get("sorceress_model", "")) if se else ""
	for i in ModelJob.SORCERESS_MODELS.size():
		if ModelJob.SORCERESS_MODELS[i].id == want:
			return i
	return 0


func _save_key(k: String) -> void:
	var se := _session()
	if se == null:
		return
	var keys := _keys()
	if k.strip_edges() == "":
		keys.erase(route)
	else:
		keys[route] = k.strip_edges()
	se.settings["model_keys"] = keys
	se.save_settings()


func _pick_dialog() -> void:
	var fd := FileDialog.new()
	fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; Pictures"])
	fd.use_native_dialog = true
	add_child(fd)
	# deferred: the native dialog may answer from its own thread; touch the scene only on the main one
	fd.file_selected.connect(func(p):
		load_picture.call_deferred(p)
		fd.queue_free.call_deferred())
	fd.canceled.connect(func(): fd.queue_free.call_deferred())
	fd.popup_centered_ratio(0.6)


## Loads and cuts out a picture (also used by tests).
func load_picture(path: String) -> bool:
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		status.text = "That picture couldn't be opened."
		return false
	src_img = img
	pic_hi = PictureMini.cutout(img, PictureMini.SERVICE_SIDE)
	pic = pic_hi.duplicate() as Image
	var big := maxi(pic.get_width(), pic.get_height())
	if big > PictureMini.MAX_SIDE:
		var k := float(PictureMini.MAX_SIDE) / big
		pic.resize(maxi(1, int(pic.get_width() * k)), maxi(1, int(pic.get_height() * k)), Image.INTERPOLATE_LANCZOS)
	thumb.texture = ImageTexture.create_from_image(pic)
	if name_edit.text == "":
		name_edit.text = path.get_file().get_basename().replace("_", " ").replace("-", " ").capitalize()
		title = name_edit.text
	status.text = ""
	_update()
	return true


func _busy(on: bool) -> void:
	make_btn.disabled = on or src_img == null
	cancel_btn.visible = on
	bar.visible = on
	pick_btn.disabled = on
	route_opt.disabled = on
	sorc_opt.disabled = on


func _make() -> void:
	if pic == null:
		return
	raw = PackedByteArray()
	status.text = ""
	if route == "standee":
		var sc := PictureMini.standee_scene(pic)
		raw = PictureMini.scene_to_glb(sc)
		sc.free()
		yaw = 0.0
		_build_final()
		return
	if route == "remote":
		_busy(true)
		bar.indeterminate = true
		status.text = "Asking a PC at the table to make it..."
		remote_forge.call(pic.save_png_to_buffer(), func(r: Dictionary): _job_done(r))
		return
	if route in ModelJob.SERVICES and key_edit.text.strip_edges() == "":
		status.text = "Paste your %s key first." % ModelJob.SERVICES[route].name
		return
	_busy(true)
	job = ModelJob.new()
	add_child(job)
	job.progress.connect(_on_progress)
	if route == "forge" and not ModelJob.forge_installed():
		job.start_install()
		var r: Dictionary = await job.finished
		job.queue_free()
		job = null
		if r.has("why"):
			_job_done(r)
			return
		_update()
		job = ModelJob.new()
		add_child(job)
		job.progress.connect(_on_progress)
	job.finished.connect(func(r): _job_done(r), CONNECT_ONE_SHOT)
	match route:
		"forge": job.start_forge(pic)
		"tripo": job.start_tripo(pic_hi, key_edit.text.strip_edges())
		"meshy": job.start_meshy(pic_hi, key_edit.text.strip_edges())
		"sorceress": job.start_sorceress(pic_hi, key_edit.text.strip_edges(), ModelJob.SORCERESS_MODELS[_sorc_index()].id)


func _on_progress(text: String, frac: float) -> void:
	status.text = text
	bar.indeterminate = frac < 0.0
	if frac >= 0.0:
		bar.value = frac * 100.0


func _job_done(r: Dictionary) -> void:
	_busy(false)
	if job:
		job.queue_free()
		job = null
	if r.has("why"):
		status.text = str(r.why)
		return
	raw = r.get("bytes", PackedByteArray())
	yaw = 0.0
	if body == "quad":
		_guess_yaw()
	status.text = "Done. Turn it if it doesn't face forward, try its moves, then Save."
	_build_final()


func _stop() -> void:
	if job:
		job.cancel()
		job.queue_free()
		job = null
	_busy(false)


func _guess_yaw() -> void:
	var m := PictureMini.glb_to_scene(raw)
	if m:
		yaw = AutoRig.orient_quad(m)
		m.free()


## The model as it will be saved: turned, and rigged if asked.
func _build_final() -> void:
	if final_scene:
		final_scene.free()
		final_scene = null
	var m := PictureMini.glb_to_scene(raw)
	if m == null:
		status.text = "The model couldn't be read."
		return
	if body != "static" and route != "standee":
		var rigged := AutoRig.rig(m, body, yaw)
		m.free()
		if rigged == null:
			status.text = "Couldn't rig it; saved as static instead."
			body = "static"
			body_opt.select(0)
			m = PictureMini.glb_to_scene(raw)
			final_scene = AutoRig.turned(m, yaw)
		else:
			final_scene = rigged
	else:
		final_scene = AutoRig.turned(m, yaw)
	_show_preview()


func _show_preview() -> void:
	if preview:
		preview.queue_free()
		preview = null
	# preview a copy made from the saved bytes, so what you see is what the table will load
	var bytes := PictureMini.scene_to_glb(final_scene)
	var view := PictureMini.glb_to_scene(bytes)
	if view == null:
		return
	preview = TokenMini.new()
	pv_root.add_child(preview)
	preview.setup(view, 1, 0.08, {})
	after_row.visible = true


func _try(role: String) -> void:
	if preview == null:
		return
	match role:
		"walk": preview.set_moving(not preview.moving)
		"attack": preview.attack()
		"hit": preview.hit()
		"down": preview.set_down(not preview.down)


func _save() -> void:
	if final_scene == null:
		status.text = "Make the mini first."
		return
	var bytes := PictureMini.scene_to_glb(final_scene)
	var kind := route if body == "static" else "%s-%s" % [route, body]
	var r := PictureMini.store(bytes, title.strip_edges() if title.strip_edges() != "" else "My mini", kind)
	if r.has("why"):
		status.text = str(r.why)
		return
	made.emit(str(r.id))


func _process(delta: float) -> void:
	if preview:
		preview.rotation.y += delta * 0.5


func _exit_tree() -> void:
	if final_scene:
		final_scene.free()
		final_scene = null
