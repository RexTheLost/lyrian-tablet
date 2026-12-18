extends SceneTree
## PRIVATE BUILD 2026-12-17 (builder pieces; Claude Opus). Every hat the automatic mini can pick on every hair it can
## pick, head and shoulders from the front: a sheet to judge by eye which hat sits badly on which hair (over the
## eyes, floating). usage: check.py feature <label> shot_hat_check <out_dir> <pack> --no-update-check

var out := ""
var dir := ""
var pack := {}
var passed := 0
var failed := 0


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	out = a[0]
	dir = a[1]
	DisplayServer.window_set_size(Vector2i(1600, 900))
	root.size = Vector2i(1600, 900)
	DirAccess.make_dir_recursive_absolute(out)
	pack = MiniAssembler.load_pack(dir)
	create_timer(600.0).timeout.connect(func():
		print("FAIL: timed out")
		quit(1))
	_go.call_deferred()


func _go() -> void:
	await process_frame
	var t := MiniAuto.table()
	var hats := ["", "headgear/circlet", "headgear/goggles", "headgear/headband", "headgear/travel-hat", "headgear/wizard-hat", "headgear/open-helmet"]
	var rows := []
	for h in t.hair.f:
		rows.append(["std_f", str(h), {}])
	for h in t.hair.m:
		rows.append(["std_m", str(h), {}])
	rows.append(["std_f", "hair/hair-ponytail", {"ears": "ears/ear-fox"}])
	var host := Control.new()
	root.add_child(host)
	var pv := MiniPreview.new(true, Vector2(200, 200), false)
	host.add_child(pv)
	var cells := []
	for r in rows:
		for hat in hats:
			var parts := {"outfit": "outfit/fighter"}
			var hp: Dictionary = pack.parts.get(r[1], {})
			parts[str(hp.get("slot", "hair"))] = r[1]
			parts.merge(r[2])
			if hat != "":
				parts["headgear"] = hat
			var rec := MiniAssembler.resolve(pack, {"v": 1, "body": r[0], "parts": parts, "colours": {"cloth2": "#a33a2f", "hair": "#6b4430"}, "paint": "defaults"})
			var b := MiniAssembler.bake_recipe(pack, dir, rec, MiniWorkshop.SHADE)
			pv.show_model(PictureMini.glb_to_scene(b.bytes), MiniParts.animation_roles(pack, rec, b))
			pv.set_spin(false)
			pv.yaw = 0.25
			pv.zoom = 0.3
			pv._aim()
			for i in 12:
				await process_frame
			await RenderingServer.frame_post_draw
			var img := root.get_texture().get_image().get_region(Rect2i(pv.preview_box.get_global_rect()))
			var lost := []
			for s in parts:
				if not (rec.parts as Dictionary).has(s):
					lost.append(str(parts[s]).get_file())
			img.save_png(out.path_join("hat_%02d.png" % cells.size()))
			cells.append([img, "%s\n%s%s" % [str(r[1]).get_file() + (" +fox ears" if not r[2].is_empty() else ""), hat.get_file() if hat != "" else "no hat", (" (drops " + ", ".join(lost) + ")") if not lost.is_empty() else ""]])
	host.queue_free()
	var names := []
	for c in cells:
		names.append(str(c[1]).replace("\n", " / "))
	var f := FileAccess.open(out.path_join("hat_names.txt"), FileAccess.WRITE)
	f.store_string("\n".join(names))
	f.close()
	print("%d passed, %d failed" % [passed, failed])
	quit(0)


func _sheet(name: String, items: Array, cols: int) -> void:
	var layer := ColorRect.new()
	layer.color = Color("2a1d12")
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(layer)
	var g := GridContainer.new()
	g.columns = cols
	layer.add_child(g)
	var rows := ceili(items.size() / float(cols))
	var cell := mini(int(900.0 / rows) - 22, int(1600.0 / cols) - 6)
	root.size = Vector2i(cols * (cell + 6), rows * (cell + 26))
	DisplayServer.window_set_size(root.size)
	for it in items:
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 0)
		g.add_child(box)
		var tr := TextureRect.new()
		tr.texture = ImageTexture.create_from_image(it[0])
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.custom_minimum_size = Vector2(cell, cell)
		box.add_child(tr)
		var l := Label.new()
		l.text = str(it[1]).replace("\n", " / ")
		l.add_theme_font_size_override("font_size", 10)
		l.custom_minimum_size = Vector2(cell, 22)
		l.clip_text = true
		box.add_child(l)
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))
	print("SHOT ", name)
	layer.queue_free()
