extends Node
## Autoload "Session": who you are online and how the table was opened.
## Settings live in settings.json next to the exe (saves/settings.json while developing).

var mode := ""            # "" offline, "host" (you are the GM), "join" (you are a player)
var code := ""            # room code to join / resume
var resume_key := ""      # host key when resuming a room
var sheet_path := ""      # the character a player brings
var settings := {}
var relay_override := ""  # tests / --relay=: a different relay for this run only (not saved)
var campaign: Campaign = null   # the open campaign (step 9), or null for a one-off table


var quick_party: Array = []   # Quick Play: the party's sheets, added to the table when the run opens
var sheet_maker := false   # running as Lyrian Sheet Maker (its own exe: feature tag 'sheetmaker', or --sheetmaker)
var vr: Node = null       # the Quest rig (vr/vr_rig.gd) while running in VR or --vrsim


func _ready() -> void:
	AppLog.start(Updater.current_version())      # logs/lyrian-tablet.log next to the exe
	var beat := Timer.new()                       # keeps this copy's log slot marked as taken
	beat.wait_time = AppLog.HEARTBEAT
	beat.autostart = true
	beat.timeout.connect(AppLog.heartbeat)
	add_child(beat)
	_move_old_data()
	load_settings()
	sheet_maker = OS.has_feature("sheetmaker") or OS.get_cmdline_user_args().has("--sheetmaker")
	if sheet_maker:
		get_window().title = "Lyrian Sheet Maker"
	vr = VrRig.start(self)
	if touch_ui():
		add_child(TouchScroll.new())   # finger-drag scrolling for every menu and list
	if vr == null:
		add_child(HoverText.new())     # cut-off labels / buttons show their full text on hover or tap
	get_tree().node_added.connect(_on_node_added)
	if OS.get_cmdline_user_args().has("--phone") and OS.get_name() != "Android":
		get_tree().root.content_scale_size = Vector2i(1067, 600)   # the phone layout (project.godot .android)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--relay="):
			relay_override = a.trim_prefix("--relay=")


func _exit_tree() -> void:
	AppLog.finish()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED and AppLog.instance:
		AppLog.instance._write(AppLog.CLEAN_END)     # a phone may close a paused app: that isn't a crash


## Every dropdown opens when the press is let go, not on the press itself. On a phone the touch
## scroller holds a tap back and delivers press + release together: a list that opened on the
## press caught that release and picked whatever was under the finger before you saw the list.
func _on_node_added(n: Node) -> void:
	if n is OptionButton or n is MenuButton:
		(n as BaseButton).action_mode = BaseButton.ACTION_MODE_BUTTON_RELEASE
	if n is Control:
		_tidy_text.call_deferred(n)


## No words cut off mid-way (0.23): buttons and labels that would clip their text wrap it onto
## more lines instead; a label marked one_line (status lines) ends in "…" with the full text on
## hover; text boxes wrap long lines; drop-downs that clip end in "…".
func _tidy_text(n) -> void:   # untyped: the node may be freed before this deferred call
	if not is_instance_valid(n):
		return
	if n is TextEdit:
		(n as TextEdit).wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	elif n is OptionButton:
		# a drop-down can't wrap: it no longer widens its panel to its longest choice; a long
		# pick ends in "…" (full text on hover, and the open list shows everything)
		var o := n as OptionButton
		if o.size_flags_horizontal & Control.SIZE_EXPAND:
			o.fit_to_longest_item = false
			o.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	elif n is MenuButton:
		if (n as Button).clip_text:
			(n as Button).text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	elif n is Button:
		var b := n as Button
		if b.clip_text or (b.size_flags_horizontal & Control.SIZE_EXPAND and b.icon == null and b.text.length() > 6):
			# clipped, or stretched to fill its row: long words go onto a second line
			b.clip_text = false
			b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	elif n is Label:
		var l := n as Label
		if l.clip_text:
			if l.has_meta("one_line"):
				l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			else:
				l.clip_text = false
				l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


## Phone controls: the Android app, or --phone on the PC (never the Quest app).
static func touch_ui() -> bool:
	if OS.has_feature("quest"):
		return false
	return OS.get_name() == "Android" or OS.get_cmdline_user_args().has("--phone")


## Open another screen (menu, creator, lobby, table). On Quest the screens live inside the VR
## rig's off-screen UI, so it loads them there.
func go(path: String) -> void:
	if vr:
		vr.load_scene(path)
	else:
		get_tree().change_scene_to_file(path)


## The app was called "Angel's Table" up to 0.27.0, so its own data folder (the built-in AI model)
## was app_userdata/Angel's Table. Move what's there into this name's folder once.
func _move_old_data() -> void:
	if OS.get_name() == "Android":
		return     # Android keeps the data by package name, which didn't change
	var now := OS.get_user_data_dir()
	var old := now.get_base_dir().path_join("Angel's Table")
	if now.get_file() == "Angel's Table" or not DirAccess.dir_exists_absolute(old):
		return
	DirAccess.make_dir_recursive_absolute(now)
	for d in DirAccess.get_directories_at(old):
		if not DirAccess.dir_exists_absolute(now.path_join(d)):
			DirAccess.rename_absolute(old.path_join(d), now.path_join(d))
	for f in DirAccess.get_files_at(old):
		if not FileAccess.file_exists(now.path_join(f)):
			DirAccess.rename_absolute(old.path_join(f), now.path_join(f))
	if DirAccess.get_directories_at(old).is_empty() and DirAccess.get_files_at(old).is_empty():
		DirAccess.remove_absolute(old)


## Where an exported app keeps its files: next to the exe on Windows, the app's own data folder
## on Android (an APK's install folder is read-only).
static func app_dir() -> String:
	if OS.get_name() == "Android":
		return OS.get_user_data_dir()
	return OS.get_executable_path().get_base_dir()


static func settings_path() -> String:
	if OS.has_feature("template"):
		return app_dir().path_join("settings.json")
	return ProjectSettings.globalize_path("res://saves/settings.json")


func load_settings() -> void:
	var d = JSON.parse_string(FileAccess.get_file_as_string(settings_path())) if FileAccess.file_exists(settings_path()) else null
	settings = d if typeof(d) == TYPE_DICTIONARY else {}
	if str(settings.get("player_key", "")) == "":
		# identifies this PC to a GM, so you get your character back when you rejoin
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		var k := ""
		for i in 20:
			k += "abcdefghjkmnpqrstuvwxyz23456789"[rng.randi_range(0, 30)]
		settings.player_key = k
		save_settings()


func save_settings() -> void:
	DirAccess.make_dir_recursive_absolute(settings_path().get_base_dir())
	var f := FileAccess.open(settings_path(), FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(settings, "\t"))
		f.close()


func player_name() -> String:
	return str(settings.get("name", "Player"))


func relay() -> String:
	if relay_override != "":
		return relay_override
	return str(settings.get("relay", NetLink.DEFAULT_RELAY))
