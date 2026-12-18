extends Control
## PRIVATE TEST LAUNCHER (not the author's code, not part of his game's flow). Opens straight onto
## the parts builder, with his theme, on a plain wood background. Nothing else is reachable from
## here: no menu, no table, no mini picker, no picture tool (so no download can start), no update
## check, no online play.
## The pack folder comes from "--pack=<folder>" after "--"; without it the bundled stand-in pack is used.

var pack_dir := MiniWorkshop.PACK_DIR
var said: Label


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--paint=defaults":
			MiniWorkshop.default_paint = "defaults"
		if a.begins_with("--pack="):
			var d := a.trim_prefix("--pack=")
			if FileAccess.file_exists(d.path_join("pack.json")):
				pack_dir = d
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = UiTheme.parchment(18)
	add_child(UiTheme.wood_backdrop())
	get_window().title = "Mini builder (private test copy)"
	get_window().mode = Window.MODE_MAXIMIZED
	_open({})


func _open(start: Dictionary) -> void:
	var panel := MiniWorkshop.new(start, pack_dir)
	var shade := UiTheme.overlay(self, panel)
	shade.color = Color(0, 0, 0, 0)
	# "Use this mini" has no table to go to here: the mini is saved and the builder stays open on it
	panel.made.connect(func(id: String):
		shade.queue_free()
		_open(MiniWorkshop.recipe_of(id)))
	panel.closed.connect(func(): get_tree().quit())
