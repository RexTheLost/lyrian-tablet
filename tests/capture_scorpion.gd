extends SceneTree
## Screenshots the Creator's race and breakthrough steps for the homebrew Scorpionfolk (Girtablilu).
## Run on the hidden desktop:  python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_scorpion.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_scorpion"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	var scene: Control = load("res://ui/creator/creator.tscn").instantiate()
	root.add_child(scene)
	_run.call_deferred(scene)


func _run(ui) -> void:
	await process_frame
	var b: CharacterBuilder = ui.b
	b.name = "Girta"
	b.set_race("chimera")
	b.subrace_id = "scorpionfolk"
	b.add_breakthrough("girtablilu--scorpionfolk-")
	for i in ui.STEPS.size():
		var step := str(ui.STEPS[i]).to_lower()
		if not (step.contains("race") or step.contains("break") or step.contains("review") or step.contains("summary")):
			continue
		ui._show_step(i)
		for f in 6:
			await process_frame
		root.get_texture().get_image().save_png("%s/step%d_%s.png" % [out_dir, i + 1, step])
		print("shot ", i + 1, " ", step)
	print("size: ", b.size(), "  abilities: ", b.abilities().map(func(x): return str(b.rd.by_index(str(x)).get("name", ""))))
	quit(0)
