extends SceneTree
## PROTOTYPE ONLY. The colour DATA path, end to end, with no panel involved:
##   part default_colours (pack)  +  recipe {"paint", "colours"}  ->  paint  ->  bake (area colour x shading
##   in the vertex colours)  ->  Save (.glb + .json with the recipe)  ->  his loader  ->  TokenMini.
## The parts chat's colour split has not landed, so STAND-IN default colours are put on the pack in
## memory here (the pack on disk is not changed). They are test colours, not anyone's art choice.
## usage: godot --path <proto> --script res://tests/colour_path.gd -- <pack_dir> <out_png> <out_json>

const CW := 250
const CH := 330
const STAND_IN := {"skin": "#c89f7e", "hair": "#5a3620", "fur": "#8a6a4a", "eye": "#e6e6e6", "iris": "#2a4a7a", "cloth1": "#7a2e2e", "cloth2": "#2e4a7a",
	"cloth3": "#3a6a3a", "leather": "#5b4030", "metal": "#9aa0a8", "metal2": "#b08a3a", "wood": "#6a4a2a", "bone": "#d8d0b8", "gem": "#3aa0a0", "glow": "#f0e060", "accent": "#c9a23a"}

var passed := 0
var failed := 0
var fails := []


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		fails.append(what)
		print("FAIL ", what)


func _initialize() -> void:
	_go.call_deferred()


## Distinct vertex colours of a baked .glb (shade 0), as linear colours.
func _colours_in(bytes: PackedByteArray) -> Array:
	var out := []
	var scene := PictureMini.glb_to_scene(bytes)
	if scene == null:
		return out
	for mi in MiniAssembler._meshes(scene):
		var m := (mi as MeshInstance3D).mesh
		for s in m.get_surface_count():
			var cols = m.surface_get_arrays(s)[Mesh.ARRAY_COLOR]
			if cols == null:
				continue
			var seen := {}
			for c: Color in cols:
				var k := "%d %d %d" % [roundi(c.r * 255), roundi(c.g * 255), roundi(c.b * 255)]
				if not seen.has(k):
					seen[k] = true
					out.append(c)
	scene.free()
	return out


func _has(cols: Array, hex: String) -> bool:
	var want := Color(hex).srgb_to_linear()
	for c: Color in cols:
		if absf(c.r - want.r) < 0.012 and absf(c.g - want.g) < 0.012 and absf(c.b - want.b) < 0.012:
			return true
	return false


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	var pack := MiniAssembler.load_pack(dir)
	var report := {"stand_in_colours": STAND_IN, "rows": []}
	var cells := []
	# "real" as 4th argument: the pack's own default colours are used and checked (no stand-ins)
	var real := args.size() > 3 and args[3] == "real"
	for id in ({} if real else pack.parts):
		var dc := {}
		for a in pack.parts[id].get("regions", []):
			if STAND_IN.has(str(a)):
				dc[str(a)] = STAND_IN[str(a)]
		pack.parts[id]["default_colours"] = dc
	for id in ({} if real else pack.bodies):
		pack.bodies[id]["default_colours"] = {"skin": STAND_IN.skin, "eye": STAND_IN.eye, "iris": STAND_IN.iris}
	# what each check expects: the default colour of one area of one part or body, as the pack has it
	var X := {"cloth1": str(pack.parts["outfit/fighter"].default_colours.get("cloth1", "")), "hair": str(pack.parts["ears/ear-fox"].default_colours.get("hair", pack.parts["ears/ear-fox"].default_colours.get("fur", ""))),
		"skin": str(pack.bodies["std_f"].default_colours.get("skin", "")), "iris": str(pack.bodies["std_f"].default_colours.get("iris", "")),
		"maid": str(pack.parts["outfit/maid"].default_colours.get("cloth1", "")), "bob": str(pack.parts["hair/hair-bob"].default_colours.get("hair", "")),
		"cape": str(pack.parts["cloak/cape-fur"].default_colours.get("fur", "")), "c_skin": str(pack.bodies["centaur_m"].default_colours.get("skin", "")),
		"c_coat": str(pack.bodies["centaur_m"].default_colours.get("body2", "")), "c_metal": str(pack.parts["outfit/armour_medium_upper"].default_colours.get("metal", pack.parts["outfit/armour_medium_upper"].default_colours.get("cloth1", "")))}
	report["expected"] = X
	report["real_colours"] = real
	var resin := str(pack.get("resin", "#6b6b6e"))
	# (no scalp hair here: in the library copy of 17:14 every hair add-on's surface is named rg_cloth1, not rg_hair;
	# the fox ears carry the hair area correctly, so they stand for "hair" in this proof)
	var parts := {"outfit": "outfit/fighter", "hair": "hair/hair-bob", "ears": "ears/ear-fox", "cloak": "cloak/cape-fur", "hand_r": "hand/sword"}
	var rows := [
		["A. Nothing set: grey resin, as today", {"body": "std_f", "parts": parts}],
		["B. paint = defaults: each part's own colours", {"body": "std_f", "parts": parts, "paint": "defaults"}],
		["C. defaults + recipe: cloth blue, cloak's cloth green, hair area white", {"body": "std_f", "parts": parts, "paint": "defaults", "colours": {"cloth1": "#2f5fae", "cloak:cloth1": "#2f8a4a", "hair": "#e8e8e8"}}],
		["D. resin + recipe: only the hair area red", {"body": "std_f", "parts": parts, "colours": {"hair": "#a02a2a"}}],
		["E. Still figure (short cloak), paint = defaults", {"body": "std_f", "parts": {"outfit": "outfit/maid", "hair": "hair/hair-ponytail", "cloak": "cloak/cloak-hooded-short"}, "paint": "defaults"}],
		["F. Centaur (own rig), paint = defaults", {"body": "centaur_m", "parts": {"outfit": "outfit/armour_medium_upper", "horns": "horns/horn-ram", "hand_l": "hand/staff"}, "paint": "defaults"}],
	]

	# ---- 1. the rule, without files
	var pd := {"cloth1": "#111111"}
	var defs := {"eye": "#cfcfcf"}
	var rc := Color(resin)
	check(MiniAssembler.colour_for("cloth1", "cloak", {}, pd, defs, rc, false) == rc, "rule: nothing set -> resin")
	check(MiniAssembler.colour_for("eye", "body", {}, {}, defs, rc, false) == Color("#cfcfcf"), "rule: pack default (eye) on a grey mini")
	check(MiniAssembler.colour_for("cloth1", "cloak", {}, pd, defs, rc, true) == Color("#111111"), "rule: part default when paint = defaults")
	check(MiniAssembler.colour_for("cloth1", "cloak", {"cloth1": "#222222"}, pd, defs, rc, true) == Color("#222222"), "rule: recipe area beats part default")
	check(MiniAssembler.colour_for("cloth1", "cloak", {"cloth1": "#222222", "cloak:cloth1": "#333333"}, pd, defs, rc, true) == Color("#333333"), "rule: recipe slot:area beats recipe area")
	check(MiniAssembler.colour_for("cloth1", "outfit", {"cloak:cloth1": "#333333"}, pd, defs, rc, false) == rc, "rule: a slot's colour does not leak to another slot")
	check(MiniAssembler.colour_for("cloth1", "cloak", {"cloth1": "not a colour"}, pd, defs, rc, false) == rc, "rule: a bad colour text is ignored")

	for ri in rows.size():
		var label: String = rows[ri][0]
		var recipe: Dictionary = rows[ri][1]
		var row := {"name": label, "recipe": recipe}
		# ---- 2. what a Colour tab would list, from the pack alone
		var listed := MiniAssembler.colour_areas(pack, recipe)
		row["areas_listed"] = listed
		check(not listed.is_empty(), "%s: areas are listed from the pack" % label.left(2))
		# ---- 3. the colours really in the baked mesh (no shading, so they can be compared)
		var flat := MiniAssembler.bake_recipe(pack, dir, recipe, 0.0)
		var cols := _colours_in(flat.bytes)
		row["distinct_colours_unshaded"] = cols.size()
		match ri:
			0:
				check(_has(cols, resin), "A: resin is in the mesh")
				check(not _has(cols, X.cloth1) and not _has(cols, X.skin), "A: no part default is used")
				check(_has(cols, "#cfcfcf") and _has(cols, "#1d1d22"), "A: eye and iris keep the pack's colours")
			1:
				check(_has(cols, X.cloth1), "B: the outfit's own cloth colour")
				check(_has(cols, X.hair), "B: the ears' own colour")
				check(_has(cols, X.skin), "B: the body's own skin colour")
				check(_has(cols, X.iris), "B: the body's own iris colour beats the pack's")
				check(not _has(cols, "#1d1d22"), "B: the outfit's swap head takes the body's iris colour too")
				if real:
					check(_has(cols, X.bob), "B: the hair's own colour (real data)")
					check(_has(cols, X.cape), "B: the cape's own fur colour (real data)")
					check(not _has(cols, resin), "B: nothing is left resin grey (real data)")
			2:
				check(_has(cols, "#2f5fae"), "C: recipe cloth colour on the outfit")
				check(_has(cols, "#2f8a4a"), "C: recipe cloth colour for the cloak only")
				check(_has(cols, "#e8e8e8") and not _has(cols, X.bob if real else X.hair), "C: recipe hair colour replaces the default")
				check(_has(cols, X.skin), "C: areas the recipe does not name keep the part default")
				if real:
					check(not _has(cols, X.cloth1), "C: the outfit's default cloth colour is gone")
			3:
				check(_has(cols, "#a02a2a"), "D: recipe hair colour on a grey mini")
				check(_has(cols, resin) and not _has(cols, X.cloth1), "D: everything else stays resin")
			4:
				check(not flat.skinned, "E: this one is a still bake")
				check(_has(cols, X.maid) and _has(cols, X.skin), "E: the still bake uses part defaults too")
			5:
				check(flat.skinned, "F: the centaur bakes rigged")
				check(_has(cols, X.c_skin) and _has(cols, X.c_metal), "F: the own-rig bake uses part defaults too")
				if real:
					check(_has(cols, X.c_coat), "F: the horse coat takes the body2 colour (real data)")
		# shading: the shaded bake must hold darker versions of the same colours, not the flat ones only
		var shaded := MiniAssembler.bake_recipe(pack, dir, recipe, 1.0)
		var scols := _colours_in(shaded.bytes)
		row["distinct_colours_shaded"] = scols.size()
		check(scols.size() > cols.size() * 4, "%s: shading multiplies into the colours (%d flat, %d shaded)" % [label.left(2), cols.size(), scols.size()])
		# ---- 4. Save, his loader, TokenMini; the .json keeps the colour choices
		var res := MiniParts.save_recipe(pack, dir, recipe, label, 1.0)
		check(not res.has("error"), "%s: saves" % label.left(2))
		if res.has("error"):
			report.rows.append(row)
			continue
		var meta := UserMinis.meta(UserMinis.hash_of(str(res.id)))
		var kept: Dictionary = meta.get("recipe", {})
		check(str(kept.get("paint", "resin")) == str(recipe.get("paint", "resin")), "%s: the .json keeps \"paint\"" % label.left(2))
		check(JSON.stringify(kept.get("colours", {})) == JSON.stringify(recipe.get("colours", {})), "%s: the .json keeps the recipe's colours" % label.left(2))
		row.merge({"rigged": res.skinned, "why_still": res.why, "bytes": res.bytes, "id": res.id})
		for ci in 2:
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
			holder.rotation_degrees.y = 25 if ci == 0 else 155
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
			var model := UserMinis.instantiate(str(res.id))
			var tm := TokenMini.new()
			holder.add_child(tm)
			tm.setup(model, 1, 0.08, UserMinis.info(str(res.id)).get("anims", {}))
			var role := "idle" if ci == 0 else "walk"
			if tm.clips.has(role) and tm.anim:
				tm.anim.play(tm.clips[role])
				tm.anim.seek(tm.anim.get_animation(tm.clips[role]).length * 0.4, true)
				tm.anim.pause()
				tm.set_process(false)
			var cam := Camera3D.new()
			cam.projection = Camera3D.PROJECTION_ORTHOGONAL
			cam.size = 1.7
			cam.position = Vector3(0, 0.6, 4)
			vp.add_child(cam)
			cam.current = true
			var lab := Label.new()
			lab.text = (label + "\n" + ("rigged" if res.skinned else "still") if ci == 0 else "from behind")
			lab.position = Vector2(6, 4)
			lab.size = Vector2(CW * 2 - 12, 40)
			lab.add_theme_font_size_override("font_size", 12)
			vp.add_child(lab)
			cells.append([vp, Vector2i((ri % 3) * CW * 2 + ci * CW, (ri / 3) * CH)])
		report.rows.append(row)
	for k in 16:
		await process_frame
	await RenderingServer.frame_post_draw
	var sheet := Image.create(CW * 6, CH * 2, false, Image.FORMAT_RGBA8)
	for c in cells:
		var img: Image = (c[0] as SubViewport).get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), c[1])
	sheet.save_png(args[1])
	report["passed"] = passed
	report["failed"] = failed
	report["fails"] = fails
	var f := FileAccess.open(args[2], FileAccess.WRITE)
	f.store_string(JSON.stringify(report, " "))
	f.close()
	print("%d passed, %d failed" % [passed, failed])
	quit(0)
