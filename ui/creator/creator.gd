extends Control
## Character creation wizard. Seven steps in the rulebook's order; the bar at the bottom shows
## every budget live and what is still wrong with the current step. Saves to
## user://characters/<name>.json (the built sheet, with the choices inside so it can be reopened).

const STEPS := ["Race", "Stats", "Breakthroughs", "Classes", "Proficiencies", "Skills", "Equipment", "Review"]
const ERR_KEYS := ["race", "stats", "breakthroughs", "classes", "proficiencies", "skills", "equipment", "review"]
# parchment look (0.23): ink colours that read on parchment; the sidebar sits on dark wood
const C_WARN := Color("9a6a10")
const C_BG := Color("1b1d26")
const C_PANEL := Color("efe2c2")      # an unbought class step (lighter strip)
const C_CARD := Color("e0cb9b")       # a bought class step
const C_ACCENT := Color("8a5a1e")
const C_OK := Color("2f6b2a")
const C_BAD := Color("9c2a1c")
const C_DIM := Color("7a6446")
const C_WOOD_GOLD := Color("e2b55a")
const C_WOOD_DIM := Color("cdb88e")

var b: CharacterBuilder
var step := 0
var step_buttons: Array[Button] = []
var title_label: Label
var content: VBoxContainer
var scroll: ScrollContainer
var budget_label: RichTextLabel
var error_label: RichTextLabel
var back_btn: Button
var next_btn: Button
var selected_class := ""
var bt_filter := ""
var class_filter := ""
var class_tier := 0
var item_filter := ""
var item_type := ""
var show_unproficient := false   # Equipment: list gear the character can't use well
var status_msg := ""
# level-up mode (campaign spending, step 9): only the spending steps, Done hands the sheet back
const LEVELUP_STEPS := ["Breakthroughs", "Classes", "Skills", "Review"]
var levelup := false
var levelup_sheet := {}            # the sheet as it was when opened
var levelup_allow_new := false     # new classes allowed (during an interlude)
var levelup_done: Callable         # called with the new sheet, or {} for Cancel
var keep := {}                     # campaign state of a loaded sheet (injuries, materials...)
var file_path := ""                # the file this character was opened from / last saved to
var menu_btn_ref: Button


func _ready() -> void:
	b = CharacterBuilder.new()
	theme = _make_theme()
	_build_shell()
	_show_step(0)
	if Session.sheet_maker:
		_sheet_maker_update.call_deferred()


# ================================================================ shell

func _make_theme() -> Theme:
	var t := UiTheme.parchment(17)
	# cards on the parchment page are inset strips
	t.set_stylebox("panel", "PanelContainer", t.get_stylebox("panel", "Row"))
	return t


func _build_shell() -> void:
	add_child(UiTheme.wood_backdrop())
	var root := HBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 8)
	root.offset_left = 8
	root.offset_top = 8
	root.offset_right = -8
	root.offset_bottom = -8
	add_child(root)

	# sidebar (on the wood): the steps as wooden buttons
	var side_bg := PanelContainer.new()
	var ssb := StyleBoxFlat.new()
	ssb.bg_color = Color(0.1, 0.07, 0.04, 0.55)
	ssb.set_corner_radius_all(8)
	ssb.set_content_margin_all(12)
	side_bg.add_theme_stylebox_override("panel", ssb)
	side_bg.custom_minimum_size.x = 230
	root.add_child(side_bg)
	var side := VBoxContainer.new()
	side.add_theme_constant_override("separation", 6)
	side_bg.add_child(side)
	var logo := _label("Lyrian Sheet Maker" if Session.sheet_maker else "Lyrian Tablet", 24, C_WOOD_GOLD)
	logo.add_theme_font_override("font", UiTheme.font("Cinzel", 700))
	side.add_child(logo)
	side.add_child(_label("New character  ·  rules " + b.rd.version, 14, C_WOOD_DIM))
	side.add_child(HSeparator.new())
	for i in STEPS.size():
		var btn := Button.new()
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.toggle_mode = true
		btn.custom_minimum_size.y = 38
		btn.pressed.connect(_show_step.bind(i))
		side.add_child(btn)
		step_buttons.append(btn)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side.add_child(spacer)
	var menu_btn := Button.new()
	menu_btn.text = "Main menu"
	menu_btn.icon = UiTheme.icon("return-arrow")
	menu_btn.expand_icon = true
	menu_btn.add_theme_constant_override("icon_max_width", 20)
	if Session.sheet_maker:
		menu_btn.text = "Quit"
	menu_btn.pressed.connect(func():
		if levelup:
			levelup_done.call({})
		elif Session.sheet_maker:
			get_tree().quit()
		else:
			Session.go("res://ui/menu/menu.tscn"))
	side.add_child(menu_btn)
	menu_btn_ref = menu_btn
	var load_btn := Button.new()
	load_btn.text = "Open / import character"
	load_btn.tooltip_text = "Your saved characters, or import one: a Lyrian Tablet file or sheet PDF from elsewhere,\nthe official builder's .aschar.json, or the Lyrian Chronicles builder's JSON or PDF"
	load_btn.icon = UiTheme.icon("scroll-unfurled")
	load_btn.expand_icon = true
	load_btn.add_theme_constant_override("icon_max_width", 20)
	load_btn.pressed.connect(_open_load_dialog)
	side.add_child(load_btn)
	var book_btn := Button.new()
	book_btn.text = "Rulebook"
	book_btn.icon = UiTheme.icon("book-cover")
	book_btn.expand_icon = true
	book_btn.add_theme_constant_override("icon_max_width", 20)
	book_btn.pressed.connect(func(): RulebookView.open(self))
	side.add_child(book_btn)
	var new_btn := Button.new()
	new_btn.text = "Start over"
	new_btn.icon = UiTheme.icon("cycle")
	new_btn.expand_icon = true
	new_btn.add_theme_constant_override("icon_max_width", 20)
	new_btn.pressed.connect(func():
		b = CharacterBuilder.new(b.rd)
		keep = {}
		file_path = ""
		selected_class = ""
		_show_step(0))
	side.add_child(new_btn)
	if not levelup:
		var rnd_btn := Button.new()
		rnd_btn.name = "RandomChar"
		rnd_btn.text = "Random character"
		rnd_btn.icon = UiTheme.icon("perspective-dice-six-faces-random")
		rnd_btn.expand_icon = true
		rnd_btn.add_theme_constant_override("icon_max_width", 20)
		rnd_btn.pressed.connect(_random_dialog)
		side.add_child(rnd_btn)
		var blank_btn := Button.new()
		blank_btn.name = "PrintBlank"
		blank_btn.text = "Print a blank sheet"
		blank_btn.icon = UiTheme.icon("scroll-unfurled")
		blank_btn.expand_icon = true
		blank_btn.add_theme_constant_override("icon_max_width", 20)
		blank_btn.pressed.connect(func(): _print_dialog(true))
		side.add_child(blank_btn)
	if Session.sheet_maker:
		# the Sheet Maker has no main menu, so its bug report / suggestion box lives here
		var rep_btn := Button.new()
		rep_btn.name = "ReportBtn"
		rep_btn.text = "Report a bug / suggest"
		rep_btn.icon = UiTheme.icon("quill-ink")
		rep_btn.tooltip_text = "Send a bug report or a suggestion"
		rep_btn.expand_icon = true
		rep_btn.add_theme_constant_override("icon_max_width", 20)
		rep_btn.pressed.connect(func(): ReportBox.open(self, "sheet maker"))
		side.add_child(rep_btn)

	# main column
	var sheet := PanelContainer.new()
	sheet.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var parch := UiTheme._tex("parchment.png", 40, 18)
	sheet.add_theme_stylebox_override("panel", parch)
	root.add_child(sheet)
	var main := VBoxContainer.new()
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.add_theme_constant_override("separation", 0)
	sheet.add_child(main)
	var head := MarginContainer.new()
	for side_name in ["left", "right", "top"]:
		head.add_theme_constant_override("margin_" + side_name, 20)
	head.add_theme_constant_override("margin_bottom", 6)
	main.add_child(head)
	title_label = _label("", 28, Color("6e4415"))
	title_label.add_theme_font_override("font", UiTheme.font("Cinzel", 700))
	head.add_child(title_label)

	scroll = ScrollContainer.new()
	scroll.follow_focus = true   # controller focus scrolls into view
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	main.add_child(scroll)
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side_name in ["left", "right"]:
		pad.add_theme_constant_override("margin_" + side_name, 20)
	pad.add_theme_constant_override("margin_bottom", 20)
	scroll.add_child(pad)
	content = VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 10)
	pad.add_child(content)

	# bottom bar
	var bar_bg := PanelContainer.new()
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = Color(0.55, 0.38, 0.17, 0.14)
	bsb.border_color = Color(0.55, 0.38, 0.17, 0.45)
	bsb.border_width_top = 2
	bsb.set_content_margin_all(12)
	bar_bg.add_theme_stylebox_override("panel", bsb)
	main.add_child(bar_bg)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 16)
	bar_bg.add_child(bar)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(info)
	budget_label = _rich("")
	info.add_child(budget_label)
	error_label = _rich("")
	info.add_child(error_label)
	back_btn = Button.new()
	back_btn.text = "Back"
	back_btn.icon = UiTheme.icon("return-arrow")
	back_btn.expand_icon = true
	back_btn.add_theme_constant_override("icon_max_width", 20)
	back_btn.custom_minimum_size = Vector2(120, 44)
	back_btn.pressed.connect(func(): _show_step(step - 1))
	bar.add_child(back_btn)
	next_btn = Button.new()
	next_btn.text = "Next"
	next_btn.icon = UiTheme.icon("next-button")
	next_btn.expand_icon = true
	next_btn.add_theme_constant_override("icon_max_width", 20)
	next_btn.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	next_btn.custom_minimum_size = Vector2(120, 44)
	next_btn.pressed.connect(func(): _show_step(step + 1))
	bar.add_child(next_btn)
	CreatorMini.attach(self, root)      # PRIVATE BUILD 2026-12-17 (builder pieces; Claude Opus): the live mini beside the steps


func _show_step(i: int) -> void:
	if levelup and not LEVELUP_STEPS.has(STEPS[clampi(i, 0, STEPS.size() - 1)]):
		var dir := 1 if i >= step else -1
		while i >= 0 and i < STEPS.size() and not LEVELUP_STEPS.has(STEPS[i]):
			i += dir
		if i < 0 or i >= STEPS.size():
			i = step
	step = clampi(i, 0, STEPS.size() - 1)
	for c in content.get_children():
		c.queue_free()
	title_label.text = "%d. %s" % [step + 1, STEPS[step]]
	call("_step_" + STEPS[step].to_lower())
	scroll.scroll_vertical = 0
	_refresh()
	if pad_active:
		await get_tree().process_frame
		var list := _focusables(content)
		if not list.is_empty():
			list[0].grab_focus()
		else:
			step_buttons[step].grab_focus()


## Rebuild the current step but keep the scroll position (and, for controllers, the focus).
func _rebuild() -> void:
	var y := scroll.scroll_vertical
	var fo := get_viewport().gui_get_focus_owner()
	var focus_idx := _focusables(content).find(fo)
	var caret := (fo as LineEdit).caret_column if fo is LineEdit else -1     # typing in a search box keeps going at the end
	for c in content.get_children():
		c.queue_free()
	call("_step_" + STEPS[step].to_lower())
	_refresh()
	await get_tree().process_frame
	scroll.scroll_vertical = y
	if focus_idx >= 0:
		var list := _focusables(content)
		if not list.is_empty():
			var f: Control = list[clampi(focus_idx, 0, list.size() - 1)]
			f.grab_focus()
			if caret >= 0 and f is LineEdit:
				(f as LineEdit).caret_column = caret
			await get_tree().process_frame
			scroll.scroll_vertical = y


# ================================================================ controller
## Menus use Godot's built-in focus navigation (D-pad / left stick + A). On top of that:
## LB / RB = previous / next step, B = jump to the step list, D-pad left/right on a number box
## changes its value.

var pad_active := false


func _focusables(n: Node) -> Array[Control]:
	var out: Array[Control] = []
	# a SpinBox's text box is an internal child that get_children() leaves out
	var kids: Array = [(n as SpinBox).get_line_edit()] if n is SpinBox else n.get_children()
	for c in kids:
		if c.is_queued_for_deletion():
			continue
		if c is Control and (c as Control).is_visible_in_tree() and (c as Control).focus_mode == Control.FOCUS_ALL:
			out.append(c)
		out.append_array(_focusables(c))
	return out


func _input(ev: InputEvent) -> void:
	if ev is InputEventMouseMotion and (ev as InputEventMouseMotion).relative.length() > 2.0:
		pad_active = false
		return
	if ev is InputEventJoypadMotion and absf((ev as InputEventJoypadMotion).axis_value) > 0.4:
		_pad_wake()
		return
	if not (ev is InputEventJoypadButton) or not ev.pressed:
		return
	_pad_wake()
	if get_viewport().gui_get_focus_owner() is LineEdit and (get_viewport().gui_get_focus_owner() as LineEdit).get_parent() is SpinBox \
			and ev.button_index in [JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT]:
		var sp := (get_viewport().gui_get_focus_owner() as LineEdit).get_parent() as SpinBox
		sp.value += sp.step * (1 if ev.button_index == JOY_BUTTON_DPAD_RIGHT else -1)
		get_viewport().set_input_as_handled()
		return
	match ev.button_index:
		JOY_BUTTON_LEFT_SHOULDER:
			_show_step(step - 1)
			get_viewport().set_input_as_handled()
		JOY_BUTTON_RIGHT_SHOULDER:
			_show_step(step + 1)
			get_viewport().set_input_as_handled()
		JOY_BUTTON_B:
			if not _popup_open():
				step_buttons[step].grab_focus()
				get_viewport().set_input_as_handled()


## Right stick scrolls the page.
func _process(delta: float) -> void:
	var pads := Input.get_connected_joypads()
	var dev: int = pads[0] if not pads.is_empty() else 0
	var v := Input.get_joy_axis(dev, JOY_AXIS_RIGHT_Y)
	if absf(v) > 0.2:
		scroll.scroll_vertical += int(signf(v) * (absf(v) - 0.2) / 0.8 * 1400.0 * delta)


func _pad_wake() -> void:
	if pad_active:
		return
	pad_active = true
	if get_viewport().gui_get_focus_owner() == null:
		var list := _focusables(content)
		(list[0] if not list.is_empty() else step_buttons[step]).grab_focus()


func _popup_open() -> bool:
	for c in get_children():
		if c is Window and (c as Window).visible:
			return true
	return false


func _refresh() -> void:
	CreatorMini.changed(self)      # PRIVATE BUILD 2026-12-17 (builder pieces; Claude Opus): rebuilds only when the mini really changed
	var errs := b.all_errors()
	for i in STEPS.size():
		var ok: bool = errs[ERR_KEYS[i]].is_empty()
		step_buttons[i].text = "%s  %d. %s" % ["✓" if ok else "•", i + 1, STEPS[i]]
		step_buttons[i].button_pressed = i == step
		step_buttons[i].add_theme_color_override("font_color", Color("a8e09a") if ok else UiTheme.PARCH_TEXT)
	var col := func(v: int, txt: String) -> String:
		return "[color=#%s]%s[/color]" % [(C_BAD if v < 0 else C_ACCENT).to_html(false), txt]
	budget_label.text = "Breakthrough EXP %s    Class EXP %s    Interlude Points %s    Skill points %s    Clim %s    Burden %s    Spirit Core %d" % [
		col.call(b.breakthrough_exp_left(), str(b.breakthrough_exp_left())),
		col.call(b.class_exp_left(), "%d / %d" % [b.class_exp_left(), b.class_exp_budget()]),
		col.call(b.ip_left(), str(b.ip_left())),
		col.call(10 - b.free_skill_points_spent(), str(10 - b.free_skill_points_spent())),
		col.call(b.clim_left(), str(b.clim_left())),
		col.call(b.burden_limit() - b.burden(), "%d / %d" % [b.burden(), b.burden_limit()]),
		b.spirit_core()]
	if not levelup and has_extras():
		budget_label.text = "Breakthrough EXP %s    Class EXP %s    Earned EXP left %s    Interlude Points %s    Skill points %s    Clim %s    Burden %s    Spirit Core %d" % [
			str(b.breakthrough_exp_left()), "%d / %d" % [b.class_exp_left(), b.class_exp_budget()],
			col.call(b.earned_exp_left(), str(b.earned_exp_left())),
			col.call(b.ip_left() + int(b.awards.get("ip", 0)), str(b.ip_left() + int(b.awards.get("ip", 0)))),
			col.call(10 - b.free_skill_points_spent(), str(10 - b.free_skill_points_spent())),
			col.call(b.clim_left(), str(b.clim_left())),
			col.call(b.burden_limit() - b.burden(), "%d / %d" % [b.burden(), b.burden_limit()]),
			b.spirit_core()]
	if levelup:
		var ip_have := b.ip_left() + int(b.awards.get("ip", 0))
		budget_label.text = "Level up %s:  EXP to spend %s    Interlude Points %s    Spirit Core %d" % [b.name,
			col.call(b.earned_exp_left() + maxi(0, b.class_exp_left()), str(b.earned_exp_left() + maxi(0, b.class_exp_left()))),
			col.call(ip_have, str(ip_have)), b.spirit_core()]
	var cur: Array = errs[ERR_KEYS[step]]
	if status_msg != "":
		error_label.text = "[color=#%s]%s[/color]" % [C_OK.to_html(false), status_msg]
		status_msg = ""
	elif cur.is_empty():
		error_label.text = "[color=#%s]This step is complete.[/color]" % C_OK.to_html(false)
	else:
		error_label.text = "[color=#%s]%s[/color]" % [C_BAD.to_html(false), "   ".join(cur)]
	if STEPS[step] == "Equipment" and status_msg == "":
		var warns := b.equipment_warnings()
		if not warns.is_empty():
			error_label.text += "   [color=#%s]%s[/color]" % [C_WARN.to_html(false), "   ".join(warns)]
	back_btn.disabled = step == 0
	next_btn.disabled = step == STEPS.size() - 1


# ================================================================ widgets

## Short labels never wrap (a wrapping label inside a row collapses to one letter per line);
## long hint text (over 80 characters) wraps, and must sit directly in a column.
func _label(t: String, size := 16, color := UiTheme.INK_BROWN) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if t.length() > 80:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


## wrap=false for one-line text placed in a row next to buttons.
func _rich(bb: String, size := 15, wrap := true) -> RichTextLabel:
	var r := RichTextLabel.new()
	if not wrap:
		r.autowrap_mode = TextServer.AUTOWRAP_OFF
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.text = bb
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_theme_font_size_override("normal_font_size", size)
	r.add_theme_font_size_override("bold_font_size", size)
	return r


func _heading(t: String) -> Label:
	var l := _label(t, 20, Color("6e4415"))
	l.add_theme_font_override("font", UiTheme.font("Cinzel", 600))
	return l


func _card() -> VBoxContainer:
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	return v


func _option(items: Array, current, labels: Array = []) -> OptionButton:
	var o := OptionButton.new()
	o.add_item("— choose —")
	o.set_item_metadata(0, "")
	for i in items.size():
		o.add_item(str(labels[i]) if not labels.is_empty() else str(items[i]).capitalize())
		o.set_item_metadata(i + 1, items[i])
		if items[i] == current:
			o.select(i + 1)
	return o


func _spin(value: int, lo: int, hi: int) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.value = value
	s.custom_minimum_size.x = 90
	return s


## Long rulebook text: shown cut to n characters with a "more" hint; hovering it (or a tap on a
## phone) expands it to the full text, moving the pointer away folds it again.
func _more(full: String, n: int, size := 14, color := Color(-1, 0, 0)) -> Control:
	full = full.strip_edges()
	var wrap_c := func(t: String) -> String:
		return t if color.r < 0 else "[color=#%s]%s[/color]" % [color.to_html(false), t]
	if full.length() <= n:
		return _rich(wrap_c.call(full), size)
	# cut short, with a "More" button in the bottom-right corner (user's request 2026-12-03)
	return ExpandText.make(wrap_c.call(full), wrap_c.call(_short(full, n)), size)


func _short(t: String, n := 320) -> String:
	t = t.strip_edges()
	return t if t.length() <= n else t.substr(0, n).rstrip(" ") + "…"


## Rulebook text with the site's broken apostrophes put back.
func _tx(entry: Dictionary, field: String) -> String:
	return CharacterBuilder.text_of(entry, field).replace("�", "’")


func _ability_text(index_id: String) -> String:
	var a := b.rd.by_index(index_id)
	if a.is_empty():
		return "[i]unknown ability[/i]"
	var cost := []
	for k in [["apCost", "AP"], ["rpCost", "RP"], ["manaCost", "Mana"]]:
		if str(a.get(k[0], "")) != "":
			cost.append("%s %s" % [a[k[0]], k[1]])
	var line := "[b]%s[/b]" % a.name
	var meta := []
	if not cost.is_empty():
		meta.append(", ".join(cost))
	if str(a.get("range", "")) != "":
		meta.append(a.range)
	if str(a.get("keywords", "")) != "":
		meta.append(str(a.keywords).replace(",", ", "))
	if not meta.is_empty():
		line += "  [color=#%s]%s[/color]" % [C_DIM.to_html(false), "  ·  ".join(meta)]
	var body := _tx(a, "description")
	if body == "":   # key abilities list their effects as benefit1..4
		var parts := []
		for k in ["benefit1", "benefit2", "benefit3", "benefit4"]:
			if _tx(a, k) != "":
				parts.append(_tx(a, k))
		body = "\n".join(parts)
	if not str(a.get("requirement", "")).strip_edges() in ["", "-", "None"]:
		body = "[i]Requires: %s[/i]\n%s" % [_tx(a, "requirement"), body]
	return line + "\n" + body


# ================================================================ 1. race

func _step_race() -> void:
	if not levelup:
		_established_row()
	var races: Array = b.rd.get_list("primary_races")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	content.add_child(row)
	for rr in races:
		var btn := Button.new()
		btn.text = "  %s  " % rr.name
		btn.toggle_mode = true
		btn.button_pressed = rr.primaryRaceId == b.race_id
		btn.custom_minimum_size.y = 40
		var rid: String = rr.primaryRaceId
		btn.pressed.connect(func():
			b.set_race(rid)
			_rebuild())
		row.add_child(btn)
	var r := b.race()
	if r.is_empty():
		content.add_child(_label("Pick one of the five primary races.", 16, C_DIM))
		return
	var c := _card()
	c.add_child(_rich("[b]Attributes:[/b] %s\n[b]Skills:[/b] %s\n[b]Proficiencies:[/b] %s%s" % [
		_tx(r, "attributes"), _tx(r, "skills"), _tx(r, "proficiencies"),
		("\n[b]Ambition:[/b] " + _tx(r, "ambition")) if _tx(r, "ambition") != "" else ""]))
	c.add_child(_rich("[b]Size:[/b] %s   (weapon, language and other proficiency picks are in step 5)" % b.size(), 14))
	c.add_child(_more(_tx(r, "description"), 700, 14, C_DIM))

	if b.is_human():
		var hc := _card()
		hc.add_child(_heading("Human: choose your +1 stats"))
		var hrow := HBoxContainer.new()
		hc.add_child(hrow)
		hrow.add_child(_label("+1 main stat "))
		var om := _option(RulesConst.MAIN_STATS, b.race_main_choice)
		om.item_selected.connect(func(i): b.race_main_choice = om.get_item_metadata(i); _refresh())
		hrow.add_child(om)
		hrow.add_child(_label("    +1 sub stat "))
		var os := _option(RulesConst.SUB_STATS, b.race_sub_choice)
		os.item_selected.connect(func(i): b.race_sub_choice = os.get_item_metadata(i); _refresh())
		hrow.add_child(os)

	var sc := _card()
	sc.add_child(_heading("Racial skill points (+5)"))
	var opts := b.race_skill_options()
	var o := _option(opts, b.race_skill, opts)
	o.item_selected.connect(func(i): b.race_skill = o.get_item_metadata(i); _refresh())
	sc.add_child(o)

	if b.needs_subrace():
		var subc := _card()
		subc.add_child(_heading("Sub-race"))
		var subs := b.subraces_for(r.name)
		var so := _option(subs.map(func(x): return x.ancestryId), b.subrace_id, subs.map(func(x): return x.name))
		so.item_selected.connect(func(i): b.subrace_id = so.get_item_metadata(i); _rebuild())
		subc.add_child(so)
		var sr := b.subrace()
		if not sr.is_empty():
			subc.add_child(_more(_tx(sr, "description"), 600, 14, C_DIM))
			for ti in 3:
				var tk := "trait%d" % (ti + 1)
				if str(sr.get(tk, "")) != "":
					subc.add_child(_rich("[b]Trait %s:[/b] " % ["I", "II", "III"][ti] + _ability_text(sr[tk])))
			if b.has_true_ability("ryujin-s-mastery"):
				var rrow := HBoxContainer.new()
				rrow.add_child(_rich("Ryujin's Mastery element:"))
				var els := CharacterBuilder.RYUJIN_ELEMENTS
				var ro := _option(els, b.ryujin, els.map(func(x): return "Ice" if x == "frost" else str(x).capitalize()))
				ro.item_selected.connect(func(i): b.ryujin = ro.get_item_metadata(i); _refresh())
				rrow.add_child(ro)
				subc.add_child(rrow)

	if b.is_demon():
		var dc := _card()
		dc.add_child(_heading("Demon clan"))
		var keys := CharacterBuilder.CLAN_KEYS.filter(func(k): return str(r.get(k, {}).get("text", "")) != "")
		var names := keys.map(func(k): return "%s — %s" % ["None" if k == "none" else (k.capitalize() if k != "d" else "D'"), str(r[k].text).split(" - ")[0]])
		var co := _option(keys, b.clan, names)
		co.item_selected.connect(func(i):
			var free_before := b.free_class_id()
			b.clan = co.get_item_metadata(i)
			if free_before != "" and free_before != b.free_class_id():
				b.set_class_steps(free_before, 0)
			_rebuild())
		dc.add_child(co)
		var ce := b.clan_entry()
		if not ce.is_empty():
			dc.add_child(_rich(str(ce.text)))
			dc.add_child(_rich(_ability_text(ce.ability)))

	var ac := _card()
	ac.add_child(_heading("Racial abilities"))
	for k in ["ability1", "ability2"]:
		if str(r.get(k, "")) != "":
			ac.add_child(_rich(_ability_text(r[k])))


# ================================================================ 2. stats

func _step_stats() -> void:
	for group in [["Main stats (5, 4, 4, 3)", RulesConst.MAIN_STATS, RulesConst.MAIN_ARRAY, b.main],
			["Sub stats (5, 4, 3, 2, 1)", RulesConst.SUB_STATS, RulesConst.SUB_ARRAY, b.sub]]:
		var c := _card()
		c.add_child(_heading(group[0]))
		var grid := GridContainer.new()
		grid.columns = 3
		grid.add_theme_constant_override("h_separation", 18)
		c.add_child(grid)
		var values: Array = group[2].duplicate()
		values.sort()
		values.reverse()
		var uniq := []
		for v in values:
			if not uniq.has(v):
				uniq.append(v)
		grid.columns = 4
		var bonus := b.race_stat_bonus()
		var ch_now := b.build()
		for s in group[1]:
			grid.add_child(_label(s.capitalize(), 17))
			var row := HBoxContainer.new()
			row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			grid.add_child(row)
			# what the stat does (rulebook) and what it adds up to right now
			var desc := _rich("[color=#%s]%s[/color]\n[color=#%s]%s[/color]" % [C_DIM.to_html(false),
				_stat_rule_text(s), C_ACCENT.to_html(false), _stat_effect_text(s, ch_now)], 14)
			desc.custom_minimum_size.x = 640 if get_viewport_rect().size.x > 1300 else 250   # phone layout: narrower, wraps
			for v in uniq:
				var btn := Button.new()
				btn.text = " %d " % v
				btn.toggle_mode = true
				btn.button_pressed = group[3][s] == v
				var dict: Dictionary = group[3]
				btn.pressed.connect(func():
					dict[s] = v if dict[s] != v else 0
					_rebuild())
				row.add_child(btn)
			grid.add_child(_label(("+%d race" % bonus[s]) if bonus.has(s) else "", 14, C_ACCENT))
			grid.add_child(desc)
	var ch := b.build()
	var d := _card()
	d.add_child(_heading("Derived (with race bonus, before classes and armour)"))
	d.add_child(_rich("HP [b]%d[/b]    Mana [b]%d[/b]    RP [b]%d[/b]    AP [b]%d[/b]    Evasion [b]%d[/b]    Dodge [b]%d[/b]    Guard [b]%d[/b]    Potency [b]%d[/b]    Save [b]+%d[/b]    Initiative [b]+%d[/b]    Speed [b]%d ft[/b]" % [
		ch.max_hp(), ch.max_mana(), ch.max_rp(), ch.max_ap(), ch.evasion(), ch.evasion() + 13,
		ch.guard(), ch.potency(), ch.save_bonus(), ch.initiative(), ch.speed()]))


## The rulebook's own line for a stat ("Power: Increases the damage dealt ...").
func _stat_rule_text(s: String) -> String:
	var txt := b.rd.text("rulebook")
	# only look in the stats section ("Main Stats (5, 4, 4, 3)" ... "Derived Stats"); monster
	# stat lines further down also start with "Power:"
	var from := txt.find("Main Stats (")
	var to := txt.find("Derived Stats", from)
	if from >= 0:
		txt = txt.substr(from, (to - from) if to > from else -1)
	var m := RegEx.create_from_string("(?m)^%s: (.+)$" % s.capitalize()).search(txt)
	if not m:
		return ""
	var line := m.get_string(1).strip_edges()
	# sub stat lines start by restating the name ("Fitness is your physical fitness. It affects ...")
	return line


## What the stat currently contributes, in numbers.
func _stat_effect_text(s: String, ch: Character) -> String:
	var v := ch.stat(s)
	match s:
		"power":
			return "Now: Light attack 2d4+%d, Heavy 4d6+%d, max Mana %d" % [v, v * 2, ch.max_mana()]
		"focus":
			return "Now: accuracy +%d (Precise +%d), Potency %d (what enemies save against)" % [v, v * 2, ch.potency()]
		"agility":
			return "Now: Evasion %d (Dodge %d), RP %d, initiative %+d" % [ch.evasion(), ch.evasion() + 13, ch.max_rp(), ch.initiative()]
		"toughness":
			return "Now: HP %d, Guard %d, Block %d, saves +%d" % [ch.max_hp(), ch.guard(), ch.block_guard(), ch.save_bonus()]
	var skills := []
	for sk in RulesConst.SKILLS:
		if RulesConst.SKILLS[sk] == s:
			skills.append(sk)
	return "Now: +%d to %s" % [v, ", ".join(skills)]


# ================================================================ 3. breakthroughs

func _step_breakthroughs() -> void:
	content.add_child(_label("300 EXP for breakthroughs only. Unspent breakthrough EXP is lost after creation. Effects that apply at creation (extra Clim, stats, skill points, Mana) are added to your character automatically.", 15, C_DIM))
	var search := LineEdit.new()
	search.placeholder_text = "Search breakthroughs…"
	search.text = bt_filter
	search.text_changed.connect(func(t): bt_filter = t; _rebuild())
	content.add_child(search)
	var match_filter := func(bt: Dictionary) -> bool:
		var hay: String = (bt.name + " " + _tx(bt, "description") + " " + _tx(bt, "requirements")).to_lower()
		return bt_filter == "" or bt_filter.to_lower() in hay

	# taken
	if not b.breakthroughs.is_empty():
		content.add_child(_heading("Taken"))
		for i in b.breakthroughs.size():
			_bt_taken_card(i)

	# available / locked
	var avail := []
	var locked := []
	var list: Array = b.rd.get_list("breakthroughs").duplicate()
	list.sort_custom(func(x, y): return x.name < y.name)
	for bt in list:
		if b.breakthroughs.has(bt.breakthroughId) or not match_filter.call(bt):
			continue
		var r := b.requirement_status(bt.breakthroughId)
		(locked if r.status == "no" else avail).append([bt, r])
	content.add_child(_heading("Available (%d)" % avail.size()))
	for pair in avail:
		_bt_offer_card(pair[0], pair[1], false)
	var tog := Button.new()
	tog.text = ("▾ Hide" if bt_show_locked else "▸ Show") + " %d you don't meet the requirements for yet" % locked.size()
	tog.alignment = HORIZONTAL_ALIGNMENT_LEFT
	tog.pressed.connect(func(): bt_show_locked = not bt_show_locked; _rebuild())
	content.add_child(tog)
	if bt_show_locked:
		for pair in locked:
			_bt_offer_card(pair[0], pair[1], true)


var bt_show_locked := false


## Plain-language summary of what a breakthrough adds at creation.
func _bt_effect_text(id: String) -> String:
	var fx := b.bt_effects(id)
	var parts := []
	if fx.has("clim"):
		parts.append("+%d Clim to spend now" % fx.clim)
	if fx.has("class_exp"):
		parts.append("%d class EXP now (double EXP later)" % fx.class_exp)
	if fx.has("mana"):
		parts.append("+%d max Mana" % fx.mana)
	if fx.has("initiative"):
		parts.append("+%d initiative" % fx.initiative)
	if fx.has("speed"):
		parts.append("+%d ft speed" % fx.speed)
	if fx.has("main"):
		parts.append("+1 main stat (your choice)")
	if fx.has("sub"):
		parts.append("+1 sub stat (your choice)")
	if fx.has("skill_points"):
		parts.append("%d skill point%s (your choice)" % [fx.skill_points, "" if fx.skill_points == 1 else "s"])
	if fx.has("language"):
		parts.append("a language (your choice)")
	return ", ".join(parts)


func _bt_offer_card(bt: Dictionary, r: Dictionary, dim: bool) -> void:
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if dim:
		p.modulate = Color(1, 1, 1, 0.5)
	content.add_child(p)
	var c := VBoxContainer.new()
	p.add_child(c)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	c.add_child(row)
	var take := Button.new()
	take.text = "Take  (%s EXP)" % bt.cost
	take.disabled = dim
	var bid: String = bt.breakthroughId
	take.pressed.connect(func(): b.add_breakthrough(bid); _rebuild())
	row.add_child(take)
	if dim:
		var gm := Button.new()
		gm.text = "GM allows it"
		gm.tooltip_text = "Take it anyway: your GM has allowed it although the requirement isn't met"
		gm.pressed.connect(func():
			b.add_breakthrough(bid)
			b.bt_choice(b.breakthroughs.size() - 1).gm_ok = true
			_rebuild())
		row.add_child(gm)
	row.add_child(_rich("[b]%s[/b]" % bt.name, 16, false))
	if dim:
		c.add_child(_rich("[color=#%s]Not yet: %s[/color]" % [C_BAD.to_html(false), r.why], 14))
	elif r.status == "gm":
		c.add_child(_rich("[color=#%s]Your GM decides: %s[/color]" % [C_WARN.to_html(false), _tx(bt, "requirements")], 14))
	elif _tx(bt, "requirements") not in ["", "-"]:
		c.add_child(_rich("[i][color=#%s]Requires: %s (met)[/color][/i]" % [C_DIM.to_html(false), _tx(bt, "requirements")], 14))
	var fx := _bt_effect_text(bid)
	if fx != "":
		c.add_child(_rich("[color=#%s]At creation: %s[/color]" % [C_OK.to_html(false), fx], 14))
	c.add_child(_more(_tx(bt, "description"), 400))


func _bt_taken_card(i: int) -> void:
	var id: String = b.breakthroughs[i]
	var bt := b.breakthrough(id)
	var c := _card()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	c.add_child(row)
	var rm := Button.new()
	rm.text = "Remove"
	rm.pressed.connect(func(): b.remove_breakthrough_at(i); _rebuild())
	row.add_child(rm)
	if b.can_repeat(id):
		var again := Button.new()
		again.text = "Take again (%s EXP)" % bt.cost
		again.pressed.connect(func(): b.add_breakthrough(id); _rebuild())
		row.add_child(again)
	row.add_child(_rich("[b]%s[/b]  [color=#%s](%s EXP)[/color]" % [bt.get("name", id), C_DIM.to_html(false), bt.get("cost", "?")], 16, false))
	var r := b.requirement_status(id, i)
	if r.status == "no" and bool(b.bt_choice(i).get("gm_ok", false)):
		c.add_child(_rich("[color=#%s]Your GM allowed it (needs %s).[/color]" % [C_WARN.to_html(false), r.why], 14))
	elif r.status == "no":
		c.add_child(_rich("[color=#%s]Requirement not met: %s[/color]" % [C_BAD.to_html(false), r.why], 14))
	elif r.status == "gm":
		c.add_child(_rich("[color=#%s]Your GM decides: %s[/color]" % [C_WARN.to_html(false), _tx(bt, "requirements")], 14))
	var fxt := _bt_effect_text(id)
	if fxt != "":
		c.add_child(_rich("[color=#%s]At creation: %s[/color]" % [C_OK.to_html(false), fxt], 14))
	c.add_child(_more(_tx(bt, "description"), 400))
	# choices this breakthrough needs
	var fx := b.bt_effects(id)
	var ch: Dictionary = b.bt_choice(i)
	if fx.has("main") or fx.has("sub"):
		var srow := HBoxContainer.new()
		c.add_child(srow)
		for k in ["main", "sub"]:
			if fx.has(k):
				srow.add_child(_label("+1 %s stat " % k))
				var o := _option(fx[k], str(ch.get(k, "")))
				var key: String = k
				o.item_selected.connect(func(n): ch[key] = o.get_item_metadata(n); _refresh())
				srow.add_child(o)
	if fx.has("skill_points"):
		if not ch.has("skills"):
			ch.skills = {}
		if not ch.has("expertises"):
			ch.expertises = {}
		c.add_child(_label("Spend %d point%s (an expertise point counts as 2):" % [fx.skill_points, "" if fx.skill_points == 1 else "s"], 14, C_ACCENT))
		var grid := GridContainer.new()
		grid.columns = 6
		c.add_child(grid)
		for s in RulesConst.SKILLS:
			grid.add_child(_label(s, 14))
			var sp := _spin(int(ch.skills.get(s, 0)), 0, int(fx.skill_points))
			var sk: String = s
			sp.value_changed.connect(func(val):
				if int(val) == 0:
					ch.skills.erase(sk)
				else:
					ch.skills[sk] = int(val)
				_refresh())
			grid.add_child(sp)
		_expertise_editor(c, ch.expertises, RulesConst.SKILLS.keys())
	if fx.has("language"):
		var lrow := HBoxContainer.new()
		c.add_child(lrow)
		lrow.add_child(_label("Language "))
		var le := LineEdit.new()
		le.custom_minimum_size.x = 240
		le.text = str(ch.get("language", ""))
		le.placeholder_text = "e.g. Sylvan"
		le.text_changed.connect(func(t): ch.language = t; _refresh())
		lrow.add_child(le)
	if id == "divine-s-chosen" or id == "elemental-affinity":
		var drow := HBoxContainer.new()
		c.add_child(drow)
		var key := "divine" if id == "divine-s-chosen" else "element"
		drow.add_child(_label("Divine " if key == "divine" else "Element "))
		var opts: Array = CharacterBuilder.DIVINES.keys() if key == "divine" else ["Fire", "Wind", "Earth", "Water", "Frost", "Lightning", "Dark", "Holy", "Arcane"]
		var labels: Array = opts.map(func(o): return ("%s (%s)" % [o, str(CharacterBuilder.DIVINES[o]).capitalize()]) if key == "divine" else o)
		var o := _option(opts, str(ch.get(key, "")), labels)
		o.item_selected.connect(func(n): ch[key] = o.get_item_metadata(n); _refresh())
		drow.add_child(o)
	if str(bt.get("ability", "")) != "":
		c.add_child(_rich(_ability_text(bt.ability), 14))


# ================================================================ 4. classes

func _step_classes() -> void:
	content.add_child(_label("1000 EXP and 3 Interlude Points. Unlocking a class costs 1 IP + 100 EXP per tier; each later step costs 100 EXP and must be bought in order.", 15, C_DIM))
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	content.add_child(top)
	var search := LineEdit.new()
	search.placeholder_text = "Search classes…"
	search.text = class_filter
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search.text_changed.connect(func(t): class_filter = t; _rebuild())
	top.add_child(search)
	var tier := OptionButton.new()
	for t in ["All tiers", "Tier 1", "Tier 2", "Tier 3"]:
		tier.add_item(t)
	tier.select(class_tier)
	tier.item_selected.connect(func(i): class_tier = i; _rebuild())
	top.add_child(tier)

	var split := HBoxContainer.new()
	split.add_theme_constant_override("separation", 14)
	content.add_child(split)
	var list := ItemList.new()
	list.custom_minimum_size = Vector2(300, 560)
	split.add_child(list)
	var shown := []
	var free := b.free_class_id()
	for cd in b.rd.get_list("classes"):
		if class_tier > 0 and int(cd.tier) != class_tier:
			continue
		var hay: String = (cd.name + " " + str(cd.role1) + " " + str(cd.role2)).to_lower()
		if class_filter != "" and not class_filter.to_lower() in hay:
			continue
		var owned := b.class_entry(cd.classId)
		var tag := ""
		var rq := b.class_requirement_status(cd.classId)
		if not owned.is_empty():
			tag = "  ★ %d/8" % owned.steps
		elif cd.classId == free:
			tag = "  (free unlock)"
		elif rq.status == "no":
			tag = "  ✗"
		list.add_item("%s   T%s%s" % [cd.name, cd.tier, tag])
		list.set_item_metadata(list.item_count - 1, cd.classId)
		if rq.status == "no" and owned.is_empty():
			# requirement not met: dimmed (still selectable to read it, or for a GM's allowance)
			list.set_item_custom_fg_color(list.item_count - 1, Color(C_DIM, 0.55))
			list.set_item_tooltip(list.item_count - 1, "Needs " + str(rq.why))
		shown.append(cd.classId)
		if cd.classId == selected_class:
			list.select(list.item_count - 1)
	list.item_selected.connect(func(i): selected_class = list.get_item_metadata(i); _rebuild())

	var detail := VBoxContainer.new()
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.add_theme_constant_override("separation", 8)
	split.add_child(detail)
	var owned_names := b.classes.map(func(c): return "%s %d/8" % [b.class_data(c.id).name, c.steps])
	detail.add_child(_rich("[b]Your classes:[/b] %s" % (", ".join(owned_names) if not owned_names.is_empty() else "none yet")))
	if selected_class == "":
		detail.add_child(_label("Select a class on the left to see its steps.", 15, C_DIM))
		return
	_class_detail(detail, b.class_data(selected_class))


var gm_allow := {}        # classId -> the GM allows it before any step is bought


func _class_detail(box: VBoxContainer, cd: Dictionary) -> void:
	var id: String = cd.classId
	var e := b.class_entry(id)
	var steps := int(e.get("steps", 0))
	var roles := ", ".join([cd.role1, cd.role2].filter(func(x): return str(x) != ""))
	box.add_child(_label("%s  —  Tier %s  ·  %s  ·  difficulty %s" % [cd.name, cd.tier, roles, cd.difficulty], 20, C_ACCENT))
	box.add_child(_more(_tx(cd, "description"), 500, 14, C_DIM))
	var req := _tx(cd, "requirements")
	var free := b.is_free_class(id) or (id == "aetherie" and b.has_true_ability("highly-sensitive-to-magic"))
	var rrow := VBoxContainer.new()
	box.add_child(rrow)
	rrow.add_child(_rich("[b]Requirement:[/b] %s" % (req if req != "" else "None")))
	var rq := b.class_requirement_status(id)
	var locked := false
	if not free and rq.status != "ok":
		if rq.status == "no":
			rrow.add_child(_rich("[color=#%s]Not met: needs %s.[/color]" % [C_BAD.to_html(false), rq.why], 14))
		else:
			rrow.add_child(_rich("[color=#%s]Your GM decides: %s[/color]" % [C_WARN.to_html(false), rq.why], 14))
		var cb := CheckBox.new()
		cb.text = "GM allows it" if rq.status == "no" else "GM confirms it's met"
		cb.button_pressed = bool(e.get("req_ok", false)) or bool(gm_allow.get(id, false))
		cb.toggled.connect(func(on):
			gm_allow[id] = on
			if not b.class_entry(id).is_empty():
				b.class_entry(id).req_ok = on
			_rebuild())
		rrow.add_child(cb)
		locked = rq.status == "no" and not cb.button_pressed and steps == 0
	elif rq.status == "ok" and req not in ["", "None", "None."] and not free:
		rrow.add_child(_rich("[color=#%s]Met.[/color]" % C_OK.to_html(false), 14))
	if free:
		box.add_child(_rich("[color=#%s]Your clan unlocks this class for free.[/color]" % C_OK.to_html(false)))

	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 10)
	box.add_child(srow)
	srow.add_child(_label("Steps bought:", 17))
	var sp := _spin(steps, 0, 8)
	sp.editable = not locked
	sp.value_changed.connect(func(v):
		b.set_class_steps(id, int(v))
		if bool(gm_allow.get(id, false)) and not b.class_entry(id).is_empty():
			b.class_entry(id).req_ok = true
		_rebuild())
	srow.add_child(sp)
	var cost := b.class_cost(id, steps)
	srow.add_child(_label("costs %d EXP, %d IP%s" % [cost.exp, cost.ip, "  ·  Mastered" if steps == 8 else ""], 15, C_DIM))

	for i in 8:
		var key: String = CharacterBuilder.STEP_KEYS[i]
		var p := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = C_CARD if i < steps else C_PANEL
		sb.set_corner_radius_all(6)
		sb.set_content_margin_all(8)
		sb.border_width_left = 4
		sb.border_color = C_ACCENT if i < steps else C_PANEL
		p.add_theme_stylebox_override("panel", sb)
		box.add_child(p)
		var v := VBoxContainer.new()
		p.add_child(v)
		var step_cost := ("free" if free else "1 IP + %d EXP" % (100 * int(cd.tier))) if i == 0 else "100 EXP"
		v.add_child(_rich("[b]Step %d · %s[/b]  [color=#%s](%s)[/color]" % [i + 1, CharacterBuilder.STEP_NAMES[i], C_DIM.to_html(false), step_cost]))
		match key:
			"skills":
				v.add_child(_rich(_tx(cd, "skills"), 14))
				if i < steps:
					_class_skill_editor(v, cd, e)
			"heart", "soul":
				v.add_child(_rich(_tx(cd, key), 14))
				if i < steps:
					var opts := CharacterBuilder.stats_in(_tx(cd, key))
					var o := _option(opts, e[key])
					o.item_selected.connect(func(n): e[key] = o.get_item_metadata(n); _refresh())
					v.add_child(o)
			_:
				if str(cd.get(key, "")) != "":
					v.add_child(_rich(_ability_text(cd[key]), 14))
				if key == "keyAbility" and i < steps:
					_key_skill_editor(v, cd, e)


func _class_skill_editor(v: VBoxContainer, cd: Dictionary, e: Dictionary) -> void:
	var grant := CharacterBuilder.class_skill_grant(cd)
	if grant.has("discipline_points"):
		_show_invalid_skill_choices(v, grant, e.skills, e.expertises)
		v.add_child(_label("Choose the crafting discipline for %d Transmuter points:" % grant.discipline_points, 14, C_ACCENT))
		var select := _option(b.discipline_options(e.id), e.get("discipline", ""))
		select.item_selected.connect(func(n): e.discipline = select.get_item_metadata(n); _rebuild())
		v.add_child(select)
		return
	_skill_grant_editor(v, grant, e.skills, e.expertises)


func _key_skill_editor(v: VBoxContainer, cd: Dictionary, e: Dictionary) -> void:
	_skill_grant_editor(v, b.key_skill_grant(cd), e.key_skills, e.key_expertises)


func _show_invalid_skill_choices(v: VBoxContainer, grant: Dictionary, picks: Dictionary, expertises: Dictionary) -> void:
	var allocation := CharacterBuilder.resolve_skill_grant(grant, picks, expertises)
	if allocation.problem == "":
		return
	v.add_child(_label(allocation.problem, 14))
	var reset := Button.new()
	reset.text = "Reset this step's skill choices"
	reset.pressed.connect(func(): picks.clear(); expertises.clear(); _rebuild())
	v.add_child(reset)


func _skill_grant_editor(v: VBoxContainer, grant: Dictionary, picks: Dictionary, expertises: Dictionary) -> void:
	_show_invalid_skill_choices(v, grant, picks, expertises)
	for s in grant.fixed:
		if s == grant.exchange_skill:
			v.add_child(_label("%d %s points. Each point spent on an expertise below replaces one of these points." % [grant.fixed[s], s], 14, C_ACCENT))
		else:
			v.add_child(_label("+%d %s (given)" % [grant.fixed[s], s], 14, C_OK))
	for k in grant.flat_expertises:
		v.add_child(_label("+%d %s (expertise bonus, given)" % [grant.flat_expertises[k].flat, k], 14, C_OK))
	if grant.exchange_skill != "":
		_expertise_editor(v, expertises, [grant.exchange_skill])
		return
	var total: int = grant.points
	if total <= 0:
		return
	var note := " (each point exchanged gives +2 expertise)" if grant.allows_expertise else ""
	v.add_child(_label("Spend %d skill points%s:" % [total, note], 14, C_ACCENT))
	var grid := GridContainer.new()
	grid.columns = 6
	v.add_child(grid)
	for s in grant.allowed:
		grid.add_child(_label(s, 14))
		var sp := _spin(int(picks.get(s, 0)), 0, total)
		sp.value_changed.connect(func(val):
			if int(val) == 0:
				picks.erase(s)
			else:
				picks[s] = int(val)
			_refresh())
		grid.add_child(sp)
	if grant.allows_expertise:
		_expertise_editor(v, expertises, grant.allowed)


func _expertise_editor(v: VBoxContainer, exps: Dictionary, allowed: Array) -> void:
	for key in exps.keys():
		var row := HBoxContainer.new()
		v.add_child(row)
		row.add_child(_label("Expertise  %s" % key, 14))
		var sp := _spin(int(exps[key].points), 1, 15)
		sp.value_changed.connect(func(val): exps[key].points = int(val); _refresh())
		row.add_child(sp)
		var rm := Button.new()
		rm.text = "Remove"
		rm.pressed.connect(func(): exps.erase(key); _rebuild())
		row.add_child(rm)
	var add := HBoxContainer.new()
	v.add_child(add)
	var so := _option(allowed, "", allowed)
	add.add_child(so)
	var nm := LineEdit.new()
	nm.placeholder_text = "specialty, e.g. Forests"
	nm.custom_minimum_size.x = 220
	add.add_child(nm)
	var btn := Button.new()
	btn.text = "Add expertise"
	btn.pressed.connect(func():
		var sk: String = so.get_item_metadata(so.selected)
		if sk == "" or nm.text.strip_edges() == "":
			return
		exps["%s: %s" % [sk, nm.text.strip_edges()]] = {"skill": sk, "points": 1}
		_rebuild())
	add.add_child(btn)


# ================================================================ 5. proficiencies

func _step_proficiencies() -> void:
	content.add_child(_label("You need proficiency to use a weapon, armour or shield. Without it a weapon counts as improvised, and armour or a shield gives 1 less Guard and 1 more Evasion penalty. Grants come from your race, clan, class abilities and breakthroughs.", 15, C_DIM))
	if b.race().is_empty():
		content.add_child(_label("Choose a race first.", 16, C_DIM))
		return

	if b.is_demon():
		var dc := _card()
		dc.add_child(_heading("Demon racial bonus"))
		dc.add_child(_rich(_tx(b.race(), "proficiencies"), 14))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		dc.add_child(row)
		var o := _option(["weapon", "skill"], b.demon_bonus, ["Proficiency in one common weapon group", "+5 skill points in a clan skill"])
		o.item_selected.connect(func(i): b.demon_bonus = o.get_item_metadata(i); _rebuild())
		row.add_child(o)
		if b.demon_bonus == "skill":
			var sk := RulesConst.SKILLS.keys()
			var so := _option(sk, b.demon_bonus_skill, sk)
			so.item_selected.connect(func(i): b.demon_bonus_skill = so.get_item_metadata(i); _refresh())
			row.add_child(so)
			row.add_child(_label("must relate to your clan (GM checks)", 14, C_DIM))

	var lc := _card()
	lc.add_child(_heading("Languages"))
	var info := b.language_info()
	lc.add_child(_rich("You speak, read and write: [b]%s[/b]" % (", ".join(info.known) if not info.known.is_empty() else "—")))
	while b.extra_languages.size() < int(info.slots):
		b.extra_languages.append("")
	for i in int(info.slots):
		var row := HBoxContainer.new()
		lc.add_child(row)
		row.add_child(_label("Language of your choice  "))
		var le := LineEdit.new()
		le.custom_minimum_size.x = 260
		le.placeholder_text = "e.g. Sylvan, Kiraran, Sorthen"
		le.text = str(b.extra_languages[i])
		var idx: int = i
		le.text_changed.connect(func(t): b.extra_languages[idx] = t; _refresh())
		row.add_child(le)

	var sc := _card()
	sc.add_child(_heading("Size and burden"))
	var sz := b.size()
	var space := {"Tiny": "shares a space", "Small": "5×5 ft", "Medium": "5×5 ft", "Large": "10×10 ft", "Huge": "15×15 ft or more"}
	sc.add_child(_rich("Size [b]%s[/b] (%s)    Burden limit [b]%d[/b]%s" % [sz, space.get(sz, "?"), b.burden_limit(),
		"" if b.burden_limit() == CharacterBuilder.BURDEN_LIMIT else "  (raised by your abilities)"]))

	for g in b.prof_grants():
		var c := _card()
		c.add_child(_heading(g.label))
		if not g.fixed.is_empty():
			c.add_child(_rich("[b]Grants:[/b] " + ", ".join(g.fixed)))
		for i in g.picks.size():
			var p: Dictionary = g.picks[i]
			var stored: Array = b.prof_choice(g.key, i)
			var chosen: Array = stored.filter(func(n): return p.options.has(n))
			if chosen.size() != stored.size():
				b.set_prof_choice(g.key, i, chosen.duplicate())      # a name this pick can't hold (an older or edited file) is dropped
			var want := int(p.count)
			c.add_child(_rich("[b]Choose %d[/b] %s  [color=#%s](%d chosen)[/color]" % [want,
				p.label if p.label != "choice" else "of these", (C_OK if chosen.size() == want else C_BAD).to_html(false), chosen.size()]))
			var grid := GridContainer.new()
			grid.columns = 4
			grid.add_theme_constant_override("h_separation", 24)
			c.add_child(grid)
			for opt in p.options:
				var cb := CheckBox.new()
				cb.text = opt
				cb.button_pressed = chosen.has(opt)
				var key: String = g.key
				var pi: int = i
				cb.toggled.connect(func(on):
					var cur: Array = b.prof_choice(key, pi).duplicate()
					if on and not cur.has(opt):
						cur.append(opt)
					elif not on:
						cur.erase(opt)
					b.set_prof_choice(key, pi, cur)
					_rebuild())
				grid.add_child(cb)
		for n in g.notes:
			c.add_child(_rich("[i][color=#%s]Not read automatically: %s. Add it by hand below if it applies.[/color][/i]" % [C_WARN.to_html(false), n], 14))

	var mc := _card()
	mc.add_child(_heading("Add by hand"))
	mc.add_child(_label("For anything the reader missed or your GM grants. Marked for the GM to confirm.", 14, C_DIM))
	for n in b.manual_profs.duplicate():
		var row := HBoxContainer.new()
		mc.add_child(row)
		row.add_child(_label("%s  (by hand)" % n))
		var rm := Button.new()
		rm.text = "Remove"
		rm.pressed.connect(func(): b.manual_profs.erase(n); _rebuild())
		row.add_child(rm)
	var add := HBoxContainer.new()
	mc.add_child(add)
	var names: Array = Proficiency.all_names(b.rd) + Proficiency.GEAR.keys()
	var ao := _option(names, "", names)
	add.add_child(ao)
	var ab := Button.new()
	ab.text = "Add"
	ab.pressed.connect(func():
		var n: String = ao.get_item_metadata(ao.selected)
		if n != "" and not b.manual_profs.has(n):
			b.manual_profs.append(n)
		_rebuild())
	add.add_child(ab)

	var all := b.proficiencies()
	var sum := _card()
	sum.add_child(_heading("You are proficient with"))
	sum.add_child(_rich(", ".join(all) if not all.is_empty() else "nothing yet"))


func _cart_row(cart: VBoxContainer, id: String) -> void:
	var it := b.item(id)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	cart.add_child(row)
	var pic := ItemArt.thumb(id, 32, str(it.get("name", id)))
	if pic:
		row.add_child(pic)
	var price := b.item_price(id)
	row.add_child(_rich("%d × [b]%s[/b]  —  %s" % [b.items[id], it.get("name", id),
		("%d Clim each" % price) if price >= 0 else "[color=#%s]price needed[/color]" % C_BAD.to_html(false)], 15, false))
	var meta: Dictionary = b.item_meta.get(id, {})
	match b.price_kind(id):
		"base":
			row.add_child(_label("built on", 14, C_DIM))
			var weapons: Array = b.rd.get_list("items").filter(func(x): return "Weapon" in str(x.subType) \
				and not "Attachment" in str(x.subType) and b.price_kind(x.itemId) == "fixed")
			var o := _option(weapons.map(func(x): return x.itemId), str(meta.get("base", "")), weapons.map(func(x): return "%s (%s)" % [x.name, x.cost]))
			o.item_selected.connect(func(i):
				b.item_meta[id] = {"base": o.get_item_metadata(i)}
				_rebuild())
			row.add_child(o)
		"variant":
			var v := b.price_variants(id)
			var o := OptionButton.new()
			for p in v:
				o.add_item("%d Clim" % p)
			o.select(clampi(int(meta.get("variant", 0)), 0, v.size() - 1))
			o.item_selected.connect(func(i): b.item_meta[id] = {"variant": i}; _rebuild())
			row.add_child(o)
		"gm":
			row.add_child(_label("GM price", 14, C_DIM))
			var le := LineEdit.new()
			le.placeholder_text = "Clim"
			le.custom_minimum_size.x = 110
			le.text = str(meta.price) if meta.has("price") else ""
			le.text_changed.connect(func(t):
				if t.strip_edges().is_valid_int() and int(t) >= 0:
					b.item_meta[id] = {"price": int(t)}
				else:
					b.item_meta.erase(id)
				_refresh())
			row.add_child(le)


# ================================================================ 6. skills

func _step_skills() -> void:
	content.add_child(_label("10 free skill points. A point put into an expertise (a narrower specialty) counts as 2, and only your best expertise applies to a roll. Cap: 15 points per skill.", 15, C_DIM))
	var ch := b.build()
	var c := _card()
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 22)
	c.add_child(grid)
	for h in ["Skill", "Stat", "Free points", "From race / classes", "Roll bonus"]:
		grid.add_child(_label(h, 14, C_DIM))
	for s in RulesConst.SKILLS:
		var stat: String = RulesConst.SKILLS[s]
		grid.add_child(_label(s))
		grid.add_child(_label("%s %d" % [stat.capitalize(), ch.stat(stat)], 14, C_DIM))
		var sp := _spin(int(b.free_skills.get(s, 0)), 0, 15)
		var total_lbl := _label("", 16, C_ACCENT)
		sp.value_changed.connect(func(val):
			if int(val) == 0:
				b.free_skills.erase(s)
			else:
				b.free_skills[s] = int(val)
			total_lbl.text = "+%d" % b.build().skill_total(s)
			_refresh())
		grid.add_child(sp)
		var other := int(ch.skills.get(s, 0)) - int(b.free_skills.get(s, 0))
		grid.add_child(_label(str(other) if other else "", 15))
		total_lbl.text = "+%d" % ch.skill_total(s)
		grid.add_child(total_lbl)
	var ec := _card()
	ec.add_child(_heading("Expertises (free points)"))
	_expertise_editor(ec, b.free_expertises, RulesConst.SKILLS.keys())


# ================================================================ 6. equipment

func _equipment_loadout() -> void:
	var owned := b.owned_equipment()
	if owned.is_empty():
		return
	var panel := _card()
	var toggle := CheckButton.new()
	toggle.text = "Choose equipped gear"
	toggle.button_pressed = not b.equipped.is_empty()
	toggle.tooltip_text = "Select what you wield and wear. With this off the sheet uses its original carried-equipment rules."
	panel.add_child(toggle)
	toggle.toggled.connect(func(enabled: bool):
		b.equipped = {"main": "", "off": "", "shield": "", "armor": ""} if enabled else {}
		_rebuild())
	if b.equipped.is_empty():
		return
	var slots := CharacterBuilder.EquipmentSlots.resolve(b.equipped, owned, b.rd)
	var locked := CharacterBuilder.EquipmentSlots.two_hands(b.item(slots.main))
	for slot in CharacterBuilder.EquipmentSlots.SLOTS:
		var row := HBoxContainer.new()
		panel.add_child(row)
		row.add_child(_label({"main": "Main hand", "off": "Off hand", "shield": "Shield", "armor": "Armor"}[slot]))
		var ids := []
		var names := []
		for id in owned:
			var it := b.item(id)
			if int(owned[id]) > 0 and CharacterBuilder.EquipmentSlots.accepts(slot, it):
				if slot == "off" and slots.main == id and int(owned[id]) < 2:
					continue
				ids.append(id)
				names.append(str(it.name))
		var pick := _option(ids, slots[slot], names)
		pick.set_item_text(0, "Empty")
		pick.disabled = locked and slot in ["off", "shield"]
		pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(pick)
		pick.item_selected.connect(func(i: int):
			var chosen: String = pick.get_item_metadata(i)
			slots[slot] = chosen
			if chosen != "" and slot in ["off", "shield"]:
				slots["shield" if slot == "off" else "off"] = ""
			b.equipped = CharacterBuilder.EquipmentSlots.resolve(slots, owned, b.rd)
			_rebuild())


var wand_edit_copy := {}  # which copy's built-ins the editor is showing


func _wand_equipment() -> void:
	var owned := b.owned_equipment()
	var slots := CharacterBuilder.EquipmentSlots.resolve(b.equipped, owned, b.rd)
	for id in Combat.WandProperty.IDS:
		var count := int(owned.get(id, 0))
		if count < 1:
			continue
		var box := _card()
		box.add_child(_heading(str(b.item(id).name) + " · built-in elements"))
		var meta: Dictionary = b.item_meta.get(id, {})
		var copy := clampi(int(wand_edit_copy.get(id, 1)), 1, count)
		if count > 1:
			var row := HBoxContainer.new()
			box.add_child(row)
			row.add_child(_label("Edit wand copy"))
			var number := _spin(copy, 1, count)
			row.add_child(number)
			number.value_changed.connect(func(v): wand_edit_copy[id] = int(v); _rebuild())
			for slot in ["main", "off"]:
				if slots.get(slot, "") != id:
					continue
				var both: bool = slots.get("main", "") == slots.get("off", "")
				var selected := Combat.WandProperty.held_copy(meta, count, slot, both)
				row.add_child(_label(slot.capitalize() + " hand uses copy"))
				var hand := _spin(selected, 1, count)
				row.add_child(hand)
				hand.value_changed.connect(func(v):
					var prefs := Combat.WandProperty.dictionary(meta.get("wand_slots")).duplicate()
					var other := "off" if slot == "main" else "main"
					if both and Combat.WandProperty.held_copy(meta, count, other, true) == int(v):
						prefs[other] = selected
					prefs[slot] = int(v)
					meta.wand_slots = prefs
					b.item_meta[id] = meta
					_rebuild())
		var grid := GridContainer.new()
		grid.columns = 3
		box.add_child(grid)
		var built_in := Combat.WandProperty.built_ins(meta, copy)
		for element in Combat.ELEMENTS:
			var option := CheckBox.new()
			option.text = str(element).capitalize()
			option.button_pressed = built_in.has(element)
			option.disabled = option.button_pressed and built_in.size() == 1
			grid.add_child(option)
			option.toggled.connect(func(enabled):
				var updated := built_in.duplicate()
				if enabled: updated.append(element)
				else: updated.erase(element)
				if updated.is_empty(): return
				var config := Combat.WandProperty.dictionary(meta.get("wand_elements")).duplicate()
				config[str(copy)] = updated
				meta.wand_elements = config
				b.item_meta[id] = meta
				_rebuild())


func _step_equipment() -> void:
	_equipment_loadout()
	_wand_equipment()
	content.add_child(_label("%d Clim for starting equipment%s. Burden limit %d. Weapons" % [b.clim_budget(), " (with Rich Parents)" if b.clim_budget() > RulesConst.START_CLIM else "", b.burden_limit()] + " are groups: describe your weapon to the GM and pick its group. Items without a fixed price need the GM.", 15, C_DIM))
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	content.add_child(top)
	var search := LineEdit.new()
	search.placeholder_text = "Search items…"
	search.text = item_filter
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search.text_changed.connect(func(t): item_filter = t; _rebuild())
	top.add_child(search)
	var types := []
	for it in b.rd.get_list("items"):
		if not types.has(it.type):
			types.append(it.type)
	types.sort()
	var to := _option(types, item_type, types)
	to.set_item_text(0, "All types")
	to.item_selected.connect(func(i): item_type = to.get_item_metadata(i); _rebuild())
	top.add_child(to)

	if not b.items.is_empty():
		var cart := _card()
		cart.add_child(_heading("Bought"))
		for id in b.items:
			_cart_row(cart, id)
		for w in b.equipment_warnings():
			cart.add_child(_rich("[color=#%s]%s[/color]" % [C_WARN.to_html(false), w], 14))

	# gear the character is proficient with comes first; the rest is folded away below
	var trained := []
	var usable := []
	var locked := []
	for it in b.rd.get_list("items"):
		if item_type != "" and it.type != item_type:
			continue
		var hay: String = (it.name + " " + str(it.subType) + " " + _tx(it, "description")).to_lower()
		if item_filter != "" and not item_filter.to_lower() in hay:
			continue
		var need := b.item_needs(it.itemId)
		if need == "":
			usable.append(it)
		elif b.is_proficient(need):
			trained.append(it)
		else:
			locked.append([it, need])
	var count := 0
	for group in [["Your weapons and armour (proficient)", trained], ["Other gear (no proficiency needed)", usable]]:
		if (group[1] as Array).is_empty():
			continue
		content.add_child(_label("%s — %d" % [group[0], (group[1] as Array).size()], 17, C_ACCENT))
		for it in group[1]:
			count += 1
			if count > 80:
				break
			_item_card(it, "")
	if count > 80:
		content.add_child(_label("…more items: narrow the search.", 15, C_DIM))
	if locked.is_empty():
		return
	var tog := Button.new()
	tog.text = ("Hide" if show_unproficient else "Show") + " %d item%s you're not proficient with" % [locked.size(), "" if locked.size() == 1 else "s"]
	tog.pressed.connect(func(): show_unproficient = not show_unproficient; _rebuild())
	content.add_child(tog)
	if not show_unproficient:
		return
	content.add_child(_label("Without the proficiency: armour and shields give -1 Guard and +1 Evasion penalty; weapons count as improvised.", 14, C_WARN))
	count = 0
	for pair in locked:
		count += 1
		if count > 80:
			content.add_child(_label("…more items: narrow the search.", 15, C_DIM))
			break
		_item_card(pair[0], pair[1])


## One shop row. `need` = the proficiency the character lacks for it ("" = fine); those rows
## are dimmed and say what's missing, but can still be bought.
func _item_card(it: Dictionary, need: String) -> void:
	var c := _card()
	var price := CharacterBuilder.leading_int(it.get("cost", ""))
	if b.price_kind(it.itemId) == "base":   # "Original Weapon + 3000": at least the 3000
		var m := RegEx.create_from_string("\\+\\s*(\\d+)").search(str(it.get("cost", "")))
		price = int(m.get_string(1)) if m else -1
	# Clim is a requirement too: an item you can't pay for is dimmed and can't be added
	var short := price > b.clim_left()
	if need != "" or short:
		c.modulate = Color(1, 1, 1, 0.5)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	c.add_child(row)
	var pic := ItemArt.thumb(str(it.itemId), 64, str(it.name))
	if pic:
		row.add_child(pic)
	var info := _rich("[b]%s[/b]  [color=#%s]%s%s  ·  %s  ·  burden %s[/color]%s" % [it.name, C_DIM.to_html(false), it.type, (" / " + it.subType) if str(it.subType) != "" else "", str(it.cost) if str(it.cost) != "" else "no price", it.get("burden", "?") if str(it.get("burden", "")) != "" else "-",
		("
[color=#%s]Needs %s proficiency[/color]" % [C_WARN.to_html(false), need]) if need != "" else ""], 15)
	if short:
		info.text += "
[color=#%s]Needs %d Clim (%d left)[/color]" % [C_BAD.to_html(false), price, b.clim_left()]
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(info)
	var qty := int(b.items.get(it.itemId, 0))
	var minus := Button.new()
	minus.text = " − "
	minus.disabled = qty == 0
	minus.pressed.connect(func():
		var q := int(b.items.get(it.itemId, 0)) - 1
		if q <= 0:
			b.items.erase(it.itemId)
		else:
			b.items[it.itemId] = q
		_rebuild())
	row.add_child(minus)
	row.add_child(_label(" %d " % qty, 16, C_ACCENT))
	var plus := Button.new()
	plus.text = " + "
	plus.tooltip_text = "Not enough Clim" if short else ("" if price >= 0 else "Price set after buying: base weapon, variant or GM price")
	plus.disabled = short
	plus.pressed.connect(func():
		b.items[it.itemId] = int(b.items.get(it.itemId, 0)) + 1
		_rebuild())
	row.add_child(plus)
	var desc := _tx(it, "description")
	if desc != "":
		c.add_child(_more(desc, 400))


# ================================================================ 7. review

func _step_review() -> void:
	var nc := _card()
	var nrow := HBoxContainer.new()
	nc.add_child(nrow)
	nrow.add_child(_label("Name  ", 18))
	var nm := LineEdit.new()
	nm.text = b.name
	nm.placeholder_text = "Character name"
	nm.custom_minimum_size.x = 360
	nm.text_changed.connect(func(t): b.name = t; _refresh())
	nrow.add_child(nm)
	var save := Button.new()
	save.text = "  Save character  " if not levelup else "  Done: keep these purchases  "
	save.pressed.connect(_save if not levelup else _levelup_finish)
	nrow.add_child(save)
	if levelup:
		nm.editable = false
	var folder := Button.new()
	folder.text = "Open save folder"
	folder.pressed.connect(func():
		DirAccess.make_dir_recursive_absolute(save_dir())
		OS.shell_open(save_dir()))
	nrow.add_child(folder)

	# printable sheet (PDF)
	if not levelup:
		var prow := HBoxContainer.new()
		nc.add_child(prow)
		prow.add_child(_label("Print  ", 18))
		var pb := Button.new()
		pb.name = "PrintSheet"
		pb.text = "Print sheet (PDF)…"
		pb.pressed.connect(func(): _print_dialog(false))
		prow.add_child(pb)
		prow.add_child(_label("  %s · %s · %s" % ["Parchment" if str(print_opts.style) == "parchment" else "Ink-saving", "Summary + ability pages" if bool(print_opts.long) else "One page", str(print_opts.paper).capitalize() if print_opts.paper == "letter" else "A4"], 15, C_DIM))
	# the 3D mini this character uses on the table ("" = matched to the race)
	CreatorMini.row(self, nc)      # PRIVATE BUILD 2026-12-17 (builder pieces; Claude Opus): replaces the old 11-line row (built for the character, stock, or the player's own)

	var errs := b.all_errors()
	var problems := []
	for i in STEPS.size():
		for e in errs[ERR_KEYS[i]]:
			problems.append("%s: %s" % [STEPS[i], e])
	var pc := _card()
	if problems.is_empty():
		pc.add_child(_rich("[color=#%s]Everything checks out. Requirements you ticked still need your GM's nod.[/color]" % C_OK.to_html(false)))
	else:
		pc.add_child(_rich("[color=#%s][b]Still to do[/b] (you can save a draft anyway):\n%s[/color]" % [C_BAD.to_html(false), "\n".join(problems)]))

	var ch := b.build()
	var s := _card()
	var race_line := ch.race_name
	if ch.subrace_name != "":
		race_line += " (%s)" % ch.subrace_name
	if ch.clan_name != "":
		race_line += " — clan %s" % ch.clan_name
	s.add_child(_heading(race_line if race_line != "" else "No race chosen"))
	var stats := []
	for st in RulesConst.MAIN_STATS + RulesConst.SUB_STATS:
		stats.append("%s [b]%d[/b]" % [st.capitalize(), ch.stat(st)])
	s.add_child(_rich("   ".join(stats)))
	s.add_child(_rich("HP [b]%d[/b]   Mana [b]%d[/b]   AP [b]%d[/b]   RP [b]%d[/b]   Evasion [b]%d[/b]   Dodge [b]%d[/b]   Guard [b]%d[/b]   Block Guard [b]%d[/b]   Potency [b]%d[/b]   Save [b]+%d[/b]   Initiative [b]%+d[/b]   Speed [b]%d ft[/b]" % [
		ch.max_hp(), ch.max_mana(), ch.max_ap(), ch.max_rp(), ch.evasion(), ch.evasion() + 13,
		ch.guard(), ch.block_guard(), ch.potency(), ch.save_bonus(), ch.initiative(), ch.speed()]))
	s.add_child(_rich("Spirit Core [b]%d[/b]   Unspent EXP [b]%d[/b]   Interlude Points [b]%d[/b]   Clim [b]%d[/b]" % [ch.spirit_core, ch.exp_unspent, ch.ip, ch.clim]))
	var sk := []
	for name_ in RulesConst.SKILLS:
		var t := ch.skill_total(name_)
		if ch.skills.has(name_) or ch.expertise_bonus(name_) > 0:
			sk.append("%s +%d" % [name_, t])
	s.add_child(_rich("[b]Trained skills:[/b] " + (", ".join(sk) if not sk.is_empty() else "none")))
	if not ch.expertises.is_empty():
		s.add_child(_rich("[b]Expertises:[/b] " + ", ".join(ch.expertises.keys().map(func(k): return "%s +%d" % [k, Character.expertise_value(ch.expertises[k])]))))
	var cls := b.classes.map(func(c): return "%s %d/8" % [b.class_data(c.id).name, c.steps])
	s.add_child(_rich("[b]Classes:[/b] " + (", ".join(cls) if not cls.is_empty() else "none")))
	var bts := b.breakthroughs.map(func(id): return b.breakthrough(id).get("name", id))
	s.add_child(_rich("[b]Breakthroughs:[/b] " + (", ".join(bts) if not bts.is_empty() else "none")))
	if b.items.is_empty():
		s.add_child(_rich("[b]Items:[/b] none"))
	else:
		s.add_child(_rich("[b]Items:[/b]"))
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 14)
		s.add_child(flow)
		for id in b.items:
			var chip := HBoxContainer.new()
			var item_nm := str(b.item(id).get("name", id))
			var pic := ItemArt.thumb(str(id), 40, item_nm)
			if pic:
				chip.add_child(pic)
			chip.add_child(_label("%d× %s" % [b.items[id], item_nm], 15))
			flow.add_child(chip)
	s.add_child(_rich("[b]Proficiencies:[/b] " + (", ".join(ch.proficiencies) if not ch.proficiencies.is_empty() else "none")))
	s.add_child(_rich("[b]Languages:[/b] %s     [b]Size:[/b] %s     [b]Burden limit:[/b] %d" % [
		", ".join(ch.languages) if not ch.languages.is_empty() else "—", ch.size, ch.burden_limit]))
	for w in b.equipment_warnings():
		s.add_child(_rich("[color=#%s]%s[/color]" % [C_WARN.to_html(false), w], 14))
	var ab := _card()
	ab.add_child(_heading("Abilities (%d)" % ch.abilities.size()))
	for id in ch.abilities:
		ab.add_child(_rich(_ability_text(id), 14))


## Pick the character's 3D mini (kept with the campaign keys, so it's saved and survives edits).
## Mini choice in an overlay inside the window (a PopupPanel would close when the picture
## maker's file dialog takes focus).
func _choose_mini() -> void:
	var v := VBoxContainer.new()
	v.add_child(_heading("Choose a 3D mini"))
	var shade: ColorRect
	if Session.sheet_maker:
		var panel := PictureMiniPanel.new()
		v.add_child(panel)
		shade = UiTheme.overlay(self, v)
		panel.made.connect(func(id: String):
			keep["mini"] = id
			shade.queue_free()
			_rebuild())
		panel.closed.connect(func(): shade.queue_free())
		return
	var pk := MiniPicker.new(str(keep.get("mini", "")))
	v.add_child(pk)
	var cancel := Button.new()
	cancel.text = "Cancel"
	v.add_child(cancel)
	shade = UiTheme.overlay(self, v)
	cancel.pressed.connect(func(): shade.queue_free())
	pk.picked.connect(func(id: String):
		if id == "":
			keep.erase("mini")
		else:
			keep["mini"] = id
		shade.queue_free()
		_rebuild())


# ================================================================ save / load

## Saves stay on D: next to the game: <project>/saves/characters while developing,
## <folder of the exe>/characters in an exported build.
static func save_dir() -> String:
	if OS.has_feature("template"):
		return preload("res://ui/session.gd").app_dir().path_join("characters")
	return ProjectSettings.globalize_path("res://saves/characters")


func _slug(t: String) -> String:
	var s := t.strip_edges().to_lower()
	var out := ""
	for ch in s:
		out += ch if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") else "-"
	while "--" in out:
		out = out.replace("--", "-")
	return out.trim_prefix("-").trim_suffix("-")


func _save() -> void:
	if b.name.strip_edges() == "":
		status_msg = ""
		error_label.text = "[color=#%s]Give your character a name first.[/color]" % C_BAD.to_html(false)
		return
	DirAccess.make_dir_recursive_absolute(save_dir())
	var path := save_path_for(b.name)
	CreatorMini.before_save(self)      # PRIVATE BUILD 2026-12-17 (builder pieces; Claude Opus): an automatic mini is saved as the character's mini
	var data := b.build().to_dict()
	data.merge(keep, true)      # campaign state (injuries, materials...) isn't the creator's to drop
	data["complete"] = b.is_complete()
	UserMinis.embed(data)       # its own mini goes in the file (another PC, or Sheet Maker -> Tablet)
	var err := _write_character(path, data)
	if err != OK:
		status_msg = ""
		error_label.text = "[color=#%s]Could not save %s: %s.[/color]" % [C_BAD.to_html(false), path.get_file(), error_string(err)]
		return
	file_path = path
	status_msg = "Saved %s%s → %s" % [b.name, "" if b.is_complete() else " (draft)", path]
	_rebuild()      # the Review "still to do" box is rebuilt too (a name typed just now)


## Write beside the destination so a failed save cannot truncate the previously saved character.
static func _write_character(path: String, data: Dictionary) -> Error:
	var pending := "%s.%d-%d.tmp" % [path, OS.get_process_id(), Time.get_ticks_usec()]
	var file := FileAccess.open(pending, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var written := file.store_string(JSON.stringify(data, "\t"))
	file.flush()
	var err := file.get_error() if written else ERR_FILE_CANT_WRITE
	file.close()
	if err == OK:
		err = DirAccess.rename_absolute(pending, path)
	if err != OK:
		DirAccess.remove_absolute(pending)
	return err


## Where a save goes: the file it came from if the name still matches it, else <name>.json, or
## <name>-2.json ... when that file holds another character (never overwrite someone else).
func save_path_for(nm: String) -> String:
	var base := MapEditor.usable_basename(_slug(nm), "character")
	if file_path != "":
		var own := file_path.get_file().get_basename()
		if own == base or (own.begins_with(base + "-") and own.trim_prefix(base + "-").is_valid_int()):
			return file_path
	var path := save_dir().path_join(base + ".json")
	var n := 2
	while FileAccess.file_exists(path):
		path = save_dir().path_join("%s-%d.json" % [base, n])
		n += 1
	return path


## Opens a character: our .json, a sheet PDF we printed, or one from another builder (the official
## .aschar.json, the Lyrian Chronicles builder's JSON or PDF; CharImport). A file from outside
## the characters folder is an import: Save puts it in the folder and never writes back to it.
func load_file(path: String) -> void:
	var res := CharImport.read(path, b.rd)
	if not res.ok:
		error_label.text = "[color=#%s]%s[/color]" % [C_BAD.to_html(false), res.error]
		return
	var outside := path.get_base_dir().simplify_path() != save_dir().simplify_path()
	if res.has("builder"):
		b = res.builder
		keep = {}
		file_path = ""
		selected_class = ""
		status_msg = "Imported %s from a %s. Save it to keep it." % [b.name if b.name != "" else "a character", res.kind]
		_show_step(STEPS.size() - 1)
		_import_notes(res)
		return
	var d: Dictionary = res.sheet
	if outside or res.kind != CharImport.KIND_OURS:
		_import_sheet(d, path, res)
		return
	b = CharacterBuilder.from_dict(d.creation, b.rd)
	UserMinis.adopt(d)
	keep = {}
	for k in Character.CAMPAIGN_KEYS:
		if d.has(k):
			keep[k] = d[k]
	file_path = path
	selected_class = ""
	status_msg = "Opened %s." % b.name
	_show_step(STEPS.size() - 1)


## A Lyrian Tablet character from outside the folder (another PC, a friend, a sheet PDF).
func _import_sheet(d: Dictionary, path: String, res: Dictionary) -> void:
	b = CharacterBuilder.from_dict(d.creation, b.rd)
	UserMinis.adopt(d)
	keep = {}
	for k in Character.CAMPAIGN_KEYS:
		if d.has(k):
			keep[k] = d[k]
	file_path = ""
	selected_class = ""
	status_msg = "Imported %s from %s. Save it to add it to your characters." % [b.name, path.get_file()]
	_show_step(STEPS.size() - 1)
	_import_notes(res)


## What didn't come over from another builder, in a window (the creator still checks the rest).
func _import_notes(res: Dictionary) -> void:
	var notes: Array = res.get("notes", [])
	if notes.is_empty():
		return
	var w := AcceptDialog.new()
	w.name = "ImportNotes"
	w.title = "Imported from a %s" % res.kind
	w.ok_button_text = "OK"
	UiTheme.style_window(w)
	var l := RichTextLabel.new()
	l.bbcode_enabled = true
	l.fit_content = true
	l.custom_minimum_size = Vector2(560, 0)
	l.text = "Check these on the creator's steps:\n\n" + "\n".join(notes.map(func(n): return "•  " + str(n)))
	w.add_child(l)
	w.confirmed.connect(w.queue_free)
	w.canceled.connect(w.queue_free)
	add_child(w)
	w.popup_centered()


func _open_load_dialog() -> void:
	DirAccess.make_dir_recursive_absolute(save_dir())
	var fd := FileDialog.new()
	fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.current_dir = save_dir()
	fd.title = "Open or import a character"
	fd.filters = PackedStringArray(["*.json, *.pdf ; Characters and sheet PDFs (Lyrian Tablet, official builder, Lyrian Chronicles builder)", "*.json ; Character files", "*.pdf ; Sheet PDFs"])
	fd.size = Vector2i(800, 500)
	fd.file_selected.connect(func(p): load_file(p); fd.queue_free())
	fd.canceled.connect(fd.queue_free)
	add_child(fd)
	fd.popup_centered()


# ================================================================ level-up (step 9)

## Opens a character to spend awarded EXP / IP: only Breakthroughs, Classes, Skills and Review;
## Done checks the purchase (LevelUp.apply) and hands the new sheet to `done` ({} = cancelled).
func open_levelup(sheet: Dictionary, allow_new_class: bool, done: Callable) -> void:
	levelup = true
	levelup_sheet = sheet.duplicate(true)
	levelup_allow_new = allow_new_class
	levelup_done = done
	b = CharacterBuilder.from_dict(sheet.get("creation", {}), b.rd)
	selected_class = ""
	for i in STEPS.size():
		step_buttons[i].visible = LEVELUP_STEPS.has(STEPS[i])
	for n in step_buttons[0].get_parent().get_children():
		if n is Button and (n as Button).text in ["Open saved character", "Start over"]:
			n.visible = false
	menu_btn_ref.text = "Cancel"
	status_msg = "Spend %s's EXP%s. Earlier purchases can't be undone here.%s" % [b.name,
		" and IP" if int(b.awards.get("ip", 0)) > 0 else "", "" if allow_new_class else " New classes are learned during an interlude."]
	_show_step(STEPS.find("Classes"))


func _levelup_finish() -> void:
	var r := LevelUp.apply(b.rd, levelup_sheet, b.to_dict(), levelup_allow_new)
	if not r.ok:
		error_label.text = "[color=#%s]%s[/color]" % [C_BAD.to_html(false), str(r.why)]
		return
	levelup_done.call(r.sheet)


# ================================================================ printable sheets (Sheet Maker)

var print_opts := {"style": "parchment", "long": true, "paper": "letter"}


## Pick the layout, length and paper, then where to save the PDF; it opens when done.
func _print_dialog(blank: bool) -> void:
	var pop := AcceptDialog.new()
	pop.title = "Print a blank sheet" if blank else "Print %s" % (b.name if b.name.strip_edges() != "" else "this character")
	pop.ok_button_text = "Save PDF…"
	pop.add_cancel_button("Cancel")
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.custom_minimum_size.x = 460
	pop.add_child(v)
	var groups := [["Layout", "style", [["parchment", "Parchment (the game's look)"], ["ink", "Ink-saving (black on white)"]]],
		["Length", "long", [[true, "Summary + full ability and item pages"], [false, "One page"]]],
		["Paper", "paper", [["letter", "US Letter"], ["a4", "A4"]]]]
	for g in groups:
		v.add_child(_label(g[0], 17))
		var row := HBoxContainer.new()
		v.add_child(row)
		var bg := ButtonGroup.new()
		for o in g[2]:
			var cb := CheckBox.new()
			cb.button_group = bg
			cb.text = o[1]
			cb.button_pressed = print_opts[g[1]] == o[0]
			var key: String = g[1]
			var val = o[0]
			cb.pressed.connect(func(): print_opts[key] = val)
			row.add_child(cb)
	add_child(pop)
	pop.confirmed.connect(func():
		pop.queue_free()
		_print_save(blank))
	pop.canceled.connect(pop.queue_free)
	pop.popup_centered()


func _print_save(blank: bool) -> void:
	var fd := FileDialog.new()
	fd.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	DirAccess.make_dir_recursive_absolute(save_dir())
	fd.current_dir = save_dir()
	fd.current_file = ("blank-sheet" if blank else (_slug(b.name) if b.name.strip_edges() != "" else "character")) + ".pdf"
	fd.filters = PackedStringArray(["*.pdf ; PDF"])
	fd.size = Vector2i(800, 500)
	fd.file_selected.connect(func(p):
		fd.queue_free()
		await print_pdf(p, blank))
	fd.canceled.connect(fd.queue_free)
	add_child(fd)
	fd.popup_centered()


## Draw the sheet with the current options and save it to `path` (then open it for printing).
func print_pdf(path: String, blank := false, open_after := true) -> String:
	if not path.to_lower().ends_with(".pdf"):
		path += ".pdf"
	status_msg = "Drawing the sheet…"
	error_label.text = status_msg
	var sp := SheetPages.new(str(print_opts.style), bool(print_opts.long), str(print_opts.paper))
	var sheet := {}
	if not blank:
		sheet = b.build().to_dict()
		sheet.merge(keep, true)
		sheet["complete"] = b.is_complete()
	var err := await sp.save_pdf(self, SheetPages.sheet_data(null if blank else b, keep), path, sheet)
	status_msg = err if err != "" else "Sheet saved → %s" % path
	_refresh()
	if err == "" and open_after:
		OS.shell_open(path)
	return err


# ================================================================ Sheet Maker updates

static var sm_checked := false


## Lyrian Sheet Maker updates itself like the game: a newer build on the relay downloads, the exe
## is swapped and it restarts. Settings "auto_update": false leaves an Update now button instead.
func _sheet_maker_update() -> void:
	if sm_checked or OS.get_cmdline_user_args().has("--no-update-check") or not OS.has_feature("template"):
		return
	sm_checked = true
	Updater.cleanup()
	var up := Updater.new()
	add_child(up)
	var info := await up.check()
	if info.is_empty() or not is_instance_valid(error_label):
		return
	var go := func():
		up.progress.connect(func(t): error_label.text = "[color=#%s]%s[/color]" % [C_OK.to_html(false), t])
		var err := await up.install(info)
		if err != "":
			error_label.text = "[color=#%s]Update failed: %s[/color]" % [C_BAD.to_html(false), err]
	if bool(Session.settings.get("auto_update", true)):
		error_label.text = "[color=#%s]Version %s is out: downloading it now (you have %s). The Sheet Maker restarts when it's done.[/color]" % [C_OK.to_html(false), info.version, Updater.current_version()]
		go.call()
	else:
		var ub := Button.new()
		ub.text = "Update to %s" % info.version
		ub.pressed.connect(func(): ub.disabled = true; go.call())
		menu_btn_ref.get_parent().add_child(ub)


# ================================================================ established characters, random characters

func has_extras() -> bool:
	return int(b.awards.get("exp", 0)) != 0 or int(b.awards.get("ip", 0)) != 0 or int(b.awards.get("clim", 0)) != 0


## A character from an ongoing game: the EXP, IP and Clim they earned since creation, on top of
## the creation budgets. Spent like the creation budgets (more class steps, classes, breakthroughs,
## gear); whatever is left stays on the sheet as unspent EXP / IP / Clim.
func _established_row() -> void:
	var box := PanelContainer.new()
	box.theme_type_variation = "Row"
	content.add_child(box)
	var v := VBoxContainer.new()
	box.add_child(v)
	v.add_child(_rich("[b]Established character?[/b]  [color=#%s]For a character from an ongoing game: what they earned since creation. Leave at 0 for a new character.[/color]" % C_DIM.to_html(false), 15))
	var row := HBoxContainer.new()
	row.name = "Established"
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	for f in [["exp", "Earned EXP", 50, 100000], ["ip", "Earned IP", 1, 100], ["clim", "Earned Clim", 100, 10000000]]:
		row.add_child(_label(f[1], 15))
		var sp := SpinBox.new()
		sp.name = "Extra_" + f[0]
		sp.min_value = 0
		sp.max_value = f[3]
		sp.step = f[2]
		sp.value = int(b.awards.get(f[0], 0))
		var key: String = f[0]
		sp.value_changed.connect(func(val):
			b.awards[key] = int(val)
			_refresh())
		row.add_child(sp)


var random_opts := {"role": "fighter", "race": ""}


## Pick a role and race (or Any), then the whole character is built for you (and can be changed).
func _random_dialog() -> void:
	var pop := AcceptDialog.new()
	pop.title = "Random character"
	pop.ok_button_text = "Make it"
	pop.add_cancel_button("Cancel")
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.custom_minimum_size.x = 440
	pop.add_child(v)
	v.add_child(_label("Role", 17))
	var ro := OptionButton.new()
	for k in AutoBuilder.ROLES:
		ro.add_item(AutoBuilder.ROLES[k].label)
		ro.set_item_metadata(ro.item_count - 1, k)
		if k == random_opts.role:
			ro.select(ro.item_count - 1)
	ro.item_selected.connect(func(i): random_opts.role = ro.get_item_metadata(i))
	v.add_child(ro)
	v.add_child(_label("Race", 17))
	var ra := OptionButton.new()
	ra.add_item("Any")
	ra.set_item_metadata(0, "")
	for r in b.rd.get_list("primary_races"):
		ra.add_item(str(r.name))
		ra.set_item_metadata(ra.item_count - 1, str(r.primaryRaceId))
		if str(r.primaryRaceId) == random_opts.race:
			ra.select(ra.item_count - 1)
	ra.item_selected.connect(func(i): random_opts.race = ra.get_item_metadata(i))
	v.add_child(ra)
	var ex := "Uses the earned EXP / IP / Clim set on the Race step (%d / %d / %d)." % [int(b.awards.get("exp", 0)), int(b.awards.get("ip", 0)), int(b.awards.get("clim", 0))]
	v.add_child(_label(ex, 14, C_DIM))
	add_child(pop)
	pop.confirmed.connect(func():
		pop.queue_free()
		make_random(str(random_opts.role), str(random_opts.race)))
	pop.canceled.connect(pop.queue_free)
	pop.popup_centered()


## Replaces the character with a freshly built one (same earned EXP / IP / Clim) and shows Review.
func make_random(role: String, race := "", seed_value := -1) -> void:
	var extra := {"exp": int(b.awards.get("exp", 0)), "ip": int(b.awards.get("ip", 0)), "clim": int(b.awards.get("clim", 0))}
	if seed_value < 0:
		seed_value = randi()
	b = AutoBuilder.make(b.rd, role, seed_value, race, "", extra)
	keep = {}
	file_path = ""
	selected_class = ""
	status_msg = "Made %s, a %s %s. Change anything you like, then save." % [b.name, str(b.race().get("name", "")), AutoBuilder.ROLES[role].label.to_lower()]
	_show_step(STEPS.size() - 1)
