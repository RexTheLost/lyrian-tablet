extends SceneTree
## PRIVATE BUILD 2026-12-17 (hat fitting; Claude Opus). Every hat on every body that can wear one, with every hair
## and the ear sets (top ears, tall ears, side ears), head and shoulders from the front, the side and the back.
## Each cell is saved as its own picture (tools/hat_sheets.py puts them on sheets), with a line per cell in
## cells.txt: row, hat, view, file, and what resolve() left off.
## usage: check.py feature <label> shot_hat_fit <out_dir> <pack> --no-update-check

var out := ""
var dir := ""
var pack := {}
var row_look := 0.9

const HATS := ["", "headgear/circlet", "headgear/goggles", "headgear/headband", "headgear/open-helmet", "headgear/travel-hat", "headgear/wizard-hat"]
const VIEWS := [["front", 0.0], ["side", 1.5708], ["back", 3.1416]]


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	out = a[0]
	dir = a[1]
	DisplayServer.window_set_size(Vector2i(900, 700))
	root.size = Vector2i(900, 700)
	DirAccess.make_dir_recursive_absolute(out)
	pack = MiniAssembler.load_pack(dir)
	create_timer(1500.0).timeout.connect(func():
		print("FAIL: timed out")
		quit(1))
	_go.call_deferred()


func _rows() -> Array:
	# [body, {slot: part}, label]
	var r := []
	for h in ["hair/hair-bob", "hair/hair-ponytail"]:
		r.append(["std_f", {"hair": h}, h.get_file()])
	r.append(["std_f", {}, "no hair"])
	for h in ["head/hair-short", "head/hair-tied"]:
		r.append(["std_m", {"head": h}, h.get_file() + " (head)"])
	r.append(["std_m", {"head": "head/hair-tied", "hair": "hair/hair-tied"}, "hair-tied head + tail"])
	for h in ["hair/hair-short-m", "hair/hair-medium-m", "hair/hair-long-m", "hair/hair-long-back-m", "hair/hair-tied"]:
		r.append(["std_m", {"hair": h}, h.get_file()])
	r.append(["std_m", {}, "no hair"])
	for e in ["ear-cat", "ear-fox", "ear-wolf", "ear-rabbit", "ear-horse", "ear-jackal", "ear-rat", "ear-redpanda", "ear-fae"]:
		r.append(["std_f", {"hair": "hair/hair-bob", "ears": "ears/" + e}, "bob + " + e])
	for e in ["ear-cat", "ear-wolf", "ear-fae"]:
		r.append(["std_m", {"hair": "hair/hair-short-m", "ears": "ears/" + e}, "short-m + " + e])
	for hn in ["antenna-moth", "horn-demon-long", "horn-demon-short", "horn-dragon", "horn-oni", "horn-oni-single", "horn-ram"]:
		r.append(["std_m", {"hair": "hair/hair-short-m", "horns": "horns/" + hn}, "short-m + " + hn])
	for b in ["lamia_f", "centaur_f", "arachne_f"]:
		r.append([b, {"hair": "hair/hair-ponytail"}, b + " ponytail"])
	for b in ["lamia_m", "centaur_m", "arachne_m"]:
		r.append([b, {"hair": "hair/hair-medium-m"}, b + " medium-m"])
	return r


func _go() -> void:
	await process_frame
	var host := Control.new()
	root.add_child(host)
	var pv := MiniPreview.new(true, Vector2(400, 400), false)
	host.add_child(pv)
	var lines := []
	var rows := _rows()
	for ri in rows.size():
		var r: Array = rows[ri]
		for hi in HATS.size():
			var hat: String = HATS[hi]
			var parts := {"outfit": "outfit/fighter" if str(r[0]).begins_with("std") else "outfit/fighter_upper"}
			if not MiniAssembler.fits(pack, pack.parts.get(parts.outfit, {}), r[0]):
				parts.outfit = "outfit/rogue_upper"
			parts.merge(r[1])
			var allowed := hat == "" or MiniAssembler.allowed_with(pack, hat, parts)
			if hat != "" and allowed:
				parts["headgear"] = hat
			var rec := MiniAssembler.resolve(pack, {"v": 1, "body": r[0], "parts": parts, "colours": {"cloth2": "#a33a2f", "hair": "#6b4430", "cloth1": "#3a2f6e"}, "paint": "defaults"})
			var lost := []
			for s in parts:
				if not (rec.parts as Dictionary).has(s):
					lost.append(str(parts[s]).get_file())
			if not allowed:
				for v in VIEWS:
					lines.append("%d\t%d\t%s\t%s\t%s\t%s\t%s\t%s" % [ri, hi, v[0], "-", r[0], r[2], hat.get_file(), "NOT ALLOWED"])
				print("row %d hat %d not allowed" % [ri, hi])
				continue
			var b := MiniAssembler.bake_recipe(pack, dir, rec, MiniWorkshop.SHADE)
			pv.show_model(PictureMini.glb_to_scene(b.bytes), {})
			pv.set_spin(false)
			pv.zoom = 0.3
			# a long body stands its head higher in the frame: look at the head (pan) as the builder's Look up does
			pv.pan = 0.0
			for v in VIEWS:
				pv.yaw = float(v[1])
				pv._aim()
				if hi == 0:
					# framed on the bare head, the same for every hat in the row; a bigger body (lamia, centaur,
					# spider) has a bigger head: the frame grows with the head (top of head to the head joint)
					var top := _head_top(pv)
					var hj := _head_joint_y(pv)
					var hh := top - hj if hj > -INF else 0.0
					if std_hh <= 0.0 and hh > 0.0:
						std_hh = hh
					row_scale = hh / std_hh if std_hh > 0.0 and hh > 0.0 else 1.0
					row_look = top - 0.085 * row_scale
					row_xz[v[0]] = _head_joint_xz(pv)      # (a spider body carries its head well forward)
				var c: Vector2 = row_xz.get(v[0], Vector2.ZERO)
				var at := Vector3(c.x, row_look + 0.015 * row_scale, c.y + 0.48 * row_scale)
				pv.cam.transform = Transform3D(Basis.looking_at(Vector3(c.x, row_look, c.y) - at, Vector3.UP), at)
				if pv.model and pv.model.anim:
					pv.model.anim.stop()          # the rest pose: every cell the same, no breathing
				for i in 6:
					await process_frame
				await RenderingServer.frame_post_draw
				var img := pv.viewport.get_texture().get_image()      # (the preview's own picture, whatever the screen scale)
				var f := "r%02d_h%d_%s.png" % [ri, hi, v[0]]
				img.save_png(out.path_join(f))
				lines.append("%d\t%d\t%s\t%s\t%s\t%s\t%s\t%s" % [ri, hi, v[0], f, r[0], r[2], hat.get_file() if hat != "" else "no hat", ("left off: " + ",".join(lost)) if not lost.is_empty() else ""])
			print("row %d hat %d %s" % [ri, hi, "skinned" if b.skinned else "STATIC: " + str(b.why)])
	var fo := FileAccess.open(out.path_join("cells.txt"), FileAccess.WRITE)
	fo.store_string("\n".join(lines))
	fo.close()
	print("done %d cells" % lines.size())
	quit(0)


var std_hh := 0.0
var row_scale := 1.0
var row_xz := {}


## The head joint's x and z (world), or zero.
func _head_joint_xz(pv: MiniPreview) -> Vector2:
	for n in pv.model.find_children("*", "Skeleton3D", true, false):
		var sk := n as Skeleton3D
		var i := sk.find_bone("Head")
		if i >= 0:
			var o := (sk.global_transform * sk.get_bone_global_pose(i)).origin
			return Vector2(o.x, o.z)
	return Vector2.ZERO


## The head joint's height (world), or -INF.
func _head_joint_y(pv: MiniPreview) -> float:
	for n in pv.model.find_children("*", "Skeleton3D", true, false):
		var sk := n as Skeleton3D
		var i := sk.find_bone("Head")
		if i >= 0:
			return (sk.global_transform * sk.get_bone_global_pose(i)).origin.y
	return -INF


## The model's top (the bare head when no hat is on).
func _head_top(pv: MiniPreview) -> float:
	var top := -INF
	var hi := 0.0
	for n in pv.model.find_children("*", "VisualInstance3D", true, false):
		var vi := n as VisualInstance3D
		var bb: AABB = vi.global_transform * vi.get_aabb()
		top = maxf(top, bb.end.y)
		hi = maxf(hi, bb.size.y)
	return top if top > -INF else 1.0
