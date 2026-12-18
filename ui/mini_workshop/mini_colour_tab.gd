class_name MiniColourTab
extends VBoxContainer
## PRIVATE PROTOTYPE (not the author's code). The builder's Colour tab: the right side of MiniWorkshop
## while the preview stays where it is. Pick where (the whole figure or one piece), pick an area, pick
## a colour. Colours go into the workshop's recipe in the format MiniAssembler already reads.

var ws: MiniWorkshop
var area := ""                 # the area picked ("" = the first one listed)
var only_slot := ""            # "" = the whole figure, else one piece
var undo_stack: Array = []
var redo_stack: Array = []
var rng := RandomNumberGenerator.new()

var where_opt: OptionButton
var area_list: ItemList
var area_title: Label
var swatch_box: GridContainer
var custom: ColorPickerButton
var set_box: Control
var undo_b: Button
var redo_b: Button
var _areas: Array = []
var _pieces: Array = []
var _swatch_icons := {}


func _init(workshop: MiniWorkshop) -> void:
	ws = workshop
	name = "ColourPanel"
	rng.randomize()


func _ready() -> void:
	var compact := ws.compact
	add_theme_constant_override("separation", 4 if compact else 8)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	add_child(head)
	var l := Label.new()
	l.text = "On" if compact else "Colour on"
	head.add_child(l)
	where_opt = OptionButton.new()
	where_opt.name = "Where"
	where_opt.fit_to_longest_item = false
	where_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	where_opt.tooltip_text = "The whole figure, or only one piece (only the cloak's cloth, say)"
	where_opt.item_selected.connect(func(i):
		only_slot = "" if i <= 0 else str(_pieces[i][0])
		refresh())
	head.add_child(where_opt)
	undo_b = UiTheme.button("Undo", "" if compact else "return-arrow", undo, 40)
	undo_b.name = "Undo"
	undo_b.tooltip_text = "Undo the last colour change"
	_icon_fit(undo_b)
	head.add_child(undo_b)
	redo_b = UiTheme.button("Redo", "", redo, 40)
	redo_b.name = "Redo"
	redo_b.tooltip_text = "Redo"
	head.add_child(redo_b)

	var mid := HBoxContainer.new()
	mid.add_theme_constant_override("separation", 10)
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(mid)
	area_list = ItemList.new()
	area_list.name = "Areas"
	area_list.fixed_icon_size = Vector2i(26, 26) if compact else Vector2i(30, 30)
	area_list.custom_minimum_size = Vector2(150, 140) if compact else Vector2(230, 300)
	area_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	area_list.item_selected.connect(func(i):
		area = str(_areas[i].area)
		_fill_swatches())
	mid.add_child(area_list)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 6)
	mid.add_child(right)
	area_title = Label.new()
	area_title.theme_type_variation = "Heading"
	area_title.clip_text = true
	area_title.custom_minimum_size.x = 200
	right.add_child(area_title)
	swatch_box = GridContainer.new()
	swatch_box.name = "Swatches"
	swatch_box.columns = 7
	swatch_box.add_theme_constant_override("h_separation", 4)
	swatch_box.add_theme_constant_override("v_separation", 4)
	right.add_child(swatch_box)
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 4)
	right.add_child(row)
	var cl := Label.new()
	cl.text = "Custom"
	row.add_child(cl)
	custom = ColorPickerButton.new()
	custom.name = "Custom"
	custom.edit_alpha = false
	custom.custom_minimum_size = Vector2(90, 40)
	custom.tooltip_text = "Any colour you like for this area"
	custom.pressed.connect(func(): _remember())            # one undo step for the whole picker session
	custom.color_changed.connect(func(c: Color): _apply_colour(c.to_html(false), false))
	row.add_child(custom)
	var reset := UiTheme.button("Reset" if compact else "Reset area", "cycle", func(): _do(func(r): MiniColours.clear_area(r, _area(), only_slot)), 40)
	reset.name = "ResetArea"
	_icon_fit(reset)
	reset.tooltip_text = "This area back to the part's own colour"
	row.add_child(reset)

	var bottom := HFlowContainer.new()
	bottom.add_theme_constant_override("h_separation", 6)
	bottom.add_theme_constant_override("v_separation", 4)
	if not compact:
		var sets_head := HBoxContainer.new()
		add_child(sets_head)
		var sl := UiTheme.heading("Colour sets")
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sets_head.add_child(sl)
		var grid := GridContainer.new()
		grid.name = "Sets"
		grid.columns = 3
		grid.add_theme_constant_override("h_separation", 4)
		grid.add_theme_constant_override("v_separation", 4)
		add_child(grid)
		set_box = grid
		for s in MiniColours.SETS:
			var b := UiTheme.button(str(s[0]), "", _set_cb(s[1]), 38)
			b.icon = _dots_icon(MiniColours.set_dots(s[1]))     # its colours, seen before the click
			_icon_untinted(b)                                   # the theme tints icons gold; the dots must show true colours
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.name = "Set_" + str(s[0]).replace(" ", "")
			b.tooltip_text = "Cloth, leather and metal in the %s colours; skin, hair and eyes stay" % str(s[0])
			b.custom_minimum_size.x = 236
			grid.add_child(b)
	else:
		var so := OptionButton.new()
		so.name = "Sets"
		so.fit_to_longest_item = false
		so.add_item("Colour set...")
		for s in MiniColours.SETS:
			so.add_icon_item(_dots_icon(MiniColours.set_dots(s[1])), str(s[0]))
		_icon_untinted(so)
		so.item_selected.connect(func(i):
			if i > 0:
				_set_cb(MiniColours.SETS[i - 1][1]).call()
			so.select(0))
		so.custom_minimum_size = Vector2(150, 40)
		so.tooltip_text = "Ready-made colours for cloth, leather and metal; skin, hair and eyes stay"
		bottom.add_child(so)
		set_box = so
	add_child(bottom)
	var rnd := UiTheme.button("Random" if compact else "Random colours", "" if compact else "perspective-dice-six-faces-random", func():
		_do(func(r): MiniColours.apply_set(r, MiniColours.random_colours(rng))), 40)
	rnd.name = "RandomColours"
	_icon_fit(rnd)
	rnd.tooltip_text = "Random cloth, leather and metal colours that go together; skin, hair and eyes stay"
	bottom.add_child(rnd)
	var own := UiTheme.button("Original" if compact else "Original colours", "", func(): _do(func(r):
		r["colours"] = {}
		r["paint"] = "defaults"), 40)
	own.name = "ResetAll"
	own.tooltip_text = "Every area back to the parts' own colours"
	bottom.add_child(own)
	var grey := UiTheme.button("Grey" if compact else "Grey resin", "", func(): _do(func(r):
		r["colours"] = {}
		r["paint"] = "resin"), 40)
	grey.name = "Resin"
	grey.tooltip_text = "All grey, like an unpainted miniature (the eyes stay)"
	bottom.add_child(grey)
	refresh()


func _set_cb(colours: Dictionary) -> Callable:
	return func(): _do(func(r): MiniColours.apply_set(r, colours))


## The area in use: the one picked, else the first listed.
func _area() -> String:
	for a in _areas:
		if a.area == area:
			return area
	return str(_areas[0].area) if not _areas.is_empty() else ""


## Redraw from the workshop's recipe and its preview (after any change, a new part or a new body).
func refresh() -> void:
	if area_list == null:
		return
	var keys := ws.paint_keys()
	_pieces = [["", "Whole figure"]]
	_pieces.append_array(MiniColours.pieces_of(ws.pack, ws.recipe, keys))
	if only_slot != "" and not _pieces.any(func(p): return p[0] == only_slot):
		only_slot = ""
	where_opt.clear()
	for i in _pieces.size():
		where_opt.add_item(str(_pieces[i][1]))
		if _pieces[i][0] == only_slot:
			where_opt.select(i)
	_areas = MiniColours.areas_of(ws.pack, ws.recipe, keys, only_slot)
	area_list.clear()
	var cur := _area()
	for i in _areas.size():
		var a: Dictionary = _areas[i]
		var nm := str(a.name) + ("  (mixed)" if a.mixed else "")
		var idx := area_list.add_item(nm, _swatch_icon(a.colours))     # a mixed area shows each of its colours side by side
		var said := []
		for h in a.colours:
			var nh := MiniColours.swatch_name(str(a.area), str(h))
			said.append(nh if nh != "" else str(h))
		area_list.set_item_tooltip(idx, "%s: %s%s" % [a.name, " / ".join(said), "  (not the same on every piece: pick one piece above to change only that one)" if a.mixed else ""])
		if a.area == cur:
			area_list.select(idx)
	area = cur
	_fill_swatches()
	undo_b.disabled = undo_stack.is_empty()
	redo_b.disabled = redo_stack.is_empty()


func _fill_swatches() -> void:
	for c in swatch_box.get_children():
		swatch_box.remove_child(c)
		c.queue_free()
	var a := _area()
	var now := ""
	for x in _areas:
		if x.area == a:
			now = str(x.colour)
	var where := ""
	if only_slot != "":
		where = " (%s only)" % ("body" if only_slot == "body" else MiniParts.slot_name(only_slot).to_lower())
	area_title.text = (MiniColours.area_name(ws.pack, a) + where) if a != "" else "Nothing to colour"
	var size := 34 if ws.compact else 44
	for s in MiniColours.swatches(a):
		var b := Button.new()
		b.name = "Swatch_" + str(s[0]).replace(" ", "")
		b.custom_minimum_size = Vector2(size, size)
		b.tooltip_text = str(s[0])
		b.focus_mode = Control.FOCUS_ALL
		var col := Color(str(s[1]))
		var picked := str(s[1]).to_lower() == now.to_lower()
		for st in ["normal", "hover", "pressed", "focus", "hover_pressed", "disabled"]:
			var box := StyleBoxFlat.new()
			box.bg_color = col
			box.set_corner_radius_all(5)
			var edge := 4 if picked else (3 if st in ["hover", "focus"] else 1)
			box.set_border_width_all(edge)
			box.border_color = UiTheme.GOLD_SEL if (picked or st in ["hover", "focus"]) else UiTheme.INK_BROWN
			b.add_theme_stylebox_override(st, box)
		var hex := str(s[1])
		b.pressed.connect(func(): _apply_colour(hex, true))
		swatch_box.add_child(b)
	if now != "":
		custom.color = Color(now)
	custom.disabled = a == ""


## A small square of a colour for the area list; an area with several colours (cloak and outfit
## differ) is split into one stripe per colour.
func _swatch_icon(hexes: Array) -> Texture2D:
	var id := ",".join(hexes)
	if _swatch_icons.has(id):
		return _swatch_icons[id]
	var img := Image.create(24, 24, false, Image.FORMAT_RGBA8)
	img.fill(UiTheme.INK_BROWN)
	var n := mini(hexes.size(), 4)
	for i in n:
		var x0 := 2 + 20 * i / n
		var x1 := 2 + 20 * (i + 1) / n
		img.fill_rect(Rect2i(x0, 2, x1 - x0, 20), Color(str(hexes[i])))
		if i > 0:
			img.fill_rect(Rect2i(x0, 2, 1, 20), UiTheme.INK_BROWN)
	var t := ImageTexture.create_from_image(img)
	_swatch_icons[id] = t
	return t


## A row of small colour dots (a colour set's look, on its button).
func _dots_icon(hexes: Array) -> Texture2D:
	var id := "dots:" + ",".join(hexes)
	if _swatch_icons.has(id):
		return _swatch_icons[id]
	var img := Image.create(17 * hexes.size() + 1, 18, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for i in hexes.size():
		var c := Vector2(9 + 17 * i, 9)
		for y in 18:
			for x in range(17 * i, mini(17 * i + 18, img.get_width())):
				var d := Vector2(x + 0.5, y + 0.5).distance_to(c)
				if d <= 8.5:
					img.set_pixel(x, y, Color("f3e4c0") if d > 7.0 else Color(str(hexes[i])))
	var t := ImageTexture.create_from_image(img)
	_swatch_icons[id] = t
	return t


# ---------------------------------------------------------------- changes

func _apply_colour(hex: String, remember: bool) -> void:
	var a := _area()
	if a == "":
		return
	if remember:
		_remember()
	MiniColours.set_area(ws.recipe, a, "#" + Color(hex).to_html(false), only_slot)
	ws.colours_changed()


## Change the recipe's colours with `how`, as one undo step.
func _do(how: Callable) -> void:
	_remember()
	how.call(ws.recipe)
	ws.colours_changed()


func _state() -> Dictionary:
	return {"colours": (ws.recipe.get("colours", {}) as Dictionary).duplicate(true), "paint": ws.recipe.get("paint", null)}


func _put(st: Dictionary) -> void:
	ws.recipe["colours"] = (st.colours as Dictionary).duplicate(true)
	if st.paint == null:
		ws.recipe.erase("paint")
	else:
		ws.recipe["paint"] = st.paint
	ws.colours_changed()


func _remember() -> void:
	var st := _state()
	if not undo_stack.is_empty() and undo_stack.back() == st:
		return
	undo_stack.append(st)
	if undo_stack.size() > 60:
		undo_stack.pop_front()
	redo_stack.clear()


func undo() -> void:
	if undo_stack.is_empty():
		return
	redo_stack.append(_state())
	_put(undo_stack.pop_back())


func redo() -> void:
	if redo_stack.is_empty():
		return
	undo_stack.append(_state())
	_put(redo_stack.pop_back())


## The preview was clicked on this area of this piece: pick it.
func pick_area(slot: String, a: String) -> void:
	if only_slot != "" and only_slot != slot:
		only_slot = slot
	area = a
	refresh()


## An icon button whose icon shows (on the parchment buttons a stretched icon comes out empty).
static func _icon_fit(b: Button) -> void:
	b.expand_icon = false
	b.add_theme_constant_override("icon_max_width", 24)


## Icons drawn in their own colours in every state (the parchment theme tints button icons gold).
static func _icon_untinted(b: Button) -> void:
	for c in ["icon_normal_color", "icon_hover_color", "icon_focus_color", "icon_pressed_color", "icon_hover_pressed_color", "icon_disabled_color"]:
		b.add_theme_color_override(c, Color.WHITE)
