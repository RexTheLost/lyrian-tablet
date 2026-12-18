extends Control
## Start screen: create a character or open the table.


var update_box: VBoxContainer
var updater: Updater


func _ready() -> void:
	Updater.cleanup()
	theme = UiTheme.parchment(18)
	if Session.sheet_maker:
		# Lyrian Sheet Maker: straight into the character creator
		Session.go.call_deferred("res://ui/creator/creator.tscn")
		return
	# launch option for checks and shortcuts:  "Lyrian Tablet.exe" -- --open=table  (or creator)
	for a in OS.get_cmdline_user_args():
		if a == "--open=table":
			Session.go.call_deferred("res://ui/table/table.tscn")
		elif a == "--open=creator":
			Session.go.call_deferred("res://ui/creator/creator.tscn")
		elif a == "--open=campaigns":
			Session.go.call_deferred("res://ui/campaign/campaign_menu.tscn")
		elif a == "--open=lobby":
			Session.go.call_deferred("res://ui/lobby/lobby.tscn")
	add_child(UiTheme.wood_backdrop())
	# short screens (phones: 600 tall) get smaller buttons, and the whole menu scrolls if it still
	# doesn't fit (e.g. with the update line showing) instead of running off the bottom
	var short := get_viewport_rect().size.y < 760
	var scroll := ScrollContainer.new()
	scroll.name = "MenuScroll"
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(center)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 4 if short else 10)
	center.add_child(outer)
	var panel := PanelContainer.new()
	outer.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6 if short else 12)
	panel.add_child(v)
	# title: wings above the name
	var wings := TextureRect.new()
	wings.texture = UiTheme.icon("angel-wings")
	wings.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	wings.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	wings.custom_minimum_size = Vector2(0, 30 if short else 54)
	wings.modulate = Color("8a5a1e")
	v.add_child(wings)
	var title := Label.new()
	title.theme_type_variation = "Title"
	title.text = "Lyrian Tablet"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var sub := Label.new()
	sub.theme_type_variation = "Subtitle"
	var rd := RulesData.open()
	sub.text = "A table for the Angel's Sword RPG"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	var rule := ColorRect.new()
	rule.color = Color(0.55, 0.38, 0.17, 0.5)
	rule.custom_minimum_size = Vector2(0, 2)
	v.add_child(rule)
	Session.mode = ""   # the menu's table is offline; "Play online" sets this
	Session.campaign = null
	# the four big choices: icon above a short name, with a one-line hint underneath
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 8 if short else 14)
	v.add_child(grid)
	var items := [["Characters", "swordman", "Make or edit a hero", "res://ui/creator/creator.tscn"],
			["Campaigns", "scroll-quill", "Saved games and parties", "res://ui/campaign/campaign_menu.tscn"],
			["Open the table", "round-table", "Play here on this device", "res://ui/table/table.tscn"],
			["Play online", "globe", "Host or join friends", "res://ui/lobby/lobby.tscn"]]
	# Quick Play: one wide button over the grid - a game the AI GM runs, straight away
	var qp := Button.new()
	qp.name = "QuickPlay"
	qp.text = "Quick Play (AI GM)"
	qp.icon = UiTheme.icon("perspective-dice-six-faces-random")
	qp.tooltip_text = "Jump into a game the AI GM runs: the adventure is built for you"
	qp.expand_icon = true
	qp.custom_minimum_size = Vector2(0, 52 if short else 64)
	qp.add_theme_font_size_override("font_size", 22)
	qp.add_theme_font_override("font", UiTheme.font("Cinzel", 600))
	qp.add_theme_constant_override("icon_max_width", 40)
	qp.pressed.connect(func(): Session.go("res://ui/quick/quick_play.tscn"))
	v.add_child(qp)
	v.move_child(qp, grid.get_index())
	var first: Button = qp
	for item in items:
		var b := Button.new()
		b.text = item[0]
		b.icon = UiTheme.icon(item[1])
		b.tooltip_text = item[2]
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.expand_icon = true
		b.custom_minimum_size = Vector2(240, 96 if short else 128)
		b.add_theme_font_size_override("font_size", 22)
		b.add_theme_font_override("font", UiTheme.font("Cinzel", 600))
		b.add_theme_constant_override("icon_max_width", 40 if short else 60)
		var path: String = item[3]
		b.pressed.connect(func(): Session.go(path))
		grid.add_child(b)
	# make a token mini: build it from parts, or from any picture (standee, 3D on a PC, or online with your own key)
	var mk := Button.new()
	mk.name = "MiniFromPicture"
	mk.text = "Make a mini"
	mk.icon = UiTheme.icon("chess-knight")
	mk.tooltip_text = "Build a mini from parts, or make one from a picture"
	mk.expand_icon = true
	mk.add_theme_constant_override("icon_max_width", 26)
	mk.custom_minimum_size = Vector2(0, 44 if short else 52)
	mk.add_theme_font_size_override("font_size", 18)
	mk.add_theme_font_override("font", UiTheme.font("Cinzel", 600))
	mk.pressed.connect(open_mini_chooser)
	v.add_child(mk)
	var small := HBoxContainer.new()
	small.add_theme_constant_override("separation", 14)
	small.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(small)
	var rep_b := Button.new()
	rep_b.text = "Report a bug"
	rep_b.icon = UiTheme.icon("quill-ink")
	rep_b.tooltip_text = "Send a bug report or a suggestion"
	rep_b.expand_icon = true
	rep_b.add_theme_constant_override("icon_max_width", 22)
	rep_b.custom_minimum_size = Vector2(160, 44)
	rep_b.pressed.connect(func(): ReportBox.open(self, "main menu"))
	var book_b := Button.new()
	book_b.name = "Rulebook"
	book_b.text = "Rulebook"
	book_b.icon = UiTheme.icon("book-cover")
	book_b.tooltip_text = "Read and search the rulebook, setting guide and keywords"
	book_b.expand_icon = true
	book_b.add_theme_constant_override("icon_max_width", 22)
	book_b.custom_minimum_size = Vector2(160, 44)
	book_b.pressed.connect(func(): RulebookView.open(self))
	small.add_child(book_b)
	small.add_child(rep_b)
	var quit := Button.new()
	quit.text = "Quit"
	quit.icon = UiTheme.icon("exit-door")
	quit.expand_icon = true
	quit.add_theme_constant_override("icon_max_width", 22)
	quit.custom_minimum_size = Vector2(160, 44)
	quit.pressed.connect(func(): get_tree().quit())
	small.add_child(quit)
	update_box = VBoxContainer.new()
	v.add_child(update_box)
	if AppLog.crashed_last_time and not _crash_noted:
		_crash_noted = true
		_menu_note("Lyrian Tablet closed unexpectedly last time. Its log was kept (logs/last-crash.log next to the program); if you send a bug report, the end of it goes along.")
	# keyboard / controller: D-pad or stick moves between buttons, A presses
	first.grab_focus()
	var hint := Label.new()
	hint.theme_type_variation = "OnWood"
	hint.text = "Rules %s  ·  version %s  ·  Controller: D-pad to choose, A to press" % [rd.version, Updater.current_version()]
	hint.add_theme_font_size_override("font_size", 14)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer.add_child(hint)
	_check_updates()


## "Make a mini": two big choices, the parts builder or the picture maker, in an overlay.
func open_mini_chooser() -> void:
	var short := get_viewport_rect().size.y < 760
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6 if short else 10)
	var head := Label.new()
	head.text = "Make a mini"
	head.add_theme_font_override("font", UiTheme.font("Cinzel", 600))
	head.add_theme_font_size_override("font_size", 22)
	v.add_child(head)
	var picks := []
	for c in [["Build from parts", "anvil", "Pick a body, outfit, hair and gear, then colour it"],
			["From a picture", "chess-knight", "Turn any picture into a standee or a 3D mini"]]:
		var b := Button.new()
		b.text = c[0]
		b.icon = UiTheme.icon(c[1])
		b.expand_icon = true
		b.add_theme_constant_override("icon_max_width", 34 if short else 44)
		b.custom_minimum_size = Vector2(380, 56 if short else 72)
		b.add_theme_font_size_override("font_size", 22)
		b.add_theme_font_override("font", UiTheme.font("Cinzel", 600))
		v.add_child(b)
		var line := Label.new()
		line.text = c[2]
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		line.add_theme_font_size_override("font_size", 15)
		v.add_child(line)
		picks.append(b)
	var close := UiTheme.button("Close", "", func(): pass)
	v.add_child(close)
	var shade := UiTheme.overlay(self, v)
	shade.name = "MiniChooser"
	picks[0].pressed.connect(func(): shade.queue_free(); open_parts_builder())
	picks[1].pressed.connect(func(): shade.queue_free(); open_picture_maker())
	close.pressed.connect(func(): shade.queue_free())
	picks[0].grab_focus.call_deferred()      # a controller lands on the first choice


## The parts builder (ui/mini_workshop/) in an overlay, the same one the mini picker opens. A mini
## saved there joins "My minis" and gets the same note as the picture maker.
func open_parts_builder() -> MiniWorkshop:
	var panel := MiniWorkshop.new()
	var shade := UiTheme.overlay(self, panel)
	shade.name = "PartsBuilder"
	var done := func():
		shade.queue_free()
		if panel.last_id != "":
			_menu_note("Saved to My minis. Pick it for a token in the table or the character creator.")
	panel.made.connect(func(_id: String): done.call())
	panel.closed.connect(done)
	return panel


## The picture-to-mini maker in an overlay (not a PopupPanel: the file dialog would close it). A made mini joins "My minis" (pick it in the
## table's or the creator's mini picker). Scrolls when the screen is short (phones).
func open_picture_maker() -> PictureMiniPanel:
	var v := VBoxContainer.new()
	var head := Label.new()
	head.text = "Make a mini from a picture"
	head.add_theme_font_override("font", UiTheme.font("Cinzel", 600))
	head.add_theme_font_size_override("font_size", 22)
	v.add_child(head)
	var panel := PictureMiniPanel.new()
	v.add_child(panel)
	var shade := UiTheme.overlay(self, v)
	shade.name = "PictureMaker"
	panel.made.connect(func(_id: String):
		shade.queue_free()
		_menu_note("Saved to My minis. Pick it for a token in the table or the character creator."))
	panel.closed.connect(func(): shade.queue_free())
	return panel


static var _crash_noted := false      # the crash note shows once per run


func _menu_note(text: String) -> void:
	for c in update_box.get_children():
		if c.name == "MiniNote":
			c.queue_free()
	var l := Label.new()
	l.name = "MiniNote"
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	update_box.add_child(l)


## Ask the relay once per run whether a newer build exists; offer it.
static var checked := false


func _check_updates() -> void:
	if checked or OS.get_cmdline_user_args().has("--no-update-check"):
		return
	checked = true
	updater = Updater.new()
	add_child(updater)
	var info := await updater.check()
	if not is_instance_valid(update_box):
		return
	var reinstall := false
	if info.is_empty():
		# phone / Quest: a quiet "Reinstall" lets you check the in-app installer works (or repair the app)
		if Updater.desktop() or updater.latest.is_empty() or not OS.has_feature("template"):
			return
		info = updater.latest
		reinstall = true
	var l := Label.new()
	if reinstall:
		l.text = "You have the newest version (%s)." % Updater.current_version()
	else:
		l.text = "Version %s is available (you have %s).%s" % [info.version, Updater.current_version(),
			("\n" + str(info.notes)) if str(info.get("notes", "")) != "" else ""]
	l.add_theme_color_override("font_color", Color("6b5232") if reinstall else Color("2f6b2a"))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var b := Button.new()
	b.text = "Reinstall it (tests the updater)" if reinstall else "Update now"
	b.custom_minimum_size = Vector2(0, 44)
	if reinstall:
		# one quiet line on phones: the text and its button side by side
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.text = "Reinstall"
		b.tooltip_text = "Reinstall this version (tests the updater, or repairs the app)"
		b.custom_minimum_size = Vector2(130, 36)
		row.add_child(l)
		row.add_child(b)
		update_box.add_child(row)
	else:
		l.custom_minimum_size.x = 480
		update_box.add_child(l)
	var go := func():
		b.disabled = true
		b.text = "Updating…"
		updater.progress.connect(func(t): l.text = t)
		var err := await updater.install(info)
		if err != "":
			l.text = err
			b.text = "Try again"
			b.disabled = false
	b.pressed.connect(go)
	if not reinstall:
		update_box.add_child(b)
	# automatic: a newer version starts downloading on its own (Windows restarts into it; Android
	# and Quest open the system installer, where you press Install). settings "auto_update": false
	# turns this off and leaves the button.
	if not reinstall and bool(Session.settings.get("auto_update", true)):
		l.text = "Version %s is out: downloading it now (you have %s)." % [info.version, Updater.current_version()]
		go.call()
