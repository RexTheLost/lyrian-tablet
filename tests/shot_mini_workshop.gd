extends SceneTree
## PROTOTYPE ONLY. Pictures of the parts builder the way the game shows a panel: wood backdrop,
## parchment theme, UiTheme.overlay.
## usage: godot --path <proto> --script res://tests/shot_mini_workshop.gd -- <out_png> <w> <h> <mode>
## mode: panel | random | cloak | picker | picker_open | real_f | real_m   (real_* need a 5th argument: the pack folder)

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0]
	var w := int(args[1])
	var h := int(args[2])
	var mode: String = args[3]
	if args.has("--paint=defaults"):
		MiniWorkshop.default_paint = "defaults"
	root.size = Vector2i(w, h)
	_go.call_deferred(out, mode)


func _go(out: String, mode: String) -> void:
	await process_frame
	var host := Control.new()
	host.theme = UiTheme.parchment(18)
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	host.add_child(UiTheme.wood_backdrop())
	await process_frame
	var p: MiniWorkshop
	if mode.begins_with("picker"):
		var pargs := OS.get_cmdline_user_args()
		if pargs.size() > 4:
			MiniWorkshop.default_pack = pargs[4]
		var pk := MiniPicker.new(pargs[5] if pargs.size() > 5 else "")      # 6th argument: the mini to select
		UiTheme.overlay(host, pk)
		await process_frame
		if mode == "picker_open":
			p = pk.open_workshop_panel()
	else:
		var args := OS.get_cmdline_user_args()
		p = MiniWorkshop.new({}, args[4]) if args.size() > 4 else MiniWorkshop.new({})
		UiTheme.overlay(host, p)
	await process_frame
	await process_frame
	if p != null:
		p.spin = false
		p.yaw = 0.45
		if mode == "random":
			p.rng.seed = 7
			p._randomise()
		elif mode == "cloak":
			p.slot = "outfit"
			p._pick("outfit/traveller")
			p.slot = "head"
			p._pick("head/short")
			p.slot = "hand_r"
			p._pick("hand/staff")
			p.slot = "cloak"
			p._pick("cloak/fur_cape")
			p._refresh_slots()
			p._fill_grid()
		elif mode.begins_with("real"):
			if mode == "real_m":
				p.recipe.body = "std_m"
				p.body_opt.select(p._bodies.find("std_m"))
			var picks := [["hair", "hair/hair-bob"], ["cloak", "cloak/cape-fur"], ["outfit", "outfit/fighter"]]
			if mode == "real_m":
				picks = [["outfit", "outfit/armour_medium"], ["cloak", "cloak/cloak-hooded"], ["head", "head/hair-short"]]
			elif mode == "real_staff":      # the proof set: an item in the hand, the grip hand swapped in by the builder
				picks = [["hair", "hair/hair-bob"], ["ears", "ears/cat-ears"], ["cloak", "cloak/cloak-hooded"], ["outfit", "outfit/rogue"], ["hand_r", "hand/staff"]]
			elif mode == "real_wave3":
				picks = [["outfit", "outfit/rogue"], ["hair", "hair/hair-bob"], ["horns", "horns/horn-demon-long"], ["tail", "tail/tail-fox"], ["wings", "wings/wings-bat"], ["headgear", "headgear/travel-hat"], ["belt", "belt/utility-belt"], ["horns", "horns/horn-demon-long"]]
			elif mode == "real_sword":
				picks = [["outfit", "outfit/fighter"], ["hair", "hair/hair-ponytail"], ["hand_r", "hand/sword"], ["hand_l", "hand/staff"]]
			for pick in picks:
				p.slot = pick[0]
				p._pick(pick[1])
			p._refresh_slots()
			p._fill_grid()
		p._aim()
	for i in 20:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(out)
	print("SHOT ", out, " ", img.get_size())
	quit(0)
