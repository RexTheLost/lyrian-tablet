extends SceneTree
## Make a mini from a picture (PictureMiniPanel inside the mini picker): a standee, and - when the
## 3D maker is installed (saves/tools/meshforge or LT_MESHFORGE_DIR) - a rigged person and a rigged
## animal made on this PC. Screenshots of each preview; the made minis are deleted afterwards.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_picture_mini.gd -- <out_dir>

var fails := 0
var out_dir := "D:/AI/scratch/tmp/caps/picture_mini"


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])


func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	var a := OS.get_cmdline_user_args()
	if a.size() > 0:
		out_dir = a[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _route(panel: PictureMiniPanel, r: String) -> void:
	var i := panel._routes_shown.find(r)
	panel.route_opt.select(i)
	panel.route_opt.item_selected.emit(i)


func _body(panel: PictureMiniPanel, b: String) -> void:
	var i := PictureMiniPanel.BODIES.find(b)
	panel.body_opt.select(i)
	panel.body_opt.item_selected.emit(i)


## Makes one mini with the panel; returns the saved id ("" on failure).
func _make(t: Node, pic: String, route: String, body: String, label: String) -> String:
	t.pick_mini(t.state.tokens[0])
	await frames(3)
	var pk: MiniPicker = t.modal.find_children("*", "MiniPicker", true, false)[0]
	var panel := pk.open_picture_panel()
	await frames(2)
	ok(panel.get_window() == root, "%s: maker is in the main window (picture dialog can't close it)" % label)
	ok(panel.load_picture(ProjectSettings.globalize_path("res://tests/pictures/%s.jpg" % pic)), "%s: picture loaded and cut out" % label)
	_route(panel, route)
	_body(panel, body)
	panel._make()
	var t0 := Time.get_ticks_msec()
	while panel.preview == null and Time.get_ticks_msec() - t0 < 180000:
		await frames(5)
	ok(panel.preview != null, "%s: made in %.1f s (%s)" % [label, (Time.get_ticks_msec() - t0) / 1000.0, panel.status.text])
	await frames(20)
	await shot(label + "_preview")
	if body != "static":
		ok(panel.preview != null and panel.preview.anim != null and panel.preview.clips.has("walk") and panel.preview.clips.has("down"), "%s: rigged with walk and down clips %s" % [label, panel.preview.clips if panel.preview else {}])
		panel._try("walk")
		await frames(25)
		await shot(label + "_walk")
		panel._try("walk")
		panel._try("attack")
		await frames(18)
		await shot(label + "_attack")
	panel._save()
	await frames(3)
	var id := pk.current
	ok(id.begins_with("user:") and UserMinis.has(UserMinis.hash_of(id)), "%s: saved as a mini (%s)" % [label, id])
	var size := FileAccess.get_file_as_bytes(UserMinis.path(UserMinis.hash_of(id))).size() if id.begins_with("user:") else 0
	ok(size > 0 and size < UserMinis.MAX_BYTES, "%s: file %d KB fits the 10 MB limit" % [label, size / 1024])
	pk.picked.emit(id)
	await frames(10)
	ok(str(t.state.tokens[0].get("mini", "")) == id, "%s: the token uses it" % label)
	await shot(label + "_table")
	return id


func _run() -> void:
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(4)
	t.add_monster("acolyte", "party")
	await frames(3)
	ok(not t.state.tokens.is_empty(), "a token to dress")
	var made := []
	made.append(await _make(t, "ranger", "standee", "static", "standee"))
	if ModelJob.forge_installed():
		made.append(await _make(t, "ranger", "forge", "biped", "forge_person"))
		made.append(await _make(t, "wolf", "forge", "quad", "forge_animal"))
	else:
		print("SKIP  3D maker not installed: no offline 3D runs")
	# a phone's request reaches a PC at the table (here: the GM's own PC, no relay needed)
	if ModelJob.forge_installed():
		var net = load("res://ui/table/table_net.gd").new(t)
		net.role = "host"
		t.add_child(net)
		var res := []
		var png := PictureMini.cutout(Image.load_from_file(ProjectSettings.globalize_path("res://tests/pictures/ranger.jpg"))).save_png_to_buffer()
		net.request_forge(png, func(r): res.append(r))
		var t0 := Time.get_ticks_msec()
		while res.is_empty() and Time.get_ticks_msec() - t0 < 180000:
			await frames(5)
		ok(not res.is_empty() and (res[0] as Dictionary).get("bytes", PackedByteArray()).size() > 1000, "a request from the table comes back as a model (%s)" % (str(res[0].get("why", "ok")) if not res.is_empty() else "timeout"))
		net.queue_free()
	for id in made:
		if str(id).begins_with("user:"):
			UserMinis.delete(id)
	print("picture mini capture: %d failed" % fails)
	quit()
