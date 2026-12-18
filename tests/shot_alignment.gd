extends SceneTree
## PROTOTYPE ONLY. The ALIGNMENT SHEET for one body: three figures (rows), each seen whole from the
## front, side and back, then tight on the head (front, side) and on each hand. Under each row: the
## numbers from alignment_check.gd for that figure.
## usage: godot --path <proto> --script res://tests/shot_alignment.gd -- <pack_dir> <body> <out_png> <mode> <alignment.json>
## mode: resin = the builder's grey with baked-style light;  parts = each part in its own colour.

const CW := 380
const CH := 480
const CAP := 96
const ROWS := [1, 4, 5]        # which figures of alignment_check.gd's six (1-based) are shown
const TINT := {"body": "d9a37c", "head": "e8b48e", "outfit": "5f7fa8", "cloak": "4f9a5a", "hair": "6b3f22", "hand_r": "c98a2b", "hand_l": "c98a2b", "grip_hand_r": "d95f5f", "ears": "8a4fb0"}
## title, yaw (degrees), what to look at (a point on the figure, or "hand_r"/"hand_l"), view height
const VIEWS := [
	["front", 0.0, Vector3(0, 0.5, 0), 1.12],
	["side", -90.0, Vector3(0, 0.5, 0), 1.12],
	["back", 180.0, Vector3(0, 0.5, 0), 1.12],
	["head, front", 0.0, Vector3(0, 0.89, 0), 0.34],
	["head, side", -90.0, Vector3(0, 0.89, 0), 0.34],
	["right hand", 35.0, "hand_r", 0.3],
	["left hand", -35.0, "hand_l", 0.3],
]


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	var bid: String = args[1]
	var mode: String = args[3]
	var pack := MiniAssembler.load_pack(dir)
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[4]))
	var figs := []
	for r in data.rows:
		if str(r.body) == bid and not (r.parts as Dictionary).is_empty():
			figs.append(r)
	var cells := []
	var caps := []
	for ri in ROWS.size():
		var fig: Dictionary = figs[ROWS[ri] - 1]
		for vi in VIEWS.size():
			var view: Array = VIEWS[vi]
			var vp := SubViewport.new()
			vp.size = Vector2i(CW, CH)
			vp.own_world_3d = true
			vp.msaa_3d = Viewport.MSAA_4X
			vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			root.add_child(vp)
			var env := WorldEnvironment.new()
			var e := Environment.new()
			e.background_mode = Environment.BG_COLOR
			e.background_color = Color(0.15, 0.15, 0.18) if (ri + vi) % 2 == 0 else Color(0.17, 0.17, 0.2)
			e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			e.ambient_light_color = Color(0.5, 0.5, 0.55)
			e.ssao_enabled = true
			env.environment = e
			vp.add_child(env)
			var sun := DirectionalLight3D.new()
			sun.rotation_degrees = Vector3(-35, 30, 0)
			sun.light_energy = 1.1
			vp.add_child(sun)
			var m := MiniAssembler.assemble(pack, dir, {"body": bid, "parts": fig.parts})
			if mode == "parts":
				for part in m.get_children():
					for mi in MiniAssembler._meshes(part):
						for s in (mi as MeshInstance3D).mesh.get_surface_count():
							var mat := StandardMaterial3D.new()
							mat.roughness = 0.8
							mat.albedo_color = Color(str(TINT.get(str(part.name), "999999")))
							(mi as MeshInstance3D).set_surface_override_material(s, mat)
			var rot := Basis(Vector3.UP, deg_to_rad(float(view[1])))
			m.transform = Transform3D(rot, Vector3.ZERO)
			vp.add_child(m)
			var look: Vector3
			if view[2] is String:
				look = MiniAssembler.point_frame(pack.bodies[bid].attach.get(view[2])).origin
			else:
				look = view[2]
			look = rot * look
			var cam := Camera3D.new()
			cam.projection = Camera3D.PROJECTION_ORTHOGONAL
			cam.size = float(view[3])
			cam.position = Vector3(look.x, look.y, 4.0)
			vp.add_child(cam)
			cam.current = true
			var lab := Label.new()
			lab.text = str(view[0]) if ri > 0 else str(view[0]).to_upper()
			lab.position = Vector2(8, 4)
			lab.add_theme_font_size_override("font_size", 20)
			lab.add_theme_color_override("font_color", Color(0.95, 0.9, 0.75))
			vp.add_child(lab)
			cells.append([vp, Vector2i(vi * CW, ri * (CH + CAP))])
		# the caption strip under the row
		var cv := SubViewport.new()
		cv.size = Vector2i(CW * VIEWS.size(), CAP)
		cv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(cv)
		var bg := ColorRect.new()
		bg.color = Color(0.09, 0.09, 0.11)
		bg.size = Vector2(cv.size)
		cv.add_child(bg)
		var t := RichTextLabel.new()
		t.bbcode_enabled = true
		t.size = Vector2(cv.size) - Vector2(20, 8)
		t.position = Vector2(10, 4)
		t.add_theme_font_size_override("normal_font_size", 19)
		t.add_theme_font_size_override("bold_font_size", 19)
		t.text = _caption(bid, ROWS[ri], fig)
		cv.add_child(t)
		caps.append([cv, Vector2i(0, ri * (CH + CAP) + CH)])
	for k in 16:
		await process_frame
	await RenderingServer.frame_post_draw
	var sheet := Image.create(CW * VIEWS.size(), ROWS.size() * (CH + CAP), false, Image.FORMAT_RGBA8)
	for c in cells + caps:
		var img: Image = (c[0] as SubViewport).get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), c[1])
	sheet.save_png(args[2])
	print("SHOT ", args[2], " ", sheet.get_size())
	quit(0)


func _v(fig: Dictionary, key: String, label: String, unit: String) -> String:
	if not fig.has(key):
		return ""
	var good := bool(fig.get(key + "_ok", true))
	var txt := "%s %s%s" % [label, str(fig[key]), unit]
	return ("[color=#8fd18f]%s[/color]" % txt) if good else ("[color=#ff7b6b][b]%s  OUT[/b][/color]" % txt)


func _caption(bid: String, n: int, fig: Dictionary) -> String:
	var names := []
	for slot in ["outfit", "head", "hair", "ears", "cloak", "hand_r"]:
		if fig.parts.has(slot):
			names.append("%s: %s" % [slot.replace("hand_r", "right hand"), str(fig.parts[slot]).get_slice("/", 1)])
	if not fig.parts.has("head"):
		names.insert(1, "head: the body's own")
	var line1 := "[b]%s, figure %d[/b]    %s" % [{"std_f": "Standard female", "std_m": "Standard male"}.get(bid, bid), n, "   ".join(names)]
	var bits := [
		_v(fig, "neck_offset_cm", "HEAD  off the neck centre", " cm"), _v(fig, "head_top_cm", "top", " cm"), _v(fig, "nose_side_cm", "nose sideways", " cm"),
		_v(fig, "head_size_pct", "size", " %"), _v(fig, "neck_hole_pct", "NECK  open hole", " %"), _v(fig, "feet_cm", "FEET  off the base", " cm"),
	]
	var bits2 := [
		_v(fig, "grip_to_hand_cm", "HAND  shaft from hand centre", " cm"), _v(fig, "palm_gap_cm", "hand to shaft", " cm"), _v(fig, "wrap_pct", "fingers round the shaft", " %"), _v(fig, "wrist_gap_cm", "wrist gap", " cm"),
		("[color=#ff7b6b][b]grip hand: %s  OUT[/b][/color]" % str(fig.get("grip_hand", ""))) if fig.has("grip_hand") and not bool(fig.get("grip_hand_ok", false)) else "",
		_v(fig, "cloak_gap_cm", "CLOAK  off the shoulders", " cm"), _v(fig, "cloak_poke_pct", "poke-through", " %"),
		_v(fig, "hair_gap_cm", "HAIR  off the skull", " cm"), _v(fig, "scalp_cover_pct", "covers scalp", " %"),
	]
	return "%s\n%s\n%s" % [line1, "    ".join(bits.filter(func(x): return x != "")), "    ".join(bits2.filter(func(x): return x != ""))]
