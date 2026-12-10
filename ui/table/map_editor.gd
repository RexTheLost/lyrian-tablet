class_name MapEditor
extends RefCounted
## The map editor (the top bar's Paint switch opens it): tools (brush 1 / 3 / 5, filled rectangle,
## rectangle outline, line), a palette (terrain, ground textures, party / enemy start squares, fog),
## the map's size (resize on any side) and the map library (save a map on its own, load it into
## any table - solo or online, where the GM's game sends it to the players).
##
## Input: the table calls paint(c, drag) on a press / drag and release(c) when the button or finger
## lifts. Brush paints as it goes; shapes anchor on the press, preview while dragging and apply on
## release (or on a second press when nothing was dragged - the controller's A, a tap).

const TOOLS := {"brush": "Brush", "rect": "Filled rectangle", "box": "Rectangle outline", "line": "Line",
	"select": "Select area", "paste": "Paste"}

var tb: Node3D
var panel: PanelContainer
var body: VBoxContainer
var tool := "brush"
var size := 1
var sel := {"kind": "terrain", "value": BattleMap.T.WALL}
var water_depth := 10    # deep water painted now gets this depth (ft)
var wall_look := 0      # the look new walls / pillars / doors get (table.wall_names index)
var anchor := Vector2i(-1, -1)
var dragged := false
var resize := {"left": 0, "right": 0, "top": 0, "bottom": 0}
var lib_name := ""
var prop_theme := ""
var prop_size := 1
var prop_rule := ""        # "" = the prop's own default rule
var prop_tint := ""
var edit_cell := Vector2i(-1, -1)
var prop_search := ""
var area := Rect2i()           # "Select area": the selected squares (empty = none)
var clipboard := {}
## Undo / redo: snapshots of the map (+ fog) before each change. A brush stroke (press to release)
## is one step. Resizing or loading a map starts a fresh history.
const UNDO_STEPS := 60
var undo_stack: Array = []
var redo_stack: Array = []
var _stroke_snap := {}
## Random map: the settings, and the map as it was before (while you reroll, until Keep / Cancel).
var gen_kind := "forest"
var gen_size := Vector2i.ZERO      # 0 = the current map's size
var gen_density := 0.5
var gen_seed_text := ""
var gen_seed := 0
var _gen_before := {}
var _stroke_pushed := false            # a copied area: {w, h, cells: [[dx, dy, terrain, ground, wall]], props: [...]}          # typed into the Props search box: matches across every theme     # "Edit placed prop": the prop being changed
const RULE_NAMES := {"": "Its default", "none": "Nothing (looks only)", "difficult": "Difficult terrain",
	"low": "Low cover", "high": "High cover", "block": "Blocks (like a wall)"}
const TINT_NAMES := {"": "No tint", "toxic": "Toxic green", "hellish": "Hellish red", "angelic": "Angelic gold",
	"evil": "Evil purple", "frost": "Frost blue"}


func _init(table: Node3D) -> void:
	tb = table


func is_open() -> bool:
	return panel != null and panel.visible


func open(on: bool) -> void:
	if panel == null:
		_build()
	panel.visible = on
	anchor = Vector2i(-1, -1)
	_preview([])
	if on:
		refresh()


func _build() -> void:
	var root: Control = tb.ui.get_child(0)
	panel = tb._panel(root)
	panel.anchor_bottom = 1
	panel.offset_left = tb.drawer_left()
	panel.offset_top = 52
	panel.offset_right = tb.drawer_left() + 320
	panel.offset_bottom = -6
	var v := VBoxContainer.new()
	panel.add_child(v)
	v.add_child(tb._heading("Map editor"))
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.follow_focus = true
	v.add_child(sc)
	body = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 5)
	sc.add_child(body)
	panel.visible = false


func _flow() -> HFlowContainer:
	var f := HFlowContainer.new()
	body.add_child(f)
	return f


func _pick(label: String, on: bool, cb: Callable) -> Button:
	var b: Button = tb._button(label, cb)
	b.toggle_mode = true
	b.button_pressed = on
	return b


func refresh() -> void:
	if body == null:
		return
	for c in body.get_children():
		c.queue_free()
	var m: BattleMap = tb.state.map
	body.add_child(tb._rich("[b]%s[/b]  ·  %d x %d squares" % [m.name, m.width, m.height]))
	var ur := _flow()
	var ub: Button = tb._button("Undo (Ctrl+Z)", func(): undo())
	ub.disabled = undo_stack.is_empty()
	ur.add_child(ub)
	var rb: Button = tb._button("Redo (Ctrl+Y)", func(): redo())
	rb.disabled = redo_stack.is_empty()
	ur.add_child(rb)
	# tools
	body.add_child(tb._heading("Tool"))
	var tf := _flow()
	for k in TOOLS:
		var kk: String = k
		if k == "paste" and clipboard.is_empty():
			continue
		tf.add_child(_pick(TOOLS[k], tool == k, func():
			tool = kk
			anchor = Vector2i(-1, -1)
			_preview([])
			refresh()))
	if tool in ["select", "paste"]:
		_area_box()
	if tool == "brush":
		var sf := _flow()
		for s in [1, 3, 5]:
			var ss: int = s
			sf.add_child(_pick("%dx%d" % [s, s], size == s, func():
				size = ss
				refresh()))
	# palette
	body.add_child(tb._heading("Terrain"))
	var pf := _flow()
	for i in BattleMap.NAMES.size():
		var ii: int = i
		pf.add_child(_pick(BattleMap.NAMES[i], sel.kind == "terrain" and int(sel.value) == i, func(): _select("terrain", ii)))
	if sel.kind == "terrain" and int(sel.value) == BattleMap.T.WATER:
		var dr := HBoxContainer.new()
		body.add_child(dr)
		var dl := Label.new()
		dl.text = "Depth"
		dr.add_child(dl)
		var ds := SpinBox.new()
		ds.min_value = 10
		ds.max_value = 200
		ds.step = 5
		ds.value = water_depth
		ds.suffix = "ft"
		ds.value_changed.connect(func(v): water_depth = int(v))
		dr.add_child(ds)
		body.add_child(tb._rich("[color=#7a6446]Deep water: swimmers use their swim speed, others half speed and an Athletics check each turn. Shallow water is difficult terrain.[/color]"))
	var gnames: Array = tb.ground_names() if tb.has_method("ground_names") else []
	if not gnames.is_empty():
		body.add_child(tb._heading("Ground"))
		var gf := _flow()
		for i in gnames.size():
			var gi: int = i
			gf.add_child(_pick(str(gnames[i]), sel.kind == "ground" and int(sel.value) == i, func(): _select("ground", gi)))
	var wnames: Array = tb.wall_names() if tb.has_method("wall_names") else []
	if not wnames.is_empty():
		body.add_child(tb._heading("Wall look"))
		body.add_child(tb._rich("[color=#7a6446]Paint it over walls and pillars; new walls and pillars you paint get it too.[/color]"))
		var wf := _flow()
		for i in wnames.size():
			var wi: int = i
			wf.add_child(_pick(str(wnames[i]), sel.kind == "wall" and int(sel.value) == i, func(): _select("wall", wi)))
	# how high walls are for the Climb move (the GM sets it per map)
	var whr := HBoxContainer.new()
	body.add_child(whr)
	var whl := Label.new()
	whl.text = "Wall height for climbing"
	whl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	whr.add_child(whl)
	var whs := SpinBox.new()
	whs.name = "WallHeight"
	whs.min_value = 10
	whs.max_value = 100
	whs.step = 5
	whs.suffix = "ft"
	whs.value = m.wall_ft
	whs.value_changed.connect(func(x): m.wall_ft = int(x))
	whr.add_child(whs)
	_props_section()
	body.add_child(tb._heading("Start squares and fog"))
	var xf := _flow()
	for o in [["start", "party", "Party start"], ["start", "enemy", "Enemy start"], ["start", "erase", "Erase start"],
			["fog", "hide", "Fog: hide"], ["fog", "reveal", "Fog: reveal"]]:
		var ok_: String = o[0]
		var ov: String = o[1]
		xf.add_child(_pick(o[2], sel.kind == ok_ and str(sel.value) == ov, func(): _select(ok_, ov)))
	# size
	body.add_child(tb._heading("Map size"))
	body.add_child(tb._rich("[color=#7a6446]Add (+) or cut (-) squares on each side; what's painted stays where it is (max %d).[/color]" % BattleMap.MAX_SIZE))
	for side in ["left", "right", "top", "bottom"]:
		var sd: String = side
		var r := HBoxContainer.new()
		body.add_child(r)
		var l := Label.new()
		l.text = side.capitalize()
		l.custom_minimum_size.x = 70
		r.add_child(l)
		var sp := SpinBox.new()
		sp.min_value = -50
		sp.max_value = 50
		sp.value = int(resize[sd])
		sp.value_changed.connect(func(x): resize[sd] = int(x))
		r.add_child(sp)
	body.add_child(tb._button("Resize the map", func():
		var nw: int = m.width + int(resize.left) + int(resize.right)
		var nh: int = m.height + int(resize.top) + int(resize.bottom)
		if nw < 6 or nh < 6 or nw > BattleMap.MAX_SIZE or nh > BattleMap.MAX_SIZE:
			tb._log("[color=#9c2a1c]A map is 6 to %d squares on each side (that would be %d x %d).[/color]" % [BattleMap.MAX_SIZE, nw, nh])
			return
		tb.resize_map(int(resize.left), int(resize.right), int(resize.top), int(resize.bottom))
		resize = {"left": 0, "right": 0, "top": 0, "bottom": 0}
		refresh()))
	_random_section()
	# library
	body.add_child(tb._heading("Map library"))
	var nr := HBoxContainer.new()
	body.add_child(nr)
	var ne := LineEdit.new()
	ne.text = m.name if lib_name == "" else lib_name
	ne.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ne.text_changed.connect(func(x): lib_name = x)
	nr.add_child(ne)
	nr.add_child(tb._button("Save map", func():
		var nm := (lib_name if lib_name.strip_edges() != "" else m.name).strip_edges()
		if not await tb.confirm_library_save(map_save_path(nm)):
			return
		m.name = nm
		var p := save_map(nm)
		if p != "":
			tb._log("Map saved: %s" % p.get_file())
		refresh()))
	for f in list_maps():
		var fr := HBoxContainer.new()
		body.add_child(fr)
		var fl := Label.new()
		fl.text = str(f.name)
		fl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fl.clip_text = true
		fr.add_child(fl)
		var fp: String = f.path
		fr.add_child(tb._button("Load", func():
			load_map(fp)
			refresh()))
		fr.add_child(tb._button("Delete", func():
			DirAccess.remove_absolute(fp)
			refresh()))
	body.add_child(tb._button("Put tokens on the start squares", place_on_starts))
	body.add_child(tb._button("Done editing", func(): tb.paint_btn.button_pressed = false))


## Props: pick a theme, then a model; size, rule and tint apply to the props you place next.
## Each lands at a random turn. "Remove prop" takes one away (and puts back the ground under it).
func _props_section() -> void:
	if not tb.has_method("prop_catalog"):
		return
	var themes: Array = tb.prop_themes()
	if themes.is_empty():
		return
	if prop_theme == "" or not themes.has(prop_theme):
		prop_theme = str(themes[0])
	body.add_child(tb._heading("Props"))
	var se := LineEdit.new()
	se.placeholder_text = "Search all props (e.g. ship, tree, skull)"
	se.text = prop_search
	se.clear_button_enabled = true
	body.add_child(se)
	var to := OptionButton.new()
	for i in themes.size():
		to.add_item(str(themes[i]))
		if str(themes[i]) == prop_theme:
			to.select(i)
	to.item_selected.connect(func(i):
		prop_theme = str(themes[i])
		refresh())
	body.add_child(to)
	var pf := _flow()
	pf.add_child(_pick("Edit placed prop", sel.kind == "prop_edit", func(): _select("prop_edit", "")))
	pf.add_child(_pick("Remove prop", sel.kind == "prop_erase", func(): _select("prop_erase", "")))
	if sel.kind == "prop_edit":
		_prop_edit_box()
		body.add_child(tb._button("Prop and texture credits", _credits))
		return
	var lf := _flow()
	_fill_props(lf)
	se.text_changed.connect(func(t):
		prop_search = t
		_fill_props(lf))
	var g := GridContainer.new()
	g.columns = 2
	body.add_child(g)
	var l1 := Label.new()
	l1.text = "Size"
	g.add_child(l1)
	var sp := SpinBox.new()
	sp.min_value = 1
	sp.max_value = 5
	sp.value = prop_size
	sp.suffix = "sq"
	sp.value_changed.connect(func(x): prop_size = int(x))
	g.add_child(sp)
	for row in [["Rule", RULE_NAMES, "rule"], ["Tint", TINT_NAMES, "tint"]]:
		var l := Label.new()
		l.text = row[0]
		g.add_child(l)
		var ob := OptionButton.new()
		var keys: Array = (row[1] as Dictionary).keys()
		var cur: String = prop_rule if row[2] == "rule" else prop_tint
		for i in keys.size():
			ob.add_item(str(row[1][keys[i]]))
			if str(keys[i]) == cur:
				ob.select(i)
		var which: String = row[2]
		ob.item_selected.connect(func(i):
			if which == "rule":
				prop_rule = str(keys[i])
			else:
				prop_tint = str(keys[i]))
		g.add_child(ob)
	body.add_child(tb._button("Prop and texture credits", _credits))


## The props a search finds: name or theme contains every typed word (any order, any case).
## Empty search = the chosen theme's props.
func prop_matches(q: String) -> Array:
	var words := q.to_lower().strip_edges().split(" ", false)
	var out := []
	for p in tb.prop_catalog():
		if words.is_empty():
			if str(p.theme) == prop_theme:
				out.append(p)
			continue
		var hay := ("%s %s %s" % [p.name, p.theme, p.id]).to_lower()
		var all := true
		for w in words:
			if not hay.contains(w):
				all = false
				break
		if all:
			out.append(p)
	return out


## Fills the prop buttons (rebuilt in place while typing so the search box keeps focus).
func _fill_props(lf: HFlowContainer) -> void:
	for c in lf.get_children():
		c.queue_free()
	var found := prop_matches(prop_search)
	var searching := prop_search.strip_edges() != ""
	for i in mini(found.size(), 80):
		var p: Dictionary = found[i]
		var pid := str(p.id)
		var label := "%s · %s" % [p.name, p.theme] if searching else str(p.name)
		lf.add_child(_pick(label, sel.kind == "prop" and str(sel.value) == pid, func(): _select("prop", pid)))
	if found.is_empty():
		var l := Label.new()
		l.text = "No props match."
		lf.add_child(l)
	elif found.size() > 80:
		var l2 := Label.new()
		l2.text = "…and %d more: type more to narrow it." % (found.size() - 80)
		lf.add_child(l2)


## The "Edit placed prop" controls: click a prop on the map, then change it here.
func _prop_edit_box() -> void:
	var m: BattleMap = tb.state.map
	var p := m.prop_at(edit_cell) if edit_cell.x >= 0 else {}
	if p.is_empty():
		body.add_child(tb._rich("[color=#7a6446]Click a prop on the map to change it.[/color]"))
		_preview([])
		return
	_preview(BattleMap.prop_cells(p))
	body.add_child(tb._rich("Editing [b]%s[/b]" % str(tb.prop_info(str(p.id)).get("name", p.id))))
	var g := GridContainer.new()
	g.columns = 2
	body.add_child(g)
	var l1 := Label.new()
	l1.text = "Size"
	g.add_child(l1)
	var sp := SpinBox.new()
	sp.min_value = 1
	sp.max_value = 5
	sp.value = int(p.size)
	sp.suffix = "sq"
	sp.value_changed.connect(func(x): change_edited({"size": int(x)}))
	g.add_child(sp)
	for row in [["Rule", RULE_NAMES, "rule"], ["Tint", TINT_NAMES, "tint"]]:
		var l := Label.new()
		l.text = row[0]
		g.add_child(l)
		var ob := OptionButton.new()
		var names: Dictionary = row[1]
		var keys: Array = names.keys().filter(func(k): return not (row[2] == "rule" and k == ""))
		for i in keys.size():
			ob.add_item(str(names[keys[i]]))
			if str(keys[i]) == str(p.get(row[2], "")):
				ob.select(i)
		var which: String = row[2]
		ob.item_selected.connect(func(i): change_edited({which: str(keys[i])}))
		g.add_child(ob)
	var tr := _flow()
	tr.add_child(tb._button("Turn 90°", func(): change_edited({"turn": fposmod(float(p.turn) + PI / 2, TAU)})))
	tr.add_child(tb._button("Random turn", func(): change_edited({"turn": randf() * TAU})))
	tr.add_child(tb._button("Remove", func():
		_push(_snap())
		m.remove_prop(edit_cell)
		edit_cell = Vector2i(-1, -1)
		_map_changed()
		refresh()))


## Applies changes to the prop being edited and redraws.
func change_edited(changes: Dictionary) -> bool:
	var m: BattleMap = tb.state.map
	if changes.has("rule") and str(changes.rule) in ["low", "high", "block"]:
		var p := m.prop_at(edit_cell)
		var probe := p.duplicate()
		probe.merge(changes, true)
		for pc in BattleMap.prop_cells(probe):
			if not tb.state.token_at(pc).is_empty():
				tb._log("[color=#9c2a1c]A token stands there — move it first.[/color]")
				refresh()
				return false
	var before := _snap()
	var q := m.change_prop(edit_cell, changes)
	if not q.is_empty():
		_push(before)
	if q.is_empty():
		tb._log("[color=#9c2a1c]That doesn't fit there.[/color]")
		refresh()
		return false
	edit_cell = Vector2i(int(q.x), int(q.y))
	_map_changed()
	refresh()
	return true


func _map_changed() -> void:
	tb._rebuild_map()
	tb._draw_zones()
	tb._recompute_reach()


func _credits() -> void:
	var v: VBoxContainer = tb._open_modal("Credits")
	tb.modal.set_meta("closable", true)
	var txt := ""
	for f in ["res://assets/props/CREDITS.txt", "res://assets/ground/CREDITS.txt", "res://assets/walls/CREDITS.txt"]:
		txt += FileAccess.get_file_as_string(f) + "
"
	var r: RichTextLabel = tb._rich(txt.strip_edges())
	r.custom_minimum_size = Vector2(620, 380)
	r.scroll_active = true
	r.fit_content = false
	v.add_child(r)
	var close: Button = tb._button("Close", tb._close_modal)
	close.name = "CloseCredits"
	v.add_child(close)
	close.grab_focus.call_deferred()      # Enter / pad A closes it too


## Places the selected prop (random turn) or takes one away. True when the map changed.
func _place_prop(c: Vector2i) -> bool:
	var m: BattleMap = tb.state.map
	if str(sel.kind) == "prop_erase":
		return m.remove_prop(c)
	if str(sel.kind) == "prop_edit":
		var hit := m.prop_at(c)
		edit_cell = Vector2i(int(hit.x), int(hit.y)) if not hit.is_empty() else Vector2i(-1, -1)
		refresh()
		return false
	var info: Dictionary = tb.prop_info(str(sel.value))
	if info.is_empty() or not m.prop_at(c).is_empty():
		return false
	var rule := prop_rule if prop_rule != "" else str(info.get("rule", "none"))
	var probe := {"x": c.x, "y": c.y, "size": prop_size}
	if rule in ["low", "high", "block"]:
		for pc in BattleMap.prop_cells(probe):
			if not tb.state.token_at(pc).is_empty():
				return false
	return m.add_prop(str(sel.value), c, prop_size, rule, randf() * TAU, prop_tint)


## Random map: kind, size, density and seed, then reroll until you like it; Keep makes it one
## undo step, Cancel puts the old map back.
func _random_section() -> void:
	var m: BattleMap = tb.state.map
	if gen_size == Vector2i.ZERO:
		gen_size = Vector2i(m.width, m.height)
	body.add_child(tb._heading("Random map"))
	var ko := OptionButton.new()
	var keys: Array = MapGen.KINDS.keys()
	for i in keys.size():
		ko.add_item(str(MapGen.KINDS[keys[i]]))
		if keys[i] == gen_kind:
			ko.select(i)
	ko.item_selected.connect(func(i): gen_kind = str(keys[i]))
	body.add_child(ko)
	var g := GridContainer.new()
	g.columns = 2
	body.add_child(g)
	for row in [["Width", 0], ["Height", 1]]:
		var l := Label.new()
		l.text = row[0]
		g.add_child(l)
		var sp := SpinBox.new()
		sp.min_value = 10
		sp.max_value = BattleMap.MAX_SIZE
		sp.value = gen_size.x if row[1] == 0 else gen_size.y
		var axis: int = row[1]
		sp.value_changed.connect(func(x):
			if axis == 0:
				gen_size.x = int(x)
			else:
				gen_size.y = int(x))
		g.add_child(sp)
	var l2 := Label.new()
	l2.text = "Density"
	g.add_child(l2)
	var ds := HSlider.new()
	ds.min_value = 0.0
	ds.max_value = 1.0
	ds.step = 0.05
	ds.value = gen_density
	ds.custom_minimum_size.x = 150
	ds.tooltip_text = "Sparse <-> crowded: how many props and how much cover"
	ds.value_changed.connect(func(x): gen_density = x)
	g.add_child(ds)
	var l3 := Label.new()
	l3.text = "Seed"
	g.add_child(l3)
	var se := LineEdit.new()
	se.placeholder_text = "random"
	se.text = gen_seed_text
	se.text_changed.connect(func(t): gen_seed_text = t)
	g.add_child(se)
	if _gen_before.is_empty():
		body.add_child(tb._button("Build random map", func(): generate(int(gen_seed_text) if gen_seed_text.strip_edges().is_valid_int() else randi() % 1000000)))
	else:
		body.add_child(tb._rich("Seed [b]%d[/b] — reroll until you like it, then Keep." % gen_seed))
		var bf := _flow()
		bf.add_child(tb._button("Reroll", func(): generate(randi() % 1000000)))
		bf.add_child(tb._button("Keep", keep_generated))
		bf.add_child(tb._button("Cancel", cancel_generated))


## Builds a random map in place (the old one is kept until Keep / Cancel).
func generate(seed_value: int) -> void:
	if _gen_before.is_empty():
		_gen_before = _snap(true)
	tb.table_path = ""      # even a preview can be saved before Keep
	gen_seed = seed_value
	var m := MapGen.build(gen_kind, clampi(gen_size.x, 10, BattleMap.MAX_SIZE), clampi(gen_size.y, 10, BattleMap.MAX_SIZE), gen_density, seed_value, tb.prop_catalog())
	tb.state.map = m
	tb.state.fog.clear()
	tb.state.heights = {}
	tb.state.placed.clear()
	_refit_tokens(m)
	edit_cell = Vector2i(-1, -1)
	area = Rect2i()
	_preview([])
	tb._rebuild_map()
	tb._rebuild_tokens()
	tb._recompute_reach()
	refresh()


func keep_generated() -> void:
	if _gen_before.is_empty():
		return
	_push(_gen_before)
	_gen_before = {}
	tb._log("[b]GM[/b]: the map is now [b]%s[/b] (%d x %d)." % [tb.state.map.name, tb.state.map.width, tb.state.map.height])
	refresh()


func cancel_generated() -> void:
	if _gen_before.is_empty():
		return
	var before := _gen_before
	_gen_before = {}
	_restore(before)


## Tokens that no longer fit (off the map, in a wall) move to the nearest free square.
func _refit_tokens(m: BattleMap, restored_cells := {}) -> void:
	for t in tb.state.tokens:
		if restored_cells.has(int(t.id)):
			continue
		var c := TableState.cell_of(t)
		if not m.in_bounds(c) or not m.fits(c, BattleMap.size_cells(t.size)) or not tb.state.can_place(int(t.id), c, BattleMap.size_cells(t.size)):
			c = tb.state.free_cell_near(Vector2i(clampi(c.x, 0, m.width - 1), clampi(c.y, 0, m.height - 1)), BattleMap.size_cells(t.size))
			t.cell = [c.x, c.y]


func _select(kind: String, value) -> void:
	sel = {"kind": kind, "value": value}
	if kind == "wall":
		wall_look = int(value)
	if kind == "terrain":
		tb.paint_terrain = int(value)
		if tb.paint_opt and tb.paint_opt.get_item_index(int(value)) >= 0:
			tb.paint_opt.select(tb.paint_opt.get_item_index(int(value)))      # the top dropdown follows
	elif kind == "fog":
		tb.paint_terrain = BattleMap.NAMES.size() + (0 if str(value) == "hide" else 1)
	refresh()


func status() -> String:
	var what := ""
	match str(sel.kind):
		"terrain":
			what = BattleMap.NAMES[int(sel.value)]
		"ground":
			var gn: Array = tb.ground_names() if tb.has_method("ground_names") else []
			what = str(gn[int(sel.value)]) if int(sel.value) < gn.size() else "ground"
		"wall":
			var wn: Array = tb.wall_names() if tb.has_method("wall_names") else []
			what = "%s walls" % (str(wn[int(sel.value)]) if int(sel.value) < wn.size() else "plain")
		"prop":
			what = "%s props (%d square%s)" % [str(tb.prop_info(str(sel.value)).get("name", "?")), prop_size, "" if prop_size == 1 else "s"]
		"prop_erase":
			what = "removing props"
		"prop_edit":
			what = "editing props (click one)"
		"start":
			what = {"party": "party start squares", "enemy": "enemy start squares", "erase": "erasing start squares"}[str(sel.value)]
		"fog":
			what = "fog (%s)" % str(sel.value)
	if tool == "select":
		return "Map editor: drag over an area (or click two corners) to select it, then Copy, Cut or Delete."
	if tool == "paste":
		return "Map editor: click where the copied area's top-left corner goes."
	if tool == "brush":
		return "Map editor: %s with a %dx%d brush — click or drag." % [what, size, size]
	return "Map editor: %s, %s — %s." % [what, TOOLS[tool].to_lower(), "drag from corner to corner (or click twice)" if anchor.x < 0 else "release / click the other end"]


# ---------------------------------------------------------------- painting

func paint(c: Vector2i, drag: bool) -> void:
	if not tb.state.map.in_bounds(c):
		return
	if tool != "brush":
		_stroke_snap = {}
	if tool == "paste":
		if not drag:
			paste_at(c)
		return
	if str(sel.kind) == "prop_edit" and tool != "select":
		if not drag:
			apply([c])
		return
	if tool == "brush":
		if not drag:
			_stroke_snap = _snap()       # one undo step for the whole stroke
			_stroke_pushed = false
		apply(_brush(c))
		return
	if anchor.x < 0:
		anchor = c
		dragged = false
		_preview([c])
		return
	if drag:
		dragged = true
		_preview(shape(anchor, c))
		return
	# a second press without a drag: finish the shape here
	var a0 := anchor
	anchor = Vector2i(-1, -1)
	_preview([])
	_finish(a0, c)


func release(c: Vector2i) -> void:
	_stroke_snap = {}
	if (str(sel.kind) == "prop_edit" and tool != "select") or tool in ["brush", "paste"] or anchor.x < 0 or not dragged:
		return
	var a0 := anchor
	anchor = Vector2i(-1, -1)
	dragged = false
	_preview([])
	_finish(a0, c)


func _finish(a: Vector2i, b: Vector2i) -> void:
	if tool == "select":
		set_area(a, b)
	else:
		apply(shape(a, b))


# ---------------------------------------------------------------- select / copy / paste

## The selected area's tools: copy, cut (to move it), delete; paste once something is copied.
func _area_box() -> void:
	if area.size != Vector2i.ZERO:
		body.add_child(tb._rich("Selected: %d x %d squares" % [area.size.x, area.size.y]))
		var af := _flow()
		af.add_child(tb._button("Copy", func():
			copy_area()
			refresh()))
		af.add_child(tb._button("Cut (to move it)", func():
			cut_area()
			refresh()))
		af.add_child(tb._button("Delete", func():
			clear_area()
			refresh()))
	elif tool == "select":
		body.add_child(tb._rich("[color=#7a6446]Drag over the map to select an area.[/color]"))
	if not clipboard.is_empty():
		var npr := (clipboard.props as Array).size()
		body.add_child(tb._rich("Copied: %d x %d squares, %d prop%s.%s" % [int(clipboard.w), int(clipboard.h), npr, "" if npr == 1 else "s",
			" Click the map where its top-left corner goes." if tool == "paste" else ""]))
		var xf := _flow()
		for o in [["Turn 90°", "turn"], ["Flip ↔", "flip_h"], ["Flip ↕", "flip_v"]]:
			var how: String = o[1]
			xf.add_child(tb._button(o[0], func():
				transform_clipboard(how)
				refresh()))
		if tool != "paste":
			body.add_child(tb._button("Paste…", func():
				tool = "paste"
				refresh()))


## Turns the copied area 90° clockwise ("turn") or mirrors it ("flip_h" left-right, "flip_v"
## top-bottom): every square moves, and each prop keeps its footprint and turns with it.
func transform_clipboard(how: String) -> void:
	if clipboard.is_empty():
		return
	var w := int(clipboard.w)
	var h := int(clipboard.h)
	var cells := []
	for cell in clipboard.cells:
		var d := _xform_point(how, Vector2i(int(cell[0]), int(cell[1])), w, h)
		cells.append([d.x, d.y, cell[2], cell[3], cell[4]])
	var props := []
	for p in clipboard.props:
		var s := int(p.size)
		var k := (s - 1) / 2
		var o := Vector2i(int(p.dx) - k, int(p.dy) - k)       # the footprint's top-left
		var no: Vector2i
		var turn := float(p.turn)
		match how:
			"turn":
				no = Vector2i(h - (o.y + s), o.x)
				turn -= PI / 2
			"flip_h":
				no = Vector2i(w - (o.x + s), o.y)
				turn = PI - turn
			_:
				no = Vector2i(o.x, h - (o.y + s))
				turn = -turn
		var q: Dictionary = p.duplicate()
		q.dx = no.x + k
		q.dy = no.y + k
		q.turn = fposmod(turn, TAU)
		props.append(q)
	clipboard.cells = cells
	clipboard.props = props
	if how == "turn":
		clipboard.w = h
		clipboard.h = w


static func _xform_point(how: String, d: Vector2i, w: int, h: int) -> Vector2i:
	match how:
		"turn":
			return Vector2i(h - 1 - d.y, d.x)
		"flip_h":
			return Vector2i(w - 1 - d.x, d.y)
	return Vector2i(d.x, h - 1 - d.y)


func set_area(a: Vector2i, b: Vector2i) -> void:
	var p0 := Vector2i(mini(a.x, b.x), mini(a.y, b.y))
	area = Rect2i(p0, Vector2i(absi(b.x - a.x) + 1, absi(b.y - a.y) + 1)).intersection(Rect2i(0, 0, tb.state.map.width, tb.state.map.height))
	_preview(_rect_cells(area))
	refresh()


static func _rect_cells(r: Rect2i) -> Array:
	var out := []
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			out.append(Vector2i(x, y))
	return out


## The ground as painted, under any prop's rule (so a copied prop doesn't leave its cover behind).
func _base_terrain(m: BattleMap, c: Vector2i) -> int:
	var p := m.prop_at(c)
	for u in p.get("under", []):
		if Vector2i(int(u[0]), int(u[1])) == c:
			return int(u[2])
	return m.terrain(c)


func copy_area() -> void:
	if area.size == Vector2i.ZERO:
		return
	var m: BattleMap = tb.state.map
	var cells := []
	for c in _rect_cells(area):
		var d: Vector2i = c - area.position
		cells.append([d.x, d.y, _base_terrain(m, c), m.ground_at(c), m.wall_at(c)])
	var props := []
	for p in m.props:
		if area.has_point(Vector2i(int(p.x), int(p.y))):
			props.append({"id": p.id, "dx": int(p.x) - area.position.x, "dy": int(p.y) - area.position.y, "size": int(p.size),
				"turn": float(p.get("turn", 0.0)), "rule": str(p.get("rule", "none")), "tint": str(p.get("tint", ""))})
	clipboard = {"w": area.size.x, "h": area.size.y, "cells": cells, "props": props}
	tb._log("Copied %d x %d squares (%d prop%s)." % [area.size.x, area.size.y, props.size(), "" if props.size() == 1 else "s"])


## Empties the selected area: props taken away, plain floor, no ground texture or wall look.
func clear_area() -> void:
	if area.size == Vector2i.ZERO:
		return
	_push(_snap())
	var m: BattleMap = tb.state.map
	for p in m.props.duplicate():
		if area.has_point(Vector2i(int(p.x), int(p.y))):
			m.remove_prop(Vector2i(int(p.x), int(p.y)))
	for c in _rect_cells(area):
		if m.prop_at(c).is_empty():
			m.set_terrain(c, BattleMap.T.FLOOR)
		m.set_ground(c, 0)
		m.set_wall(c, 0)
	_map_changed()
	_preview(_rect_cells(area))


func cut_area() -> void:
	copy_area()
	clear_area()      # (one undo step)
	if not clipboard.is_empty():
		tool = "paste"


## Puts the copied area down with its top-left corner on `c` (what was there is replaced).
func paste_at(c: Vector2i) -> void:
	if clipboard.is_empty():
		return
	_push(_snap())
	var m: BattleMap = tb.state.map
	var target := Rect2i(c, Vector2i(int(clipboard.w), int(clipboard.h)))
	for p in m.props.duplicate():
		if target.has_point(Vector2i(int(p.x), int(p.y))):
			m.remove_prop(Vector2i(int(p.x), int(p.y)))
	for cell in clipboard.cells:
		var tc := c + Vector2i(int(cell[0]), int(cell[1]))
		if not m.in_bounds(tc) or not m.prop_at(tc).is_empty():
			continue
		var tv := int(cell[2])
		if not (tv in BattleMap.BLOCKING and not tb.state.token_at(tc).is_empty()):
			m.set_terrain(tc, tv)
		m.set_ground(tc, int(cell[3]))
		m.set_wall(tc, int(cell[4]))
	var placed := 0
	for p in clipboard.props:
		if m.add_prop(str(p.id), c + Vector2i(int(p.dx), int(p.dy)), int(p.size), str(p.rule), float(p.turn), str(p.tint)):
			placed += 1
	_map_changed()
	area = target.intersection(Rect2i(0, 0, m.width, m.height))
	_preview(_rect_cells(area))
	tb._log("Pasted %d x %d squares (%d prop%s)." % [int(clipboard.w), int(clipboard.h), placed, "" if placed == 1 else "s"])


func _brush(c: Vector2i) -> Array:
	var out := []
	var r := size / 2
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			out.append(c + Vector2i(dx, dy))
	return out


## The squares of a shape between two corners / ends.
func shape(a: Vector2i, b: Vector2i) -> Array:
	var out := []
	var x0 := mini(a.x, b.x)
	var x1 := maxi(a.x, b.x)
	var y0 := mini(a.y, b.y)
	var y1 := maxi(a.y, b.y)
	match tool:
		"rect", "select":
			for y in range(y0, y1 + 1):
				for x in range(x0, x1 + 1):
					out.append(Vector2i(x, y))
		"box":
			for y in range(y0, y1 + 1):
				for x in range(x0, x1 + 1):
					if x == x0 or x == x1 or y == y0 or y == y1:
						out.append(Vector2i(x, y))
		"line":
			var n := maxi(absi(b.x - a.x), absi(b.y - a.y))
			for i in n + 1:
				var t := 0.0 if n == 0 else float(i) / n
				var p := Vector2(a).lerp(Vector2(b), t)
				var c := Vector2i(roundi(p.x), roundi(p.y))
				if not out.has(c):
					out.append(c)
	return out


func _snap(generated_map := false) -> Dictionary:
	var snap := {"map": tb.state.map.to_dict().duplicate(true), "fog": tb.state.fog.duplicate()}
	if generated_map:
		snap.table_path = tb.table_path
		snap.heights = tb.state.heights.duplicate()
		snap.placed = tb.state.placed.duplicate(true)
		snap.cells = {}
		for token in tb.state.tokens:
			snap.cells[int(token.id)] = token.cell.duplicate()
	return snap


## Records the map as it was before a change.
func _push(snap: Dictionary) -> void:
	undo_stack.append(snap)
	if undo_stack.size() > UNDO_STEPS:
		undo_stack.pop_front()
	redo_stack.clear()


func _restore(s: Dictionary) -> void:
	tb.state.map = BattleMap.from_dict(s.map)
	if s.has("table_path"):
		tb.table_path = str(s.table_path)
		tb.state.heights = s.heights.duplicate()
		tb.state.placed = s.placed.duplicate(true)
		for token in tb.state.tokens:
			if s.cells.has(int(token.id)):
				token.cell = s.cells[int(token.id)].duplicate()
		_refit_tokens(tb.state.map, s.cells)  # tokens added after the snapshot still need a legal square
	tb.state.fog = (s.fog as Dictionary).duplicate()
	edit_cell = Vector2i(-1, -1)
	area = Rect2i()
	_preview([])
	_map_changed()
	if s.has("table_path"):
		tb._rebuild_tokens()
	tb._rebuild_fog()
	refresh()


func undo() -> bool:
	if undo_stack.is_empty():
		return false
	redo_stack.append(_snap(undo_stack.back().has("table_path")))
	_restore(undo_stack.pop_back())
	return true


func redo() -> bool:
	if redo_stack.is_empty():
		return false
	undo_stack.append(_snap(redo_stack.back().has("table_path")))
	_restore(redo_stack.pop_back())
	return true


func clear_history() -> void:
	undo_stack.clear()
	redo_stack.clear()


func apply(cells: Array) -> void:
	var snap := _stroke_snap if not _stroke_snap.is_empty() else _snap()
	var m: BattleMap = tb.state.map
	var changed_map := false
	var changed_fog := false
	for c in cells:
		if not m.in_bounds(c):
			continue
		match str(sel.kind):
			"terrain":
				var tv := int(sel.value)
				if tv in BattleMap.BLOCKING and not tb.state.token_at(c).is_empty():
					continue
				if m.terrain(c) != tv:
					m.set_terrain(c, tv)
					changed_map = true
				if tv == BattleMap.T.WATER and m.depth_at(c) != water_depth:
					m.set_depth(c, water_depth)
					changed_map = true
				if tv in [BattleMap.T.WALL, BattleMap.T.HIGH_COVER] and m.wall_at(c) != wall_look:
					m.set_wall(c, wall_look)
					changed_map = true
			"prop", "prop_erase", "prop_edit":
				if _place_prop(c):
					changed_map = true
			"wall":
				if m.wall_at(c) != int(sel.value):
					m.set_wall(c, int(sel.value))
					changed_map = true
			"ground":
				if m.ground_at(c) != int(sel.value):
					m.set_ground(c, int(sel.value))
					changed_map = true
			"start":
				for side in ["party", "enemy"]:
					m.starts[side] = (m.starts[side] as Array).filter(func(p): return Vector2i(int(p[0]), int(p[1])) != c)
				if str(sel.value) != "erase":
					(m.starts[str(sel.value)] as Array).append([c.x, c.y])
				changed_map = true
			"fog":
				if tb.state.fogged(c) != (str(sel.value) == "hide"):
					tb.state.set_fog(c, str(sel.value) == "hide")
					changed_fog = true
	if changed_map or changed_fog:
		if _stroke_snap.is_empty():
			_push(snap)
		elif not _stroke_pushed:
			_push(snap)
			_stroke_pushed = true
	if changed_map:
		tb._rebuild_map()
		tb._draw_zones()
		tb._recompute_reach()
	else:
		tb._rebuild_fog()


func _preview(cells: Array) -> void:
	if tb.has_method("_editor_preview"):
		tb._editor_preview(cells)


# ---------------------------------------------------------------- start squares

func place_on_starts() -> void:
	var m: BattleMap = tb.state.map
	for side in ["party", "enemy"]:
		var spots: Array = (m.starts[side] as Array).duplicate()
		for t in tb.state.tokens:
			if str(t.get("side", "")) != side or spots.is_empty() or bool(t.get("dead", false)):
				continue
			var p: Array = spots.pop_front()
			var c := Vector2i(int(p[0]), int(p[1]))
			if tb.state.can_place(int(t.id), c, BattleMap.size_cells(t.size)):
				t.cell = [c.x, c.y]
	tb._rebuild_tokens()
	tb._log("Tokens placed on the start squares.")


# ---------------------------------------------------------------- the library

static func maps_dir() -> String:
	if OS.has_feature("template"):
		return preload("res://ui/session.gd").app_dir().path_join("maps")
	return ProjectSettings.globalize_path("res://saves/maps")


## Windows reserves these device names even with an extension or in a different case.
static func usable_basename(base: String, fallback: String) -> String:
	if base.replace(".", "").strip_edges().is_empty():
		return fallback
	var stem := base.get_slice(".", 0).strip_edges().to_lower()
	if stem in ["con", "prn", "aux", "nul", "conin$", "conout$"] or (stem.length() == 4 and stem.left(3) in ["com", "lpt"] and stem.right(1) in "123456789¹²³"):
		return fallback + "-" + base
	return base


static func map_save_path(nm: String) -> String:
	var slug := nm.to_lower().strip_edges().replace(" ", "-")
	var re := RegEx.create_from_string("[^a-z0-9_-]")
	slug = re.sub(slug, "", true)
	slug = usable_basename(slug, "map")
	return maps_dir().path_join(slug + ".map.json")


func save_map(nm: String) -> String:
	DirAccess.make_dir_recursive_absolute(maps_dir())
	var path := map_save_path(nm)
	var d: Dictionary = tb.state.map.to_dict()
	d.bg = tb.state.bg
	d.bg_rect = tb.state.bg_rect
	d.heights = tb.state.heights
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		tb._log("Could not save map %s: %s." % [path.get_file(), error_string(FileAccess.get_open_error())])
		return ""
	f.store_string(JSON.stringify(d))
	f.close()
	return path


static func list_maps() -> Array:
	var out := []
	var dir := DirAccess.open(maps_dir())
	if dir == null:
		return out
	for fn in dir.get_files():
		if fn.ends_with(".map.json"):
			var p := maps_dir().path_join(fn)
			var d = JSON.parse_string(FileAccess.get_file_as_string(p))
			if typeof(d) == TYPE_DICTIONARY:
				out.append({"name": str(d.get("name", fn)), "path": p, "w": int(d.get("width", 0)), "h": int(d.get("height", 0))})
	out.sort_custom(func(a, b): return str(a.name) < str(b.name))
	return out


## Loads a library map into this table (tokens stay; those that don't fit move to a free square).
func load_map(path: String) -> void:
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(d) != TYPE_DICTIONARY:
		return
	var m := BattleMap.from_dict(d)
	tb.state.map = m
	tb.table_path = ""
	clear_history()
	_gen_before = {}
	tb.state.bg = str(d.get("bg", ""))
	tb.state.bg_rect = d.bg_rect if typeof(d.get("bg_rect")) == TYPE_ARRAY and d.bg_rect.size() == 4 else []
	tb.state.heights = {}
	for k in d.get("heights", {}):
		tb.state.heights[str(k)] = int(d.heights[k])
	tb.state.fog.clear()
	tb.state.zones.clear()
	tb.state.placed.clear()
	for t in tb.state.tokens:
		var c := TableState.cell_of(t)
		if not m.in_bounds(c) or not m.fits(c, BattleMap.size_cells(t.size)) or not tb.state.can_place(int(t.id), c, BattleMap.size_cells(t.size)):
			c = tb.state.free_cell_near(Vector2i(clampi(c.x, 0, m.width - 1), clampi(c.y, 0, m.height - 1)), BattleMap.size_cells(t.size))
			t.cell = [c.x, c.y]
	tb._rebuild_map()
	tb._rebuild_tokens()
	tb._recompute_reach()
	tb._log("[b]GM[/b]: the map is now [b]%s[/b] (%d x %d)." % [m.name, m.width, m.height])
