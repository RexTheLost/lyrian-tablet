extends SceneTree
## PRIVATE BUILD 2026-12-18 (which parts pack the game uses; code: Opus). Pictures of the parts builder:
##   standin  the builder on the small stand-in pack, with its notice and folder button (figure dressed)
##   chosen   the same builder after the full pack folder was chosen in it (the picker answered by the test)
## usage: godot --path <copy> --script res://tests/shot_pack_folder.gd -- <out_png> <w> <h> <standin|chosen> <pack>
## The choice is saved under user:// (check.py gives the run its own user-data folder).

const MiniPackFolder := preload("res://ui/mini_workshop/mini_pack_folder.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	root.size = Vector2i(int(args[1]), int(args[2]))
	_go.call_deferred(args[0], args[3], args[4].replace("\\", "/") if args.size() > 4 else "")


func _go(out: String, mode: String, real: String) -> void:
	await process_frame
	MiniPackFolder.settings_path = "user://shot_mini_pack.cfg"
	MiniWorkshop.default_pack = MiniPackFolder.STAND_IN
	var host := Control.new()
	host.theme = UiTheme.parchment(18)
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	host.add_child(UiTheme.wood_backdrop())
	await process_frame
	var p := MiniWorkshop.new({}, MiniPackFolder.STAND_IN)
	UiTheme.overlay(host, p)
	await process_frame
	await process_frame
	var picks := [["outfit", "outfit/traveller"], ["head", "head/short"]]
	if mode == "chosen":
		var n = p.find_child("PackNotice", true, false)
		n.get_meta("try_folder").call(real)
		for i in 3:
			await process_frame
		picks = [["outfit", "outfit/fighter"], ["hair", "hair/hair-bob"]]
	p.spin = false
	p.yaw = 0.45
	for pick in picks:
		p.slot = pick[0]
		p._pick(pick[1])
	p.slot = "outfit"
	p._refresh_slots()
	p._fill_grid()
	p._aim()
	for i in 20:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(out)
	print("SHOT ", out, " ", img.get_size(), " pack ", p.dir.get_file(), " bodies ", p.pack.get("bodies", {}).size(),
		" outfits ", p.pack.get("parts", {}).keys().filter(func(k): return str(k).begins_with("outfit/")).size(),
		" notice ", p.find_child("PackNotice", true, false) != null)
	quit(0)
