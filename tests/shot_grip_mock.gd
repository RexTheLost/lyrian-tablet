extends SceneTree
## PROTOTYPE ONLY. MOCK-UP of the proposed grip hand, next to what happens today.
## Top row: today (open hand, the staff runs through the fingers). Bottom row: the idea (the open
## hand is taken off at the wrist and a hand made to hold things is snapped on; the staff's grip
## point sits in it and its foot stands on the base). The grip hand here is a BLOCK STAND-IN built
## from simple shapes, only to show where it goes and how the item sits in it.
## usage: godot --path <proto> --script res://tests/shot_grip_mock.gd -- <pack_dir> <body> <outfit id> <out_png>

const CW := 520
const CH := 620
const VIEWS := [["whole figure", 0.0, Vector3(0, 0.5, 0), 1.15], ["right hand, front", 25.0, "hand_r", 0.34], ["right hand, from its own side", 90.0, "hand_r", 0.34]]


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	var bid: String = args[1]
	var pack := MiniAssembler.load_pack(dir)
	var grip := MiniAssembler.point_frame(pack.bodies[bid].attach.get("hand_r")).origin
	var cells := []
	for ri in 2:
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
			vp.add_child(sun)
			var m: Node3D
			if ri == 0:
				m = MiniAssembler.assemble(pack, dir, {"body": bid, "parts": {"outfit": args[2], "hand_r": "hand/staff"}})
			else:
				m = MiniAssembler.assemble(pack, dir, {"body": bid, "parts": {"outfit": args[2]}})
				_cut_hand(m, grip)
				m.add_child(_grip_hand(grip))
				var staff := MiniAssembler.part_scene(dir, "extra/staff.glb")
				# the staff's own origin is its grip point, 0.38 above its foot: scaled so the foot
				# stands on the base and the head stays below the top of the figure
				var k := grip.y / 0.38
				staff.scale = Vector3.ONE * minf(k, 0.9 / 0.705 * 1.0)
				staff.scale = Vector3.ONE * k if 0.705 * k + grip.y <= 1.0 else Vector3.ONE * ((1.0 - grip.y) / 0.705)
				staff.position = grip + Vector3(0, 0, 0.012)
				for mi in MiniAssembler._meshes(staff):
					for s in (mi as MeshInstance3D).mesh.get_surface_count():
						var sm := StandardMaterial3D.new()
						sm.albedo_color = Color("6b6b6e")
						sm.roughness = 0.7
						(mi as MeshInstance3D).set_surface_override_material(s, sm)
				m.add_child(staff)
			var rot := Basis(Vector3.UP, deg_to_rad(float(view[1])))
			m.transform = Transform3D(rot, Vector3.ZERO)
			vp.add_child(m)
			var look: Vector3 = grip if view[2] is String else view[2]
			look = rot * look
			var cam := Camera3D.new()
			cam.projection = Camera3D.PROJECTION_ORTHOGONAL
			cam.size = float(view[3])
			cam.position = Vector3(look.x, look.y, 4.0)
			vp.add_child(cam)
			cam.current = true
			var lab := Label.new()
			lab.text = ("TODAY: open hand.  " if ri == 0 else "IDEA (mock-up, block stand-in): grip hand.  ") + str(view[0])
			lab.position = Vector2(8, 4)
			lab.add_theme_font_size_override("font_size", 18)
			lab.add_theme_color_override("font_color", Color(1.0, 0.55, 0.45) if ri == 0 else Color(0.6, 0.9, 0.6))
			vp.add_child(lab)
			cells.append([vp, Vector2i(vi * CW, ri * CH)])
	for k in 16:
		await process_frame
	await RenderingServer.frame_post_draw
	var sheet := Image.create(CW * VIEWS.size(), CH * 2, false, Image.FORMAT_RGBA8)
	for c in cells:
		var img: Image = (c[0] as SubViewport).get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), c[1])
	sheet.save_png(args[3])
	print("SHOT ", args[3], " ", sheet.get_size())
	quit(0)


## Takes the open hand off the outfit: every triangle wholly inside a ball around the hand point.
func _cut_hand(m: Node3D, grip: Vector3) -> void:
	for mi_ in MiniAssembler._meshes(m):
		var mi := mi_ as MeshInstance3D
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for s in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(s)
			var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			for t in range(0, idx.size(), 3):
				var inside := 0
				for j in 3:
					var p := vs[idx[t + j]]
					if p.distance_to(grip) < 0.062 and p.y < grip.y + 0.04:
						inside += 1
				if inside == 3:
					continue
				for j in 3:
					st.set_normal(ns[idx[t + j]])
					st.add_vertex(vs[idx[t + j]])
		var mat := mi.get_surface_override_material(0)
		mi.mesh = st.commit()
		mi.set_surface_override_material(0, mat)


## A hand made to hold a shaft, from simple shapes: a palm block and four finger loops around the
## grip axis, with a thumb loop. Its origin is the grip centre; its up axis is the grip axis.
func _grip_hand(grip: Vector3) -> Node3D:
	var hand := Node3D.new()
	hand.name = "grip_hand_mock"
	hand.position = grip
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("7d7468")
	mat.roughness = 0.7
	for i in 4:
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.011
		tm.outer_radius = 0.023
		tm.rings = 16
		tm.ring_segments = 8
		ring.mesh = tm
		ring.position = Vector3(0, 0.021 - i * 0.012, 0.012)
		ring.scale = Vector3(1, 0.55, 1)
		ring.material_override = mat
		hand.add_child(ring)
	var palm := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.03, 0.052, 0.036)
	palm.mesh = bm
	palm.position = Vector3(0.02, 0.006, 0.004)
	palm.rotation_degrees.z = -18
	palm.material_override = mat
	hand.add_child(palm)
	var wrist := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.016
	cm.bottom_radius = 0.018
	cm.height = 0.04
	wrist.mesh = cm
	wrist.position = Vector3(0.027, 0.045, 0.0)
	wrist.rotation_degrees.z = -22
	wrist.material_override = mat
	hand.add_child(wrist)
	var thumb := MeshInstance3D.new()
	var tt := TorusMesh.new()
	tt.inner_radius = 0.011
	tt.outer_radius = 0.022
	thumb.mesh = tt
	thumb.position = Vector3(0, 0.03, 0.012)
	thumb.rotation_degrees.x = 25
	thumb.scale = Vector3(1, 0.5, 1)
	thumb.material_override = mat
	hand.add_child(thumb)
	return hand
