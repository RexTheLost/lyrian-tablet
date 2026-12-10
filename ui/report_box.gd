class_name ReportBox
extends PanelContainer
## "Report a bug / suggestion": a box over any screen. Sends the text and some technical facts
## (version, platform, rules, screen, online role) to the relay's inbox; tools/fetch_reports.py
## turns them into issues in the private GitHub repo. Never sends chat or character data.

var kind := OptionButton.new()
var text := TextEdit.new()
var msg := Label.new()
var where := ""
var crash_box := CheckBox.new()     # only shown after a crash: send the end of that run's log?


## Open the box on `parent` (a full-screen Control). `screen` names where it was opened.
static func open(parent: Control, screen: String) -> ReportBox:
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.5)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	parent.add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.add_child(center)
	var box := ReportBox.new()
	box.where = screen
	center.add_child(box)
	return box


func _ready() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.13, 0.14, 0.18, 0.97)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(14)
	add_theme_stylebox_override("panel", sb)
	custom_minimum_size = Vector2(620, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	add_child(v)
	var h := Label.new()
	h.text = "Report a bug or suggest something"
	h.add_theme_font_size_override("font_size", 20)
	h.add_theme_color_override("font_color", Color("e2b55a"))
	v.add_child(h)
	kind.add_item("Bug: something is wrong")
	kind.add_item("Suggestion: an idea")
	v.add_child(kind)
	text.custom_minimum_size = Vector2(0, 180)
	text.placeholder_text = "What happened, or what would you like? (What did you do, what did you expect?)"
	text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	v.add_child(text)
	var note := Label.new()
	note.text = "Also sent: app version %s, %s, rules %s, screen \"%s\". No chat or character data." % [Updater.current_version(), OS.get_name(), _rules(), where]
	note.add_theme_color_override("font_color", Color("9aa0b4"))
	note.add_theme_font_size_override("font_size", 13)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(note)
	if AppLog.crash_tail() != "":
		crash_box.text = "Also send the end of the log from the last run, which closed unexpectedly"
		crash_box.button_pressed = true
		crash_box.tooltip_text = "The last 60 lines of %s: engine messages and errors only.\nYour home folder, account name and the program folder are replaced by <home>, <user> and <app>." % AppLog.crash_path().get_file()
		v.add_child(crash_box)
		var shown := TextEdit.new()      # exactly what would be sent, read-only
		shown.editable = false
		shown.text = AppLog.crash_tail()
		shown.custom_minimum_size = Vector2(0, 140)
		shown.add_theme_font_size_override("font_size", 11)
		shown.visible = false
		var peek := Button.new()
		peek.text = "Show what's sent"
		peek.flat = true
		peek.pressed.connect(func():
			shown.visible = not shown.visible
			peek.text = "Hide the log lines" if shown.visible else "Show what's sent")
		v.add_child(peek)
		v.add_child(shown)
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(msg)
	var row := HBoxContainer.new()
	v.add_child(row)
	var send := Button.new()
	send.text = "  Send  "
	send.pressed.connect(_send)
	row.add_child(send)
	var close := Button.new()
	close.text = "  Close  "
	close.pressed.connect(func(): get_parent().get_parent().queue_free())
	row.add_child(close)
	text.grab_focus.call_deferred()


static func _rules() -> String:
	return RulesData.latest_version()


func _send() -> void:
	var t := text.text.strip_edges()
	if t.length() < 3:
		msg.text = "Write a few words first."
		return
	msg.add_theme_color_override("font_color", Color("9aa0b4"))
	msg.text = "Sending…"
	var info := {"version": Updater.current_version(), "platform": OS.get_name(), "rules": _rules(), "screen": where,
		"online": _session().mode, "window": str(DisplayServer.window_get_size())}
	if OS.has_feature("quest"):
		info.platform = "Quest"
	elif Updater.platform() == "sheetmaker":
		info.platform = "Sheet Maker (Windows)"
	# online: where the connection stands (so a report says whether it ever connected)
	var n: Node = self
	while n and not ("net" in n):
		n = n.get_parent()
	if n and n.net:
		var net = n.net
		info.net = "%s, room %s, %s, peer %d, %d players, tokens %d: %s" % [net.role, net.link.code,
			"open" if net.link.open else "NOT open", int(net.link.my_id), net.peers.size(),
			n.state.tokens.size(), str(net.status_text).left(160)]
	var crash := AppLog.crash_tail() if crash_box.button_pressed else ""
	if crash != "":
		info.last_crash_log = crash      # the last run closed unexpectedly: the end of its log
	var body := JSON.stringify({"kind": "suggestion" if kind.selected == 1 else "bug", "text": t, "info": info,
		"test": OS.get_cmdline_user_args().has("--test-report")})
	var http := HTTPRequest.new()
	http.timeout = 15
	add_child(http)
	http.request(_session().relay() + "/report", PackedStringArray(["Content-Type: application/json"]), HTTPClient.METHOD_POST, body)
	var res: Array = await http.request_completed
	http.queue_free()
	var d = JSON.parse_string((res[3] as PackedByteArray).get_string_from_utf8()) if res.size() > 3 else null
	if int(res[0]) == HTTPRequest.RESULT_SUCCESS and typeof(d) == TYPE_DICTIONARY and d.get("ok", false):
		msg.add_theme_color_override("font_color", Color("7fcf8a"))
		msg.text = "Sent — thank you! (report #%d)" % int(d.get("id", 0))
		text.text = ""
	else:
		msg.add_theme_color_override("font_color", Color("ee7a6e"))
		msg.text = str(d.get("error", "")) if typeof(d) == TYPE_DICTIONARY and d.has("error") else "Couldn't send it (no connection?). Try again later."


## The Session autoload, looked up at run time (scripts compiled before autoloads can't name it).
static func _session() -> Node:
	return (Engine.get_main_loop() as SceneTree).root.get_node("Session")
