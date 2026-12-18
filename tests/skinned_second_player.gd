extends SceneTree
## PROTOTYPE ONLY. The builder's Save, then the path a SECOND player's game goes through:
##   MiniParts.save_recipe (what Save / "Use this mini" call)  ->  a "My minis" mini
##   UserMinis.embed (the mini travels inside the character file, as JSON text)
##   -- the first player's copy is moved aside, as if on another PC --
##   UserMinis.adopt -> UserMinis.instantiate -> TokenMini.setup -> the roles play
## usage: godot --path <proto> --script res://tests/skinned_second_player.gd -- <pack_dir> <out_png> <out_json>

const CW := 250
const CH := 330
const ROLES := ["idle", "walk", "attack", "hit", "down"]
const MOMENTS := [0.2, 0.6]


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	var pack := MiniAssembler.load_pack(dir)
	var report := {"embed_limit_bytes": UserMinis.EMBED_MAX, "minis": []}
	var recipes := [
		["Rogue, cat ears, no hair, cloak, staff", {"body": "std_f", "parts": {"outfit": "outfit/rogue", "ears": "ears/ear-cat", "cloak": "cloak/cloak-hooded", "hand_r": "hand/staff"}}],
		["Same, plus a sword in the left hand", {"body": "std_f", "parts": {"outfit": "outfit/rogue", "ears": "ears/ear-cat", "cloak": "cloak/cloak-hooded", "hand_r": "hand/staff", "hand_l": "hand/sword"}}],
		["Male rogue, sword in the left hand", {"body": "std_m", "parts": {"outfit": "outfit/rogue", "hand_l": "hand/sword"}}],
		["Rogue, bob hair, cat ears, cloak, backpack, staff", {"body": "std_f", "parts": {"outfit": "outfit/rogue", "hair": "hair/hair-bob", "ears": "ears/ear-cat", "cloak": "cloak/cloak-hooded", "backgear": "backgear/backpack", "hand_r": "hand/staff"}}],
		["Male rogue, tied hair, backpack, sword", {"body": "std_m", "parts": {"outfit": "outfit/rogue", "hair": "hair/hair-tied", "backgear": "backgear/backpack", "hand_l": "hand/sword"}}],
		["Rogue with ram horns and bob hair (horns have no skinned file)", {"body": "std_f", "parts": {"outfit": "outfit/rogue", "hair": "hair/hair-bob", "horns": "horns/horn-ram"}}],
		["Fighter (outfit has no skinned file)", {"body": "std_f", "parts": {"outfit": "outfit/fighter"}}],
	]
	var first_id := ""
	for r in recipes:
		var res := MiniParts.save_recipe(pack, dir, r[1], r[0], 1.0)
		var row := {"name": r[0], "saved": not res.has("error")}
		if not res.has("error"):
			var h := UserMinis.hash_of(str(res.id))
			var st: Dictionary = res.stats
			row.merge({"id": res.id, "rigged": res.skinned, "fallback_reason": res.why, "bytes": res.bytes, "fits_in_character_file": int(res.bytes) <= UserMinis.EMBED_MAX, "tris_before": st.get("tris_before", 0), "tris": st.get("tris", 0), "over_16000_before": st.get("over_hard", false), "json": UserMinis.meta(h)})
			(row.json as Dictionary).erase("recipe")
			if res.skinned and (first_id == "" or str(r[0]).begins_with("Rogue, bob hair")):
				first_id = str(res.id)
		report.minis.append(row)
	# ---- the second player
	var sp := {}
	var d := {"name": "Test character", "mini": first_id}
	UserMinis.embed(d)
	sp["embedded"] = d.has("mini_file")
	var text := JSON.stringify(d)
	sp["character_file_bytes"] = text.length()
	var h1 := UserMinis.hash_of(first_id)
	var aside := UserMinis.dir().path_join("../minis_first_player_%d" % Time.get_unix_time_from_system()).simplify_path()
	DirAccess.make_dir_recursive_absolute(aside)
	for ext in [".glb", ".json"]:
		DirAccess.rename_absolute(UserMinis.dir().path_join(h1 + ext), aside.path_join(h1 + ext))
	UserMinis._scenes.clear()
	sp["gone_from_my_minis_before_adopt"] = not UserMinis.has(h1)
	var d2: Dictionary = JSON.parse_string(text)
	sp["adopted"] = UserMinis.adopt(d2)
	sp["same_hash_after_adopt"] = UserMinis.has(h1)
	sp["json_after_adopt"] = UserMinis.meta(h1)
	sp["animations_listed"] = Array(UserMinis.animations(str(d2.mini)))
	var cells := []
	for ri in ROLES.size():
		for ci in MOMENTS.size():
			var vp := SubViewport.new()
			vp.size = Vector2i(CW, CH)
			vp.own_world_3d = true
			vp.msaa_3d = Viewport.MSAA_4X
			vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			root.add_child(vp)
			var env := WorldEnvironment.new()
			var e := Environment.new()
			e.background_mode = Environment.BG_COLOR
			e.background_color = Color("15161c") if (ri + ci) % 2 == 0 else Color("1a1b22")
			e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			e.ambient_light_color = Color("9aa3b8")
			e.ambient_light_energy = 0.55
			e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
			env.environment = e
			vp.add_child(env)
			var sun := DirectionalLight3D.new()
			sun.rotation_degrees = Vector3(-55, -35, 0)
			sun.light_energy = 1.1
			vp.add_child(sun)
			var holder := Node3D.new()
			holder.rotation_degrees.y = 25
			vp.add_child(holder)
			var base := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.42
			cyl.bottom_radius = 0.44
			cyl.height = 0.08
			base.mesh = cyl
			base.position.y = 0.04
			var bm := StandardMaterial3D.new()
			bm.albedo_color = Color("4f8fe0").darkened(0.25)
			base.material_override = bm
			holder.add_child(base)
			var text2 := "%s  %d %%" % [ROLES[ri], int(float(MOMENTS[ci]) * 100)]
			var model := UserMinis.instantiate(str(d2.mini))
			if model:
				var tm := TokenMini.new()
				holder.add_child(tm)
				tm.setup(model, 1, 0.08, UserMinis.info(str(d2.mini)).get("anims", {}))
				sp["roles_found"] = tm.clips.duplicate()
				sp["height_on_table"] = snappedf(tm.height, 0.001)
				if tm.clips.has(ROLES[ri]) and tm.anim:
					var an := tm.anim.get_animation(tm.clips[ROLES[ri]])
					tm.anim.play(tm.clips[ROLES[ri]])
					tm.anim.seek(an.length * float(MOMENTS[ci]), true)
					tm.anim.pause()
					tm.set_process(false)
				else:
					text2 += "  (no clip)"
			var cam := Camera3D.new()
			cam.projection = Camera3D.PROJECTION_ORTHOGONAL
			cam.size = 1.5
			cam.position = Vector3(0, 0.55, 4)
			vp.add_child(cam)
			cam.current = true
			var lab := Label.new()
			lab.text = ("SECOND PLAYER'S COPY (adopted from the character file)\n" + text2) if ri == 0 and ci == 0 else text2
			lab.position = Vector2(6, 4)
			lab.add_theme_font_size_override("font_size", 14)
			vp.add_child(lab)
			cells.append([vp, Vector2i(ri * CW, ci * CH)])
	for k in 16:
		await process_frame
	await RenderingServer.frame_post_draw
	var sheet := Image.create(CW * ROLES.size(), CH * MOMENTS.size(), false, Image.FORMAT_RGBA8)
	for c in cells:
		var img: Image = (c[0] as SubViewport).get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), c[1])
	sheet.save_png(args[1])
	report["second_player"] = sp
	var f := FileAccess.open(args[2], FileAccess.WRITE)
	f.store_string(JSON.stringify(report, " "))
	f.close()
	print("DONE")
	quit(0)
