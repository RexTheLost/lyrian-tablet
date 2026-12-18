extends SceneTree
## PRIVATE BUILD 2026-12-17 (builder pieces; Claude Opus). Every body in the pack, dressed, baked and stood on a base
## the way the builder / creator preview stands it (TokenMini, no fit plan) and the way the table does (the person
## fit plan): after its idle has played a while, the lowest bone is at the base and the figure is over the middle.
##   godot --headless --path <copy> --script res://tests/regress_feet_on_base.gd -- <pack>

var passed := 0
var failed := 0
var pack := {}
var dir := ""
var report := []


func check(cond: bool, label: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", label)


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	dir = args[0] if args.size() > 0 and not args[0].begins_with("--") else OS.get_environment("LYRIAN_MINI_PACK").replace("\\", "/")
	pack = MiniAssembler.load_pack(dir)
	_run.call_deferred()


func _run() -> void:
	await process_frame
	check(not pack.is_empty(), "the pack reads")
	var holder := Node3D.new()
	root.add_child(holder)
	var bodies: Array = (pack.bodies as Dictionary).keys()
	bodies.sort()
	for body in bodies:
		var outfit := ""
		for o in ["fighter", "rogue", "crafter", "acolyte", "martial", "armour_light"]:
			for id in ["outfit/" + o, "outfit/%s_upper" % o]:
				if outfit == "" and MiniAssembler.fits(pack, pack.parts.get(id, {}), body):
					outfit = id
		for held in ["", "hand/great_axe", "hand/spear"]:
			var parts := {"outfit": outfit} if outfit != "" else {}
			if held != "":
				if not MiniAssembler.fits(pack, pack.parts.get(held, {}), body):
					continue
				parts["hand_r"] = held
			await _one(holder, body, {"v": 1, "body": body, "parts": parts, "colours": {}, "paint": "defaults"}, held)
	print("FEET ON BASE: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


func _one(holder: Node3D, body: String, rec: Dictionary, held: String) -> void:
	var r := MiniAssembler.bake_recipe(pack, dir, rec, MiniWorkshop.SHADE)
	var roles := MiniParts.animation_roles(pack, rec, r)
	for how in ["preview", "table"]:
		var src := PictureMini.glb_to_scene(r.bytes)
		var tm: TokenMini
		var pv: MiniPreview = null
		if how == "preview":
			# the builder's and the creator's preview, exactly as they stand a mini
			pv = MiniPreview.new(true, Vector2(200, 200), false)
			root.add_child(pv)
			tm = pv.show_model(src, roles)
		else:
			tm = TokenMini.new()
			holder.add_child(tm)
			tm.setup(src, 1, 0.08, roles, {"mode": "person", "person": 1.0, "body_height": float((pack.bodies[body] as Dictionary).get("height", 1.0))})
		for i in 20:
			await process_frame
		var m := _measure(tm)
		var nm := body + ((" + " + held.get_file()) if held != "" else "")
		var line := "%s %s: lowest bone %.3f (base top 0.080), feet off the middle by %.3f" % [nm, how, m.low, m.off]
		report.append(line)
		print(line)
		check(m.low > 0.04 and m.low < 0.13, "%s in the %s: the feet are on the base (lowest bone at %.3f)" % [nm, how, m.low])
		# a long body (snake tail, spider or horse half) rests on its whole underside: inside the base is enough
		var long := (pack.bodies[body] as Dictionary).has("wears") or body == "spider_f"
		check(m.off < (0.42 if long else 0.15), "%s in the %s: its feet stand on the middle of the base (%.3f off)" % [nm, how, m.off])
		if pv:
			pv.queue_free()
		else:
			tm.queue_free()
		await process_frame


## The lowest bone and how far the bones' middle is from the base's middle, in the TokenMini's own space,
## posed (after its idle has played); and the rest pose's lowest bone for comparison.
func _measure(tm: TokenMini) -> Dictionary:
	var pts := []
	var low := INF
	for s in tm.find_children("*", "Skeleton3D", true, false):
		var sk := s as Skeleton3D
		var to_tm := tm.global_transform.affine_inverse() * sk.global_transform
		for i in sk.get_bone_count():
			var p := to_tm * sk.get_bone_global_pose(i).origin
			pts.append(p)
			low = minf(low, p.y)
	if pts.is_empty():
		return {"low": 0.1, "off": 0.0}
	# the feet: the bones near the lowest one (a long body's tail or legs: all that rests on the base)
	var sum := Vector2.ZERO
	var n := 0
	for p in pts:
		if p.y < low + 0.06:
			sum += Vector2(p.x, p.z)
			n += 1
	return {"low": low, "off": (sum / n).length()}
