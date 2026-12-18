extends SceneTree
## PRIVATE TOOL (not the author's code). Two modes, both for the saved sample tables:
##   bake <in.json> <out.json>     bakes each listed mini again from its own recipe, with the parts pack
##                                 in LYRIAN_MINI_PACK. in: [{"id": "user:<hash>", "name": "..."}]
##   reopen <out.json> <table>...  opens each table the way the game does and checks every figure in it:
##                                 the model loads, is rigged, can be edited, and its moves really play
## Run by remake_samples.py, which swaps the ids in the tables and keeps the old files.

var rows := []
var bad := 0


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 3:
		printerr("remake_samples: bake <in.json> <out.json> | reopen <out.json> <table>...")
		quit(2)
		return
	if args[0] == "bake":
		_bake(JSON.parse_string(FileAccess.get_file_as_string(args[1])))
	else:
		for path in args.slice(2):
			await _reopen(path)
	var f := FileAccess.open(args[2] if args[0] == "bake" else args[1], FileAccess.WRITE)
	f.store_string(JSON.stringify(rows, " "))
	f.close()
	print("%s: %d passed, %d failed" % [args[0], rows.size() - bad, bad])
	quit(1 if bad or rows.is_empty() else 0)


func _bake(list: Array) -> void:
	var dir := OS.get_environment("LYRIAN_MINI_PACK")
	var pack := MiniAssembler.load_pack(dir)
	for e: Dictionary in list:
		var recipe := MiniWorkshop.recipe_of(str(e.id))
		recipe.pack = int(pack.get("pack_version", 0))
		var res := MiniParts.save_recipe(pack, dir, recipe, str(e.name))
		if res.has("error") or not res.skinned:
			bad += 1
			print("FAIL: ", e.name, " ", res.get("error", res.get("why", "")))
		rows.append({"old": str(e.id), "new": str(res.get("id", "")), "name": str(e.name), "body": str(recipe.get("body", "")), "tris": res.get("stats", {}).get("tris", 0)})


func _reopen(path: String) -> void:
	var table = load("res://ui/table/table.tscn").instantiate()
	root.add_child(table)
	await process_frame
	table.load_table(path)
	await process_frame
	for t in table.state.tokens:
		if str(t.get("mini", "")) == "":
			continue
		var mini := (table.token_nodes[int(t.id)] as Node3D).get_node_or_null("Mini") as TokenMini
		var recipe := MiniWorkshop.recipe_of(str(t.mini))
		var row := {"table": path.get_file(), "token": str(t.name), "id": str(t.mini), "body": str(recipe.get("body", "")), "plays": {}}
		var ok: bool = mini != null and mini.anim != null and not recipe.is_empty() \
			and "user:" + FileAccess.get_sha256(UserMinis.path(UserMinis.hash_of(str(t.mini)))).left(16) == str(t.mini)
		if ok:
			for role in ["idle", "walk", "attack", "hit", "down"]:
				var clip := str(mini.clips.get(role, ""))
				row.plays[role] = clip.get_slice("|", clip.get_slice_count("|") - 1)
				ok = ok and clip != "" and mini.anim.has_animation(clip)
			mini.attack()
			ok = ok and str(mini.anim.current_animation) == str(mini.clips.attack)
			mini.set_down(true)
			ok = ok and str(mini.anim.current_animation) == str(mini.clips.down)
		row.ok = ok
		rows.append(row)
		if not ok:
			bad += 1
			print("FAIL: ", path.get_file(), " ", t.name, " ", row.plays)
	table.queue_free()
	await process_frame
