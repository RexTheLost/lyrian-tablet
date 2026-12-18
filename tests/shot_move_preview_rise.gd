extends SceneTree
## PRIVATE BUILD 2026-12-18 (move preview; code: Opus): a picture of the move outline next to a 10 ft rise.
## A token stands left of a band of raised ground (10 ft) with a gap at the bottom; the outline should
## stop at the rise and go round through the gap. Run in a real window, e.g.
##   Godot --position -16000,-16000 --path <game> --script res://tests/shot_move_preview_rise.gd -- <png>

func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	create_timer(120.0).timeout.connect(func():
		print("FAIL: timed out")
		quit(1))
	var args := OS.get_cmdline_user_args()
	var png := args[0] if args.size() > 0 else "user://move_preview_rise.png"
	root.size = Vector2i(1600, 900)
	var table: Node = load("res://ui/table/table.tscn").instantiate()
	root.add_child(table)
	for i in 8:
		await process_frame
	var m := BattleMap.new(16, 12)
	table.state.map = m
	var h := {}
	for x in range(6, 10):
		for y in range(0, 9):
			h["%d,%d" % [x, y]] = 10
	table.state.heights = h
	table.state.tokens = []
	var t: Dictionary = table.state.add_token({"name": "Mover", "kind": "npc", "side": "party", "cell": [2, 5],
		"size": "Medium", "hp": 10, "max_hp": 10, "speed": 10, "color": "#88aaff"})
	table._rebuild_map()
	table._rebuild_tokens()
	table.move_mode = "move"
	table.selected = int(t.id)
	table._recompute_reach()
	var across := 0
	for c in table.reach:
		if int(h.get("%d,%d" % [c.x, c.y], 0)) >= 10:
			across += 1
	print("squares offered on the 10 ft rise: ", across, " of ", table.reach.size() - 1)
	table.cam_pivot.position = Vector3(5.0, 0.1, 6.0)
	table.yaw = 0.0
	table.pitch = 1.2
	table.dist = 15.0
	table._update_camera()
	table.open_drawer("")      # the side drawer shut, so the whole outline shows
	for i in 10:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(png)
	print("shot ", png)
	quit(0)
