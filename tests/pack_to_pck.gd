extends SceneTree
## PROTOTYPE ONLY. Weighs a parts pack as a Godot .pck: every file of the pack folder stored as it is
## under res://minipack/ (the builder reads the .glb files itself at run time, so they are not imported).
## usage: godot --headless --path <proto> --script res://tests/pack_to_pck.gd -- <pack_dir> <out.pck>
func _walk(d: String, out: Array) -> void:
	for f in DirAccess.get_files_at(d):
		out.append(d.path_join(f))
	for s in DirAccess.get_directories_at(d):
		_walk(d.path_join(s), out)

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var files := []
	_walk(a[0], files)
	var pk := PCKPacker.new()
	print("start ", pk.pck_start(a[1]))
	var total := 0
	for f in files:
		pk.add_file("res://minipack/" + str(f).substr(a[0].length() + 1), f)
		total += FileAccess.get_file_as_bytes(f).size()
	print("flush ", pk.flush())
	print("files %d, bytes in %d, pck bytes %d" % [files.size(), total, FileAccess.get_file_as_bytes(a[1]).size()])
	quit(0)
