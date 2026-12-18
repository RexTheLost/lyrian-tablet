extends Node3D
## The 3D table (step 4, single player): map, standee tokens, camera, movement ranges, terrain
## painting, and the roll log with a dice roller, skill checks and saves.
##
## Scale: 1 world unit = 1 square = 5 ft, all under `map_root`, so VR can shrink the whole table
## later by scaling that one node.

const C_PARTY := Color("4f8fe0")
const C_ENEMY := Color("d9534f")
const C_NEUTRAL := Color("9aa0b4")
const C_ACCENT := Color("e2b55a")
const C_DIM := Color("7a6446")      # (ink: text sits on parchment since 0.23)
const C_BAD := Color("9c2a1c")
const C_OK := Color("2f6b2a")
const TERRAIN_COLORS := [Color("8d8370"), Color("3a3631"), Color("5a4630"), Color("8d8370"), Color("8d8370"), Color("5e4a36"), Color("7a6448"), Color("2f5f9a"), Color("6aa6cf")]
const MOVE_BAND_COLORS := [Color(0.25, 0.6, 1.0, 0.45), Color(0.2, 0.85, 0.75, 0.38),
	Color(1.0, 0.7, 0.25, 0.34), Color(1.0, 0.4, 0.35, 0.3)]

var rd: RulesData
var state := TableState.new()
var dice: Dice
var characters := {}            # token id -> Character (pcs)

# 3D
var map_root: Node3D
var floor_mesh: MeshInstance3D
var block_meshes: Array = []
var overlay: MultiMeshInstance3D
var path_overlay: MultiMeshInstance3D
var hover_mesh: MeshInstance3D
var token_nodes := {}           # id -> Node3D
var cam_pivot: Node3D
var cam: Camera3D
var yaw := -0.5
var pitch := 0.95
var dist := 22.0

# interaction
var selected := -1
var reach := {}
var hover_cell := Vector2i(-1, -1)
var last_pick := Vector2(-1, -1)     # where on the map the mouse / laser last pointed (picks a token on a shared square)
var painting := false
var paint_terrain := BattleMap.T.WALL
var dragging_orbit := false
var dragging_pan := false
var paint_down := false
var moving := false

# controller
const PAD_DEAD := 0.22
const PAD_CURSOR_SPEED := 7.0      # squares per second at full stick
var pad_active := false            # last input came from a controller
var pad_panel := false             # Menu button: controller drives the side panel instead of the map
var pad_cursor := Vector2(-1, -1)  # cursor position in squares (float)
var paint_btn: CheckButton
var paint_opt: OptionButton
var pad_hint: Label

# UI
var ui: CanvasLayer
var token_list: ItemList
var info_box: VBoxContainer
var log_label: RichTextLabel
var live_label: RichTextLabel        # the AI GM's text while it is still being written (streaming)
var roll_input: LineEdit
var status_label: Label
var monster_search := ""


var gm: GmTools
var inv: InventoryPanel      # PRIVATE BUILD: the inventory (ui/table/inventory_panel.gd)
var editor: MapEditor
var camp_ui: CampaignPanel       # step 9: scenes, sessions, interludes, log, journal, quests, notes
var campaign_view := {}          # online player: the campaign as the GM's game shares it
var ai_gm: AiDirector            # step 11: the AI GM (host only; settings in the campaign)
var net: TableNet                # online play (step 8); null when playing offline
var my_tokens: Array = []        # player: the token ids that are yours
var net_label: Label
var _last_map_json := ""
var player_view := false         # GM preview of what the players see (fog, hidden tokens)
var fog_overlay: MultiMeshInstance3D
var dice3d: Dice3D               # 3D dice for every roll
var face_cam: Node3D             # what token standees face (the Quest head in VR; else `cam`)
var vr: Node                     # the Quest rig while in VR (vr/vr_rig.gd), else null


func _ready() -> void:
	rd = RulesData.open()
	dice = Dice.new()
	gm = GmTools.new(self)
	editor = MapEditor.new(self)
	add_child(gm)
	inv = InventoryPanel.new(self)
	add_child(inv)
	camp_ui = CampaignPanel.new(self)
	add_child(camp_ui)
	ai_gm = AiDirector.new(self)
	add_child(ai_gm)
	_build_world()
	_build_ui()
	_rebuild_map()
	_rebuild_tokens()
	_update_camera()
	if Session.campaign and Session.mode != "join":
		var sd: Dictionary = Session.campaign.load_scene(Session.campaign.current_scene)
		if not sd.is_empty():
			apply_state_dict(sd)
		camp_ui.after_open()
		_quick_begin.call_deferred()
	if Session.mode != "":
		net = TableNet.new(self)
		add_child(net)
		# a device that can't make 3D minis itself asks a PC at the table (TableNet.request_forge)
		if not ModelJob.forge_supported():
			PictureMiniPanel.remote_forge = net.request_forge
		tree_exiting.connect(func(): PictureMiniPanel.remote_forge = Callable())
		if Session.mode == "host":
			net.start_host(Session.code, Session.resume_key)
		else:
			player_view = true
			net.start_join(Session.code, Session.sheet_path)
		_apply_role_ui()
	if touch_ui():
		_log("[color=#%s]Table ready. Rules %s. Tap a token to select it, tap a highlighted square to preview the move and tap it again to move. One finger drags the view, two fingers pinch to zoom and twist to turn. Panels hides the side panels.[/color]" % [C_DIM.to_html(false), rd.version])
	else:
		_log("[color=#%s]Table ready. Rules %s. Left-click a token to select it, then a highlighted square to move. Right-drag to turn the view, middle-drag or WASD to pan, wheel to zoom toward the mouse, double-click to centre on a square.[/color]" % [C_DIM.to_html(false), rd.version])


# ================================================================ world

func _build_world() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("15161c")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("9aa3b8")
	e.ambient_light_energy = 0.55
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	add_child(sun)

	map_root = Node3D.new()
	add_child(map_root)
	floor_mesh = MeshInstance3D.new()
	map_root.add_child(floor_mesh)

	overlay = _flat_multimesh(0.9, Color.WHITE, true)
	path_overlay = _flat_multimesh(0.34, Color(1, 0.85, 0.3, 0.9), false)
	# movement display: a faint outline of the reach, a line from the token to the cursor (snapped to
	# the squares), a mark where each Move action (AP) ends, and "movement left" above the cursor
	reach_outline = _box_multimesh(Vector3(1.0, 0.03, 0.1), Color(0.55, 0.85, 1.0, 0.85))
	path_line = _box_multimesh(Vector3(1.0, 0.03, 0.14), Color(1.0, 0.82, 0.3, 0.95))
	ap_marks = _box_multimesh(Vector3(0.3, 0.05, 0.3), Color(1, 1, 1, 0.95))
	move_label = Label3D.new()
	move_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	move_label.no_depth_test = true
	move_label.font_size = 64
	move_label.pixel_size = 0.0065
	move_label.outline_size = 16
	move_label.modulate = Color(1, 0.95, 0.8)
	move_label.visible = false
	map_root.add_child(move_label)
	_apply_move_style.call_deferred()
	hover_mesh = MeshInstance3D.new()
	var hm := PlaneMesh.new()
	hm.size = Vector2(0.98, 0.98)
	hover_mesh.mesh = hm
	var hmat := StandardMaterial3D.new()
	hmat.albedo_color = Color(1, 1, 1, 0.18)
	hmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hover_mesh.material_override = hmat
	map_root.add_child(hover_mesh)

	cam_pivot = Node3D.new()
	add_child(cam_pivot)
	cam = Camera3D.new()
	cam.fov = 50
	cam.far = 400
	cam_pivot.add_child(cam)

	dice3d = Dice3D.new()
	add_child(dice3d)
	dice.rolled.connect(func(sides, value):
		dice3d.show_roll(sides, value)
		if net != null:
			net.dice_rolled(sides, value))   # online: every player sees the dice land too


var reach_outline: MultiMeshInstance3D
var path_line: MultiMeshInstance3D
var ap_marks: MultiMeshInstance3D
var move_label: Label3D

## How the movement display looks (each player's own choice, kept in settings.json).
const MOVE_STYLE := {"line_color": "ffd14d", "line_alpha": 0.95, "line_width": 0.14,
	"outline_color": "8cd9ff", "outline_alpha": 0.85, "outline_width": 0.1,
	"mark_shape": "diamond", "mark_color": "ffffff", "mark_alpha": 0.95, "mark_size": 0.3, "label_size": 64}
const MARK_SHAPES := ["diamond", "square", "circle", "triangle", "ring"]


func _move_style() -> Dictionary:
	var s: Dictionary = MOVE_STYLE.duplicate()
	var mine = Session.settings.get("move_style", {})
	if mine is Dictionary:
		for k in mine:
			if s.has(k):
				s[k] = mine[k]
	return s


func _style_color(key: String) -> Color:
	var st := _move_style()
	var c := Color(str(st[key + "_color"]))
	c.a = float(st[key + "_alpha"])
	return c


## Rebuilds the line / outline / marker meshes from the style.
func _apply_move_style() -> void:
	if path_line == null:
		return
	var st := _move_style()
	(path_line.multimesh.mesh as BoxMesh).size = Vector3(1.0, 0.03, float(st.line_width))
	(reach_outline.multimesh.mesh as BoxMesh).size = Vector3(1.0, 0.03, float(st.outline_width))
	var sz := float(st.mark_size)
	var mesh: Mesh
	match str(st.mark_shape):
		"circle":
			var cy := CylinderMesh.new()
			cy.top_radius = sz * 0.5
			cy.bottom_radius = sz * 0.5
			cy.height = 0.05
			mesh = cy
		"triangle":
			var tr := CylinderMesh.new()
			tr.top_radius = sz * 0.6
			tr.bottom_radius = sz * 0.6
			tr.height = 0.05
			tr.radial_segments = 3
			mesh = tr
		"ring":
			var to := TorusMesh.new()
			to.inner_radius = sz * 0.3
			to.outer_radius = sz * 0.5
			mesh = to
		_:
			var bx := BoxMesh.new()
			bx.size = Vector3(sz, 0.05, sz)
			mesh = bx
	ap_marks.multimesh.mesh = mesh
	move_label.font_size = int(st.label_size)
	_recompute_reach()


func _move_style_dialog() -> void:
	var v: VBoxContainer = _open_modal("Move display")
	v.add_child(_heading("Tokens"))
	var mc := CheckBox.new()
	mc.text = "3D minis (off: flat standees)"
	mc.button_pressed = minis_on()
	mc.toggled.connect(func(on):
		Session.settings.minis = on
		Session.save_settings()
		_rebuild_tokens())
	v.add_child(mc)
	v.add_child(_rich("How the path line, the reach outline and the Move-action marks look (only on this device)."))
	var st := _move_style()
	var mine: Dictionary = (Session.settings.get("move_style", {}) as Dictionary).duplicate() if Session.settings.get("move_style", {}) is Dictionary else {}
	var save := func(k: String, val):
		mine[k] = val
		Session.settings.move_style = mine
		Session.save_settings()
		_apply_move_style()
	for part in [["line", "Path line"], ["outline", "Reach outline"], ["mark", "Move-action marks"]]:
		var key: String = part[0]
		v.add_child(_heading(part[1]))
		var row := HBoxContainer.new()
		v.add_child(row)
		var cp := ColorPickerButton.new()
		cp.color = Color(str(st[key + "_color"]))
		cp.edit_alpha = false
		cp.custom_minimum_size = Vector2(70, 32)
		cp.color_changed.connect(func(c): save.call(key + "_color", c.to_html(false)))
		row.add_child(cp)
		var al := HSlider.new()
		al.min_value = 0.1
		al.max_value = 1.0
		al.step = 0.05
		al.value = float(st[key + "_alpha"])
		al.custom_minimum_size.x = 140
		al.tooltip_text = "Transparency"
		al.value_changed.connect(func(x): save.call(key + "_alpha", x))
		var al_l := Label.new()
		al_l.text = "Opacity"
		row.add_child(al_l)
		row.add_child(al)
		var wk: String = key + ("_size" if key == "mark" else "_width")
		var ws := HSlider.new()
		ws.min_value = 0.04 if key != "mark" else 0.15
		ws.max_value = 0.4 if key != "mark" else 0.7
		ws.step = 0.01
		ws.value = float(st[wk])
		ws.custom_minimum_size.x = 140
		ws.value_changed.connect(func(x): save.call(wk, x))
		var ws_l := Label.new()
		ws_l.text = "Size" if key == "mark" else "Thickness"
		row.add_child(ws_l)
		row.add_child(ws)
		if key == "mark":
			var so := OptionButton.new()
			for sh in MARK_SHAPES:
				so.add_item(sh.capitalize())
				if sh == str(st.mark_shape):
					so.select(so.item_count - 1)
			so.item_selected.connect(func(i): save.call("mark_shape", MARK_SHAPES[i]))
			v.add_child(so)
	v.add_child(_heading("Label"))
	var ls := HSlider.new()
	ls.min_value = 32
	ls.max_value = 110
	ls.step = 2
	ls.value = int(st.label_size)
	ls.value_changed.connect(func(x): save.call("label_size", int(x)))
	v.add_child(ls)
	var r := HBoxContainer.new()
	v.add_child(r)
	r.add_child(_button("Reset", func():
		Session.settings.erase("move_style")
		Session.save_settings()
		_apply_move_style()
		_close_modal()))
	r.add_child(_button("Done", _close_modal))


func _box_multimesh(size: Vector3, color: Color) -> MultiMeshInstance3D:
	var mmi := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var bm := BoxMesh.new()
	bm.size = size
	mm.mesh = bm
	mmi.multimesh = mm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.render_priority = 8
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	map_root.add_child(mmi)
	return mmi


## The faint outline around the squares a token can stop on this turn.
func _draw_reach_outline(t: Dictionary) -> void:
	var mm := reach_outline.multimesh
	if t.is_empty() or reach.is_empty():
		mm.instance_count = 0
		return
	var n := BattleMap.size_cells(t.size)
	var inside := {}
	for c in reach:
		if not reach[c].get("pass_only", false) or c == TableState.cell_of(t):
			for f in state.map.footprint(c, n):
				inside[f] = true
	var segs := []
	for c in inside:
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if not inside.has(c + d):
				var mid := Vector3(c.x + 0.5 + d.x * 0.5, 0.04, c.y + 0.5 + d.y * 0.5)
				segs.append([mid, d.x != 0])
	mm.instance_count = segs.size()
	for i in segs.size():
		var b := Basis(Vector3.UP, PI / 2) if segs[i][1] else Basis()
		mm.set_instance_transform(i, Transform3D(b, segs[i][0]))
		mm.set_instance_color(i, _style_color("outline"))


## The path line from the token to `goal` with a mark at the end of each Move action.
func _draw_path_line(t: Dictionary, path: Array[Vector2i], speed: int, costs := {}) -> void:
	var lm := path_line.multimesh
	var am := ap_marks.multimesh
	var n := BattleMap.size_cells(t.size)
	var off := Vector3(0.5, 0.06, 0.5)
	if n > 1 and not path.is_empty():
		# a big token: run the line through square centres, along the square of its body you
		# pointed at (so it ends on the cursor), and light up every square it will stand on
		var grip := (hover_cell - path[-1]).clamp(Vector2i.ZERO, Vector2i(n - 1, n - 1))
		off = Vector3(grip.x + 0.5, 0.06, grip.y + 0.5)
		var pmm := path_overlay.multimesh
		pmm.instance_count = n * n
		var k := 0
		for dy in n:
			for dx in n:
				pmm.set_instance_transform(k, Transform3D(Basis(), Vector3(path[-1].x + dx + 0.5, 0.05, path[-1].y + dy + 0.5)))
				k += 1
	var pts: Array = [Vector3(TableState.cell_of(t).x, 0, TableState.cell_of(t).y) + off]
	for c in path:
		pts.append(Vector3(c.x, 0, c.y) + off)
	lm.instance_count = maxi(0, pts.size() - 1)
	for i in range(1, pts.size()):
		var a: Vector3 = pts[i - 1]
		var b: Vector3 = pts[i]
		var dir := b - a
		var len := dir.length()
		var basis := Basis(Vector3.UP, atan2(-dir.z, dir.x)) * Basis.from_scale(Vector3(len + 0.14, 1, 1))
		lm.set_instance_transform(i - 1, Transform3D(basis, (a + b) * 0.5))
		lm.set_instance_color(i - 1, _style_color("line"))
	var marks := []
	if speed > 0 and in_combat():
		var last := 0
		for c in path:
			var cost := int(costs.get(c, reach.get(c, {}).get("cost", 0)))
			var band := (cost - 1) / speed if cost > 0 else 0
			if band > last:
				marks.append(c)
				last = band
	am.instance_count = marks.size()
	for i in marks.size():
		var c: Vector2i = marks[i]
		mm_set(am, i, Vector3(c.x, 0, c.y) + off + Vector3(0, 0.02, 0), _style_color("mark"))


func mm_set(mm: MultiMesh, i: int, pos: Vector3, col: Color) -> void:
	var rot := PI / 4 if str(_move_style().mark_shape) == "diamond" else 0.0
	mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, rot), pos))
	mm.set_instance_color(i, col)


## The map editor's shape preview (the squares a rectangle / line will paint).
func _editor_preview(cells: Array) -> void:
	var mm := overlay.multimesh
	mm.instance_count = cells.size()
	for i in cells.size():
		var c: Vector2i = cells[i]
		mm.set_instance_transform(i, Transform3D(Basis(), Vector3(c.x + 0.5, 0.05, c.y + 0.5)))
		mm.set_instance_color(i, Color(1.0, 0.85, 0.3, 0.45))


func _clear_move_display() -> void:
	if path_line:
		path_line.multimesh.instance_count = 0
		ap_marks.multimesh.instance_count = 0
		if danger_marks:
			danger_marks.multimesh.instance_count = 0
		move_label.visible = false


func _flat_multimesh(size: float, color: Color, per_instance_color: bool) -> MultiMeshInstance3D:
	var mmi := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = per_instance_color
	var pm := PlaneMesh.new()
	pm.size = Vector2(size, size)
	mm.mesh = pm
	mmi.multimesh = mm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.vertex_color_use_as_albedo = per_instance_color
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mmi.material_override = mat
	map_root.add_child(mmi)
	return mmi


## Ground textures for the map editor (assets/ground, CC0 from ambientCG): natural, urban and fantasy.
const GROUNDS := ["grass", "dirt", "moss", "sand", "snow", "gravel", "rocks", "cobbles", "asphalt",
	"concrete", "tiles", "wood", "marble", "flagstones", "lava"]
var _ground_arr: Texture2DArray


func ground_names() -> Array:
	return ["Plain"] + GROUNDS.map(func(g): return str(g).capitalize())


## Wall looks (walls and pillars): the wall textures (assets/walls, CC0 from ambientCG), then
## every ground texture too. 0 = plain colour.
const WALL_LOOKS := ["brick", "oldbrick", "stoneblock", "cliff", "planks", "plaster"]
const WALL_LOOK_NAMES := ["Brick", "Old brick", "Stone blocks", "Cliff", "Planks", "Plaster"]
var _wall_mats := {}


func wall_names() -> Array:
	return ["Plain"] + WALL_LOOK_NAMES + GROUNDS.map(func(g): return str(g).capitalize())


func _wall_texture(look: int) -> Texture2D:
	if look <= 0:
		return null
	if look <= WALL_LOOKS.size():
		return load("res://assets/walls/%s.jpg" % WALL_LOOKS[look - 1])
	var gi := look - WALL_LOOKS.size() - 1
	return load("res://assets/ground/%s.jpg" % GROUNDS[gi]) if gi < GROUNDS.size() else null


## 3D minis for tokens (data/minis.json; models in assets/minis and assets/props, CC0, see
## assets/minis/CREDITS.txt). Settings "minis" off = the flat standees.
var _mini_catalog: Array = []
var _mini_scenes := {}


func minis_on() -> bool:
	return bool(Session.settings.get("minis", true))


func mini_catalog() -> Array:
	if _mini_catalog.is_empty():
		var j = JSON.parse_string(FileAccess.get_file_as_string("res://data/minis.json"))
		_mini_catalog = j if j is Array else []
	return _mini_catalog


func mini_info(id: String) -> Dictionary:
	if id.begins_with("user:"):
		return UserMinis.info(id)
	for p in mini_catalog():
		if str(p.id) == id:
			return p
	return {}


## The words a token is known by (monster type and name, or the character's race / ancestry).
func _token_words(t: Dictionary) -> String:
	var w := str(t.get("name", ""))
	if t.has("monster"):
		var m := rd.find("monsters", "monsterId", str(t.monster))
		w += " %s %s" % [m.get("type", ""), m.get("name", "")]
	elif t.has("custom"):
		w += " %s %s" % [t.custom.get("type", ""), t.custom.get("name", "")]
	var ch = characters.get(int(t.get("id", -1)))
	if ch != null:
		w += " %s %s %s human" % [ch.race_name, ch.subrace_name, ch.clan_name]
	return w.to_lower()


## The mini a token shows: its own pick, else one matched to its type / ancestry.
func mini_for(t: Dictionary) -> String:
	if str(t.get("mini", "")) != "":
		return str(t.mini)
	var ch = characters.get(int(t.get("id", -1)))
	if ch != null and "mini" in ch and str(ch.mini) != "":
		return str(ch.mini)
	return auto_mini(_token_words(t), str(t.get("name", "")))


## Best catalog match for some words (tags found in them score; ties picked by the name).
func auto_mini(words: String, salt := "") -> String:
	var have := {}
	var rx := RegEx.create_from_string("[a-z-]+")
	for m in rx.search_all(words.to_lower()):
		have[m.get_string()] = true
	var best := []
	var top := 0
	for p in mini_catalog():
		var score := 0
		for tag in str(p.get("tags", "")).split(" ", false):
			if have.has(tag):
				score += 1 if tag in ["human", "humanoid"] else 2
		if score > top:
			top = score
			best = [p]
		elif score == top and score > 0:
			best.append(p)
	if best.is_empty():
		for p in mini_catalog():
			if str(p.group) == "People":
				best.append(p)
	if best.is_empty():
		return ""
	return str(best[abs(hash(salt)) % best.size()].id)


## PRIVATE PROTOTYPE (equip on mini, 2026-12-11): a mini built from parts shows the character's gear.
const MiniEquip := preload("res://ui/mini_workshop/mini_equip.gd")
static var _equip_pack := {}       # pack dir -> manifest


## What the token's character wears and holds now: {gear, cloak} ({} gear = show the mini as built).
func _equip_of(t: Dictionary) -> Dictionary:
	var ch: Character = characters.get(int(t.get("id", -1)))
	if ch == null or rd == null:
		return {"gear": {}, "cloak": ""}
	var held := {}
	if t.has("hands"):            # (rules/hands.gd: only a fight's changes count; out of a fight, the loadout)
		held = Combat.Hands.held(cmb(), t)
	return {"gear": MiniEquip.gear_of(ch, rd, held), "cloak": MiniEquip.cloak_of(sheet_of(t))}


## The key of the dressed look (part of the token's signature: a change remakes the token).
func _dress_key(t: Dictionary, base_id: String) -> String:
	if not MiniEquip.dressable(base_id):
		return ""
	var e := _equip_of(t)
	return MiniEquip.key(base_id, e.gear, e.cloak)


## The mini id to show: the dressed copy of a parts-built mini, else the mini itself.
func _dressed_mini(t: Dictionary, base_id: String) -> String:
	if _dress_key(t, base_id) == "":
		return base_id
	var dir := str(MiniWorkshop.default_pack)
	if not _equip_pack.has(dir):
		_equip_pack[dir] = MiniAssembler.load_pack(dir) if FileAccess.file_exists(dir.path_join("pack.json")) else {}
	var e := _equip_of(t)
	return MiniEquip.dressed_id(_equip_pack[dir], dir, base_id, e.gear, e.cloak)


func _make_mini(t: Dictionary, n: int) -> TokenMini:
	if not minis_on():
		return null
	if t.get("swarm") is Dictionary:
		var sw := SwarmMini.new()
		sw.name = "Mini"
		sw.setup_swarm(t.swarm, n)
		return sw
	var id := _dressed_mini(t, mini_for(t))
	var info := mini_info(id)
	if info.is_empty():
		return null      # (your own mini not here yet: the standee until the file arrives)
	var model: Node3D = null
	if id.begins_with("user:"):
		model = UserMinis.instantiate(id)
	else:
		var f := str(info.file)
		if not _mini_scenes.has(f):
			_mini_scenes[f] = load(f)
		var ps: PackedScene = _mini_scenes[f]
		model = ps.instantiate() if ps else null
	if model == null:
		return null
	var mini := TokenMini.new()
	mini.name = "Mini"
	var fit := mini_fit(t, id)
	mini.setup(model, n, 0.08, info.get("anims", {}), fit)
	mini.set_meta("height_rule", str(fit.get("why", "")))
	return mini


## PRIVATE BUILD 2026-12-15 (mini sizing; Claude Opus): how tall this token's mini stands (rules/mini_height.gd):
## from its character's race, else the body its parts-built mini was made on, else (no race) the token's size.
## Its footprint is still the token's size alone.
const MiniHeight := preload("res://rules/mini_height.gd")


func mini_fit(t: Dictionary, shown_id := "") -> Dictionary:
	var id := shown_id if shown_id != "" else mini_for(t)
	var meta := UserMinis.meta(UserMinis.hash_of(id)) if id.begins_with("user:") and UserMinis.has(UserMinis.hash_of(id)) else {}
	var rec = meta.get("recipe", {})
	var body := str(rec.get("body", "")) if rec is Dictionary else ""
	var ch = characters.get(int(t.get("id", -1)))
	var p := MiniHeight.plan(ch if ch is Character else null, body, str(t.get("size", "Medium")), rd)
	if body != "":
		p["body_height"] = float(meta.get("body_height", 1.0))
	return p


## What a token's node is built from: a change means it's made again (else it's just updated).
func _token_sig(t: Dictionary) -> String:
	var mid := mini_for(t) if minis_on() else ""
	if mid.begins_with("user:") and not UserMinis.has(UserMinis.hash_of(mid)):
		mid += "?"      # its file hasn't arrived yet: rebuilt once it has
	var um := UserMinis.meta(UserMinis.hash_of(mid)) if mid.begins_with("user:") else {}
	return "%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s" % [mid, t.get("size", ""), t.get("side", ""), t.get("name", ""), t.has("hp"), JSON.stringify(um.get("anims", {})), JSON.stringify(t.get("swarm", {})),
		JSON.stringify(t.get("helm", [])), t.get("dead", false), _dress_key(t, mid) if minis_on() else "",
		MiniHeight.key(mini_fit(t)) if minis_on() else ""]      # (mini sizing 2026-12-15: a new race or size remakes the mini)


## The Mini... picker for a token (GM: any token; a player: their own). Online, players ask the GM.
func pick_mini(t: Dictionary) -> void:
	var v := _open_modal("Mini for %s" % t.name)
	var pk := MiniPicker.new(str(t.get("mini", "")))
	v.add_child(pk)
	var cancel := _button("Cancel", _close_modal)
	v.add_child(cancel)
	pk.picked.connect(func(id: String):
		_close_modal()
		set_mini(t, id))


func set_mini(t: Dictionary, id: String) -> void:
	if is_client():
		if id.begins_with("user:"):
			net.upload_mini(id)      # the GM (and so everyone) needs the file
		net.intent({"what": "set_mini", "id": int(t.id), "mini": id})
		return
	if id == "":
		t.erase("mini")
	else:
		t.mini = id
	var ch = characters.get(int(t.id))
	if ch != null and "mini" in ch:
		ch.mini = id
	_fit_rules_size(t)
	_rebuild_tokens()
	_recompute_reach()


## The size the rules give this token's form (FormSize): its character's, or the body its parts-built
## mini shows (an Arachne mini is a Large Arachne). "" when nothing says.
func rules_size(t: Dictionary) -> String:
	var ch = characters.get(int(t.get("id", -1)))
	if ch is Character:
		return FormSize.of_character(ch)
	return FormSize.of_body(FormSize.mini_body(str(t.get("mini", ""))), rd)


## PRIVATE BUILD 2026-12-13: a token smaller than its form's rules size grows to it (and moves to the
## nearest free spot if it no longer fits). Never shrinks one: a bigger token is the GM's choice.
func _fit_rules_size(t: Dictionary) -> void:
	var want := rules_size(t)
	if want == "" or FormSize.rank(want) <= FormSize.rank(str(t.get("size", "Medium"))):
		return
	var was := str(t.get("size", "Medium"))
	if state.set_size(t, want):
		_log("[color=#%s]%s is %s by the rules (was %s on the map).[/color]" % [C_DIM.to_html(false), t.name, want, was])


## The swarm look for a token (GM): kind, how many, colour, material, with a live preview.
func swarm_dialog(t: Dictionary) -> void:
	var v := _open_modal("Swarm look for %s" % t.name)
	var cfg: Dictionary = (t.swarm as Dictionary).duplicate() if t.get("swarm") is Dictionary else SwarmMini.defaults("nanite")
	var pv := SubViewportContainer.new()
	pv.custom_minimum_size = Vector2(320, 240)
	pv.stretch = true
	var vp := SubViewport.new()
	vp.own_world_3d = true
	pv.add_child(vp)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.12, 0.13, 0.17)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.7, 0.7, 0.75)
	env.environment = e
	vp.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 35, 0)
	vp.add_child(sun)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 1.1, 1.9)
	cam.rotation_degrees.x = -24
	cam.fov = 45
	vp.add_child(cam)
	var base := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.44
	cyl.bottom_radius = 0.46
	cyl.height = 0.06
	base.mesh = cyl
	vp.add_child(base)
	var holder := Node3D.new()
	vp.add_child(holder)
	var redraw := func():
		for c in holder.get_children():
			c.queue_free()
		var sw := SwarmMini.new()
		holder.add_child(sw)
		sw.setup_swarm(cfg, 1)
	var g := GridContainer.new()
	g.columns = 2
	var lk := Label.new()
	lk.text = "Kind"
	g.add_child(lk)
	var ko := OptionButton.new()
	var keys: Array = SwarmMini.KINDS.keys()
	for i in keys.size():
		ko.add_item(str(SwarmMini.KINDS[keys[i]]))
		if keys[i] == str(cfg.kind):
			ko.select(i)
	g.add_child(ko)
	var lc := Label.new()
	lc.text = "Count"
	g.add_child(lc)
	var cs := SpinBox.new()
	cs.min_value = 1
	cs.max_value = SwarmMini.MAX_COUNT
	cs.value = int(cfg.count)
	g.add_child(cs)
	var lco := Label.new()
	lco.text = "Colour"
	g.add_child(lco)
	var cp := ColorPickerButton.new()
	cp.color = Color.from_string(str(cfg.color), Color.WHITE)
	cp.custom_minimum_size = Vector2(120, 30)
	g.add_child(cp)
	var lm := Label.new()
	lm.text = "Material"
	g.add_child(lm)
	var mo := OptionButton.new()
	var mats: Array = SwarmMini.MATERIALS.keys()
	for i in mats.size():
		mo.add_item(str(mats[i]).capitalize())
		if mats[i] == str(cfg.material):
			mo.select(i)
	g.add_child(mo)
	ko.item_selected.connect(func(i):
		var d := SwarmMini.defaults(str(keys[i]))
		cfg.kind = d.kind
		cfg.count = d.count
		cfg.color = d.color
		cfg.material = d.material
		cs.set_value_no_signal(int(d.count))
		cp.color = Color.from_string(str(d.color), Color.WHITE)
		mo.select(mats.find(d.material))
		redraw.call())
	cs.value_changed.connect(func(x):
		cfg.count = int(x)
		redraw.call())
	cp.color_changed.connect(func(c):
		cfg.color = c.to_html(false)
		redraw.call())
	mo.item_selected.connect(func(i):
		cfg.material = str(mats[i])
		redraw.call())
	var row := HBoxContainer.new()
	row.add_child(pv)
	row.add_child(g)
	v.add_child(row)
	v.add_child(_rich("[color=#7a6446]A look only: the monster's rules stay the same. Split it into groups or merge groups back from its token.[/color]"))
	var br := HBoxContainer.new()
	v.add_child(br)
	br.add_child(_button("Use this swarm", func():
		t.swarm = cfg.duplicate()
		_close_modal()
		refresh_minis()
		_show_info()))
	if t.get("swarm") is Dictionary:
		br.add_child(_button("Remove swarm look", func():
			t.erase("swarm")
			_close_modal()
			refresh_minis()
			_show_info()))
	br.add_child(_button("Cancel", _close_modal))
	redraw.call()


## GM: split a swarm into 2-6 groups; each group's HP and count are set here (the first stays the
## original token, the others are new tokens next to it, joining the fight if one is running).
func split_dialog(t: Dictionary) -> void:
	var v := _open_modal("Split %s" % t.name)
	var rows := VBoxContainer.new()
	var groups := [2]
	var spins: Array = []
	var build := func():
		for c in rows.get_children():
			c.queue_free()
		spins.clear()
		var n: int = groups[0]
		var hp_total := int(t.get("hp", 0))
		var cnt_total := int(t.swarm.get("count", 1))
		var hdr := HBoxContainer.new()
		rows.add_child(hdr)
		for h in ["Group", "HP", "Count"]:
			var l := Label.new()
			l.text = h
			l.custom_minimum_size.x = 110
			hdr.add_child(l)
		for i in n:
			var r := HBoxContainer.new()
			rows.add_child(r)
			var gl := Label.new()
			gl.text = "%d%s" % [i + 1, " (this token)" if i == 0 else ""]
			gl.custom_minimum_size.x = 110
			r.add_child(gl)
			var hs := SpinBox.new()
			hs.min_value = 1
			hs.max_value = maxi(1, int(t.get("max_hp", hp_total)) * 2)
			hs.value = maxi(1, hp_total / n + (hp_total % n if i == 0 else 0))
			r.add_child(hs)
			var csn := SpinBox.new()
			csn.min_value = 1
			csn.max_value = SwarmMini.MAX_COUNT
			csn.value = maxi(1, cnt_total / n)
			r.add_child(csn)
			spins.append([hs, csn])
	var top := HBoxContainer.new()
	v.add_child(top)
	var tl := Label.new()
	tl.text = "Groups"
	top.add_child(tl)
	var gs := SpinBox.new()
	gs.min_value = 2
	gs.max_value = 6
	gs.value = 2
	gs.value_changed.connect(func(x):
		groups[0] = int(x)
		build.call())
	top.add_child(gs)
	v.add_child(rows)
	build.call()
	var br := HBoxContainer.new()
	v.add_child(br)
	br.add_child(_button("Split", func():
		var vals := spins.map(func(s): return [int(s[0].value), int(s[1].value)])
		_close_modal()
		split_swarm(t, vals)))
	br.add_child(_button("Cancel", _close_modal))


## vals = [[hp, count], ...]: the first for this token, one new token per further entry.
func split_swarm(t: Dictionary, vals: Array) -> Array:
	var made := []
	if vals.is_empty():
		return made
	var base_name := str(t.name)
	t.hp = int(vals[0][0])
	t.swarm.count = int(vals[0][1])
	var n := BattleMap.size_cells(t.size)
	for i in range(1, vals.size()):
		var c := t.duplicate(true)
		c.erase("id")
		c.hp = int(vals[i][0])
		c.swarm = (t.swarm as Dictionary).duplicate()
		c.swarm.count = int(vals[i][1])
		c.name = "%s (%d)" % [base_name, i + 1]
		var cell := state.free_cell_near(TableState.cell_of(t), n)
		c.cell = [cell.x, cell.y]
		var nt := state.add_token(c)
		if in_combat():
			for line in cmb().add_to_order(nt, int(t.get("initiative", 0))):
				_log(line)
		made.append(nt)
	_log("[b]%s[/b] splits into %d groups." % [base_name, vals.size()])
	_rebuild_tokens()
	_recompute_reach()
	_refresh_combat_panel()
	return made


## GM: merge another group of the same swarm look (within 2 squares) into this one.
func merge_dialog(t: Dictionary) -> void:
	var v := _open_modal("Merge into %s" % t.name)
	var near := merge_candidates(t)
	if near.is_empty():
		v.add_child(_rich("No other swarm group of the same kind within 2 squares."))
	for o in near:
		var oo: Dictionary = o
		v.add_child(_button("%s  (%d HP, %d)" % [oo.name, int(oo.get("hp", 0)), int(oo.swarm.get("count", 0))], func():
			_close_modal()
			merge_swarm(t, oo)))
	v.add_child(_button("Cancel", _close_modal))


func merge_candidates(t: Dictionary) -> Array:
	var out := []
	var c := TableState.cell_of(t)
	for o in state.tokens:
		if int(o.id) == int(t.id) or not (o.get("swarm") is Dictionary):
			continue
		if str(o.swarm.get("kind", "")) != str(t.swarm.get("kind", "")):
			continue
		var d := TableState.cell_of(o) - c
		if maxi(absi(d.x), absi(d.y)) <= 2:
			out.append(o)
	return out


func merge_swarm(t: Dictionary, o: Dictionary) -> void:
	t.hp = int(t.get("hp", 0)) + int(o.get("hp", 0))
	t.max_hp = maxi(int(t.get("max_hp", 0)), int(t.hp))
	t.swarm.count = mini(SwarmMini.MAX_COUNT, int(t.swarm.get("count", 0)) + int(o.swarm.get("count", 0)))
	if in_combat():
		var oi: int = (state.combat.order as Array).find(int(o.id))
		if oi >= 0:
			state.combat.order.remove_at(oi)
			if oi < int(state.combat.turn):
				state.combat.turn = int(state.combat.turn) - 1
	state.remove_token(int(o.id))
	_log("[b]%s[/b] merges into [b]%s[/b]." % [o.name, t.name])
	if selected == int(o.id):
		selected = int(t.id)
	_rebuild_tokens()
	_recompute_reach()
	_refresh_combat_panel()


## Remakes only the tokens whose mini changed (a mini file arrived, a pick, the toggle).
func refresh_minis() -> void:
	for t in state.tokens:
		var node: Node3D = token_nodes.get(int(t.id))
		if node and str(node.get_meta("sig", "")) != _token_sig(t):
			var mv := _move_of(node)
			node.queue_free()
			token_nodes.erase(int(t.id))
			_make_token(t)
			_carry_move(int(t.id), mv)


## The attacker's mini turns to the target and plays the first action role it has (else the
## fallback: the plain attack). The host tells the players' tables to show the same.
func mini_attack(att: Dictionary, def: Dictionary, roles: Array = [], fallback := "attack") -> void:
	if net != null and not is_client():
		net.anim(int(att.id), int(def.id), roles, fallback)
	var an: Node3D = token_nodes.get(int(att.id))
	var dn: Node3D = token_nodes.get(int(def.id))
	if an == null:
		return
	var mini: TokenMini = an.get_node_or_null("Mini")
	if mini:
		if dn and dn != an:
			mini.face(dn.position - an.position)
		mini.act(roles, fallback)


## PRIVATE PROTOTYPE (equip on mini, priority 4): the flying object of an attack or spell (arrow, bolt,
## bullet, thrown weapon, flask, spell bolt). Only a picture: it starts after the rules have been called
## (nothing waits for it, nothing reads it back) and only while minis are shown. The host tells the
## players' tables to show the same. `aim` = the aimed cell of an area (null when there is none).
const Projectiles := preload("res://ui/table/projectiles.gd")
var shots_flown: Array = []      # (tests) every shot started on this table: {"kind", "from", "to", "hand"}


func fly_shot(att: Dictionary, def: Dictionary, shot: Dictionary, aim = null) -> void:
	if shot.is_empty() or att.is_empty():
		return
	if aim is Vector2i:
		shot = shot.duplicate()
		shot["at"] = [aim.x, aim.y]
	if net != null and not is_client():
		net.shot(int(att.id), int(def.get("id", att.id)), shot)
	if not minis_on():
		return
	var aid := int(att.id)
	var did := int(def.get("id", aid))
	var to_cell: Array = shot.get("at", [])
	if did == aid and to_cell.is_empty():
		return                          # on itself: nothing flies
	var an: Node3D = token_nodes.get(aid)
	var mini0: TokenMini = an.get_node_or_null("Mini") if an else null
	var clip := mini0.last_clip if mini0 else ""
	var wait := Projectiles.release_of(clip)
	if wait > 0.0:
		await get_tree().create_timer(wait).timeout
	an = token_nodes.get(aid)
	if an == null or not is_instance_valid(an) or not minis_on():
		return
	var mini: TokenMini = an.get_node_or_null("Mini")
	var hand := Projectiles.hand_for(shot, clip)
	if mini and str(shot.get("kind", "")) == "thrown":
		mini.hide_held(hand)            # the weapon leaves the hand: only the flying copy shows until the move ends
	var from := Projectiles.hand_point(mini.model, hand) if mini and mini.model else Vector3.INF
	var size := mini.model.scale.x if mini and mini.model else 0.95
	if from == Vector3.INF:
		from = an.global_position + Vector3.UP * (mini.height * 0.6 if mini else 0.6)
	var to: Vector3
	var dn: Node3D = token_nodes.get(did)
	if not to_cell.is_empty():
		var c := Vector2i(int(to_cell[0]), int(to_cell[1]))
		to = map_root.global_transform * Vector3(c.x + 0.5, _stand_y(c) + 0.08, c.y + 0.5)
	elif dn != null and is_instance_valid(dn):
		var dm: TokenMini = dn.get_node_or_null("Mini")
		to = dn.global_position + Vector3.UP * ((dm.height * 0.55) if dm else 0.5)
	else:
		return
	var flat := Vector3(to.x - from.x, 0.0, to.z - from.z)
	if flat.length() > 0.001:
		from += flat.normalized() * Projectiles.muzzle_of(shot) * size      # from the barrel's end, not the wrist
	var ground := dn.global_position.y if (to_cell.is_empty() and dn != null and is_instance_valid(dn)) else to.y - 0.08
	var node := Projectiles.launch(map_root, from, to, shot, str(MiniWorkshop.default_pack), size, ground)
	if node:
		shots_flown.append({"kind": str(shot.get("kind", "")), "from": from, "to": to, "hand": hand, "clip": clip, "node": node})


## PRIVATE PROTOTYPE (throws round, 2026-12-11): the throw an item use or a throwing ability plays (THROWS-AUDIT.md Part B):
## flasks, bottles and potions: the overhand lob beyond 10 ft, the underhand toss within; a banana peel, smoke bomb or a
## handful of pepper: always underhand; a thrown weapon: the weapon's own throw. [] when nothing is thrown.
func throw_roles(user: Dictionary, ab: Dictionary, others: Array, area_ctx: Dictionary) -> Array:
	var item := str(ab.get("item", ""))
	var id := str(ab.get("id", ""))
	var aim = area_ctx.get("aim", null)
	if others.is_empty() and not (aim is Vector2i):
		return []                                   # used on itself: nothing is thrown
	var tech := ""
	if item != "" and (Projectiles.FLASKS.has(item) or Projectiles.THROWN_WHEN_ON_OTHERS.has(item)):
		tech = "lob"
	elif item == "" and Projectiles.THROW_ABILITIES.has(id):
		tech = str(Projectiles.THROW_ABILITIES[id].tech)
	match tech:
		"weapon":
			return ["attack_throw"]
		"under":
			return ["throw_under"]
		"lob":
			return ["throw_under", "throw_lob"] if throw_ft(user, others, aim) <= Projectiles.UNDERHAND_FT else ["throw_lob", "throw_under"]
	return []


## How far the throw goes, in feet: to the aimed cell of an area, else to the first target.
func throw_ft(user: Dictionary, others: Array, aim) -> int:
	if aim is Vector2i:
		var uc := TableState.cell_of(user)
		return maxi(absi(aim.x - uc.x), absi(aim.y - uc.y)) * BattleMap.FEET
	return cmb().distance_ft(user, others[0]) if not others.is_empty() else 0


## Action roles for a basic attack, most specific first: "heavy_bow", "heavy", "attack_bow".
static func attack_roles(kind: String, w: Dictionary) -> Array:
	var base := kind.trim_prefix("opp_")
	if base.begins_with("thrown") or base == "rock" or (w.get("ranged", false) and (w.has("switch_slot") or w.get("group", "") == "Set of Missiles")):
		return ["attack_throw"]
	var g := str(w.get("group", "")).to_lower().replace(" ", "_")
	if g == "":
		g = "unarmed" if str(w.get("name", "")) == "Unarmed" else ("ranged" if bool(w.get("ranged", false)) else "")
	var out := []
	if base == "heavy":
		if g != "":
			out.append("heavy_" + g)
		out.append("heavy")
	if g != "":
		out.append("attack_" + g)
	return out


## Action roles for an ability: a Spell casts (on an area, on itself, or at someone); an attack
## ability may have its own clip ("attack_<ability id>") before the weapon's.
static func ability_roles(ab: Dictionary, is_spell: bool, is_attack: bool, has_area: bool, on_others: bool, w: Dictionary) -> Array:
	var ability_id := str(ab.get("id", ""))
	var out := ["attack_" + ability_id.replace("-", "_")]
	if ability_id.begins_with("channel-eidolon--"):
		# Dispatch on the chosen Eidolon effect. Its parent action only chooses that effect.
		out.append("channel")
		if not is_spell:
			out.append("cast")
	if is_spell:
		if has_area:
			out.append("cast_area")
		elif not on_others:
			out.append("cast_self")
		out.append("cast")
	elif is_attack:
		out.append_array(attack_roles("light", w))
	else:
		out.append("ability_self" if not on_others else "ability")
	return out


## Map props (data/props.json; models in assets/props, CC0 Kenney / Poly Pizza, see its CREDITS.txt).
const PROP_TINTS := {"": Color(0, 0, 0, 0), "toxic": Color(0.35, 1.0, 0.2), "hellish": Color(1.0, 0.25, 0.05),
	"angelic": Color(1.0, 0.9, 0.55), "evil": Color(0.55, 0.15, 0.85), "frost": Color(0.45, 0.8, 1.0)}
var _prop_catalog: Array = []
var _prop_scenes := {}
var _prop_tint_mats := {}
var props_root: Node3D
var _props_key := "-"            # PRIVATE BUILD 2026-12-18 (host load; Claude Opus): the prop list the models were made from
var prop_nodes: Array = []      # [node, prop dict]


func prop_catalog() -> Array:
	if _prop_catalog.is_empty():
		var j = JSON.parse_string(FileAccess.get_file_as_string("res://data/props.json"))
		_prop_catalog = j if j is Array else []
	return _prop_catalog


func prop_info(id: String) -> Dictionary:
	for p in prop_catalog():
		if str(p.id) == id:
			return p
	return {}


func prop_themes() -> Array:
	var out := []
	for p in prop_catalog():
		if not out.has(str(p.theme)):
			out.append(str(p.theme))
	return out


## One placed prop as a 3D node: the model scaled so its footprint fills `size` squares, standing
## on the ground, turned, and tinted (a glow laid over it) when the GM picked a tint.
func _prop_node(p: Dictionary) -> Node3D:
	var info := prop_info(str(p.id))
	if info.is_empty():
		return null
	var f := str(info.file)
	if not _prop_scenes.has(f):
		_prop_scenes[f] = load(f)
	var ps: PackedScene = _prop_scenes[f]
	if ps == null:
		return null
	var model: Node3D = ps.instantiate()
	var holder := Node3D.new()
	holder.add_child(model)
	var box := AABB()
	var first := true
	var meshes := []
	var stack: Array = [model]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		if n is MeshInstance3D and (n as MeshInstance3D).mesh:
			meshes.append(n)
			var mi := n as MeshInstance3D
			var xf := _rel_xform(mi, model)
			var b := xf * mi.mesh.get_aabb()
			box = b if first else box.merge(b)
			first = false
	var s := clampi(int(p.get("size", 1)), 1, 5)
	var span := maxf(maxf(box.size.x, box.size.z), box.size.y * 0.5)      # thin, tall models (reeds) stay at most twice as tall as wide
	var k := (s * 0.92) / maxf(span, 0.01)
	model.scale = Vector3.ONE * k
	model.position = Vector3(-(box.position.x + box.size.x * 0.5) * k, -box.position.y * k, -(box.position.z + box.size.z * 0.5) * k)
	var cells := BattleMap.prop_cells(p)
	var ctr := Vector2.ZERO
	for c in cells:
		ctr += Vector2(c) + Vector2(0.5, 0.5)
	ctr /= cells.size()
	holder.position = Vector3(ctr.x, 0, ctr.y)
	holder.rotation.y = float(p.get("turn", 0.0))
	var tint := str(p.get("tint", ""))
	if tint != "" and PROP_TINTS.has(tint):
		if not _prop_tint_mats.has(tint):
			var om := StandardMaterial3D.new()
			om.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			om.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			var tc: Color = PROP_TINTS[tint]
			om.albedo_color = Color(tc.r, tc.g, tc.b, 0.55)      # over half the tint colour, unlit: it glows
			_prop_tint_mats[tint] = om
		for mi in meshes:
			(mi as MeshInstance3D).material_overlay = _prop_tint_mats[tint]
	return holder


func _rel_xform(n: Node3D, top: Node3D) -> Transform3D:
	var xf := Transform3D()
	var cur: Node = n
	while cur != null and cur != top:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


func _rebuild_props() -> void:
	if props_root == null:
		props_root = Node3D.new()
		map_root.add_child(props_root)
	# PRIVATE BUILD 2026-12-18 (host load; Claude Opus): the models are made again only when the prop list changed
	# (the map editor redraws the map for every brushed square)
	var key := JSON.stringify(state.map.props)
	if key == _props_key and prop_nodes.size() == props_root.get_child_count():
		_prop_fog()
		return
	_props_key = key
	for n in props_root.get_children():
		n.queue_free()
	prop_nodes.clear()
	for p in state.map.props:
		var node := _prop_node(p)
		if node:
			props_root.add_child(node)
			prop_nodes.append([node, p])
	_prop_fog()


## Players don't see props under fog (the GM does).
func _prop_fog() -> void:
	var hide_fogged := player_view or is_client()
	for pn in prop_nodes:
		var p: Dictionary = pn[1]
		(pn[0] as Node3D).visible = not (hide_fogged and state.fogged(Vector2i(int(p.x), int(p.y))))


## The material for a wall-type block with a look: the texture wrapped round it in world space.
func _wall_material(color: Color, look: int) -> StandardMaterial3D:
	var key := "%s/%d" % [color.to_html(), look]
	if _wall_mats.has(key):
		return _wall_mats[key]
	var mt := StandardMaterial3D.new()
	mt.roughness = 0.85
	var tex := _wall_texture(look)
	if tex == null:
		mt.albedo_color = color
	else:
		mt.albedo_texture = tex
		mt.uv1_triplanar = true
		mt.uv1_world_triplanar = true
		mt.uv1_scale = Vector3(0.6, 0.6, 0.6)
		mt.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_wall_mats[key] = mt
	return mt


func _ground_array() -> Texture2DArray:
	if _ground_arr != null:
		return _ground_arr
	var imgs: Array[Image] = []
	for g in GROUNDS:
		var tex: Texture2D = load("res://assets/ground/%s.jpg" % g)
		var im: Image = tex.get_image() if tex else Image.create(64, 64, false, Image.FORMAT_RGB8)
		if im.is_compressed():
			im.decompress()
		im.convert(Image.FORMAT_RGB8)
		if im.get_width() != 512:
			im.resize(512, 512)
		im.generate_mipmaps()
		imgs.append(im)
	_ground_arr = Texture2DArray.new()
	_ground_arr.create_from_images(imgs)
	return _ground_arr


var _cam_map_key := ""      # size + name of the map the camera was last centred for


func _rebuild_map() -> void:
	var m := state.map
	if dice3d and vr == null:
		dice3d.set_area(Rect2(0, 0, m.width, m.height), 0.0, 1.0, 2.5)
	var img := Image.create(m.width, m.height, false, Image.FORMAT_RGBA8)
	for y in m.height:
		for x in m.width:
			var tt := m.terrain(Vector2i(x, y))
			var tc: Color = TERRAIN_COLORS[tt]
			if tt == BattleMap.T.WATER:
				tc = tc.darkened(clampf((m.depth_at(Vector2i(x, y)) - BattleMap.DEFAULT_DEPTH) / 80.0, 0.0, 0.55))   # deeper = darker
			tc.a = 0.0 if tt == BattleMap.T.FLOOR else (0.6 if tt == BattleMap.T.DIFFICULT else 1.0)   # the map image shows through plain floor; 0.6 = striped
			img.set_pixel(x, y, tc)
	var pm := PlaneMesh.new()
	pm.size = Vector2(m.width, m.height)
	floor_mesh.mesh = pm
	floor_mesh.position = Vector3(m.width * 0.5, 0, m.height * 0.5)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://ui/table/grid.gdshader")
	mat.set_shader_parameter("terrain_tex", ImageTexture.create_from_image(img))
	mat.set_shader_parameter("map_size", Vector2(m.width, m.height))
	var any_ground := false
	var gimg := Image.create(m.width, m.height, false, Image.FORMAT_R8)
	for y in m.height:
		for x in m.width:
			var g := m.ground_at(Vector2i(x, y))
			if g > 0:
				any_ground = true
				gimg.set_pixel(x, y, Color8(g, 0, 0))
	mat.set_shader_parameter("has_ground", any_ground)
	if any_ground:
		mat.set_shader_parameter("ground_tex", ImageTexture.create_from_image(gimg))
		mat.set_shader_parameter("ground_arr", _ground_array())
	var bgt := _map_bg_texture()
	mat.set_shader_parameter("has_bg", bgt != null)
	if bgt != null:
		mat.set_shader_parameter("bg_tex", bgt)
		var r: Array = state.bg_rect if state.bg_rect.size() == 4 else [0, 0, m.width, m.height]
		mat.set_shader_parameter("bg_rect", Vector4(float(r[0]), float(r[1]), maxf(0.1, float(r[2])), maxf(0.1, float(r[3]))))
	floor_mesh.material_override = mat

	for n in block_meshes:
		n.queue_free()
	block_meshes.clear()
	# table slab under the map
	var slab := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(m.width + 3, 0.6, m.height + 3)
	slab.mesh = bm
	slab.position = Vector3(m.width * 0.5, -0.31, m.height * 0.5)
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color("5b3b22")
	wood.roughness = 0.7
	slab.material_override = wood
	map_root.add_child(slab)
	block_meshes.append(slab)
	# walls, pillars (high cover), crates (low cover)
	var kinds := {BattleMap.T.WALL: [Vector3(1, 1.1, 1), Color("4a4540")],
		BattleMap.T.HIGH_COVER: [Vector3(0.7, 1.0, 0.7), Color("7c766c")],
		BattleMap.T.LOW_COVER: [Vector3(0.8, 0.42, 0.8), Color("8a6239")],
		BattleMap.T.DOOR: [Vector3(0.9, 1.0, 0.25), Color("7a4a24")],
		BattleMap.T.DOOR_OPEN: [Vector3(0.9, 0.06, 0.25), Color("9a6a3c")],
		BattleMap.T.WATER: [Vector3(1.0, 0.03, 1.0), Color("2f5f9a")],
		BattleMap.T.SHALLOW: [Vector3(1.0, 0.02, 1.0), Color("6aa6cf")]}
	var groups := {}      # [kind, look] -> cells (walls and pillars can carry a look)
	var under_props := {}      # a prop's own model stands there instead of a block
	for p in m.props:
		for pc in BattleMap.prop_cells(p):
			under_props[pc] = true
	for y in m.height:
		for x in m.width:
			var c0 := Vector2i(x, y)
			var k0 := m.terrain(c0)
			if kinds.has(k0) and not under_props.has(c0):
				var look := m.wall_at(c0) if k0 in [BattleMap.T.WALL, BattleMap.T.HIGH_COVER] else 0
				if k0 == BattleMap.T.WATER:
					look = m.depth_at(c0)      # one group per depth: deeper water is darker
				var gk := Vector2i(k0, look)
				if not groups.has(gk):
					groups[gk] = []
				(groups[gk] as Array).append(c0)
	for gk in groups:
		var k: int = gk.x
		var cells: Array = groups[gk]
		var mmi := MultiMeshInstance3D.new()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		var box := BoxMesh.new()
		box.size = kinds[k][0]
		mm.mesh = box
		mm.instance_count = cells.size()
		for i in cells.size():
			var c: Vector2i = cells[i]
			mm.set_instance_transform(i, Transform3D(Basis(), Vector3(c.x + 0.5, kinds[k][0].y * 0.5, c.y + 0.5)))
		mmi.multimesh = mm
		if k == BattleMap.T.WATER:
			var wc: Color = kinds[k][1]
			mmi.material_override = _wall_material(wc.darkened(clampf((gk.y - BattleMap.DEFAULT_DEPTH) / 80.0, 0.0, 0.55)), 0)
		else:
			mmi.material_override = _wall_material(kinds[k][1], gk.y)
		map_root.add_child(mmi)
		block_meshes.append(mmi)
	# centre the view only on another map (size or name); redraws (doors, ground, props, a host's
	# map sync) keep it
	var mkey := "%dx%d %s" % [m.width, m.height, m.name]
	if mkey != _cam_map_key:
		_cam_map_key = mkey
		cam_pivot.position = Vector3(m.width * 0.5, 0, m.height * 0.5)
	_rebuild_props()
	_rebuild_fog()
	_draw_zones()


var zone_overlay: MultiMeshInstance3D


## Lasting ability zones, tinted on the map (green for the party's, red for enemies').
func _draw_zones() -> void:
	if zone_overlay == null:
		zone_overlay = _flat_multimesh(0.96, Color.WHITE, true)
	var mm := zone_overlay.multimesh
	var cells := []
	var cols := []
	for z in state.zones:
		if bool(z.get("hidden_ward", false)) and (player_view or is_client()):
			continue      # Hidden Wards: players don't see them until they trigger
		var o := state.token(int(z.owner))
		var col := Color(1.0, 0.55, 0.1, 0.45) if str(o.get("side", "party")) == "party" else Color(0.95, 0.2, 0.2, 0.45)
		for c in cmb().zone_cells(z):
			if state.map.in_bounds(c):
				cells.append(c)
				cols.append(col)
	if painting and not (player_view or is_client()):
		# the map editor: party (blue) and enemy (red) start squares
		for side in ["party", "enemy"]:
			for p0 in state.map.starts.get(side, []):
				var sc := Vector2i(int(p0[0]), int(p0[1]))
				if state.map.in_bounds(sc):
					cells.append(sc)
					cols.append(Color(0.25, 0.55, 1.0, 0.7) if side == "party" else Color(0.95, 0.25, 0.25, 0.7))
	for k in state.heights:
		# raised ground (green, stronger the higher) and pits (dark blue)
		var hv := int(state.heights[k])
		var p := str(k).split(",")
		var hc := Vector2i(int(p[0]), int(p[1]))
		if hv != 0 and state.map.in_bounds(hc):
			cells.append(hc)
			cols.append(Color(0.35, 0.8, 0.35, clampf(0.2 + hv / 60.0, 0.2, 0.6)) if hv > 0 else Color(0.1, 0.15, 0.45, clampf(0.25 - hv / 60.0, 0.25, 0.7)))
	mm.instance_count = cells.size()
	for i in cells.size():
		var c: Vector2i = cells[i]
		mm.set_instance_transform(i, Transform3D(Basis(), Vector3(c.x + 0.5, 0.008, c.y + 0.5)))
		mm.set_instance_color(i, cols[i])


## The scene's light on the map: unlit squares are shaded (dim lightly, dark heavily, magical
## Darkness almost black). In player view, squares the party can't see are dark.
var light_overlay: MultiMeshInstance3D


func _draw_light() -> void:
	if light_overlay == null:
		light_overlay = _flat_multimesh(1.0, Color.WHITE, true)
		(light_overlay.material_override as StandardMaterial3D).render_priority = 5
	var mm := light_overlay.multimesh
	var c := cmb()
	var cells := []
	var cols := []
	var m := state.map
	var any_dark := state.light != "bright" or state.zones.any(func(z): return bool(z.get("dark", false)))
	if any_dark:
		for y in m.height:
			for x in m.width:
				var cc := Vector2i(x, y)
				var a := 0.0
				if c.in_magic_dark(cc):
					a = 0.82
				elif not c.lit(cc):
					a = 0.32 if state.light == "dim" else 0.6
				if (player_view or is_client()) and a > 0.0 and not c.cell_seen_by("party", cc):
					a = maxf(a, 0.85)
				elif (player_view or is_client()) and c.cell_seen_by("party", cc):
					a = minf(a, 0.25)
				if a > 0.0:
					cells.append(cc)
					cols.append(Color(0.02, 0.03, 0.08, a))
	mm.instance_count = cells.size()
	for i in cells.size():
		var cc: Vector2i = cells[i]
		mm.set_instance_transform(i, Transform3D(Basis(), Vector3(cc.x + 0.5, 0.03, cc.y + 0.5)))
		mm.set_instance_color(i, cols[i])


## Fog of war: shaded for the GM, solid black in player view.
func _rebuild_fog() -> void:
	_draw_light()
	if fog_overlay == null:
		fog_overlay = _flat_multimesh(1.0, Color.WHITE, true)
		(fog_overlay.material_override as StandardMaterial3D).render_priority = 10   # over the move bands
	var mm := fog_overlay.multimesh
	var cells := []
	for k in state.fog:
		var p := str(k).split(",")
		var c := Vector2i(int(p[0]), int(p[1]))
		if state.map.in_bounds(c):
			cells.append(c)
	mm.instance_count = cells.size()
	var col := Color(0.03, 0.03, 0.05, 1.0) if player_view else Color(0.05, 0.05, 0.12, 0.55)
	for i in cells.size():
		var c: Vector2i = cells[i]
		mm.set_instance_transform(i, Transform3D(Basis(), Vector3(c.x + 0.5, 1.25 if player_view else 0.05, c.y + 0.5)))
		mm.set_instance_color(i, col)
	for t in state.tokens:
		_update_token_label(t)
	_prop_fog()


# ================================================================ tokens

func _side_color(side: String) -> Color:
	return {"party": C_PARTY, "enemy": C_ENEMY}.get(side, C_NEUTRAL)


func _initials(n: String) -> String:
	var parts := n.strip_edges().split(" ", false)
	if parts.is_empty():
		return "?"
	if parts.size() == 1:
		return parts[0].substr(0, 2).to_upper()
	return (parts[0][0] + parts[-1][0]).to_upper()


func _rebuild_tokens() -> void:
	_draw_light()
	# PRIVATE BUILD 2026-12-18 (host load; Claude Opus): like a player's table (apply_snapshot), a token whose
	# signature did not change keeps its node (and its mini) and is only put in place and updated; the rest are made again.
	# throws round (2026-12-11): a mini in the middle of a move carries on with it in its new node (see TokenMini.carry_on)
	var old := token_nodes
	token_nodes = {}
	var carry := {}
	for t in state.tokens:
		var tid := int(t.id)
		var node = old.get(tid)
		if is_instance_valid(node) and not node.is_queued_for_deletion() and str(node.get_meta("sig", "")) == _token_sig(t):
			old.erase(tid)
			token_nodes[tid] = node
			node.position = _token_pos(t)
			_update_token_label(t)
		else:
			if is_instance_valid(node):
				carry[tid] = _move_of(node)
				old.erase(tid)
				node.queue_free()
			_make_token(t)
	for id in old:
		if is_instance_valid(old[id]):
			old[id].queue_free()
	for id in carry:
		_carry_move(id, carry[id])
	_refresh_token_list()
	_show_info()


## The move a token's mini is in the middle of ([] = none): [clip, position, last clip].
func _move_of(node: Node3D) -> Array:
	var m0 = node.get_node_or_null("Mini") if node else null
	if m0 is TokenMini and m0.anim and m0.anim.is_playing() and m0._busy and str(m0.anim.current_animation) == m0.last_clip:
		return [str(m0.anim.current_animation), m0.anim.current_animation_position, m0.last_clip]
	return []


## The token made again goes on with that move (throws round: a flask thrown from the sheet remakes the token mid-throw).
func _carry_move(id: int, mv: Array) -> void:
	var m1 = token_nodes[id].get_node_or_null("Mini") if (not mv.is_empty() and token_nodes.has(id)) else null
	if m1 is TokenMini:
		m1.carry_on(str(mv[0]), float(mv[1]), str(mv[2]))
	_refresh_token_list()
	_show_info()


func _make_token(t: Dictionary) -> void:
	var n := BattleMap.size_cells(t.size)
	var root := Node3D.new()
	map_root.add_child(root)
	token_nodes[int(t.id)] = root
	root.position = _token_pos(t)
	var col := _side_color(t.side)
	var base := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.42 * n
	cyl.bottom_radius = 0.44 * n
	cyl.height = 0.08
	base.mesh = cyl
	base.position.y = 0.04
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = col.darkened(0.25)
	base.material_override = bmat
	root.add_child(base)
	var ring := MeshInstance3D.new()
	ring.name = "Ring"
	var tm := TorusMesh.new()
	tm.inner_radius = 0.46 * n
	tm.outer_radius = 0.54 * n
	ring.mesh = tm
	ring.position.y = 0.05
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = C_ACCENT
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material_override = rmat
	ring.visible = int(t.id) == selected
	root.add_child(ring)
	var turn := MeshInstance3D.new()
	turn.name = "TurnRing"
	var tt := TorusMesh.new()
	tt.inner_radius = 0.56 * n
	tt.outer_radius = 0.64 * n
	turn.mesh = tt
	turn.position.y = 0.04
	var tmat := StandardMaterial3D.new()
	tmat.albedo_color = C_TURN
	tmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	turn.material_override = tmat
	turn.visible = false
	root.add_child(turn)
	# standee: card + text, turned to face the camera every frame
	var face := Node3D.new()
	face.name = "Face"
	root.add_child(face)
	var card_root := Node3D.new()
	card_root.name = "Card"
	face.add_child(card_root)
	var card := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.72, 0.95) * n
	card.mesh = qm
	card.position.y = 0.08 + 0.475 * n
	var cmat := StandardMaterial3D.new()
	cmat.albedo_color = col.darkened(0.45)
	cmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	card.material_override = cmat
	card_root.add_child(card)
	var border := MeshInstance3D.new()
	var bq := QuadMesh.new()
	bq.size = Vector2(0.8, 1.03) * n
	border.mesh = bq
	border.position = Vector3(0, card.position.y, -0.01)
	var bomat := StandardMaterial3D.new()
	bomat.albedo_color = col
	bomat.cull_mode = BaseMaterial3D.CULL_DISABLED
	border.material_override = bomat
	card_root.add_child(border)
	var ini := Label3D.new()
	ini.text = _initials(str(t.name))
	ini.font_size = 96
	ini.pixel_size = 0.004 * n
	ini.position = Vector3(0, card.position.y + 0.05 * n, 0.01)
	ini.outline_size = 0
	card_root.add_child(ini)
	# a 3D mini instead of the card (when minis are on and one fits this token)
	var ship := str(t.get("kind", "")) == "airship"
	var mini: TokenMini = null if ship else _make_mini(t, n)
	if mini:
		root.add_child(mini)
		card_root.visible = false
	if ship:
		# an airship is drawn as its deck: a wooden platform the crew stands on, with the helm marked
		card_root.visible = false
		base.visible = false
		var deck := MeshInstance3D.new()
		var bx := BoxMesh.new()
		bx.size = Vector3(n * 0.96, 0.12, n * 0.96)
		deck.mesh = bx
		deck.position.y = -0.04
		var dm := StandardMaterial3D.new()
		dm.albedo_color = Color("8a6238") if not bool(t.get("dead", false)) else Color("4a3a2c")
		deck.material_override = dm
		root.add_child(deck)
		var rim := MeshInstance3D.new()
		var rb := BoxMesh.new()
		rb.size = Vector3(n * 1.0, 0.06, n * 1.0)
		rim.mesh = rb
		rim.position.y = -0.12
		var rm := StandardMaterial3D.new()
		rm.albedo_color = col.darkened(0.2)
		rim.material_override = rm
		root.add_child(rim)
		var hl: Array = t.get("helm", [0, 0])
		var helm := MeshInstance3D.new()
		helm.name = "Helm"
		var hc := CylinderMesh.new()
		hc.top_radius = 0.3
		hc.bottom_radius = 0.3
		hc.height = 0.03
		helm.mesh = hc
		helm.position = Vector3(int(hl[0]) + 0.5 - n * 0.5, 0.035, int(hl[1]) + 0.5 - n * 0.5)
		var hm := StandardMaterial3D.new()
		hm.albedo_color = C_ACCENT
		hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		helm.material_override = hm
		root.add_child(helm)
	# HP bar above the card / mini (world-sized, so neighbours never overlap)
	# (mini sizing 2026-12-15: over a mini, the bar sits just over the mini itself, as small or tall as it is)
	var bar_y := (mini.height + 0.15) if mini else 0.08 + 1.03 * n + 0.1
	var bar_bg := MeshInstance3D.new()
	var bgq := QuadMesh.new()
	bgq.size = Vector2(0.76 * n, 0.1)
	bar_bg.mesh = bgq
	bar_bg.position = Vector3(0, bar_y, 0)
	var bgm := StandardMaterial3D.new()
	bgm.albedo_color = Color(0.08, 0.08, 0.1)
	bgm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bgm.cull_mode = BaseMaterial3D.CULL_DISABLED
	bar_bg.material_override = bgm
	bar_bg.visible = t.has("hp")
	face.add_child(bar_bg)
	var bar := MeshInstance3D.new()
	bar.name = "HpBar"
	var bq2 := QuadMesh.new()
	bq2.size = Vector2(0.72 * n, 0.07)
	bar.mesh = bq2
	bar.position = Vector3(0, bar_y, 0.005)
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.cull_mode = BaseMaterial3D.CULL_DISABLED
	bar.material_override = fm
	bar.visible = t.has("hp")
	face.add_child(bar)
	# name + HP text: constant size on screen, shown for the selected / hovered token
	var label := Label3D.new()
	label.name = "Label"
	label.font_size = 26
	label.fixed_size = true
	label.pixel_size = 0.0008
	label.outline_size = 8
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = Vector3(0, bar_y + 0.25, 0)
	label.visible = false
	root.add_child(label)
	# initials lying on the base, readable from straight above
	var flat := Label3D.new()
	flat.text = ini.text
	flat.font_size = 64
	flat.pixel_size = 0.0045 * n
	flat.rotation_degrees = Vector3(-90, 0, 0)
	flat.position = Vector3(0, 0.085, 0.22 * n)
	flat.outline_size = 0
	flat.modulate = Color(1, 1, 1, 0.85)
	root.add_child(flat)
	root.set_meta("sig", _token_sig(t))
	_update_token_label(t)
	if mini:
		mini.fresh = false


func _update_token_label(t: Dictionary) -> void:
	var node: Node3D = token_nodes.get(int(t.id))
	if node == null:
		return
	var label: Label3D = node.get_node("Label")
	var hp := ""
	if t.has("hp"):
		hp = "\n%d / %d HP" % [t.hp, t.get("max_hp", t.hp)]
	var tags := _conditions(t)
	var hidden := state.hidden_from_players(t)
	node.visible = not (player_view and hidden)
	var zt := ""
	if TableState.deck_of(t) >= 0:
		zt = " (on deck, %d ft up)" % (state.deck_elev(t) + int(t.get("elev", 0)))
	elif int(t.get("elev", 0)) > 0:
		zt = " (%d ft up)" % int(t.elev)
	elif int(t.get("depth", 0)) > 0:
		zt = " (%d ft under)" % int(t.depth)
	label.text = str(t.name) + zt + (" (hidden)" if hidden else "") + hp + ("\n" + ", ".join(tags) if not tags.is_empty() else "")
	label.modulate = Color("ee7a6e") if t.has("hp") and int(t.hp) <= 0 else Color.WHITE
	node.get_node("TurnRing").visible = in_combat() and int(t.id) == cmb().current_id()
	# prone / downed standees lean back, the dead lie flat and fade
	var face: Node3D = node.get_node("Face")
	var lean := 0.0
	if bool(t.get("dead", false)):
		lean = 1.45
	elif bool(t.get("prone", false)) or bool(t.get("downed", false)):
		lean = 0.9
	var mini: TokenMini = node.get_node_or_null("Mini")
	if mini:
		# minis play their fall; a lost HP plays the hit
		mini.set_down(bool(t.get("dead", false)) or bool(t.get("downed", false)) or (t.has("hp") and int(t.hp) <= 0))
		if t.has("hp"):
			if node.has_meta("hp") and int(t.hp) < int(node.get_meta("hp")):
				mini.hit()
			node.set_meta("hp", int(t.hp))
	else:
		face.rotation.x = -lean
	label.visible = int(t.id) == selected or (state.map.in_bounds(hover_cell) and int(_token_here(hover_cell).get("id", -1)) == int(t.id))
	node.get_node("Ring").visible = int(t.id) == selected
	if t.has("hp"):
		var bar: MeshInstance3D = node.get_node("Face/HpBar")
		var frac := clampf(float(t.hp) / maxf(1.0, float(t.get("max_hp", t.hp))), 0.0, 1.0)
		var full_w: float = 0.72 * BattleMap.size_cells(t.size)
		bar.scale.x = maxf(0.001, frac)
		bar.position.x = -full_w * (1.0 - frac) * 0.5
		(bar.material_override as StandardMaterial3D).albedo_color = Color("d9534f").lerp(Color("6fcf7a"), frac)


func _token_pos(t: Dictionary) -> Vector3:
	var m := state.mount_of(t)
	if not m.is_empty():
		return _token_pos(m) + Vector3(0, 0.55, 0)      # a rider sits on top of the mount
	var n := BattleMap.size_cells(t.size)
	var c := TableState.cell_of(t)
	var off := _share_offset(t)
	# in the air: 0.055 per ft (a 10 ft wall is 1.1 tall); under water: sunk a little (the depth shows in the label)
	var zy := float(int(t.get("elev", 0)) + state.deck_elev(t)) * 0.055 - minf(0.12, float(int(t.get("depth", 0))) * 0.01)
	var sy := 0.0 if (str(t.get("kind", "")) == "airship" or TableState.deck_of(t) >= 0) else _stand_y(c, n)      # a deck floats over walls
	return Vector3(c.x + n * 0.5 + off.x, sy + zy, c.y + n * 0.5 + off.y)


## Tiny creatures share squares (up to 4): when a square holds more than one token, each Tiny one
## shrinks to half size and sits in a corner of it (anyone bigger stays in the middle).
func _share_offset(t: Dictionary) -> Vector2:
	var node: Node3D = token_nodes.get(int(t.id))
	if not TableState.is_tiny(t) or t.has("mount"):
		if node:
			node.set_meta("ts", 1.0)
		return Vector2.ZERO
	var here: Array = state.tokens_at(TableState.cell_of(t)).filter(func(o): return not o.has("mount"))
	if here.size() < 2:
		if node:
			node.set_meta("ts", 1.0)
		return Vector2.ZERO
	var tinies := here.filter(func(o): return TableState.is_tiny(o))
	tinies.sort_custom(func(a, b): return int(a.id) < int(b.id))
	var i := tinies.find(t) % 4
	if node:
		node.set_meta("ts", 0.5)
	return [Vector2(-0.25, -0.25), Vector2(0.25, -0.25), Vector2(-0.25, 0.25), Vector2(0.25, 0.25)][i]


## What a click on `c` selects: the token under the pointer, or {} (move there) when the selected
## token may stop on that square by sharing it (Tiny) and the click isn't on a token's own disc.
func _pick_token(c: Vector2i) -> Dictionary:
	var t := _token_here(c)
	if t.is_empty() or selected < 0 or int(t.id) == selected or manual_active():
		return t
	var dc := move_dest(c)
	if dc != c or not reach.has(c) or bool(reach[c].get("pass_only", false)):
		return t
	var node: Node3D = token_nodes.get(int(t.id))
	var r := 0.25 * (float(node.get_meta("ts", 1.0)) if node else 1.0)
	var p := _token_pos(t)
	return t if Vector2(p.x, p.z).distance_to(last_pick) <= r else {}


## The token under the pointer on square `c`: on a shared square, the one drawn nearest the point
## the mouse (or laser) last hit.
func _token_here(c: Vector2i) -> Dictionary:
	var here := state.tokens_at(c)
	if here.size() < 2:
		return state.token_at(c)
	if Vector2i(floori(last_pick.x), floori(last_pick.y)) != c:
		return state.token_at(c)
	var best := {}
	var bd := INF
	for o in here:
		if str(o.get("kind", "")) == "mount" and o.has("rider"):
			continue     # its rider is the one drawn there
		var p := _token_pos(o)
		var d := Vector2(p.x, p.z).distance_to(last_pick)
		if d < bd:
			bd = d
			best = o
	return best if not best.is_empty() else state.token_at(c)


## How high a token stands: on top of a wall it climbed (walls are 1.1 tall on the table).
func _stand_y(c: Vector2i, n := 1) -> float:
	for f in state.map.footprint(c, n):
		if state.map.terrain(f) == BattleMap.T.WALL:
			return 1.1
	return 0.0


var token_nameplates := preload("res://ui/table/token_nameplates.gd").new()


func _process(_delta: float) -> void:
	_pad_axes(_delta)
	_sync_mounts()
	var cp := (face_cam if face_cam else cam).global_position
	var selected_label: Label3D
	var hovered_label: Label3D
	for id in token_nodes:
		var node: Node3D = token_nodes[id]
		var label: Label3D = node.get_node("Label")
		if label.is_visible_in_tree():
			if int(id) == selected:
				selected_label = label
			else:
				hovered_label = label
		var face: Node3D = node.get_node("Face")
		var ts: float = node.get_meta("ts", 1.0)
		if absf(node.scale.x - ts) > 0.001:
			node.scale = Vector3.ONE * lerpf(node.scale.x, ts, minf(1.0, _delta * 12.0)) if absf(node.scale.x - ts) > 0.01 else Vector3.ONE * ts
		var d := cp - node.global_position
		face.rotation.y = atan2(d.x, d.z)
		var mini: TokenMini = node.get_node_or_null("Mini")
		if mini:
			# walking while the token slides along its path, facing the way it goes
			var prev: Vector3 = node.get_meta("pp", node.position)
			var step: Vector3 = node.position - prev
			mini.set_moving(step.length() > 0.0005)
			if step.length() > 0.0005:
				mini.face(step)
			node.set_meta("pp", node.position)
	var pan := Vector2.ZERO
	if not _typing():
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			pan.y -= 1
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			pan.y += 1
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			pan.x -= 1
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			pan.x += 1
		if Input.is_key_pressed(KEY_Q):
			yaw += _delta * 1.5
			_update_camera()
		if Input.is_key_pressed(KEY_E):
			yaw -= _delta * 1.5
			_update_camera()
	if pan != Vector2.ZERO:
		_pan(pan * _delta * dist * 0.6)
	token_nameplates.arrange(selected_label, hovered_label, cam if not face_cam else null)


func _typing() -> bool:
	var f := get_viewport().gui_get_focus_owner()
	return f is LineEdit or f is SpinBox or f is TextEdit


# ================================================================ camera + input

func _update_camera() -> void:
	pitch = clampf(pitch, 0.25, 1.55)
	dist = clampf(dist, 4.0, 60.0)
	cam_pivot.rotation = Vector3(0, yaw, 0)
	cam.position = Vector3(0, sin(pitch) * dist, cos(pitch) * dist)
	cam.look_at(cam_pivot.global_position, Vector3.UP)
	if dice3d:
		dice3d.spawn_hint = cam_pivot.global_position


func _pan(v: Vector2) -> void:
	var right := cam_pivot.global_transform.basis.x
	var fwd := -cam_pivot.global_transform.basis.z
	cam_pivot.position += right * v.x - fwd * v.y
	var m := state.map
	cam_pivot.position.x = clampf(cam_pivot.position.x, -2, m.width + 2)
	cam_pivot.position.z = clampf(cam_pivot.position.z, -2, m.height + 2)
	if dice3d:
		dice3d.spawn_hint = cam_pivot.global_position


## The point on the ground plane (the camera pivot's height) under a screen position, or null.
func _ground_point(screen: Vector2) -> Variant:
	var o := cam.project_ray_origin(screen)
	var d := cam.project_ray_normal(screen)
	if absf(d.y) < 0.0001:
		return null
	var t := (cam_pivot.global_position.y - o.y) / d.y
	return o + d * t if t > 0.0 else null


## Wheel zoom toward the cursor: the ground under the mouse stays under the mouse.
func zoom_at(screen: Vector2, factor: float) -> void:
	var before: Variant = _ground_point(screen)
	dist *= factor
	_update_camera()
	var after: Variant = _ground_point(screen)
	if before == null or after == null:
		return
	var shift: Vector3 = before - after
	var m := state.map
	cam_pivot.global_position += Vector3(shift.x, 0, shift.z)
	cam_pivot.position.x = clampf(cam_pivot.position.x, -2, m.width + 2)
	cam_pivot.position.z = clampf(cam_pivot.position.z, -2, m.height + 2)
	if dice3d:
		dice3d.spawn_hint = cam_pivot.global_position


## Glide the view so a square is in the middle of the screen.
func centre_on(c: Vector2i) -> void:
	var goal := map_root.global_transform * Vector3(c.x + 0.5, 0, c.y + 0.5)
	goal.y = cam_pivot.global_position.y
	var tw := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(cam_pivot, "global_position", goal, 0.3)
	tw.tween_callback(func():
		if dice3d:
			dice3d.spawn_hint = cam_pivot.global_position)


func _mouse_cell(screen: Vector2) -> Vector2i:
	return cell_from_ray(cam.project_ray_origin(screen), cam.project_ray_normal(screen))


## The map square a world-space ray hits (-1, -1 if none). Used by the mouse and the Quest lasers.
func cell_from_ray(o: Vector3, d: Vector3) -> Vector2i:
	var inv := map_root.global_transform.affine_inverse()
	o = inv * o
	d = (inv.basis * d).normalized()
	if absf(d.y) < 0.0001:
		return Vector2i(-1, -1)
	var t := -o.y / d.y
	if t < 0:
		return Vector2i(-1, -1)
	var p := o + d * t
	last_pick = Vector2(p.x, p.z)
	return Vector2i(floori(p.x), floori(p.z))


## Is the mouse over a panel, menu or button (not the open map)? The wheel then belongs to the
## UI: a list scrolled to its end, or a panel that doesn't scroll, must not zoom the camera.
func mouse_over_ui() -> bool:
	var c: Control = get_viewport().gui_get_hovered_control()
	while c != null:
		if c.visible and (c is PanelContainer or c is Panel or c is ScrollContainer or c is BaseButton
				or c is ItemList or c is Tree or c is TextEdit or c is LineEdit or c is RichTextLabel or c is Range):
			return true
		c = c.get_parent() as Control
	return false


func _unhandled_input(ev: InputEvent) -> void:
	if modal:
		# info windows (meta "closable": no answer waited on) close with Esc / pad B
		if modal.has_meta("closable") and ev.is_action_pressed("ui_cancel"):
			_close_modal()
			get_viewport().set_input_as_handled()
		return
	if vr and ev is InputEventMouse:
		return     # Quest: the lasers work the map directly (vr/vr_rig.gd)
	if touch_ui():
		if _touch_input(ev):
			return
		if (ev is InputEventMouseButton or ev is InputEventMouseMotion) and ev.device == InputEvent.DEVICE_ID_EMULATION:
			return   # Android's mouse copies of finger touches: handled above
	if ev is InputEventKey and ev.pressed and (ev as InputEventKey).ctrl_pressed and editor and editor.is_open():
		var kc := (ev as InputEventKey).keycode
		if kc == KEY_Z and not (ev as InputEventKey).shift_pressed:
			editor.undo()
			get_viewport().set_input_as_handled()
			return
		if kc == KEY_Y or (kc == KEY_Z and (ev as InputEventKey).shift_pressed):
			editor.redo()
			get_viewport().set_input_as_handled()
			return
	if ev is InputEventKey and ev.pressed and manual_active() and not drawn.is_empty():
		var k := (ev as InputEventKey).keycode
		if k in [KEY_BACKSPACE, KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER]:
			if k == KEY_BACKSPACE:
				manual_undo()
			elif k == KEY_ESCAPE:
				manual_clear()
				_show_hover()
			else:
				manual_go()
			get_viewport().set_input_as_handled()
			return
	if ev is InputEventKey and ev.pressed and (ev as InputEventKey).keycode == KEY_ESCAPE and target_mode != "":
		_cancel_target()
		return
	if ev is InputEventKey and ev.pressed and (ev as InputEventKey).keycode in [KEY_ENTER, KEY_KP_ENTER] and target_mode == "ab_multi":
		_confirm_multi()
		return
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if not mouse_over_ui():
					zoom_at(mb.position, 0.9)
			MOUSE_BUTTON_WHEEL_DOWN:
				if not mouse_over_ui():
					zoom_at(mb.position, 1.1)
			MOUSE_BUTTON_RIGHT:
				dragging_orbit = mb.pressed
				if mb.pressed:
					_rpress = mb.position
				elif manual_active() and not drawn.is_empty() and mb.position.distance_to(_rpress) < 5.0:
					manual_undo()      # a right-click tap (not a camera turn) takes back a step
			MOUSE_BUTTON_MIDDLE:
				dragging_pan = mb.pressed
			MOUSE_BUTTON_LEFT:
				if mb.pressed and mb.double_click and not painting and not mouse_over_ui():
					var dc := _mouse_cell(mb.position)
					if state.map.in_bounds(dc):
						centre_on(dc)       # double-click: the view glides to that square (the first click already acted)
					return
				if mb.pressed:
					_left_click(_mouse_cell(mb.position))
				elif drawn_dragging:
					_manual_drag_end()
				if not mb.pressed and painting and paint_down and editor:
					editor.release(_mouse_cell(mb.position))
				paint_down = mb.pressed and painting
	elif ev is InputEventMouseMotion:
		var mm := ev as InputEventMouseMotion
		if pad_active and mm.relative.length() > 2.0:
			pad_active = false
			_update_pad_hint()
		if dragging_orbit:
			yaw -= mm.relative.x * 0.006
			pitch += mm.relative.y * 0.006
			_update_camera()
		elif dragging_pan:
			_pan(Vector2(-mm.relative.x, -mm.relative.y) * dist * 0.0018)
		var c := _mouse_cell(mm.position)
		if c != hover_cell:
			hover_cell = c
			if paint_down:
				_paint(c, true)
			if drawn_dragging and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) and manual_active() and state.map.in_bounds(c):
				_manual_drag(c)
			_show_hover()


func _left_click(c: Vector2i) -> void:
	if moving or busy or modal:
		return
	if not state.map.in_bounds(c):
		if target_mode != "":
			_cancel_target()
		return
	if painting:
		_paint(c)
		return
	if busy or modal:
		return
	if target_mode != "":
		_target_click(c)
		return
	if manual_active() and _manual_click(c):
		drawn_dragging = true
		return
	var t := _pick_token(c)
	if not t.is_empty():
		_select(int(t.id))
		return
	var dc := move_dest(c)
	if selected >= 0 and reach.has(dc):
		var path := BattleMap.path_to(reach, dc)
		if not path.is_empty():
			_move_selected(path)
			return
	_select(-1)


## Where the selected token goes when you point at square `c`. A big token (Large and up) covers
## several squares from its top-left one; pointing at any square it would cover counts, so it can
## step up beside an enemy on every side. Picks the cheapest placement that covers `c` and is a
## legal stop (ties: the one centred nearest `c`).
func move_dest(c: Vector2i) -> Vector2i:
	var t := state.token(selected)
	if t.is_empty() or reach.is_empty():
		return c
	var n := BattleMap.size_cells(t.size)
	var mnt := state.mount_of(t)
	if not mnt.is_empty():
		n = BattleMap.size_cells(mnt.size)
	if n <= 1 or (reach.has(c) and not bool(reach[c].get("pass_only", false))):
		return c      # the pointed square works as the top-left one: keep it
	var best := c
	var best_cost := 1 << 30
	var best_d := INF
	for dy in n:
		for dx in n:
			var tl := c - Vector2i(dx, dy)
			if not reach.has(tl) or bool(reach[tl].get("pass_only", false)):
				continue
			var cost := int(reach[tl].cost)
			var ctr := Vector2(tl) + Vector2(n, n) * 0.5
			var d := ctr.distance_squared_to(Vector2(c) + Vector2(0.5, 0.5))
			if cost < best_cost or (cost == best_cost and d < best_d):
				best = tl
				best_cost = cost
				best_d = d
	return best


func _paint(c: Vector2i, drag := false) -> void:
	if editor:
		# the editor's palette follows the top bar's terrain list / RB (terrain and fog)
		if str(editor.sel.kind) in ["terrain", "fog"]:
			if paint_terrain >= BattleMap.NAMES.size():
				editor.sel = {"kind": "fog", "value": "hide" if paint_terrain == BattleMap.NAMES.size() else "reveal"}
			else:
				editor.sel = {"kind": "terrain", "value": paint_terrain}
		editor.paint(c, drag)
		return
	if paint_terrain >= BattleMap.NAMES.size():
		if state.map.in_bounds(c):
			state.set_fog(c, paint_terrain == BattleMap.NAMES.size())
			_rebuild_fog()
		return
	if not state.map.in_bounds(c) or state.map.terrain(c) == paint_terrain:
		return
	if paint_terrain in BattleMap.BLOCKING and not state.token_at(c).is_empty():
		return
	state.map.set_terrain(c, paint_terrain)
	_rebuild_map()
	_recompute_reach()


# ================================================================ controller

const PAD_MAP_HINT := "Controller — Left stick / D-pad: cursor   A: select / move / attack target   B: deselect / cancel   X: end turn   LB / RB: previous / next token   Right stick: turn camera   LT / RT: zoom   Y: top / angled view   View: paint on/off   Menu: side panel"
const PAD_PANEL_HINT := "Controller — Side panel: D-pad / left stick: move between buttons   A: press   Right stick: scroll (hold LT/RT: scroll the roll log)   B or Menu: back to the map"
const PAD_PAINT_HINT := "Controller — Painting: A: paint square   LB / RB: change terrain   View: stop painting   Left stick: cursor"


func _update_pad_hint() -> void:
	var panel: Control = pad_hint.get_meta("panel")
	panel.visible = pad_active
	# the controller cursor needs to stand out more than a mouse hover
	var hm := hover_mesh.material_override as StandardMaterial3D
	hm.albedo_color = Color(C_ACCENT, 0.55) if pad_active and not pad_panel else Color(1, 1, 1, 0.18)
	if pad_panel:
		pad_hint.text = PAD_PANEL_HINT
	elif painting:
		pad_hint.text = PAD_PAINT_HINT
	else:
		pad_hint.text = PAD_MAP_HINT


## Controller buttons. Runs before the GUI so map-mode presses don't also move GUI focus.
func _input(ev: InputEvent) -> void:
	if ev is InputEventJoypadMotion and absf((ev as InputEventJoypadMotion).axis_value) > PAD_DEAD:
		if not pad_active:
			pad_active = true
			if pad_cursor.x < 0:
				_pad_cursor_to(Vector2(state.map.width * 0.5, state.map.height * 0.5))
			_update_pad_hint()
		return
	if not (ev is InputEventJoypadButton) or not ev.pressed:
		return
	var b := (ev as InputEventJoypadButton).button_index
	if not pad_active:
		pad_active = true
		if pad_cursor.x < 0:
			_pad_cursor_to(Vector2(state.map.width * 0.5, state.map.height * 0.5))
	if modal:
		return   # the prompt's buttons take the D-pad and A
	if b == JOY_BUTTON_START or (pad_panel and b == JOY_BUTTON_B):
		_set_pad_panel(not pad_panel)
		get_viewport().set_input_as_handled()
		return
	if pad_panel:
		_update_pad_hint()
		return   # the GUI handles A / D-pad in panel mode
	get_viewport().set_input_as_handled()
	match b:
		JOY_BUTTON_A:
			_left_click(hover_cell)
		JOY_BUTTON_B:
			if manual_active() and not drawn.is_empty():
				manual_undo()
			elif painting:
				paint_btn.button_pressed = false
			elif target_mode != "":
				_cancel_target()
			else:
				_select(-1)
		JOY_BUTTON_X:
			_end_turn()
		JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER:
			var dir := -1 if b == JOY_BUTTON_LEFT_SHOULDER else 1
			if painting:
				paint_terrain = posmod(paint_terrain + dir, BattleMap.NAMES.size() + 2)
				paint_opt.select(paint_terrain)
				_show_hover()
			else:
				_cycle_token(dir)
		JOY_BUTTON_Y:
			if target_mode == "ab_multi":
				_confirm_multi()
				return
			if pitch > 1.3:
				pitch = 0.95
				yaw = -0.5
			else:
				pitch = 1.55
				yaw = 0.0
			_update_camera()
		JOY_BUTTON_BACK:
			paint_btn.button_pressed = not paint_btn.button_pressed
		JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT:
			var step: Vector2 = {JOY_BUTTON_DPAD_UP: Vector2(0, -1), JOY_BUTTON_DPAD_DOWN: Vector2(0, 1),
				JOY_BUTTON_DPAD_LEFT: Vector2(-1, 0), JOY_BUTTON_DPAD_RIGHT: Vector2(1, 0)}[b]
			var from := hover_cell if state.map.in_bounds(hover_cell) else Vector2i(state.map.width / 2, state.map.height / 2)
			_pad_cursor_to(Vector2(from) + Vector2(0.5, 0.5) + _camera_relative(step, true))
	_update_pad_hint()


## Turn a stick / D-pad direction (up = away from the camera) into map directions.
## snap: one D-pad press = one square along the map axis closest to that direction.
func _camera_relative(v: Vector2, snap := false) -> Vector2:
	var right := cam_pivot.global_transform.basis.x
	var fwd := -cam_pivot.global_transform.basis.z
	var w := right * v.x - fwd * v.y
	if not snap:
		return Vector2(w.x, w.z)
	return Vector2(signf(w.x), 0) if absf(w.x) >= absf(w.z) else Vector2(0, signf(w.z))


func _pad_cursor_to(p: Vector2) -> void:
	var m := state.map
	pad_cursor = Vector2(clampf(p.x, 0.01, m.width - 0.01), clampf(p.y, 0.01, m.height - 0.01))
	var c := Vector2i(floori(pad_cursor.x), floori(pad_cursor.y))
	if c != hover_cell:
		hover_cell = c
		_show_hover()


func _cycle_token(dir: int) -> void:
	if state.tokens.is_empty():
		return
	var i := -1
	for k in state.tokens.size():
		if int(state.tokens[k].id) == selected:
			i = k
	i = posmod(i + dir, state.tokens.size()) if i >= 0 else (0 if dir > 0 else state.tokens.size() - 1)
	var t: Dictionary = state.tokens[i]
	_select(int(t.id))
	var n := BattleMap.size_cells(t.size)
	_pad_cursor_to(Vector2(TableState.cell_of(t)) + Vector2(n, n) * 0.5)


func _set_pad_panel(on: bool) -> void:
	pad_panel = on
	if on:
		var first := _first_focusable(gm.body) if gm and gm.is_open() else _first_focusable(info_box)
		if first == null:
			first = token_list
		first.grab_focus()
	else:
		get_viewport().gui_release_focus()
	_update_pad_hint()


func _first_focusable(n: Node) -> Control:
	for c in n.get_children():
		if c is Control and (c as Control).visible and (c as Control).focus_mode != Control.FOCUS_NONE \
				and not (c is Label) and not (c is RichTextLabel):
			return c
		var deeper := _first_focusable(c)
		if deeper:
			return deeper
	return null


func _pad_axes(delta: float) -> void:
	var dev := 0
	var pads := Input.get_connected_joypads()
	if not pads.is_empty():
		dev = pads[0]
	var ax := func(a: int) -> float:
		var v := Input.get_joy_axis(dev, a)
		return 0.0 if absf(v) < PAD_DEAD else (v - signf(v) * PAD_DEAD) / (1.0 - PAD_DEAD)
	if pad_panel:
		# side panel: right stick scrolls it (and the roll log with LT / RT held)
		var sv: float = ax.call(JOY_AXIS_RIGHT_Y)
		if sv != 0.0:
			var target: ScrollContainer = info_box.get_parent()
			if ax.call(JOY_AXIS_TRIGGER_LEFT) > 0.0 or ax.call(JOY_AXIS_TRIGGER_RIGHT) > 0.0:
				log_label.get_v_scroll_bar().value += sv * 900.0 * delta
			else:
				target.scroll_vertical += int(sv * 1100.0 * delta)
		return
	if not pad_active:
		return
	var ls := Vector2(ax.call(JOY_AXIS_LEFT_X), ax.call(JOY_AXIS_LEFT_Y))
	if ls != Vector2.ZERO:
		_pad_cursor_to(pad_cursor + _camera_relative(ls) * PAD_CURSOR_SPEED * delta)
		if paint_down or (painting and Input.is_joy_button_pressed(dev, JOY_BUTTON_A)):
			_paint(hover_cell, true)
	var rs := Vector2(ax.call(JOY_AXIS_RIGHT_X), ax.call(JOY_AXIS_RIGHT_Y))
	if rs != Vector2.ZERO:
		yaw -= rs.x * delta * 2.2
		pitch += rs.y * delta * 1.6
		_update_camera()
	var zoom: float = ax.call(JOY_AXIS_TRIGGER_RIGHT) - ax.call(JOY_AXIS_TRIGGER_LEFT)
	if zoom != 0.0:
		dist *= 1.0 - zoom * delta * 1.4
		_update_camera()
	# keep the cursor in view: the camera follows it
	if pad_cursor.x >= 0:
		var target := Vector3(pad_cursor.x, 0, pad_cursor.y)
		cam_pivot.position = cam_pivot.position.lerp(target, clampf(delta * 3.0, 0.0, 1.0))


# ================================================================ selection + movement

func _select(id: int) -> void:
	if id != selected:
		manual_clear()
	selected = id
	for t in state.tokens:
		_update_token_label(t)
	_recompute_reach()
	_refresh_token_list()
	_show_info()


func _token_speed(t: Dictionary) -> int:
	if not state.mount_of(t).is_empty() or t.has("staff") or characters.has(int(t.id)):
		return cmb().speed_of(t)      # riding a mount / flying a staff; a character: its sheet, passives, injuries
	return int(t.get("speed", 20))


func _recompute_reach() -> void:
	reach = {}
	if reach_outline:
		reach_outline.multimesh.instance_count = 0
	var mm := overlay.multimesh
	if selected < 0 or painting:
		mm.instance_count = 0
		_show_hover()
		return
	if target_mode != "":
		_show_targets()
		_show_hover()
		return
	var t := state.token(selected)
	if not can_control(t):
		mm.instance_count = 0
		_show_hover()
		return
	var rb := reach_budget(t, move_mode, gm_move)
	move_mode = str(rb.mode)
	var budget := int(rb.budget)
	var speed := int(rb.speed)
	if budget <= 0:
		mm.instance_count = 0
		_show_hover()
		return
	# PRIVATE BUILD 2026-12-18 (move preview; Claude Opus): offer only what the click accepts (no 10 ft rise
	# unless this move may climb it; the mode the click will use: out of a fight it moves as "move")
	reach = state.move_reach(t, budget, move_mode, climb_full_speed(t), rises_stop(t, "gm" if gm_move else (move_mode if in_combat() else "move"), gm_move))
	mm.instance_count = 0
	_draw_reach_outline(t)
	_show_hover()


func _show_hover() -> void:
	var m := state.map
	for t in state.tokens:
		_update_token_label(t)
	hover_mesh.visible = m.in_bounds(hover_cell)
	hover_mesh.position = Vector3(hover_cell.x + 0.5, 0.02, hover_cell.y + 0.5)
	var pmm := path_overlay.multimesh
	pmm.instance_count = 0
	_clear_move_display()
	_update_move_bar()
	if painting:
		status_label.text = (editor.status() if editor else "Painting %s — click or drag on the map." % paint_opt.get_item_text(paint_opt.get_item_index(paint_terrain))) + " Turn Paint off to move tokens."
		return
	if selected < 0:
		status_label.text = "Select a token." if m.in_bounds(hover_cell) else ""
		return
	if target_mode != "":
		status_label.text = _target_status()
		if target_mode == "ab_multi" and not pending_area.is_empty():
			_show_targets()
		return
	var t := state.token(selected)
	if t.is_empty():
		return
	if in_combat() and reach.is_empty():
		status_label.text = "%s: %s" % [t.name, "not their turn" if not cmb().is_current(t) else ("can't move (prone: Stand or Crawl)" if bool(t.get("prone", false)) else "no AP left to move")]
		return
	if manual_active():
		_show_manual(t)
		return
	if m.in_bounds(hover_cell):
		var pointed := _pick_token(hover_cell)
		var pointed_node: Node3D = token_nodes.get(int(pointed.get("id", -1)))
		if pointed_node and pointed_node.is_visible_in_tree() and int(pointed.id) != selected:
			status_label.text = "Select %s." % pointed.name
			return
	var hc := move_dest(hover_cell)
	if reach.has(hc) and hc != TableState.cell_of(t):
		var path := BattleMap.path_to(reach, hc)
		if path.is_empty():
			status_label.text = "Can't stop on another creature."
			return
		var n := BattleMap.size_cells(t.size)
		var rb := reach_budget(t, move_mode, gm_move)
		var spd := int(rb.speed)
		_draw_path_line(t, path, spd)
		var ft: int = reach[hc].cost
		var moves := BattleMap.move_actions(ft, spd)
		var left := maxi(0, int(rb.budget) - ft)
		if in_combat() and not gm_move:
			move_label.text = "%d ft  ·  %d AP\n%d ft left" % [ft, moves, left]
		else:
			move_label.text = "%d ft" % ft
		move_label.position = Vector3(hc.x + n * 0.5, 1.7, hc.y + n * 0.5)
		move_label.visible = true
		status_label.text = "%s: %d ft  ·  %d Move action%s (%d AP)  ·  speed %d ft" % [t.name, ft, moves, "" if moves == 1 else "s", moves, spd]
	elif not reach.is_empty() and state.map.in_bounds(hover_cell) and hover_cell != TableState.cell_of(t):
		move_label.text = "out of reach"
		move_label.position = Vector3(hover_cell.x + 0.5, 1.7, hover_cell.y + 0.5)
		move_label.modulate = Color(1, 0.6, 0.55)
		move_label.visible = true
		status_label.text = "%s: that square is out of reach this turn (speed %d ft per Move, 1 AP)." % [t.name, _token_speed(t)]
		return
	else:
		status_label.text = "%s selected  ·  speed %d ft per Move (1 AP)  ·  point at a square inside the outline to see the path" % [t.name, _token_speed(t)]
	move_label.modulate = Color(1, 0.95, 0.8)


## {budget, speed (for the Move-action bands), mode} for moving token `t` this way now.
func reach_budget(t: Dictionary, mode: String, gm := false) -> Dictionary:
	var speed := _token_speed(t)
	var budget := speed * RulesConst.MAX_AP
	if gm:
		return {"budget": 400, "speed": speed, "mode": mode}
	if in_combat():
		if mode == "free" and not t.has("free_move"):
			mode = "move"
		if mode == "move" and (bool(t.get("prone", false)) or bool(t.get("downed", false))):
			mode = "crawl"   # prone / downed characters can only crawl
		budget = cmb().move_budget(t, mode)
		if mode == "stride":
			speed *= 2
		elif mode == "free":
			speed = maxi(5, budget)
		elif mode == "crawl":
			speed = BattleMap.FEET
	return {"budget": budget, "speed": speed, "mode": mode}


func _move_selected(path: Array[Vector2i]) -> void:
	if path.is_empty():
		return
	var t := state.token(selected)
	if is_client():
		net.intent({"what": "move", "id": int(t.id), "cell": [path[-1].x, path[-1].y], "mode": move_mode})
		return
	await _move_token(t, path, reach, move_mode, gm_move)


## PRIVATE BUILD 2026-12-18 (move preview; Claude Opus): the click's raised-ground test, shared with the move
## preview. Does this way of moving stop at a 10 ft rise? Not for the GM, the Climb move, the Climbing
## condition, climbers, a staff, flyers or chess-piece moves (`mode` as the click uses it).
func rises_stop(t: Dictionary, mode: String, gm: bool) -> bool:
	var fm: Dictionary = t.get("free_move", {})
	return not gm and mode != "climb" and not cmb().has_cond(t, "climbing") and not cmb().has_flag(t, "climber") and not t.has("staff") and not cmb().is_flying(t) and str(fm.get("piece", "")) == ""


## PRIVATE BUILD 2026-12-18 (move preview; Claude Opus): the height of the first rise on `path` that this
## move may not walk up (TableState.steep_rise), or 0 when the path is fine. Going down is never refused here.
func rise_refusal(t: Dictionary, path: Array, mode: String, gm: bool) -> int:
	if not rises_stop(t, mode, gm):
		return 0
	var prev := TableState.cell_of(t)
	for c in path:
		if state.steep_rise(prev, c):
			return state.height_at(c) - state.height_at(prev)
		prev = c
	return 0


func _move_token(t: Dictionary, path: Array[Vector2i], rch: Dictionary, mode_in: String, gm: bool) -> void:
	var ft: int = rch[path[-1]].cost
	var moves := BattleMap.move_actions(ft, _token_speed(t))
	moving = true
	var mode := mode_in if in_combat() else "move"
	if gm:
		mode = "gm"
	var sidestep := gm or (mode == "free" and bool(t.get("free_move", {}).get("sidestep", false)))
	var fm: Dictionary = t.get("free_move", {})
	if cmb().has_cond(t, "rescued") and not gm:
		_log("[color=#%s]%s is riding along (Rescue) until set down.[/color]" % [C_BAD.to_html(false), t.name])
		moving = false
		return
	if not gm and mode != "free" and cmb().has_cond(t, "jumping"):
		_log("[color=#%s]%s is in the air: no movement until landing (end of turn).[/color]" % [C_BAD.to_html(false), t.name])
		moving = false
		return
	# PRIVATE BUILD 2026-12-18 (move preview; Claude Opus): the test moved into rise_refusal(), shared with the move preview
	var rise_ft_ := rise_refusal(t, path, mode, gm)
	if rise_ft_ > 0:
		# raised ground: a 10 ft rise needs climbing (Cave Raider, Ninja Run)
		_log("[color=#%s]A %d ft rise: %s would need to climb (pick Climb in the Move list).[/color]" % [C_BAD.to_html(false), rise_ft_, t.name])
		moving = false
		return
	if in_combat() and not gm and str(fm.get("piece", "")) == "" and path.size() > 1:
		# the move is declared: enemies may react first (a slow cuts it short; stunned, rooted or
		# knocked prone cancels it — nothing spent)
		var mw := await reax().move_window(t, path, rch, mode)
		if mw.cancel:
			_log("   %s's move is cancelled (%s) — nothing spent." % [t.name, mw.why])
			moving = false
			_after_combat_change()
			return
		path = mw.path
		ft = rch[path[-1]].cost
		moves = BattleMap.move_actions(ft, _token_speed(t))
	if mode == "free" and str(fm.get("piece", "")) != "":
		await _move_piece_to(t, path, rch, fm)
		moving = false
		_after_combat_change()
		return
	var trampling := in_combat() and not gm and (cmb().has_cond(t, "trample") or cmb().has_cond(state.rider_of(t), "trample") or cmb().has_cond(t, "goring"))
	if trampling:
		sidestep = true      # Trample: no opportunity attacks while moving
		path = await _trample_path(t, path)
		if path.is_empty():
			moving = false
			_after_combat_change()
			return
	t.prev_cell = [TableState.cell_of(t).x, TableState.cell_of(t).y]
	if mode == "free" and fm.has("toward"):
		# "all movement must be made towards you": never end farther from them
		var tw := state.token(int(fm.toward))
		if not tw.is_empty() and cmb().distance_ft({"cell": [path[-1].x, path[-1].y], "size": t.size}, tw) > int(fm.get("toward_from", 9999)):
			_log("[color=#%s]That move must go toward %s.[/color]" % [C_BAD.to_html(false), tw.name])
			moving = false
			return
	if mode == "free" and fm.has("nimble"):
		# Nimble: "only provokes attacks of opportunity if that movement would put you out of melee range of the target"
		var nt := state.token(int(fm.nimble))
		sidestep = not nt.is_empty() and cmb().distance_ft({"cell": [path[-1].x, path[-1].y], "size": t.size}, nt) <= maxi(BattleMap.FEET, int(cmb().profile(nt).reach))
	if mode == "free" and (bool(fm.get("sidestep", false)) or bool(fm.get("teleport", false))) and not bool(fm.get("riders", false)) \
			and not state.mount_of(t).is_empty():
		# Mounted Combat: "if your ability has you leaping, sidestepping or otherwise moving without
		# provoking attacks of opportunity, then you dismount from your mount (without a check)";
		# teleports move only you. Abilities that say "Must be mounted" move the mount too (ruling 72).
		var mnt := state.mount_of(t)
		t.erase("mount")
		mnt.erase("rider")
		_log("   %s leaves %s behind (%s moves only the rider)." % [t.name, mnt.name, str(fm.get("from", "the ability"))])
	var cost := 0 if gm else (cmb().pay_move(t, ft, mode) if in_combat() else moves)
	var from_cell := TableState.cell_of(t)
	var fell := 0
	if mode == "climb" and not free_climber(t):
		var cr := await _climb_check(t, path)
		path = cr.path
		fell = int(cr.fall)
	var end := await _walk_path(t, path, sidestep)
	_staff_moved(t, from_cell, end)
	if str(t.get("kind", "")) == "airship":
		for p in state.aboard(t):      # the GM moves the ship: everyone on deck goes with it
			var pc := TableState.cell_of(p) + (end - from_cell)
			p.cell = [pc.x, pc.y]
		_rebuild_tokens()
	t.moved_ft = int(t.get("moved_ft", 0)) + ft
	if in_combat() and cmb().has_flag(t, "plume") and cost > 0:
		# Plume Treading Art: 1 Windflow per AP spent moving (max 6)
		cmb().add_condition(t, "windflow", mini(6, cmb().cond_value(t, "windflow") + cost), {}, int(t.id))
	if in_combat() and cmb().has_cond(t, "living_lightning"):
		# Living Lightning: Light Lightning damage to everything passed through (Sure Hit, Full Pierce)
		cmb().remove_condition(t, "living_lightning")
		var hitl := {}
		for pc_ in path:
			for o in state.tokens_at(pc_):
				if int(o.id) == int(t.id) or not cmb().alive(o) or hitl.has(int(o.id)):
					continue
				hitl[int(o.id)] = true
				var lr := cmb().roll_attack(t, "light", {"two_handed": false}, {"dtype": "lightning", "sure_hit": true, "full_pierce": true})
				for l in cmb().resolve(t, o, lr, "none", "none", {}).lines:
					_log(l)
	if trampling:
		var rr_ := state.rider_of(t) if not state.rider_of(t).is_empty() else t
		cmb().remove_condition(rr_, "trample")      # "until you stop moving"
		cmb().remove_condition(rr_, "cavalry")
		cmb().remove_condition(rr_, "goring")
	var drop := state.height_at(from_cell) - state.height_at(end)
	if TableState.deck_of(t) >= 0 or not state.airship_at(end).is_empty():
		drop = 0      # on / off a deck: deck_check below handles it
	if fell > 0:
		for l in cmb().fall_damage(t, fell, false):     # a failed climb: the GM chose a fall
			_log(l)
	elif drop >= 10 and in_combat() and not gm and mode != "climb" and not combat.is_flying(t) and not bool(t.get("gliding", false)):
		for l in cmb().fall_damage(t, drop, true):     # stepping down off raised ground: a jump down
			_log(l)
	combat.settle_depth(t)      # left deep water / into shallower water: up to the surface or the bottom
	if not gm or not state.airship_at(end).is_empty() or TableState.deck_of(t) >= 0:
		for l in combat.deck_check(t, true):      # step on / off an airship's deck
			_log(l)
		if token_nodes.has(int(t.id)):
			(token_nodes[int(t.id)] as Node3D).position = _token_pos(t)
	for l in combat.end_low_flight(t):
		_log(l)
	moving = false
	var what: String = {"move": "moves", "crawl": "crawls", "stride": "strides", "sneak": "sneaks", "free": "moves (ability)", "gm": "is placed (GM)", "climb": "climbs"}[mode]
	var stopped := "" if end == path[-1] else " — stopped short"
	if mode == "move":
		_log("[b]%s[/b] %s %d ft (%d Move action%s, %d AP)%s." % [t.name, what, ft, moves, "" if moves == 1 else "s", cost, stopped])
		if cmb().has_cond(t, "wyvern_poison") and ft >= cmb().speed_of(t):
			# Weak Wyvern Poison: moving the full distance of an action: 3d6 full pierce Poison damage
			cmb().remove_condition(t, "wyvern_poison")
			var wr := cmb().dice.roll(3, 6)
			_log("   The wyvern poison burns through %s: 3d6 %s." % [t.name, str(wr.rolls)])
			for l in cmb().apply_damage(t, int(wr.total)):
				_log(l)
	else:
		_log("[b]%s[/b] %s %d ft (%d AP)%s." % [t.name, what, ft, cost, stopped])
	if in_combat() or t.has("grabbing"):
		for l in cmb().drag_ally(t, from_cell):
			_log(l)
		# a move from a Stealth ability keeps Hiding like Sneak (cover still needed at the end)
		for l in cmb().after_move(t, "sneak" if mode == "free" and bool(fm.get("stealth", false)) else mode):
			_log(l)
		if not gm:
			for l in cmb().zone_leave(t, path.slice(0, path.find(end) + 1)):
				_log(l)
		for l in cmb().zone_enter(t, from_cell):
			_log(l)
		_draw_zones()
		if in_combat() and mode != "gm":
			await _move_hooks(t, from_cell, ft, cost)
		if in_combat() and mode != "gm":
			# Feigned Retreat: the first enemy to close in on them draws an opportunity attack
			for f in state.tokens.duplicate():
				if cmb().has_cond(f, "feigned") and Combat.hostile(f, t) and cmb().alive(f):
					var r := int(cmb().profile(f).reach)
					var was := cmb().distance_ft(f, {"cell": [from_cell.x, from_cell.y], "size": t.size})
					if cmb().distance_ft(f, t) <= r and was > r:
						cmb().remove_condition(f, "feigned")
						await _opportunity(f, t, "closes in after the Feigned Retreat")
	if mode == "free" and str(fm.get("then", "")) != "":
		await _after_granted_move(t, fm)
	if mode != "move" and mode != "gm" and mode != "climb":
		move_mode = "move"
	if mode == "free" and t.has("acting_out") and int(t.get("ap", 0)) <= 0:
		for l in cmb().end_interrupt():      # a granted move only: done once they've moved
			_log(l)
	_after_combat_change()


## Trample along a path: each smaller enemy in the way may spend 1 RP to step aside; else the mount
## makes a Sure Hit Light attack (Cavalry Charge: +1 damage per 10 ft moved, max +10; Heavy Trample:
## the rider's Toughness instead of the mount's Power). On damage they fall prone into the square you
## came from and you keep going; otherwise the move stops before them.
func _trample_path(t: Dictionary, path: Array[Vector2i]) -> Array[Vector2i]:
	var c := cmb()
	var rider := state.rider_of(t) if not state.rider_of(t).is_empty() else t
	var mount := t if str(t.get("kind", "")) == "mount" else state.mount_of(t)
	var att := mount if not mount.is_empty() else t
	var hit_ids: Array = rider.get("trampled", [])
	var out: Array[Vector2i] = []
	var prev := TableState.cell_of(t)
	var moved := 0
	for cell in path:
		moved += BattleMap.FEET
		var foe := {}
		for f in state.map.footprint(cell, BattleMap.size_cells(att.size)):
			var o := state.token_at(f)
			if not o.is_empty() and Combat.hostile(o, rider) and c.alive(o) and int(o.id) != int(att.id):
				foe = o
		if foe.is_empty() or hit_ids.has(int(foe.id)):
			if not foe.is_empty():
				break
			out.append(cell)
			prev = cell
			continue
		# Trample: "you can move into enemies that are at least one size smaller than your mount";
		# Boar Charge: "you can trample enemies the same size as you (Medium)"
		var boar := str(att.get("custom", {}).get("mount", {}).get("item", "")) == "boar"
		var fs := TableState.SIZES.find(str(foe.get("size", "Medium")))
		if not (fs < TableState.SIZES.find(str(att.get("size", "Medium"))) or (boar and fs <= TableState.SIZES.find("Medium"))):
			_log("   %s is too big to trample: the move stops." % foe.name)
			break
		hit_ids.append(int(foe.id))
		rider.trampled = hit_ids
		var aside := false
		if c.rp_now(foe) >= 1:
			aside = c.rp_now(foe) >= 2 if _auto_for(foe) else (await _ask_for(foe, "Trample", "[b]%s[/b] tramples toward [b]%s[/b]. Spend 1 RP to move out of the way?" % [rider.name, foe.name],
				[{"id": "yes", "label": "Step aside (1 RP)"}, {"id": "no", "label": "Stand"}])) == "yes"
		if aside:
			var spot := state.free_cell_near(TableState.cell_of(foe))
			if c.distance_ft(foe, {"cell": [spot.x, spot.y], "size": "Medium"}) <= 5 and not path.has(spot):
				foe.rp = int(foe.rp) - 1
				foe.cell = [spot.x, spot.y]
				_log("   %s dives out of the way." % foe.name)
				out.append(cell)
				prev = cell
				continue
		var goring := c.has_cond(rider, "goring")
		if goring and moved < 15:
			break       # Goring Charge: at least 15 ft before the first hit
		var roll := c.roll_attack(att, "heavy" if goring else "light", {"two_handed": false, "name": "Unarmed"})
		roll.sure_hit = not goring
		var bonus := mini(10, moved / 10) if c.has_cond(rider, "cavalry") else 0
		if c.has_flag(rider, "heavy_trample"):
			bonus += int(c.profile(rider).toughness) - int(c.profile(att).power)
		if boar:
			bonus += int(c.profile(att).power)      # Boar Charge: "an additional Power damage with the attack"
		roll.damage = maxi(0, int(roll.damage) + bonus)
		_log("   %s tramples %s%s:" % [att.name, foe.name, (" (+%d charge)" % bonus) if bonus > 0 else ""])
		var res := c.resolve(att, foe, roll, "none", "none", {})
		for l in res.lines:
			_log(l)
		if goring:
			break       # the charge stops at whoever it hits
		if res.hit and int(res.damage) > 0:
			if c.alive(foe):
				foe.cell = [prev.x, prev.y]
				for l in c.add_condition(foe, "prone"):
					_log(l)
			out.append(cell)
			prev = cell
		else:
			break
	return out


## Move Piece: the piece's move; a creature at the end of a line is attacked (Heavy, Physical
## bludgeoning, the caster's stats). On damage it's promoted; on a kill it takes the square. A Knight
## that doesn't kill stays where it was; other pieces stop next to their target.
func _move_piece_to(p: Dictionary, path: Array[Vector2i], rch: Dictionary, fm: Dictionary) -> void:
	var c := cmb()
	var goal: Vector2i = path[-1]
	var owner := state.token(int(p.get("summoned_by", -1)))
	var info: Dictionary = rch.get(goal, {})
	p.erase("free_move")
	if not info.get("attack", false):
		p.cell = [goal.x, goal.y]
		_log("   %s (%s) moves." % [p.name, str(p.get("piece", "pawn")).capitalize()])
	else:
		var foe := state.token_at(goal)
		var knight := str(p.get("piece", "")) == "knight"
		if not knight:
			var before: Vector2i = info.get("from", TableState.cell_of(p))
			p.cell = [before.x, before.y]
		var att := owner if not owner.is_empty() else p
		var roll := c.roll_attack(att, "heavy", {"two_handed": false}, {"dtype": "physical"})
		var rr := await _choose_reaction(p, foe, roll, "none")
		_log("   %s strikes %s:" % [p.name, foe.name])
		var res := c.resolve(p, foe, roll, str(rr.reaction), "none", rr.extra)
		for l in res.lines:
			_log(l)
		if res.hit and int(res.damage) > 0:
			if not c.alive(foe) or foe.get("dead", false):
				p.cell = [goal.x, goal.y]      # Killing Blow: it takes the square
			var nxt: String = {"pawn": "bishop", "bishop": "rook", "knight": "rook", "rook": "queen"}.get(str(p.get("piece", "pawn")), "")
			if nxt == "bishop" and not _auto_for(owner if not owner.is_empty() else p):
				nxt = await _ask_for(owner if not owner.is_empty() else p, "Promotion", "Promote the pawn to:", [{"id": "bishop", "label": "Bishop"}, {"id": "knight", "label": "Knight"}])
			if nxt != "":
				p.piece = nxt
				p.name = "%s puppet" % nxt.capitalize()
				_log("   It's promoted: %s." % p.name)
	_rebuild_tokens()
	if p.has("acting_out"):
		for l in c.end_interrupt():
			_log(l)


## After a granted move: Anvil Tactics (ending in melee with an ally opposite: an opportunity attack
## with Lock On), Feigned Retreat (clear of enemies: attack the first one that closes in).
func _after_granted_move(t: Dictionary, fm: Dictionary) -> void:
	var c := cmb()
	match str(fm.then):
		"anvil":
			for e in state.tokens:
				if not Combat.hostile(e, t) or not c.alive(e) or c.distance_ft(t, e) > int(c.profile(t).reach):
					continue
				var ec := TableState.cell_of(e)
				var opp := ec * 2 - TableState.cell_of(t)
				var flank := state.tokens.any(func(o): return int(o.id) != int(t.id) and not Combat.hostile(o, t) and c.alive(o) and TableState.cell_of(o) == opp)
				if flank:
					_log("   Anvil Tactics: %s strikes %s, an ally on the far side (Lock On)." % [t.name, e.name])
					var roll := c.roll_attack(t, "opp_light", {"two_handed": false})
					roll.lock_on = true
					var rr := await _choose_reaction(t, e, roll, "none")
					for l in c.resolve(t, e, roll, str(rr.reaction), "none", rr.extra).lines:
						_log(l)
					return
		"feigned":
			if not state.tokens.any(func(e): return Combat.hostile(e, t) and c.alive(e) and c.distance_ft(t, e) <= int(c.profile(e).reach)):
				for l in c.add_condition(t, "feigned", 0, c.until_start_of(int(t.id)), int(fm.get("by", t.id))):
					_log(l)


# ================================================================ UI

func _build_ui() -> void:
	ui = CanvasLayer.new()
	add_child(ui)
	var th := UiTheme.parchment(15)
	th.set_stylebox("panel", "PanelContainer", UiTheme._tex("parchment.png", 40, 16))   # HUD panels: less padding
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = th
	ui.add_child(root)

	# ---- left: the toolbar (dark wood). Each tool opens its drawer beside it (Tokens, Combat,
	# Rolls) or its own panel in the same spot (GM, Campaign, Map); the drawer stays open until
	# closed or another tool is picked.
	var in_vr := Session.vr != null
	var tbp := PanelContainer.new()
	tbp.theme_type_variation = "WoodBar"
	tbp.name = "Toolbar"
	root.add_child(tbp)
	tbp.anchor_bottom = 1
	tbp.offset_left = 6
	tbp.offset_top = 6
	tbp.offset_right = 6 + toolbar_w()
	tbp.offset_bottom = -6
	var tsc := ScrollContainer.new()
	tsc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tsc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	tbp.add_child(tsc)
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 4)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tsc.add_child(tv)
	var wings := TextureRect.new()
	wings.texture = UiTheme.icon("angel-wings")
	wings.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	wings.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	wings.custom_minimum_size = Vector2(0, 30)
	wings.modulate = C_ACCENT
	wings.tooltip_text = "Lyrian Tablet"
	tv.add_child(wings)
	_tool(tv, "tokens", "Tokens", "meeple", func(): toggle_drawer("tokens"))
	_tool(tv, "combat", "Combat", "crossed-swords", func(): toggle_drawer("combat"))
	_tool(tv, "rolls", "Rolls", "perspective-dice-six-faces-random", func(): toggle_drawer("rolls"))
	var gmb := _tool(tv, "gm", "GM", "crown", func():
		close_drawer()
		camp_ui.close()
		gm.toggle()
		_sync_tools())
	gmb.name = "GmButton"
	gmb.tooltip_text = "GM tools"
	var cpb := _tool(tv, "campaign", "Campaign", "scroll-quill", func():
		close_drawer()
		_open_campaign_panel()
		_sync_tools())
	cpb.name = "CampaignButton"
	cpb.visible = Session.campaign != null
	var mapb := _tool(tv, "map", "Map", "treasure-map", func():
		close_drawer()
		paint_btn.button_pressed = not paint_btn.button_pressed
		_sync_tools())
	mapb.tooltip_text = "Paint the map: terrain, walls, props, fog (the map editor)"
	_tool(tv, "display", "Display", "eye", _move_style_dialog).toggle_mode = false
	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tv.add_child(sp)
	var menu_items := [["Main menu", func():
			if net:
				net.link.close()
			Session.mode = ""
			camp_ui.save_now()
			Session.campaign = null
			Session.go("res://ui/menu/menu.tscn")],
		["Save table", _save_table], ["Load table", _load_table_dialog], ["New map", _new_map_dialog],
		["Map image", _map_image_dialog], ["Move display", _move_style_dialog],
		["Rulebook", func(): RulebookView.open(self)],
		["Report", func(): ReportBox.open(ui.get_child(0), "table")]]
	if not in_vr:     # Quest: the wrist menu's Tabletop / Life size replace the camera views
		menu_items.append(["Top view", func(): pitch = 1.55; yaw = 0; _update_camera()])
		menu_items.append(["Angled view", func(): pitch = 0.95; yaw = -0.5; _update_camera()])
	if touch_ui():
		menu_items.append(["Hide / show panels", _toggle_panels])
	var more := MenuButton.new()      # the popup lives on a MenuButton so taps / lasers open it
	more.text = "Menu"
	more.icon = UiTheme.icon("hamburger-menu")
	more.expand_icon = true
	more.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	more.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	more.add_theme_constant_override("icon_max_width", 30)
	more.add_theme_font_size_override("font_size", 12)
	more.custom_minimum_size = Vector2(toolbar_w() - 16, 60)
	more.name = "MenuButton"
	more.flat = false
	more.tooltip_text = "Save, load, new map, camera views, rulebook, report, main menu"
	tv.add_child(more)
	var pm := more.get_popup()
	for i in menu_items.size():
		pm.add_item(menu_items[i][0], i)
	pm.id_pressed.connect(func(id): (menu_items[id][1] as Callable).call())

	# ---- top strip (wood): room code / connection, Paint + terrain, status line
	var top := PanelContainer.new()
	top.theme_type_variation = "WoodBar"
	top.name = "TopStrip"
	root.add_child(top)
	top.anchor_right = 1
	top.offset_left = drawer_left()
	top.offset_top = 6
	top.offset_right = -6
	top.offset_bottom = 46
	if in_vr:
		top.anchor_right = 0
		top.offset_right = drawer_left() + 900
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 10)
	top.add_child(bar)
	net_label = Label.new()
	net_label.theme_type_variation = "OnWood"
	net_label.add_theme_color_override("font_color", C_ACCENT)
	bar.add_child(net_label)
	var paint := CheckButton.new()
	paint.text = "Paint"
	paint.add_theme_color_override("font_color", UiTheme.PARCH_TEXT)
	paint.add_theme_color_override("font_pressed_color", C_ACCENT)
	paint.add_theme_color_override("font_hover_color", Color.WHITE)
	paint.add_theme_color_override("font_hover_pressed_color", C_ACCENT)
	paint.toggled.connect(func(on):
		painting = on
		if editor:
			editor.open(on and not is_client())
			_draw_zones()
		if on:
			close_drawer()
		paint_opt.visible = on
		_recompute_reach()
		_sync_tools()
		if pad_hint:
			_update_pad_hint())
	bar.add_child(paint)
	paint_btn = paint
	paint.visible = false      # the toolbar's Map button turns painting on and off
	var po := OptionButton.new()
	for i in BattleMap.NAMES.size():
		po.add_item(BattleMap.NAMES[i], i)
	po.add_item("Fog: hide", BattleMap.NAMES.size())
	po.add_item("Fog: reveal", BattleMap.NAMES.size() + 1)
	po.select(paint_terrain)
	po.item_selected.connect(func(i): paint_terrain = i; _show_hover())
	bar.add_child(po)
	_compact(po, 8, 2)         # fits the strip's height (else the strip grows over the panels)
	paint_opt = po
	po.visible = false         # shown while painting
	status_label = Label.new()
	status_label.theme_type_variation = "OnWood"
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	status_label.clip_text = true
	status_label.set_meta("one_line", true)
	if in_vr:
		status_label.custom_minimum_size.x = 320
	bar.add_child(status_label)

	# ---- combat turn order: a strip of names along the top while a fight runs
	var ts := PanelContainer.new()
	ts.theme_type_variation = "WoodBar"
	ts.name = "TurnStrip"
	root.add_child(ts)
	ts.offset_top = 52
	ts.offset_bottom = 88
	# a big fight (15 players + foes) is wider than the screen: the names scroll sideways
	# (wheel, drag, gamepad focus), and the current turn is kept in view
	var tss := ScrollContainer.new()
	tss.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tss.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	tss.follow_focus = true
	ts.add_child(tss)
	var tsh := HBoxContainer.new()
	tsh.add_theme_constant_override("separation", 6)
	tss.add_child(tsh)
	turn_strip = tsh
	ts.visible = false

	# ---- the drawer (parchment) next to the toolbar
	drawer = PanelContainer.new()
	drawer.name = "Drawer"
	root.add_child(drawer)
	drawer.anchor_bottom = 1
	drawer.offset_left = drawer_left()
	drawer.offset_top = 52
	drawer.offset_right = drawer_left() + drawer_w()
	drawer.offset_bottom = -6
	var dv := VBoxContainer.new()
	dv.add_theme_constant_override("separation", 6)
	drawer.add_child(dv)
	var dh := HBoxContainer.new()
	dh.add_theme_constant_override("separation", 8)
	dv.add_child(dh)
	drawer_icon = TextureRect.new()
	drawer_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	drawer_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	drawer_icon.custom_minimum_size = Vector2(28, 28)
	drawer_icon.modulate = Color("8a5a1e")
	dh.add_child(drawer_icon)
	drawer_title = Label.new()
	drawer_title.theme_type_variation = "Heading"
	drawer_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dh.add_child(drawer_title)
	var dx := UiTheme.button("Close", "", close_drawer, 34)
	dx.tooltip_text = "Close"
	dh.add_child(dx)
	dv.add_child(HSeparator.new())

	# Tokens page
	var tp := VBoxContainer.new()
	tp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tp.add_theme_constant_override("separation", 6)
	dv.add_child(tp)
	drawer_pages["tokens"] = tp
	token_list = ItemList.new()
	token_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	token_list.item_selected.connect(func(i): _select(int(token_list.get_item_metadata(i))))
	tp.add_child(token_list)
	var addrow := HFlowContainer.new()
	tp.add_child(addrow)
	addrow.add_child(UiTheme.button("Character…", "swordman", _add_character_dialog))
	addrow.add_child(UiTheme.button("Monster…", "wolf-head", _add_monster_dialog))
	var air_btn := UiTheme.button("Airship…", "compass", _airship_dialog)
	air_btn.tooltip_text = "Add a big airship (numbers from official material)"
	addrow.add_child(air_btn)

	# Combat page
	var cpg := ScrollContainer.new()
	cpg.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cpg.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dv.add_child(cpg)
	drawer_pages["combat"] = cpg
	combat_box = VBoxContainer.new()
	combat_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	combat_box.add_theme_constant_override("separation", 4)
	cpg.add_child(combat_box)

	# Rolls page: the roll / story log, chat and dice
	var lv := VBoxContainer.new()
	lv.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dv.add_child(lv)
	drawer_pages["rolls"] = lv
	log_label = RichTextLabel.new()
	log_label.bbcode_enabled = true
	log_label.scroll_following = true
	log_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_label.add_theme_font_size_override("normal_font_size", 15)
	log_label.add_theme_font_size_override("bold_font_size", 15)
	lv.add_child(log_label)
	live_label = RichTextLabel.new()
	live_label.name = "LiveLine"
	live_label.bbcode_enabled = true
	live_label.fit_content = true
	live_label.scroll_active = false
	live_label.visible = false
	live_label.add_theme_font_size_override("normal_font_size", 15)
	live_label.add_theme_font_size_override("bold_font_size", 15)
	lv.add_child(live_label)
	var rr := HBoxContainer.new()
	lv.add_child(rr)
	roll_input = LineEdit.new()
	roll_input.placeholder_text = "Roll (2d4+3) or chat"
	roll_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roll_input.text_submitted.connect(func(t): _submit_line(t); roll_input.clear())
	chat_to = OptionButton.new()
	chat_to.visible = false
	chat_to.fit_to_longest_item = false
	chat_to.custom_minimum_size.x = 120
	chat_to.clip_text = true
	chat_to.tooltip_text = "Who reads what you type: everyone, or a private whisper"
	rr.add_child(chat_to)
	rr.add_child(roll_input)
	var dr := HBoxContainer.new()
	dr.add_theme_constant_override("separation", 4)
	lv.add_child(dr)
	for d in [4, 6, 8, 10, 12, 20]:
		var db := _button("d%d" % d, _roll_expr.bind("1d%d" % d))
		db.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		dr.add_child(db)
	lv.add_child(_speech_row())

	# the last roll pops up here for a few seconds while the Rolls drawer is closed
	roll_toast = PanelContainer.new()
	roll_toast.name = "RollToast"
	root.add_child(roll_toast)
	roll_toast.anchor_top = 1
	roll_toast.anchor_bottom = 1
	roll_toast.offset_left = drawer_left()
	roll_toast.offset_right = drawer_left() + drawer_w()
	roll_toast.grow_vertical = Control.GROW_DIRECTION_BEGIN
	roll_toast.offset_bottom = -6
	roll_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rtl := RichTextLabel.new()
	rtl.bbcode_enabled = true
	rtl.fit_content = true
	rtl.scroll_active = false
	rtl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rtl.add_theme_font_size_override("normal_font_size", 15)
	rtl.add_theme_font_size_override("bold_font_size", 15)
	roll_toast.add_child(rtl)
	roll_toast.visible = false

	# controller hints (shown while a controller is in use)
	var hp := _panel(root)
	hp.theme_type_variation = "WoodBar"
	hp.anchor_left = 0.5
	hp.anchor_right = 0.5
	hp.anchor_top = 1
	hp.anchor_bottom = 1
	hp.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hp.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hp.offset_left = -360
	hp.offset_right = 360
	hp.offset_bottom = -6
	pad_hint = Label.new()
	pad_hint.theme_type_variation = "OnWood"
	pad_hint.add_theme_font_size_override("font_size", 13)
	pad_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hp.add_child(pad_hint)
	hp.visible = false
	pad_hint.set_meta("panel", hp)

	_refresh_combat_panel()
	_build_move_bar(root)

	# ---- right: the selected token (only while one is selected)
	right_panel = _panel(root)
	right_panel.name = "TokenPanel"
	right_panel.anchor_left = 1
	right_panel.anchor_right = 1
	right_panel.anchor_bottom = 1
	right_panel.offset_left = -right_w() - 6
	right_panel.clip_contents = true
	right_panel.offset_top = 52
	right_panel.offset_bottom = -6
	right_panel.offset_right = -6
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right_panel.add_child(sc)
	info_box = VBoxContainer.new()
	info_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(info_box)
	right_panel.visible = false
	open_drawer("rolls" if not touch_ui() else "")


func _open_campaign_panel() -> void:
	if gm.is_open():
		gm.toggle()
	camp_ui.toggle()


func _panel(parent: Control) -> PanelContainer:
	var p := PanelContainer.new()      # parchment (the theme's PanelContainer)
	parent.add_child(p)
	return p


func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	return b


func _heading(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.theme_type_variation = "Heading"
	l.add_theme_font_size_override("font_size", 18)
	return l


func _rich(bb: String) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.text = bb
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return r


func _refresh_token_list() -> void:
	token_list.clear()
	for t in state.tokens:
		var hp := (" — %d/%d HP" % [t.hp, t.get("max_hp", t.hp)]) if t.has("hp") else ""
		var mark := ""
		if bool(t.get("dead", false)):
			mark = "† "
		elif in_combat() and int(t.id) == cmb().current_id():
			mark = "▶ "
		var cond := " (downed)" if bool(t.get("downed", false)) else ""
		token_list.add_item("%s%s%s%s" % [mark, t.name, hp, cond])
		var i := token_list.item_count - 1
		token_list.set_item_metadata(i, int(t.id))
		if int(t.id) != selected:   # selected row: theme dark-on-gold, readable
			token_list.set_item_custom_fg_color(i, _side_color(t.side).lightened(0.25))
		if int(t.id) == selected:
			token_list.select(i)


func _show_info() -> void:
	for c in info_box.get_children():
		c.queue_free()
	if right_panel:
		right_panel.visible = selected >= 0 and not panels_hidden
		_layout_turn_strip()
	if selected < 0:
		info_box.add_child(_rich("[color=#%s]No token selected.[/color]" % C_DIM.to_html(false)))
		return
	var t := state.token(selected)
	if t.is_empty():
		selected = -1      # (the token was removed: unsummoned, combined...)
		return
	info_box.add_child(_heading(str(t.name)))
	if is_client():
		info_box.add_child(_rich("[color=#%s]%s[/color]" % [C_DIM.to_html(false), "Your character." if my_tokens.has(int(t.id)) else "Someone else's token: the GM or its player controls it."]))
	var row := HBoxContainer.new()
	info_box.add_child(row)
	if is_client():
		row.visible = false
	var so := OptionButton.new()
	for s in ["party", "enemy", "neutral"]:
		so.add_item(s.capitalize())
	so.select(["party", "enemy", "neutral"].find(t.side))
	so.item_selected.connect(func(i):
		t.side = ["party", "enemy", "neutral"][i]
		_rebuild_tokens()
		_recompute_reach())
	row.add_child(so)
	var zo := OptionButton.new()
	var sizes := BattleMap.SIZE_CELLS.keys()
	for s in sizes:
		zo.add_item(s)
	zo.select(sizes.find(t.size))
	zo.item_selected.connect(func(i):
		if state.set_size(t, sizes[i]):
			_rebuild_tokens()
			_recompute_reach()
		else:
			_log("[color=#%s]No room for %s at that size.[/color]" % [C_BAD.to_html(false), t.name]))
	row.add_child(zo)
	if minis_on() and (not is_client() or my_tokens.has(int(t.id))):
		var mi := MiniPicker.info(mini_for(t))
		var ml := Label.new()
		ml.text = "Mini: %s%s" % [mi.get("name", "none"), "" if str(t.get("mini", "")) != "" else " (auto)"]
		info_box.add_child(ml)
		var mrow := HFlowContainer.new()
		info_box.add_child(mrow)
		mrow.add_child(_button("Mini…", func(): pick_mini(t)))
		if not is_client():
			mrow.add_child(_button("Swarm…", func(): swarm_dialog(t)))
	if not is_client() and t.get("swarm") is Dictionary:
		var sl := Label.new()
		sl.text = "Swarm: %s, %d" % [SwarmMini.KINDS.get(str(t.swarm.get("kind", "")), "Swarm"), int(t.swarm.get("count", 0))]
		info_box.add_child(sl)
		var srow := HFlowContainer.new()
		info_box.add_child(srow)
		srow.add_child(_button("Split…", func(): split_dialog(t)))
		srow.add_child(_button("Merge…", func(): merge_dialog(t)))
	if t.has("hp"):
		var hrow := HBoxContainer.new()
		info_box.add_child(hrow)
		var hl := Label.new()
		hl.text = "HP"
		hrow.add_child(hl)
		var hs := SpinBox.new()
		hs.min_value = -999
		hs.max_value = 9999
		hs.value = int(t.hp)
		hs.editable = not is_client()
		hs.value_changed.connect(func(v):
			t.hp = int(v)
			_update_token_label(t)
			_refresh_token_list())
		hrow.add_child(hs)
		var ml := Label.new()
		ml.text = "/ %d" % int(t.get("max_hp", t.hp))
		hrow.add_child(ml)
	info_box.add_child(_rich(_stat_text(t)))
	_combat_tools(t)
	_mount_tools(t)
	_staff_tools(t)
	_ship_tools(t)
	_steer_tools(t)
	_attachment_tools(t)
	if t.kind == "pc" and characters.has(int(t.id)) and can_control(t):
		info_box.add_child(_fit(_button("Inventory…", inv.open.bind(t))))      # PRIVATE BUILD
	_trade_tools(t)
	if t.kind == "pc" and characters.has(int(t.id)):
		_check_tools(t)
	if not is_client():
		_condition_tools(t)
	if is_client():
		return
	info_box.add_child(_button("Remove token", func():
		state.remove_token(int(t.id))
		selected = -1
		_rebuild_tokens()
		_recompute_reach()))


func _stat_text(t: Dictionary) -> String:
	if t.kind == "pc" and characters.has(int(t.id)):
		var ch: Character = characters[int(t.id)]
		# live numbers (conditions, passives, injuries): what the rules use right now
		var c := cmb()
		var p := c.profile(t)
		var mx := int(p.get("max_mana", ch.max_mana()))
		return "Mana [b]%d[/b] / %d  AP [b]%d[/b]  RP [b]%d[/b]\nEvasion [b]%d[/b]  Dodge [b]%d[/b]\nGuard [b]%d[/b]  Block [b]%d[/b]\nPotency [b]%d[/b]  Save [b]+%d[/b]\nInitiative [b]%+d[/b]  Speed [b]%d ft[/b]  Size [b]%s[/b]" % [
			int(t.get("mana", mx)), mx, int(p.get("max_ap", ch.max_ap())), int(p.get("max_rp", ch.max_rp())),
			c.evasion_of(t), c.dodge_of(t), c.guard_of(t), c.block_of(t), ch.potency(), ch.save_bonus(),
			int(p.get("init_bonus", ch.initiative())), c.speed_of(t), ch.size]
	if t.kind == "monster":
		var m: Dictionary = t.get("custom", {})
		if m.is_empty():
			m = rd.find("monsters", "monsterId", str(t.get("monster", "")))
		if not m.is_empty():
			return "[color=#%s]%s · danger %s[/color]\nAP [b]%s[/b]  RP [b]%s[/b]  Mana [b]%s[/b]\nEvasion / Dodge [b]%s[/b]\nGuard / Block [b]%s[/b]\nInitiative [b]%s[/b]  Speed [b]%s[/b]\nLight: %s\nHeavy: %s" % [
				C_DIM.to_html(false), m.get("type", "?"), m.get("dangerLevel", "-"), m.get("ap", "-"), m.get("rp", "-"), m.get("mana", "-"),
				m.get("evasion", "-"), m.get("guard", "-"), m.get("initiative", "-"), m.get("movementSpeed", "-"),
				m.get("lightAttack", "-"), m.get("heavyAttack", "-")]
	return "Speed [b]%d ft[/b]" % _token_speed(t)


func _check_tools(t: Dictionary) -> void:
	var ch: Character = characters[int(t.id)]
	info_box.add_child(_heading("Checks"))
	var row := HBoxContainer.new()
	info_box.add_child(row)
	var so := OptionButton.new()
	for s in RulesConst.SKILLS:
		so.add_item("%s %+d" % [s, ch.skill_total(s)])
		so.set_item_metadata(so.item_count - 1, s)
	row.add_child(so)
	var dc := SpinBox.new()
	dc.min_value = 0
	dc.max_value = 60
	dc.value = 15
	dc.prefix = "DC"
	row.add_child(dc)
	info_box.add_child(_button("Roll skill check", func(): do_check(t, "skill", so.get_item_metadata(so.selected), int(dc.value))))
	var srow := HBoxContainer.new()
	info_box.add_child(srow)
	var pot := SpinBox.new()
	pot.min_value = 0
	pot.max_value = 60
	pot.value = 15
	pot.prefix = "Potency"
	pot.custom_minimum_size.x = 140
	srow.add_child(pot)
	srow.add_child(_button("Roll save", func(): do_check(t, "save", "", int(pot.value))))
	info_box.add_child(_button("Roll initiative", func(): do_check(t, "init", "", 0)))


## Rolls a check / save / initiative for a character and logs it; returns the result ({} for a
## player's game, which asks the GM's game to roll).
func do_check(t: Dictionary, what: String, skill: String, dc: int) -> Dictionary:
	if is_client():
		net.intent({"what": "check", "id": int(t.id), "check": what, "skill": skill, "dc": dc})
		return {}
	var ch: Character = characters.get(int(t.id))
	if ch == null:
		return {}
	match what:
		"skill":
			var cb := 0
			if cmb().has_cond(t, "check_bonus"):
				cb += cmb().cond_value(t, "check_bonus")      # Effective Implement, a glove...
				cmb().remove_condition(t, "check_bonus")
			if cmb().has_cond(t, "reason_bonus") and str(RulesConst.SKILLS.get(skill, "")) == "reason":
				cb += cmb().cond_value(t, "reason_bonus")     # Whisper of the Streets
				cmb().remove_condition(t, "reason_bonus")
			for sb in _situational_bonuses(t, skill):
				if _auto_for(t) and sb.get("ask", false):
					continue      # (nobody to say how far it is)
				if _auto_for(t) or await _ask_for(t, "Skill check", "Does [b]%s[/b] apply (+%d)?" % [sb.label, int(sb.value)], [{"id": "yes", "label": "Yes"}, {"id": "no", "label": "No"}]) == "yes":
					cb += int(sb.value)
			var r := Checks.skill_check(dice, ch, skill, dc, "", cb)
			if cb != 0:
				_log("   (+%d from abilities)" % cb)
			# Discipline: take 10 instead of rolling
			var pre: Array = abl().trick_options("check", t).filter(func(o): return str(o.do) == "take10" and int(ch.skills.get(skill, 0)) >= int(o.ts.get("min_points", 0)))
			if not pre.is_empty() and not _auto_for(t):
				var o: Dictionary = await _pick_trick(pre, "Skill check", "[b]%s[/b] makes a %s check (DC %d). Take 10 instead of rolling?" % [t.name, skill, dc])
				if not o.is_empty():
					_pay_trick(o)
					_set_check_d20(r, 10)
					_log("   %s: %s takes 10." % [o.ab.name, t.name])
			_log("[b]%s[/b] %s check (DC %d %s): d20 [%d] %+d = [b]%d[/b] %s" % [t.name, skill, r.dc, r.rank, r.d20, r.bonus, r.total, _mark(r.success)])
			await _check_tricks(t, r)
			return r
		"save":
			var r := Checks.save(dice, ch, dc, -cmb().sick_less(t))     # PRIVATE BUILD 2026-12-18 (rules bugs; code: Opus): Sickened
			_log("[b]%s[/b] save vs Potency %d: 2d10 [%d, %d] %+d = [b]%d[/b] %s" % [t.name, r.potency, r.rolls[0], r.rolls[1], r.bonus, r.total, _mark(r.success)])
			var rerolled := false
			while true:
				var opts := []
				for o in abl().trick_options("save", t):
					if (str(o.do) == "reroll_fail" and not r.success) or (str(o.do) == "reroll" and not rerolled and not r.success and not Combat.hostile(o.user, t)):
						opts.append(o)
				if opts.is_empty():
					break
				var o: Dictionary = await _pick_trick(opts, "Save", "[b]%s[/b] fails the save (%d vs Potency %d). Reroll it?" % [t.name, int(r.total), dc])
				if o.is_empty():
					break
				_pay_trick(o)
				rerolled = true
				r = Checks.save(dice, ch, dc, -cmb().sick_less(t))     # PRIVATE BUILD 2026-12-18 (rules bugs; code: Opus): Sickened
				_log("   %s (%s): rerolled — 2d10 [%d, %d] %+d = [b]%d[/b] %s" % [o.ab.name, o.user.name, r.rolls[0], r.rolls[1], r.bonus, r.total, _mark(r.success)])
				if str(o.do) == "reroll_fail":
					break
			return r
		"init":
			var r := Checks.initiative_roll(dice, ch)
			_log("[b]%s[/b] initiative: 1d4 [%d] %+d = [b]%d[/b]" % [t.name, r.d4, r.bonus, r.total])
			return r
	return {}


## Passive skill bonuses that only count sometimes (spec "situational": {skill, value, label}):
## Antennae, Scent, Bear Shock, Draconic Presence, Weighing the Heart.
func _situational_bonuses(t: Dictionary, skill: String) -> Array:
	var out := []
	var gl: Dictionary = sheet_of(t).get("glove", {}) if characters.has(int(t.id)) else {}
	if str(gl.get("type", "")) == "delta" and str(gl.get("skill", "")) == skill:
		out.append({"label": "Delta Glove", "value": 10})
	if skill == "Athletics" and abl().list_for(t).any(func(cd): return str(cd.id) == "hopping_zombie"):
		out.append({"label": "Hopping Zombie (a jump)", "value": 20})
	for cd in abl().list_for(t):
		var s = abl().spec(cd).get("situational", null)
		if s is Dictionary and str(s.get("skill", "")) in [skill, "any"]:
			out.append({"label": str(s.get("label", cd.name)), "value": int(s.get("value", 0))})
	var scope := cmb().scope_of(t)
	if skill == "Perception" and not scope.is_empty():
		out.append({"label": "Sniper scope (looking at something more than %d ft away)" % int(scope.beyond_ft), "value": int(scope.perception), "ask": true})
	return out


func _set_check_d20(r: Dictionary, d: int) -> void:
	r.d20 = d
	r.total = d + int(r.bonus)
	r.success = int(r.total) >= int(r.dc)


## After a skill check: Foretell, Luck Surge / Emergency Maneuvers rerolls (failed checks), Gate of
## Fate (a 1 becomes a 20), Draw Luck (the roll becomes a 20).
func _check_tricks(t: Dictionary, r: Dictionary) -> void:
	var rerolled := false
	while not r.success:
		var opts := []
		for o in abl().trick_options("check", t):
			if Combat.hostile(o.user, t) or (o.ts.has("skills") and not (o.ts.skills as Array).has(str(r.skill))):
				continue      # (Emergency Maneuvers: airship checks — Flight)
			match str(o.do):
				"reroll", "reroll_fail":
					if not rerolled:
						opts.append(o)
				"nat1_to_20":
					if int(r.d20) == 1:
						opts.append(o)
				"to20":
					opts.append(o)
		opts.append_array(_foretell_options(t, func(v): return v > int(r.d20)))
		if opts.is_empty():
			return
		var o: Dictionary = await _pick_trick(opts, "Skill check", "[b]%s[/b] fails the %s check (%d vs DC %d). Change the roll?" % [t.name, r.skill, int(r.total), int(r.dc)])
		if o.is_empty():
			return
		_pay_trick(o)
		var nm := "Foretell" if o.has("foretold") else str(o.ab.name)
		match str(o.do):
			"reroll", "reroll_fail":
				rerolled = true
				_set_check_d20(r, dice.d20())
			"nat1_to_20", "to20":
				_set_check_d20(r, 20)
			"foretell":
				_set_check_d20(r, int(o.value))
		_log("   %s (%s): d20 [%d] %+d = [b]%d[/b] %s" % [nm, o.user.name, r.d20, r.bonus, r.total, _mark(r.success)])


func _mark(ok: bool) -> String:
	return "[color=#%s]✓ success[/color]" % C_OK.to_html(false) if ok else "[color=#%s]✗ fail[/color]" % C_BAD.to_html(false)


## Text to speech for the log / chat: Off, Chat + story, Everything, and Stop (ui/speech.gd).
func _speech_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "SpeechRow"
	row.add_theme_constant_override("separation", 4)
	var ob := OptionButton.new()
	ob.name = "ReadAloud"
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ob.clip_text = true
	ob.fit_to_longest_item = false
	for m in Speech.MODES:
		ob.add_item(Speech.MODE_NAMES[m])
	ob.select(Speech.MODES.find(Speech.mode()))
	ob.tooltip_text = "Read new lines aloud with your device's voice: chat, whispers and the GM's story, or every line"
	ob.item_selected.connect(func(i): Speech.set_mode(Speech.MODES[i]))
	if not Speech.available():
		ob.disabled = true
		ob.tooltip_text = "No text-to-speech voices found on this device"
	row.add_child(ob)
	var st := _button("Stop", Speech.stop)
	st.tooltip_text = "Stop reading"
	row.add_child(st)
	return row


## Shows text that is still being written under the log (the AI GM streaming); "" hides it.
func live_log(bb: String) -> void:
	if live_label == null:
		return
	live_label.visible = bb != ""
	live_label.text = bb


func _log(bb: String) -> void:
	if sim_fast:
		state.add_log(bb, [], false)
		return
	# names of creatures the players can't see become "someone unseen" in their copy of the log;
	# a hidden creature's own initiative roll and turn start are left out of it
	var hid := _hidden_names()
	var mask: Array = _log_mask.filter(func(n): return bb.contains(str(n)))
	for n in hid:
		if not mask.has(n) and TableState.mentions(bb, n):
			mask.append(n)
	var drop: bool = hid.any(func(n): return TableState.only_about(bb, n))
	state.add_log(bb, mask, drop)
	log_label.append_text(bb + "\n")
	_show_roll_toast(bb)
	Speech.on_log_line(bb)
	_spoken_n = state.roll_log.size()


func _roll_expr(expr: String) -> void:
	if online() and Dice.parse(expr).is_empty() and expr.strip_edges() != "":
		# not dice: a chat line
		if is_client():
			net.chat(expr)
		else:
			_log("[b]GM[/b]: %s" % expr)
		return
	if is_client():
		net.intent({"what": "roll", "expr": expr, "id": selected})
		return
	_roll_as(str(state.token(selected).get("name", "You")) if selected >= 0 else "GM", expr)


func _roll_as(who: String, expr: String) -> void:
	var p := Dice.parse(expr)
	if p.is_empty():
		_log("[color=#%s]Can't read \"%s\" — try 2d4+3.[/color]" % [C_BAD.to_html(false), expr])
		return
	var r := dice.roll_expr(p)
	var flat := (" %+d" % r.flat) if int(r.flat) != 0 else ""
	_log("[b]%s[/b] rolled %s: %s%s = [b]%d[/b]" % [who, expr.replace(" ", ""), str(r.rolls), flat, r.total])


# ================================================================ adding tokens

func add_character_file(path: String) -> Dictionary:
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(d) != TYPE_DICTIONARY:
		_log("[color=#%s]Not a character file: %s[/color]" % [C_BAD.to_html(false), path])
		return {}
	UserMinis.adopt(d)          # a mini made in the Sheet Maker / on another PC travels in the file
	d.erase("mini_file")
	d = _built_sheet(d)
	var ch := Character.from_dict(d)
	if ch.name.strip_edges() == "":
		_log("[color=#%s]That file has no character in it (no name): %s[/color]" % [C_BAD.to_html(false), path.get_file()])
		return {}
	var n := BattleMap.size_cells(FormSize.of_character(ch))
	var cell := state.free_cell_near(Vector2i(3, state.map.height / 2), n)
	var t := state.add_token({"name": ch.name, "kind": "pc", "side": "party", "cell": [cell.x, cell.y],
		"size": FormSize.of_character(ch), "hp": ch.max_hp(), "max_hp": ch.max_hp(), "speed": ch.speed(), "character": path,
		"sheet": d, "injuries": ch.injuries.duplicate()})      # the sheet rides along: the table still works if the file moves
	characters[int(t.id)] = ch
	if Session.campaign and not is_client():
		Session.campaign.keep_sheet(Campaign.char_key(d, ""), d, "")
	_make_token(t)
	_select(int(t.id))
	_log("[b]%s[/b] joins the table." % ch.name)
	return t


## A Creator file can contain just the build choices and its campaign extras.
func _built_sheet(d: Dictionary) -> Dictionary:
	if str(d.get("name", "")).strip_edges() != "" or typeof(d.get("creation")) != TYPE_DICTIONARY or d.creation.is_empty():
		return d
	var built := CharacterBuilder.from_dict(d.creation, rd).build().to_dict()
	var built_name: String = built.name
	built.merge(d, true)
	built.name = built_name
	return built


func add_monster(monster_id: String, side := "enemy") -> Dictionary:
	var m := rd.find("monsters", "monsterId", monster_id)
	if m.is_empty():
		return {}
	var count := state.tokens.filter(func(x): return x.get("monster", "") == monster_id).size()
	var nm: String = m.name + ("" if count == 0 else " %d" % (count + 1))
	var cell := state.free_cell_near(Vector2i(state.map.width - 4, state.map.height / 2))
	var hp := CharacterBuilder.leading_int(m.get("hp", "0"))
	var t := state.add_token({"name": nm, "kind": "monster", "side": side, "cell": [cell.x, cell.y],
		"size": "Medium", "hp": maxi(hp, 0), "max_hp": maxi(hp, 0),
		"speed": maxi(5, CharacterBuilder.leading_int(m.get("movementSpeed", "20"))), "monster": monster_id})
	_make_token(t)
	_select(int(t.id))
	_log("[b]%s[/b] (%s, danger %s) placed." % [nm, m.type, m.dangerLevel])
	return t


## A GM-made enemy (Encounter.make_enemy) as a token; its stat block rides along on the token.
func add_custom_enemy(m: Dictionary, side := "enemy") -> Dictionary:
	var count := state.tokens.filter(func(x): return x.get("custom", {}).get("name", "") == m.name).size()
	var nm: String = str(m.name) + ("" if count == 0 else " %d" % (count + 1))
	var cell := state.free_cell_near(Vector2i(state.map.width - 4, state.map.height / 2))
	var hp := CharacterBuilder.leading_int(str(m.get("hp", "20")))
	var t := state.add_token({"name": nm, "kind": "monster", "side": side, "cell": [cell.x, cell.y],
		"size": "Medium", "hp": hp, "max_hp": hp, "speed": maxi(5, CharacterBuilder.leading_int(str(m.get("movementSpeed", "20")))),
		"custom": m})
	_make_token(t)
	_select(int(t.id))
	_log("[b]%s[/b] (%s, made by the GM) placed." % [nm, m.get("type", "")])
	return t


func set_paint_brush(i: int) -> void:
	paint_terrain = i
	paint_opt.select(paint_opt.get_item_index(i))
	paint_btn.button_pressed = true
	_show_hover()


func _add_character_dialog() -> void:
	# same folder the wizard saves to: next to the exe in a build, saves/characters in the project
	var dir := preload("res://ui/session.gd").app_dir().path_join("characters") if OS.has_feature("template") \
		else ProjectSettings.globalize_path("res://saves/characters")
	DirAccess.make_dir_recursive_absolute(dir)
	var fd := FileDialog.new()
	fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.current_dir = dir
	fd.filters = PackedStringArray(["*.json ; Character"])
	fd.size = Vector2i(800, 500)
	UiTheme.style_window(fd)
	fd.file_selected.connect(func(p): add_character_file(p); fd.queue_free())
	fd.canceled.connect(fd.queue_free)
	add_child(fd)
	fd.popup_centered()


func _add_monster_dialog() -> void:
	var dlg := AcceptDialog.new()
	dlg.title = "Add a monster"
	dlg.ok_button_text = "Add"
	dlg.size = Vector2i(520, 160)
	UiTheme.style_window(dlg)
	var v := VBoxContainer.new()
	dlg.add_child(v)
	var search := LineEdit.new()
	search.placeholder_text = "Search the bestiary…"
	v.add_child(search)
	var ob := OptionButton.new()
	v.add_child(ob)
	var side := OptionButton.new()
	for s in ["Enemy", "Neutral", "Party"]:
		side.add_item(s)
	v.add_child(side)
	var fill := func(q: String):
		ob.clear()
		for m in rd.get_list("monsters"):
			if q == "" or q.to_lower() in str(m.name).to_lower() or q.to_lower() in str(m.type).to_lower():
				ob.add_item("%s  (%s, %s)" % [m.name, m.type, m.dangerLevel])
				ob.set_item_metadata(ob.item_count - 1, m.monsterId)
	fill.call("")
	search.text_changed.connect(func(q): fill.call(q))
	dlg.confirmed.connect(func():
		if ob.item_count > 0:
			add_monster(ob.get_item_metadata(ob.selected), ["enemy", "neutral", "party"][side.selected])
		dlg.queue_free())
	dlg.canceled.connect(dlg.queue_free)
	add_child(dlg)
	dlg.popup_centered()


# ================================================================ save / load / new

static func tables_dir() -> String:
	if OS.has_feature("template"):
		return preload("res://ui/session.gd").app_dir().path_join("tables")
	return ProjectSettings.globalize_path("res://saves/tables")


func save_table(path := "") -> String:
	DirAccess.make_dir_recursive_absolute(tables_dir())
	if path == "":
		path = table_path_for(state.map.name)
	# PRIVATE BUILD 2026-12-18 (safe saves; Claude Opus): temporary file + rename + one .bak (rules/safe_file.gd);
	# a failed save leaves the old file as it was and says why in the log
	const SafeFile := preload("res://rules/safe_file.gd")
	if SafeFile.write_text(path, JSON.stringify(state.to_dict(), "\t")) != OK:
		_log("[color=#%s]Could not save table %s: %s.[/color]" % [C_BAD.to_html(false), path.get_file(), SafeFile.last_error])
		return ""
	table_path = path
	return path


var table_path := ""      # the file this table was loaded from / last saved to ("" = a new table)


## Where Save table writes: this table's own file, else <map name>.json, or <map name>-2.json ...
## when that name is taken by another table (never overwrite a different table).
func table_path_for(map_name: String) -> String:
	if table_path != "":
		return table_path
	var base := MapEditor.usable_basename(map_name.strip_edges().to_lower().replace(" ", "-").validate_filename(), "table")
	var path := tables_dir().path_join(base + ".json")
	var n := 2
	while FileAccess.file_exists(path):
		path = tables_dir().path_join("%s-%d.json" % [base, n])
		n += 1
	return path


# ---------------------------------------------------------------- map image background

var net_bg := ""                 # a player: the GM's map image (sent apart from the snapshots)
var _bg_cache := {"key": -1, "tex": null}


## The map image as a texture ({} = none). Host: state.bg; player: what the GM sent.
func _map_bg_texture() -> Texture2D:
	var b64: String = state.bg if state.bg != "" else net_bg
	if b64 == "":
		return null
	var key := b64.hash()
	if int(_bg_cache.key) != key:
		var img := Image.new()
		var raw := Marshalls.base64_to_raw(b64)
		# Map saves contain PNG (alpha) or JPEG. Calling the JPEG decoder on a PNG logs a spurious error.
		var is_png := raw.size() >= 8 and raw.slice(0, 8) == PackedByteArray([137, 80, 78, 71, 13, 10, 26, 10])
		var err := img.load_png_from_buffer(raw) if is_png else img.load_jpg_from_buffer(raw)
		if err != OK:
			return null
		_bg_cache = {"key": key, "tex": ImageTexture.create_from_image(img)}
	return _bg_cache.tex


## Set the map image from a file (PNG / JPG / WebP): scaled to at most 1536 px, kept as JPEG.
func set_map_image(path: String) -> bool:
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		_log("[color=#%s]That image couldn't be read.[/color]" % C_BAD.to_html(false))
		return false
	var s := 1536.0 / maxf(img.get_width(), img.get_height())
	if s < 1.0:
		img.resize(int(img.get_width() * s), int(img.get_height() * s), Image.INTERPOLATE_LANCZOS)
	if img.detect_alpha() != Image.ALPHA_NONE:
		img.convert(Image.FORMAT_RGBA8)      # see-through parts stay see-through (PNG)
		state.bg = Marshalls.raw_to_base64(img.save_png_to_buffer())
	else:
		img.convert(Image.FORMAT_RGB8)
		state.bg = Marshalls.raw_to_base64(img.save_jpg_to_buffer(0.85))
	state.bg_rect = [0, 0, state.map.width, state.map.height]
	_rebuild_map()
	_log("Map image set (%dx%d px, stretched over the %dx%d squares; resizing the map later keeps it where it is)." % [img.get_width(), img.get_height(), state.map.width, state.map.height])
	return true


func _map_image_dialog() -> void:
	if is_client():
		return
	var v := _open_modal("Map image")
	v.add_child(_rich("Put a picture under the grid (a battle map you drew or downloaded). It's stretched over the whole map; painted walls and cover still count for the rules. Players get it too."))
	var r := HBoxContainer.new()
	v.add_child(r)
	r.add_child(_button("Choose a picture…", func():
		_close_modal()
		var fd := FileDialog.new()
		fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		fd.access = FileDialog.ACCESS_FILESYSTEM
		fd.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; Pictures"])
		fd.size = Vector2i(800, 500)
		UiTheme.style_window(fd)
		fd.file_selected.connect(func(p): set_map_image(p); fd.queue_free())
		fd.canceled.connect(fd.queue_free)
		add_child(fd)
		fd.popup_centered()))
	if state.bg != "":
		r.add_child(_button("Remove the picture", func():
			_close_modal()
			state.bg = ""
			_rebuild_map()))
		var full := [0, 0, state.map.width, state.map.height]
		if state.bg_rect.size() == 4 and str(state.bg_rect) != str(full):
			r.add_child(_button("Stretch it over the whole map", func():
				_close_modal()
				state.bg_rect = [0, 0, state.map.width, state.map.height]
				_rebuild_map()))
	r.add_child(_button("Cancel", _close_modal))


func _save_table() -> void:
	var p := save_table()
	if p != "":
		_log("[color=#%s]Table saved → %s[/color]" % [C_OK.to_html(false), p])


## Library saves may replace an entry deliberately, after a choice showing its filename.
func confirm_library_save(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return true
	return await _ask("Replace saved entry?", "%s already exists in your library." % path.get_file(), [
		{"id": "cancel", "label": "Keep existing entry"}, {"id": "replace", "label": "Replace entry"}]) == "replace"


func load_table(path: String) -> void:
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(d) != TYPE_DICTIONARY or not d.has("map"):
		_log("[color=#%s]Not a table file.[/color]" % C_BAD.to_html(false))
		return
	apply_state_dict(d)
	table_path = path
	_log("[color=#%s]Loaded %s.[/color]" % [C_OK.to_html(false), path.get_file()])


## Replace the whole table with a saved one (a table file or a campaign scene).
func apply_state_dict(d: Dictionary) -> void:
	state = TableState.from_dict(d)
	reload_characters()
	selected = -1
	log_label.clear()
	for e in state.roll_log:
		log_label.append_text(str(e.text) + "\n")
	_spoken_n = state.roll_log.size()      # a loaded table: its old lines aren't read out
	if not is_client():
		for t in state.tokens:
			_fit_rules_size(t)      # an Arachne, Centaur, Lamia... is Large by the rules (FormSize)
	_rebuild_map()
	_rebuild_tokens()
	_recompute_reach()
	_refresh_token_list()
	_show_info()
	# the turn bar (and the Combat panel) belong to the table just loaded: the old table's names go,
	# and a loaded fight shows its bar at once (fix 2026-12-13)
	if combat_box != null:
		_refresh_combat_panel()
	else:
		_refresh_turn_strip()


## The built characters behind the table's character tokens (from the sheet they carry or their file).
func reload_characters() -> void:
	characters.clear()
	for t in state.tokens:
		if t.get("kind", "") != "pc":
			continue
		var path := str(t.get("character", ""))
		var d = JSON.parse_string(FileAccess.get_file_as_string(path)) if path != "" and FileAccess.file_exists(path) else null
		if typeof(d) == TYPE_DICTIONARY:
			d = _built_sheet(d)
		if typeof(d) == TYPE_DICTIONARY and str(d.get("name", "")).strip_edges() != "":
			characters[int(t.id)] = Character.from_dict(d)       # the file is newest (edited in the Creator)
		elif typeof(t.get("sheet")) == TYPE_DICTIONARY:
			characters[int(t.id)] = Character.from_dict(_built_sheet(t.sheet))
			if path != "":
				_log("[color=#%s]%s: its character file is missing or unreadable (%s); using the copy saved with the table.[/color]" % [C_BAD.to_html(false), t.name, path])
		elif path != "":
			_log("[color=#%s]%s: its character file is missing (%s), so it has no sheet. Add the character again from Tokens > Character.[/color]" % [C_BAD.to_html(false), t.name, path])


func _load_table_dialog() -> void:
	DirAccess.make_dir_recursive_absolute(tables_dir())
	var fd := FileDialog.new()
	fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.current_dir = tables_dir()
	fd.filters = PackedStringArray(["*.json ; Table"])
	fd.size = Vector2i(800, 500)
	UiTheme.style_window(fd)
	fd.file_selected.connect(func(p): load_table(p); fd.queue_free())
	fd.canceled.connect(fd.queue_free)
	add_child(fd)
	fd.popup_centered()


## Grow (positive) or cut (negative) the map on each side; tokens, fog, raised ground, zones and
## ability terrain move with it. Tokens that no longer fit are moved to the nearest free square.
func resize_map(left: int, right: int, top: int, bottom: int) -> void:
	var nm := state.map.resized(left, right, top, bottom)
	if state.bg != "":      # the picture stays on the same squares (it was stretched over the old map)
		var br: Array = state.bg_rect if state.bg_rect.size() == 4 else [0, 0, state.map.width, state.map.height]
		state.bg_rect = [float(br[0]) + left, float(br[1]) + top, float(br[2]), float(br[3])]
	var off := Vector2i(left, top)
	if editor:
		editor.clear_history()      # tokens move with a resize: undo can't put them back
	state.map = nm
	for t in state.tokens:
		var c := TableState.cell_of(t) + off
		if not nm.in_bounds(c) or not nm.fits(c, BattleMap.size_cells(t.size)):
			c = state.free_cell_near(Vector2i(clampi(c.x, 0, nm.width - 1), clampi(c.y, 0, nm.height - 1)), BattleMap.size_cells(t.size))
		t.cell = [c.x, c.y]
	var fog := {}
	for k in state.fog:
		var p := str(k).split(",")
		var c2 := Vector2i(int(p[0]), int(p[1])) + off
		if nm.in_bounds(c2):
			fog["%d,%d" % [c2.x, c2.y]] = true
	state.fog = fog
	var hs := {}
	for k in state.heights:
		var p2 := str(k).split(",")
		var c3 := Vector2i(int(p2[0]), int(p2[1])) + off
		if nm.in_bounds(c3):
			hs["%d,%d" % [c3.x, c3.y]] = state.heights[k]
	state.heights = hs
	for z in state.zones:
		z.cells = (z.get("cells", []) as Array).map(func(p3): return [int(p3[0]) + off.x, int(p3[1]) + off.y])
	for pl in state.placed:
		pl.cells = (pl.get("cells", []) as Array).map(func(p4):
			var q: Array = (p4 as Array).duplicate()
			q[0] = int(q[0]) + off.x
			q[1] = int(q[1]) + off.y
			return q)
	_rebuild_map()
	_rebuild_tokens()
	_recompute_reach()
	_log("[b]GM[/b]: the map is now %d x %d squares." % [nm.width, nm.height])


func _new_map_dialog() -> void:
	var dlg := ConfirmationDialog.new()
	dlg.title = "New map"
	var v := VBoxContainer.new()
	dlg.add_child(v)
	var nm := LineEdit.new()
	nm.text = "New map"
	v.add_child(nm)
	var row := HBoxContainer.new()
	v.add_child(row)
	var lw := Label.new()
	lw.text = "Width"
	row.add_child(lw)
	var w := SpinBox.new()
	w.min_value = 6
	w.max_value = BattleMap.MAX_SIZE
	w.value = 24
	row.add_child(w)
	var lh := Label.new()
	lh.text = "  Height"
	row.add_child(lh)
	var h := SpinBox.new()
	h.min_value = 6
	h.max_value = BattleMap.MAX_SIZE
	h.value = 16
	row.add_child(h)
	var lim := Label.new()
	lim.text = "Squares, %d to %d each way." % [6, BattleMap.MAX_SIZE]
	v.add_child(lim)
	var keep := CheckBox.new()
	keep.text = "Keep tokens that still fit"
	keep.button_pressed = true
	v.add_child(keep)
	dlg.confirmed.connect(func():
		var m := BattleMap.new(int(w.value), int(h.value))
		m.name = nm.text.strip_edges() if nm.text.strip_edges() != "" else "New map"
		state.map = m
		table_path = ""      # a new map is a new table: Save table won't write over the old one
		var before := state.tokens.size()
		if keep.button_pressed:
			state.tokens = state.tokens.filter(func(t): return m.fits(TableState.cell_of(t), BattleMap.size_cells(t.size)))
		else:
			state.tokens.clear()
		reload_characters()
		if keep.button_pressed and state.tokens.size() < before:
			_log("[color=#%s]%d token(s) didn't fit on the new %d x %d map and were taken off.[/color]" % [C_BAD.to_html(false), before - state.tokens.size(), m.width, m.height])
		selected = -1
		_rebuild_map()
		_rebuild_tokens()
		_recompute_reach()
		dlg.queue_free())
	dlg.canceled.connect(dlg.queue_free)
	UiTheme.style_window(dlg)
	add_child(dlg)
	dlg.popup_centered(Vector2i(480, 200))


# ================================================================ combat (step 5)

const C_TURN := Color("7fcf8a")
const C_TARGET := Color(1.0, 0.3, 0.25, 0.5)
const ATTACK_BUTTONS := [["light", "Light"], ["heavy", "Heavy"], ["precise", "Precise"],
	["thrown_light", "Thrown (light)"], ["thrown_heavy", "Thrown (heavy)"]]
const CONDITION_NAMES := {"downed": "Downed", "mortal": "Mortally wounded", "prone": "Prone",
	"defend": "Defending", "disengage": "Disengaged", "hunker": "Hunkered down",
	"retreat": "Retreating", "surprised": "Surprised", "play_dead": "Playing dead", "dead": "Dead",
	"delayed": "Delayed Hit still to land"}

signal choice_made(id: String)

var combat: Combat
var target_mode := ""          # attack kind or "push" while choosing a target
var move_mode := "move"        # move | crawl | stride
var weapon_choice := {}        # token id -> weapon index
var auto_enemies := true       # enemies pick reactions / opportunity attacks themselves
var sim_fast := false          # balance runner (tests/balance_runner.gd): skip UI refreshes; rules unchanged
var auto_party := false        # tests: party reactions picked automatically too
var modal: Control = null
var combat_box: VBoxContainer
var busy := false              # an attack or move is being resolved


func cmb() -> Combat:
	if combat == null or combat.state != state:
		combat = Combat.new(state, dice, rd, characters)
		state.vision = func(v, t): return combat.can_see(v, t)
		state.move_ignore = func(t): return _move_ignore(t)
		combat.log_line = func(l): _log(l)     # PRIVATE BUILD 2026-12-18 (rules bugs; code: Opus): Laceration lines from spend_ap
	return combat


## Terrain a token moves through at full speed: deep water for swimmers (Amphibious, Aquatic Fae,
## aquatic monsters), difficult terrain in its home ground (Freerunner: forest / city / ruins;
## Forest Walker: forest, jungle, swamp).
func _move_ignore(t: Dictionary) -> Array:
	var c := combat
	var out := []
	var mt := state.mount_of(t)
	if not mt.is_empty():
		t = mt      # a rider moves through water at its mount's pace
	if TableState.deck_of(t) >= 0:
		return BattleMap.COSTLY.duplicate()      # on a deck: the ground's terrain doesn't matter
	if c.swim_speed(t) > 0 or c.is_flying(t):
		out.append(BattleMap.T.WATER)
	if c.is_flying(t):
		out.append(BattleMap.T.SHALLOW)
	if (c.is_flying(t) or bool(t.get("gliding", false))) and c.z_of(t) > 0:
		out.append_array([BattleMap.T.DIFFICULT, BattleMap.T.LOW_COVER, BattleMap.T.WATER, BattleMap.T.SHALLOW])     # in the air (or gliding): the ground's terrain doesn't slow you
	var env := str(state.environment).to_lower()
	if (c.has_flag(t, "freerunner") and env in ["forest", "city", "ruins"]) or (c.has_flag(t, "forest_walker") and env in ["forest", "jungle", "swamp"]):
		out.append(BattleMap.T.DIFFICULT)
	return out


func in_combat() -> bool:
	return cmb().active()


func _conditions(t: Dictionary) -> Array:
	var out := []
	for k in CONDITION_NAMES:
		if t.get(k, false):      # (a list counts when it isn't empty)
			out.append(CONDITION_NAMES[k])
	for n in (t.get("conditions", {}) as Dictionary):
		if n == "play_dead":
			continue
		out.append(Combat.cond_label(n, int(t.conditions[n].get("value", 0))).get_slice(" (", 0))
	return out


# ---------------------------------------------------------------- tracker panel

func _refresh_combat_panel() -> void:
	if combat_box == null:
		return
	_refresh_turn_strip()
	for c in combat_box.get_children():
		c.queue_free()
	var c := cmb()
	combat_box.add_child(_heading("Combat"))
	if not c.active():
		combat_box.add_child(_rich("[color=#%s]No fight running.%s[/color]" % [C_DIM.to_html(false), " The GM starts it." if is_client() else " Place tokens, then start."]))
		if is_client():
			return
		combat_box.add_child(_button("Start combat…", _start_combat_dialog))
		var au := CheckBox.new()
		au.text = "Enemies react on their own"
		au.button_pressed = auto_enemies
		au.toggled.connect(func(on): auto_enemies = on)
		combat_box.add_child(au)
		return
	if c.phase() == "conclusion":
		combat_box.add_child(_rich("[b]Encounter Conclusion[/b]\nOne action per player character, then Finish."))
		for t in state.tokens:
			if c.profile(t).rank != "pc" or not c.alive(t):
				continue
			var row := HBoxContainer.new()
			combat_box.add_child(row)
			var nl := Label.new()
			nl.text = str(t.name)
			nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			nl.clip_text = true
			row.add_child(nl)
			var ok := c.can_conclude(t)
			var cl_acts := [["second_wind", "Second Wind"], ["draw_mana", "Draw Mana"]]
			if abl().list_for(t).any(func(cd): return str(cd.id) == "first-response"):
				cl_acts.append(["first_response", "First Response"])
			if abl().list_for(t).any(func(cd): return str(cd.id) == "graceful-service"):
				cl_acts.append(["graceful", "Graceful Service"])
			if c.has_cond(t, "first_aid"):
				cl_acts.append(["first_aid", "First Aid"])
			for a in cl_acts:
				var b := _button(a[1], func():
					if is_client():
						net.intent({"what": "conclude", "id": int(t.id), "act": a[0]})
						return
					if a[0] in ["first_response", "graceful"]:
						await _conclusion_for_ally(t, a[0])
						return
					for l in c.conclusion_action(t, a[0]):
						_log(l)
					_after_combat_change())
				b.disabled = not ok or not can_control(t)
				row.add_child(b)
		if is_client():
			return
		combat_box.add_child(_button("Finish encounter", finish_encounter))
		return
	var mode_txt := "Skill encounter — " if c.mode() == "skill" else ""
	if c.phase() == "start":
		combat_box.add_child(_rich("%s[b]Encounter Start[/b] — Encounter Start abilities, then begin." % mode_txt))
	else:
		combat_box.add_child(_rich("%sRound [b]%d[/b]" % [mode_txt, int(state.combat.round)]))
	var cev := c.current_event()
	if not cev.is_empty():
		combat_box.add_child(_rich("[color=#9a6a10]Event turn: %s. Resolve its On Turn effect, then End turn (the hazard counter drops then).[/color]" % cev.name))
	for id in state.combat.order:
		if int(id) <= Combat.EVENT_ID_BASE:
			var ev := c.event_by_order_id(int(id))
			if ev.is_empty():
				continue
			var eb := Button.new()
			var ecur := int(id) == c.current_id()
			var st := " cleared" if ev.cleared else (" FAILED" if ev.failed else "")
			eb.text = "%s ⚑ %s  [%d]  HP %d/%d  hazard %d/%d%s" % ["▶" if ecur else "  ", ev.name, int(ev.initiative), int(ev.hp), int(ev.max_hp), int(ev.hazard), int(ev.max_hazard), st]
			eb.alignment = HORIZONTAL_ALIGNMENT_LEFT
			eb.clip_text = true
			eb.custom_minimum_size.x = 270
			eb.add_theme_color_override("font_color", C_TURN if ecur else Color("e6b450"))
			eb.pressed.connect(func(): gm.tab = "Events"; if not gm.is_open(): gm.toggle() else: gm.refresh())
			combat_box.add_child(eb)
			continue
		var t := state.token(int(id))
		if t.is_empty():
			continue
		var cur := int(id) == c.current_id()
		var b := Button.new()
		var tags := _conditions(t)
		var hp := " %d/%d" % [int(t.get("hp", 0)), int(t.get("max_hp", 0))] if t.has("hp") else ""
		b.text = "%s %s  [%d]%s  AP %d RP %d%s" % ["▶" if cur else "  ", t.name, int(t.get("initiative", 0)),
			hp, int(t.get("ap", 0)), c.rp_now(t), ("  · " + ", ".join(tags)) if not tags.is_empty() else ""]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.custom_minimum_size.x = 270
		if not c.alive(t):
			b.add_theme_color_override("font_color", C_DIM.darkened(0.3))
		elif cur:
			b.add_theme_color_override("font_color", C_TURN)
		else:
			b.add_theme_color_override("font_color", _side_color(t.side).lightened(0.3))
		b.pressed.connect(_focus_token.bind(int(id)))
		combat_box.add_child(b)
	var row := HBoxContainer.new()
	combat_box.add_child(row)
	if is_client():
		var cur := c.current_id()
		if my_tokens.has(cur):
			row.add_child(_button("End my turn", _end_turn))
		return
	if c.phase() == "start":
		row.add_child(_button("Begin round 1", begin_round))
	else:
		row.add_child(_button("End turn", _end_turn))
	row.add_child(_button("End combat", func():
		_cancel_target()
		for l in cmb().begin_conclusion():
			_log(l)
		_after_combat_change()))


func _focus_token(id: int) -> void:
	_select(id)
	var t := state.token(id)
	if t.is_empty():
		return
	var n := BattleMap.size_cells(t.size)
	_pad_cursor_to(Vector2(TableState.cell_of(t)) + Vector2(n, n) * 0.5)


func _after_combat_change() -> void:
	if not is_client():
		for t in state.tokens:
			for l in cmb().check_burden(t):      # items traded / used, starvation, Weight of the World
				_log(l)
	if sim_fast:
		return
	refresh_minis()       # (equip-on-mini prototype: a disarm, drop or pick-up shows on the mini)
	_draw_light()
	for t in state.tokens:
		_update_token_label(t)
	_draw_zones()   # following zones move with their owner
	_refresh_token_list()
	_refresh_combat_panel()
	_recompute_reach()
	_show_info()
	_refresh_trades()
	if gm and gm.is_open() and gm.tab in ["Events", "Encounter"]:
		gm.refresh()


func _start_combat_dialog() -> void:
	var living := state.tokens.filter(func(t): return not bool(t.get("dead", false)))
	if living.is_empty():
		_log("[color=#%s]Put some tokens on the map first.[/color]" % C_BAD.to_html(false))
		return
	var v := _open_modal("Start combat")
	v.add_child(_rich("Tick anyone who is [b]surprised[/b] (0 RP until their first turn or until attacked; everyone else gets +1 initiative). Optionally pick who fired the [b]first shot[/b] — they go first."))
	var boxes := {}
	var sc := ScrollContainer.new()   # many tokens: the list scrolls, so the buttons below stay on the screen
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 8)
	sc.add_child(list)
	for t in living:
		var cb := CheckBox.new()
		cb.text = "%s surprised" % t.name
		list.add_child(cb)
		boxes[int(t.id)] = cb
	sc.custom_minimum_size.y = minf(list.get_combined_minimum_size().y, get_viewport().get_visible_rect().size.y * 0.5)
	var fs := OptionButton.new()
	fs.add_item("First shot: nobody")
	fs.set_item_metadata(0, -1)
	for t in living:
		fs.add_item("First shot: %s" % t.name)
		fs.set_item_metadata(fs.item_count - 1, int(t.id))
	v.add_child(fs)
	var row := HBoxContainer.new()
	v.add_child(row)
	var go := _button("Roll initiative and start", func():
		var sur := []
		for id in boxes:
			if boxes[id].button_pressed:
				sur.append(id)
		var first: int = fs.get_item_metadata(fs.selected)
		_close_modal()
		start_combat(sur, first))
	row.add_child(go)
	row.add_child(_button("Cancel", _close_modal))
	go.grab_focus.call_deferred()


## Rolls initiative and opens the Encounter Start phase; begin_round() gives the first turn.
func start_combat(surprised: Array = [], first_shot := -1, mode := "combat") -> void:
	var aware := surprised.filter(func(id): return cmb().has_flag(state.token(int(id)), "lucid_sleep") or cmb().has_flag(state.token(int(id)), "vigil"))
	for id in aware:
		surprised.erase(id)
		_log("   %s was aware even asleep (not Surprised)." % state.token(int(id)).get("name", "?"))
	for l in cmb().start(surprised, first_shot, true, mode):
		_log(l)
	for t in state.tokens:
		if abl().list_for(t).any(func(cd): return str(cd.id) == "iai-strike"):
			cmb().add_condition(t, "sheathed", 0, {}, int(t.id))      # Iai: the fight starts sheathed
		if characters.has(int(t.id)):
			var sg: Array = sheet_of(t).get("genes", [])
			if not sg.is_empty():
				t.genes = (t.get("genes", []) as Array) + sg      # Biohacking: genes kept in your DNA
			var sm := str(sheet_of(t).get("soulmate", ""))
			if sm != "":
				for o in state.tokens:
					if str(o.name) == sm:
						t.soulmate = int(o.id)
	move_mode = "move"
	_after_combat_change()
	var first: int = state.combat.order[0] if not (state.combat.order as Array).is_empty() else -1
	_focus_token(first)


func _end_turn() -> void:
	if busy or not in_combat():
		return
	if is_client():
		var cur := cmb().current_id()
		if my_tokens.has(cur):
			net.intent({"what": "end_turn", "id": cur})
		return
	_cancel_target()
	move_mode = "move"
	await reax().triumph()      # (a critical outside a declared attack: offered before the turn is over)
	var ender := cmb().current_id()
	var was_interrupt := cmb().interrupting() >= 0
	var et := state.token(ender)
	if not et.is_empty() and cmb().needs_swim_check(et):
		busy = true
		await _swim_check(et)
		busy = false
	var emt := state.mount_of(et) if not et.is_empty() else {}
	if not emt.is_empty() and cmb().needs_swim_check(emt):
		busy = true
		await _swim_check(emt)      # a ridden mount in deep water treads water on its rider's turn
		busy = false
	if not et.is_empty() and not was_interrupt:
		var bo := cmb().burn_block_option(et)
		if bo.get("ok", false):
			var block := false
			if _auto_for(et):
				block = int(bo.blocked) < int(bo.damage)      # enemies Block when it saves them HP
			else:
				busy = true
				block = await _ask_for(et, "Burning", "[b]%s[/b] burns for %d at the end of the turn. Block it (%s) and take %d instead?" % [
					et.name, int(bo.damage), "free: Defend" if int(bo.rp) == 0 else "1 RP", int(bo.blocked)],
					[{"id": "block", "label": "Block (take %d)" % int(bo.blocked)}, {"id": "no", "label": "Take %d" % int(bo.damage)}]) == "block"
				busy = false
			if block:
				for l in cmb().take_burn_block(et):
					_log(l)
	for l in cmb().end_turn():
		_log(l)
	if state.terrain_dirty:
		state.terrain_dirty = false
		_rebuild_map()
	await _turn_start_marks(cmb().current_id())
	await _stars_fall()
	if not was_interrupt:
		# Shatter Time: act right after another creature's turn with the AP you kept
		for st in state.tokens:
			if cmb().has_cond(st, "shatter_time") and int(st.id) != ender and int(st.get("ap", 0)) > 0 and cmb().alive(st) and not _auto_for(st):
				if await _ask_for(st, "Shatter Time", "[b]%s[/b] has %d AP left. Act now?" % [st.name, int(st.ap)], [{"id": "yes", "label": "Act now"}, {"id": "no", "label": "Wait"}]) == "yes":
					for l in cmb().queue_act(st, int(st.ap), {}, "Shatter Time"):
						_log(l)
					break
	_after_combat_change()
	_focus_token(cmb().current_id())
	_upkeep_prompts()


# ---------------------------------------------------------------- side panel: the turn

func _combat_tools(t: Dictionary) -> void:
	var c := cmb()
	var tags := _conditions(t)
	if not tags.is_empty():
		info_box.add_child(_rich("[color=#%s]%s[/color]" % [C_BAD.to_html(false), ", ".join(tags)]))
	if t.has("injuries") and not (t.injuries as Array).is_empty():
		info_box.add_child(_rich("[color=#%s]Injuries: %s[/color]" % [C_DIM.to_html(false), ", ".join(t.injuries)]))
	if target_mode == "ab_multi":
		if pending_area.is_empty():
			info_box.add_child(_rich("[b]%s[/b]: click targets on the map (%d picked)." % [pending_ab.get("name", ""), multi_targets.size()]))
		else:
			info_box.add_child(_rich("[b]%s[/b]: %s, affects %s. Click the map to place it (orange). Picked: %d." % [pending_ab.get("name", ""), _area_text(pending_area), _area_who(), multi_targets.size()]))
		var cb := _button("Confirm targets", _confirm_multi)
		info_box.add_child(cb)
		info_box.add_child(_button("Cancel", _cancel_target))
	if not c.active() or c.phase() != "turns":
		if c.active() and c.phase() == "start":
			info_box.add_child(_rich("[color=#%s]Encounter Start: this character may use one Encounter Start ability.[/color]" % C_DIM.to_html(false)))
			if can_control(t) and int(t.get("initiative", 0)) > 0:
				# Delay (Encounter Start action): lower its initiative to 0..current
				var drow := HBoxContainer.new()
				info_box.add_child(drow)
				var ds := SpinBox.new()
				ds.min_value = 0
				ds.max_value = int(t.get("initiative", 0))
				ds.value = maxi(0, int(t.get("initiative", 0)) - 1)
				ds.custom_minimum_size.x = 76
				var dl := Label.new()
				dl.text = "Initiative"
				drow.add_child(dl)
				drow.add_child(ds)
				drow.add_child(_button("Delay", func():
					if is_client():
						net.intent({"what": "delay", "id": int(t.id), "init": int(ds.value)})
						return
					for l in c.delay(t, int(ds.value)):
						_log(l)
					_after_combat_change()))
			_hands_tools(t)
		if not c.active() and can_control(t):
			_height_tools(t)     # out of combat: dive / climb freely (no AP)
		_ability_list(t)
		return
	var p := c.profile(t)
	info_box.add_child(_heading("Turn" if c.is_current(t) else "Waiting"))
	if c.is_current(t) and can_control(t) and not bool(t.get("mortal", false)):
		# End turn up top, big and gold, so it's easy to find (it used to sit under the action list)
		var et := _button("End my turn" if is_client() else "End turn", _end_turn)
		et.custom_minimum_size.y = 44
		et.add_theme_color_override("font_color", C_TURN)
		info_box.add_child(et)
	var mana_txt := "-" if int(p.max_mana) < 0 else "[b]%d[/b] / %d" % [int(t.get("mana", p.max_mana)), int(p.max_mana)]
	info_box.add_child(_rich("AP [b]%d[/b] / %d   RP [b]%d[/b] / %d   Mana %s" % [int(t.get("ap", 0)), int(p.max_ap),
		c.rp_now(t), int(p.max_rp), mana_txt]))
	if state.height_of(t) != 0:
		info_box.add_child(_rich("Height: [b]%+d ft[/b]%s" % [state.height_of(t), " (in the air)" if int(t.get("elev", 0)) > 0 else ""]))
	if not c.is_current(t) or not can_control(t):
		info_box.add_child(_rich("[color=#%s]%s[/color]" % [C_DIM.to_html(false), "Not their turn. Reactions are asked for when they fit (Dodge, Block, opportunity attacks, reaction cards); any reaction card below can be used now too." if can_control(t) else "Not yours to control."]))
		if can_control(t) and t.has("prepared") and c.interrupting() < 0:
			info_box.add_child(_rich("Prepared (%d AP): %s" % [int(t.prepared.ap), str(t.prepared.text)]))
			info_box.add_child(_button("Trigger prepared action", func():
				if is_client():
					net.intent({"what": "trigger_prepared", "id": int(t.id)})
					return
				for l in c.trigger_prepared(t):
					_log(l)
				_after_combat_change()))
		if can_control(t) and t.has("grappled_by") and c.rp_now(t) >= 1:
			info_box.add_child(_button("Escape the grapple (1 RP)", func():
				if is_client():
					net.intent({"what": "escape_rp", "id": int(t.id)})
					return
				for l in c.escape_grapple(t, true).lines:
					_log(l)
				_after_combat_change()))
		if can_control(t):
			_ability_list(t)
		return
	if c.interrupting() == int(t.id):
		if t.has("acting_out"):
			info_box.add_child(_rich("[color=#8a5a1e]%s: act now (%d AP%s), then press End turn to hand back.[/color]" % [str(t.acting_out), int(t.get("ap", 0)),
				(", free move %d ft" % int(t.free_move.get("feet", 0))) if t.has("free_move") else ""]))
		else:
			info_box.add_child(_rich("[color=#8a5a1e]Prepared action: act now with your %d AP, then press Done.[/color]" % int(t.get("ap", 0))))
	if bool(t.get("mortal", false)):
		info_box.add_child(_rich("Mortally wounded: no actions."))
		info_box.add_child(_button("End turn", _end_turn))
		return
	if c.mode() == "skill":
		info_box.add_child(_rich("[color=#%s]Skill encounter: one action this turn — a Skill Check against an event, or an ability (Skill Engage).[/color]" % C_DIM.to_html(false)))
		_event_tools(t)
		info_box.add_child(_button("End turn", _end_turn))
		_ability_list(t)
		return
	var downed := bool(t.get("downed", false))
	_weapon_cards(t, p)
	_hands_tools(t)
	if c.is_vampire(t):
		# Curse of Vampirism: "You may carry a parasol or similar object in one hand to protect yourself
		# from the sun and can do so even in combat."
		var ps := CheckButton.new()
		ps.text = "Parasol open (sun protection, one hand)"
		ps.button_pressed = bool(t.get("parasol", false))
		ps.tooltip_text = "In sunlight a vampire takes 10 true damage and loses 10 max HP each round (until a rest). The parasol takes one hand: no two-handed weapon attacks while it's open."
		ps.toggled.connect(func(on):
			t.parasol = on
			_log("   %s %s a parasol." % [t.name, "opens" if on else "closes"])
			_after_combat_change())
		info_box.add_child(ps)
		var sd := c.sun_damage(t)
		if sd > 0:
			info_box.add_child(_rich("[color=#9c2a1c]In sunlight%s: %d true damage and -%d max HP at the start of each turn.[/color]" % ["" if sd >= Combat.SUN_DAMAGE else " (solar radiance, halved)", sd, sd]))
	_ability_list(t)
	# movement kind
	var mrow := HBoxContainer.new()
	info_box.add_child(mrow)
	var ml := Label.new()
	ml.text = "Move:"
	mrow.add_child(ml)
	var modes := [["move", "Walk"], ["crawl", "Crawl 5 ft (2 AP)"]]
	if downed:
		modes = [["crawl", "Crawl 5 ft (2 AP)"]]
		move_mode = "crawl"
	elif bool(t.get("prone", false)) and move_mode == "move":
		move_mode = "crawl"
	if p.rank == "grunt" and not downed:
		modes.append(["stride", "Stride ×2 (1 AP)"])
	if c.has_cond(t, "hiding") and not downed:
		modes.append(["sneak", "Sneak (2 AP, stay hidden)"])
	if not downed and not bool(t.get("prone", false)) and state.mount_of(t).is_empty() and not t.has("staff"):
		modes.append(["climb", ("Climb (walls, rises)" if climb_full_speed(t) else "Climb (half speed, no check)") if free_climber(t) else "Climb (half speed, Athletics)"])
	if t.has("free_move"):
		modes.append(["free", "Ability move %d ft (free)" % int(t.free_move.get("feet", 0))])
	var mo := OptionButton.new()
	_fit(mo)
	mo.fit_to_longest_item = false
	for m in modes:
		mo.add_item(m[1])
		mo.set_item_metadata(mo.item_count - 1, m[0])
		if m[0] == move_mode:
			mo.select(mo.item_count - 1)
	mo.item_selected.connect(func(i):
		move_mode = mo.get_item_metadata(i)
		_recompute_reach())
	mrow.add_child(mo)
	_height_tools(t)
	# basic actions
	var ag := GridContainer.new()
	ag.columns = 2
	info_box.add_child(ag)
	for a in c.actions_for(t):
		var label := "%s (%d AP)" % [a.name, a.cost] if not "AP" in str(a.name) else str(a.name)
		var b := _button(label, _basic_action.bind(a.id) if not a.target else _begin_target.bind(a.id))
		b.disabled = not a.ok
		b.tooltip_text = str(a.why)
		ag.add_child(_fit(b))
	_event_tools(t)


## Flying altitude / depth under water (user's design 2026-12-03): pick how many feet up or down;
## each 5 ft costs 5 ft of movement (double for a non-swimmer in water), paid in Move actions.
func _height_tools(t: Dictionary) -> void:
	var c := cmb()
	var fly := c.is_flying(t)
	var swim := c.in_deep_water(t)
	if not fly and not swim:
		return
	var z := c.z_of(t)
	var row := HBoxContainer.new()
	info_box.add_child(row)
	var lab := Label.new()
	lab.text = ("Flying %d ft up" % z) if fly else (("%d ft under water" % -z) if z < 0 else "Swimming (surface)")
	if swim and not fly and int(t.get("breath", 0)) > 0:
		lab.text += ", breath %d/%d" % [int(t.breath), c.breath_limit(t)]
	lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lab)
	var sb := SpinBox.new()
	sb.min_value = -60
	sb.max_value = 60
	sb.step = 5
	sb.value = -5 if swim and not fly and z >= 0 else 5
	sb.suffix = "ft"
	sb.tooltip_text = "+ = up, - = down"
	sb.custom_minimum_size.x = 90
	row.add_child(sb)
	var go := _button("Go", func(): pass)
	var refresh := func():
		var ck := c.height_check(t, int(sb.value))
		go.text = ("Up" if sb.value > 0 else "Down") + ((" (%d AP)" % int(ck.ap)) if in_combat() and ck.ok else "")
		go.disabled = not ck.ok
		go.tooltip_text = str(ck.why)
	sb.value_changed.connect(func(_v): refresh.call())
	for cn in go.pressed.get_connections():
		go.pressed.disconnect(cn.callable)
	go.pressed.connect(func():
		if is_client():
			net.intent({"what": "height", "id": int(t.id), "delta": int(sb.value)})
			return
		for l in c.change_height(t, int(sb.value)):
			_log(l)
		_after_combat_change()
		_rebuild_tokens())
	refresh.call()
	row.add_child(go)


## Expand one weapon at a time. The active weapon is also used for abilities and reactions.
func _weapon_cards(t: Dictionary, p: Dictionary) -> void:
	var c := cmb()
	if bool(t.get("downed", false)):
		var rock := _button("Throw Rock (2 AP)", _begin_target.bind("rock"))
		rock.disabled = int(t.get("ap", 0)) < int(c.attack_cost(t, "rock").cost_ap)
		info_box.add_child(rock)
		return
	var weapons: Array = p.weapons
	var wi := clampi(int(weapon_choice.get(int(t.id), 0)), 0, weapons.size() - 1)
	info_box.add_child(_heading("Attacks"))
	for i in weapons.size():
		var w: Dictionary = weapons[i]
		var title := str(w.get("wand_name", w.name)) + ((" · ranged" if w.ranged else " · melee") if w.has("switch_slot") else "")
		var header := _button(title, _choose_attack_weapon.bind(t, i))
		header.toggle_mode = true
		header.set_pressed_no_signal(i == wi)
		header.tooltip_text = str(w.name)
		info_box.add_child(_fit(header))
		if i != wi:
			continue
		for line in Combat.WeaponGroups.lines(w):
			# body-text ink, not the pale C_DIM (fix 2026-12-13: it was hard to read on the parchment)
			info_box.add_child(_rich("[color=#%s]%s[/color]" % [UiTheme.INK_BROWN.to_html(false), line]))
		if str(w.get("unusable", "")) != "":
			info_box.add_child(_rich("[color=#%s]%s.[/color]" % [C_BAD.to_html(false), w.unusable]))
		if w.get("draws_itself", false):
			info_box.add_child(_rich("[color=#%s]Drawn as part of the attack (needs a free hand).[/color]" % C_DIM.to_html(false)))
		if (w.get("props", {}) as Dictionary).has("versatile") and w.get("both_hands", false):
			var to := "one" if w.two_handed else "two"
			var gb := _button("Versatile: take it in %s" % ("one hand (+4 Block, 4d6 Heavy)" if to == "one" else "two hands (5d6 Heavy, critical +1d4)"), _set_grip.bind(t, to))
			var gc := c.grip_check(t)
			gb.disabled = not gc.ok or not can_control(t)
			gb.tooltip_text = str(gc.why)
			info_box.add_child(_fit(gb))
		var elements := c.wand_choices(t, w)
		if not elements.is_empty():
			var row := HBoxContainer.new()
			info_box.add_child(row)
			row.add_child(_rich("Magic Blast · host sets element" if is_client() else "Magic Blast · 0 AP"))
			var picker := OptionButton.new()
			picker.disabled = is_client()
			row.add_child(picker)
			var current := c.wand_element(t, w, elements)
			for el in elements:
				picker.add_item(str(el).capitalize())
				if el == current: picker.select(picker.item_count - 1)
			picker.item_selected.connect(func(n):
				if is_client() or n < 0 or n >= elements.size() or not c.wand_choices(t, w).has(elements[n]):
					return
				var stored := Combat.WandProperty.dictionary(t.get("wand_firing"))
				stored[w.wand_key] = elements[n]
				t.wand_firing = stored)
		for action in ATTACK_BUTTONS:
			var kind := str(action[0])
			if str(w.name) == "Unarmed" and kind.begins_with("thrown"):
				continue
			if (p.light.get("none", false) and kind in ["light", "thrown_light"]) or (p.heavy.get("none", false) and kind in ["heavy", "thrown_heavy"]):
				continue
			var option := c.attack_option(t, kind, w, p)
			var damage := str(option.damage)
			if int(option.bonus) != 0:
				damage += "%+d" % int(option.bonus)
			var label := "%s  ·  %d AP  ·  %d ft\n%+d to hit  ·  %s damage" % [action[1], option.ap, option.range_ft, option.accuracy, damage]
			if option.max_one_die:
				label += " (maximize one die)"
			var button := _button(label, _begin_target.bind(kind))
			button.disabled = int(t.get("ap", 0)) < int(option.ap) or (str(w.get("unusable", "")) != "" and kind != "rock")
			button.tooltip_text = label
			info_box.add_child(_fit(button))


## Versatile: the longsword's grip, chosen before the turn's first attack (a joined player asks the host).
func _set_grip(t: Dictionary, grip: String) -> void:
	if is_client():
		net.intent({"what": "grip", "id": int(t.id), "grip": grip})
		return
	for l in cmb().set_grip(t, grip):
		_log(l)
	_after_combat_change()


## What a character with a sheet holds in this fight, and the actions that change it (rules/hands.gd).
func _hands_tools(t: Dictionary) -> void:
	var c := cmb()
	if not characters.has(int(t.id)) or not can_control(t) or bool(t.get("downed", false)) or bool(t.get("mortal", false)):
		return
	var now := Combat.Hands.held(c, t)
	var stowed := Combat.Hands.stowed(c, t)
	var ground: Array = t.get("dropped", [])
	if now.is_empty() and stowed.is_empty():
		return
	info_box.add_child(_heading("In hand"))
	if now.is_empty():
		info_box.add_child(_rich("[color=#%s]The sheet has no chosen loadout: every carried weapon can be used.[/color]" % C_DIM.to_html(false)))
	else:
		info_box.add_child(_rich("[b]%s[/b]%s" % [Combat.Hands.describe(c, now), "" if stowed.is_empty() else "   [color=#%s]Sheathed: %s[/color]" % [C_DIM.to_html(false), ", ".join(stowed.map(func(id): return Combat.Hands.label(c, str(id))))]]))
	var change := _button("Say what is in hand…" if now.is_empty() else "Draw / sheathe / swap…", _hands_dialog.bind(t))
	change.disabled = stowed.is_empty() and Combat.Hands.ids(now).is_empty()
	info_box.add_child(_fit(change))
	for id in Combat.Hands.ids(now):
		_hands_button(t, "Drop %s (0 AP)" % Combat.Hands.label(c, id), {"drop": id})
	for i in ground.size():
		var ck := Combat.Hands.check(c, t, {"pick": i})
		_hands_button(t, "Pick up %s (%d AP)" % [Combat.Hands.label(c, str(ground[i].item)), int(ck.ap)], {"pick": i})


func _hands_button(t: Dictionary, text: String, act: Dictionary) -> void:
	var ck := Combat.Hands.check(cmb(), t, act)
	var b := _button(text, _hands_act.bind(t, act))
	b.disabled = not ck.ok
	b.tooltip_text = str(ck.why)
	info_box.add_child(_fit(b))


## Pick what each hand should hold; the cost shown is the one that will be paid.
func _hands_dialog(t: Dictionary) -> void:
	var c := cmb()
	var now := Combat.Hands.ids(Combat.Hands.held(c, t))
	var v := _open_modal("What %s holds" % t.name)
	v.add_child(_rich("One Interact (1 AP) draws two weapons or shields, or sheathes one and draws one. Small weapons are drawn for 0 AP; a pistol is drawn or sheathed for 0 AP once per turn. A two-handed weapon needs both hands."))
	var picks: Array[OptionButton] = []
	var cost := _rich("")
	var go := _button("Do it", func(): pass)
	var want := func() -> Array: return picks.map(func(o): return str(o.get_selected_metadata()))
	var refresh := func():
		var ck := Combat.Hands.check(c, t, {"want": want.call()})
		go.disabled = not ck.ok
		cost.text = "Cost: %d AP" % int(ck.ap) if ck.ok else str(ck.why)
	for h in 2:
		v.add_child(_rich(["Main hand", "Off hand"][h]))
		var o := OptionButton.new()
		for id in [""] + now + Combat.Hands.stowed(c, t).filter(func(x): return not now.has(x)):
			o.add_item("(empty hand)" if id == "" else Combat.Hands.label(c, str(id)))
			o.set_item_metadata(o.item_count - 1, str(id))
			if h < now.size() and str(id) == str(now[h]):
				o.select(o.item_count - 1)
		o.item_selected.connect(func(_i): refresh.call())
		picks.append(o)
		v.add_child(o)
	v.add_child(cost)
	go.pressed.connect(func():
		var list: Array = want.call()
		_close_modal()
		_hands_act(t, {"want": list}))
	v.add_child(go)
	v.add_child(_button("Cancel", _close_modal))
	refresh.call()


## Draw, sheathe, drop or pick up (a joined player asks the host, who checks the same rules).
func _hands_act(t: Dictionary, act: Dictionary) -> void:
	if is_client():
		net.intent({"what": "hands", "id": int(t.id), "act": act})
		weapon_choice[int(t.id)] = 0
		return
	if busy or moving:
		return      # an attack is still being resolved with what it holds now
	var before := str(_weapon_of(t).get("item_id", ""))
	var r := Combat.Hands.do(cmb(), t, act)
	for l in r.lines:
		_log(l)
	if not r.ok:
		_log("[color=#%s]%s: %s.[/color]" % [C_BAD.to_html(false), t.name, r.why])
		return
	_select_held(t, before)
	refresh_minis()       # (equip-on-mini prototype: the mini takes up what is now in its hands)
	if not act.has("drop"):
		mini_attack(t, t, ["draw"], "")      # only minis that bring such a clip show it
	if not (r.handled as Array).is_empty():
		await _snatch_offer(t, r.handled)
	_after_combat_change()


## Keep the chosen attack weapon if it is still held, else take the first one in hand.
func _select_held(t: Dictionary, item_id: String) -> void:
	var ws: Array = cmb().profile(t).weapons
	weapon_choice[int(t.id)] = 0
	for i in ws.size():
		if item_id != "" and str(ws[i].get("item_id", "")) == item_id:
			weapon_choice[int(t.id)] = i
			return


func _choose_attack_weapon(t: Dictionary, wi: int) -> void:
	weapon_choice[int(t.id)] = wi
	_cancel_target()
	_show_info()


## Grid buttons share the panel width and clip long labels instead of widening the panel.
func _fit(b: Control) -> Control:
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size.x = 10
	if b is Button:
		(b as Button).clip_text = true
	return b


func _basic_action(id: String) -> void:
	_basic_action_for(state.token(selected), id)


## Targeted basic actions (rulebook "Actions in combat") and their labels.
const TARGET_ACTIONS := {"grapple": "Grapple", "grab_ally": "Grab Ally", "aurasense": "Aurasense", "overwatch": "Overwatch toward"}


func _target_action(t: Dictionary, tg: Dictionary, id: String) -> void:
	var r := cmb().do_target_action(t, tg, id)
	for l in r.get("lines", []):
		_log(l)
	if not r.ok:
		_log("[color=#%s]%s[/color]" % [C_BAD.to_html(false), r.get("why", "")])
	_after_combat_change()


## Prepare: state the trigger and the action, consume 1-2 AP, end the turn.
func _prepare_dialog(t: Dictionary) -> void:
	var v := _open_modal("Prepare an action")
	v.add_child(_rich("State the trigger and the action (base cost 1-2 AP). The AP is spent now and the turn ends; if the trigger happens before your next turn, use [b]Trigger prepared action[/b] on your token."))
	var le := LineEdit.new()
	le.placeholder_text = "e.g. When an enemy comes through the door, I make a Heavy attack on it"
	le.custom_minimum_size.x = 520
	v.add_child(le)
	var row := HBoxContainer.new()
	v.add_child(row)
	row.add_child(_rich("AP:"))
	var sp := SpinBox.new()
	sp.min_value = 1
	sp.max_value = 2
	sp.value = 2 if int(t.get("ap", 0)) >= 2 else 1
	row.add_child(sp)
	v.add_child(_button("Prepare and end turn", func():
		_close_modal()
		if is_client():
			net.intent({"what": "prepare", "id": int(t.id), "ap": int(sp.value), "text": le.text})
			return
		var r := cmb().prepare(t, int(sp.value), le.text.left(200))
		for l in r.lines:
			_log(l)
		await _stars_fall()
		if not r.ok:
			_log("[color=#%s]%s[/color]" % [C_BAD.to_html(false), r.get("why", "")])
		_after_combat_change()))
	v.add_child(_button("Cancel", _close_modal))


func _basic_action_for(t: Dictionary, id: String) -> void:
	if id == "prepare":
		_prepare_dialog(t)
		return
	if is_client():
		net.intent({"what": "action", "id": int(t.id), "act": id})
		return
	var r := cmb().do_action(t, id)
	if id == "stand" and r.ok:
		move_mode = "move"
	for l in r.get("lines", []):
		_log(l)
	if t.has("door_changed"):
		t.erase("door_changed")
		_rebuild_map()
	if id == "interact" and r.ok:
		await _snatch_offer(t)
	if id == "flee" and r.ok:
		await _stars_fall()
	if not r.ok:
		_log("[color=#%s]%s[/color]" % [C_BAD.to_html(false), r.get("why", "")])
	_after_combat_change()


# ---------------------------------------------------------------- targeting

func _weapon_of(t: Dictionary) -> Dictionary:
	if weapon_override.has(int(t.get("id", -1))):
		return weapon_override[int(t.id)]      # an airship weapon firing
	var ws: Array = cmb().profile(t).weapons
	return ws[clampi(int(weapon_choice.get(int(t.id), 0)), 0, ws.size() - 1)]


func _begin_target(kind: String) -> void:
	if busy or selected < 0:
		return
	target_mode = kind
	if pad_panel:
		_set_pad_panel(false)
	_recompute_reach()


func _cancel_target() -> void:
	if target_mode == "terrain":
		_end_terrain()
		return
	if target_mode != "":
		target_mode = ""
		_recompute_reach()


## Valid targets for the current attack / push, for the red highlight.
func _valid_targets() -> Array:
	var out := []
	var att := state.token(selected)
	if att.is_empty():
		return out
	if target_mode == "ab" or target_mode == "ab_multi":
		for t in state.tokens:
			if abl().valid_target(att, t, pending_ab, _weapon_of(att)).ok:
				out.append(t)
		return out
	for t in state.tokens:
		if int(t.id) == int(att.id) or not cmb().alive(t):
			continue
		if TARGET_ACTIONS.has(target_mode):
			if cmb().target_action_check(att, t, target_mode).ok and not cmb().is_hidden_from(t, att):
				out.append(t)
			continue
		if target_mode == "push":
			if cmb().distance_ft(att, t) <= 5:
				out.append(t)
		elif cmb().attack_check(att, t, target_mode, _weapon_of(att)).ok:
			out.append(t)
	return out


func _show_targets() -> void:
	var mm := overlay.multimesh
	var ts := _valid_targets()
	var cells := []
	for t in ts:
		cells.append_array(state.cells_of(t))
	# an area ability: the template under the cursor (orange), then the picked targets (yellow)
	var area_cells: Array[Vector2i] = []
	if target_mode == "ab_multi" and not pending_area.is_empty() and state.map.in_bounds(hover_cell) and selected >= 0:
		area_cells = abl().area_cells(state.token(selected), pending_area, hover_cell)
	mm.instance_count = cells.size() + area_cells.size()
	for j in area_cells.size():
		var ac: Vector2i = area_cells[j]
		mm.set_instance_transform(j, Transform3D(Basis(), Vector3(ac.x + 0.5, 0.012, ac.y + 0.5)))
		mm.set_instance_color(j, C_AREA)
	for i in cells.size():
		var c: Vector2i = cells[i]
		var k := i + area_cells.size()
		mm.set_instance_transform(k, Transform3D(Basis(), Vector3(c.x + 0.5, 0.015, c.y + 0.5)))
		var picked := false
		for tk in state.tokens_at(c):
			picked = picked or (target_mode == "ab_multi" and multi_targets.has(int(tk.get("id", -1))))
		mm.set_instance_color(k, Color(1.0, 0.8, 0.2, 0.7) if picked else C_TARGET)


func _target_status() -> String:
	var att := state.token(selected)
	if target_mode == "ab" or target_mode == "ab_multi":
		var base2 := "%s: choose a target (red). Esc / B cancels." % pending_ab.get("name", "")
		if target_mode == "ab_multi":
			base2 = _area_status() if not pending_area.is_empty() else \
				"%s: pick the targets (red), then Confirm (Enter / Y). Esc / B cancels." % pending_ab.get("name", "")
		var ht := _token_here(hover_cell) if state.map.in_bounds(hover_cell) else {}
		if ht.is_empty() or att.is_empty():
			return base2
		var vt := abl().valid_target(att, ht, pending_ab, _weapon_of(att))
		return "%s → %s%s" % [pending_ab.get("name", ""), ht.name, "" if vt.ok else ": " + str(vt.why)]
	var name: String = "Push" if target_mode == "push" else Combat.ATTACK_NAMES.get(target_mode, target_mode)
	var base := "%s: choose a target (red). Esc / B or a click on empty ground cancels." % name
	var t := _token_here(hover_cell) if state.map.in_bounds(hover_cell) else {}
	if t.is_empty() or att.is_empty() or int(t.id) == int(att.id):
		return base
	if target_mode == "push":
		return "Push %s" % t.name if cmb().distance_ft(att, t) <= 5 else "%s is not next to %s" % [t.name, att.name]
	if TARGET_ACTIONS.has(target_mode):
		var tc := cmb().target_action_check(att, t, target_mode)
		return "%s → %s%s" % [TARGET_ACTIONS[target_mode], t.name, "" if tc.ok else ": " + str(tc.why)]
	var chk := cmb().attack_check(att, t, target_mode, _weapon_of(att))
	if not chk.ok:
		return "%s: %s" % [t.name, chk.why]
	var cv := "" if chk.cover == "none" else ", %s cover" % chk.cover
	return "%s on %s — %d ft%s%s" % [name, t.name, int(chk.distance), cv, " (ranged)" if chk.ranged else ""]


func _target_click(c: Vector2i) -> void:
	if target_mode == "terrain":
		_terrain_click(c)
		return
	var t := _token_here(c) if state.map.in_bounds(c) else {}
	var att := state.token(selected)
	if target_mode == "ab_multi" and not pending_area.is_empty() and not att.is_empty() and state.map.in_bounds(c):
		# place the area: everyone inside is picked (click again elsewhere to move it)
		if not abl().aim_ok(att, pending_ab, _weapon_of(att), c):
			_log("[color=#%s]Out of range (%d ft).[/color]" % [C_BAD.to_html(false), abl().range_for(att, pending_ab, _weapon_of(att))])
			return
		area_aim = c
		multi_targets = abl().area_hits(att, pending_ab, pending_area, c).filter(
			func(o): return abl().valid_target(att, o, pending_ab, _weapon_of(att), true).ok or str(abl().target_kind(pending_ab)) == "multi").map(func(o): return int(o.id))
		_recompute_reach()
		_show_info()
		return
	if target_mode == "ab" or target_mode == "ab_multi":
		if t.is_empty() or att.is_empty():
			if target_mode == "ab":
				_cancel_target()
			return
		if not abl().valid_target(att, t, pending_ab, _weapon_of(att)).ok:
			return
		if target_mode == "ab_multi":
			if multi_targets.has(int(t.id)):
				multi_targets.erase(int(t.id))
			else:
				multi_targets.append(int(t.id))
			_recompute_reach()
			_show_info()
			return
		target_mode = ""
		await _execute_ability(att, pending_ab, [t], pending_x)
		return
	if t.is_empty() or att.is_empty() or int(t.id) == int(att.id):
		_cancel_target()
		return
	var kind := target_mode
	if TARGET_ACTIONS.has(kind):
		if not cmb().target_action_check(att, t, kind).ok:
			return
		target_mode = ""
		if is_client():
			net.intent({"what": "taction", "id": int(att.id), "target": int(t.id), "act": kind})
			return
		_target_action(att, t, kind)
		return
	if kind == "push":
		if cmb().distance_ft(att, t) > 5:
			return
		target_mode = ""
		if is_client():
			net.intent({"what": "push", "id": int(att.id), "target": int(t.id)})
			return
		await _push_flow(att, t)
		return
	var mt := state.mount_of(t)
	if not mt.is_empty() and has_passive(t, "mount_as_one") and not bool(mt.get("flying", false)):
		mt = {}      # Rider & Mount As One: the mount can't be picked while riding on the ground
	if not mt.is_empty() and int(mt.id) != int(att.id):
		# a mounted target: the rider or the mount (rulebook: both are valid targets)
		var pick: String = await _ask("Attack whom?", "%s is riding %s." % [t.name, mt.name],
			[{"id": "rider", "label": "%s (the rider)" % t.name}, {"id": "mount", "label": "%s (the mount)" % mt.name}])
		if pick == "mount":
			t = mt
	var chk := cmb().attack_check(att, t, kind, _weapon_of(att))
	if not chk.ok:
		_log("[color=#%s]%s[/color]" % [C_BAD.to_html(false), chk.why])
		return
	target_mode = ""
	await attack(att, t, kind)


## One full attack: ranged attacks first draw opportunity attacks from adjacent enemies, then
## accuracy and damage are rolled, the defender picks a reaction, and the result is applied.
func attack(att: Dictionary, def: Dictionary, kind: String, amods := {}) -> void:
	target_mode = ""
	if is_client():
		net.intent({"what": "attack", "id": int(att.id), "target": int(def.id), "kind": kind, "weapon": int(weapon_choice.get(int(att.id), 0))})
		return
	# the second weapon's own clip if the mini has one, else its usual attack
	mini_attack(att, def, (["attack_offhand"] if amods.get("offhand", false) else []) + attack_roles(kind, _weapon_of(att)))
	fly_shot(att, def, Projectiles.shot_for_attack(kind, _weapon_of(att)))      # (prototype: only a picture)
	if cmb().active() and cmb().is_current(att):
		_rewind_snapshot(att)
	busy = true
	var w := _weapon_of(att)
	if not amods.get("free", false) and (att.get("free_move", {}) as Dictionary).has("nimble"):
		att.erase("free_move")      # Nimble: the step comes right after the Light attack, or not at all
	var chk := cmb().attack_check(att, def, kind, w, amods)
	if chk.ok:
		amods = await _weapon_questions(att, def, kind, w, amods)
		chk = cmb().attack_check(att, def, kind, w, amods)
	var wev := {}
	if chk.ok and in_combat():
		# reactions first (rulebook: last in, first out); still valid afterwards, or cancelled and refunded
		wev = await reax().attack_window(att, def, kind, w, bool(chk.ranged))
		chk = cmb().attack_check(att, def, kind, w, amods)
		if not chk.ok or not cmb().can_act(att) or (bool(att.get("downed", false)) and kind != "rock"):
			_log("   %s's attack on %s is no longer valid (%s) — cancelled, nothing spent." % [att.name, def.name, chk.why if not chk.ok else "can't act"])
			reax().close(wev)
			busy = false
			_after_combat_change()
			return
	var props := Combat.WeaponGroups.active(w, kind, amods)
	if chk.ok and chk.ranged and in_combat() and not props.has("point_blank"):
		for eid in _adjacent_threats(att):
			await _opportunity(state.token(eid), att, "makes a ranged attack")
			if not cmb().can_act(att) or bool(att.get("downed", false)):
				_log("   %s's attack is cancelled." % att.name)
				reax().close(wev)
				busy = false
				_after_combat_change()
				return
	if str(chk.cover) == "low" and chk.ranged and props.has("high_ground") and state.height_of(att) >= state.height_of(def) + 10:
		chk.cover = "none"      # Bow High Ground: shooting down from 10 ft or more, low cover doesn't count
	var roll := cmb().roll_attack(att, kind, w, amods)
	var tr := await _attack_tricks(att, def, roll, str(chk.cover))
	if tr.get("negated", false):
		reax().close(wev)
		busy = false
		_after_combat_change()
		return
	def = tr.get("target", def)
	var rr := await _choose_reaction(att, def, roll, str(chk.cover))
	await _crit_tricks(att, def, roll, rr, str(chk.cover))
	if str(rr.reaction) in ["block", "dodge"]:
		mini_attack(def, att, [str(rr.reaction)], "")      # only minis that bring such a clip show it
	roll.hold_miss = true      # (a missed axe's damage waits for _fix_miss)
	var res := cmb().resolve(att, def, roll, str(rr.reaction), str(chk.cover), rr.extra)
	if not bool(res.get("hit", true)) and not (str(rr.reaction) in ["block", "dodge"]):
		mini_attack(def, att, ["miss"], "")                # a flinch from the blow that missed, if the mini has one
	for l in res.lines:
		_log(l)
	_poison_hit(att, def, res)
	await _after_attack_hooks(att, def, res, rr)
	res = await _fix_miss(att, def, roll, rr, res, str(chk.cover))
	reax().close(wev)
	await _past_self_repeat(att, def, kind)
	await _miss_tricks(att, def, roll, res)
	await reax().after_attack(att, def, roll, rr, res)
	var sweeps := await _group_followups(att, def, roll, res)
	busy = false
	_after_combat_change()
	await _dual_wield(att, def, kind, w)
	if sweeps:
		await _sweeping_arc(att, def, w)


# ---------------------------------------------------------------- weapon group properties
## The choices a weapon's group offers (data/weapon_groups.json). Whoever decides for the attacker is
## asked; an automatic party member never spends AP or mana, an automatic enemy does when it can.

## Before the roll: was the dagger drawn this round, does the sling overcharge, is the target armored?
func _weapon_questions(att: Dictionary, def: Dictionary, kind: String, w: Dictionary, amods: Dictionary) -> Dictionary:
	var c := cmb()
	var props := Combat.WeaponGroups.active(w, kind, amods)
	if props.is_empty() or c.is_opportunity(kind):
		return amods
	if props.has("hidden_weapon") and Combat.Hands.hidden_ready(c, att, w):
		amods = amods.duplicate()
		amods.trick = true
		amods.hidden_draw = true      # used up when the attack is really made (Combat.resolve)
		_log("   Hidden Weapon: %s drew %s this round: Trick Attack (reactions cost double RP), once per combat." % [att.name, w.name])
	if props.has("giant_killer") and kind == "heavy" and not amods.get("free", false):
		var extra := int(props.giant_killer.ap)
		var can := not c.active() or int(att.get("ap", 0)) >= int(c.attack_cost(att, kind, amods).cost_ap) + extra
		var go: bool = _auto_for(att) and can and str(att.get("side", "")) != "party"
		if not _auto_for(att) and can:
			go = await _ask_for(att, "Giant Killer", "Overcharge this Heavy attack for %d more AP: +%d damage?" % [extra, int(props.giant_killer.damage)],
				[{"id": "no", "label": "No"}, {"id": "yes", "label": "Overcharge (%d AP more)" % extra}]) == "yes"
		if go:
			amods = amods.duplicate()
			amods.extra_ap = extra
			amods.dmg_bonus = int(amods.get("dmg_bonus", 0)) + int(props.giant_killer.damage)
			_log("   Giant Killer: %s overcharges the shot (%d AP more, +%d damage)." % [att.name, extra, int(props.giant_killer.damage)])
	await _ask_armor(props, def)
	return amods


## Shearing: a stat block doesn't list armor, so the GM says it once per target and fight.
func _ask_armor(props: Dictionary, def: Dictionary) -> void:
	if not props.has("shearing") or not cmb().armor_unknown(def):
		return
	if _auto_for(def) and auto_party:
		return      # nobody at the table to ask: no bonus
	def.armor_worn = await _gm_choice("Shearing", "Is [b]%s[/b] wearing armor? Giant Scissors deal +1 damage to unarmored targets. (Kept for this fight.)" % def.name,
		[{"id": "yes", "label": "Armored"}, {"id": "no", "label": "Unarmored (+1 damage)"}])


## A question for the GM, whoever's token it is about.
func _gm_choice(title: String, body: String, options: Array) -> String:
	return await _ask(title, body, options)


## After an attack (basic, opportunity or an ability's) with a weapon: the staff's push and the light
## sword's step. True if a Sweeping Arc may follow.
func _group_followups(att: Dictionary, def: Dictionary, roll: Dictionary, res: Dictionary) -> bool:
	var c := cmb()
	var props: Dictionary = roll.get("props", {})
	if props.is_empty() or not c.can_act(att) or bool(att.get("downed", false)):
		return false
	var kind := str(roll.kind).trim_prefix("opp_")
	var hit := state.token(int(res.get("target_id", int(def.id))))      # (a guard may have taken the blow)
	if props.has("staff_push") and res.get("hit", false) and int(res.get("damage", 0)) > 0 and not hit.is_empty() and c.alive(hit) and int(att.get("mana", 0)) >= int(props.staff_push.mana):
		var cost := int(props.staff_push.mana)
		var feet := int(props.staff_push.feet)
		var push: bool = _auto_for(att) and str(att.get("side", "")) != "party"
		if not _auto_for(att):
			push = await _ask_for(att, "Magic Staff", "Spend %d Mana to push [b]%s[/b] back %d ft? (%d Mana left)" % [cost, hit.name, feet, int(att.mana)],
				[{"id": "no", "label": "No"}, {"id": "yes", "label": "Push (%d Mana)" % cost}]) == "yes"
		if push:
			_log("   Magic Staff: %s spends %d Mana." % [att.name, cost])
			for l in c.spend_mana(att, cost) + abl()._knockback(att, hit, feet):
				_log(l)
			_rebuild_tokens()
	if props.has("nimble") and str(roll.kind) == "light" and c.active() and c.is_current(att) and Combat.hostile(att, def) \
			and not c.has_cond(att, "root") and not bool(att.get("prone", false)) and not att.has("grappled_by") \
			and (not att.has("free_move") or (att.free_move as Dictionary).has("nimble")):
		att.free_move = {"feet": int(props.nimble.feet), "from": "Nimble", "nimble": int(def.id)}
		_log("   Nimble: %s may move %d ft now for free (Ability move)." % [att.name, int(props.nimble.feet)])
	return props.has("sweeping_arc") and kind == "heavy" and c.active() and not bool(att.get("arc_used", false))


## Scythe: after a Heavy attack, a Light attack on a different enemy in reach, once until its next turn.
func _sweeping_arc(att: Dictionary, def: Dictionary, w: Dictionary) -> void:
	var c := cmb()
	if not c.active() or bool(att.get("arc_used", false)) or not c.can_act(att) or bool(att.get("downed", false)):
		return
	var wi: int = (c.profile(att).weapons as Array).find(w)
	if wi < 0:
		return
	var free := {"free": true, "zero_ap": true}
	var targets: Array = state.tokens.filter(func(o): return int(o.id) != int(def.id) and Combat.hostile(att, o) and c.alive(o) and c.attack_check(att, o, "light", w, free).ok)
	if targets.is_empty():
		return
	var pick: Dictionary = targets[0]
	var ap := int(c.attack_cost(att, "light", free).cost_ap)      # (1 while Unbalanced)
	if not _auto_for(att):
		var opts := [{"id": "no", "label": "No"}]
		for o in targets:
			opts.append({"id": str(o.id), "label": "Light attack on %s" % o.name})
		var ans := await _ask_for(att, "Sweeping Arc", "%s's Heavy attack sweeps on: a Light attack on a different enemy (%d AP)?" % [att.name, ap], opts)
		if ans == "no" or ans == "":
			return
		pick = state.token(int(ans))
	att.arc_used = true
	_log("[b]%s[/b]: Sweeping Arc, a Light attack on %s (%d AP)." % [att.name, pick.name, ap])
	var keep := int(weapon_choice.get(int(att.id), 0))
	var was_busy := busy
	weapon_choice[int(att.id)] = wi
	await attack(att, pick, "light", free)
	weapon_choice[int(att.id)] = keep
	busy = was_busy


## Dual wield: after a basic Light attack with a One-Handed weapon, once on your turn, another
## Light attack with the second One-Handed weapon for 0 AP (the same target, or another in reach).
func _dual_wield(att: Dictionary, def: Dictionary, kind: String, used: Dictionary) -> void:
	var c := cmb()
	var di := c.dual_wield_index(att, used, kind)
	if di < 0 or not c.can_act(att) or bool(att.get("downed", false)):
		return
	var ws: Array = c.profile(att).weapons
	var second: Dictionary = ws[di]
	var keep := int(weapon_choice.get(int(att.id), 0))
	weapon_choice[int(att.id)] = di
	var free := {"free": true, "zero_ap": true, "offhand": true}
	var ap := int(c.attack_cost(att, "light", free).cost_ap)      # (1 while Unbalanced)
	var targets: Array = state.tokens.filter(func(o): return Combat.hostile(att, o) and c.alive(o) and c.attack_check(att, o, "light", second, free).ok)
	if targets.is_empty():
		weapon_choice[int(att.id)] = keep
		return
	var pick: Dictionary = def if targets.has(def) else targets[0]
	if not _auto_for(att):
		var opts := [{"id": "no", "label": "No"}]
		for o in targets:
			opts.append({"id": str(o.id), "label": "Light attack on %s" % o.name})
		var ans := await _ask_for(att, "Dual wield", "%s may make another Light attack with %s (%d AP)." % [att.name, second.name, ap], opts)
		if ans == "no" or ans == "":
			weapon_choice[int(att.id)] = keep
			return
		pick = state.token(int(ans))
	att.dual_used = true
	_log("[b]%s[/b] dual wields: a Light attack with %s (%d AP)." % [att.name, second.name, ap])
	await attack(att, pick, "light", free)
	weapon_choice[int(att.id)] = keep


## Enemies with `t` inside their melee threat range (for ranged-attack opportunity attacks).
func _adjacent_threats(t: Dictionary) -> Array:
	var out := []
	for e in state.tokens:
		if not Combat.hostile(e, t) or not cmb().can_act(e) or bool(e.get("downed", false)):
			continue
		var p := cmb().profile(e)
		var d := cmb().distance_ft(t, e)
		if maxi(d, 5) >= int(p.reach_min) and d <= int(p.reach):
			out.append(int(e.id))
	return out


## An opportunity attack by `att` on `def`. The attacker picks Light (0 RP), Heavy / Precise
## (1 RP) or skips it; then the defender reacts as usual.
## only_cards: the mover doesn't provoke (a sidestep, Disengage) but Unrelenting Assault still answers
## a willing move out of reach. Cards (No getting past!, Scorching Reprisal) are offered beside the
## basic attacks; Scorching Reprisal's mark makes the next basic one against that target 0 RP.
func _opportunity(att: Dictionary, def: Dictionary, why: String, only_cards := false) -> void:
	var c := cmb()
	var opts := [{"id": "skip", "label": "Let them go", "ok": true}]
	var free := c.has_cond(att, "free_opp") and int(c.conds(att).free_opp.get("source", -1)) == int(def.id)
	var weapon := {} if only_cards else c.opportunity_weapon(att, def, _weapon_of(att))
	if not weapon.is_empty():
		for k in [["opp_light", "Light (0 RP)"], ["opp_heavy", "Heavy (0 RP, Scorching Reprisal)" if free else "Heavy (1 RP)"], ["opp_precise", "Precise (0 RP, Scorching Reprisal)" if free else "Precise (1 RP)"]]:
			if free:
				att.rp = int(att.get("rp", 0)) + 1      # (checked as if the RP were there; taken back below)
			var chk := c.attack_check(att, def, k[0], weapon)
			if free:
				att.rp = int(att.get("rp", 0)) - 1
			opts.append({"id": k[0], "label": "%s · %s" % [k[1], weapon.name], "ok": chk.ok, "why": chk.why})
	var cards := reax().opportunity_cards(att, def, only_cards)
	if weapon.is_empty() and not cards.any(func(o): return o.ok):
		return
	opts.append_array(cards)
	var pick := "skip"
	if _auto_for(att):
		if weapon.is_empty():
			var co: Array = cards.filter(func(o): return o.ok)
			pick = str(co[0].id) if not co.is_empty() and c.rp_now(att) >= int(co[0].cd.rp) + 1 else "skip"
		else:
			pick = "opp_light" if opts[1].ok else "skip"
	else:
		pick = await _ask_for(att, "Attack of opportunity", "[b]%s[/b] %s next to [b]%s[/b]. Attack them?" % [def.name, why, att.name], opts)
	if pick == "skip":
		_log("   %s lets %s go." % [att.name, def.name])
		return
	if pick.begins_with("card:"):
		for o in cards:
			if str(o.id) == pick:
				await reax().card_attack(att, def, o)
		_after_combat_change()
		return
	if free and pick != "opp_light":
		att.rp = int(att.get("rp", 0)) + 1      # Scorching Reprisal: this one costs 0 RP
		c.remove_condition(att, "free_opp")
	mini_attack(att, def, attack_roles(pick, weapon))
	fly_shot(att, def, Projectiles.shot_for_attack(pick, weapon))      # (prototype: only a picture)
	await _ask_armor(Combat.WeaponGroups.active(weapon, pick), def)
	var roll := c.roll_attack(att, pick, weapon)
	roll.hold_miss = true
	var tr := await _attack_tricks(att, def, roll, "none")
	if tr.get("negated", false):
		return
	def = tr.get("target", def)
	var rr := await _choose_reaction(att, def, roll, "none")
	await _crit_tricks(att, def, roll, rr, "none")
	var res := c.resolve(att, def, roll, str(rr.reaction), "none", rr.extra)
	for l in res.lines:
		_log(l)
	if why == "moves away" and cmb().counts_mounted(att) and c.rp_now(att) >= 1 and abl().list_for(att).any(func(cd): return str(cd.id) == "blocking-move"):
		if _auto_for(att) or await _ask_for(att, "Blocking Move", "Cut off %s (1 RP)? Their movement ends; they're Challenged." % def.name, [{"id": "yes", "label": "Block their way"}, {"id": "no", "label": "No"}]) == "yes":
			att.rp = int(att.rp) - 1
			def.stop_move = true
			for l in c.add_condition(def, "challenged", 0, c.until_end_of_this(int(def.id)), int(att.id)):
				_log(l)
	_poison_hit(att, def, res)
	res = await _fix_miss(att, def, roll, rr, res, "none")
	await _miss_tricks(att, def, roll, res)
	await reax().after_attack(att, def, roll, rr, res)
	var sweeps := await _group_followups(att, def, roll, res)
	_after_combat_change()
	if sweeps:
		await _sweeping_arc(att, def, weapon)


# ---------------------------------------------------------------- dice tricks
## Who decides a dice trick: automatic party members keep their resources (the player chooses);
## automatic enemies use one when it helps their side.

func _trick_label(o: Dictionary) -> String:
	if o.has("foretold"):
		return "%s: Foretell (use the stored %d)" % [o.user.name, int(o.value)]
	if o.get("keep_combo", false):
		return "%s: %s (%s): this miss doesn't lower Full Combo" % [o.user.name, o.ab.name, _cost_text(o.ab)]
	return "%s: %s (%s)" % [o.user.name, o.ab.name, _cost_text(o.ab)]


## Ask the trick's user (one prompt per user) which of their offered tricks to use, if any.
func _pick_trick(opts: Array, title: String, body: String) -> Dictionary:
	var by_user := {}
	for o in opts:
		var k := int(o.user.id)
		if not by_user.has(k):
			by_user[k] = []
		by_user[k].append(o)
	for k in by_user:
		var mine: Array = by_user[k]
		var u: Dictionary = mine[0].user
		if _auto_for(u):
			if not auto_spends(u):
				continue
			return mine[0]
		var buttons := [{"id": "-1", "label": "No"}]
		for i in mine.size():
			buttons.append({"id": str(i), "label": _trick_label(mine[i])})
		var pick := int(await _ask_for(u, title, body, buttons))
		if pick >= 0:
			return mine[pick]
	return {}


func _pay_trick(o: Dictionary) -> void:
	if o.has("foretold"):
		o.user.erase("foretell")
		return
	for l in abl().pay(o.user, o.ab, {}):
		_log(l)
	if o.ab.id == "channel-eidolon--draw-luck":
		# Attack and check reactions bypass the regular ability animation.
		mini_attack(o.user, o.user, ability_roles(o.ab, false, false, false, false, {}), "")


## Foretell dice held by `roller` or an ally: offered as a replacement for a d20 roll.
func _foretell_options(roller: Dictionary, better: Callable) -> Array:
	var out := []
	for u in state.tokens:
		if u.has("foretell") and cmb().alive(u) and not Combat.hostile(u, roller) and better.call(int(u.foretell)):
			out.append({"user": u, "foretold": true, "value": int(u.foretell), "do": "foretell", "subj": roller})
	return out


## Tricks on an attack roll before the defender reacts: Luck Surge (reroll), Gate of Fate (a 1
## becomes a 20), Draw Luck (your roll a 20 / an attack on you a 1), Foretell, Countershot (shoot the
## shot down), Redirected Force (turn it back on the attacker). Returns {negated} / {target}.
func _attack_tricks(att: Dictionary, def: Dictionary, roll: Dictionary, cover: String) -> Dictionary:
	var c := cmb()
	var a := abl()
	var out := {}
	if not c.active():
		return out
	var hits: bool = c.preview(att, def, roll, "none", cover).hit
	var ranged: bool = c.distance_ft(att, def) > 5
	var opts := []
	for o in a.trick_options("attack", att, def):
		var friend := not Combat.hostile(o.user, att)
		match o.do:
			"reroll":
				if not roll.get("rerolled", false) and ((friend and not hits) or (not friend and hits)):
					opts.append(o)
			"nat1_to_20":
				if int(roll.d20) == 1:
					opts.append(o)
			"to20":
				if int(o.user.id) == int(att.id) and int(roll.d20) < 20:
					opts.append(o)
			"to1":
				if int(o.user.id) == int(def.id) and hits:
					opts.append(o)
			"countershot":
				if int(o.user.id) == int(def.id) and hits and ranged:
					opts.append(o)
			"curse":
				if int(o.user.id) == int(def.id) and int(roll.d20) == 1:
					opts.append(o)      # Devil's Curse: the attacker rolled a 1
			"redirect_ally":
				if int(o.user.id) == int(def.id):
					opts.append(o)      # Schadenfreude
	if not hits:
		opts.append_array(_foretell_options(att, func(v): return v > int(roll.d20)))
	if opts.is_empty():
		return out
	var o: Dictionary = await _pick_trick(opts, "Dice trick", "[b]%s[/b] attacks [b]%s[/b]: d20 [%d] %+d = [b]%d[/b] (%s). Use a reaction on the roll?" % [
		att.name, def.name, roll.d20, roll.acc_bonus, roll.accuracy, "hits" if hits else "misses"])
	if o.is_empty():
		return out
	_pay_trick(o)
	var nm := "Foretell" if o.has("foretold") else str(o.ab.name)
	match str(o.do):
		"reroll":
			var old := int(roll.d20)
			c.set_attack_d20(roll, c.dice.d20(), true)
			_log("   %s (%s): %s rerolls d20 [%d] → [b]%d[/b], accuracy %d." % [nm, o.user.name, att.name, old, roll.d20, roll.accuracy])
		"nat1_to_20", "to20":
			c.set_attack_d20(roll, 20)
			_log("   %s (%s): the roll becomes a natural 20 (accuracy %d)." % [nm, o.user.name, roll.accuracy])
		"to1":
			c.set_attack_d20(roll, 1)
			_log("   %s (%s): the attack's roll becomes a 1 (accuracy %d)." % [nm, o.user.name, roll.accuracy])
		"foretell":
			c.set_attack_d20(roll, int(o.value))
			_log("   Foretell (%s): %s's d20 becomes the foretold [b]%d[/b] (accuracy %d)." % [o.user.name, att.name, roll.d20, roll.accuracy])
		"curse":
			_log("   Devil's Curse: %s takes their own attack's damage (%d), no defence." % [att.name, int(roll.damage)])
			for l in c.apply_damage(att, int(roll.damage)):
				_log(l)
		"redirect_ally":
			var reach_ := maxi(5, int(c.profile(att).reach)) if not bool(roll.get("ranged", false)) else 999
			var cands: Array = state.tokens.filter(func(x): return int(x.id) != int(def.id) and not Combat.hostile(x, def) and c.alive(x) and c.distance_ft(att, x) <= reach_)
			if not cands.is_empty():
				var nt: Dictionary = cands[0]
				if cands.size() > 1 and not _auto_for(def):
					var nid := int(await _ask_for(def, "Schadenfreude", "Redirect the attack to:", cands.map(func(x): return {"id": str(x.id), "label": str(x.name)})))
					nt = state.token(nid)
				out.target = nt
				_log("   Schadenfreude: %s sends the attack at %s." % [def.name, nt.name])
		"countershot":
			var r2 := c.roll_attack(o.user, "precise", _weapon_of(o.user), {"free": true})
			var ok := int(r2.accuracy) >= int(roll.accuracy)
			_log("   %s: %s shoots at the incoming attack — d20 [%d] %+d = [b]%d[/b] vs %d: %s" % [nm, o.user.name, r2.d20, r2.acc_bonus, r2.accuracy, roll.accuracy,
				"[color=#2f6b2a]shot down, the attack is negated[/color]" if ok else "[color=#9c2a1c]missed[/color]"])
			if ok:
				out.negated = true
	return out


## After a miss: Rapid Correction (your ranged Light attack becomes Precise: + Focus accuracy) and
## Offbeat Recovery (an ally's missed basic attack gains Lock On, minimum damage; a Dodge becomes a
## free Block). The attack is resolved again; returns the new result.
func _fix_miss(att: Dictionary, def: Dictionary, roll: Dictionary, rr: Dictionary, res: Dictionary, cover: String) -> Dictionary:
	var out := await _save_miss(att, def, roll, rr, res, cover)
	for l in cmb().land_miss(att, out):      # still a miss: Wild Swing's damage
		_log(l)
	return out


func _save_miss(att: Dictionary, def: Dictionary, roll: Dictionary, rr: Dictionary, res: Dictionary, cover: String) -> Dictionary:
	var c := cmb()
	if res.get("hit", true) or not c.active() or not c.alive(def):
		return res
	var opts := []
	for o in abl().trick_options("miss", att, def):
		if str(o.do) == "precise" and int(o.user.id) == int(att.id) and bool(roll.get("ranged", false)) and str(roll.kind).ends_with("light") \
				and c.preview(att, def, roll.merged({"accuracy": int(roll.accuracy) + int(c.profile(att).focus),
					"kind": "opp_precise" if c.is_opportunity(str(roll.kind)) else "precise"}, true), str(rr.reaction), cover, rr.extra).hit:
			opts.append(o)      # (only if the Focus it adds makes it hit, as for Offbeat below: fix 2026-12-13)
		elif str(o.do) == "offbeat" and int(o.user.id) != int(att.id) and not Combat.hostile(o.user, att) and str(roll.get("name", "")) == "" \
				and c.preview(att, def, roll.merged({"lock_on": true}, true), str(rr.reaction), cover, rr.extra).hit:
			opts.append(o)      # (only if ignoring the Dodge bonus makes it hit: after any other miss the RP would buy nothing)
		elif str(o.do) == "offbeat" and int(o.user.id) != int(att.id) and str(o.user.get("side", "")) == str(att.get("side", "")) \
				and str(roll.get("name", "")) != "" and not c.miss_sensitive_songs(o.user).is_empty():
			# its second use (0.13.3): "Can be used when an ally misses an ability to make it not count as a
			# miss for your Secret Art: Full Combo (but the attack does not actually gain Lock On)"
			opts.append(o.merged({"keep_combo": true}))
	if opts.is_empty():
		return res
	var o: Dictionary = await _pick_trick(opts, "Missed", "[b]%s[/b]'s attack missed [b]%s[/b]. Save it?" % [att.name, def.name])
	if o.is_empty():
		return res
	_pay_trick(o)
	if o.get("keep_combo", false):
		var kept: Array = res.get("combo_kept", [])
		kept.append(int(o.user.id))
		res.combo_kept = kept      # still a miss, but not for this singer's Full Combo (Combat.ally_missed)
		_log("   Offbeat Recovery (%s): %s's miss doesn't count against %s (no Lock On)." % [o.user.name, att.name,
			", ".join(c.miss_sensitive_songs(o.user).map(func(e): return str(e.get("name", "the song"))))])
		return res
	var reaction := str(rr.reaction)
	if str(o.do) == "precise":
		roll.accuracy = int(roll.accuracy) + int(c.profile(att).focus)
		roll.kind = "opp_precise" if c.is_opportunity(str(roll.kind)) else "precise"
		_log("   Rapid Correction: %s's shot becomes Precise (accuracy %d)." % [att.name, roll.accuracy])
	else:
		roll.lock_on = true
		roll.full_pierce = false
		roll.block_crush = false
		roll.damage = Dice.min_expr(str(roll.expr)) + int(roll.get("dmg_bonus", 0))
		if reaction == "dodge":
			reaction = "block"
		_log("   Offbeat Recovery (%s): %s's attack gains Lock On (minimum damage)." % [o.user.name, att.name])
	if int(rr.extra.get("after_no_damage", 0)) > 0:
		c.remove_condition(att, "mandate")      # (Unmoving Mountain: the miss that gave it is being resolved again)
	roll.again = true      # the same attack: nobody pays twice, and the log carries on
	var res2 := c.resolve(att, def, roll, reaction, cover, rr.extra)
	roll.erase("again")
	for l in res2.lines:
		_log(l)
	return res2


## Redirected Force: a melee attack missed you in the Serene Water stance — send it back at the
## attacker with the same roll (they may react as normal).
func _miss_tricks(att: Dictionary, def: Dictionary, roll: Dictionary, res: Dictionary) -> void:
	var c := cmb()
	if not c.active() or res.hit or c.distance_ft(att, def) > 5 or int(att.id) == int(def.id) or not c.alive(att):
		return
	var opts: Array = abl().trick_options("miss", def).filter(func(o): return str(o.do) == "counter")
	if opts.is_empty():
		return
	var o: Dictionary = await _pick_trick(opts, "Counter", "[b]%s[/b]'s attack missed [b]%s[/b]. Redirect it back with the same roll?" % [att.name, def.name])
	if o.is_empty():
		return
	_pay_trick(o)
	_log("   %s: %s turns the attack back on %s (same roll)." % [o.ab.name, def.name, att.name])
	roll = roll.duplicate()
	for k in ["props", "hold_miss", "crit_extra"]:
		roll.erase(k)      # (the weapon's own group property stays with its wielder)
	var rr := await _choose_reaction(def, att, roll, "none")
	var res2 := c.resolve(def, att, roll, str(rr.reaction), "none", rr.extra)
	for l in res2.lines:
		_log(l)


## Artery Cut and the like: after the defender reacts, the attacker may turn a hit into a critical.
func _crit_tricks(att: Dictionary, def: Dictionary, roll: Dictionary, rr: Dictionary, cover: String) -> void:
	var c := cmb()
	if not c.active():
		return
	var pv: Dictionary = c.preview(att, def, roll, str(rr.reaction), cover, rr.extra)
	if not pv.hit or pv.crit or str(rr.reaction) == "block":
		return
	var opts: Array = abl().trick_options("hit", att, def).filter(func(o): return str(o.do) == "crit" \
		and (not o.ts.get("light_only", false) or (str(roll.kind).ends_with("light") and str(rr.reaction) == "none" and not _weapon_of(att).get("two_handed", false))))
	if opts.is_empty():
		return
	var o: Dictionary = await _pick_trick(opts, "Dice trick", "[b]%s[/b] hits [b]%s[/b] (%d damage). Make it a critical hit?" % [att.name, def.name, pv.damage])
	if o.is_empty():
		return
	_pay_trick(o)
	roll.force_crit = true
	_log("   %s: %s goes for a vital spot — a critical hit." % [o.ab.name, att.name])


## A save with the tricks around it: Cut Away (a Precise attack against the Potency instead), then
## the 2d10 save, then Empty Body / Luck Surge rerolls of the result.
func _save_with_tricks(src: Dictionary, tgt: Dictionary, pot: int) -> Dictionary:
	var c := cmb()
	var a := abl()
	var pre: Array = a.trick_options("save", tgt).filter(func(o): return str(o.do) == "precise_vs_potency")
	if not pre.is_empty():
		var o: Dictionary = await _pick_trick(pre, "Save", "[b]%s[/b] must save vs Potency %d. Make a Precise attack against it instead?" % [tgt.name, pot])
		if not o.is_empty():
			_pay_trick(o)
			var r := c.roll_attack(tgt, "precise", _weapon_of(tgt), {"free": true})
			var ok := int(r.accuracy) > pot
			_log("   %s: %s's Precise attack d20 [%d] %+d = [b]%d[/b] vs Potency %d — %s" % [o.ab.name, tgt.name, r.d20, r.acc_bonus, r.accuracy, pot,
				"[color=#2f6b2a]passes[/color]" if ok else "[color=#9c2a1c]fails[/color]"])
			return {"success": ok, "potency": pot, "total": int(r.accuracy)}
	var s := c.save_roll(tgt, pot)
	_log(s.text)
	var rerolled := false
	while true:
		var opts := []
		for o in a.trick_options("save", tgt):
			var friend := not Combat.hostile(o.user, tgt)
			if str(o.do) == "reroll_fail" and not s.success:
				opts.append(o)
			elif str(o.do) == "reroll" and not rerolled and ((friend and not s.success) or (not friend and s.success)):
				opts.append(o)
		if opts.is_empty():
			break
		var o: Dictionary = await _pick_trick(opts, "Save", "[b]%s[/b] %s the save (%d vs Potency %d). Reroll it?" % [tgt.name, "passes" if s.success else "fails", int(s.total), pot])
		if o.is_empty():
			break
		_pay_trick(o)
		rerolled = true
		s = c.save_roll(tgt, pot)
		_log("   %s (%s): rerolled —" % [o.ab.name, o.user.name])
		_log(s.text)
		if str(o.do) == "reroll_fail":
			break
	return s


func _auto_for(t: Dictionary) -> bool:
	return auto_party or (auto_enemies and t.side != "party")


## An automatic token that spends its own mana / RP on optional extras (tricks, reaction
## abilities): enemies do; automatic party members keep theirs for the player - except in the
## balance runner (sim_fast), where both duellists play to win.
func auto_spends(t: Dictionary) -> bool:
	return str(t.get("side", "")) != "party" or sim_fast


## The defender's choice after seeing the accuracy and damage rolls.
func _choose_reaction(att: Dictionary, def: Dictionary, roll: Dictionary, cover: String) -> Dictionary:
	var c := cmb()
	if bool(def.get("downed", false)) or def.has("grappled_by"):
		return {"reaction": "none", "extra": {}}   # (an attack on a grappled target hits the grappler: no defence)
	var extra := await _reaction_abilities(att, def, roll, cover)
	if extra.get("auto_miss", false):
		return {"reaction": "none", "extra": extra}
	if str(extra.get("free_reaction", "")) != "":
		return {"reaction": str(extra.free_reaction), "extra": extra}   # the reaction ability's own Dodge / Block
	if str(extra.get("cover_bonus", "")) != "":
		var order := ["none", "low", "high", "full"]
		if order.find(str(extra.cover_bonus)) > order.find(cover):
			cover = str(extra.cover_bonus)
	c.roll_crit_die(att, def, roll, "none", cover, extra)
	var opts := c.reactions_for(def, roll)
	var prev := {}
	for o in opts:
		prev[o.id] = c.preview(att, def, roll, o.id, cover, extra)
	if _auto_for(def):
		return {"reaction": _auto_reaction(def, opts, prev), "extra": extra}
	var aname: String = Combat.ATTACK_NAMES.get(roll.kind, roll.kind)
	if str(roll.get("name", "")) != "":
		aname = "%s (%s)" % [roll.name, aname]
	var lines := ["[b]%s[/b] attacks [b]%s[/b] with %s%s." % [att.name, def.name, aname,
		"  [color=#8a5a1e]Trick Attack: reactions cost double RP[/color]" if c.tricked(def, roll) else ""],
		"Accuracy: d20 [%d] %+d = [b]%d[/b]%s" % [roll.d20, roll.acc_bonus, roll.accuracy, "  [color=#8a5a1e]natural 20![/color]" if int(roll.d20) == 20 and not roll.get("sure_hit", false) else ("  [color=#8a5a1e]Sure Hit: always hits, no accuracy roll (so no critical)[/color]" if roll.get("sure_hit", false) else "")],
		"Damage: %s %s = [b]%d[/b]" % [roll.expr, str(roll.dice), roll.damage]]
	if roll.has("crit_extra"):
		lines.append("%s: a critical adds %s = [b]%d[/b], even if it is Blocked." % [roll.crit_extra.name, roll.crit_extra.expr, int(roll.crit_extra.total)])
	if cover != "none":
		lines.append("%s has %s cover." % [def.name, cover])
	var buttons := []
	var names := {"none": "Take it", "dodge": "Dodge", "block": "Block"}
	for o in opts:
		var pv: Dictionary = prev[o.id]
		var outcome := "miss" if not pv.hit else ("%d damage%s" % [pv.damage, " (crit)" if pv.crit else ""])
		if int(pv.miss_damage) > 0:
			outcome = "miss, %d damage (Wild Swing)" % int(pv.miss_damage)
		elif not (pv.group_notes as Array).is_empty():
			outcome += " (%s)" % ", ".join(pv.group_notes)
		var cost := "" if o.id == "none" else (" (%d RP)" % o.rp)
		buttons.append({"id": o.id, "label": "%s%s → %s" % [names[o.id], cost, outcome], "ok": o.ok, "why": o.why})
	if int(extra.get("shield", 0)) > 0:
		lines.append("Shield: blocks %d damage." % int(extra.shield))
	lines.append("%s has %d RP. Choose a reaction:" % [def.name, c.rp_now(def)])
	return {"reaction": await _ask_for(def, "%s is attacked" % def.name, "\n".join(lines), buttons), "extra": extra}


## Simple enemy logic: Dodge if that makes it miss, else Block if it saves a lot, else nothing.
func _auto_reaction(def: Dictionary, opts: Array, prev: Dictionary) -> String:
	var ok := {}
	for o in opts:
		ok[o.id] = o.ok
	var none: Dictionary = prev.none
	if not none.hit:
		return "none"
	if ok.get("dodge", false) and not prev.dodge.hit:
		return "dodge"
	if ok.get("block", false) and int(none.damage) - int(prev.block.damage) >= 5:
		return "block"
	return "none"


func _ask_push_resist(t: Dictionary) -> bool:
	if cmb().rp_now(t) < 1 or bool(t.get("downed", false)):
		return false
	if _auto_for(t):
		return cmb().rp_now(t) >= 2
	var r := await _ask_for(t, "Push", "[b]%s[/b] is being pushed 5 ft. Spend 1 RP to hold your ground? (%d RP left)" % [t.name, cmb().rp_now(t)],
		[{"id": "resist", "label": "Resist (1 RP)", "ok": true}, {"id": "no", "label": "Get pushed", "ok": true}])
	return r == "resist"


# ---------------------------------------------------------------- modal prompt

func _open_modal(title: String) -> VBoxContainer:
	_close_modal()
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.45)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	ui.get_child(0).add_child(shade)
	modal = shade
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.add_child(center)
	var p := _panel(center)
	p.custom_minimum_size = Vector2(560, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	p.add_child(v)
	v.add_child(_heading(title))
	return v


func _close_modal() -> void:
	if modal:
		modal.queue_free()
		modal = null
		get_viewport().gui_release_focus()


## Show a question with buttons and wait for the answer. options: [{id, label, ok, why}].
func _ask(title: String, body: String, options: Array) -> String:
	var v := _open_modal(title)
	v.add_child(_rich(body))
	var first: Button = null
	for o in options:
		var b := _button(str(o.label), func(): choice_made.emit(str(o.id)))
		b.disabled = not bool(o.get("ok", true))
		if b.disabled and str(o.get("why", "")) != "":
			b.text += "  — " + str(o.why)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		v.add_child(b)
		if first == null and not b.disabled:
			first = b
	if pad_active:
		v.add_child(_rich("[color=#%s]D-pad to choose, A to confirm.[/color]" % C_DIM.to_html(false)))
	if first:
		first.grab_focus.call_deferred()
	var id: String = await choice_made
	_close_modal()
	return id


# ---------------------------------------------------------------- movement in combat

## Walk a path square by square; leaving an enemy's reach gives it an opportunity attack first.
## Returns the cell the token actually ended on.
## Leaving an enemy's melee reach also offers Unrelenting Assault (even on a sidestep or after
## Disengage) and, once the walk is over, Can't Escape Death.
func _walk_path(t: Dictionary, path: Array[Vector2i], sidestep := false) -> Vector2i:
	var node: Node3D = token_nodes[int(t.id)]
	var n := BattleMap.size_cells(t.size)
	var at := path[0]
	var left := []
	for i in range(1, path.size()):
		var nxt := path[i]
		var stop := false
		if in_combat():
			var opp: Array = [] if sidestep else cmb().opportunity_attackers(t, at, nxt)
			for eid in _reach_leavers(t, at, nxt):
				if not left.has(eid):
					left.append(eid)
				if not opp.has(eid):
					t.cell = [at.x, at.y]
					await _opportunity(state.token(eid), t, "moves away", true)      # Unrelenting Assault only
			for eid in opp:
				t.cell = [at.x, at.y]
				await _opportunity(state.token(eid), t, "moves away")
				if not cmb().can_act(t) or bool(t.get("downed", false)):
					stop = true
					break
			if not cmb().can_act(t) or bool(t.get("downed", false)):
				stop = true
		if t.has("stop_move"):
			t.erase("stop_move")      # a snare / Blocking Move ends the movement
			stop = true
		if stop:
			break
		var tw := create_tween()
		tw.tween_property(node, "position", Vector3(nxt.x + n * 0.5, _stand_y(nxt, n), nxt.y + n * 0.5), 0.12)
		await tw.finished
		at = nxt
	t.cell = [at.x, at.y]
	if not left.is_empty():
		await reax().after_left(t, left)
	return at


## Enemies (able to act) whose melee reach `t` leaves stepping from `from` to `to`, whatever the
## kind of move (for the cards that answer that: Unrelenting Assault, Can't Escape Death).
func _reach_leavers(t: Dictionary, from: Vector2i, to: Vector2i) -> Array:
	var out := []
	var c := cmb()
	for e in state.tokens:
		if int(e.id) == int(t.id) or not Combat.hostile(e, t) or not c.can_act(e) or bool(e.get("downed", false)):
			continue
		var r := int(c.profile(e).reach)
		if c.distance_ft(t, e, from) <= r and c.distance_ft(t, e, to) > r:
			out.append(int(e.id))
	return out


# ================================================================ abilities (step 6)

var abil: Abilities
var rx_: TableReactions         # reaction windows (ui/table/reactions.gd)
var area_aim := Vector2i(-1, -1)    # where the pending ability's area template was placed
var exec_area := {}             # {area, aim} for the next _execute_ability (targets that leave it are dropped)
var pending_ab := {}            # ability waiting for a target
var pending_x := 0
var multi_targets: Array = []   # ids picked for a multi-target ability
var pending_area := {}          # the ability's area template (from its text), {} = pick by hand
const C_AREA := Color(1.0, 0.45, 0.05, 0.55)
var gm_move := false            # place tokens freely (no AP, no opportunity attacks)
var show_passives := {}         # token id -> bool


func abl() -> Abilities:
	if abil == null or abil.c != cmb():
		abil = Abilities.new(cmb())
	return abil


func reax() -> TableReactions:
	if rx_ == null:
		rx_ = TableReactions.new(self)
	return rx_


func _cost_text(ab: Dictionary) -> String:
	var parts := []
	for k in ["mana", "ap", "rp"]:
		if ab["has_" + k]:
			var v: String = "X" if ab["x_" + k] else str(int(ab[k]))
			parts.append("%s %s" % [v, "mana" if k == "mana" else k.to_upper()])
	return " · ".join(parts)


func _card_bb(ab: Dictionary) -> String:
	var bits := ["[b]%s[/b]" % ab.name]
	var meta := []
	if _cost_text(ab) != "":
		meta.append(_cost_text(ab))
	if not (ab.keywords as Array).is_empty():
		meta.append(", ".join(ab.keywords))
	if str(ab.range_text) != "":
		meta.append("Range: %s" % ab.range_text)
	if not meta.is_empty():
		bits.append("[color=#%s]%s[/color]" % [C_DIM.to_html(false), "   ".join(meta)])
	if not str(ab.requirement).strip_edges() in ["", "-", "None"]:
		bits.append("[color=#%s]Requirement: %s[/color]" % [Color("e6b450").to_html(false), ab.requirement])
	bits.append(str(ab.text))
	var sp := abl().spec(ab)
	if sp.is_empty() and ab.kind != "passive":
		bits.append("[color=#%s]Not automated: costs and limits are checked, you resolve the effect (condition tool, GM move).[/color]" % C_DIM.to_html(false))
	elif sp.has("note"):
		bits.append("[color=#%s]%s[/color]" % [C_DIM.to_html(false), sp.note])
	return "\n".join(bits)


func _show_card(ab: Dictionary) -> void:
	var v := _open_modal(str(ab.name))
	v.add_child(_rich(_card_bb(ab)))
	var b := _button("Close", _close_modal)
	v.add_child(b)
	b.grab_focus.call_deferred()


## The Abilities section of a token's side panel.
## The consumables on a character's sheet the table can use (potions, elixirs, flasks, poisons).
func _item_cards(t: Dictionary) -> Array:
	var out := []
	var ch: Character = characters.get(int(t.id))
	if ch == null:
		return out
	# PRIVATE BUILD (inventory): one card per group of copies (plain ones keep the old card id); a
	# crafted copy carries its own mods, a flask its fixed element; packed items wait until taken out.
	var fight := cmb().active()
	for g in Inventory.groups(ch):
		var id := str(g.item)
		if not Abilities.item_table().has(id):
			continue
		var rec: Dictionary = g.rec
		if fight and str(rec.get("in", "")) == "pack":
			continue
		var cd := Abilities.item_card(rd.find("items", "itemId", id))
		cd.count = int(g.n)
		cd.item_id = id
		if str(g.uid) != "":
			cd.copy = str(g.uid)
			cd.id = "item:%s#%s" % [id, g.uid]
			var mods := Inventory.mods_of(ch, rec)
			if not mods.is_empty():
				cd.name = "%s (%s)" % [cd.name, ", ".join(mods)]
			if str(rec.get("element", "")) != "" and (cd.item_spec as Dictionary).has("element"):
				cd.item_spec = (cd.item_spec as Dictionary).duplicate(true)
				cd.item_spec.element.from = [str(rec.element)]
				cd.name = "%s [%s]" % [cd.name, str(rec.element).capitalize()]
		out.append(cd)
	return out


## Talismans (Create Talisman): a Spell inscribed on paper, used later for its AP and mana, used up.
func _talisman_list(t: Dictionary) -> void:
	var ch: Character = characters.get(int(t.id))
	if ch == null:
		return
	var can_make := abl().list_for(t).any(func(cd): return str(cd.id) == "create-talisman")
	if ch.talismans.is_empty() and not can_make:
		return
	info_box.add_child(_heading("Talismans"))
	for i in ch.talismans.size():
		var e: Dictionary = rd.find("abilities", "trueAbilityId", str(ch.talismans[i]))
		if e.is_empty():
			continue
		var cd := Abilities.card(e)
		cd.talisman = i
		var b := _button("Talisman: %s  (%s)" % [cd.name, _cost_text(cd) if _cost_text(cd) != "" else "free"], _use_ability.bind(int(t.id), cd))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var chk := abl().check(t, cd)
		b.disabled = not chk.ok and not (abl().has_kw(cd, "Secret Art") and str(chk.why).begins_with("one Secret"))
		b.tooltip_text = str(cd.text)
		info_box.add_child(_fit(b))
	if can_make and not in_combat():
		info_box.add_child(_button("Inscribe a talisman (1 IP)…", func(): _inscribe_talisman(t)))


func _inscribe_talisman(t: Dictionary) -> void:
	var ch: Character = characters.get(int(t.id))
	if ch == null or ch.ip < 1:
		_log("[color=#%s]Create Talisman needs 1 interlude point.[/color]" % C_BAD.to_html(false))
		return
	var spells := abl().list_for(t).filter(func(cd): return abl().has_kw(cd, "Spell"))
	if spells.is_empty():
		_log("[color=#%s]%s knows no Spell to inscribe.[/color]" % [C_BAD.to_html(false), t.name])
		return
	var id := await _ask_for(t, "Create Talisman", "Inscribe which Spell?", spells.map(func(o): return {"id": str(o.id), "label": str(o.name)}))
	var sheet := sheet_of(t).duplicate(true)
	var tl: Array = sheet.get("talismans", [])
	tl.append(id)
	sheet.talismans = tl
	store_sheet(t, sheet)
	adjust_character(t, 0, -1, 0, {})
	_log("[b]%s[/b] inscribes a talisman: %s (1 IP)." % [t.name, rd.find("abilities", "trueAbilityId", id).get("name", id)])
	_show_info()


func _item_list(t: Dictionary) -> void:
	_talisman_list(t)
	for o in state.tokens:
		var pt: Dictionary = o.get("prepared_talisman", {})
		if not pt.is_empty() and int(pt.owner) == int(t.id):
			info_box.add_child(_button("Trigger the talisman on %s (0 RP)" % o.name, func():
				var tc := Abilities.card(rd.find("abilities", "trueAbilityId", str(pt.id)))
				tc.ap = 0
				tc.mana = 0
				tc.rp = 0
				tc.kind = "reaction"
				o.erase("prepared_talisman")
				_execute_ability(t, tc, [o], 1)))
	var items := _item_cards(t)
	if items.is_empty():
		return
	info_box.add_child(_heading("Items"))
	for cd in items:
		var chk := abl().check(t, cd)
		var b := _button("%s ×%d  (%s)" % [cd.name, int(cd.count), _cost_text(cd) if _cost_text(cd) != "" else "free"], _use_ability.bind(int(t.id), cd))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.disabled = not chk.ok
		b.tooltip_text = (str(chk.why) + "\n\n" if not chk.ok else "") + str(cd.text)
		var pic := ItemArt.texture(str(cd.get("item_id", "")))
		if pic:
			b.icon = pic
			b.expand_icon = false
			b.add_theme_constant_override("icon_max_width", 32)
		info_box.add_child(_fit(b))


func _ability_list(t: Dictionary) -> void:
	if not can_control(t):
		return
	var a := abl()
	var cards := a.list_for(t)
	_item_list(t)
	var class_features := a.key_cards_for(t)
	if not class_features.is_empty():
		info_box.add_child(_heading("Class features"))
		for key in class_features:
			var view := _button(key.name, _show_card.bind(key))
			view.alignment = HORIZONTAL_ALIGNMENT_LEFT
			view.tooltip_text = key.text
			info_box.add_child(_fit(view))
	if cards.is_empty():
		return
	if in_combat() and cards.any(func(cd): return str(cd.kind) == "reaction"):
		# when the table asks this character to react (rulebook Reactions; ui/table/reactions.gd)
		var rrow := HBoxContainer.new()
		info_box.add_child(rrow)
		var rl := Label.new()
		rl.text = "Ask for reactions:"
		rrow.add_child(rl)
		var ro := OptionButton.new()
		var keys := TableReactions.PREFS.keys()
		for k in keys:
			ro.add_item(str(TableReactions.PREFS[k]))
		ro.selected = keys.find(TableReactions.pref(t))
		ro.tooltip_text = "When a card fits: the table asks when one of this character's reaction cards answers what's happening (an attack on them or an ally, an enemy's move...).
At every enemy action: also any other usable reaction, every time an enemy acts.
Never: no questions; reaction cards stay usable from this panel."
		ro.item_selected.connect(func(i: int):
			if is_client():
				net.intent({"what": "react_pref", "id": int(t.id), "pref": str(keys[i])})
			t.react_pref = str(keys[i]))
		rrow.add_child(_fit(ro))
	var usable := cards.filter(func(cd): return not (cd.kind in ["passive", "interlude"]) or a.spec(cd).has("as_action"))
	var other := cards.filter(func(cd): return cd.kind in ["passive", "interlude"] and not a.spec(cd).has("as_action"))
	info_box.add_child(_heading("Abilities"))
	for ab in usable:
		var row := HBoxContainer.new()
		info_box.add_child(row)
		var chk := a.check(t, ab, {"x": 1} if (ab.x_ap or ab.x_mana or ab.x_rp) else {})
		var auto := "  ✦" if a.automated(ab) else ""
		var b := _button("%s%s  (%s)" % [ab.name, auto, _cost_text(ab) if _cost_text(ab) != "" else "free"], _use_ability.bind(int(t.id), ab))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.disabled = not chk.ok
		b.tooltip_text = (str(chk.why) + "\n\n" if not chk.ok else "") + str(ab.text)
		var rsp := a.spec(ab)
		if rsp.has("trick"):
			b.disabled = true      # reactions on rolls / attacks: the table offers them when they apply
			b.tooltip_text = "Offered automatically when it applies.\n\n" + str(ab.text)
		row.add_child(_fit(b))
		var q := _button("?", _show_card.bind(ab))
		q.tooltip_text = "Show the card"
		row.add_child(q)
	if not other.is_empty():
		var open: bool = show_passives.get(int(t.id), true)
		info_box.add_child(_button(("Hide" if open else "Show") + " passive / interlude abilities (%d)" % other.size(), func():
			show_passives[int(t.id)] = not open
			_show_info()))
		if open:
			for ab in other:
				var b2 := _button("%s  [%s]" % [ab.name, ab.kind], _show_card.bind(ab))
				b2.alignment = HORIZONTAL_ALIGNMENT_LEFT
				info_box.add_child(_fit(b2))
	info_box.add_child(_rich("[color=#%s]✦ = effect automated. Others: costs and limits checked, you resolve the text.[/color]" % C_DIM.to_html(false)))


func _ask_x(t: Dictionary, ab: Dictionary) -> int:
	var what := "mana" if ab.x_mana else ("AP" if ab.x_ap else "RP")
	var have := int(t.get("mana", 0)) if ab.x_mana else (int(t.get("ap", 0)) if ab.x_ap else cmb().rp_now(t))
	if not in_combat() and not ab.x_mana:
		have = 6
	var opts := [{"id": "0", "label": "Cancel"}]
	for i in range(1, mini(have, 8) + 1):
		opts.append({"id": str(i), "label": "X = %d (%d %s)" % [i, i, what]})
	if have <= 0:
		_log("[color=#%s]%s has no %s for %s.[/color]" % [C_BAD.to_html(false), t.name, what, ab.name])
		return 0
	return int(await _ask_for(t, str(ab.name), "Choose X for [b]%s[/b]:\n%s" % [ab.name, ab.text], opts))


func _use_ability(id: int, ab: Dictionary) -> void:
	if busy:
		return
	var t := state.token(id)
	var a := abl()
	if selected != id:
		_select(id)
	var x := 0
	if ab.x_ap or ab.x_mana or ab.x_rp:
		x = await _ask_x(t, ab)
		if x <= 0:
			return
	var chk := a.check(t, ab, {"x": x})
	if not chk.ok:
		_log("[color=#%s]%s: %s[/color]" % [C_BAD.to_html(false), ab.name, chk.why])
		return
	match a.target_kind(ab):
		"self", "none":
			await _execute_ability(t, ab, [t], x)
		"enemies_in_range", "allies_in_range":
			var tg: Array = a.area_targets(t, ab, _weapon_of(t))
			var mt := int(a.spec(ab).get("max_targets", 0))
			if mt > 0 and tg.size() > mt:
				tg = tg.slice(0, mt)      # "up to N enemies" (homebrew Final Curtain): the nearest first
			await _execute_ability(t, ab, tg, x)
		"multi", "allies_in_area":
			pending_ab = ab
			pending_x = x
			multi_targets = []
			pending_area = a.area_of(ab)
			_begin_target("ab_multi")
			_show_info()
		_:
			pending_ab = ab
			pending_x = x
			_begin_target("ab")


## The top line while an area ability is being placed: what the card is (its name, the area's shape
## and size, who it affects), then what to do. Fix 2026-12-13: it used to read "choose targets, then
## Confirm (Enter / Y) (red)", which named neither the area nor who is caught in it.
func _area_status() -> String:
	var picked := "" if multi_targets.is_empty() else " (%d picked)" % multi_targets.size()
	return "%s: %s, affects %s%s. Click to place it (orange), then Confirm (Enter / Y). Esc / B cancels." % [
		pending_ab.get("name", ""), _area_text(pending_area).trim_prefix("a ").trim_prefix("an "), _area_who(), picked]


## Who the placed area affects, as Abilities.area_hits picks them: an "allies" area counts its user
## too, the others never do.
func _area_who() -> String:
	return {"allies": "you and allies inside", "enemies": "enemies inside"}.get(str(pending_area.get("who", "all")), "everyone else inside")


static func _area_text(a: Dictionary) -> String:
	match str(a.get("shape", "")):
		"square":
			return "a %dx%d ft area" % [int(a.size), int(a.size)]
		"cone":
			return "a %d ft, %d degree cone" % [int(a.length), int(a.angle)]
		"line":
			return "a %d ft line, %d ft wide" % [int(a.length), int(a.width)]
		"radius":
			return "a %d ft radius%s" % [int(a.r), " around you" if bool(a.get("self", false)) else ""]
	return "an area"


func _confirm_multi() -> void:
	if target_mode != "ab_multi":
		return
	var user := state.token(selected)
	var ts := multi_targets.map(func(i): return state.token(int(i))).filter(func(o): return not o.is_empty())
	target_mode = ""
	if not pending_area.is_empty() and area_aim.x >= 0:
		exec_area = {"area": pending_area, "aim": area_aim}
	area_aim = Vector2i(-1, -1)
	await _execute_ability(user, pending_ab, ts, pending_x)


## Names of the creatures players can't see right now (hidden by the GM, or in the dark), worked out
## once a frame. A name a visible creature also has is left out (it can't be told apart).
var _hid_cache := []
var _hid_frame := -1


func _hidden_names() -> Array:
	if is_client():
		return []
	if _hid_frame == Engine.get_process_frames():
		return _hid_cache
	_hid_frame = Engine.get_process_frames()
	var hid := {}
	var seen := {}
	for t in state.tokens:
		if state.hidden_from_players(t):
			hid[str(t.name)] = true
		else:
			seen[str(t.name)] = true
	_hid_cache = hid.keys().filter(func(n): return n != "" and not seen.has(n))
	return _hid_cache


## Use an ability on its targets: pay, opportunity attacks for spells / ranged, then the effects
## from data/ability_effects.json (attacks with reactions, saves, conditions, heals, moves).
## Names of creatures the user's side can't see that an area caught (ruling 63): the log keeps
## them for the GM, players read "someone unseen" (table_net.snapshot_for).
var _log_mask: Array = []


func _execute_ability(user: Dictionary, ab: Dictionary, targets: Array, x: int) -> void:
	var prev_mask := _log_mask
	_log_mask = []
	if not is_client() and abl().spec(ab).get("point", false):
		# a template on a point: it decides who is in it, whoever gave the order
		if exec_area.is_empty() and not targets.is_empty():
			exec_area = {"area": abl().area_of(ab), "aim": abl().aim_for(user, ab, targets)}
		if exec_area.is_empty() or not abl().aim_ok(user, ab, _weapon_of(user), exec_area.aim):
			_log("[color=#%s]%s: place it on a point within %d ft first.[/color]" % [C_BAD.to_html(false), ab.name, abl().range_for(user, ab, _weapon_of(user))])
			exec_area = {}
			_log_mask = prev_mask
			return
		targets = abl().area_hits(user, ab, exec_area.area, exec_area.aim)
	for o in targets:
		if int(o.get("id", -1)) != int(user.get("id", -2)) and (cmb().is_hidden_from(o, user) or state.hidden_from_players(o)):
			_log_mask.append(str(o.name))
	await _execute_ability_inner(user, ab, targets, x)
	_log_mask = prev_mask


func _execute_ability_inner(user: Dictionary, ab: Dictionary, targets: Array, x: int) -> void:
	if is_client():
		var aim: Array = [int(exec_area.aim.x), int(exec_area.aim.y)] if not exec_area.is_empty() else []
		exec_area = {}
		net.intent({"what": "ability", "id": int(user.id), "ab": str(ab.id), "targets": targets.map(func(o): return int(o.id)), "x": x,
			"weapon": int(weapon_choice.get(int(user.id), 0)), "aim": aim})
		return
	var a := abl()
	var c := cmb()
	var sp := a.spec(ab)
	var w := _weapon_of(user)
	var area_ctx := exec_area
	exec_area = {}
	var vars := {"x": x, "dtype": a.damage_type(ab, user), "hp0": int(user.get("hp", 0)), "from_item": str(ab.get("item", "")) != "",
		"actor": reax().answering, "ab_id": str(ab.id)}
	reax().answering = -1
	if sp.get("answers", false) and int(vars.actor) < 0:
		_log("[color=#%s]%s only answers an attack: the table offers it when one fits.[/color]" % [C_BAD.to_html(false), ab.name])
		return
	var ctx := {"x": x}
	if sp.has("cheaper_vs") and not targets.is_empty():
		ctx.target = targets[0]
	if a.attack_props(user, ab, w).has("stealthy_throwing"):
		ctx.keep_hidden = true
	if str(ab.id) != "secret-art--rewind" and c.active() and c.is_current(user):
		_rewind_snapshot(user)
	busy = true
	if sp.has("element"):
		# an element you've mastered (rulebook masteries): pick it; it sets the damage type and the effect
		sp = sp.duplicate(true)
		var el := await _choose_element(user, sp.element, str(ab.name))
		if el != "":
			vars.dtype = el
			if str(sp.element.get("from", "")) == "ryujin" and characters.has(int(user.id)) and str(characters[int(user.id)].ryujin) == "":
				var rs_ := sheet_of(user).duplicate(true)
				rs_.ryujin = el      # Ryujin's Mastery: the element is chosen once
				store_sheet(user, rs_)
			var fxset := str(sp.element.get("effects", ""))
			var fx: Array = Abilities.element_effects(fxset, el, user)
			if fxset in ["strike", "sweep"] and c.has_cond(user, "double_element"):
				c.remove_condition(user, "double_element")
				var el2 := await _choose_element(user, {"from": "mastered", "exclude": el}, "Double Elements: second element")
				if el2 != "":
					fx.append_array(Abilities.element_effects(fxset, el2, user))
			var to_self: Array = fx.filter(func(e): return e.get("to_self", false))
			var to_tgt: Array = fx.filter(func(e): return not e.get("to_self", false))
			if not to_tgt.is_empty():
				sp.on_damage = (sp.get("on_damage", []) as Array) + to_tgt
			if not to_self.is_empty():
				sp.on_damage_self = to_self
			if sp.element.has("imbue"):
				for l in c.add_condition(user, "imbue_" + el, 0, {} if str(sp.element.imbue) == "" else c.until_end_of_this(int(user.id)), int(user.id)):
					_log(l)
			if sp.element.has("dr"):
				for l in c.add_condition(user, "dr_" + el, int(sp.element.dr), {}, int(user.id)):
					_log(l)     # Elemental Resistance / Immunity Elixir
			if sp.element.has("grant"):
				var gu := str(sp.element.grant)
				for l in c.add_condition(user, "mastery_" + el, 0, c.until_start_of(int(user.id)) if gu == "caster_start" else {}, int(user.id)):
					_log(l)
			_log("   %s: %s." % [ab.name, el.capitalize()])
	vars.src_kw = (ab.get("keywords", []) as Array).duplicate()
	vars.ab_name = str(ab.name)
	var spell := a.has_kw(ab, "Spell")
	if sp.has("alt_rp") and c.active() and c.is_current(user) and int(user.get("ap", 0)) >= int(ab.ap) and not _auto_for(user) and a.check(user, ab, {"x": x, "alt": true}).ok:
		ctx.alt = await _ask_for(user, str(ab.name), "Pay %d AP or %d RP?" % [int(ab.ap), int(sp.alt_rp)],
			[{"id": "ap", "label": "%d AP" % int(ab.ap)}, {"id": "rp", "label": "%d RP" % int(sp.alt_rp)}]) == "rp"
	if spell and c.has_cond(user, "selective") and targets.size() > 1:
		# Selective Casting: the Spell skips up to Focus targets the caster chooses (their allies)
		var skip := targets.filter(func(o): return int(o.id) != int(user.id) and not Combat.hostile(user, o)).slice(0, int(c.profile(user).focus))
		if not skip.is_empty():
			targets = targets.filter(func(o): return not skip.has(o))
			_log("   Selective Casting: %s skips %s." % [ab.name, ", ".join(skip.map(func(o): return str(o.name)))])
		c.remove_condition(user, "selective")
	var wev := {}
	if c.active():
		# declared: reactions answer it first (last in, first out); then it must still be valid,
		# or it's cancelled and refunded (here: nothing has been paid yet)
		var ok0: bool = c.can_act(user) and a.check(user, ab, ctx).ok
		wev = await reax().ability_window(user, ab, targets, w, area_ctx)
		var why := ""
		if ok0 and not c.can_act(user):
			why = "%s can't act" % user.name
		elif ok0 and not a.check(user, ab, ctx).ok:
			why = str(a.check(user, ab, ctx).why)
		var still := targets.filter(func(o): return not (wev.pre as Array).has(int(o.id)) or wev.valid.call(o))
		if why == "" and still.is_empty() and not targets.is_empty() and not sp.has("stars"):
			why = "no valid target left"
		if why != "":
			_log("   %s's %s is no longer valid (%s) — cancelled, nothing spent." % [user.name, ab.name, why])
			reax().close(wev)
			busy = false
			_after_combat_change()
			return
		if still.size() < targets.size():
			_log("   %s: %s no longer a valid target." % [ab.name, ", ".join(targets.filter(func(o): return not still.has(o)).map(func(o): return str(o.name)))])
			targets = still
	var names := targets.filter(func(o): return int(o.id) != int(user.id)).map(func(o): return str(o.name))
	var run := {}
	if sp.has("charge") and not targets.is_empty():
		run = a.charge_to(user, targets[0], ab)
		if int(run.get("x", 0)) > 0 and not _auto_for(user) and await _ask_for(user, str(ab.name), "%s is %d ft away: Overcharge with %d extra mana to run that far?" % [targets[0].name, (run.path.size() - 1) * BattleMap.FEET, int(run.x)],
				[{"id": "yes", "label": "Overcharge (%d mana)" % int(run.x)}, {"id": "no", "label": "Don't"}]) != "yes":
			reax().close(wev)
			busy = false
			_after_combat_change()
			return
	var mana0 := int(user.get("mana", c.profile(user).max_mana))
	for l in a.pay(user, ab, ctx):
		_log(l + ((" → " + ", ".join(names)) if not names.is_empty() else ""))
	var had := Combat.Hands.held(c, user)
	var own_draw := Combat.Hands.draw_for_ability(c, user, a.weapon_for(user, ab, w)) if sp.has("attack") else ([] as Array[String])
	for l in own_draw:
		_log(l)
	for o in targets:
		c.note_target(user, o)      # (Dueling: no other enemy targeted this turn)
	vars.mana_paid = maxi(0, mana0 - int(user.get("mana", mana0)))
	if int(run.get("x", 0)) > 0:
		user.mana = int(user.get("mana", mana0)) - int(run.x)
		_log("   Overcharge: %d more mana." % int(run.x))
	# the mini acts it out: a Spell or an attack ability falls back to the plain attack; others to nothing
	var others := targets.filter(func(o): return int(o.id) != int(user.id))
	mini_attack(user, others[0] if not others.is_empty() else user,
		throw_roles(user, ab, others, area_ctx) + ability_roles(ab, spell, sp.has("attack"), not area_ctx.is_empty(), not others.is_empty(), w),
		"attack" if (spell or sp.has("attack")) else "")
	fly_shot(user, others[0] if not others.is_empty() else user,      # (prototype: only a picture)
		Projectiles.shot_for_ability(spell, sp.has("attack"), not area_ctx.is_empty(), str(vars.dtype), w, str(ab.get("item", "")), not others.is_empty(), str(ab.get("id", ""))),
		area_ctx.get("aim", null))
	if spell:
		for cn in ["spell_ap_minus", "spell_free_ap2", "spell_reach2"]:
			c.remove_condition(user, cn)      # applied to this Spell's cost / range
		if c.has_cond(user, "spell_lengthen"):
			c.remove_condition(user, "spell_lengthen")
			vars.extra_light = true
		if c.has_cond(user, "spell_true"):
			c.remove_condition(user, "spell_true")
			if int(ab.ap) < 5:
				vars.true_dmg = true
		if c.has_cond(user, "persistent"):
			c.remove_condition(user, "persistent")
			vars.persistent = true
		if not await _counterspell(user, ab, x):
			busy = false
			_after_combat_change()
			return
	if c.has_cond(user, "potency_plus"):
		vars.potency_plus = c.cond_value(user, "potency_plus")      # Dense Mana: this ability +2 Potency
		c.remove_condition(user, "potency_plus")
	if ab.has("item"):
		# crafted mods on this item (alchemy cores): stronger healing, flask damage, gentler elixirs
		var cm: Array = []
		# PRIVATE BUILD (inventory): only the crafted copy that is used carries its mods (it used to be
		# every copy of the item, bought ones included)
		var mod_owner: Character = characters.get(int(user.get("item_owner", user.id)))
		if mod_owner != null and str(ab.get("copy", "")) != "":
			cm = Inventory.mods_of(mod_owner, Inventory.record(mod_owner, str(ab.copy)))
		if not cm.is_empty():
			sp = sp.duplicate(true)
			var heal_plus := (5 if cm.has("Stone Grinding") else 0) + (8 if cm.has("Distillation") else 0)
			var dmg_plus := 5 if cm.has("Volatile Flask") else 0
			var detox := (3 if cm.has("Detoxify Elixir") else 0) + (5 if cm.has("Purify Elixir") else 0)
			for ef in sp.get("effects", []):
				if ef.has("heal") and heal_plus > 0:
					ef.heal = "%s+%d" % [ef.heal, heal_plus]
				if ef.has("temp_hp") and heal_plus > 0:
					ef.temp_hp = "%s+%d" % [ef.temp_hp, heal_plus]
				if ef.has("dmg") and ef.get("true", false) and detox > 0 and int(user.id) == int(targets[0].id if not targets.is_empty() else user.id):
					ef.dmg = "max(0,%s-%d)" % [ef.dmg, detox]
				elif ef.has("dmg") and dmg_plus > 0:
					ef.dmg = "%s+%d" % [ef.dmg, dmg_plus]
			_log("   (crafted: %s)" % ", ".join(cm))
	if ab.has("talisman") and characters.has(int(user.id)):
		# the talisman is used up (a Secret Art one: Secret Talisman, once per encounter, not your Secret Art use)
		var sheet := sheet_of(user).duplicate(true)
		var tl: Array = sheet.get("talismans", [])
		tl.erase(str(ab.id))
		sheet.talismans = tl
		store_sheet(user, sheet)
		if a.has_kw(ab, "Secret Art"):
			var enc: Array = user.get("enc_used", [])
			enc.erase("secret")
			enc.append("secret_talisman")
			user.enc_used = enc
		_log("   (from a talisman)")
	if ab.has("item") and not ab.get("no_consume", false) and characters.has(int(user.get("item_owner", user.id))):
		var owner := state.token(int(user.get("item_owner", user.id)))
		user.erase("item_owner")
		# PRIVATE BUILD (inventory): only consumables are used up (a Breathing Mask is not), from the copy
		# that was used; an artifice spends its shell instead
		inv.used(owner if not owner.is_empty() else user, str(ab.item), str(ab.get("copy", "")))
	if sp.has("weapon_poison"):
		# a poison on the weapon: works on the next hits that deal damage
		user.weapon_poison = (sp.weapon_poison as Dictionary).duplicate(true)
		user.weapon_poison.name = str(ab.name)
		for l in c.add_condition(user, "weapon_poison", int(sp.weapon_poison.get("hits", 1)), {}, int(user.id)):
			_log(l)
	if sp.has("sense"):
		await _sense_ability(user, ab, str(sp.sense), targets)
	if sp.has("odd"):
		await _odd_ability(user, ab, str(sp.odd), targets, x, vars)
		if str(sp.odd) in ["travelers_end", "within_ink", "flare"]:
			busy = false
			_after_combat_change()
			return
	if sp.has("choose"):
		await _choose_effects(user, ab, sp.choose, targets, vars)
	if sp.has("clim"):
		adjust_character(user, 0, 0, -int(sp.clim), {})      # (Shot From the Blue: 500 Clim)
	if sp.has("steal_cond"):
		await _steal_cond(user, targets)
	if sp.has("adapt"):
		await _adapt(user)
	if sp.has("redistribute"):
		_redistribute(targets)
	if sp.has("summon_piece"):
		await _summon_piece(user)
	if sp.has("move_piece"):
		await _move_pieces(user, targets, str(sp.move_piece) == "all", str(sp.move_piece) == "check")
	if sp.has("eidolon"):
		await _eidolon(user, str(sp.eidolon), int(ab.mana) if not ab.x_mana else x)
		if str(sp.eidolon) == "channel":
			busy = false
			_after_combat_change()
			return
	if sp.has("mythical"):
		await _mythical(user, targets)
	if sp.has("dullahan"):
		_dullahan(user)
	if sp.has("add_weapon"):
		await _add_weapon(user, str(sp.add_weapon))
	if sp.has("swap_weapon"):
		await _swap_weapon(user, str(ab.name))
	if sp.has("use_item"):
		await _use_item_ability(user, ab, sp.use_item, targets, x)
		busy = false
		_after_combat_change()
		return
	if sp.has("spellstrike"):
		await _spellstrike(user, targets)
		busy = false
		_after_combat_change()
		return
	if sp.has("dualcast"):
		await _dualcast(user)
		busy = false
		_after_combat_change()
		return
	if sp.has("cut_magic"):
		await _cut_magic(user, ab, targets)
		busy = false
		_after_combat_change()
		return
	if sp.is_empty():
		_log("   [color=#%s]%s[/color]" % [C_DIM.to_html(false), _short_text(str(ab.text), 300)])
		_log("   [color=#%s](Not automated — resolve it with the condition tool / GM move.)[/color]" % C_DIM.to_html(false))
	if c.active() and c.phase() == "turns" and c.is_current(user) and a.provokes(ab, user, w) and (not names.is_empty() or sp.has("stars")):
		for eid in _adjacent_threats(user):
			await _opportunity(state.token(eid), user, "uses %s" % ab.name)
			if not c.can_act(user) or bool(user.get("downed", false)):
				_log("   %s's %s is interrupted." % [user.name, ab.name])
				reax().close(wev)
				busy = false
				_after_combat_change()
				return
	if sp.has("self"):
		for l in a.apply_effects(user, user, sp.self, vars):
			_log(l)
	for l in a.start_effect(user, ab, vars):
		_log(l)
	var ran := 0
	if not run.is_empty():
		ran = await _charge(user, run.path)
		if ran < 0 or c.distance_ft(user, targets[0]) > BattleMap.FEET:
			_log("   %s's %s ends before the attack." % [user.name, ab.name])
			reax().close(wev)
			busy = false
			_after_combat_change()
			return
	var atk: Dictionary = sp.get("attack", {})
	if sp.has("stars"):
		# Starfall: nothing yet, the attacks come down at the start of the caster's next turn (_stars_fall)
		atk = {}
		var zd := _zone_from(user, ab, {"trigger": "stars", "who": "enemies"}, a.area_cells(user, area_ctx.area, area_ctx.aim).map(func(cc): return [cc.x, cc.y]))
		zd.stars = {"ab": str(ab.id), "count": int(sp.stars), "extra_light": bool(vars.get("extra_light", false)), "true_dmg": bool(vars.get("true_dmg", false))}
		for l in c.add_zone(zd):
			_log(l)
		_draw_zones()
	if not atk.is_empty():
		var akind := str(atk.get("kind", "light"))
		if akind == "choose":
			var opts := [{"id": "light", "label": "Light"}, {"id": "heavy", "label": "Heavy (+1 AP)" if int(ab.ap) == 1 else "Heavy"},
				{"id": "precise", "label": "Precise (+1 AP)" if int(ab.ap) == 1 else "Precise"}]
			if int(ab.ap) == 1 and int(user.get("ap", 0)) < 1:
				opts[1].ok = false
				opts[2].ok = false
			akind = await _ask_for(user, str(ab.name), "Which attack?", opts) if not _auto_for(user) else "light"
			if akind != "light" and int(ab.ap) == 1 and c.active():
				cmb().spend_ap(user, 1)     # PRIVATE BUILD 2026-12-18 (rules bugs; code: Opus): paid AP (Laceration)
		var count := x if str(atk.get("count", "1")) == "x" else int(atk.get("count", "1"))
		var wpn := a.weapon_for(user, ab, w)
		var mods := a.attack_mods(user, ab, w)
		if str(vars.get("dtype", "")) != "":
			mods.dtype = str(vars.dtype)      # e.g. the element picked for Elemental Bolt
		if sp.has("charge") and ran > int(sp.charge.get("trick_over", 0)):
			mods.trick = true      # "If you moved more than 60ft before making the attack"
		var shared := {}
		var all_missed := true
		var arc_from := {}
		for tgt in targets:
			await _ask_armor(a.attack_props(user, ab, w), tgt)
			if atk.has("sunder_first"):
				for l in c.add_condition(tgt, "sunder", int(atk.sunder_first), c.until_start_of(int(user.id)), int(user.id)):
					_log(l)
			if atk.get("sidestep_out", false) and await _sidesteps_out(user, tgt, ab):
				continue      # Flushing Shot: the attack is avoided
			var misses := 0
			var steps := maxi(1, count)
			for i in steps + (1 if atk.has("then") else 0):
				if not c.alive(tgt):
					break
				var then: Dictionary = atk.then if i == steps else {}      # (Beaver Timber Fang: a second, different attack)
				var now_kind := str(then.get("kind", akind))
				for gain in (atk.get("on_miss", []) as Array).slice(0, misses):
					mods[str(gain)] = true      # Tsubame Gaeshi: Lock On after the first miss, Sure Hit after the second
				var gains: Dictionary = {} if i > 0 else await _attack_gains(user, tgt, ab, atk, now_kind, wpn)
				for gain in then.get("gives", []):
					gains[str(gain)] = true
				var roll: Dictionary = shared if not shared.is_empty() else c.roll_attack(user, now_kind, wpn, mods if gains.is_empty() else mods.merged(gains, true))
				if a.has_kw(ab, "Blanketing"):
					shared = roll
				var cover := "none" if mods.get("artillery", false) else c.cover_between(user, tgt)
				if cover == "full":
					_log("   %s has full cover." % tgt.name)
					break
				if vars.get("extra_light", false) and not roll.has("lengthened"):
					var lr := a.eval_expr("light", user)
					roll.damage = int(roll.damage) + int(lr.value)      # Lengthened Incantation: + Light damage
					roll.lengthened = true
				if vars.get("true_dmg", false):
					roll.full_pierce = true       # Ultimate Spell: true damage
				if bool(a.spec(ab).get("attack", {}).get("pierce_if_prone", false)) and c.flag(tgt, "prone"):
					roll.full_pierce = true       # Full Pierce against a prone target (homebrew Topsy-Turvy variant)
				if str(ab.id) == "iai-strike" and i == 0:
					c.remove_condition(user, "sheathed")
					if c.has_cond(user, "iai_pierce"):
						c.remove_condition(user, "iai_pierce")
						roll.full_pierce = true      # Resheathe
				if str(ab.id).begins_with("secret-art---final-theorem") and c.has_cond(user, "theorem") and i == 0:
					var lv := c.cond_value(user, "theorem")
					var tr6 := dice.roll(lv, 6)
					roll.damage = int(roll.damage) + int(tr6.total) + int(c.profile(user).power) * (lv / 3)
					_log("   The Final Theorem: %d theorem levels, +%d damage." % [lv, int(tr6.total) + int(c.profile(user).power) * (lv / 3)])
					c.remove_condition(user, "theorem")
					c.remove_condition(user, "theorem_prep")
				if atk.get("dive_bonus", false) and i == 0:
					# Skydive: "an additional point of damage for every 10ft you fell ... up to 10"
					var fell := maxi(0, c.z_of(user) - c.z_of(tgt))
					roll.damage = int(roll.damage) + mini(10, fell / 10)
					_log("   %s dives %d ft: +%d damage." % [user.name, fell, mini(10, fell / 10)])
					var land_m := state.mount_of(user)
					c.ground(land_m if not land_m.is_empty() else user)
					if c.is_flying(user) or user.has("elev"):
						c.ground(user)
				if c.has_flag(user, "zhen_jiao") and (user.get("last_move_toward", []) as Array).has(int(tgt.id)) and i == 0:
					roll.damage = int(roll.damage) + 3 * (int(user.get("last_move_ft", 0)) / 5)      # Zhen Jiao
					user.erase("last_move_toward")
				var tr := await _attack_tricks(user, tgt, roll, cover)
				if tr.get("negated", false):
					continue
				var rr := await _choose_reaction(user, tr.get("target", tgt), roll, cover)
				await _crit_tricks(user, tr.get("target", tgt), roll, rr, cover)
				roll.hold_miss = true
				var res := c.resolve(user, tr.get("target", tgt), roll, str(rr.reaction), cover, rr.extra)
				for l in res.lines:
					_log(l)
				if not mods.get("ranged", false) or str(atk.get("weapon", "")) != "none":
					_poison_hit(user, tr.get("target", tgt), res)
				res = await _fix_miss(user, tr.get("target", tgt), roll, rr, res, cover)
				await _miss_tricks(user, tgt, roll, res)
				if atk.get("nat1_backfire", false) and int(roll.d20) == 1:
					# Devil's Blow: "you take full pierce damage ... equal to the damage roll" and regain the mana
					var back := roll.duplicate()
					back.full_pierce = true
					for l in c.take_roll(user, user, back, "%s turns on its user (a natural 1)" % ab.name):
						_log(l)
					user.mana = int(user.get("mana", 0)) + int(vars.mana_paid)
					_log("   %s regains %d mana." % [user.name, int(vars.mana_paid)])
				if res.hit:
					all_missed = false
				else:
					misses += 1
				var struck: Dictionary = tr.get("target", tgt)
				if res.hit and then.has("on_hit"):
					for l in a.apply_effects(user, struck, then.on_hit, vars):      # "even if the damage is reduced to 0"
						_log(l)
				if res.hit and atk.get("kills_at_0", false) and int(struck.get("hp", 1)) <= 0 and not bool(struck.get("dead", false)):
					for l in a.apply_effects(user, struck, [{"kill": true}], vars):
						_log(l)
				if res.hit and sp.has("on_hit"):
					for l in a.apply_effects(user, tgt, sp.on_hit, vars):
						_log(l)
				if res.hit and int(res.damage) > 0 and sp.has("on_damage"):
					var v2 := vars.duplicate()
					v2.damage = int(res.damage)
					if (sp.on_damage as Array).any(func(e): return e.get("resist", false)) and c.alive(tgt) and await _ask_push_resist(tgt):
						tgt.rp = int(tgt.rp) - 1      # holds its ground (1 RP), e.g. homebrew Slapstick's kick-off
						_log("   %s spends 1 RP to hold its ground." % tgt.name)
						v2.push_resisted = true
					for l in a.apply_effects(user, tgt, sp.on_damage, v2):
						_log(l)
				if res.hit and int(res.damage) > 0 and sp.has("on_damage_self"):
					for l in a.apply_effects(user, user, sp.on_damage_self, vars):
						_log(l)
				await reax().after_attack(user, tr.get("target", tgt), roll, rr, res, {"multi": targets.size() > 1 or count > 1, "keywords": ab.get("keywords", [])})
				if await _group_followups(user, tr.get("target", tgt), roll, res) and arc_from.is_empty():
					arc_from = tr.get("target", tgt)
			var uo: Dictionary = user.get("used_on", {})
			uo["%s:%d" % [ab.id, int(tgt.id)]] = int(state.combat.get("round", 0))
			user.used_on = uo
		if all_missed and (targets.size() > 1 or count > 1) and not targets.is_empty() and not mods.get("ranged", false):
			await reax().aftershock(user, targets[0], false)      # "only if you miss all enemies"
		if not arc_from.is_empty():
			await _sweeping_arc(user, arc_from, wpn)
		if str(ab.id) == "flash-cut" and not own_draw.is_empty():
			user.hands = had      # "after which you resheathe the weapon"
			_log("   %s resheathes %s." % [user.name, wpn.name])
	if targets.size() > 1:
		var sx := 0
		var sy := 0
		for o in targets:
			sx += TableState.cell_of(o).x
			sy += TableState.cell_of(o).y
		vars.center = Vector2i(roundi(float(sx) / targets.size()), roundi(float(sy) / targets.size()))     # (Singularity Collapse)
	if sp.has("save"):
		var pot := c.potency_of(user) + int(vars.get("potency_plus", 0))
		if c.has_cond(user, "travelers_end") and str(ab.id) in ["mist-of-the-vale", "despair-of-isolation"]:
			pot += 3       # Traveler's End
		for tgt in targets:
			var s := await _save_with_tricks(user, tgt, pot)
			if not s.success:
				for l in a.apply_effects(user, tgt, sp.save.get("on_fail", []), vars):
					_log(l)
	if sp.has("effects"):
		for tgt in targets:
			for l in a.apply_effects(user, tgt, sp.effects, vars):
				_log(l)
		if str(ab.get("id", "")) == "consume-enemy" and cmb().has_bt(user, "flesheater--jiangshi-"):
			for l in a.flesheater(user):
				_log(l)
		if (sp.effects as Array).any(func(e): return e.has("foretell")) and user.has("foretell") and int(user.get("mana", 0)) >= 1 and not _auto_for(user):
			# Foretell: "you may spend 1 mana to reroll the dice once"
			if await _ask_for(user, str(ab.name), "Foretold [b]%d[/b]. Spend 1 mana to reroll it once?" % int(user.foretell),
					[{"id": "keep", "label": "Keep %d" % int(user.foretell)}, {"id": "reroll", "label": "Reroll (1 mana)"}]) == "reroll":
				user.mana = int(user.mana) - 1
				user.foretell = dice.d20()
				_log("   %s rerolls the Foretell die: [b]%d[/b]." % [user.name, int(user.foretell)])
	if sp.has("move") and not sp.has("reaction"):
		var feet := int(a.eval_expr(str(sp.move.feet), user, vars).value)
		user.free_move = {"feet": feet, "sidestep": bool(sp.move.get("sidestep", false)) or bool(sp.move.get("teleport", false)), "teleport": bool(sp.move.get("teleport", false)),
			"stealth": a.has_kw(ab, "Stealth"), "riders": str(ab.get("requirement", "")).to_lower().contains("must be mounted"), "from": str(ab.name)}
		move_mode = "free"
		_log("   %s may now %s up to %d ft%s (pick a square)." % [user.name, "teleport" if sp.move.get("teleport", false) else "move", feet, ", sidestepping (no opportunity attacks)" if sp.move.get("sidestep", false) and not sp.move.get("teleport", false) else ""])
	if sp.has("summon"):
		_summon(user, sp.summon, vars)
	if sp.has("revive_summon"):
		_revive_summon(user)
	if sp.has("towers_act"):
		await _towers_act(user, int(sp.towers_act))
	if sp.has("combine"):
		for tgt in targets:
			if int(tgt.id) != int(user.id):
				_combine(user, tgt)
	if sp.has("cleanse"):
		# remove harmful effects the caster picks (Purify, Paragon of Virtue, Purification Circle...)
		for tgt in targets:
			for i in int(sp.cleanse.get("count", 1)):
				var hc: Array = c.harmful_conds(tgt, str(sp.cleanse.get("kind", "any")))
				if hc.is_empty():
					break
				var pick := str(hc[0])
				if hc.size() > 1 and not _auto_for(user):
					var opts := hc.map(func(n): return {"id": str(n), "label": Combat.cond_label(str(n), c.cond_value(tgt, str(n)))})
					pick = await _ask_for(user, "%s on %s" % [ab.name, tgt.name], "Which effect is removed?", opts)
				if int(c.conds(tgt)[pick].get("persist", 0)) > 0:
					c.conds(tgt)[pick].persist = int(c.conds(tgt)[pick].persist) - 1
					_log("   %s's %s persists (Persist)." % [tgt.name, Combat.cond_label(pick, 0).get_slice(" (", 0)])
					continue
				c.remove_condition(tgt, pick)
				_log("   %s: %s removed." % [tgt.name, Combat.cond_label(pick, 0).get_slice(" (", 0)])
	if sp.has("note"):
		_log("   [color=#%s]%s[/color]" % [C_DIM.to_html(false), sp.note])
	if spell and c.has_cond(user, "theorem_prep") and int(user.get("theorem_round", -1)) != int(state.combat.get("round", 0)):
		user.theorem_round = int(state.combat.get("round", 0))      # Final Calculation: the first Spell each turn
		c.add_condition(user, "theorem", c.cond_value(user, "theorem") + 1, {}, int(user.id))
		_log("   Theorem level %d." % c.cond_value(user, "theorem"))
	if spell:
		user.last_spell = {"id": str(ab.id), "targets": targets.map(func(o): return int(o.id)), "x": x}
		if sp.get("point", false):
			user.last_spell.aim = [area_ctx.aim.x, area_ctx.aim.y]
		await _duplicate_offer(user, ab, targets, x)
	if ab.has("talisman") and not ab.get("recursed", false) and abl().list_for(user).any(func(cd): return str(cd.id) == "talisman-recursion") and not a.has_kw(ab, "Secret Art"):
		# Talisman Recursion: pay its cost again to repeat it on the same target
		var rc: Dictionary = abl().list_for(user).filter(func(cd): return str(cd.id) == "talisman-recursion")[0]
		var again: Dictionary = ab.duplicate(true)
		again.erase("talisman")
		again.recursed = true
		var used: Dictionary = user.get("used", {})
		used.erase(str(ab.id))
		if a.check(user, rc).ok and a.check(user, again, {"x": x}).ok:
			if _auto_for(user) or await _ask_for(user, "Talisman Recursion", "Repeat %s on the same target (%s, plus 1 mana)?" % [ab.name, _cost_text(ab)],
					[{"id": "yes", "label": "Repeat it"}, {"id": "no", "label": "No"}]) == "yes":
				for l in a.pay(user, rc, {}):
					_log(l)
				busy = false
				await _execute_ability(user, again, targets, x)
	reax().close(wev)
	busy = false
	_after_combat_change()
	if sp.has("terrain"):
		_begin_terrain(user, ab, sp.terrain, vars)
	elif sp.has("zone"):
		var zs: Dictionary = sp.zone
		if bool(zs.get("follow", false)):
			for l in cmb().add_zone(_zone_from(user, ab, zs, [])):
				_log(l)
			_draw_zones()
		else:
			_begin_terrain(user, ab, zs, vars)
			pending_terrain.zone = zs


## What an ability's attack gains against this target, only when its text's condition holds
## (data/ability_effects.json: attack.gains, attack.pay_pierce). Returns the roll_attack mods to add.
func _attack_gains(user: Dictionary, tgt: Dictionary, ab: Dictionary, atk: Dictionary, kind: String, w: Dictionary) -> Dictionary:
	var c := cmb()
	var out := {}
	match str(atk.get("gains", "")):
		"exposing_edge":
			if c.has_cond(user, "exposing_edge"):
				out = {"lock_on": true}
				_log("   Exposing Edge: %s gains Lock On." % ab.name)
		"vip_down":
			if await _vip_down(user, ab):
				out = {"lock_on": true, "block_crush": true}
				_log("   %s's VIP is down: %s gains Lock On and Block Crush." % [user.name, ab.name])
		"hp_under_max":
			if abl().hp_under_max(user, tgt, kind, w):
				out = {"full_pierce": true, "max_dmg": true}
				_log("   %s is weak enough: %s gains Full Pierce and does maximum damage." % [tgt.name, ab.name])
	if atk.has("pay_pierce") and not _auto_for(user):      # (an automatic creature doesn't hurt itself for it)
		var cost := int(abl().eval_expr(str(atk.pay_pierce), user).value)
		if await _ask_for(user, str(ab.name), "Take %d true damage to give %s Full Pierce? (%s has %d HP)" % [cost, ab.name, user.name, int(user.get("hp", 0))],
				[{"id": "no", "label": "No"}, {"id": "yes", "label": "Full Pierce (%d true damage to you)" % cost}]) == "yes":
			out.full_pierce = true
			_log("   %s takes %d true damage: %s gains Full Pierce." % [user.name, cost, ab.name])
			for l in c.apply_damage(user, cost, true):
				_log(l)
	return out


## "If your VIP is at 0 HP or lower." The VIP named on the table (Temporary Protection); with none
## named, whoever plays `user` says whether a fallen ally is it.
func _vip_down(user: Dictionary, ab: Dictionary) -> bool:
	var vips: Array = user.get("vips", [])
	var fallen: Array = state.tokens.filter(func(o): return int(o.id) != int(user.id) and not Combat.hostile(o, user) and int(o.get("hp", 1)) <= 0)
	if fallen.any(func(o): return vips.has(int(o.id))):
		return true
	if fallen.is_empty() or not vips.is_empty() or _auto_for(user):
		return false
	return await _ask_for(user, str(ab.name), "Is one of these %s's VIP: %s? (Their VIP at 0 HP or lower gives this attack Lock On and Block Crush.)" % [user.name, ", ".join(fallen.map(func(o): return str(o.name)))],
		[{"id": "no", "label": "No"}, {"id": "yes", "label": "Yes, the VIP is down"}]) == "yes"


## Flushing Shot: "The target may choose to sidestep out of cover from your attack to automatically
## avoid the attack." One square; an automatic target does it whenever it can.
func _sidesteps_out(user: Dictionary, tgt: Dictionary, ab: Dictionary) -> bool:
	var c := cmb()
	var here := TableState.cell_of(tgt)
	var to := here
	var least := INF
	if c.can_act(tgt) and not c.flag(tgt, "downed") and not c.flag(tgt, "prone") and not c.has_cond(tgt, "root") and not tgt.has("grappled_by"):
		var bl := state.blockers_for(tgt)
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]:
			var n := BattleMap.size_cells(tgt.size)
			if not state.can_place(int(tgt.id), here + d, n) or not state.map.check_path(here, [here + d] as Array[Vector2i], n, bl.enemies, bl.others, state._ignore(tgt)).ok:
				continue
			tgt.cell = [here.x + d.x, here.y + d.y]
			var open: bool = c.cover_between(user, tgt) == "none"
			tgt.cell = [here.x, here.y]
			var off := absf(TableState.cell_of(user).distance_to(here + d) - TableState.cell_of(user).distance_to(here))
			if open and off < least:      # (to the side rather than back or forward)
				least = off
				to = here + d
	if to == here:
		return false
	if not _auto_for(tgt) and await _ask_for(tgt, str(ab.name), "[b]%s[/b] fires at [b]%s[/b] behind cover. Sidestep 5 ft out of cover to avoid the shot? If not, it has Sure Hit." % [user.name, tgt.name],
			[{"id": "stay", "label": "Stay in cover (Sure Hit)"}, {"id": "step", "label": "Sidestep out of cover (the shot misses)"}]) != "step":
		return false
	_log("   %s sidesteps out of cover: the shot misses." % tgt.name)
	moving = true
	var end := await _walk_path(tgt, [here, to] as Array[Vector2i], true)
	moving = false
	if end == to:
		for l in c.zone_leave(tgt, [here, to]) + c.zone_enter(tgt, here):
			_log(l)
		_draw_zones()
	return true


func _zone_from(user: Dictionary, ab: Dictionary, zs: Dictionary, cells: Array) -> Dictionary:
	return {"name": str(ab.name), "owner": int(user.id), "cells": cells, "kw": (ab.get("keywords", []) as Array).duplicate(),
		"alarm": bool(zs.get("alarm", false)), "burst": int(zs.get("burst", 0)), "dark": bool(zs.get("dark", false)), "blocks_los": bool(zs.get("blocks_los", false)),
		"hidden_ward": bool(zs.get("alarm", false) or zs.get("burst", 0)) and cmb().has_flag(user, "hidden_wards"), "follow": bool(zs.get("follow", false)),
		"radius": int(zs.get("radius", 5)), "trigger": str(zs.get("trigger", "end")), "who": str(zs.get("who", "all")),
		"effects": (zs.get("effects", []) as Array).duplicate(true), "save": bool(zs.get("save", false)),
		"end_effects": (zs.get("end_effects", []) as Array).duplicate(true),
		"smother": bool(zs.get("smother", false)), "expire": str(zs.get("expire", "")), "once": bool(zs.get("once", false)), "wait": int(zs.get("wait", 0))}


# ---------------------------------------------------------------- spells against spells

## Counterspell: an enemy within 60 ft may cancel the Spell (it's paid, AP not refunded). Cost: RP =
## half its AP (rounded up) or its RP; against a non-grunt, 1 mana per Focus the caster has over
## yours. Not Spells with no AP and no RP. Returns false if the Spell was countered.
func _counterspell(user: Dictionary, ab: Dictionary, x: int) -> bool:
	var c := cmb()
	if not c.active():
		return true
	var sap := x if ab.x_ap else int(ab.ap)
	var srp := x if ab.x_rp else int(ab.rp)
	if sap <= 0 and srp <= 0:
		return true
	for u in state.tokens:
		if not Combat.hostile(u, user) or not c.alive(u) or c.flag(u, "downed") or c.distance_ft(u, user) > 60:
			continue
		for cd in abl().list_for(u):
			if not abl().spec(cd).has("counter_spell"):
				continue
			var rp := int(ceil(sap / 2.0)) if sap > 0 else srp
			var mana := 0
			if c.profile(user).rank != "grunt":
				mana = maxi(0, int(c.profile(user).focus) - int(c.profile(u).focus))
			if c.rp_now(u) < rp or int(u.get("mana", 0)) < mana or not abl().check(u, cd).ok:
				continue
			var use := false
			if _auto_for(u):
				use = auto_spends(u)
			else:
				use = await _ask_for(u, "Counterspell", "[b]%s[/b] casts [b]%s[/b]. Counter it for %d RP%s?" % [user.name, ab.name, rp, (" and %d mana" % mana) if mana > 0 else ""],
					[{"id": "yes", "label": "Counterspell"}, {"id": "no", "label": "Let it happen"}]) == "yes"
			if not use:
				continue
			for l in abl().pay(u, cd, {}):
				_log(l)
			u.rp = int(u.get("rp", 0)) - maxi(0, rp - int(cd.rp))     # (the card's own 1 RP is part of it)
			u.mana = int(u.get("mana", 0)) - mana
			_log("   [b]%s[/b] counters %s's %s — it's cancelled." % [u.name, user.name, ab.name])
			return false
	return true


## Duplicate: after an enemy's Spell resolves, cast a copy with your stats (1 RP for a 0-2 AP Spell,
## 2 RP for 3-4 AP; pay its mana). Not Secret / Esoteric Arts.
func _duplicate_offer(caster: Dictionary, ab: Dictionary, targets: Array, x: int) -> void:
	var c := cmb()
	var a := abl()
	if not c.active() or a.has_kw(ab, "Secret Art") or a.has_kw(ab, "Esoteric Art") or str(ab.get("copied", "")) != "":
		return
	var sap := x if ab.x_ap else int(ab.ap)
	if sap > 4:
		return
	var rp := 1 if sap <= 2 else 2
	var mana := x if ab.x_mana else int(ab.mana)
	for u in state.tokens:
		if not Combat.hostile(u, caster) or not c.alive(u) or c.flag(u, "downed"):
			continue
		for cd in a.list_for(u):
			if not a.spec(cd).has("duplicate_spell") or not a.check(u, cd).ok:
				continue
			if c.rp_now(u) < rp or int(u.get("mana", 0)) < mana + int(cd.mana):
				continue
			var use := auto_spends(u)
			if not _auto_for(u):
				use = await _ask_for(u, "Duplicate", "[b]%s[/b] cast [b]%s[/b]. Copy it (%d RP, %d mana)?" % [caster.name, ab.name, rp, mana + int(cd.mana)],
					[{"id": "yes", "label": "Duplicate"}, {"id": "no", "label": "No"}]) == "yes"
			if not use:
				continue
			for l in a.pay(u, cd, {}):
				_log(l)
			u.rp = int(u.get("rp", 0)) - (rp - int(cd.rp))
			u.mana = int(u.get("mana", 0)) - mana
			var copy: Dictionary = ab.duplicate(true)
			copy.copied = "dup"
			copy.ap = 0
			copy.rp = 0
			copy.mana = 0
			copy.x_ap = false
			copy.x_rp = false
			copy.x_mana = false
			# its targets: the original caster for a hostile Spell, the copier for one on yourself / allies
			var tk := a.target_kind(ab)
			var tg: Array = [caster] if tk in ["enemy", "any", "multi", "enemies_in_range"] else [u]
			if tk == "enemies_in_range":
				tg = a.area_targets(u, copy, _weapon_of(u))
			_log("   [b]%s[/b] duplicates %s." % [u.name, ab.name])
			await _execute_ability(u, copy, tg, x)
			return


## Dualcast: repeat the Spell you just used on the same targets, paying its costs again.
func _dualcast(user: Dictionary) -> void:
	var ls: Dictionary = user.get("last_spell", {})
	var e: Dictionary = rd.find("abilities", "trueAbilityId", str(ls.get("id", "")))
	if e.is_empty():
		e = rd.find("monster_actions", "monsterActiveActionsId", str(ls.get("id", "")))
	if e.is_empty():
		_log("   [color=#%s]Dualcast: no Spell to repeat.[/color]" % C_BAD.to_html(false))
		return
	var cd := Abilities.card(e)
	var tg: Array = (ls.get("targets", []) as Array).map(func(i): return state.token(int(i))).filter(func(o): return not o.is_empty() and cmb().alive(o))
	var u: Dictionary = user.get("used", {})
	u.erase(str(cd.id))      # Dualcast repeats it in the same round
	var chk := abl().check(user, cd, {"x": int(ls.get("x", 0))})
	if not chk.ok or (tg.is_empty() and not ls.has("aim")):
		_log("   [color=#%s]Dualcast: can't repeat %s (%s).[/color]" % [C_BAD.to_html(false), cd.name, chk.why if not chk.ok else "no target"])
		return
	_log("   Dualcast: %s again." % cd.name)
	busy = false
	if ls.has("aim"):
		exec_area = {"area": abl().area_of(cd), "aim": Vector2i(int(ls.aim[0]), int(ls.aim[1]))}
	await _execute_ability(user, cd, tg, int(ls.get("x", 0)))


## Spellstrike: a Spell attack you know delivered as a melee attack (its AP and mana; no opportunity
## attacks; not casting).
func _spellstrike(user: Dictionary, targets: Array) -> void:
	var a := abl()
	var opts := []
	for cd in a.list_for(user):
		if a.has_kw(cd, "Spell") and not a.spec(cd).get("attack", {}).is_empty() and a.check(user, cd).ok:
			opts.append(cd)
	if opts.is_empty() or targets.is_empty():
		_log("   [color=#%s]Spellstrike: no Spell attack you can pay for.[/color]" % C_BAD.to_html(false))
		return
	var pick: Dictionary = opts[0]
	if opts.size() > 1 and not _auto_for(user):
		var id := await _ask_for(user, "Spellstrike", "Which Spell do you strike with?", opts.map(func(o): return {"id": str(o.id), "label": "%s (%s)" % [o.name, _cost_text(o)]}))
		for o in opts:
			if str(o.id) == id:
				pick = o
	var copy: Dictionary = pick.duplicate(true)
	copy.range_ft = Abilities.R_WEAPON_MELEE
	copy.keywords = (copy.keywords as Array).filter(func(k): return k != "Spell")    # not treated as casting
	copy.spellstrike = true
	_log("   Spellstrike: %s delivered in melee." % pick.name)
	busy = false
	await _execute_ability(user, copy, targets, 0)


## Cut Magic: a Heavy attack (Overcharge 1 AP: Precise) against a temporary magic effect on the
## target; at or above the effect's Potency it's removed.
func _cut_magic(user: Dictionary, ab: Dictionary, targets: Array) -> void:
	var c := cmb()
	for tgt in targets:
		var ms: Array = c.magic_effects(tgt)
		if ms.is_empty():
			_log("   %s has no temporary magic effect to cut." % tgt.name)
			continue
		var m: Dictionary = ms[0]
		if ms.size() > 1 and not _auto_for(user):
			var i := int(await _ask_for(user, str(ab.name), "Which effect on %s?" % tgt.name, range(ms.size()).map(func(k): return {"id": str(k), "label": ms[k].label})))
			m = ms[i]
		var kind := "heavy"
		if int(user.get("ap", 0)) >= 1 and c.active() and not _auto_for(user):
			if await _ask_for(user, str(ab.name), "Overcharge: spend 1 more AP for a Precise attack?", [{"id": "no", "label": "Heavy"}, {"id": "yes", "label": "Precise (+1 AP)"}]) == "yes":
				cmb().spend_ap(user, 1)     # PRIVATE BUILD 2026-12-18 (rules bugs; code: Opus): paid AP (Laceration)
				kind = "precise"
		var src := state.token(int(m.src))
		var pot := c.potency_of(src if not src.is_empty() else tgt)
		var r := c.roll_attack(user, kind, _weapon_of(user))
		var ok := int(r.accuracy) >= pot
		_log("   %s cuts at %s: d20 [%d] %+d = [b]%d[/b] vs Potency %d — %s" % [user.name, m.label, r.d20, r.acc_bonus, r.accuracy, pot, "removed" if ok else "it holds"])
		if ok:
			for l in c.remove_magic(tgt, m):
				_log(l)


## After an attack: Blood Frenzy (heal half the unarmed damage dealt), Vital Flurry (the defender
## strikes its marked target when attacked).
func _after_attack_hooks(att: Dictionary, def: Dictionary, res: Dictionary, rr := {}) -> void:
	var c := cmb()
	var w := _weapon_of(att)
	var melee := not bool(w.get("ranged", false))
	var dmg := int(res.get("damage", 0)) if res.get("hit", false) else 0
	if dmg > 0 and melee and str(w.get("name", "")) == "Unarmed" and (att.get("effects", []) as Array).any(func(e): return str(e.get("id", "")) == "inexorable-shadow-stance"):
		# Inexorable Shadow Stance: the same Light / Heavy roll as true damage to you and extra to it
		var sexpr := str(c.profile(att).light.dmg)
		var sr := int(dice.roll_expr(sexpr).total)
		if c.has_cond(att, "focused_power"):
			c.remove_condition(att, "focused_power")
			sr = Dice.max_expr(sexpr)
		_log("   Inexorable Shadow: %d more damage, %d to %s." % [sr, sr, att.name])
		for l in c.apply_damage(def, sr, true):
			_log(l)
		for l in c.apply_damage(att, sr, true):
			_log(l)
	if dmg > 0 and melee and c.has_flag(att, "plaguebringer"):
		for pn in ["toxic", "wyvern_poison", "poisoned"]:
			if c.has_cond(att, pn) and not c.has_cond(def, pn):
				for l in c.add_condition(def, pn, c.cond_value(att, pn), {}, int(att.id)):
					_log(l)
	if res.get("hit", false) and c.has_flag(att, "tengu") and "fiend" in str(c._type_of(def)).to_lower():
		for l in c.add_condition(def, "silvered", 0, c.until_start_of(int(att.id)), int(att.id)):
			_log(l)
	if dmg > 0 and melee and c.has_cond(att, "forward_momentum") and c.alive(def):
		var dc0 := TableState.cell_of(def)
		for l in abl()._knockback(att, def, 5):
			_log(l)
		if TableState.cell_of(def) != dc0 and state.can_place(int(att.id), dc0, BattleMap.size_cells(att.size)):
			att.cell = [dc0.x, dc0.y]
			_log("   %s follows through." % att.name)
		_rebuild_tokens()
	if dmg > 0 and melee and abl().list_for(att).any(func(cd): return str(cd.id) == "helix-siphon") and "chimera" in str(c._type_of(def)).to_lower() and int(att.get("mana", 0)) >= 1:
		var cards: Array = abl().list_for(def).filter(func(cd): return cd.kind != "interlude")
		if not cards.is_empty() and (_auto_for(att) or await _ask_for(att, "Helix Siphon", "Copy a gene from %s (1 mana)?" % def.name, [{"id": "yes", "label": "Copy"}, {"id": "no", "label": "No"}]) == "yes"):
			att.mana = int(att.mana) - 1
			var gk: Dictionary = cards[0]
			if cards.size() > 1 and not _auto_for(att):
				var gid := await _ask_for(att, "Helix Siphon", "Which ability's gene?", cards.map(func(o): return {"id": str(o.id), "label": str(o.name)}))
				for o in cards:
					if str(o.id) == gid:
						gk = o
			var gs: Array = att.get("genes", [])
			gs.append(str(gk.id))
			att.genes = gs
			_log("   %s copies a gene: %s." % [att.name, gk.name])
	var killed: bool = bool(def.get("dead", false)) or (int(def.get("hp", 1)) <= 0 and not res.get("was_down", false))
	if killed and res.get("hit", false):
		att.killed_round = int(state.combat.get("round", 0))
		# Eternal Mirane Cage: an ally's killing blow becomes an ice prison
		for fm in state.tokens:
			if not Combat.hostile(fm, def) or not c.alive(fm) or int(fm.get("mana", 0)) < 1 or Combat.hostile(fm, att):
				continue
			if not abl().list_for(fm).any(func(cd): return str(cd.id) == "eternal-mirane-cage"):
				continue
			if _auto_for(fm) or await _ask_for(fm, "Eternal Mirane Cage", "Encase %s in ice instead of killing them (1 mana)?" % def.name, [{"id": "yes", "label": "Encase"}, {"id": "no", "label": "No"}]) == "yes":
				fm.mana = int(fm.mana) - 1
				def.erase("dead")
				def.erase("downed")
				def.hp = -int(def.get("max_hp", 1)) + 1
				c.add_condition(def, "ice_cage", 0, {}, int(fm.id))
				c.add_condition(def, "root", 0, {}, int(fm.id))
				_log("   %s is sealed in Mirane ice." % def.name)
				break
		if c.has_cond(att, "blood_frenzy") and abl().list_for(att).any(func(cd): return str(cd.id) == "feeding-frenzy") and not def.get("dead", false):
			var vb := abl().list_for(att).filter(func(cd): return str(cd.id) == "vampire-bite")
			if not vb.is_empty():
				var fc: Dictionary = (vb[0] as Dictionary).duplicate(true)
				fc.ap = 0
				fc.rp = 0
				fc.kind = "reaction"
				_log("   Feeding Frenzy: %s bites the fallen %s." % [att.name, def.name])
				def.hp = maxi(int(def.hp), 0)
				await _execute_ability(att, fc, [def], 0)
	if c.has_cond(att, "blood_frenzy") and res.get("hit", false) and int(res.get("damage", 0)) > 0 and str(_weapon_of(att).get("name", "")) == "Unarmed":
		for l in c.heal(att, int(res.damage) / 2):
			_log(l)
	if c.has_cond(def, "vital_flurry") and c.alive(def):
		var mk := state.token(int(c.cond_value(def, "vital_flurry")))
		if not mk.is_empty() and c.alive(mk):
			_log("   Vital Flurry: %s slashes at %s." % [def.name, mk.name])
			var roll := c.roll_attack(def, "light", _weapon_of(def))
			var rv := await _choose_reaction(def, mk, roll, "none")
			var r2 := c.resolve(def, mk, roll, str(rv.reaction), "none", rv.extra)
			for l in r2.lines:
				_log(l)
			if r2.hit and int(r2.damage) > 0:
				for l in c.heal(def, 4):
					_log(l)


# ---------------------------------------------------------------- senses and exploration (0.20)

func _clear_fog_around(t: Dictionary, ft: int) -> void:
	var tc := TableState.cell_of(t)
	var r := ft / BattleMap.FEET
	var n := 0
	for dx in range(-r, r + 1):
		for dy in range(-r, r + 1):
			var cc := tc + Vector2i(dx, dy)
			if state.fogged(cc):
				state.set_fog(cc, false)
				n += 1
	if n > 0:
		_rebuild_fog()


## Snatch: when someone uses Interact with an object, an enemy next to them with Snatch takes it.
func _snatch_offer(t: Dictionary, handled := []) -> void:
	var c := cmb()
	for s in state.tokens:
		if not Combat.hostile(s, t) or not c.alive(s) or c.distance_ft(s, t) > 5:
			continue
		if not abl().list_for(s).any(func(cd): return str(cd.id) == "snatch"):
			continue
		if not _auto_for(s) and await _ask_for(s, "Snatch", "%s is handling an object. Snatch it?" % t.name, [{"id": "yes", "label": "Snatch"}, {"id": "no", "label": "No"}]) != "yes":
			continue
		var ch: Character = characters.get(int(t.id))
		if ch == null or ch.items.is_empty():
			_log("   %s snatches what %s was holding." % [s.name, t.name])
			return
		# a weapon being drawn or sheathed is the object; "If you can hold [it] in one hand, you steal it"
		var ids: Array = ch.items.keys() if handled.is_empty() else handled.filter(func(i): return not CharacterBuilder.EquipmentSlots.two_hands(rd.find("items", "itemId", i)))
		if ids.is_empty():
			return
		var iid := str(ids[0])
		if ids.size() > 1 and not _auto_for(s):
			iid = await _ask_for(s, "Snatch", "Which object (one-handed)?", ids.map(func(k): return {"id": str(k), "label": str(rd.find("items", "itemId", str(k)).get("name", k))}))
		adjust_character(t, 0, 0, 0, {iid: -1})
		if characters.has(int(s.id)):
			adjust_character(s, 0, 0, 0, {iid: 1})
		_log("   %s snatches the %s from %s." % [s.name, rd.find("items", "itemId", iid).get("name", iid), t.name])
		return


## A question for the GM (Receive Oracle, Mind's Eye, Speak with Dead, Astral Projection, Track):
## the player types it; it goes to the log for the GM and, with the AI GM on, to the AI GM.
func _ask_gm(user: Dictionary, title: String, prompt: String) -> void:
	var q := prompt
	if not _auto_for(user):
		var v: VBoxContainer = _open_modal(title)
		v.add_child(_rich(prompt))
		var e := LineEdit.new()
		e.placeholder_text = "Your question(s)"
		v.add_child(e)
		var done := [false]
		v.add_child(_button("Ask", func():
			done[0] = true
			_close_modal()))
		while not done[0] and is_instance_valid(e):
			await get_tree().process_frame
		q = e.text if is_instance_valid(e) and e.text != "" else prompt
	_log("[b]%s[/b] — %s: [i]%s[/i]  [color=#%s](GM: answer this)[/color]" % [user.name, title, q, C_DIM.to_html(false)])
	if ai_gm != null and ai_gm.enabled():
		ai_gm.declare(str(user.name), "%s: %s" % [title, q])


func _sense_ability(user: Dictionary, ab: Dictionary, what: String, targets: Array) -> void:
	var c := cmb()
	var tgt: Dictionary = targets[0] if not targets.is_empty() else user
	match what:
		"glow":
			if c.has_cond(user, "glowing"):
				c.remove_condition(user, "glowing")
				_log("   %s's light goes out." % user.name)
			else:
				c.add_condition(user, "glowing", 30, {}, int(user.id))
				_log("   %s glows (light 30 ft)." % user.name)
			_rebuild_tokens()
		"solar_dim":
			user.solar_radius = 5 if int(user.get("solar_radius", 60)) > 5 else 60
			_log("   %s's radiance: %d ft." % [user.name, int(user.solar_radius)])
			_rebuild_tokens()
		"warmth":
			user.warmth_off = not bool(user.get("warmth_off", false))
			_log("   %s's warmth is %s." % [user.name, "off" if user.warmth_off else "on (30 ft)"])
		"psychometry":
			# touch a door: the room behind it is revealed (fog lifted) and the auras inside are read
			var door := c._door_next_to(user)
			var start := door if door.x >= 0 else TableState.cell_of(user)
			var seen := {}
			var open := [start]
			while not open.is_empty() and seen.size() < 400:
				var cc: Vector2i = open.pop_back()
				if seen.has(cc) or not state.map.in_bounds(cc):
					continue
				var tt := state.map.terrain(cc)
				if tt == BattleMap.T.WALL or (tt == BattleMap.T.DOOR and cc != start):
					continue
				seen[cc] = true
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					open.append(cc + d)
			for cc in seen:
				state.set_fog(cc, false)
			_rebuild_fog()
			var auras := []
			for o in state.tokens:
				if seen.has(TableState.cell_of(o)) and int(o.id) != int(user.id) and c.alive(o):
					var rk := str(c.profile(o).rank)
					auras.append({"grunt": "a faint light", "heroic": "a bright light", "boss": "a blinding light", "pc": "a bright light"}.get(rk, "a light"))
			_log("   %s reads the room: %d squares%s." % [user.name, seen.size(), (" — auras: " + ", ".join(auras)) if not auras.is_empty() else ", no living auras"])
		"blackbird":
			var dr: Dictionary = state.add_token({"name": "%s's Blackbird" % user.name, "kind": "drone", "side": str(user.side), "cell": user.cell.duplicate(),
				"size": "Tiny", "hp": 1, "max_hp": 1, "speed": 60, "color": "#303030"})
			var sc := state.free_cell_near(TableState.cell_of(user))
			dr.cell = [sc.x, sc.y]
			dr.flying = true
			dr.scout_radius = 30
			dr.untargetable = true
			dr.summoned_by = int(user.id)
			_clear_fog_around(dr, 30)
			_log("   %s launches the Blackbird (move it like a token: it lifts the fog 30 ft around it)." % user.name)
			_rebuild_tokens()
		"tap_cracker":
			var best := Vector2i(-1, -1)
			for y in state.map.height:
				for x in state.map.width:
					var cc2 := Vector2i(x, y)
					if state.map.terrain(cc2) in [BattleMap.T.DOOR, BattleMap.T.DOOR_OPEN] and c.distance_ft(user, {"cell": [x, y], "size": "Medium"}) <= 45:
						if best.x < 0 or c.distance_ft(user, {"cell": [x, y], "size": "Medium"}) < c.distance_ft(user, {"cell": [best.x, best.y], "size": "Medium"}):
							best = cc2
			if best.x < 0:
				_log("   No door within 45 ft.")
				return
			var was := state.map.terrain(best)
			state.map.set_terrain(best, BattleMap.T.DOOR_OPEN if was == BattleMap.T.DOOR else BattleMap.T.DOOR)
			_rebuild_map()
			_log("   %s %s a door from afar." % [user.name, "opens" if was == BattleMap.T.DOOR else "closes"])
		"sense_magic":
			var found := []
			for o in state.tokens:
				if c.distance_ft(user, o) <= 60:
					for m in c.magic_effects(o):
						found.append("%s on %s" % [m.label, o.name])
			for z in state.zones:
				if Combat._magic_kw(z.get("kw", []), "magic") and not bool(z.get("hidden_ward", false)):
					found.append(str(z.name))
			_log("   %s senses magic within 60 ft: %s." % [user.name, ", ".join(found) if not found.is_empty() else "nothing active"])
		"decipher":
			var effs := []
			for o in state.tokens:
				for m in c.magic_effects(o):
					effs.append(m.label + " on " + str(o.name))
			for z in state.zones:
				if Combat._magic_kw(z.get("kw", []), "magic"):
					effs.append(str(z.name))
			if effs.is_empty():
				_log("   No magic effect in sight to decipher.")
				return
			var pick := str(effs[0]) if effs.size() == 1 or _auto_for(user) else await _ask_for(user, str(ab.name), "Which effect?", effs.map(func(e): return {"id": str(e), "label": str(e)}))
			var ev := {"name": "Decipher: %s" % pick, "hp": 3, "hazard": 3, "dc": 15, "initiative": 0, "description": "Understand the magic (tier 1 bounded fields can be disabled)."}
			c.add_event(ev)
			_log("   %s starts a skill challenge: %s (Events, DC 15)." % [user.name, ev.name])
		"track":
			for l in c.add_condition(user, "tracking", 0, {}, int(user.id)):
				_log(l)
			_log("   %s finds the tracks that aren't hidden and follows them at normal speed, no checks needed (GM: show the trail)." % user.name)
		"oracle":
			await _ask_gm(user, "Receive Oracle", "Up to three yes-or-no questions; the GM answers with a vision.")
		"minds_eye":
			await _ask_gm(user, "Mind's Eye", "What is the best course of action right now?")
		"speak_dead":
			await _ask_gm(user, "Speak with Dead", "Who are you calling, and what do you ask?")
		"astral":
			await _ask_gm(user, "Astral Projection", "You arrive between worlds. Which Eidolon do you seek?")
		"lifesense", "soulmate":
			var sm := state.token(int(user.get("soulmate", -1)))
			if sm.is_empty() or what == "soulmate":
				var allies: Array = state.tokens.filter(func(o): return int(o.id) != int(user.id) and not Combat.hostile(o, user) and str(o.get("kind", "")) == "pc")
				if allies.is_empty():
					_log("   No soulmate at the table.")
					return
				var sid := int(allies[0].id) if allies.size() == 1 or _auto_for(user) else int(await _ask_for(user, "Soulmate", "Who is your Soulmate?", allies.map(func(o): return {"id": str(o.id), "label": str(o.name)})))
				user.soulmate = sid
				sm = state.token(sid)
				if characters.has(int(user.id)):
					var shs := sheet_of(user).duplicate(true)
					shs.soulmate = str(sm.name)
					store_sheet(user, shs)
			var dv := Vector2(TableState.cell_of(sm) - TableState.cell_of(user))
			var dirs := ["east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east"]
			var di := posmod(roundi(dv.angle() / (PI / 4.0)), 8)
			var pm := c.profile(sm)
			_log("   %s senses %s: %s%s; %d / %d HP, %d mana, %d RP." % [user.name, sm.name, dirs[di] if dv.length() > 0 else "right here",
				(" %d ft away" % c.distance_ft(user, sm)) if c.distance_ft(user, sm) <= 300 else " (far)", int(sm.hp), int(sm.max_hp), int(sm.get("mana", 0)), c.rp_now(sm)])
		"mind_link":
			for o in targets.slice(0, 5):
				for l in c.add_condition(o, "mind_link", 0, {}, int(user.id)):
					_log(l)
			_log("   Linked minds can talk freely (use whispers); %s's max mana is 1 lower while it lasts." % user.name)
		"mercenary":
			var mercs := {"Archer": [250, "archer"], "Acolyte": [750, "acolyte"], "Tank": [500, "tank"], "Apprentice": [750, "apprentice"], "Rogue": [200, "rogue"], "Brute": [200, "brute"]}
			var opts := mercs.keys().map(func(k): return {"id": k, "label": "%s (%d Clim / week)" % [k, int(mercs[k][0])]})
			var mk := "Brute" if _auto_for(user) else await _ask_for(user, "Lord of Mercenary", "Hire whom?", opts)
			var mt := add_monster(str(mercs[mk][1]), str(user.side))
			if mt.is_empty():
				mt = add_custom_enemy({"name": mk, "type": "Mercenary", "hp": "30", "evasion": "10 / 10", "guard": "2 / 2", "ap": "4", "rp": "2", "focus": "3", "power": "3",
					"agility": "3", "toughness": "3", "movementSpeed": "30ft", "lightAttack": "+3 Accuracy, 2d4+3", "heavyAttack": "+3 Accuracy, 4d6+6", "initiative": "+1"}, str(user.side))
			mt.name = "%s (mercenary)" % mt.name
			mt.mercenary_of = int(user.id)
			mt.summoned_by = int(user.id)
			var cell := state.free_cell_near(TableState.cell_of(user))
			mt.cell = [cell.x, cell.y]
			adjust_character(user, 0, 0, -int(mercs[mk][0]), {})
			_log("   %s hires a %s (%d Clim for the first week)." % [user.name, mk, int(mercs[mk][0])])
			_rebuild_tokens()
		"vip":
			var vl: Array = user.get("vips", [])
			if not vl.has(int(tgt.id)):
				vl.append(int(tgt.id))
			user.vips = vl
			_log("   %s is now also %s's VIP." % [tgt.name, user.name])
		"take_cover":
			# Take Cover!: low cover in a 20x20 ft area is high cover for your side until your next turn
			var tc := TableState.cell_of(tgt)
			var changed := []
			for dx in range(-2, 2):
				for dy in range(-2, 2):
					var cc3 := tc + Vector2i(dx, dy)
					if state.map.in_bounds(cc3) and state.map.terrain(cc3) == BattleMap.T.LOW_COVER:
						state.map.set_terrain(cc3, BattleMap.T.HIGH_COVER)
						changed.append([cc3.x, cc3.y, BattleMap.T.LOW_COVER])
			if not changed.is_empty():
				state.placed.append({"name": "Take Cover! (until %s's next turn)" % user.name, "cells": changed})
				_rebuild_map()
			_log("   %d squares of low cover become high cover (clear them from the list at %s's next turn)." % [changed.size(), user.name])
		"rewind":
			var snap: Dictionary = user.get("rewind_snap", {})
			if snap.is_empty():
				_log("   Nothing to rewind.")
				return
			for o in state.tokens:
				var old: Dictionary = (snap.tokens as Dictionary).get(str(o.id), {})
				for k in ["hp", "temp_hp", "mana", "ap", "rp", "cell", "conditions", "used", "dead", "downed", "prone", "hands", "drawn", "free_draws", "dropped", "disarmed_of"]:
					if old.has(k):
						o[k] = old[k].duplicate(true) if typeof(old[k]) in [TYPE_DICTIONARY, TYPE_ARRAY] else old[k]
					else:
						o.erase(k)
			state.zones = (snap.zones as Array).duplicate(true)
			user.erase("rewind_snap")
			var enc: Array = user.get("enc_used", [])
			enc.append("secret")
			user.enc_used = enc
			_log("   [b]%s rewinds time[/b] to before their last action." % user.name)
			_rebuild_tokens()
			_draw_zones()
		"armory":
			var chs: Character = characters.get(int(user.id))
			if chs == null or chs.items.is_empty():
				return
			var ids: Array = chs.items.keys()
			var iid := str(ids[0]) if _auto_for(user) else await _ask_for(user, str(ab.name), "Send which item to the Dimensional Armory?", ids.map(func(k): return {"id": str(k), "label": str(rd.find("items", "itemId", str(k)).get("name", k))}))
			var sh := sheet_of(user).duplicate(true)
			var arm: Dictionary = sh.get("armory", {})
			arm[iid] = int(arm.get(iid, 0)) + 1
			sh.armory = arm
			store_sheet(user, sh)
			adjust_character(user, 0, 0, 0, {iid: -1})
			_log("   The %s vanishes into %s's Dimensional Armory." % [rd.find("items", "itemId", iid).get("name", iid), user.name])


## Before a creature's own action: a snapshot for Secret Art: Rewind.
func _rewind_snapshot(user: Dictionary) -> void:
	if not abl().list_for(user).any(func(cd): return str(cd.id) == "secret-art--rewind"):
		return
	var toks := {}
	for o in state.tokens:
		toks[str(o.id)] = o.duplicate(true)
	user.rewind_snap = {"tokens": toks, "zones": state.zones.duplicate(true)}


# ---------------------------------------------------------------- one-off abilities (0.19)

## After a token moves: Zhen Jiao (moved toward whom), Hide in Shadows (shadows ride along), Chase the
## Horizon (the chaser falls back and shoots), traps (an enemy came within 20 ft).
func _move_hooks(t: Dictionary, from_cell: Vector2i, ft: int, cost: int) -> void:
	var c := cmb()
	if int(t.get("scout_radius", 0)) > 0:
		_clear_fog_around(t, int(t.scout_radius))       # the Blackbird drone sees what's around it
	var fake := {"cell": [from_cell.x, from_cell.y], "size": t.size}
	t.last_move_ft = ft
	t.last_move_toward = state.tokens.filter(func(o): return Combat.hostile(o, t) and c.alive(o) and c.distance_ft(t, o) < c.distance_ft(fake, o)).map(func(o): return int(o.id))
	for s in state.tokens:
		if c.has_cond(s, "in_shadow") and int(c.cond_value(s, "in_shadow")) == int(t.id):
			var sc := state.free_cell_near(TableState.cell_of(t))
			s.cell = [sc.x, sc.y]
	for ch_ in state.tokens.duplicate():
		if not c.has_cond(ch_, "chase") or int(c.cond_value(ch_, "chase")) != int(t.id) or not c.alive(ch_):
			continue
		var away := Vector2(TableState.cell_of(ch_) - TableState.cell_of(t)).normalized()
		var steps := mini(ft, c.speed_of(ch_)) / BattleMap.FEET
		var at := TableState.cell_of(ch_)
		for i in steps:
			var nx := at + Vector2i(roundi(away.x), roundi(away.y))
			if not state.can_place(int(ch_.id), nx, BattleMap.size_cells(ch_.size)):
				break
			at = nx
		ch_.cell = [at.x, at.y]
		var mt := state.mount_of(ch_)
		if not mt.is_empty():
			mt.cell = [at.x, at.y]
		_log("   %s keeps the distance (Chase the Horizon)." % ch_.name)
		for i in maxi(1, cost):
			var rr := c.roll_attack(ch_, "light", _weapon_of(ch_))
			var rx := await _choose_reaction(ch_, t, rr, c.cover_between(ch_, t))
			for l in c.resolve(ch_, t, rr, str(rx.reaction), c.cover_between(ch_, t), rx.extra).lines:
				_log(l)
	_rebuild_tokens()
	# traps (Place Trap / Ambush Trapper)
	for tp in state.tokens:
		var traps: Array = tp.get("traps", [])
		if traps.is_empty() or not Combat.hostile(tp, t) or not c.alive(tp) or c.distance_ft(tp, t) > 20 or not c.alive(t):
			continue
		var opts := [{"id": "no", "label": "Not now"}]
		var cx: bool = traps.has("complex")
		for o in [["log", "Log Swing: Light damage, knocked back 20 ft"], ["snare", "Snare: stops and falls prone"]]:
			opts.append({"id": o[0], "label": o[1]})
		if cx:
			opts.append({"id": "net", "label": "Net: rooted in the air until 15 damage frees it"})
			opts.append({"id": "pit", "label": "Pitfall: falls 20 ft"})
		var pick := "log" if _auto_for(tp) else await _ask_for(tp, "Trap", "[b]%s[/b] comes within 20 ft of [b]%s[/b]. Spring a trap?" % [t.name, tp.name], opts)
		if pick == "no":
			continue
		traps.erase("complex" if pick in ["net", "pit"] else ("simple" if traps.has("simple") else "complex"))
		tp.traps = traps
		_log("   [b]%s[/b] springs a trap on %s:" % [tp.name, t.name])
		match pick:
			"log":
				var lr := c.roll_attack(tp, "light", {"two_handed": false}, {"dtype": "physical"})
				lr.sure_hit = true
				for l in c.resolve(tp, t, lr, "none", "none", {}).lines:
					_log(l)
				for l in abl()._knockback(tp, t, 20):
					_log(l)
			"snare":
				t.stop_move = true
				for l in c.add_condition(t, "prone"):
					_log(l)
			"net":
				for l in c.add_condition(t, "root", 0, {}, int(tp.id)):
					_log(l)
				_log("   (the net has 15 HP: remove the Root when it's destroyed)")
			"pit":
				var hk := "%d,%d" % [TableState.cell_of(t).x, TableState.cell_of(t).y]
				state.heights[hk] = int(state.heights.get(hk, 0)) - 20
				for l in c.fall_damage(t, 20):
					_log(l)
		_rebuild_tokens()
		_draw_zones()


## Attacks From the Past: after a melee weapon attack, repeat it from a past-self token (1 RP).
func _past_self_repeat(att: Dictionary, def: Dictionary, kind: String) -> void:
	var c := cmb()
	if not c.active() or bool(_weapon_of(att).get("ranged", false)) or c.rp_now(att) < 1 or not c.alive(def):
		return
	if not abl().list_for(att).any(func(cd): return str(cd.id) == "attacks-from-the-past"):
		return
	var ps: Array = state.tokens.filter(func(o): return str(o.get("past_self_of", "")) == str(att.id) and c.distance_ft(o, def) <= int(c.profile(att).reach))
	if ps.is_empty():
		return
	if not _auto_for(att) and await _ask_for(att, "Attacks From the Past", "Repeat the attack on %s from your past self (1 RP)?" % def.name, [{"id": "yes", "label": "Repeat (1 RP)"}, {"id": "no", "label": "No"}]) != "yes":
		return
	att.rp = int(att.rp) - 1
	_log("   %s's past self strikes too." % att.name)
	var roll := c.roll_attack(att, kind, _weapon_of(att))
	var rr := await _choose_reaction(att, def, roll, "none")
	for l in c.resolve(att, def, roll, str(rr.reaction), "none", rr.extra).lines:
		_log(l)


## Lightning Lariat's run: walked like a move (opportunity attacks, zones, the hooks on a move), before
## the attack. Returns the feet covered, -1 if it was stopped on the way.
func _charge(t: Dictionary, path: Array[Vector2i]) -> int:
	if path.size() < 2:
		return 0
	var c := cmb()
	var from := TableState.cell_of(t)
	moving = true
	var end := await _walk_path(t, path)
	moving = false
	var walked := path.slice(0, path.find(end) + 1)
	var ft := (walked.size() - 1) * BattleMap.FEET
	t.prev_cell = [from.x, from.y]
	t.moved_ft = int(t.get("moved_ft", 0)) + ft
	_log("   %s runs %d ft in a straight line." % [t.name, ft])
	for l in c.after_move(t, "move") + c.zone_leave(t, walked) + c.zone_enter(t, from):
		_log(l)
	_draw_zones()
	if in_combat() and ft > 0:
		await _move_hooks(t, from, ft, 0)
	return ft if end == path[-1] and c.can_act(t) and c.alive(t) and not bool(t.get("downed", false)) else -1


## Starfall coming down at the start of its caster's turn (Combat.expire_zones marks it due): its
## attacks split evenly between the enemies in the area now. Called wherever a turn can begin.
func _stars_fall() -> void:
	var c := cmb()
	var a := abl()
	for z in state.zones.filter(func(o): return bool(o.get("due", false)) and o.has("stars")):
		state.zones.erase(z)
		var me := state.token(int(z.owner))
		var ab := Abilities.card(rd.find("abilities", "trueAbilityId", str(z.stars.ab)))
		if me.is_empty() or not c.alive(me):
			continue
		var was_busy := busy
		var prev_mask := _log_mask
		busy = true
		_log("[b]%s's %s comes down.[/b]" % [me.name, z.name])
		var hits := {}
		for i in int(z.stars.count):
			var foes: Array = state.tokens.filter(func(o): return c.alive(o) and Combat.hostile(me, o) and c.in_zone(z, o))
			if foes.is_empty():
				_log("   No enemy there: the stars hit the ground.")
				break
			var least: int = foes.map(func(o): return int(hits.get(int(o.id), 0))).min()
			foes = foes.filter(func(o): return int(hits.get(int(o.id), 0)) == least)      # "an equal amount of times if possible"
			_log_mask = foes.filter(func(o): return c.is_hidden_from(o, me) or state.hidden_from_players(o)).map(func(o): return str(o.name))
			var tgt: Dictionary = foes[0]
			if foes.size() > int(z.stars.count) - i and not _auto_for(me):
				# fewer stars than enemies left to hit: the caster chooses
				tgt = state.token(int(await _ask_for(me, str(z.name), "Where does star %d of %d fall?" % [i + 1, int(z.stars.count)],
					foes.map(func(o): return {"id": str(o.id), "label": "Someone unseen" if _log_mask.has(str(o.name)) else str(o.name)}))))
			hits[int(tgt.id)] = least + 1
			await _star(me, tgt, ab, z)
		_log_mask = prev_mask
		busy = was_busy
	_draw_zones()


## One of Starfall's Light attacks: from above (no cover), answered like any attack.
func _star(me: Dictionary, tgt: Dictionary, ab: Dictionary, z: Dictionary) -> void:
	var c := cmb()
	var a := abl()
	var ev := await reax().window({"kind": "attacked", "actor": me, "subjects": [tgt], "ranged": true, "ab": ab,
		"label": "A star of [b]%s[/b]'s [b]%s[/b] falls on [b]%s[/b]." % [me.name, z.name, tgt.name],
		"valid": func(s: Dictionary) -> bool: return c.in_zone(z, s)})
	if not c.alive(tgt) or not c.in_zone(z, tgt):
		_log("   %s is no longer there: the star hits the ground." % tgt.name)
		reax().close(ev)
		return
	var w := a.weapon_for(me, ab, _weapon_of(me))
	var mods := a.attack_mods(me, ab, w)
	mods.dtype = a.damage_type(ab, me)
	var roll := c.roll_attack(me, str(a.spec(ab).attack.kind), w, mods)
	if z.stars.get("extra_light", false):
		roll.damage = int(roll.damage) + int(a.eval_expr("light", me).value)      # Lengthened Incantation at the cast
	if z.stars.get("true_dmg", false):
		roll.full_pierce = true
	var tr := await _attack_tricks(me, tgt, roll, "none")
	if not tr.get("negated", false):
		tgt = tr.get("target", tgt)
		var rr := await _choose_reaction(me, tgt, roll, "none")
		await _crit_tricks(me, tgt, roll, rr, "none")
		var res := c.resolve(me, tgt, roll, str(rr.reaction), "none", rr.extra)
		for l in res.lines:
			_log(l)
		res = await _fix_miss(me, tgt, roll, rr, res, "none")
		await _miss_tricks(me, tgt, roll, res)
		await reax().after_attack(me, tgt, roll, rr, res, {"multi": true, "keywords": ab.keywords})
	reax().close(ev)


## The start of a creature's turn: its Alchemic Barrage II fires on the marked target (a Light attack per
## party member, +10 accuracy) then marks another; Claw Drill sidesteps to the mark and slashes twice.
func _turn_start_marks(cur: int) -> void:
	var c := cmb()
	var me := state.token(cur)
	if me.is_empty():
		return
	for o in state.tokens.duplicate():
		for mk in ["barrage_mark", "drill_mark"]:
			if not c.has_cond(o, mk) or int(c.conds(o)[mk].get("source", -1)) != cur:
				continue
			c.remove_condition(o, mk)
			if not c.alive(o):
				continue
			if mk == "drill_mark":
				var sc := state.free_cell_near(TableState.cell_of(o), BattleMap.size_cells(me.size))
				me.cell = [sc.x, sc.y]
				_log("   %s drills in at %s." % [me.name, o.name])
			var n := 2 if mk == "drill_mark" else state.tokens.filter(func(p): return str(p.get("side", "")) == "party" and str(p.get("kind", "")) == "pc" and c.alive(p)).size()
			for i in maxi(1, n):
				var rr := c.roll_attack(me, "light", _weapon_of(me), {"acc_mod": 10 if mk == "barrage_mark" else 0})
				var rx := await _choose_reaction(me, o, rr, "none")
				for l in c.resolve(me, o, rr, str(rx.reaction), "none", rx.extra).lines:
					_log(l)
			if mk == "barrage_mark":
				var foes: Array = state.tokens.filter(func(p): return Combat.hostile(p, me) and c.alive(p))
				if not foes.is_empty():
					c.add_condition(foes[c.dice.roll(1, foes.size()).total - 1], "barrage_mark", 0, {}, cur)
	_rebuild_tokens()


## First Response (Second Wind on an ally, +1d6) / Graceful Service (an ally gets another conclusion action).
func _conclusion_for_ally(t: Dictionary, what: String) -> void:
	var c := cmb()
	var allies: Array = state.tokens.filter(func(o): return int(o.id) != int(t.id) and not Combat.hostile(o, t) and c.alive(o) and str(o.get("kind", "")) == "pc")
	if allies.is_empty():
		return
	var aid := int(allies[0].id) if allies.size() == 1 else int(await _ask_for(t, "Conclusion", "For whom?", allies.map(func(o): return {"id": str(o.id), "label": str(o.name)})))
	var al := state.token(aid)
	(state.combat.concluded as Array).append(int(t.id))
	if what == "graceful":
		al.extra_conclusion = int(al.get("extra_conclusion", 0)) + 1
		_log("[b]%s[/b] helps %s: one more conclusion action for them." % [t.name, al.name])
	else:
		var r := dice.roll(4, 4)
		var d := dice.roll(1, 6)
		var tot := int(r.total) + int(d.total) + (3 if c.has_flag(t, "demonblood") else 0)
		_log("[b]%s[/b] gives %s a Second Wind (First Response): %d." % [t.name, al.name, tot])
		for l in c.heal(al, tot):
			_log(l)
	_after_combat_change()


## Long lists (Within This Ink, Always Prepared): first a letter, then the entry.
func _ask_long(t: Dictionary, title: String, items: Array) -> String:
	if items.is_empty():
		return ""
	if items.size() <= 20:
		return await _ask_for(t, title, "Choose:", items)
	var letters := []
	for it in items:
		var l0 := str(it.label).substr(0, 1).to_upper()
		if not letters.has(l0):
			letters.append(l0)
	letters.sort()
	var lt := await _ask_for(t, title, "Starts with:", letters.map(func(l): return {"id": l, "label": l}))
	var sub := items.filter(func(it): return str(it.label).substr(0, 1).to_upper() == lt)
	return await _ask_for(t, title, "Choose:", sub.slice(0, 40))


func _blade_token(user: Dictionary, nm: String) -> Dictionary:
	var p := cmb().profile(user)
	var b := add_custom_enemy({"name": nm, "type": "Summoned weapon (Fluttering Blade)", "hp": "1", "evasion": "%d / %d" % [7 + int(p.agility), 7 + int(p.agility)],
		"guard": "0 / 0", "ap": "2", "rp": "0", "focus": str(p.focus), "power": str(p.power), "agility": str(p.agility), "toughness": "0", "movementSpeed": "30ft",
		"lightAttack": "%+d Accuracy, %s" % [int(p.light.acc), str(p.light.dmg)], "heavyAttack": "%+d Accuracy, %s" % [int(p.heavy.acc), str(p.heavy.dmg)], "initiative": "+0"}, str(user.side))
	var cell := state.free_cell_near(TableState.cell_of(user))
	b.cell = [cell.x, cell.y]
	b.summoned_by = int(user.id)
	if in_combat():
		for l in cmb().add_to_order(b, 0):
			_log(l)
	return b


func _odd_ability(user: Dictionary, ab: Dictionary, what: String, targets: Array, x: int, vars: Dictionary) -> void:
	var c := cmb()
	var tgt: Dictionary = targets[0] if not targets.is_empty() else user
	match what:
		"reload":
			user.erase("shell_spent")
			_log("   %s reloads the artifices." % user.name)
		"transmute_weapon":
			await _add_weapon(tgt, "basic")
		"take_off":
			var sts := owned_staffs(user)
			if sts.is_empty():
				_log("   [color=#%s]Take Off needs an Aerial Staff.[/color]" % C_BAD.to_html(false))
				return
			user.ap = int(user.get("ap", 0)) + 1      # (Encounter Start: no AP for the take-off)
			staff_fly(user, str(sts[0].item))
			if user.has("staff"):
				user.free_move = {"feet": c.speed_of(user) * 2, "sidestep": false}
				move_mode = "free"
		"armatae":
			var hp := 15 + 5 * int(c.profile(user).focus)
			var m := add_custom_enemy({"name": "Proto Armatae", "type": "Transmuted machine (mount)", "hp": str(hp), "evasion": "0 / 0", "guard": "4 / 4",
				"ap": "0", "rp": "0", "focus": str(c.profile(user).focus), "power": str(c.profile(user).power), "agility": "0", "toughness": "4", "movementSpeed": "%dft" % c.speed_of(user),
				"lightAttack": "%+d Accuracy, %s" % [int(c.profile(user).light.acc), str(c.profile(user).light.dmg)], "heavyAttack": "%+d Accuracy, %s" % [int(c.profile(user).heavy.acc), str(c.profile(user).heavy.dmg)], "initiative": "+0"}, str(user.side))
			m.kind = "mount"
			m.size = "Huge"
			m.custom.mount = {"speed": c.speed_of(user), "size": "Huge", "flying": false, "text": "Proto Armatae: uses your AP and RP; eject for 1 AP."}
			m.cell = user.cell.duplicate()
			m.rider = int(user.id)
			m.temp_hp = 20
			user.mount = int(m.id)
			for o in state.tokens:
				if int(o.id) != int(user.id) and int(o.id) != int(m.id) and c.distance_ft(m, o) <= 0:
					for l in abl()._knockback(m, o, 10):
						_log(l)
			_log("   %s rises inside a Proto Armatae (%d HP, a 20 HP shield)." % [user.name, hp])
			_rebuild_tokens()
		"unconventional":
			var dt := "physical"
			if not _auto_for(user):
				dt = await _ask_for(user, str(ab.name), "Its damage type for the next attack:", ["physical", "fire", "frost", "lightning", "wind", "earth", "water", "holy", "dark", "arcane"].map(func(d): return {"id": d, "label": d.capitalize()}))
			user.next_dtype = dt
		"gene":
			var gs: Array = user.get("genes", [])
			if gs.is_empty():
				_log("   [color=#%s]No gene to activate (Helix Siphon copies them).[/color]" % C_BAD.to_html(false))
				return
			var gid := str(gs[0])
			if gs.size() > 1 and not _auto_for(user):
				gid = await _ask_for(user, str(ab.name), "Which gene?", gs.map(func(g): return {"id": str(g), "label": str(g).replace("-", " ").capitalize()}))
			gs.erase(gid)
			user.genes = gs
			var ta: Array = user.get("temp_abilities", [])
			ta.append(gid)
			user.temp_abilities = ta
			user.gene_until = int(state.combat.get("round", 0)) + 2
			_log("   %s transforms: gains %s until the end of their next turn." % [user.name, gid.replace("-", " ").capitalize()])
		"golden":
			var cards: Array = abl().list_for(tgt).filter(func(cd): return cd.kind != "passive" and cd.kind != "interlude")
			if cards.is_empty():
				return
			var cid := str(cards[0].id)
			if cards.size() > 1 and not _auto_for(user):
				cid = await _ask_for(user, str(ab.name), "Copy which ability?", cards.map(func(o): return {"id": str(o.id), "label": str(o.name)}))
			var ta2: Array = user.get("temp_abilities", [])
			ta2.append(cid)
			user.temp_abilities = ta2
			_log("   %s copies %s (an Illusion) for this encounter." % [user.name, cid.replace("-", " ").capitalize()])
		"travelers_end":
			var on := (user.get("effects", []) as Array).filter(func(e): return str(e.get("id", "")) == str(ab.id))
			if on.is_empty():
				for l in abl().start_effect(user, ab, vars):
					_log(l)
				for l in c.add_condition(user, "travelers_end", 0, {}, int(user.id)):
					_log(l)
			else:
				# the finale: 1 RP and 5 mana, a Sure Hit Heavy attack on every enemy in the Mist (30 ft)
				if c.rp_now(user) < 1 or int(user.get("mana", 0)) < 5:
					_log("   [color=#%s]The finale needs 1 RP and 5 mana.[/color]" % C_BAD.to_html(false))
					return
				user.rp = int(user.rp) - 1
				user.mana = int(user.mana) - 5
				var back := 0
				for o in state.tokens.duplicate():
					if Combat.hostile(o, user) and c.alive(o) and c.distance_ft(user, o) <= 30:
						var hr := c.roll_attack(user, "heavy", {"two_handed": false})
						hr.sure_hit = true
						for l in c.resolve(user, o, hr, "none", "none", {}).lines:
							_log(l)
						if not c.alive(o):
							back += 1
				user.mana = int(user.mana) + mini(5, back)
				for e in on:
					(user.effects as Array).erase(e)
				c.remove_condition(user, "travelers_end")
				_log("   The traveler's song ends%s." % ((" (+%d mana)" % mini(5, back)) if back > 0 else ""))
		"bunshin":
			var cl: Dictionary = state.add_token({"name": "%s (body double)" % user.name, "kind": "clone", "side": str(user.side), "cell": user.cell.duplicate(),
				"size": str(user.size), "hp": int(user.hp), "max_hp": int(user.max_hp), "speed": c.speed_of(user), "color": str(user.get("color", "#888888"))})
			var sc := state.free_cell_near(TableState.cell_of(user))
			cl.cell = [sc.x, sc.y]
			cl.clone_of = int(user.id)
			cl.ap = int(user.get("ap", 0))
			_log("   %s makes a body double (shares HP, AP and RP; basic and Ninjutsu actions)." % user.name)
			_rebuild_tokens()
		"past_self":
			var ps: Dictionary = state.add_token({"name": "%s (past self)" % user.name, "kind": "marker", "side": str(user.side), "cell": user.cell.duplicate(),
				"size": str(user.size), "hp": 1, "max_hp": 1, "speed": 0, "color": "#9aa0b4"})
			ps.past_self_of = str(user.id)
			ps.untargetable = true
			_log("   %s leaves a past self here." % user.name)
			_rebuild_tokens()
		"traps":
			var opts := [{"id": "simple", "label": "1 minute: a Simple trap (Log Swing, Snare)"}, {"id": "complex", "label": "1 hour: any trap (also Net, Pitfall)"}]
			var k := "simple" if _auto_for(user) else await _ask_for(user, str(ab.name), "How long do you spend?", opts)
			var tl: Array = user.get("traps", [])
			if tl.size() >= 2:
				tl.pop_front()
			tl.append(k)
			user.traps = tl
			_log("   %s sets a trap (%s). It springs for 0 RP when an enemy comes within 20 ft." % [user.name, k])
		"ambush_trap":
			var tl2: Array = user.get("traps", [])
			tl2.append("complex")
			user.traps = tl2
			_log("   %s has an ambush trap ready." % user.name)
		"prepared_talisman":
			var ch: Character = characters.get(int(user.id))
			if ch == null or ch.talismans.is_empty():
				_log("   [color=#%s]No talisman to place.[/color]" % C_BAD.to_html(false))
				return
			var tid := str(ch.talismans[0])
			if ch.talismans.size() > 1 and not _auto_for(user):
				tid = await _ask_for(user, str(ab.name), "Place which talisman?", ch.talismans.map(func(s): return {"id": str(s), "label": str(rd.find("abilities", "trueAbilityId", str(s)).get("name", s))}))
			var tc := Abilities.card(rd.find("abilities", "trueAbilityId", tid))
			for l in abl().pay(user, tc, {}):
				_log(l)
			if Combat.hostile(user, tgt):
				var pr := c.roll_attack(user, "light", _weapon_of(user))
				var rx := await _choose_reaction(user, tgt, pr, "none")
				if not c.preview(user, tgt, pr, str(rx.reaction), "none", rx.extra).hit:
					_log("   %s avoids the talisman." % tgt.name)
					return
			var sheet := sheet_of(user).duplicate(true)
			var tl3: Array = sheet.get("talismans", [])
			tl3.erase(tid)
			sheet.talismans = tl3
			store_sheet(user, sheet)
			tgt.prepared_talisman = {"owner": int(user.id), "id": tid}
			_log("   A %s talisman is stuck on %s (trigger it for 0 RP from %s's panel)." % [tc.name, tgt.name, user.name])
		"within_ink":
			var items := []
			for e in rd.get_list("abilities"):
				if "Spell" in str(e.get("keywords", "")) and not "Secret Art" in str(e.get("keywords", "")) and not "Esoteric" in str(e.get("keywords", "")):
					items.append({"id": str(e.trueAbilityId), "label": str(e.name)})
			items.sort_custom(func(a1, b1): return str(a1.label) < str(b1.label))
			var sid := str(items[0].id) if _auto_for(user) else await _ask_long(user, str(ab.name), items)
			if sid == "":
				return
			var sc2 := Abilities.card(rd.find("abilities", "trueAbilityId", sid))
			_log("   %s draws a talisman of %s." % [user.name, sc2.name])
			busy = false
			await _use_ability(int(user.id), sc2)
		"always_prepared":
			var items2 := []
			for it in rd.get_list("items"):
				var cost := CharacterBuilder.leading_int(str(it.get("cost", "0")))
				if cost > 0 and cost <= 1000 and str(it.get("type", "")) in ["Equipment", "Adventuring Essentials", "Alchemy"]:
					items2.append({"id": str(it.itemId), "label": "%s (%d Clim)" % [it.name, cost], "cost": cost})
			items2.sort_custom(func(a1, b1): return str(a1.label) < str(b1.label))
			var iid := (str(items2[0].id) if not items2.is_empty() else "") if _auto_for(user) else await _ask_long(user, str(ab.name), items2)
			for it2 in items2:
				if str(it2.id) == iid:
					adjust_character(user, 0, 0, -int(it2.cost), {iid: 1})
					_log("   %s turns out to have bought a %s." % [user.name, it2.label])
		"blade":
			var bl := _blade_token(user, "Fluttering Blade")
			_log("   %s's weapon floats up as a Fluttering Blade (Evasion %d, 30 ft)." % [user.name, 7 + int(c.profile(user).agility)])
			_rebuild_tokens()
		"jade":
			for i in 5:
				_blade_token(user, "Illusory Fluttering Blade %d" % (i + 1))
			_log("   Five illusory blades spin around %s." % user.name)
			_rebuild_tokens()
		"shadow":
			if c.has_cond(user, "in_shadow"):
				c.remove_condition(user, "in_shadow")
				if c.has_cond(user, "hiding"):
					c.add_condition(user, "shadow_pierce", 0, c.until_end_of_this(int(user.id)), int(user.id))
				_log("   %s steps out of the shadow." % user.name)
			else:
				var sc3 := state.free_cell_near(TableState.cell_of(tgt))
				user.cell = [sc3.x, sc3.y]
				c.add_condition(user, "in_shadow", int(tgt.id), {}, int(user.id))
				_log("   %s slips into %s's shadow." % [user.name, tgt.name])
				_rebuild_tokens()
		"faithful":
			var uses := 1
			if int(user.get("ap", 0)) >= 2 and not _auto_for(user):
				if await _ask_for(user, str(ab.name), "Overcharge: 2 more AP for two free Shelters?", [{"id": "no", "label": "One"}, {"id": "yes", "label": "Two (+2 AP)"}]) == "yes":
					user.ap = int(user.ap) - 2
					uses = 2
			for l in c.add_condition(user, "faithful", uses, c.until_start_of(int(user.id)), int(user.id)):
				_log(l)
		"barrage":
			for l in c.add_condition(tgt, "barrage_mark", 0, {}, int(user.id)):
				_log(l)
		"drill":
			for l in c.add_condition(tgt, "drill_mark", 0, {}, int(user.id)):
				_log(l)
		"flare":
			var gas: Array = state.zones.filter(func(z): return int(z.owner) == int(user.id) and str(z.name) == str(ab.name))
			if gas.is_empty():
				_begin_terrain(user, ab, {"area": "15x15", "trigger": "none", "who": "all", "effects": []}, vars)
				pending_terrain.zone = {"area": "15x15", "trigger": "none", "who": "all", "effects": []}
				_log("   Explosive gas fills an area (use it again to ignite it).")
			else:
				for z in gas:
					for o in state.tokens.duplicate():
						if c.alive(o) and c.in_zone(z, o):
							var fr := c.roll_attack(user, "heavy", {"two_handed": false}, {"dtype": "fire"})
							fr.sure_hit = true
							for l in c.resolve(user, o, fr, "none", "none", {}).lines:
								_log(l)
					state.zones.erase(z)
				_log("   The gas explodes.")
				_draw_zones()
		"hallowed":
			var cells := []
			var uc := TableState.cell_of(user)
			for dx in range(-2, 3):
				for dy in range(-2, 3):
					cells.append([uc.x + dx, uc.y + dy])
			var z := _zone_from(user, ab, {"trigger": "none", "who": "allies", "effects": []}, cells)
			z.hallowed = true
			for l in c.add_zone(z):
				_log(l)
			_draw_zones()
		"staff_mode":
			staff_mode(user)
		"hug":
			if c.profile(tgt).rank != "grunt" and Combat.hostile(user, tgt):
				_log("   [color=#%s]Just a Hug: only a non-heroic enemy (or a willing ally).[/color]" % C_BAD.to_html(false))
				return
			tgt.grappled_by = int(user.id)
			user.grappling = int(tgt.id)
			user.hugging = true
			for o in [user, tgt]:
				c.add_condition(o, "root", 0, {}, int(user.id))
			c.add_condition(tgt, "grappled", 0, {}, int(user.id))
			c.add_condition(tgt, "hugged", 0, {}, int(user.id))
			_log("   %s coils around %s: both rooted, it can't attack, attacks on it hit %s (who Blocks). Escape power 8; no upkeep." % [user.name, tgt.name, user.name])
		"mage_armor":
			var ch2: Character = characters.get(int(user.id))
			var k2 := "light"
			if not _auto_for(user):
				k2 = await _ask_for(user, str(ab.name), "Which armour?", [{"id": "light", "label": "Light (+1 Guard, +4 Block, -2 Evasion)"}, {"id": "medium", "label": "Medium (+2 / +8, -4)"}, {"id": "heavy", "label": "Heavy (+3 / +12, -6)"}])
			if ch2 != null and int(ch2.armor_guard) > 0:
				_log("   (Mage Armor doesn't stack with the armour %s already wears.)" % user.name)
				return
			var vals: Dictionary = {"light": [1, 4, 2], "medium": [2, 8, 4], "heavy": [3, 12, 6]}[k2]
			c.add_condition(user, "guard_up", c.cond_value(user, "guard_up") + int(vals[0]), {}, int(user.id))
			c.add_condition(user, "block_up", int(vals[1]) - int(vals[0]), {}, int(user.id), true)
			c.add_condition(user, "evasion_up", c.cond_value(user, "evasion_up") - int(vals[2]), {}, int(user.id), true)
			_log("   %s is wrapped in magical %s armour." % [user.name, k2])
		"glove":
			var gl: Dictionary = sheet_of(user).get("glove", {})
			match str(gl.get("type", "")):
				"gamma":
					# Artifice Jamming (1 RP): a small-shell artifice within 120 ft is jammed until 1 AP clears it
					if c.rp_now(user) < 1 or c.distance_ft(user, tgt) > 120:
						_log("   [color=#%s]Jamming needs 1 RP and a target within 120 ft.[/color]" % C_BAD.to_html(false))
						return
					user.rp = int(user.rp) - 1
					var sp2: Dictionary = tgt.get("shell_spent", {})
					var chj: Character = characters.get(int(tgt.id))
					if chj != null:
						for wn in chj.attachments:
							sp2[wn] = true
					tgt.shell_spent = sp2
					tgt.erase("artifice_on")
					_log("   %s jams %s's artifices (1 AP to clear: reload)." % [user.name, tgt.name])
				"sigma":
					# Heat Sink (0 RP, 1 mana; Overcharge 1 RP instead): one artifice may go again
					if int(user.get("mana", 0)) >= 1:
						user.mana = int(user.mana) - 1
					elif c.rp_now(user) >= 1:
						user.rp = int(user.rp) - 1
					else:
						return
					var sp3: Dictionary = user.get("shell_spent", {})
					if not sp3.is_empty():
						sp3.erase(sp3.keys()[0])
					user.shell_spent = sp3
					_log("   %s's glove cools an artifice: it can fire again." % user.name)
				"delta":
					_log("   (the Delta Glove gives +%s 10; it's asked for on the check)" % str(gl.get("skill", "")))
				_:
					_log("   [color=#%s]Make the glove first (interlude errand).[/color]" % C_BAD.to_html(false))
		"resheathe":
			c.add_condition(user, "sheathed", 0, {}, int(user.id))
			c.add_condition(user, "iai_pierce", 0, {}, int(user.id))
			_log("   %s sheathes the blade again (next Iai Strike: Full Pierce)." % user.name)


# ---------------------------------------------------------------- choices and odd effects

## A choice of effects (spec "choose": [{label, effects, need_cond?, to: "self"|"target"}]): Fight or
## Flight, Atropos' threads...
func _choose_effects(user: Dictionary, ab: Dictionary, opts: Array, targets: Array, vars: Dictionary) -> void:
	var tgt: Dictionary = targets[0] if not targets.is_empty() else user
	var ok := opts.filter(func(o): return not o.has("need_cond") or cmb().has_cond(tgt, str(o.need_cond)))
	if ok.is_empty():
		_log("   [color=#%s]%s: nothing to choose.[/color]" % [C_BAD.to_html(false), ab.name])
		return
	var pick: Dictionary = ok[0]
	if ok.size() > 1 and not _auto_for(user):
		var i := int(await _ask_for(user, str(ab.name), "Choose:", range(ok.size()).map(func(k): return {"id": str(k), "label": str(ok[k].label)})))
		pick = ok[i]
	if pick.has("need_cond") and pick.get("remove_need", true):
		cmb().remove_condition(tgt, str(pick.need_cond))
	_log("   %s: %s." % [ab.name, pick.label])
	for l in abl().apply_effects(user, user if str(pick.get("to", "target")) == "self" else tgt, pick.get("effects", []), vars):
		_log(l)


## Spellsteal: take one effect (a condition) off the target onto yourself for the same duration.
func _steal_cond(user: Dictionary, targets: Array) -> void:
	var c := cmb()
	for tgt in targets:
		var cs: Array = c.conds(tgt).keys().filter(func(n): return not (Combat.MIND_CONDS + Combat.PHYSICAL_CONDS).has(str(n)))
		if cs.is_empty():
			_log("   %s has no effect to steal." % tgt.name)
			continue
		var n := str(cs[0])
		if cs.size() > 1 and not _auto_for(user):
			n = await _ask_for(user, "Spellsteal", "Steal which effect?", cs.map(func(k): return {"id": str(k), "label": Combat.cond_label(str(k), c.cond_value(tgt, str(k)))}))
		var e: Dictionary = (c.conds(tgt)[n] as Dictionary).duplicate(true)
		c.remove_condition(tgt, n)
		var u: Dictionary = e.get("until", {})
		if not u.is_empty():
			u.who = int(user.id) if int(u.get("who", -1)) == int(tgt.id) else u.who
		c.add_condition(user, n, int(e.get("value", 0)), u, int(user.id))
		_log("   %s steals %s from %s." % [user.name, Combat.cond_label(n, int(e.get("value", 0))).get_slice(" (", 0), tgt.name])


## Adapt: shift up to 2 stat points (not Toughness), each stat staying 3-9.
func _adapt(user: Dictionary) -> void:
	if _auto_for(user):
		return
	var c := cmb()
	var stats := ["power", "focus", "agility"]
	var from := await _ask_for(user, "Adapt", "Take points from:", stats.map(func(s): return {"id": s, "label": "%s (%d)" % [s.capitalize(), int(c.profile(user)[s])]}))
	var to := await _ask_for(user, "Adapt", "Give them to:", stats.filter(func(s): return s != from).map(func(s): return {"id": s, "label": "%s (%d)" % [s.capitalize(), int(c.profile(user)[s])]}))
	var n := mini(2, mini(int(c.profile(user)[from]) - 3, 9 - int(c.profile(user)[to])))
	if n <= 0:
		_log("   Adapt: no room to shift (stats stay 3-9).")
		return
	c.add_condition(user, from + "_up", c.cond_value(user, from + "_up") - n, {}, int(user.id), true)
	c.add_condition(user, to + "_up", c.cond_value(user, to + "_up") + n, {}, int(user.id), true)
	_log("   %s adapts: %d %s -> %s." % [user.name, n, from.capitalize(), to.capitalize()])


## Redistribute: the first target's temporary HP is shared out evenly among the others.
func _redistribute(targets: Array) -> void:
	if targets.size() < 2:
		return
	var src: Dictionary = targets[0]
	var pool := int(src.get("temp_hp", 0))
	var rest := targets.slice(1)
	src.temp_hp = 0
	for i in rest.size():
		var share := pool / rest.size() + (1 if i < pool % rest.size() else 0)
		rest[i].temp_hp = int(rest[i].get("temp_hp", 0)) + share
	_log("   %d temporary HP moves from %s to %s." % [pool, src.name, ", ".join(rest.map(func(o): return str(o.name)))])


# ---------------------------------------------------------------- ground and gravity

## A pit opens: everyone in it may spend 1 RP to sidestep 5 ft out; the rest fall to the bottom.
func _pit_falls(user: Dictionary, pt: Dictionary) -> void:
	var c := cmb()
	var cells := {}
	for p in pt.placed:
		cells[Vector2i(int(p[0]), int(p[1]))] = true
	for o in state.tokens.duplicate():
		if not c.alive(o) or c.is_flying(o) or not cells.has(TableState.cell_of(o)):
			continue
		var out_cell := Vector2i(-1, -1)
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
			var cc: Vector2i = TableState.cell_of(o) + d
			if not cells.has(cc) and state.can_place(int(o.id), cc, 1):
				out_cell = cc
				break
		var dodge := false
		if out_cell.x >= 0 and c.rp_now(o) >= 1 and in_combat():
			dodge = (Combat.hostile(o, user) or not _auto_for(o)) if _auto_for(o) else (await _ask_for(o, str(pt.name), "The ground opens under [b]%s[/b]. Spend 1 RP to sidestep 5 ft out?" % o.name,
				[{"id": "yes", "label": "Sidestep (1 RP)"}, {"id": "no", "label": "Fall"}])) == "yes"
		if dodge:
			o.rp = int(o.rp) - 1
			o.cell = [out_cell.x, out_cell.y]
			_log("   %s leaps clear." % o.name)
		else:
			for l in c.fall_damage(o, -int(pt.height)):
				_log(l)
	_rebuild_tokens()


## Black Hole: every enemy within 120 ft of it saves or is pulled 20 ft toward it.
func _black_hole_pull(user: Dictionary, z: Dictionary) -> void:
	var c := cmb()
	var cells: Array = c.zone_cells(z)
	if cells.is_empty():
		return
	var ctr: Vector2i = cells[cells.size() / 2]
	var hole := {"id": -1, "name": "the Black Hole", "cell": [ctr.x, ctr.y], "size": "Medium"}
	_log("   The Black Hole pulls:")
	for o in state.tokens.duplicate():
		if Combat.hostile(o, user) and c.alive(o) and c.distance_ft(o, hole) <= 120:
			var s := await _save_with_tricks(user, o, c.potency_of(user))
			if not s.success:
				for l in abl()._pull(hole, o, 20):
					_log(l)
	_rebuild_tokens()


func _black_hole_detonate(user: Dictionary, z: Dictionary) -> void:
	var c := cmb()
	var cells: Array = c.zone_cells(z)
	var ctr: Vector2i = cells[cells.size() / 2] if not cells.is_empty() else TableState.cell_of(user)
	var hole := {"id": -1, "name": "the Black Hole", "cell": [ctr.x, ctr.y], "size": "Medium"}
	for o in state.tokens.duplicate():
		if Combat.hostile(o, user) and c.alive(o) and c.distance_ft(o, hole) <= 15:
			var roll := c.roll_attack(user, "heavy", {"two_handed": false})
			var rr := await _choose_reaction(user, o, roll, "none")
			for l in c.resolve(user, o, roll, str(rr.reaction), "none", rr.extra).lines:
				_log(l)


# ---------------------------------------------------------------- chess puppets and Eidolons

const PIECE_COST := {"pawn": 0, "knight": 1, "bishop": 1, "rook": 2, "queen": 3}


## Summon Piece: a Pawn, or (Overcharge, extra mana) a Knight / Bishop (1), Rook (2), Queen (3).
func _summon_piece(user: Dictionary) -> void:
	var kind := "pawn"
	if not _auto_for(user):
		var opts := []
		for k in PIECE_COST:
			opts.append({"id": k, "label": "%s%s" % [k.capitalize(), (" (+%d mana)" % PIECE_COST[k]) if PIECE_COST[k] > 0 else ""], "ok": int(user.get("mana", 0)) >= PIECE_COST[k]})
		kind = await _ask_for(user, "Summon Piece", "Which puppet?", opts)
	user.mana = int(user.get("mana", 0)) - int(PIECE_COST.get(kind, 0))
	var hp := 20 + int(cmb().profile(user).focus)
	var t := add_custom_enemy({"name": "%s puppet" % kind.capitalize(), "type": "Puppet (structure)", "hp": str(hp), "evasion": "0 / 0", "guard": "0 / 0",
		"ap": "0", "rp": "0", "focus": "0", "power": "0", "agility": "0", "toughness": "0", "movementSpeed": "0ft", "lightAttack": "-", "heavyAttack": "-", "initiative": "+0"}, str(user.side))
	var cell := state.free_cell_near(TableState.cell_of(user))
	t.cell = [cell.x, cell.y]
	t.summoned_by = int(user.id)
	t.piece = kind
	_log("   %s summons a %s puppet." % [user.name, kind.capitalize()])
	_rebuild_tokens()


## Move Piece / Check / Checkmate: your puppet(s) move like chess pieces (sidesteps), out of turn.
func _move_pieces(user: Dictionary, targets: Array, all_pieces: bool, check := false) -> void:
	var c := cmb()
	var ps: Array = []
	if all_pieces:
		ps = state.tokens.filter(func(o): return o.has("piece") and int(o.get("summoned_by", -1)) == int(user.id) and c.alive(o))
	else:
		ps = targets.filter(func(o): return o.has("piece") and int(o.get("summoned_by", -1)) == int(user.id))
	if ps.is_empty():
		_log("   [color=#%s]No puppet piece of yours to move.[/color]" % C_BAD.to_html(false))
		return
	for p in ps:
		for l in c.queue_act(p, 0, {"feet": 40, "sidestep": true, "piece": str(p.piece)}, "Move Piece"):
			_log(l)
		if check:
			user.piece_check = int(p.id)      # Check: move it again at the start of your next turn, free


## Eidolons (Summoner): the contracts you have, by breakthrough name.
const EIDOLONS := {
	"fortuna": {"name": "Fortuna, Lady Luck", "channel": "channel-eidolon--draw-luck", "lesser": "jack-of-hearts", "eidolon": "fortuna"},
	"ixilune": {"name": "Ixilune, The Swarm", "channel": "channel-eidolon--distracting-swarm", "lesser": "devouring-swarm", "eidolon": "ixilune"},
	"pipoltr": {"name": "Pipoltr, The Gardener", "channel": "channel-eidolon--vine-wall-cover", "lesser": "rhinoceros-beetle", "eidolon": "pipoltr"},
}


func _contracts(t: Dictionary) -> Array:
	var out := []
	var ch: Character = characters.get(int(t.id))
	if ch == null:
		return EIDOLONS.keys()       # a monster summoner: any
	for idx in ch.abilities:
		var nm := str(rd.by_index(str(idx)).get("name", "")).to_lower()
		for k in EIDOLONS:
			if nm.begins_with("summon contract") and k in nm:
				out.append(k)
	return out


func _eidolon(user: Dictionary, what: String, x: int) -> void:
	var c := cmb()
	match what:
		"attune":
			var cs := _contracts(user)
			if cs.is_empty():
				_log("   [color=#%s]%s has no Summon Contract.[/color]" % [C_BAD.to_html(false), user.name])
				return
			var k: String = cs[0]
			if cs.size() > 1 and not _auto_for(user):
				k = await _ask_for(user, "Attune Eidolon", "Attune to which Eidolon?", cs.map(func(o): return {"id": o, "label": EIDOLONS[o].name}))
			user.attuned = k
			_log("   %s attunes to %s." % [user.name, EIDOLONS[k].name])
		"channel":
			var k := str(user.get("attuned", ""))
			if k == "":
				_log("   [color=#%s]Attune to an Eidolon first.[/color]" % C_BAD.to_html(false))
				return
			var cd := Abilities.card(rd.find("abilities", "trueAbilityId", str(EIDOLONS[k].channel)))
			busy = false
			await _use_ability(int(user.id), cd)
		"lesser", "eidolon":
			var k := str(user.get("attuned", ""))
			if k == "":
				_log("   [color=#%s]Attune to an Eidolon first.[/color]" % C_BAD.to_html(false))
				return
			var t := add_monster(str(EIDOLONS[k][what]), str(user.side))
			if t.is_empty():
				return
			var cell := state.free_cell_near(TableState.cell_of(user))
			t.cell = [cell.x, cell.y]
			t.summoned_by = int(user.id)
			t.summon_kw = true       # Summon keyword (both Eidolon calls)
			t.eidolon_of = k
			t.summon_mana = x
			if in_combat():
				for l in c.add_to_order(t, 0):
					_log(l)
			_log("   %s calls %s." % [user.name, t.name])
			_rebuild_tokens()
		"unsummon":
			for o in state.tokens.duplicate():
				if int(o.get("summoned_by", -1)) == int(user.id) and o.has("eidolon_of"):
					var back := int(o.get("summon_mana", 0)) / 2
					user.mana = mini(int(c.profile(user).max_mana), int(user.get("mana", 0)) + back)
					state.tokens.erase(o)
					if in_combat():
						(state.combat.order as Array).erase(int(o.id))
					_log("   %s unsummons %s (+%d mana)." % [user.name, o.name, back])
			_rebuild_tokens()


## Mythical Awakening: the mount's signature attack, with the mount's stats (Pegasus, Wyvern, Dragonfly).
func _mythical(user: Dictionary, targets: Array) -> void:
	var c := cmb()
	var m := state.mount_of(user)
	if m.is_empty():
		_log("   [color=#%s]Mythical Awakening needs a mount.[/color]" % C_BAD.to_html(false))
		return
	var kind := (str(m.get("monster", "")) + " " + str(m.name)).to_lower()
	var tgt: Dictionary = targets[0] if not targets.is_empty() and int(targets[0].id) != int(user.id) else {}
	if "dragonfly" in kind:
		if int(user.get("mana", 0)) < 4:
			_log("   Darting Mirage needs 4 mana.")
			return
		user.mana = int(user.mana) - 4
		for o in [user, m]:
			for l in c.add_condition(o, "darting_mirage", 0, c.until_start_of(int(user.id)), int(user.id)):
				_log(l)
		return
	if tgt.is_empty() or c.distance_ft(user, tgt) > 60:
		_log("   [color=#%s]Pick an enemy within 60 ft.[/color]" % C_BAD.to_html(false))
		return
	if "pegasus" in kind:
		if c.rp_now(user) < 1 or int(user.get("mana", 0)) < 2:
			_log("   Bellerophon needs 1 RP and 2 mana.")
			return
		user.rp = int(user.rp) - 1
		user.mana = int(user.mana) - 2
		var spot := state.free_cell_near(TableState.cell_of(tgt), BattleMap.size_cells(m.size))
		m.cell = [spot.x, spot.y]
		user.cell = [spot.x, spot.y]
		_log("   Bellerophon: %s sweeps in on %s." % [m.name, tgt.name])
		var roll := c.roll_attack(m, "heavy", {"two_handed": false})
		roll.lock_on = true
		var rr := await _choose_reaction(m, tgt, roll, "none")
		for l in c.resolve(m, tgt, roll, str(rr.reaction), "none", rr.extra).lines:
			_log(l)
	elif "wyvern" in kind:
		if int(user.get("ap", 0)) < 2 or int(user.get("mana", 0)) < 2:
			_log("   Reginliev needs 2 AP and 2 mana.")
			return
		user.ap = int(user.ap) - 2
		user.mana = int(user.mana) - 2
		var a := Vector2(TableState.cell_of(user))
		var b := Vector2(TableState.cell_of(tgt))
		_log("   Reginliev: %s breathes a line of destruction." % m.name)
		for o in state.tokens.duplicate():
			if not Combat.hostile(o, user) or not c.alive(o):
				continue
			var p := Vector2(TableState.cell_of(o))
			var tt := clampf((p - a).dot(b - a) / maxf(0.01, (b - a).length_squared()), 0.0, 1.0)
			var on_line := (a + (b - a) * tt).distance_to(p) <= 0.6
			if on_line or c.distance_ft(o, tgt) <= 10:
				var roll := c.roll_attack(m, "heavy", {"two_handed": false})
				var rr := await _choose_reaction(m, o, roll, "none")
				for l in c.resolve(m, o, roll, str(rr.reaction), "none", rr.extra).lines:
					_log(l)
	else:
		_log("   This mount (%s) has no Mythical Awakening in the rules." % m.name)
	_rebuild_tokens()


## Dullahan's Mount: a black horse appears under you (+30 ft speed, Large, straight lines); it vanishes when you dismount.
func _dullahan(user: Dictionary) -> void:
	if user.has("mount"):
		return
	var h := add_custom_enemy({"name": "Dullahan's horse", "type": "Mount (part of the rider)", "hp": str(int(user.get("max_hp", 30))), "evasion": "0 / 0", "guard": "0 / 0",
		"ap": "0", "rp": "0", "focus": "0", "power": "0", "agility": "0", "toughness": "0", "movementSpeed": "%dft" % (cmb().speed_of(user) + 30), "lightAttack": "-", "heavyAttack": "-", "initiative": "+0"}, str(user.side))
	h.kind = "mount"
	h.size = "Large"
	h.custom.mount = {"speed": cmb().speed_of(user) + 30, "line": true, "size": "Large", "flying": false, "text": "Dullahan's Mount: part of the rider; straight lines only; attacks on it hit the rider."}
	h.dullahan = true
	h.cell = user.cell.duplicate()
	h.rider = int(user.id)
	user.mount = int(h.id)
	_log("   A black horse rises under %s." % user.name)
	_rebuild_tokens()


# ---------------------------------------------------------------- weapons from abilities

## Extra weapons on the token: "proficient" (Imaginary Weapon: one you're proficient in),
## "improvised" (a chair: 2d6+Power Heavy / 2d4 Light), "wand_form" (Shooting Form: your melee weapon
## as a wand channeling weapon; again to turn it back).
func _add_weapon(user: Dictionary, kind: String) -> void:
	var xs: Array = user.get("extra_weapons", [])
	var w := {}
	match kind:
		"improvised":
			w = {"name": "Improvised weapon", "ranged": false, "range": 5, "reach": 5, "reach_min": 5, "two_handed": false, "improvised": true, "dtype": "physical"}
		"wand_form":
			var cur := _weapon_of(user)
			for o in xs:
				if o.get("wand_form", false):
					xs.erase(o)
					user.extra_weapons = xs
					weapon_choice[int(user.id)] = 0
					_log("   %s's %s turns back into a melee weapon." % [user.name, str(o.base)])
					return
			if cur.get("ranged", false):
				_log("   [color=#%s]Shooting Form needs a melee weapon in hand.[/color]" % C_BAD.to_html(false))
				return
			var wand := Combat.weapon_info(rd.find("items", "itemId", "wand--two-handed-" if cur.get("two_handed", false) else "wand--one-handed-"))
			w = wand.duplicate()
			w.name = "%s (wand form)" % str(cur.name)
			w.wand_form = true
			w.base = str(cur.name)
		"basic":
			var bo := rd.get_list("items").filter(func(it): return str(it.get("subType", "")) == "Weapon" and CharacterBuilder.leading_int(str(it.get("cost", "0"))) <= 500)
			var pick0: Dictionary = bo[0] if not bo.is_empty() else {}
			if bo.size() > 1 and not _auto_for(user):
				var wid := await _ask_long(user, "Transmute Weapon", bo.map(func(o): return {"id": str(o.itemId), "label": str(o.name)}))
				for o in bo:
					if str(o.itemId) == wid:
						pick0 = o
			if pick0.is_empty():
				return
			w = cmb().conjured_weapon(user, pick0)
			w.name = "Transmuted %s" % str(pick0.name)
		"proficient":
			var opts := []
			var ch: Character = characters.get(int(user.id))
			for it in rd.get_list("items"):
				var need := Proficiency.needed_for_item(rd, it)
				if Combat.is_weapon(it) and (ch == null or need == "" or ch.proficiencies.has(need)):
					opts.append(it)
			if opts.is_empty():
				return
			var pick: Dictionary = opts[0]
			if not _auto_for(user):
				var id := await _ask_for(user, "Imaginary weapon", "Which weapon do you draw?", opts.slice(0, 40).map(func(o): return {"id": str(o.itemId), "label": str(o.name)}))
				for o in opts:
					if str(o.itemId) == id:
						pick = o
			w = cmb().conjured_weapon(user, pick)
			w.name = "Imaginary %s" % str(pick.name)
	if w.is_empty():
		return
	xs = xs.filter(func(o): return str(o.name) != str(w.name))
	xs.push_front(w)
	user.extra_weapons = xs
	weapon_choice[int(user.id)] = 0
	_log("   %s now wields: %s." % [user.name, w.name])


## Fast / Full Dimensional Equip: swap to another of your weapons.
func _swap_weapon(user: Dictionary, title: String) -> void:
	var c := cmb()
	if c.active() and Combat.Hands.known(c, user):
		await _summon_weapon(user, title)
		return
	var ws: Array = c.profile(user).weapons
	if ws.size() <= 1:
		return
	var i := 0
	if not _auto_for(user):
		i = int(await _ask_for(user, title, "Which weapon?", range(ws.size()).map(func(k): return {"id": str(k), "label": str(ws[k].name)})))
	weapon_choice[int(user.id)] = i
	_log("   %s takes up the %s." % [user.name, ws[i].name])


## The same when the hands are known: one from the Dimensional Armory (or carried) comes to hand; if
## there is no room it takes the place of a held one. The sheet is not changed.
func _summon_weapon(user: Dictionary, title: String) -> void:
	var c := cmb()
	var ch: Character = characters[int(user.id)]
	var now := Combat.Hands.ids(Combat.Hands.held(c, user))
	var opts: Array = Combat.Hands.stowed(c, user)
	for id in ch.armory:
		if int(ch.armory[id]) > 0 and not opts.has(id) and not now.has(id) and not Combat.Hands.place(c, [id]).has("why"):
			opts.append(id)
	if opts.is_empty():
		_log("   %s has no other weapon to call." % user.name)
		return
	var pick := str(opts[0])
	if opts.size() > 1 and not _auto_for(user):
		pick = await _ask_for(user, title, "Which weapon?", opts.map(func(id): return {"id": str(id), "label": Combat.Hands.label(c, str(id))}))
	var put := Combat.Hands.place(c, now + [pick])
	if put.has("why") and now.size() > 1:
		var away := str(now[0]) if _auto_for(user) else await _ask_for(user, title, "In place of which?", now.map(func(id): return {"id": id, "label": Combat.Hands.label(c, id)}))
		now.erase(away)
		put = Combat.Hands.place(c, [pick] + now)
	if put.has("why"):
		put = Combat.Hands.place(c, [pick])
	user.hands = put.hands
	_select_held(user, pick)
	_log("   %s takes up the %s." % [user.name, Combat.Hands.label(c, pick)])


# ---------------------------------------------------------------- items

## A poisoned weapon's hit that dealt damage: the poison's effect, then one hit used up.
func _poison_hit(att: Dictionary, def: Dictionary, res: Dictionary) -> void:
	var c := cmb()
	if not att.has("weapon_poison") or not res.get("hit", false) or int(res.get("damage", 0)) <= 0 or not c.alive(def) and not def.get("dead", false):
		return
	var wp: Dictionary = att.weapon_poison
	var rank := str(c.profile(def).rank)
	var fx: Array = []
	if wp.get("fiend_only", false) and not ("fiend" in str(c._type_of(def)).to_lower()):
		return
	if wp.get("once", false) and c.has_cond(def, "poison_used"):
		_log("   %s has already been poisoned this fight." % def.name)
		return
	if wp.get("spider", false):
		fx = [{"dmg": "8", "type": "poison"}] if c.has_cond(def, "daze") else [{"cond": "daze"}]
	fx.append_array(wp.get("on_damage", []))
	fx.append_array(wp.get("on_damage_grunt" if rank == "grunt" else "on_damage_heroic", []))
	if fx.is_empty():
		_log("   (%s has no effect on %s.)" % [wp.name, def.name])
	else:
		_log("   %s's %s takes hold:" % [att.name, wp.name])
		for l in abl().apply_effects(att, def, fx, {}):
			_log(l)
		if wp.get("once", false):
			c.add_condition(def, "poison_used", 0, {}, int(att.id))
	wp.hits = int(wp.get("hits", 1)) - 1
	if int(wp.hits) <= 0:
		att.erase("weapon_poison")
		c.remove_condition(att, "weapon_poison")
		_log("   The poison on %s's weapon is used up." % att.name)
	elif c.has_cond(att, "weapon_poison"):
		c.conds(att).weapon_poison.value = int(wp.hits)


## Abilities that use items (spec "use_item"): Throw Potion, Doctor Jekyll, Counter-Potion,
## Quickdraw Alchemy, Combat Chemistry, Imaginary Consumables, Store / Consume Item.
##   kinds: item sub-types (Potion, Elixir, Flask, Poison; "Alchemy" = any); on: self | ally | ally_or_self;
##   catalog: make one (any item of the kinds, up to max_cost / max_cost_per_x Clim; not used up);
##   target_pays_mana: the drinker pays the item's mana; free: no item costs; ap_as_rp: its AP as RP.
func _use_item_ability(user: Dictionary, ab: Dictionary, ui: Dictionary, targets: Array, x: int) -> void:
	var kinds: Array = ui.get("kinds", ["Alchemy"])
	var catalog: bool = ui.get("catalog", false) or not characters.has(int(user.id))
	var max_cost := int(ui.get("max_cost", 0))
	if ui.has("max_cost_per_x"):
		max_cost = mini(max_cost if max_cost > 0 else 99999, int(ui.max_cost_per_x) * maxi(1, x))
	var opts := []
	var pool: Array = []
	if catalog:
		for id in Abilities.item_table():
			var it := rd.find("items", "itemId", str(id))
			if not it.is_empty():
				pool.append(Abilities.item_card(it))
	else:
		pool = _item_cards(user)
	for cd in pool:
		if not (kinds.has("Alchemy") or kinds.has(str(cd.sub))):
			continue
		if max_cost > 0 and int(cd.cost_clim) > max_cost:
			continue
		opts.append(cd)
	if opts.is_empty():
		_log("   [color=#%s]%s: no %s to use.[/color]" % [C_BAD.to_html(false), ab.name, "/".join(kinds)])
		return
	var pick: Dictionary = opts[0]
	if opts.size() > 1 and not _auto_for(user):
		var id := await _ask_for(user, str(ab.name), "Which item?", opts.map(func(o): return {"id": str(o.id), "label": "%s%s (%s)" % [o.name, (" ×%d" % int(o.count)) if o.has("count") else "", _cost_text(o) if _cost_text(o) != "" else "free"]}))
		for o in opts:
			if str(o.id) == id:
				pick = o
	var cd: Dictionary = pick.duplicate(true)
	cd.no_consume = catalog
	cd.kind = "reaction"      # used as part of this ability, off-turn too
	if ui.get("free", false):
		cd.ap = 0
		cd.mana = 0
	elif ui.get("ap_as_rp", false):
		cd.rp = int(cd.ap)
		cd.ap = 0
	elif ui.has("on") and str(ui.on) != "self":
		cd.ap = 0             # the throw's AP is the ability's
	var drinker: Dictionary = user
	if str(ui.get("on", "self")) != "self" and not targets.is_empty():
		drinker = targets[0]
	var ik := abl().target_kind(cd)
	_log("   %s: %s%s." % [ab.name, cd.name, (" for %s" % drinker.name) if int(drinker.id) != int(user.id) else ""])
	busy = false
	if ik in ["self", "none"]:
		if int(drinker.id) != int(user.id):
			drinker.item_owner = int(user.id)     # it comes out of the thrower's bag
		await _execute_ability(drinker, cd, [drinker], 0)
	else:
		# a flask: pick its target(s) as usual
		await _use_ability(int(user.id), cd)


# ---------------------------------------------------------------- summons
## Quick Revive: the summon killed most recently this encounter comes back next to you.
func _revive_summon(user: Dictionary) -> void:
	var lost: Array = user.get("lost_summons", [])
	while not lost.is_empty():
		var old := state.token(int(lost.pop_back()))
		if old.is_empty():
			continue
		old.erase("dead")
		old.erase("downed")
		old.erase("prone")
		old.hp = int(old.max_hp)
		old.conditions = {}
		var cell := state.free_cell_near(TableState.cell_of(user))
		old.cell = [cell.x, cell.y]
		_log("   %s is summoned back." % old.name)
		_rebuild_tokens()
		return
	_log("   [color=#%s]No summon of yours has fallen this encounter.[/color]" % C_BAD.to_html(false))


## Reverberant Frost: each of your Frost Towers within range makes its Light attack on every enemy
## within 20 ft (Frost, Half Pierce, always hits).
func _towers_act(user: Dictionary, rng: int) -> void:
	var c := cmb()
	for tw in state.tokens.duplicate():
		if int(tw.get("summoned_by", -1)) != int(user.id) or str(tw.name).find("Frost Tower") < 0 or not c.alive(tw) or c.distance_ft(user, tw) > rng:
			continue
		for e in state.tokens.duplicate():
			if not Combat.hostile(e, tw) or not c.alive(e) or c.distance_ft(tw, e) > 20:
				continue
			var roll := c.roll_attack(user, "light", {"two_handed": false}, {"dtype": "frost", "half_pierce": true})
			roll.sure_hit = true
			_log("   %s fires at %s." % [tw.name, e.name])
			for l in c.resolve(user, e, roll, "none", "none", {}).lines:
				_log(l)


## Combine (slimes): the adjacent slime merges into you, adding its HP and mana (up to your maximum;
## reaching full HP also restores 1 RP).
func _combine(user: Dictionary, tgt: Dictionary) -> void:
	var c := cmb()
	if not abl().list_for(tgt).any(func(cd): return str(cd.id) == "combine"):
		_log("   [color=#%s]%s can't combine with %s (only slimes that can Combine).[/color]" % [C_BAD.to_html(false), user.name, tgt.name])
		return
	var mx := int(user.get("max_hp", user.hp))
	user.hp = mini(mx, int(user.hp) + int(tgt.get("hp", 0)))
	var mm := int(c.profile(user).max_mana)
	if mm > 0:
		user.mana = mini(mm, int(user.get("mana", 0)) + int(tgt.get("mana", 0)))
	if int(user.hp) >= mx:
		user.rp = mini(int(c.profile(user).max_rp), int(user.get("rp", 0)) + 1)
	_log("   %s combines with %s: %d / %d HP%s." % [user.name, tgt.name, int(user.hp), mx, " (+1 RP)" if int(user.hp) >= mx else ""])
	state.tokens.erase(tgt)
	if in_combat():
		(state.combat.order as Array).erase(int(tgt.id))
	_rebuild_tokens()


## Pick an element. from: "mastered" (yours), "mastered_or_arcane", "any", or a list; exclude one.
func _choose_element(user: Dictionary, es: Dictionary, title: String) -> String:
	var c := cmb()
	var fr = es.get("from", "mastered")
	var opts: Array = []
	if fr is Array:
		opts = (fr as Array).duplicate()
	elif str(fr) == "any":
		opts = ["arcane", "fire", "water", "earth", "wind", "lightning", "frost", "holy", "dark"]
	else:
		opts = c.masteries(user)
		if str(fr) == "mastered_or_arcane" and not opts.has("arcane"):
			opts.push_front("arcane")
		if str(fr) == "ryujin":
			opts = c.ryujin_options(user)
	opts.erase(str(es.get("exclude", "")))
	if opts.is_empty():
		_log("   [color=#%s]%s: no mastered element to use.[/color]" % [C_BAD.to_html(false), title])
		return ""
	if opts.size() == 1 or _auto_for(user):
		return str(opts[0])
	return await _ask_for(user, title, "Which element?", opts.map(func(o): return {"id": str(o), "label": str(o).capitalize()}))


## Summon (spec "summon": {monster: id or [ids] (random pick), count, custom: {name, hp, guard...}}):
## tokens on the summoner's side next to it, acting at initiative 0 (after everyone else).
func _summon(user: Dictionary, s: Dictionary, vars: Dictionary) -> void:
	var n := maxi(1, int(abl().eval_expr(str(s.get("count", "1")), user, vars).value))
	for i in n:
		var t := {}
		if s.has("custom"):
			t = add_custom_enemy((s.custom as Dictionary).duplicate(true), str(user.side))
		else:
			var ids: Array = s.monster if s.monster is Array else [s.monster]
			var pick := str(ids[0])
			if ids.size() > 1:
				var r := cmb().dice.roll(1, ids.size())
				pick = str(ids[int(r.total) - 1])
			t = add_monster(pick, str(user.side))
		if t.is_empty():
			continue
		var cell := state.free_cell_near(TableState.cell_of(user))
		t.cell = [cell.x, cell.y]
		t.summoned_by = int(user.id)
		t.summon_kw = (vars.get("src_kw", []) as Array).has("Summon")
		if s.get("lost_ends", false):
			t.lost_ends = str(vars.get("ab_id", ""))
		if in_combat():
			for l in cmb().add_to_order(t, 0):
				_log(l)
		_log("   %s summons [b]%s[/b]." % [user.name, t.name])
		if t.summon_kw and abl().summon_count(user) >= Abilities.MAX_SUMMONS:
			break       # count > 1 (several zombies) stops at the limit
	_rebuild_tokens()


## Ability terrain (spec "terrain": {kind: wall | low_cover | high_cover | difficult,
## cells: "4*x" (click squares one by one) or area: "20x20" (click to place)}): painted on the
## map and listed so the GM can clear it when the effect ends.
var pending_terrain := {}


func _begin_terrain(user: Dictionary, ab: Dictionary, tr: Dictionary, vars: Dictionary) -> void:
	var kinds := {"wall": BattleMap.T.WALL, "low_cover": BattleMap.T.LOW_COVER, "high_cover": BattleMap.T.HIGH_COVER, "difficult": BattleMap.T.DIFFICULT, "floor": BattleMap.T.FLOOR}
	var cells := int(abl().eval_expr(str(tr.get("cells", "0")), user, vars).value)
	var area := 0
	if tr.has("area"):
		area = CharacterBuilder.leading_int(str(tr.area))
	pending_terrain = {"user": int(user.id), "name": str(ab.name), "kind": int(kinds.get(str(tr.get("kind", "wall")), BattleMap.T.WALL)),
		"left": cells, "area": area, "range": maxi(5, int(abl().range_for(user, ab, _weapon_of(user)))), "placed": [], "height": int(tr.get("height", 0))}
	if int(tr.get("height", 0)) > 0 and int(user.get("mana", 0)) >= 1 and int(user.get("ap", 0)) >= 1 and in_combat() and not _auto_for(user) and tr.get("overcharge", false):
		if await _ask_for(user, str(ab.name), "Overcharge: 1 AP and 1 mana to raise it another 10 ft?", [{"id": "no", "label": "10 ft"}, {"id": "yes", "label": "20 ft (1 AP, 1 mana)"}]) == "yes":
			cmb().spend_ap(user, 1)     # PRIVATE BUILD 2026-12-18 (rules bugs; code: Opus): paid AP (Laceration)
			user.mana = int(user.mana) - 1
			pending_terrain.height = int(tr.height) + 10
	target_mode = "terrain"
	_log("   %s: click %s on the map (within %d ft)%s." % [ab.name, ("%d squares" % cells) if area == 0 else ("where the %dx%d ft area goes" % [area, area]), int(pending_terrain.range), "; Esc / B when done" if area == 0 else ""])
	_recompute_reach()
	_show_info()


func _terrain_click(c: Vector2i) -> void:
	await _terrain_click_do(c)
	_draw_zones()


func _terrain_click_do(c: Vector2i) -> void:
	var pt := pending_terrain
	var user := state.token(int(pt.get("user", -1)))
	if user.is_empty() or not state.map.in_bounds(c):
		_end_terrain()
		return
	var d := cmb().distance_ft(user, {"cell": [c.x, c.y], "size": "Medium"})
	if d > int(pt.range):
		_log("[color=#%s]Out of range (%d ft).[/color]" % [C_BAD.to_html(false), d])
		return
	var cells: Array[Vector2i] = []
	if int(pt.area) > 0:
		cells = abl().area_cells(user, {"shape": "square", "size": int(pt.area)}, c)
	else:
		cells = [c]
	for cc in cells:
		if not state.map.in_bounds(cc):
			continue
		if pt.has("zone"):
			(pt.placed as Array).append([cc.x, cc.y, -1])     # a zone: no terrain painted
			continue
		if int(pt.get("height", 0)) != 0:
			# raised ground (Terracing: natural ground not already raised) or a pit (Fissure, Destroy Ground)
			var hk := "%d,%d" % [cc.x, cc.y]
			var old := int(state.heights.get(hk, 0))
			if int(pt.height) > 0 and old > 0:
				continue
			state.heights[hk] = old + int(pt.height)
			(pt.placed as Array).append([cc.x, cc.y, state.map.terrain(cc), old])
			continue
		if not state.token_at(cc).is_empty() and int(pt.kind) in [BattleMap.T.WALL, BattleMap.T.HIGH_COVER]:
			continue
		(pt.placed as Array).append([cc.x, cc.y, state.map.terrain(cc)])
		state.map.set_terrain(cc, int(pt.kind))
	_rebuild_map()
	if int(pt.get("height", 0)) < 0:
		await _pit_falls(state.token(int(pt.user)), pt)
	if int(pt.area) > 0:
		_end_terrain()
		return
	pt.left = int(pt.left) - 1
	if int(pt.left) <= 0:
		_end_terrain()


func _end_terrain() -> void:
	var pt := pending_terrain
	if pt.has("zone") and not (pt.get("placed", []) as Array).is_empty():
		var u := state.token(int(pt.user))
		var zc: Array = (pt.placed as Array).map(func(p): return [int(p[0]), int(p[1])])
		var zd := _zone_from(u, {"name": pt.name}, pt.zone, zc)
		for l in cmb().add_zone(zd):
			_log(l)
		if pt.zone.get("black_hole", false):
			for ef in u.get("effects", []):
				if str(ef.get("name", "")) == str(pt.name):
					ef.zone = int(zd.id)
			pending_terrain = {}
			target_mode = ""
			await _black_hole_pull(u, zd)
		pending_terrain = {}
		target_mode = ""
		_draw_zones()
		_recompute_reach()
		_show_info()
		return
	if not (pt.get("placed", []) as Array).is_empty():
		state.placed.append({"name": str(pt.name), "cells": pt.placed, "owner": int(pt.get("user", -1))})
		_log("   %s: %d squares on the map (GM tools can clear it when it ends)." % [pt.name, (pt.placed as Array).size()])
	pending_terrain = {}
	target_mode = ""
	_recompute_reach()
	_show_info()


## Remove an ability's terrain (back to what was there).
func clear_placed(i: int) -> void:
	if i < 0 or i >= state.placed.size():
		return
	var p: Dictionary = state.placed[i]
	for cc in p.cells:
		state.map.set_terrain(Vector2i(int(cc[0]), int(cc[1])), int(cc[2]))
		if (cc as Array).size() > 3:
			state.heights["%d,%d" % [int(cc[0]), int(cc[1])]] = int(cc[3])      # the ground goes back
	state.placed.remove_at(i)
	_rebuild_map()
	_log("[b]%s[/b] is gone from the map." % p.name)


static func _short_text(s: String, n: int) -> String:
	return s if s.length() <= n else s.substr(0, n) + "…"


## Reaction abilities (Arcane Barrier, Angel's Embrace, Cloak of Bats, Transmute Wall) offered
## before the basic reaction. Returns the extra numbers for Combat.resolve.
func _reaction_abilities(att: Dictionary, def: Dictionary, roll := {}, cover := "none") -> Dictionary:
	var extra := {}
	var c := cmb()
	if not c.active():
		return extra
	var ranged := c.distance_ft(att, def) > 5
	var ropts := abl().reaction_options(def, ranged).filter(func(o): return o.ok)
	if ropts.is_empty():
		return extra
	var pick := -1
	if _auto_for(def) and not auto_spends(def):
		return extra   # an automatic party member keeps its mana (the player chooses these)
	if _auto_for(def):
		# automatic enemies: the best one it can pay for (the attack misses > a barrier > a shield),
		# only when the attack could actually hurt (it isn't already sure to miss)
		var rank := {"auto_miss": 3, "barrier": 2, "shield": 1, "per_x": 0}
		var best := -1
		for i in ropts.size():
			if ropts[i].ab.x_mana or (ropts[i].kind == "shield" and int(abl().eval_expr(str(ropts[i].value), ropts[i].user).value) <= 0):
				continue
			if ropts[i].kind == "dodge_bonus" and not roll.is_empty() and c.preview(att, def, roll, "dodge", cover,
					{"dodge_bonus": int(abl().eval_expr(str(ropts[i].value), ropts[i].user).value)}).hit:
				continue      # a Dodge ability that can't make this attack miss isn't worth its cost
			if best < 0 or int(rank.get(ropts[i].kind, 0)) > int(rank.get(ropts[best].kind, 0)):
				best = i
		if best < 0:
			return extra
		pick = best
	else:
		pick = await _ask_reaction_ability(def, ropts)
	if pick < 0:
		return extra
	return await _apply_reaction_ability(def, ropts[pick], extra)


func _ask_reaction_ability(def: Dictionary, ropts: Array) -> int:
	var buttons := [{"id": "-1", "label": "No reaction ability"}]
	for i in ropts.size():
		var o: Dictionary = ropts[i]
		var what: String = {"shield": "shield %s", "barrier": "barrier %s HP", "per_x": "-%s damage per mana",
			"auto_miss": "the attack misses", "redirect": "takes the hit instead", "dodge_bonus": "Dodge +%s", "block_bonus": "Block +%s Guard"}.get(o.kind, "")
		if "%s" in what:
			what = what % str(abl().eval_expr(str(o.value), o.user).value)
		buttons.append({"id": str(i), "label": "%s: %s (%s) — %s" % [o.user.name, o.ab.name, _cost_text(o.ab), what]})
	return int(await _ask_for(def, "%s is attacked" % def.name, "Use a reaction ability first?", buttons))


func _apply_reaction_ability(def: Dictionary, o: Dictionary, extra: Dictionary) -> Dictionary:
	var c := cmb()
	var x := 0
	if o.ab.x_mana:
		x = await _ask_x(o.user, o.ab)
		if x <= 0:
			return extra
	for l in abl().pay(o.user, o.ab, {"x": x}):
		_log(l)
	if str(o.ab.id) == "parry":
		extra.parried = int(o.user.id)      # Riposte is offered after the attack
	if str(o.ab.id) == "shelter" and c.has_cond(o.user, "faithful"):
		o.user.rp = int(o.user.rp) + int(o.ab.rp)      # Faithful Shield: a free Shelter
		var fl := c.cond_value(o.user, "faithful") - 1
		if fl <= 0:
			c.remove_condition(o.user, "faithful")
		else:
			c.conds(o.user).faithful.value = fl
	if o.rs.get("after_no_damage", false):
		extra.after_no_damage = 1
		extra.free_reaction = "none"      # Unmoving Mountain: no Guard boost, Mandate if no damage
	var val := int(abl().eval_expr(str(o.value), o.user, {"x": x}).value)
	if str(o.value) == "windflow":
		val = c.cond_value(o.user, "windflow")      # Driftwind Evasion: Dodge + Windflow, then the stacks go
		c.remove_condition(o.user, "windflow")
	if o.rs.get("no_lock_on", false):
		extra.no_lock_on = true
	if str(o.rs.get("only_type", "")) != "":
		extra.shield_type = str(o.rs.only_type)
	if str(o.rs.get("then", "")) in ["dodge", "block"] and str(o.kind) in ["shield", "per_x"]:
		extra.free_reaction = str(o.rs.then)      # "grants 1 RP that must be spent on the Block action"
	match str(o.kind):
		"shield":
			extra.shield = int(extra.get("shield", 0)) + val
		"per_x":
			extra.shield = int(extra.get("shield", 0)) + val * x
		"barrier":
			for l in c.add_condition(def, "barrier", val, c.until_start_of(int(def.id)), int(o.user.id)):
				_log(l)
		"dodge_bonus":
			extra.dodge_bonus = int(extra.get("dodge_bonus", 0)) + val
			if o.rs.has("on_miss"):
				extra.on_miss = o.rs.on_miss      # effects for the defender if the attack misses (homebrew Pratfall Flip)
			if o.rs.get("free", true):
				extra.free_reaction = "dodge"
			_log("   %s Dodges with +%d%s." % [def.name, val, " (Lock On removed)" if o.rs.get("no_lock_on", false) else ""])
		"acc_penalty":
			extra.acc_penalty = int(extra.get("acc_penalty", 0)) + val
			if val > 0:
				_log("   %s: the attacker gets -%d accuracy." % [o.ab.name, val])
		"survive":
			extra.survive = true
			_log("   %s: %s won't drop below 1 HP from this." % [o.ab.name, def.name])
		"redirect":
			extra.redirect_to = int(o.user.id)
			if str(o.rs.get("then", "")) == "block":
				extra.free_reaction = "block"
			elif o.rs.get("no_defence", false):
				extra.auto_hit = true
				extra.free_reaction = "none"
			_log("   %s steps in to take the attack on %s%s." % [o.user.name, def.name, " (and Blocks it)" if str(o.rs.get("then", "")) == "block" else ""])
		"cover":
			# Improvised Defense: grab something as cover while you Dodge or Block
			var cv := "low"
			if not _auto_for(def):
				cv = await _ask_for(def, str(o.ab.name), "What do you grab?", [{"id": "low", "label": "Something small (light cover)"}, {"id": "high", "label": "Something big (heavy cover)"}, {"id": "full", "label": "Something that hides you (full cover)"}])
			extra.cover_bonus = cv
			_log("   %s grabs %s cover." % [def.name, cv])
		"block_bonus":
			extra.guard_bonus = int(extra.get("guard_bonus", 0)) + val
			if o.rs.get("free", true):
				extra.free_reaction = "block"
			_log("   %s Blocks with +%d Guard." % [def.name, val])
		"auto_miss":
			extra.auto_miss = true
			_log("   %s vanishes — the attack misses. (Place the token with GM move, up to 40 ft.)" % def.name)
	return extra


func _upkeep_prompts() -> void:
	var t := state.token(cmb().current_id())
	if t.is_empty():
		return
	for ef in abl().upkeep_due(t).duplicate():
		var keep := false
		if abl().can_pay_upkeep(t, ef):
			if _auto_for(t):
				keep = true
			else:
				keep = (await _ask_for(t, "Upkeep", "Keep [b]%s[/b] going? Upkeep: %s" % [ef.name, Abilities.upkeep_text(ef)],
					[{"id": "pay", "label": "Pay %s" % Abilities.upkeep_text(ef)}, {"id": "drop", "label": "Let it end"}])) == "pay"
		var bh: Dictionary = {}
		for z in state.zones:
			if ef.has("zone") and int(z.get("id", -1)) == int(ef.zone):
				bh = z
		if not keep and not bh.is_empty():
			# Black Hole: instead of upkeep, detonate it — a Heavy attack on every enemy within 15 ft
			if _auto_for(t) or await _ask_for(t, str(ef.name), "Detonate the Black Hole (a Heavy attack on every enemy within 15 ft)?", [{"id": "yes", "label": "Detonate"}, {"id": "no", "label": "Let it fade"}]) == "yes":
				await _black_hole_detonate(t, bh)
			state.zones.erase(bh)
			_draw_zones()
		var lines := abl().pay_upkeep(t, ef) if keep else abl().drop_effect(t, ef)
		for l in lines:
			_log(l)
		if keep and not bh.is_empty():
			await _black_hole_pull(t, bh)
	_after_combat_change()


## The encounter's end: deaths, recovery, injuries onto the sheets, the campaign log.
func finish_encounter() -> void:
	if not in_combat():
		return
	for l in cmb().finish_conclusion():
		_log(l)
	if gm:
		gm.rested_recently = false      # a fight passed: the next Rest needs no question
	injuries_to_sheets()
	if Session.campaign:
		Session.campaign.add_log("fight", "A fight ended.")
	_after_combat_change()


func begin_round() -> void:
	for l in cmb().begin_turns():
		_log(l)
	await _stars_fall()
	_after_combat_change()
	_focus_token(cmb().current_id())


# ---------------------------------------------------------------- condition tool + GM move

func _condition_tools(t: Dictionary) -> void:
	var c := cmb()
	info_box.add_child(_heading("Conditions"))
	for n in c.conds(t).keys():
		var e: Dictionary = c.conds(t)[n]
		var row := HBoxContainer.new()
		info_box.add_child(row)
		var l := _rich("%s%s" % [Combat.cond_label(n, int(e.get("value", 0))), c.until_text(e.get("until", {}))])
		row.add_child(l)
		var x := _button("×", func():
			c.remove_condition(t, n)
			_log("[b]%s[/b]: %s removed." % [t.name, str(n).capitalize()])
			_after_combat_change())
		x.tooltip_text = "Remove"
		row.add_child(x)
	for ef in t.get("effects", []):
		var row2 := HBoxContainer.new()
		info_box.add_child(row2)
		var up := Abilities.upkeep_text(ef)
		row2.add_child(_rich("Active: [b]%s[/b]%s" % [ef.name, (" (upkeep %s)" % up) if up != "" else ""]))
		row2.add_child(_button("End", func():
			for ln in abl().drop_effect(t, ef):
				_log(ln)
			_after_combat_change()))
	var add := HBoxContainer.new()
	info_box.add_child(add)
	var co := OptionButton.new()
	var keys := Combat.CONDITIONS.keys()
	keys.sort()
	for k in keys:
		co.add_item(Combat.cond_label(k, 0).get_slice(" (", 0).replace(" 0", " X"))
		co.set_item_metadata(co.item_count - 1, k)
	add.add_child(_fit(co))
	var val := SpinBox.new()
	val.min_value = 0
	val.max_value = 99
	val.value = 1
	val.custom_minimum_size.x = 70
	add.add_child(val)
	var du := OptionButton.new()
	for d in ["until removed", "end of the encounter", "end of its next turn", "start of the acting one's next turn"]:
		du.add_item(d)
	_fit(du)
	du.fit_to_longest_item = false
	var add2 := HBoxContainer.new()
	info_box.add_child(add2)
	add2.add_child(du)
	add2.add_child(_button("Add", func():
		var n: String = co.get_item_metadata(co.selected)
		var until := {}
		if du.selected == 2:
			until = c.until_end_of_next(int(t.id))
		elif du.selected == 3 and c.current_id() >= 0:
			until = c.until_start_of(c.current_id())
		for ln in c.add_condition(t, n, int(val.value), until, c.current_id(), true, false):     # the GM sets value and duration as given
			_log("[b]GM[/b]:" + ln)
		if du.selected == 0 and t.get("conditions", {}).has(n):
			t.conditions[n]["keep"] = true      # "until removed": Finish encounter leaves it on
		_after_combat_change()))
	# lasting zones (Flame Wall, Spike Field, swarms...)
	for zi in state.zones.size():
		var zrow := HBoxContainer.new()
		info_box.add_child(zrow)
		var z: Dictionary = state.zones[zi]
		zrow.add_child(_rich("Zone: [b]%s[/b] (%s)" % [z.name, state.token(int(z.owner)).get("name", "?")]))
		var zidx := zi
		zrow.add_child(_button("Clear", func(): cmb().remove_zone(zidx); _draw_zones(); _show_info()))
	# ability terrain still on the map (walls, nets, ice...): clear it when the effect ends
	for pi in state.placed.size():
		var prow := HBoxContainer.new()
		info_box.add_child(prow)
		prow.add_child(_rich("On the map: [b]%s[/b] (%d squares)" % [state.placed[pi].name, (state.placed[pi].cells as Array).size()]))
		var pidx := pi
		prow.add_child(_button("Clear", func(): clear_placed(pidx); _show_info()))
	# falling (rulebook: 1d6 true damage per 10 ft, prone at 30 ft+; jumping down counts 30 ft less)
	var fall := HBoxContainer.new()
	info_box.add_child(fall)
	var fall_lab := Label.new()
	fall_lab.text = "Fall"
	fall_lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fall.add_child(fall_lab)
	var fft := SpinBox.new()
	fft.min_value = 10
	fft.max_value = 1000
	fft.step = 10
	fft.value = 20
	fft.suffix = "ft"
	fft.custom_minimum_size.x = 90
	fall.add_child(fft)
	var jumped := CheckBox.new()
	jumped.text = "jumped"
	jumped.tooltip_text = "Jumping down on purpose counts the fall as 30 ft lower."
	fall.add_child(jumped)
	info_box.add_child(_button("Take fall damage", func():
		var fl := c.fall_damage(t, int(fft.value), jumped.button_pressed)
		_log("[b]%s[/b] falls %d ft%s." % [t.name, int(fft.value), " (jumped)" if jumped.button_pressed else ""])
		for ln in fl:
			_log(ln)
		if fl.is_empty():
			_log("   No damage.")
		_after_combat_change()))
	var gm := CheckButton.new()
	gm.text = "GM move: place tokens freely"
	gm.button_pressed = gm_move
	gm.tooltip_text = "Move any token anywhere it fits, without AP or opportunity attacks (for abilities that leap, teleport or shove)."
	gm.toggled.connect(func(on):
		gm_move = on
		_recompute_reach())
	info_box.add_child(gm)


# ================================================================ skill encounters (step 7)

var event_skill := {}   # event id -> chosen skill


## Skill Check (skill encounter) / Skill Engage (combat, 2 AP) against each active event.
func _event_tools(t: Dictionary) -> void:
	var c := cmb()
	var live := state.events.filter(func(e): return not e.cleared and not e.failed)
	if live.is_empty():
		return
	info_box.add_child(_heading("Events"))
	for ev in live:
		info_box.add_child(_rich("[b]%s[/b]  HP %d/%d · hazard %d/%d · DC %d" % [ev.name, int(ev.hp), int(ev.max_hp), int(ev.hazard), int(ev.max_hazard), int(ev.dc)]))
		var row := HBoxContainer.new()
		info_box.add_child(row)
		var so := OptionButton.new()
		var skills := RulesConst.SKILLS.keys()
		var cur: String = event_skill.get(int(ev.id), "")
		for sk in skills:
			var used := c.skill_used_on(t, ev, sk)
			so.add_item("%s %+d%s" % [sk, c.skill_bonus(t, sk), "  (used)" if used else ""])
			so.set_item_metadata(so.item_count - 1, sk)
			so.set_item_disabled(so.item_count - 1, used)
			if sk == cur:
				so.select(so.item_count - 1)
		so.item_selected.connect(func(i): event_skill[int(ev.id)] = so.get_item_metadata(i))
		_fit(so)
		so.fit_to_longest_item = false
		row.add_child(so)
		var label := "Skill Check" if c.mode() == "skill" or not c.active() else "Skill Engage (2 AP)"
		row.add_child(_button(label, func():
			var sk: String = so.get_item_metadata(so.selected)
			if is_client():
				net.intent({"what": "skill_event", "id": int(t.id), "event": int(ev.id), "skill": sk})
				return
			var r := c.skill_check_event(t, ev, sk)
			if not r.ok:
				_log("[color=#%s]%s[/color]" % [C_BAD.to_html(false), r.why])
			for l in r.lines:
				_log(l)
			_after_combat_change()))


# ================================================================ online play (step 8)

func online() -> bool:
	return net != null


func is_client() -> bool:
	return net != null and net.role == "join"


## May this table's user act for token `t`? The GM (host or offline) controls everything.
func can_control(t: Dictionary) -> bool:
	if t.is_empty():
		return false
	return not is_client() or my_tokens.has(int(t.id))


## Ask whoever decides for token `t`: a connected player's PC gets the question, else the GM.
func _ask_for(t: Dictionary, title: String, body: String, options: Array) -> String:
	if net and net.role == "host" and not t.is_empty():
		var peer := net.peer_for_token(int(t.id))
		if peer > 0:
			return await net.ask_remote(peer, title, body, options)
	return await _ask(title, body, options)


func _apply_role_ui() -> void:
	var bar: Node = status_label.get_parent()
	if is_client():
		for b in bar.get_children():
			if b is Button and b.text in ["Save table", "Load table", "New map", "GM tools"]:
				b.visible = false
			if b is MenuButton:   # the phone's folded menu
				var pm := (b as MenuButton).get_popup()
				for i in range(pm.item_count - 1, -1, -1):
					if pm.get_item_text(i) in ["Save table", "Load table", "New map"]:
						pm.remove_item(i)
		paint_btn.visible = false
		paint_opt.visible = false
		for b in token_list.get_parent().get_children():
			if b is HBoxContainer:
				for bb in b.get_children():
					if bb is Button and bb.text == "Add monster…":
						bb.visible = false
	_update_net_label()


func _update_net_label() -> void:
	if net_label == null:
		return
	if net == null:
		net_label.text = ""
		return
	if net.role == "host":
		net_label.text = "Room %s · %d player%s" % [net.link.code if net.link.code != "" else "…", net.peers.size(), "" if net.peers.size() == 1 else "s"]
	else:
		net_label.text = ("Room %s" % net.link.code) + ("" if net.link.open else " (offline)")


## A player's character, sent by their PC (no file here: the sheet rides on the token).
func add_character_sheet(sheet: Dictionary, owner_key: String) -> Dictionary:
	if UserMinis.adopt(sheet):
		refresh_minis()
	sheet.erase("mini_file")    # stored now; the token's copy of the sheet goes to every player
	var ch := Character.from_dict(sheet)
	if ch.name == "":
		return {}
	var n := BattleMap.size_cells(FormSize.of_character(ch))
	var cell := state.free_cell_near(Vector2i(3, state.map.height / 2), n)
	var t := state.add_token({"name": ch.name, "kind": "pc", "side": "party", "cell": [cell.x, cell.y],
		"size": FormSize.of_character(ch), "hp": ch.max_hp(), "max_hp": ch.max_hp(), "speed": ch.speed(), "sheet": sheet, "owner": owner_key,
		"injuries": ch.injuries.duplicate()})
	if Session.campaign and not is_client():
		Session.campaign.keep_sheet(Campaign.char_key(sheet, owner_key), sheet, owner_key)
	characters[int(t.id)] = ch
	_make_token(t)
	_refresh_token_list()
	return t


## Player: show the GM's latest table.
func apply_snapshot(m: Dictionary) -> void:
	var keep := selected
	var st: Dictionary = m.get("state", {})
	var map_json := JSON.stringify(st.get("map", {}))
	state = TableState.from_dict(st)
	characters.clear()
	var sheets: Dictionary = m.get("sheets", {})
	for k in sheets:
		characters[int(k)] = Character.from_dict(sheets[k])
	var first_seat := my_tokens.is_empty()
	my_tokens = (m.get("you", {}).get("tokens", []) as Array).map(func(x): return int(x))
	player_view = true
	if map_json != _last_map_json:
		_last_map_json = map_json
		_rebuild_map()
	else:
		_rebuild_fog()
	var old := token_nodes
	token_nodes = {}
	for t in state.tokens:
		var tid := int(t.id)
		var node: Node3D = old.get(tid)
		if node and str(node.get_meta("sig", "")) == _token_sig(t):
			old.erase(tid)
			token_nodes[tid] = node
			var to := _token_pos(t)
			if node.position.distance_to(to) > 0.01:
				var tw := create_tween()
				tw.tween_property(node, "position", to, clampf(node.position.distance_to(to) * 0.12, 0.12, 0.8))
			_update_token_label(t)
		else:
			var mv := _move_of(node) if node else []
			if node:
				old.erase(tid)
				node.queue_free()
			_make_token(t)
			_carry_move(tid, mv)
	for id in old:
		old[id].queue_free()
	_redraw_log()
	selected = keep if not state.token(keep).is_empty() else (my_tokens[0] if not my_tokens.is_empty() else -1)
	_refresh_chat_to()
	_refresh_trades()
	if first_seat and not my_tokens.is_empty():
		_focus_token(my_tokens[0])
		cam_pivot.position = Vector3(pad_cursor.x, 0, pad_cursor.y)
	_refresh_token_list()
	_refresh_combat_panel()
	if not busy and modal == null:
		_recompute_reach()
		_show_info()
	_draw_zones()
	_update_net_label()
	_refresh_chat_to()


## Host: a player asked to do something. Only their own tokens, checked by the same rules.
func remote_intent(peer: int, key: String, m: Dictionary) -> void:
	var what := str(m.get("what", ""))
	var seat: Dictionary = state.seats.get(key, {})
	var mine: Array = (seat.get("tokens", []) as Array).map(func(x): return int(x))
	var who := str(seat.get("name", "A player"))
	if what.begins_with("camp_"):
		camp_ui.remote(peer, key, who, m)
		return
	if what == "roll":
		var t0 := state.token(int(m.get("id", -1)))
		_roll_as(str(t0.name) if not t0.is_empty() and mine.has(int(t0.id)) else who, str(m.get("expr", "")))
		return
	var t := state.token(int(m.get("id", -1)))
	if t.is_empty() or not mine.has(int(t.id)):
		net.toast(peer, "That isn't your character.")
		return
	if what == "set_mini":
		set_mini(t, str(m.get("mini", "")))
		return
	if what == "react_pref":
		var pv := str(m.get("pref", "fits"))
		if TableReactions.PREFS.has(pv):
			t.react_pref = pv
			_after_combat_change()
		return
	if busy or moving or modal != null:
		net.toast(peer, "Wait a moment — something is still being resolved.")
		return
	if m.has("weapon"):
		weapon_choice[int(t.id)] = int(m.weapon)
	match what:
		"move":
			var dest := Vector2i(int(m.cell[0]), int(m.cell[1]))
			var rb := reach_budget(t, str(m.get("mode", "move")))
			if int(rb.budget) <= 0:
				net.toast(peer, "%s can't move right now." % t.name)
				return
			if m.get("path") is Array and not (m.path as Array).is_empty():
				# a path drawn by hand: same checks as at the player's end
				var cells: Array[Vector2i] = []
				for v in m.path:
					cells.append(Vector2i(int(v[0]), int(v[1])))
				var bl := state.blockers_for(t)
				var ck := state.map.check_path(TableState.cell_of(t), cells, BattleMap.size_cells(t.size), bl.enemies, bl.others, state._ignore(t))
				if not ck.ok or int(ck.cost) > int(rb.budget) or not state.mount_of(t).is_empty() or t.has("staff"):
					net.toast(peer, "%s can't take that path (%s)." % [t.name, ck.why if not ck.ok else "too far"])
					return
				var mp: Array[Vector2i] = [TableState.cell_of(t)]
				mp.append_array(cells)
				await _move_token(t, mp, path_reach(mp, ck.costs), str(rb.mode), false)
				return
			var rch := state.move_reach(t, int(rb.budget), str(rb.mode), climb_full_speed(t), rises_stop(t, str(rb.mode) if in_combat() else "move", false))	  # PRIVATE BUILD 2026-12-18 (move preview; Claude Opus): the same reach as the outline
			var path := BattleMap.path_to(rch, dest) if rch.has(dest) else ([] as Array[Vector2i])
			if path.is_empty():
				net.toast(peer, "%s can't reach that square." % t.name)
				return
			await _move_token(t, path, rch, str(rb.mode), false)
		"attack":
			var def := state.token(int(m.get("target", -1)))
			var chk := cmb().attack_check(t, def, str(m.get("kind", "light")), _weapon_of(t)) if not def.is_empty() else {"ok": false, "why": "no target"}
			if not chk.ok:
				net.toast(peer, str(chk.why))
				return
			await attack(t, def, str(m.kind))
		"grip":
			_set_grip(t, str(m.get("grip", "")))
		"hands":
			var act: Dictionary = m.act if m.get("act") is Dictionary else {}
			var hk := Combat.Hands.check(cmb(), t, act)
			if not hk.ok:
				net.toast(peer, str(hk.why))
				return
			await _hands_act(t, act)
		"ability":
			var ab := {}
			for cd in abl().list_for(t) + _item_cards(t):
				if str(cd.id) == str(m.get("ab", "")):
					ab = cd
			var x := int(m.get("x", 0))
			if ab.is_empty() or not abl().check(t, ab, {"x": x}).ok:
				net.toast(peer, "Can't use that now: %s" % (abl().check(t, ab, {"x": x}).why if not ab.is_empty() else "unknown ability"))
				return
			var targets := []
			for id in m.get("targets", []):
				var o := state.token(int(id))
				if not o.is_empty() and (int(o.id) == int(t.id) or abl().valid_target(t, o, ab, _weapon_of(t)).ok):
					targets.append(o)
			var aim: Array = m.get("aim", [])
			if aim.size() == 2 and not abl().area_of(ab).is_empty():
				exec_area = {"area": abl().area_of(ab), "aim": Vector2i(int(aim[0]), int(aim[1]))}
				# the player's game doesn't know the hidden creatures: an area also catches those
				# standing in it (ruling 63)
				for o in abl().area_hits(t, ab, exec_area.area, exec_area.aim):
					if not targets.has(o) and cmb().is_hidden_from(o, t) and abl().valid_target(t, o, ab, _weapon_of(t), true).ok:
						targets.append(o)
			elif str(abl().target_kind(ab)) in ["enemies_in_range", "allies_in_range"]:
				for o in abl().area_targets(t, ab, _weapon_of(t)):
					if not targets.has(o) and cmb().is_hidden_from(o, t):
						targets.append(o)
			await _execute_ability(t, ab, targets, x)
		"react_pref":
			pass      # (handled above, before the busy check)
		"action":
			_basic_action_for(t, str(m.get("act", "")))
		"set_attachment":
			set_attachment(t, str(m.get("weapon", "")).left(80), str(m.get("item", "")), str(m.get("element", "arcane")))
		"attachment":
			for l in cmb().use_attachment(t, str(m.get("act", "")), str(m.get("weapon", ""))):
				_log(l)
			inv.take_reload_shells(t)
			_after_combat_change()
		"inv":
			# PRIVATE BUILD (inventory): a player's inventory button; never the GM-only acts
			var ir := inv.act(t, m, false)
			if not ir.ok:
				net.toast(peer, str(ir.why))
		"taction":
			var tg2 := state.token(int(m.get("target", -1)))
			if not tg2.is_empty():
				_target_action(t, tg2, str(m.get("act", "")))
		"prepare":
			if cmb().current_id() == int(t.id):
				for l in cmb().prepare(t, int(m.get("ap", 1)), str(m.get("text", "")).left(200)).lines:
					_log(l)
				await _stars_fall()
				_after_combat_change()
		"trigger_prepared":
			for l in cmb().trigger_prepared(t):
				_log(l)
			_after_combat_change()
		"escape_rp":
			var er := cmb().escape_grapple(t, true)
			for l in er.lines:
				_log(l)
			_after_combat_change()
		"delay":
			for l in cmb().delay(t, int(m.get("init", 0))):
				_log(l)
			_after_combat_change()
		"push":
			var def2 := state.token(int(m.get("target", -1)))
			if not def2.is_empty():
				await _push_flow(t, def2)
		"end_turn":
			if cmb().current_id() == int(t.id):
				_end_turn()
		"staff_fly":
			staff_fly(t, str(m.get("item", "")))
		"staff_land":
			staff_land(t)
		"staff_mode":
			staff_mode(t)
		"staff_target":
			staff_target(t, int(m.get("target", -1)))
		"staff_reload":
			staff_reload(t)
		"staff_config":
			if typeof(m.get("config")) == TYPE_DICTIONARY:
				staff_config(t, str(m.get("item", "")), m.config)
		"staff_fire":
			var sft := state.token(int(m.get("target", -1)))
			if not sft.is_empty():
				await staff_fire(t, str(m.get("weapon", "")), sft, str(m.get("kind", "")))
		"mount_bring":
			bring_mount(t, str(m.get("item", "")))
		"mount":
			mount_up(t, state.token(int(m.get("mount", -1))), bool(m.get("fast", false)))
		"dismount":
			dismount(t, bool(m.get("fast", false)))
		"fly":
			set_flying(t, bool(m.get("on", true)))
		"height":
			for l in cmb().change_height(t, int(m.get("delta", 0))):
				_log(l)
			_after_combat_change()
			_rebuild_tokens()
		"steer":
			steer_ship(t, Vector2i(int(m.get("dx", 0)), int(m.get("dy", 0))), int(m.get("dist", 0)), int(m.get("dz", 0)))
		"mount_special":
			await mount_special(t, str(m.get("special", "")), int(m.get("target", -1)))
		"mount_attack":
			var md := state.token(int(m.get("target", -1)))
			if not md.is_empty():
				await mount_attack(t, md, str(m.get("kind", "light")))
		"check":
			do_check(t, str(m.get("check", "")), str(m.get("skill", "")), int(m.get("dc", 15)))
		"skill_event":
			var ev := cmb().event(int(m.get("event", -1)))
			var r := cmb().skill_check_event(t, ev, str(m.get("skill", "")))
			if not r.ok:
				net.toast(peer, str(r.why))
			for l in r.lines:
				_log(l)
			_after_combat_change()
		"conclude":
			for l in cmb().conclusion_action(t, str(m.get("act", ""))):
				_log(l)
			_after_combat_change()
		"trade_open":
			var o := state.token(int(m.get("with", -1)))
			if not o.is_empty() and o.get("kind", "") == "pc":
				trade_open(int(t.id), int(o.id))
		"trade_offer":
			trade_offer(int(m.get("trade", -1)), int(t.id), int(m.get("clim", 0)), m.get("items", {}))
		"trade_accept":
			trade_accept(int(m.get("trade", -1)), int(t.id), bool(m.get("on", true)))
		"trade_cancel":
			trade_cancel(int(m.get("trade", -1)), int(t.id))


func _push_flow(att: Dictionary, t: Dictionary) -> void:
	busy = true
	var resist := await _ask_push_resist(t)
	var r := cmb().push(att, t, resist)
	for l in r.lines:
		_log(l)
	if r.moved:
		var node: Node3D = token_nodes[int(t.id)]
		var tw := create_tween()
		tw.tween_property(node, "position", _token_pos(t), 0.15)
		await tw.finished
	busy = false
	_after_combat_change()


# ================================================================ chat, whispers, trades

var whispers: Array = []          # private lines on this PC only: {"text", "time"}
var chat_to: OptionButton
var trade_box: PanelContainer
var _trade_sig := ""


## A private line (whisper) shown only here; never stored in the table or sent on.
func private_line(text: String) -> void:
	var e := {"text": "[color=#6a3fa0]%s[/color]" % text, "time": int(Time.get_unix_time_from_system())}
	whispers.append(e)
	log_label.append_text(str(e.text) + "\n")
	Speech.on_log_line(text)


var _spoken_n := -1        # table log lines already read aloud (or there before we joined)


func _redraw_log() -> void:
	# lines that came in from the GM's game since the last redraw: read aloud if the setting says so
	var n := state.roll_log.size()
	if _spoken_n >= 0 and n > _spoken_n:
		for i in range(_spoken_n, n):
			Speech.on_log_line(str(state.roll_log[i].get("text", "")))
	_spoken_n = n
	log_label.clear()
	var all: Array = state.roll_log.duplicate()
	all.append_array(whispers)
	all.sort_custom(func(a, b): return int(a.get("time", 0)) < int(b.get("time", 0)))
	for e in all:
		log_label.append_text(str(e.text) + "\n")


## Who you can talk to: [{id, name}] (0 = everyone).
func _people() -> Array:
	var out := [{"id": 0, "name": "Everyone (the table)"}]
	if net == null:
		return out
	if net.role == "host":
		for pid in net.peers:
			out.append({"id": int(pid), "name": "Whisper: %s" % net.peers[pid].name})
	else:
		for p in net.people:
			if int(p.id) != net.link.my_id:
				out.append({"id": int(p.id), "name": "Whisper: %s" % p.name})
	return out


func _refresh_chat_to() -> void:
	if chat_to == null:
		return
	chat_to.visible = online()
	var keep := int(chat_to.get_item_id(chat_to.selected)) if chat_to.item_count > 0 else 0
	chat_to.clear()
	for p in _people():
		chat_to.add_item(str(p.name), int(p.id))
	var idx := chat_to.get_item_index(keep)
	chat_to.select(idx if idx >= 0 else 0)


## The roll box: dice are rolled; online, other text is chat (to everyone or a whisper).
func _submit_line(text: String) -> void:
	var t := text.strip_edges()
	if t == "":
		return
	var to := int(chat_to.get_item_id(chat_to.selected)) if chat_to and chat_to.visible and chat_to.item_count > 0 else 0
	if online() and to != 0:
		var to_name := chat_to.get_item_text(chat_to.selected).trim_prefix("Whisper: ")
		net.whisper(to, t)
		private_line("[to %s] %s" % [to_name, t])
		return
	_roll_expr(t)


# ---------------------------------------------------------------- character sheets

## Change a character sheet (awards, trades): the GM's copy, the token, the file if it's on this
## PC, and the player's own file on their PC when they're connected.
func adjust_character(t: Dictionary, exp: int, ip: int, clim: int, items: Dictionary) -> bool:
	var sheet := sheet_of(t)
	if sheet.is_empty():
		return false
	store_sheet(t, Encounter.adjust_sheet(rd, sheet, exp, ip, clim, items))
	return true


## A character token's current sheet (its file, the copy it carries, or the built character).
func sheet_of(t: Dictionary) -> Dictionary:
	var ch: Character = characters.get(int(t.get("id", -1)))
	if ch == null:
		return {}
	var path := str(t.get("character", ""))
	if path != "" and FileAccess.file_exists(path):
		var d = JSON.parse_string(FileAccess.get_file_as_string(path))
		if typeof(d) == TYPE_DICTIONARY:
			var from_file := _built_sheet(d)
			if str(from_file.get("name", "")).strip_edges() != "":
				return from_file
	if t.has("sheet") and typeof(t.sheet) == TYPE_DICTIONARY:
		var embedded := _built_sheet(t.sheet)
		if str(embedded.get("name", "")).strip_edges() != "":
			return embedded
	return ch.to_dict()


## Saves a changed sheet everywhere it lives: the token, its file, the campaign's copy, and the
## player's own device (online).
func store_sheet(t: Dictionary, out: Dictionary) -> void:
	out = _built_sheet(out)
	if str(out.get("name", "")).strip_edges() == "":
		_log("[color=#%s]Could not update %s: the character sheet has no name.[/color]" % [C_BAD.to_html(false), t.get("name", "character")])
		return
	characters[int(t.id)] = Character.from_dict(out)
	if typeof(out.get("injuries")) == TYPE_ARRAY:
		t.injuries = (out.injuries as Array).duplicate()      # Recover / Heal Injury lift the effects
	if t.has("sheet"):
		t.sheet = out
	var path := str(t.get("character", ""))
	if path != "" and FileAccess.file_exists(path):
		var on_disk := UserMinis.for_disk(path, out)      # PRIVATE BUILD 2026-12-18 (the file keeps its own mini; Claude Opus)
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_string(JSON.stringify(on_disk, "\t"))
		f.close()
	if Session.campaign and not is_client():
		Session.campaign.keep_sheet(Campaign.char_key(out, str(t.get("owner", ""))), out, str(t.get("owner", "")))
	if net and net.role == "host":
		var peer := net.peer_for_token(int(t.id))
		if peer > 0:
			net.link.send(peer, {"k": "sheet", "token": int(t.id), "sheet": out})
	if is_inside_tree():
		refresh_minis()       # (equip-on-mini prototype: equipping or unequipping shows on the mini)


## After a fight: injuries rolled at the encounter's end go onto the characters' sheets (they last
## until a Recover / Heal Injury interlude action), and into the campaign log.
func injuries_to_sheets() -> void:
	for t in state.tokens:
		if str(t.get("kind", "")) != "pc":
			continue
		var tok_inj: Array = t.get("injuries", [])
		var sheet := sheet_of(t)
		if sheet.is_empty():
			continue
		var have: Array = sheet.get("injuries", []) if typeof(sheet.get("injuries")) == TYPE_ARRAY else []
		var added := tok_inj.filter(func(x): return not have.has(x))
		if added.is_empty():
			continue
		sheet.injuries = have + added
		store_sheet(t, sheet)
		if Session.campaign:
			Session.campaign.add_log("injury", "%s: %s." % [t.name, ", ".join(added)])


# ---------------------------------------------------------------- trades

func trade_open(a: int, b: int) -> void:
	if is_client():
		net.intent({"what": "trade_open", "id": a, "with": b})
		return
	var tr := Trade.open(state, a, b)
	_log("[b]%s[/b] offers to trade with [b]%s[/b]." % [state.token(a).name, state.token(b).name])
	_refresh_trades(true)


func trade_offer(tr_id: int, side: int, clim: int, items: Dictionary) -> void:
	if is_client():
		net.intent({"what": "trade_offer", "id": side, "trade": tr_id, "clim": clim, "items": items})
		return
	var tr := Trade.find(state, tr_id)
	if tr.is_empty() or not Trade.side_ok(tr, side):
		return
	Trade.set_offer(tr, side, clim, items, characters.get(side))
	_refresh_trades(true)


func trade_accept(tr_id: int, side: int, on: bool) -> void:
	if is_client():
		net.intent({"what": "trade_accept", "id": side, "trade": tr_id, "on": on})
		return
	var tr := Trade.find(state, tr_id)
	if tr.is_empty() or not Trade.side_ok(tr, side):
		return
	if Trade.accept(tr, side, on):
		var why := Trade.problem(tr, characters)
		if why != "":
			_log("[color=#%s]Trade can't go through: %s.[/color]" % [C_BAD.to_html(false), why])
			Trade.accept(tr, side, false)
		else:
			var text := Trade.describe(tr, state, rd)
			for tok in Trade.deltas(tr):
				var dl: Dictionary = Trade.deltas(tr)[tok]
				adjust_character(state.token(int(tok)), 0, 0, int(dl.clim), dl.items)
			state.trades.erase(tr)
			_log("[color=#%s]Trade done:[/color] %s." % [C_OK.to_html(false), text])
	_refresh_trades(true)


func trade_cancel(tr_id: int, side: int) -> void:
	if is_client():
		net.intent({"what": "trade_cancel", "id": side, "trade": tr_id})
		return
	var tr := Trade.find(state, tr_id)
	if tr.is_empty():
		return
	state.trades.erase(tr)
	_log("[b]%s[/b] calls off the trade." % state.token(side).get("name", "Someone"))
	_refresh_trades(true)


func _trade_tools(t: Dictionary) -> void:
	if t.get("kind", "") != "pc" or not can_control(t) or not characters.has(int(t.id)):
		return
	var others := state.tokens.filter(func(o): return o.get("kind", "") == "pc" and int(o.id) != int(t.id) and characters.has(int(o.id)))
	if others.is_empty():
		return
	var row := HBoxContainer.new()
	info_box.add_child(row)
	var o := OptionButton.new()
	for x in others:
		o.add_item("Trade with %s" % x.name, int(x.id))
	_fit(o)
	row.add_child(o)
	row.add_child(_button("Offer", func(): trade_open(int(t.id), o.get_item_id(o.selected))))


## The floating trade window(s): each side edits only its own offer; both must accept.
func _refresh_trades(force := false) -> void:
	if trade_box == null:
		trade_box = _panel(ui.get_child(0))
		trade_box.offset_left = 306
		trade_box.offset_top = 52
		trade_box.offset_right = 900
		trade_box.mouse_filter = Control.MOUSE_FILTER_STOP
	var mine := state.trades.filter(func(tr): return can_control(state.token(int(tr.a))) or can_control(state.token(int(tr.b))))
	var sig := JSON.stringify(mine)
	if sig == _trade_sig and not force:
		return
	_trade_sig = sig
	for c in trade_box.get_children():
		c.queue_free()
	trade_box.visible = not mine.is_empty()
	if mine.is_empty():
		return
	var v := VBoxContainer.new()
	trade_box.add_child(v)
	for tr in mine:
		v.add_child(_heading("Trade: %s ⇄ %s" % [state.token(int(tr.a)).get("name", "?"), state.token(int(tr.b)).get("name", "?")]))
		var cols := HBoxContainer.new()
		cols.add_theme_constant_override("separation", 16)
		v.add_child(cols)
		for side in [int(tr.a), int(tr.b)]:
			cols.add_child(_trade_column(tr, side))
		var bottom := HBoxContainer.new()
		v.add_child(bottom)
		var me := int(tr.a) if can_control(state.token(int(tr.a))) else int(tr.b)
		bottom.add_child(_button("Call off the trade", func(): trade_cancel(int(tr.id), me)))
		v.add_child(_rich("[color=#%s]Both sides must press Accept. Changing an offer clears both acceptances.[/color]" % C_DIM.to_html(false)))


func _trade_column(tr: Dictionary, side: int) -> Control:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var ch: Character = characters.get(side)
	var mine := can_control(state.token(side))
	var g: Dictionary = tr.give[str(side)]
	col.add_child(_rich("[b]%s[/b] gives:%s" % [state.token(side).get("name", "?"), "  [color=#2f6b2a]✓ accepted[/color]" if tr.ok[str(side)] else ""]))
	var clim := SpinBox.new()
	clim.max_value = ch.clim if ch else 0
	clim.value = int(g.clim)
	clim.suffix = "Clim (of %d)" % (ch.clim if ch else 0)
	clim.editable = mine
	col.add_child(clim)
	var spins := {}
	if ch:
		for k in ch.items:
			var row := HBoxContainer.new()
			col.add_child(row)
			var sp := SpinBox.new()
			sp.max_value = int(ch.items[k])
			sp.value = int(g.items.get(k, 0))
			sp.editable = mine
			sp.custom_minimum_size.x = 80
			row.add_child(sp)
			var l := Label.new()
			l.text = "of %d× %s" % [int(ch.items[k]), rd.find("items", "itemId", k).get("name", k)]
			l.clip_text = true
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(l)
			spins[k] = sp
	if mine:
		var send := func():
			var its := {}
			for k in spins:
				if int(spins[k].value) > 0:
					its[k] = int(spins[k].value)
			trade_offer(int(tr.id), side, int(clim.value), its)
		col.add_child(_button("Update my offer", send))
		var acc := _button("Accept" if not tr.ok[str(side)] else "Undo accept", func(): trade_accept(int(tr.id), side, not tr.ok[str(side)]))
		col.add_child(acc)
	return col


# ================================================================ touch (Android player app)

const TOUCH_DRAG := 14.0          # px before a finger press becomes a camera drag
var touches := {}                 # finger index -> position
var touch_start := Vector2.ZERO
var touch_dragged := false
var pinch := {}                   # two fingers: {"dist", "angle", "mid"}
var panels_hidden := false


static func touch_ui() -> bool:
	return Session.touch_ui()


## Fingers on the map: tap = select / preview (a second tap on the same square confirms a move
## or a target), one finger drags the view, two fingers pinch to zoom and twist to turn.
func _touch_input(ev: InputEvent) -> bool:
	if ev is InputEventScreenTouch:
		var st := ev as InputEventScreenTouch
		if st.pressed:
			touches[st.index] = st.position
			if touches.size() == 1:
				touch_start = st.position
				touch_dragged = false
				if painting and not is_client():
					hover_cell = _mouse_cell(st.position)
					_paint(hover_cell)
					_show_hover()
			pinch = {}
		else:
			var was_single := touches.size() == 1
			if was_single and painting and editor and not is_client():
				editor.release(_mouse_cell(st.position))
			touches.erase(st.index)
			pinch = {}
			if was_single and not touch_dragged and st.index == 0:
				_touch_tap(st.position)
		return true
	if ev is InputEventScreenDrag:
		var sd := ev as InputEventScreenDrag
		touches[sd.index] = sd.position
		if touches.size() == 1:
			if painting and not is_client():
				# painting: one finger paints (two fingers still move the view)
				touch_dragged = true
				var pc := _mouse_cell(sd.position)
				if pc != hover_cell:
					hover_cell = pc
					_paint(pc, true)
					_show_hover()
				return true
			if not touch_dragged and sd.position.distance_to(touch_start) > TOUCH_DRAG:
				touch_dragged = true
			if touch_dragged:
				_pan(Vector2(-sd.relative.x, -sd.relative.y) * dist * 0.0022)
		elif touches.size() >= 2:
			touch_dragged = true
			var ks := touches.keys()
			var a: Vector2 = touches[ks[0]]
			var b: Vector2 = touches[ks[1]]
			var now := {"dist": a.distance_to(b), "angle": (b - a).angle(), "mid": (a + b) * 0.5}
			if not pinch.is_empty():
				if float(now.dist) > 1.0:
					dist *= float(pinch.dist) / float(now.dist)
				yaw -= wrapf(float(now.angle) - float(pinch.angle), -PI, PI)
				pitch += (float(now.mid.y) - float(pinch.mid.y)) * 0.004
				_update_camera()
			pinch = now
		return true
	return false


func _touch_tap(pos: Vector2) -> void:
	var c := _mouse_cell(pos)
	if not state.map.in_bounds(c):
		if target_mode != "":
			_cancel_target()
		return
	var t := _token_here(c) if target_mode != "" else _pick_token(c)
	# moving or targeting: the first tap shows what would happen, the second does it
	var needs_confirm := (target_mode != "" and not t.is_empty()) or (target_mode == "" and selected >= 0 and t.is_empty() and reach.has(move_dest(c)) and not manual_active())
	if needs_confirm and c != hover_cell:
		hover_cell = c
		_show_hover()
		status_label.text += "   — tap again to confirm"
		return
	hover_cell = c
	_left_click(c)


func _toggle_panels() -> void:
	panels_hidden = not panels_hidden
	var root: Control = ui.get_child(0)
	for p in root.get_children():
		if p is PanelContainer and p != modal and not (str(p.name) in ["Toolbar", "TopStrip"]) and p != move_bar:
			if p == trade_box and not panels_hidden:
				_refresh_trades(true)
				continue
			if p == drawer or p == right_panel or p == roll_toast or str(p.name) == "TurnStrip":
				continue
			p.visible = not panels_hidden
	open_drawer(drawer_tool)
	_show_info()
	_refresh_turn_strip()
	if pad_hint:
		(pad_hint.get_meta("panel") as Control).visible = pad_active and not panels_hidden


# ================================================================ mounts (step 12)

## Keeps each ridden mount under its rider (the rider is the one who moves).
## A character's table passive from ability_effects.json ("passive": name).
func has_passive(t: Dictionary, name: String) -> bool:
	var ch: Character = characters.get(int(t.get("id", -1)))
	if ch == null:
		return false
	for idx in ch.abilities:
		var ab := rd.find("abilities", "indexId", str(idx))
		if str(Abilities.effects_table().get(str(ab.get("trueAbilityId", "")), {}).get("passive", "")) == name:
			return true
	return false


func _sync_mounts() -> void:
	for t in state.tokens:
		if not t.has("mount"):
			continue
		var m := state.mount_of(t)
		if m.is_empty() or bool(m.get("dead", false)):
			t.erase("mount")
			continue
		if TableState.cell_of(m) != TableState.cell_of(t) and not moving:
			m.cell = t.cell.duplicate()
		var mn: Node3D = token_nodes.get(int(m.id))
		if mn and not moving:
			mn.position = _token_pos(m)
		var rn: Node3D = token_nodes.get(int(t.id))
		if rn and not moving:
			rn.position = _token_pos(t)


## The Mount items on a character's sheet that aren't on the table yet.
func mounts_to_bring(t: Dictionary) -> Array:
	var ch: Character = characters.get(int(t.id))
	if ch == null:
		return []
	var out: Array = []
	for id in ch.items:
		var s := Mounts.stats(rd.find("items", "itemId", str(id)))
		if s.is_empty() or not bool(s.can_fight):
			continue
		var have := state.tokens.filter(func(x): return str(x.get("kind", "")) == "mount" and int(x.get("owner_token", -1)) == int(t.id) and str(x.custom.mount.item) == str(id)).size()
		if have < int(ch.items[id]):
			out.append(s)
	return out


## Puts a character's mount on the table next to them.
func bring_mount(t: Dictionary, item_id: String) -> Dictionary:
	if is_client():
		net.intent({"what": "mount_bring", "id": int(t.id), "item": item_id})
		return {}
	var s := {}
	for x in mounts_to_bring(t):
		if str(x.item) == item_id:
			s = x
	if s.is_empty():
		return {}
	var n := BattleMap.size_cells(str(s.size))
	var cell := state.free_cell_near(TableState.cell_of(t) + Vector2i(1, 0), n)
	var m := state.add_token({"name": "%s's %s" % [str(t.name).split(" ")[0], s.name], "kind": "mount", "side": t.side,
		"cell": [cell.x, cell.y], "size": str(s.size), "hp": int(s.hp), "max_hp": int(s.hp), "speed": int(s.speed),
		"custom": Mounts.custom_block(s), "owner_token": int(t.id)})
	_make_token(m)
	_refresh_token_list()
	_log("[b]%s[/b] brings %s." % [t.name, m.name])
	return m


func _adjacent_mounts(t: Dictionary) -> Array:
	return state.tokens.filter(func(m): return str(m.get("kind", "")) == "mount" and not m.has("rider") and not bool(m.get("dead", false)) \
		and str(m.side) == str(t.side) and cmb().distance_ft(t, m) <= 5)


## Mount up: 1 AP in a fight, or a Riding check DC 20 for 0 AP (a failure still costs the 1 AP).
func mount_up(t: Dictionary, m: Dictionary, fast := false) -> void:
	if is_client():
		net.intent({"what": "mount", "id": int(t.id), "mount": int(m.get("id", -1)), "fast": fast})
		return
	if m.is_empty() or m.has("rider") or t.has("mount") or not _adjacent_mounts(t).has(m):
		return
	if in_combat() and not _pay_mount_ap(t, fast, "mounts"):
		return
	t.mount = int(m.id)
	m.rider = int(t.id)
	t.cell = m.cell.duplicate()
	_log("[b]%s[/b] mounts %s." % [t.name, m.name])
	_after_mount_change()


## Dismount onto a free square next to the mount (same costs as mounting).
func dismount(t: Dictionary, fast := false) -> void:
	if is_client():
		net.intent({"what": "dismount", "id": int(t.id), "fast": fast})
		return
	var m := state.mount_of(t)
	if m.is_empty():
		return
	if in_combat() and not _pay_mount_ap(t, fast, "dismounts"):
		return
	var n := BattleMap.size_cells(str(m.size))
	var mc := TableState.cell_of(m)
	var spot := Vector2i(-1, -1)
	for y in range(mc.y - 1, mc.y + n + 1):
		for x in range(mc.x - 1, mc.x + n + 1):
			var c := Vector2i(x, y)
			if state.map.fits(c, 1) and state.token_at(c).is_empty() and spot == Vector2i(-1, -1):
				spot = c
	if int(m.get("elev", 0)) > 0:
		# in the air: jumping off (rulebook: a jump counts the fall 30 ft lower); the mount stays up
		_log("[b]%s[/b] jumps off %s." % [t.name, m.name])
		for l in cmb().throw_rider(t, "jumps off in the air", false, false, true):
			_log(l)
		_after_mount_change()
		return
	t.erase("mount")
	m.erase("rider")
	m.erase("flying")
	if spot != Vector2i(-1, -1):
		t.cell = [spot.x, spot.y]
	_log("[b]%s[/b] dismounts." % t.name)
	if m.get("dullahan", false):
		state.tokens.erase(m)      # Dullahan's Mount: the horse vanishes
		_log("   The black horse fades away.")
		_rebuild_tokens()
	_after_mount_change()


func _pay_mount_ap(t: Dictionary, fast: bool, verb: String) -> bool:
	if fast:
		var ch: Character = characters.get(int(t.id))
		if ch:
			var r := Checks.skill_check(dice, ch, "Riding", Mounts.MOUNT_DC)
			_log("[b]%s[/b] Riding check to %s quickly: d20 [%d] %+d = [b]%d[/b] %s" % [t.name, verb.trim_suffix("s"), r.d20, r.bonus, r.total, _mark(r.success)])
			if r.success:
				return true
	if int(t.get("ap", 0)) < 1:
		_log("[color=#%s]%s needs 1 AP.[/color]" % [C_BAD.to_html(false), t.name])
		return false
	cmb().spend_ap(t, 1)
	return true


## A flying mount takes off (straight-line flight) or lands (walks at 20 ft, any direction).
func set_flying(t: Dictionary, on: bool) -> void:
	if is_client():
		net.intent({"what": "fly", "id": int(t.id), "on": on})
		return
	var m := state.mount_of(t)
	if m.is_empty() or not bool(m.custom.mount.get("flying", false)):
		return
	if on:
		m.flying = true
	else:
		if int(m.get("elev", 0)) > BattleMap.FEET:
			_log("[color=#%s]%s is %d ft up: fly down first (Up/Down row), then land.[/color]" % [C_BAD.to_html(false), m.name, int(m.elev)])
			return
		m.erase("flying")
		m.erase("elev")
	_log("[b]%s[/b] %s on %s." % [t.name, "takes to the air" if on else "lands", m.name])
	_after_mount_change()


## The rider commands the mount's basic attack, paying with the rider's own AP.
func mount_attack(t: Dictionary, def: Dictionary, kind: String, amods := {}) -> void:
	if is_client():
		net.intent({"what": "mount_attack", "id": int(t.id), "target": int(def.id), "kind": kind})
		return
	var m := state.mount_of(t)
	if m.is_empty() or def.is_empty():
		return
	m.ap = int(t.get("ap", 0))      # the mount acts on the rider's AP
	m.rp = int(t.get("rp", 0))
	var chk := cmb().attack_check(m, def, kind, _weapon_of(m), amods)
	if not chk.ok:
		_log("[color=#%s]%s[/color]" % [C_BAD.to_html(false), chk.why])
		m.erase("ap")
		m.erase("rp")
		return
	await attack(m, def, kind, amods)
	t.ap = int(m.get("ap", 0))
	m.erase("ap")
	m.erase("rp")
	_after_mount_change()


## Mount special abilities (Mounted Combat: "you can activate by using your AP. These special
## abilities can each only be used once per round"): the Wyvern's Breath Weapon (1 AP, a Light attack
## on every enemy in a 30 ft cone, the mount's stats, the wyrm type's damage) and the Wolf's Topple
## Prey (2 AP, a Light attack, +2 to hit per ally of yours other than you within 5 ft of the target,
## on damage the target is knocked prone).
const WYRM_TYPES := ["fire", "frost", "lightning", "water", "wind", "earth", "dark", "holy", "arcane"]


func mount_special_why(t: Dictionary, what: String) -> String:
	var m := state.mount_of(t)
	if m.is_empty():
		return "not riding"
	if not in_combat() or not cmb().is_current(t):
		return "not your turn"
	if (t.get("mount_specials", []) as Array).has(what):
		return "once per round"
	if int(t.get("ap", 0)) < (1 if what == "breath" else 2):
		return "not enough AP"
	return ""


func mount_special(t: Dictionary, what: String, aim_id: int) -> void:
	if is_client():
		net.intent({"what": "mount_special", "id": int(t.id), "special": what, "target": aim_id})
		return
	var why := mount_special_why(t, what)
	var m := state.mount_of(t)
	var aim := state.token(aim_id)
	if why != "" or aim.is_empty():
		_log("[color=#%s]%s can't: %s.[/color]" % [C_BAD.to_html(false), m.get("name", "The mount"), why if why != "" else "no target"])
		return
	var c := cmb()
	var used: Array = t.get("mount_specials", [])
	used.append(what)
	t.mount_specials = used
	if what == "breath":
		var dt := str(m.get("wyrm", "fire"))
		var area := {"shape": "cone", "length": 30, "angle": 90, "who": "enemies"}
		var hits: Array = abl().area_hits(m, {}, area, TableState.cell_of(aim)).filter(func(o): return Combat.hostile(o, t))
		c.spend_ap(t, 1)
		_log("[b]%s[/b] commands %s: Breath Weapon (%s), a 30 ft cone (1 AP)." % [t.name, m.name, dt.capitalize()])
		_log_mask = hits.filter(func(o): return c.is_hidden_from(o, t) or state.hidden_from_players(o)).map(func(o): return str(o.name))
		for o in hits:
			await mount_attack(t, o, "light", {"free": true, "dtype": dt, "range_ft": 999, "ranged": false})    # the cone already chose who is hit
		_log_mask = []
	else:
		var allies := state.tokens.filter(func(o): return int(o.id) != int(t.id) and int(o.id) != int(m.id) and not Combat.hostile(o, t) \
			and c.alive(o) and not bool(o.get("downed", false)) and c.distance_ft(o, aim) <= 5).size()
		c.spend_ap(t, 2)
		_log("[b]%s[/b] commands %s: Topple Prey on %s (2 AP, +%d to hit)." % [t.name, m.name, aim.name, 2 * allies])
		var hp0 := int(aim.get("hp", 0)) + int(aim.get("temp_hp", 0))
		await mount_attack(t, aim, "light", {"free": true, "acc_mod": 2 * allies})
		if c.alive(aim) and int(aim.get("hp", 0)) + int(aim.get("temp_hp", 0)) < hp0 and not bool(aim.get("prone", false)):
			for l in c.add_condition(aim, "prone"):
				_log(l)
	_after_mount_change()


func _after_mount_change() -> void:
	_sync_mounts()
	_recompute_reach()
	_show_info()
	_refresh_combat_panel()


func _mount_tools(t: Dictionary) -> void:
	if t.kind == "mount":
		var s: Dictionary = t.custom.mount
		info_box.add_child(_rich("[color=#%s]Mount: %s ft, %s%s. %s %s[/color]" % [C_DIM.to_html(false), int(s.speed), str(s.size),
			", flies" if bool(s.flying) else "", " Ridden by %s." % state.rider_of(t).get("name", "?") if t.has("rider") else "Nobody riding it.",
			"Only moves when its rider moves."]))
		info_box.add_child(_rich("[color=#%s]%s[/color]" % [C_DIM.to_html(false), _short_text(str(s.text), 600)]))
		if str(s.get("item", "")) == "wyvern":
			_wyrm_row(t)
		return
	if t.kind != "pc" or not can_control(t):
		return
	var m := state.mount_of(t)
	if m.is_empty():
		var bring := mounts_to_bring(t)
		var near := _adjacent_mounts(t)
		if bring.is_empty() and near.is_empty():
			return
		info_box.add_child(_heading("Mount"))
		for s in bring:
			var iid := str(s.item)
			info_box.add_child(_button("Bring your %s" % s.name, func(): bring_mount(t, iid)))
		for mm in near:
			var row := HBoxContainer.new()
			info_box.add_child(row)
			row.add_child(_fit(_button("Mount %s%s" % [mm.name, " (1 AP)" if in_combat() else ""], func(): mount_up(t, mm, false))))
			if in_combat():
				row.add_child(_fit(_button("Quickly (Riding DC 20)", func(): mount_up(t, mm, true))))
		return
	info_box.add_child(_heading("Riding %s" % m.name))
	var line := Mounts.line_only(m)
	info_box.add_child(_rich("[color=#%s]Moves at %d ft with your AP%s. Attacks can target you or the mount.[/color]" % [C_DIM.to_html(false), Mounts.speed_of(m), ", straight lines only" if line else ""]))
	var r1 := HBoxContainer.new()
	info_box.add_child(r1)
	r1.add_child(_fit(_button("Dismount%s" % (" (1 AP)" if in_combat() else ""), func(): dismount(t, false))))
	if in_combat():
		r1.add_child(_fit(_button("Quickly (Riding DC 20)", func(): dismount(t, true))))
	if bool(m.custom.mount.get("flying", false)):
		var fly := bool(m.get("flying", false))
		r1.add_child(_fit(_button("Land" if fly else "Take off", func(): set_flying(t, not fly))))
	if in_combat():
		var r2 := HBoxContainer.new()
		info_box.add_child(r2)
		for kind in ["light", "heavy"]:
			var k: String = kind
			r2.add_child(_fit(_button("%s: %s attack (your AP)" % [m.name.split("'s ")[-1], kind.capitalize()], func(): _begin_mount_target(t, k))))
		var mi := str(m.custom.mount.get("item", ""))
		for sp in [["wyvern", "breath", "Breath Weapon (1 AP, 30 ft cone)"], ["wolf", "topple", "Topple Prey (2 AP)"]]:
			if mi != sp[0]:
				continue
			var what: String = sp[1]
			var why := mount_special_why(t, what)
			var b := _button(str(sp[2]) + ("" if why == "" else " - " + why), func(): _begin_mount_special(t, what))
			b.disabled = why != ""
			info_box.add_child(b)
	if str(m.custom.mount.get("item", "")) == "wyvern":
		_wyrm_row(m)


var _mount_rider := -1


## The wyvern's wyrm type (its Breath Weapon's damage), kept on the mount token.
func _wyrm_row(m: Dictionary) -> void:
	var row := HBoxContainer.new()
	info_box.add_child(row)
	row.add_child(_rich("Wyrm type (breath damage):"))
	var ob := OptionButton.new()
	for i in WYRM_TYPES.size():
		ob.add_item(str(WYRM_TYPES[i]).capitalize())
		if str(WYRM_TYPES[i]) == str(m.get("wyrm", "fire")):
			ob.select(i)
	ob.disabled = is_client()
	ob.item_selected.connect(func(i): m.wyrm = str(WYRM_TYPES[i]))
	row.add_child(_fit(ob))


func _begin_mount_special(t: Dictionary, what: String) -> void:
	var foes := state.tokens.filter(func(x): return Combat.hostile(x, t) and cmb().alive(x) and not cmb().is_hidden_from(x, t))
	var opts := []
	for f in foes:
		opts.append({"id": str(f.id), "label": "%s (%d ft)" % [f.name, cmb().distance_ft(state.mount_of(t), f)]})
	opts.append({"id": "none", "label": "Cancel"})
	var pick: String = await _ask("Breath Weapon: aim at?" if what == "breath" else "Topple Prey: target?",
		"The cone points at them (30 ft)." if what == "breath" else "Your mount's Light attack; on damage they fall prone.", opts)
	if pick != "none" and pick != "":
		await mount_special(t, what, int(pick))


## Pick the target for the mount's attack.
func _begin_mount_target(t: Dictionary, kind: String) -> void:
	_mount_rider = int(t.id)
	var foes := state.tokens.filter(func(x): return str(x.get("side", "")) != str(t.side) and cmb().alive(x))
	var opts := []
	for f in foes:
		opts.append({"id": str(f.id), "label": "%s (HP %d/%d)" % [f.name, int(f.hp), int(f.max_hp)],
			"ok": bool(cmb().attack_check(state.mount_of(t), f, kind, _weapon_of(state.mount_of(t))).ok)})
	opts.append({"id": "none", "label": "Cancel"})
	var pick: String = await _ask("%s attack: target?" % kind.capitalize(), "Your mount attacks with your AP.", opts)
	if pick != "none":
		await mount_attack(t, state.token(int(pick)), kind)


# ================================================================ airships (step 12)

var weapon_override := {}        # token id -> weapon dict while it fires an airship weapon
var _air_cat := {}


func air_catalogue() -> Dictionary:
	if _air_cat.is_empty():
		_air_cat = Airships.catalogue(rd)
	return _air_cat


## The Aerial Staffs on a character's sheet: [{item, name, config}] (config = sheet.staffs[item]).
func owned_staffs(t: Dictionary) -> Array:
	var ch: Character = characters.get(int(t.id))
	if ch == null:
		return []
	var sheet := sheet_of(t)
	var cfgs: Dictionary = sheet.get("staffs", {}) if typeof(sheet.get("staffs")) == TYPE_DICTIONARY else {}
	var out: Array = []
	for id in ch.items:
		if str(id).begins_with("aerial-staff"):
			var it := rd.find("items", "itemId", str(id))
			var sparrow := "sparrow" in str(id)
			var cfg: Dictionary = cfgs.get(str(id), {"model": "Sparrow Model" if sparrow else "", "parts": [], "mods": []})
			out.append({"item": str(id), "name": str(it.get("name", id)), "config": cfg, "sparrow": sparrow})
	return out


## Take off on a staff: you fly it (Aerial Mode, its engine's speed, its shield).
func staff_fly(t: Dictionary, item_id: String) -> void:
	if is_client():
		net.intent({"what": "staff_fly", "id": int(t.id), "item": item_id})
		return
	if t.has("staff") or t.has("mount"):
		return
	var st := {}
	for s in owned_staffs(t):
		if str(s.item) == item_id:
			st = s
	if st.is_empty() or str(st.config.get("model", "")) == "":
		_log("[color=#%s]Set up the staff first (model and parts).[/color]" % C_BAD.to_html(false))
		return
	if in_combat():
		if int(t.get("ap", 0)) < 1:
			return
		cmb().spend_ap(t, 1)
	var s := Airships.staff(air_catalogue(), str(st.config.model), st.config.get("parts", []), st.config.get("mods", []))
	s.item = item_id
	s.mode = "aerial"
	s.strafe = 0
	s.strafe_target = -1
	s.last_dir = [0, 0]
	s.shield_left = int(s.shield)
	var ammo := {}
	for w in s.weapons:
		if w.has("ammo"):
			ammo[str(w.name)] = int(w.ammo)
	s.ammo = ammo
	t.staff = s
	_log("[b]%s[/b] takes off on the %s (%d ft%s%s, shield %d)." % [t.name, st.name, int(s.speed), ", line movement" if bool(s.line) else "",
		(", turn %d ft" % int(s.turn)) if int(s.turn) > 0 else "", int(s.shield)])
	_after_mount_change()


func staff_land(t: Dictionary) -> void:
	if is_client():
		net.intent({"what": "staff_land", "id": int(t.id)})
		return
	if not t.has("staff"):
		return
	if int(t.get("elev", 0)) > BattleMap.FEET:
		_log("[color=#%s]%s is %d ft up: fly down first (Up/Down row), then land.[/color]" % [C_BAD.to_html(false), t.name, int(t.elev)])
		return
	if in_combat():
		if int(t.get("ap", 0)) < 1:
			return
		cmb().spend_ap(t, 1)
	t.erase("staff")
	t.erase("elev")
	_log("[b]%s[/b] lands and stows the staff." % t.name)
	_after_mount_change()


## Aerial Mode <-> Hover Mode (the Aerial Mode Switch ability).
func staff_mode(t: Dictionary) -> void:
	if is_client():
		net.intent({"what": "staff_mode", "id": int(t.id)})
		return
	if not t.has("staff"):
		return
	t.staff.mode = "hover" if str(t.staff.mode) == "aerial" else "aerial"
	_log("[b]%s[/b] switches to %s Mode." % [t.name, str(t.staff.mode).capitalize()])
	_after_mount_change()


func staff_target(t: Dictionary, target_id: int) -> void:
	if is_client():
		net.intent({"what": "staff_target", "id": int(t.id), "target": target_id})
		return
	if not t.has("staff"):
		return
	t.staff.strafe_target = target_id
	t.staff.strafe = 0
	_log("[b]%s[/b] lines up on %s (Strafe target)." % [t.name, state.token(target_id).get("name", "?")])
	_after_mount_change()


## After a move on a staff: changing direction resets Strafe; moving toward the target builds it.
func _staff_moved(t: Dictionary, from: Vector2i, to: Vector2i) -> void:
	if not t.has("staff") or from == to:
		return
	var st: Dictionary = t.staff
	var d := Vector2(to - from)
	var ld: Array = st.get("last_dir", [0, 0])
	var last := Vector2(float(ld[0]), float(ld[1]))
	if last != Vector2.ZERO and (absf(last.normalized().dot(d.normalized())) < 0.99 or last.dot(d) < 0.0):
		st.strafe = 0
	var tg := state.token(int(st.get("strafe_target", -1)))
	if not tg.is_empty():
		st.strafe = int(st.strafe) + Airships.strafe_gain(Vector2(from), Vector2(to), Vector2(TableState.cell_of(tg)))
	st.last_dir = [d.x, d.y]


func staff_fire(t: Dictionary, weapon_name: String, target: Dictionary, kind := "") -> void:
	if is_client():
		net.intent({"what": "staff_fire", "id": int(t.id), "weapon": weapon_name, "target": int(target.get("id", -1)), "kind": kind})
		return
	if not t.has("staff") or target.is_empty():
		return
	var st: Dictionary = t.staff
	var w := {}
	for x in st.weapons:
		if str(x.name) == weapon_name:
			w = x
	if w.is_empty():
		return
	var ld: Array = st.get("last_dir", [0, 0])
	var chk := Airships.can_fire(w, Vector2(TableState.cell_of(t)), Vector2(float(ld[0]), float(ld[1])), Vector2(TableState.cell_of(target)),
		int(st.strafe), int(st.get("strafe_target", -1)) == int(target.id), int(st.ammo.get(str(w.name), 1)))
	if not chk.ok:
		_log("[color=#%s]%s: %s[/color]" % [C_BAD.to_html(false), w.name, chk.why])
		return
	var k := kind if kind != "" else str(w.get("attack", "light"))
	weapon_override[int(t.id)] = {"name": str(w.name), "ranged": true, "range": int(w.get("range", 60)), "reach": 5, "reach_min": 5, "two_handed": false}
	t.airship_fire = true
	_log("[b]%s[/b] fires the %s. [color=#%s]%s[/color]" % [t.name, w.name, C_DIM.to_html(false), _short_text(str(w.get("text", "")), 220)])
	await attack(t, target, k)
	t.erase("airship_fire")
	weapon_override.erase(int(t.id))
	if st.ammo.has(str(w.name)):
		st.ammo[str(w.name)] = int(st.ammo[str(w.name)]) - 1
	st.strafe = 0
	_after_mount_change()


func staff_reload(t: Dictionary) -> void:
	if is_client():
		net.intent({"what": "staff_reload", "id": int(t.id)})
		return
	if not t.has("staff") or in_combat():
		return
	for w in t.staff.weapons:
		if w.has("ammo"):
			t.staff.ammo[str(w.name)] = int(w.ammo)
	_log("[b]%s[/b] reloads the staff's weapons (1 minute)." % t.name)
	_after_mount_change()


## Model and parts (Custom Model) or mods (Sparrow); kept on the sheet.
func staff_config(t: Dictionary, item_id: String, cfg: Dictionary) -> void:
	if is_client():
		net.intent({"what": "staff_config", "id": int(t.id), "item": item_id, "config": cfg})
		return
	var cat := air_catalogue()
	if not "sparrow" in item_id:
		var why := Airships.fits(cat, str(cfg.get("model", "")), cfg.get("parts", []))
		if why != "":
			_log("[color=#%s]%s[/color]" % [C_BAD.to_html(false), why])
			return
	var sheet := sheet_of(t)
	var cfgs: Dictionary = sheet.get("staffs", {}) if typeof(sheet.get("staffs")) == TYPE_DICTIONARY else {}
	cfgs[item_id] = {"model": str(cfg.get("model", "Sparrow Model")), "parts": cfg.get("parts", []), "mods": cfg.get("mods", [])}
	sheet.staffs = cfgs
	store_sheet(t, sheet)
	_log("[b]%s[/b] sets up the staff: %s." % [t.name, ", ".join([str(cfg.get("model", ""))] + Array(cfg.get("parts", [])) + Array(cfg.get("mods", [])))])
	_show_info()


## Weapon attachments (official Weapon Attachment items): set them on the sheet; in a fight, use them.
func _attachment_tools(t: Dictionary) -> void:
	if t.kind != "pc" or not can_control(t) or not characters.has(int(t.id)):
		return
	var ch: Character = characters[int(t.id)]
	var owned := ch.items.keys().filter(func(k): return Combat.ATTACHMENTS.has(str(k)))
	if owned.is_empty() and ch.attachments.is_empty():
		return
	info_box.add_child(_heading("Weapon attachments"))
	for wn in ch.attachments:
		var it := rd.find("items", "itemId", str(ch.attachments[wn].get("item", "")))
		info_box.add_child(_rich("%s: [b]%s[/b]%s" % [wn, it.get("name", "?"), (" (%s)" % str(ch.attachments[wn].element).capitalize()) if ch.attachments[wn].has("element") else ""]))
	if in_combat():
		for a in cmb().attachment_actions(t):
			var aa: Dictionary = a
			var b := _button("%s%s" % [aa.name, (" (%d AP)" % int(aa.cost)) if int(aa.cost) > 0 else ""], func():
				if is_client():
					net.intent({"what": "attachment", "id": int(t.id), "act": str(aa.id), "weapon": str(aa.weapon)})
					return
				for l in cmb().use_attachment(t, str(aa.id), str(aa.weapon)):
					_log(l)
				inv.take_reload_shells(t)
				_after_combat_change())
			b.disabled = not cmb().is_current(t)
			info_box.add_child(_fit(b))
	info_box.add_child(_button("Attach / detach…%s" % (" (4 AP)" if in_combat() else ""), _attachment_dialog.bind(t)))


func _attachment_dialog(t: Dictionary) -> void:
	var ch: Character = characters[int(t.id)]
	var v := _open_modal("Weapon attachments")
	v.add_child(_rich("One artifice attachment per regularly crafted weapon (not artifice weapons or Astra Relics). Attaching or detaching takes 4 AP in a fight; a Buster can only be removed with an errand in town."))
	var weapons: Array = []
	for id in ch.items:
		var it := rd.find("items", "itemId", str(id))
		if Combat.is_weapon(it) and str(it.get("craftingType", "")) != "Artificing" and str(it.get("type", "")) != "Astra Relic":
			weapons.append(str(it.name))
	var owned := ch.items.keys().filter(func(k): return Combat.ATTACHMENTS.has(str(k)))
	if weapons.is_empty() or owned.is_empty():
		v.add_child(_rich("Needs a weapon and an attachment item on the sheet."))
		v.add_child(_button("Close", _close_modal))
		return
	var wo := OptionButton.new()
	for w in weapons:
		wo.add_item(w)
	v.add_child(wo)
	var ao := OptionButton.new()
	ao.add_item("(none: detach)")
	for k in owned:
		ao.add_item(str(rd.find("items", "itemId", str(k)).get("name", k)))
		ao.set_item_metadata(ao.item_count - 1, str(k))
	v.add_child(ao)
	var eo := OptionButton.new()
	var els := ["arcane", "fire", "water", "frost", "wind", "lightning", "earth", "holy", "dark"]
	for e in els:
		eo.add_item("element: " + e.capitalize())
	v.add_child(eo)
	v.add_child(_button("Save", func():
		var wn: String = weapons[wo.selected]
		var item: String = "" if ao.selected == 0 else str(ao.get_item_metadata(ao.selected))
		_close_modal()
		if is_client():
			net.intent({"what": "set_attachment", "id": int(t.id), "weapon": wn, "item": item, "element": els[eo.selected]})
			return
		set_attachment(t, wn, item, els[eo.selected])))
	v.add_child(_button("Cancel", _close_modal))


## Put an attachment item on a weapon ("" = detach). In a fight it costs 4 AP on its turn.
func set_attachment(t: Dictionary, wn: String, item: String, element: String) -> void:
	var ch: Character = characters.get(int(t.id))
	if ch == null or (item != "" and (not Combat.ATTACHMENTS.has(item) or not ch.items.has(item))):
		return
	var out := sheet_of(t).duplicate(true)
	var att: Dictionary = out.get("attachments", {}) if typeof(out.get("attachments")) == TYPE_DICTIONARY else {}
	if item == "" and str(att.get(wn, {}).get("item", "")) == "buster-weapon" and in_combat():
		_log("[color=#%s]A Buster can only be removed with an errand in town.[/color]" % C_BAD.to_html(false))
		return
	if in_combat():
		if not cmb().is_current(t) or int(t.get("ap", 0)) < 4:
			_log("[color=#%s]Attaching or detaching takes 4 AP on your turn.[/color]" % C_BAD.to_html(false))
			return
		cmb().spend_ap(t, 4)
	if item == "":
		att.erase(wn)
	else:
		att[wn] = {"item": item, "element": element}
	out.attachments = att
	store_sheet(t, out)
	_log("[b]%s[/b]: %s %s." % [t.name, wn, "has no attachment now" if item == "" else "gets the " + str(rd.find("items", "itemId", item).get("name", item))])
	_after_combat_change()


func _staff_tools(t: Dictionary) -> void:
	if t.kind != "pc" or not can_control(t):
		return
	if not t.has("staff"):
		var staffs := owned_staffs(t)
		if staffs.is_empty() or t.has("mount"):
			return
		info_box.add_child(_heading("Aerial Staff"))
		for s in staffs:
			var row := HBoxContainer.new()
			info_box.add_child(row)
			var iid := str(s.item)
			var ready_ := str(s.config.get("model", "")) != ""
			var fly := _fit(_button("Fly the %s%s" % [s.name.trim_prefix("Aerial Staff "), " (1 AP)" if in_combat() else ""], func(): staff_fly(t, iid)))
			fly.disabled = not ready_
			row.add_child(fly)
			if not in_combat():
				row.add_child(_fit(_button("Set up...", func(): _staff_config_dialog(t, iid))))
		return
	var st: Dictionary = t.staff
	info_box.add_child(_heading("Flying: %s" % st.model))
	var tg := state.token(int(st.get("strafe_target", -1)))
	info_box.add_child(_rich("[color=#%s]%s Mode, %d ft%s%s. Shield %d / %d. Strafe %d%s.[/color]" % [C_DIM.to_html(false), str(st.mode).capitalize(),
		cmb().speed_of(t), ", line movement" if bool(st.line) and str(st.mode) == "aerial" else "", (", turn %d ft" % int(st.turn)) if int(st.turn) > 0 else "",
		int(st.shield_left), int(st.shield), int(st.strafe), (" toward %s" % tg.name) if not tg.is_empty() else " (no target)"]))
	var r1 := HBoxContainer.new()
	info_box.add_child(r1)
	r1.add_child(_fit(_button("Land%s" % (" (1 AP)" if in_combat() else ""), func(): staff_land(t))))
	if characters.has(int(t.id)) and (characters[int(t.id)] as Character).abilities.any(func(id): return str(rd.find("abilities", "indexId", str(id)).get("name", "")) == "Aerial Mode Switch"):
		r1.add_child(_fit(_button("Hover Mode" if str(st.mode) == "aerial" else "Aerial Mode", func(): staff_mode(t))))
	r1.add_child(_fit(_button("Strafe target...", func(): _strafe_target_dialog(t))))
	if not in_combat():
		r1.add_child(_fit(_button("Reload", func(): staff_reload(t))))
	for w in st.weapons:
		var wn := str(w.name)
		var ammo := ("  ammo %d/%d" % [int(st.ammo.get(wn, 0)), int(w.ammo)]) if w.has("ammo") else ""
		var b := _button("%s (%s%s%s)%s" % [wn, str(w.get("kind", "turret")), (", %d ft" % int(w.range)) if w.has("range") else "", (", Strafe %d" % int(w.strafe)) if w.has("strafe") else "", ammo],
			func(): _staff_fire_dialog(t, wn))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.tooltip_text = str(w.get("text", ""))
		info_box.add_child(b)


func _strafe_target_dialog(t: Dictionary) -> void:
	var opts := []
	for x in state.tokens:
		if int(x.id) != int(t.id) and cmb().alive(x):
			opts.append({"id": str(x.id), "label": str(x.name)})
	opts.append({"id": "none", "label": "Cancel"})
	var pick: String = await _ask("Strafe target", "Moving toward it builds Strafe; fixed weapons fire only at it.", opts)
	if pick != "none":
		staff_target(t, int(pick))


func _staff_fire_dialog(t: Dictionary, wn: String) -> void:
	var st: Dictionary = t.staff
	var w := {}
	for x in st.weapons:
		if str(x.name) == wn:
			w = x
	var ld: Array = st.get("last_dir", [0, 0])
	var opts := []
	for x in state.tokens:
		if str(x.get("side", "")) == str(t.side) or not cmb().alive(x) or int(x.id) == int(t.id):
			continue
		var chk := Airships.can_fire(w, Vector2(TableState.cell_of(t)), Vector2(float(ld[0]), float(ld[1])), Vector2(TableState.cell_of(x)),
			int(st.strafe), int(st.get("strafe_target", -1)) == int(x.id), int(st.ammo.get(wn, 1)))
		opts.append({"id": str(x.id), "label": "%s (HP %d/%d)" % [x.name, int(x.hp), int(x.max_hp)], "ok": bool(chk.ok), "why": str(chk.why)})
	opts.append({"id": "none", "label": "Cancel"})
	var pick: String = await _ask("Fire the %s at?" % wn, _short_text(str(w.get("text", "")), 300), opts)
	if pick == "none":
		return
	var kind := ""
	if "Light (1 AP), Heavy (2 AP) or Precise" in str(w.get("text", "")):
		kind = await _ask("Which attack?", "", [{"id": "light", "label": "Light (1 AP)"}, {"id": "heavy", "label": "Heavy (2 AP)"}, {"id": "precise", "label": "Precise (2 AP)"}])
	await staff_fire(t, wn, state.token(int(pick)), kind)


func _staff_config_dialog(t: Dictionary, item_id: String) -> void:
	var cat := air_catalogue()
	var sparrow := "sparrow" in item_id
	var cur := {}
	for s in owned_staffs(t):
		if str(s.item) == item_id:
			cur = s.config
	var v := _open_modal("Set up the %s" % ("Sparrow Model" if sparrow else "custom staff"))
	var cfg := {"model": str(cur.get("model", "Sparrow Model" if sparrow else "Falcon Model")), "parts": (cur.get("parts", []) as Array).duplicate(), "mods": (cur.get("mods", []) as Array).duplicate()}
	if sparrow:
		v.add_child(_rich("Sparrow mods (crafted with an artificer's points):"))
		for mod in ["Jury-Rigged Cannon", "Medivac Rig", "Jury Rigged Shield", "Sorthen Shield Generator", "Upgraded Airship Engine"]:
			var cb := CheckBox.new()
			cb.text = mod
			cb.button_pressed = (cfg.mods as Array).has(mod)
			var m: String = mod
			cb.toggled.connect(func(on): _toggle_in(cfg.mods, m, on))
			v.add_child(cb)
	else:
		v.add_child(_rich("Changing parts needs a level 8 artificer and an errand in town (rulebook). Model:"))
		var models: Array = cat.models.keys().filter(func(k): return not cat.models[k].get("sparrow", false))
		var mo := OptionButton.new()
		for m in models:
			mo.add_item("%s (%d Clim)" % [m, int(cat.models[m].cost)])
		mo.select(maxi(0, models.find(cfg.model)))
		v.add_child(mo)
		var slots_box := VBoxContainer.new()
		v.add_child(slots_box)
		var fill := func() -> void:
			for c in slots_box.get_children():
				c.queue_free()
			var slots: Array = cat.models[cfg.model].slots
			var old: Array = (cfg.parts as Array).duplicate()
			cfg.parts = []
			for i in slots.size():
				var slot: String = slots[i]
				var choices: Array = cat.parts.keys().filter(func(k): return str(cat.parts[k].slot) == slot)
				var row := HBoxContainer.new()
				slots_box.add_child(row)
				var l := Label.new()
				l.text = slot + " "
				row.add_child(l)
				var o := OptionButton.new()
				o.add_item("(empty)")
				for ch in choices:
					o.add_item("%s (%d Clim)" % [ch, int(cat.parts[ch].cost)])
				var pre := -1
				for j in choices.size():
					if old.has(choices[j]) and pre < 0:
						pre = j
						old.erase(choices[j])
				o.select(pre + 1)
				(cfg.parts as Array).append(choices[pre] if pre >= 0 else "")
				var idx := i
				o.item_selected.connect(func(k): cfg.parts[idx] = "" if k == 0 else choices[k - 1])
				row.add_child(o)
		mo.item_selected.connect(func(i): cfg.model = models[i]; fill.call())
		fill.call()
	var r := HBoxContainer.new()
	v.add_child(r)
	r.add_child(_button("Save", func():
		cfg.parts = (cfg.parts as Array).filter(func(p): return str(p) != "")
		_close_modal()
		staff_config(t, item_id, cfg)))
	r.add_child(_button("Cancel", _close_modal))


## GM: a big airship from official material (the rulebook has no stats: the GM enters them).
func add_airship(title: String, side: String, hp: int, shield: int, size: String, speed := 0, turn := 0) -> Dictionary:
	var cell := state.free_cell_near(Vector2i(state.map.width / 2, 2), BattleMap.size_cells(size))
	var t := state.add_token({"name": title, "kind": "airship", "side": side, "cell": [cell.x, cell.y], "size": size,
		"hp": hp, "max_hp": hp, "shield": shield, "max_shield": shield, "speed": speed, "turn": turn, "helm": [0, 0],
		"custom": {"name": title, "type": "Airship", "hp": str(hp), "ap": "0", "toughness": "0"}})
	_make_token(t)
	_refresh_token_list()
	_log("[b]%s[/b] (airship: %d HP, shield %d) placed." % [title, hp, shield])
	return t


func _airship_dialog() -> void:
	var v := _open_modal("Add an airship")
	v.add_child(_rich("[color=#%s]Use the numbers from official material: the rulebook gives the rules (shields take damage before HP; at 0 HP it crashes), not ship stats.[/color]" % C_DIM.to_html(false)))
	var form := {"name": "Airship", "side": "enemy", "hp": 100, "shield": 0, "size": "Gargantuan", "speed": 30, "turn": 0}
	var e := LineEdit.new()
	e.text = "Airship"
	e.text_changed.connect(func(x): form.name = x)
	v.add_child(e)
	var r := HBoxContainer.new()
	v.add_child(r)
	for f in [["hp", "HP "], ["shield", "Shield "], ["speed", "Speed "], ["turn", "Turn "]]:
		var sp := SpinBox.new()
		sp.max_value = 100000
		sp.step = 5 if f[0] in ["speed", "turn"] else 1
		sp.value = form[f[0]]
		sp.prefix = f[1]
		var fk: String = f[0]
		sp.value_changed.connect(func(x): form[fk] = int(x))
		r.add_child(sp)
	var so := OptionButton.new()
	for s in ["enemy", "party", "neutral"]:
		so.add_item(s)
	so.item_selected.connect(func(i): form.side = ["enemy", "party", "neutral"][i])
	r.add_child(so)
	var zo := OptionButton.new()
	var sizes := ["Large", "Huge", "Gargantuan"]
	for s in sizes:
		zo.add_item(s)
	zo.select(2)
	zo.item_selected.connect(func(i): form.size = sizes[i])
	r.add_child(zo)
	var r2 := HBoxContainer.new()
	v.add_child(r2)
	r2.add_child(_button("Add", func():
		_close_modal()
		add_airship(str(form.name), str(form.side), int(form.hp), int(form.shield), str(form.size), int(form.speed), int(form.turn))))
	r2.add_child(_button("Cancel", _close_modal))
	v.add_child(_rich("[color=#%s]Speed and turn rating: the rulebook has no big-airship movement yet, so ships follow the Aerial Staff rules - the ship's own speed, straight lines, and the turn rating (0 = none) for a move that turns back. A pilot on the helm square steers it (1 AP a move).[/color]" % C_DIM.to_html(false)))


## Airship panel: its deck, helm square, speed and turn rating (the GM sets them).
func _ship_tools(t: Dictionary) -> void:
	if str(t.get("kind", "")) != "airship":
		return
	var crew := state.aboard(t).map(func(o): return str(o.name))
	info_box.add_child(_rich("Deck %d ft up. Aboard: %s. Speed %d ft%s." % [int(t.get("elev", 0)),
		", ".join(crew) if not crew.is_empty() else "nobody", int(t.get("speed", 0)),
		(", turn %d ft" % int(t.turn)) if int(t.get("turn", 0)) > 0 else ""]))
	if not gm:
		return
	var row := HBoxContainer.new()
	info_box.add_child(row)
	var n := BattleMap.size_cells(str(t.size))
	var h: Array = t.get("helm", [0, 0])
	var lab := Label.new()
	lab.text = "Helm square"
	row.add_child(lab)
	for i in 2:
		var sp := SpinBox.new()
		sp.max_value = n - 1
		sp.value = int(h[i])
		sp.prefix = ["x", "y"][i]
		sp.custom_minimum_size.x = 80
		sp.tooltip_text = "Which deck square is the helm (0 = the ship's top-left square)"
		var idx := i
		sp.value_changed.connect(func(x):
			var hh: Array = t.get("helm", [0, 0]).duplicate()
			hh[idx] = int(x)
			t.helm = hh
			_rebuild_tokens.call_deferred())
		row.add_child(sp)
	var row2 := HBoxContainer.new()
	info_box.add_child(row2)
	for f in [["speed", "Speed"], ["turn", "Turn"]]:
		var l2 := Label.new()
		l2.text = f[1]
		row2.add_child(l2)
		var sp2 := SpinBox.new()
		sp2.max_value = 1000
		sp2.step = 5
		sp2.suffix = "ft"
		sp2.custom_minimum_size.x = 90
		sp2.value = int(t.get(f[0], 0))
		var fk: String = f[0]
		sp2.value_changed.connect(func(x): t[fk] = int(x))
		row2.add_child(sp2)


const STEER_DIRS := [["N", Vector2i(0, -1)], ["NE", Vector2i(1, -1)], ["E", Vector2i(1, 0)], ["SE", Vector2i(1, 1)],
	["S", Vector2i(0, 1)], ["SW", Vector2i(-1, 1)], ["W", Vector2i(-1, 0)], ["NW", Vector2i(-1, -1)]]


## The pilot on the helm square: steer the ship in a straight line, up or down (1 AP a move).
func _steer_tools(t: Dictionary) -> void:
	var c := cmb()
	var ship := c.piloting(t)
	if ship.is_empty() or not can_control(t):
		return
	info_box.add_child(_heading("At the helm of %s" % ship.name))
	var row := HBoxContainer.new()
	info_box.add_child(row)
	var dir_o := OptionButton.new()
	for d in STEER_DIRS:
		dir_o.add_item(str(d[0]))
	row.add_child(dir_o)
	var dist := SpinBox.new()
	dist.max_value = maxi(5, int(ship.get("speed", 0)))
	dist.step = 5
	dist.suffix = "ft"
	dist.value = mini(int(ship.get("speed", 0)), 30)
	dist.tooltip_text = "How far along that straight line"
	row.add_child(dist)
	var dz := SpinBox.new()
	dz.min_value = -200
	dz.max_value = 200
	dz.step = 5
	dz.prefix = "up "
	dz.suffix = "ft"
	dz.tooltip_text = "+ = climb, - = descend"
	row.add_child(dz)
	var go := _button("Steer", func(): pass)
	info_box.add_child(go)
	var pick := func() -> Vector2i: return STEER_DIRS[dir_o.selected][1]
	var refresh := func():
		var ck := c.steer_check(t, pick.call(), int(dist.value), int(dz.value))
		go.text = "Steer" + (" (1 AP)" if in_combat() and ck.ok else "") + ("" if ck.ok else " - " + str(ck.why))
		go.disabled = not ck.ok
	dir_o.item_selected.connect(func(_i): refresh.call())
	dist.value_changed.connect(func(_v): refresh.call())
	dz.value_changed.connect(func(_v): refresh.call())
	go.pressed.connect(func(): steer_ship(t, pick.call(), int(dist.value), int(dz.value)))
	refresh.call()


func steer_ship(t: Dictionary, dir: Vector2i, dist: int, dz: int) -> void:
	if is_client():
		net.intent({"what": "steer", "id": int(t.id), "dx": dir.x, "dy": dir.y, "dist": dist, "dz": dz})
		return
	for l in cmb().steer(t, dir, dist, dz):
		_log(l)
	_after_combat_change()
	_rebuild_tokens()


func _toggle_in(arr: Array, v, on: bool) -> void:
	if on and not arr.has(v):
		arr.append(v)
	elif not on:
		arr.erase(v)


# ================================================================ manual movement (draw the path)
# With "Draw path" on, a move is laid out by hand: click squares as waypoints (the shortest
# stretch joins each to the last) and/or drag over squares one by one. Click the last square again
# or press Move to go; Undo step (right-click tap, Backspace, controller B) takes back the last
# waypoint; Clear (Esc) drops the path. Squares that provoke an opportunity attack (red) and
# difficult squares (orange) are marked along it. Online, the drawn path is sent to the GM, who
# checks it with the same rules (BattleMap.check_path).

var manual_on := false
var drawn: Array[Vector2i] = []        # the squares after the token's own, in order
var drawn_steps: Array[int] = []       # drawn.size() after each waypoint (for Undo step)
var drawn_for := -1                    # the token the path belongs to
var drawn_dragging := false
var danger_marks: MultiMeshInstance3D
var move_bar: PanelContainer
var move_bar_label: Label
var manual_chk: CheckBox
var move_bar_btns: Array[Button] = []
var _rpress := Vector2.ZERO


func manual_active() -> bool:
	if not manual_on or selected < 0 or painting or target_mode != "" or gm_move or moving:
		return false
	var t := state.token(selected)
	if not can_control(t) or reach.is_empty():
		return false
	if not state.mount_of(t).is_empty() or t.has("staff") or move_mode == "climb":
		return false
	var fm: Dictionary = t.get("free_move", {})
	if move_mode == "free" and (bool(fm.get("teleport", false)) or str(fm.get("piece", "")) != ""):
		return false
	return true


func _manual_ctx(t: Dictionary) -> Dictionary:
	var bl := state.blockers_for(t)
	return {"start": TableState.cell_of(t), "n": BattleMap.size_cells(t.size), "en": bl.enemies, "ot": bl.others,
		"ign": state._ignore(t), "budget": int(reach_budget(t, move_mode, gm_move).budget)}


## Feet spent walking `cells` from the token's square (no stop check: the end may be a waypoint).
func _manual_cost(cx: Dictionary, cells: Array) -> int:
	if cells.is_empty():
		return 0
	var ck := state.map.check_path(cx.start, cells, cx.n, cx.en, {}, cx.ign)
	return int(ck.cost) if ck.ok else 1 << 20


func manual_clear() -> void:
	drawn.clear()
	drawn_steps.clear()
	drawn_dragging = false
	if danger_marks:
		danger_marks.multimesh.instance_count = 0


func manual_undo() -> void:
	if drawn_steps.is_empty():
		return
	drawn_steps.pop_back()
	drawn.resize(drawn_steps[-1] if not drawn_steps.is_empty() else 0)
	_show_hover()


## The square a big token stands on (its top-left) when you point at `c`: the reachable
## placement covering `c` that is cheapest to get to from the end of the path.
func _manual_goal(cx: Dictionary, c: Vector2i) -> Vector2i:
	if int(cx.n) <= 1:
		return c
	var tail: Vector2i = drawn[-1] if not drawn.is_empty() else cx.start
	var left: int = int(cx.budget) - _manual_cost(cx, drawn)
	var best := c
	var best_len := 1 << 30
	for dy in int(cx.n):
		for dx in int(cx.n):
			var tl := c - Vector2i(dx, dy)
			if tl == tail:
				return tl
			var seg := state.map.segment(tail, tl, left, cx.n, cx.en, cx.ot, cx.ign)
			if not seg.is_empty() and seg.size() < best_len:
				best = tl
				best_len = seg.size()
	return best


## The path shown while hovering `c`: what's drawn plus the stretch to `c` (or cut back to `c`).
func _manual_preview(cx: Dictionary, c: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = drawn.duplicate()
	if not state.map.in_bounds(c):
		return out
	var g := _manual_goal(cx, c)
	var i := drawn.find(g)
	if i >= 0:
		out.resize(i + 1)
		return out
	if g == cx.start:
		return [] as Array[Vector2i]
	var tail: Vector2i = drawn[-1] if not drawn.is_empty() else cx.start
	out.append_array(state.map.segment(tail, g, int(cx.budget) - _manual_cost(cx, drawn), cx.n, cx.en, cx.ot, cx.ign))
	return out


## A click with Draw path on. Returns false if it wasn't a path click (then it selects as usual).
func _manual_click(c: Vector2i) -> bool:
	var t := state.token(selected)
	var cx := _manual_ctx(t)
	if drawn_for != selected:
		manual_clear()
		drawn_for = selected
	var g := _manual_goal(cx, c)
	if not drawn.is_empty() and g == drawn[-1]:
		manual_go()
		return true
	var i := drawn.find(g)
	if i >= 0:
		drawn.resize(i + 1)
		while not drawn_steps.is_empty() and drawn_steps[-1] > drawn.size():
			drawn_steps.pop_back()
		drawn_steps.append(drawn.size())
		_show_hover()
		return true
	if g == cx.start:
		if drawn.is_empty():
			return false
		manual_clear()
		_show_hover()
		return true
	var tail: Vector2i = drawn[-1] if not drawn.is_empty() else cx.start
	var seg := state.map.segment(tail, g, int(cx.budget) - _manual_cost(cx, drawn), cx.n, cx.en, cx.ot, cx.ign)
	if seg.is_empty():
		if not state.token_at(c).is_empty() or drawn.is_empty():
			return false     # select that token / deselect, as without Draw path
		status_label.text = "Out of reach from the end of the path."
		return true
	drawn.append_array(seg)
	drawn_steps.append(drawn.size())
	_show_hover()
	return true


## Dragging with the button held: each square entered extends the path; going back shortens it.
func _manual_drag(c: Vector2i) -> void:
	var t := state.token(selected)
	var cx := _manual_ctx(t)
	var g := _manual_goal(cx, c)
	var tail: Vector2i = drawn[-1] if not drawn.is_empty() else cx.start
	if g == tail:
		return
	if drawn.size() >= 2 and g == drawn[-2] or (drawn.size() == 1 and g == cx.start):
		drawn.pop_back()
	elif not drawn.has(g):
		var d := g - tail
		var step: Array[Vector2i] = []
		if maxi(absi(d.x), absi(d.y)) == 1:
			step = [g]
		else:
			step = state.map.segment(tail, g, int(cx.budget) - _manual_cost(cx, drawn), cx.n, cx.en, cx.ot, cx.ign)
		var trial: Array = drawn + step
		if step.is_empty() or _manual_cost(cx, trial) > int(cx.budget):
			return
		drawn.append_array(step)
	while not drawn_steps.is_empty() and drawn_steps[-1] > drawn.size():
		drawn_steps.pop_back()
	_show_hover()


func _manual_drag_end() -> void:
	drawn_dragging = false
	if not drawn.is_empty() and (drawn_steps.is_empty() or drawn_steps[-1] != drawn.size()):
		drawn_steps.append(drawn.size())


## Walk the drawn path (online: send it to the GM, who checks it again).
func manual_go() -> void:
	var t := state.token(selected)
	if t.is_empty() or drawn.is_empty():
		return
	var cx := _manual_ctx(t)
	var ck := state.map.check_path(cx.start, drawn, cx.n, cx.en, cx.ot, cx.ign)
	if not ck.ok:
		status_label.text = "Can't move there: %s." % ck.why
		return
	if int(ck.cost) > int(cx.budget):
		status_label.text = "That path is %d ft; only %d ft of movement is left." % [int(ck.cost), int(cx.budget)]
		return
	var path: Array[Vector2i] = [cx.start]
	path.append_array(drawn)
	var cells := drawn.map(func(v): return [v.x, v.y])
	manual_clear()
	if is_client():
		net.intent({"what": "move", "id": int(t.id), "cell": cells[-1], "mode": move_mode, "path": cells})
		return
	await _move_token(t, path, path_reach(path, ck.costs), move_mode, gm_move)


## A reach-style dictionary for a fixed path (what _move_token reads: the end square's cost).
static func path_reach(path: Array[Vector2i], costs: Array) -> Dictionary:
	var r := {path[0]: {"cost": 0, "from": path[0]}}
	for i in range(1, path.size()):
		r[path[i]] = {"cost": int(costs[i - 1]), "from": path[i - 1]}
	return r


## Hover with Draw path on: the drawn path (+ the stretch to the cursor), its cost and dangers.
func _show_manual(t: Dictionary) -> void:
	var cx := _manual_ctx(t)
	if drawn_for != int(t.id):
		manual_clear()
		drawn_for = int(t.id)
	if not drawn.is_empty() and _manual_cost(cx, drawn) > int(cx.budget):
		manual_clear()      # the board changed under the path (a creature moved into it, AP spent)
	var pv := _manual_preview(cx, hover_cell)
	if pv.is_empty():
		status_label.text = "Draw path: click squares along the way (or drag), then click the last one again."
		_update_move_bar()
		return
	var ck := state.map.check_path(cx.start, pv, cx.n, cx.en, cx.ot, cx.ign)
	var costs := {}
	for i in (ck.costs as Array).size():
		costs[pv[i]] = int(ck.costs[i])
	var rb := reach_budget(t, move_mode, gm_move)
	_draw_path_line(t, pv, int(rb.speed), costs)
	_draw_dangers(t, cx, pv)
	var ft := int(ck.cost)
	var left := maxi(0, int(cx.budget) - ft)
	if in_combat():
		move_label.text = "%d ft  ·  %d AP\n%d ft left" % [ft, BattleMap.move_actions(ft, int(rb.speed)), left]
	else:
		move_label.text = "%d ft" % ft
	var end: Vector2i = pv[-1]
	move_label.position = Vector3(end.x + cx.n * 0.5, 1.7, end.y + cx.n * 0.5)
	move_label.visible = true
	status_label.text = ("Path: %d ft. Click the last square again (or Move) to go." % ft) if ck.ok else "Path: %s." % ck.why
	_update_move_bar()


## Red: leaving that square provokes an opportunity attack. Orange: difficult going.
func _draw_dangers(t: Dictionary, cx: Dictionary, pv: Array[Vector2i]) -> void:
	var mm := danger_marks.multimesh
	var marks := []
	var prev: Vector2i = cx.start
	for c in pv:
		if in_combat() and not cmb().opportunity_attackers(t, prev, c).is_empty():
			marks.append([prev, Color(0.95, 0.15, 0.1, 0.8)])
		if state.map.enter_cost(c, cx.n, cx.ign) > BattleMap.FEET:
			marks.append([c, Color(1.0, 0.55, 0.1, 0.65)])
		prev = c
	mm.instance_count = marks.size()
	var n := int(cx.n)
	for i in marks.size():
		var c: Vector2i = marks[i][0]
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(n, 1, n)), Vector3(c.x + n * 0.5, 0.045, c.y + n * 0.5)))
		mm.set_instance_color(i, marks[i][1])


## The move bar (bottom centre): the Draw path switch, and while a path is drawn its cost with
## Move / Undo step / Clear.
func _build_move_bar(root: Control) -> void:
	manual_on = bool(Session.settings.get("manual_path", false))
	danger_marks = _flat_multimesh(0.92, Color.WHITE, true)
	move_bar = _panel(root)
	move_bar.theme_type_variation = "WoodBar"
	move_bar.anchor_left = 0.5
	move_bar.anchor_right = 0.5
	move_bar.anchor_top = 1
	move_bar.anchor_bottom = 1
	move_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	move_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	move_bar.offset_bottom = -70 if Session.vr == null else -6
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	move_bar.add_child(h)
	manual_chk = CheckBox.new()
	manual_chk.text = "Draw path"
	manual_chk.tooltip_text = "Lay out each move by hand: click squares along the way or drag over them, then click the last square again."
	manual_chk.button_pressed = manual_on
	for fc in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		manual_chk.add_theme_color_override(fc, UiTheme.PARCH_TEXT)
	manual_chk.toggled.connect(func(on):
		manual_on = on
		Session.settings.manual_path = on
		Session.save_settings()
		manual_clear()
		_show_hover())
	h.add_child(manual_chk)
	move_bar_label = Label.new()
	move_bar_label.add_theme_color_override("font_color", C_ACCENT)
	h.add_child(move_bar_label)
	for b in [["Move", func(): manual_go()], ["Undo step", manual_undo], ["Clear", func(): manual_clear(); _show_hover()]]:
		var bt := _button(b[0], b[1])
		h.add_child(bt)
		move_bar_btns.append(bt)
	move_bar.visible = false


func _update_move_bar() -> void:
	if move_bar == null:
		return
	var t := state.token(selected)
	move_bar.visible = selected >= 0 and can_control(t) and not reach.is_empty() and not painting and target_mode == "" and not gm_move
	var has := manual_on and not drawn.is_empty() and drawn_for == selected
	for b in move_bar_btns:
		b.visible = has
	move_bar_label.visible = has
	if has:
		var cx := _manual_ctx(t)
		move_bar_label.text = "%d ft" % _manual_cost(cx, drawn)


# ================================================================ toolbar + drawer (0.23 layout)

var drawer: PanelContainer
var drawer_title: Label
var drawer_icon: TextureRect
var drawer_pages := {}           # tool id -> its page in the drawer
var drawer_tool := ""            # the open drawer page ("" = closed)
var tool_btns := {}              # tool id -> toolbar button
var turn_strip: HBoxContainer
var _strip_current: Button      # the current turn's name in the strip (kept scrolled into view)
var roll_toast: PanelContainer
var _toast_until := 0
var right_panel: PanelContainer
const DRAWERS := {"tokens": ["Tokens", "meeple"], "combat": ["Combat", "crossed-swords"], "rolls": ["Rolls & chat", "perspective-dice-six-faces-random"]}


func toolbar_w() -> int:
	return 70 if touch_ui() else 78


func drawer_left() -> int:
	return toolbar_w() + 12


func drawer_w() -> int:
	return 300 if touch_ui() else 380


func right_w() -> int:
	return 300 if touch_ui() else 360


func _tool(box: Control, id: String, word: String, icon_name: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = word
	b.icon = UiTheme.icon(icon_name)
	b.expand_icon = true
	b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.add_theme_constant_override("icon_max_width", 30)
	b.add_theme_font_size_override("font_size", 12)
	b.custom_minimum_size = Vector2(toolbar_w() - 16, 60)
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.clip_text = true
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_ALL
	b.pressed.connect(cb)
	box.add_child(b)
	_compact(b, 2, -1)         # (in the tree: its own theme) a long word ("Campaign") mustn't widen the toolbar
	tool_btns[id] = b
	return b


## Smaller inner margins on a control's boxes (h / v in pixels, -1 keeps that side). Call it once
## the control is in the tree, so it copies the boxes of the theme it really uses.
func _compact(c: Control, h: int, v: int) -> void:
	for st in ["normal", "hover", "pressed", "focus", "disabled", "hover_pressed"]:
		var sb: StyleBox = c.get_theme_stylebox(st)
		if sb == null:
			continue
		sb = sb.duplicate()
		if h >= 0:
			sb.content_margin_left = h
			sb.content_margin_right = h
		if v >= 0:
			sb.content_margin_top = v
			sb.content_margin_bottom = v
		c.add_theme_stylebox_override(st, sb)


func open_drawer(id: String) -> void:
	drawer_tool = id if DRAWERS.has(id) else ""
	if drawer == null:
		return
	if drawer_tool != "":
		if painting and paint_btn:
			paint_btn.button_pressed = false
		if gm.is_open():
			gm.toggle()
		camp_ui.close()
		drawer_title.text = DRAWERS[id][0]
		drawer_icon.texture = UiTheme.icon(DRAWERS[id][1])
		for k in drawer_pages:
			(drawer_pages[k] as Control).visible = k == id
		if id == "combat":
			_refresh_combat_panel()
		if id == "tokens":
			_refresh_token_list()
	drawer.visible = drawer_tool != "" and not panels_hidden
	if drawer_tool == "rolls" and roll_toast:
		roll_toast.visible = false
	_sync_tools()


func close_drawer() -> void:
	open_drawer("")


func toggle_drawer(id: String) -> void:
	open_drawer("" if drawer_tool == id else id)


## Toolbar buttons light up for what is open; the turn strip and toast move beside the drawer.
func _sync_tools() -> void:
	if tool_btns.is_empty():
		return
	for k in tool_btns:
		var b: Button = tool_btns[k]
		if not is_instance_valid(b) or not b.toggle_mode:
			continue
		var on := false
		match k:
			"gm": on = gm.is_open()
			"campaign": on = camp_ui.is_open()
			"map": on = painting
			_: on = drawer_tool == k
		b.set_pressed_no_signal(on)
	_layout_turn_strip()


func _layout_turn_strip() -> void:
	if turn_strip == null:
		return
	var ts: Control = turn_strip.get_parent().get_parent()
	var left := drawer_left()
	if drawer and drawer.visible:
		left += drawer_w() + 8
	elif (gm.is_open() or camp_ui.is_open() or painting):
		left += 620
	ts.offset_left = left
	ts.anchor_right = 1
	ts.offset_right = -(right_w() + 14) if right_panel and right_panel.visible else -6
	# the last-roll popup and the Quick Play bar go beside an open panel, never over it
	if roll_toast:
		roll_toast.offset_left = left
		roll_toast.offset_right = left + drawer_w()
	if quick_bar and is_instance_valid(quick_bar):
		var right := get_viewport().get_visible_rect().size.x + ts.offset_right
		quick_bar.anchor_left = 0
		quick_bar.anchor_right = 0
		quick_bar.reset_size()
		quick_bar.offset_left = left + maxf(0.0, (right - left - quick_bar.size.x) / 2.0)
		quick_bar.offset_right = quick_bar.offset_left + quick_bar.size.x


## The turn order as a row of names (current one gold); a click picks that token.
func _refresh_turn_strip() -> void:
	if turn_strip == null:
		return
	for ch in turn_strip.get_children():
		ch.queue_free()
	_strip_current = null
	var c := cmb()
	var ts: Control = turn_strip.get_parent().get_parent()
	ts.visible = c.active() and not panels_hidden
	if not ts.visible:
		return
	var lab := Label.new()
	lab.theme_type_variation = "OnWood"
	lab.text = "Round %d" % int(state.combat.get("round", 0)) if c.phase() == "turns" else str(c.phase()).capitalize()
	turn_strip.add_child(lab)
	if ai_gm and ai_gm.enabled() and not is_client():
		# how fast AI-run turns go (each player's own setting) and a pause, so they can be followed
		var sp := Button.new()
		var keys := AiDirector.PACE.keys()
		sp.text = "AI speed: %s" % AiDirector.PACE_NAMES[AiDirector.pace_key()]
		sp.tooltip_text = "How long AI turns pause so you can follow them: Slow, Normal, Fast, Instant. Click to change."
		sp.custom_minimum_size = Vector2(0, 30)
		sp.add_theme_font_size_override("font_size", 13)
		sp.pressed.connect(func():
			Session.settings.ai_pace = str(keys[(keys.find(AiDirector.pace_key()) + 1) % keys.size()])
			Session.save_settings()
			_refresh_turn_strip())
		turn_strip.add_child(sp)
		var pz := Button.new()
		pz.text = "Resume" if ai_gm.paused else "Pause"
		pz.tooltip_text = "Pause the AI's turns (the current action finishes first)."
		pz.custom_minimum_size = Vector2(0, 30)
		pz.add_theme_font_size_override("font_size", 13)
		pz.pressed.connect(func():
			ai_gm.paused = not ai_gm.paused
			_log("[color=#%s]AI turns %s.[/color]" % [C_DIM.to_html(false), "paused" if ai_gm.paused else "resumed"])
			_refresh_turn_strip())
		turn_strip.add_child(pz)
	for id in state.combat.order:
		var t := state.token(int(id))
		if t.is_empty():
			continue
		var b := Button.new()
		var cur := int(id) == c.current_id()
		b.text = ("▶ " if cur else "") + str(t.name)
		b.toggle_mode = true
		b.set_pressed_no_signal(cur)
		b.custom_minimum_size = Vector2(0, 30)
		b.add_theme_font_size_override("font_size", 13)
		if not cur:
			b.add_theme_color_override("font_color", _side_color(t.side).lightened(0.45) if c.alive(t) else Color(0.6, 0.55, 0.5))
		b.pressed.connect(_focus_token.bind(int(id)))
		turn_strip.add_child(b)
		if cur:
			_strip_current = b
	_layout_turn_strip()
	if _strip_current and is_instance_valid(_strip_current):
		var sc := turn_strip.get_parent() as ScrollContainer
		var keep_b := _strip_current
		# new names are laid out over the next frames (box, then the scroll range): scroll after that
		await get_tree().process_frame
		await get_tree().process_frame
		if is_instance_valid(keep_b) and is_instance_valid(sc) and keep_b == _strip_current:
			sc.ensure_control_visible(keep_b)


func _show_roll_toast(bb: String) -> void:
	if roll_toast == null or drawer_tool == "rolls" or panels_hidden:
		return
	(roll_toast.get_child(0) as RichTextLabel).text = bb
	roll_toast.visible = true
	_toast_until = Time.get_ticks_msec() + 6000
	get_tree().create_timer(6.1).timeout.connect(func():
		if is_instance_valid(roll_toast) and Time.get_ticks_msec() >= _toast_until:
			roll_toast.visible = false)


# ================================================================ climbing (0.24)

## Climbs freely (no check, no half speed): the Climbing condition (Cave Raider, Ninja Run) or a
## climber such as Spider Climb.
func free_climber(t: Dictionary) -> bool:
	return cmb().has_cond(t, "climbing") or cmb().has_flag(t, "climber")


## Climbs at full speed: the Climbing condition, or an Arachne ("you may climb through your spider
## climb ability at your normal speed instead of half speed"). Spider Climb alone: no checks, but
## "at half your normal movement speed".
func climb_full_speed(t: Dictionary) -> bool:
	if cmb().has_cond(t, "climbing"):
		return true
	var ch: Character = characters.get(int(t.id))
	return cmb().has_flag(t, "climber") and ch != null and (ch.creation.get("breakthroughs", []) as Array).has("arachne--spiderfolk-")


## Index of the first step in `path` that climbs (up or down 10 ft or more), or -1.
func climb_step(t: Dictionary, path: Array[Vector2i]) -> int:
	var n := BattleMap.size_cells(t.size)
	for i in range(1, path.size()):
		if absi(state.map.climb_height(path[i], n, state.heights) - state.map.climb_height(path[i - 1], n, state.heights)) >= 10:
			return i
	return -1


## Deep water, no swim speed (user's design 2026-12-03): an Athletics (Swimming) check at the end of
## the turn; the GM picks the DC for the water (AI GM: 10, calm). A failure sinks 5 ft.
func _swim_check(t: Dictionary) -> void:
	var ai := ai_gm != null and ai_gm.enabled()
	var dc := 10
	if not ai:
		dc = int(await _ask("Swim check", "[b]%s[/b] can't swim well and ends the turn in deep water. How rough is it?" % t.name, [
			{"id": "10", "label": "Calm: DC 10"},
			{"id": "15", "label": "Choppy: DC 15"},
			{"id": "20", "label": "Rough: DC 20 (currents, waves)"},
			{"id": "25", "label": "Raging: DC 25 (storm, rapids)"},
			{"id": "0", "label": "No check (the GM waves it)"}]))
	if dc <= 0:
		return
	if bool(t.get("downed", false)):
		_log("[b]%s[/b] is downed and can't swim: they sink." % t.name)
		for l in cmb().sink(t):
			_log(l)
		return
	var d := cmb().dice.d20()
	var b := cmb().skill_bonus(t, "Athletics") + cmb().swim_check_mod(t)
	var total := d + b
	var ok := total >= dc
	_log("[b]%s[/b] treads water: Athletics (Swimming) d20 [%d] %+d = [b]%d[/b] vs DC %d %s" % [t.name, d, b, total, dc,
		"[color=#2f6b2a]✓[/color]" if ok else "[color=#9c2a1c]✗[/color]"])
	if not ok:
		for l in cmb().sink(t):
			_log(l)
		var rider := state.rider_of(t)
		if not rider.is_empty():
			# the mount goes under: its rider can't stay in the saddle and is in the water beside it
			for l in cmb().throw_rider(rider, "the mount goes under"):
				_log(l)
			_after_mount_change()


## The Athletics check for a climb (house rule: the rulebook only names Climbing as an Athletics
## expertise). The GM picks the DC each time; on a failure the GM decides: stop at the foot, climb
## anyway, or fall. With the AI GM: DC 15 and a failure stops at the foot.
## Returns {path: what to walk, fall: feet of fall damage (0 = none)}.
func _climb_check(t: Dictionary, path: Array[Vector2i]) -> Dictionary:
	var i := climb_step(t, path)
	if i < 0:
		return {"path": path, "fall": 0}
	var n := BattleMap.size_cells(t.size)
	var h0 := state.map.climb_height(path[i - 1], n, state.heights)
	var h1 := state.map.climb_height(path[i], n, state.heights)
	var up := h1 > h0
	var ft := absi(h1 - h0)
	var what := "%s a %d ft %s" % ["up" if up else "down", ft, "wall" if state.map.terrain(path[i]) == BattleMap.T.WALL or state.map.terrain(path[i - 1]) == BattleMap.T.WALL else "rise"]
	var ai := ai_gm != null and ai_gm.enabled()
	var dc := 15
	if not ai:
		dc = int(await _ask("Climb check", "[b]%s[/b] climbs %s. How hard is it?" % [t.name, what], [
			{"id": "10", "label": "Easy: DC 10 (ladder, rope, rough rock)"},
			{"id": "15", "label": "Normal: DC 15"},
			{"id": "20", "label": "Hard: DC 20 (smooth wall)"},
			{"id": "25", "label": "Very hard: DC 25 (sheer, slippery)"}]))
	var d := cmb().dice.d20()
	var b := cmb().skill_bonus(t, "Athletics") + cmb().climb_check_mod(t)      # (Girtablilu: -10)
	var total := d + b
	var ok := total >= dc
	_log("[b]%s[/b] climbs %s: Athletics d20 [%d] %+d = [b]%d[/b] vs DC %d %s" % [t.name, what, d, b, total, dc,
		"[color=#2f6b2a]✓[/color]" if ok else "[color=#9c2a1c]✗[/color]"])
	if ok:
		return {"path": path, "fall": 0}
	var foot: Array[Vector2i] = path.slice(0, i)
	var pick := "stop"
	if not ai:
		pick = await _ask("Climb failed", "[b]%s[/b] failed to climb %s (%d vs DC %d). What happens?" % [t.name, what, total, dc], [
			{"id": "stop", "label": "Stops at the foot (the AP is spent)"},
			{"id": "go", "label": "Makes it anyway"},
			{"id": "fall", "label": "Falls: %d ft of fall damage" % ft}])
	match pick:
		"go":
			_log("   The GM lets %s make it." % t.name)
			return {"path": path, "fall": 0}
		"fall":
			_log("   %s falls." % t.name)
			if up:
				return {"path": foot, "fall": ft}
			var down: Array[Vector2i] = path.slice(0, i + 1)
			return {"path": down, "fall": ft}
	_log("   %s stops at the foot of the climb." % t.name)
	return {"path": foot, "fall": 0}


# ================================================================ Quick Play (rules/quick_run.gd)

## A fresh Quick Play run: the party (Session.quick_party sheets) joins the first scene on the party
## start squares and the AI GM opens the story.
func _quick_begin() -> void:
	var c: Campaign = Session.campaign
	var q := AiGm.quick_of(c)
	if q.is_empty() or bool(q.get("started", false)) or is_client():
		return
	q.started = true
	var spots: Array = (state.map.starts.get("party", []) as Array).duplicate()
	for sh in Session.quick_party:
		var t := add_character_sheet(sh, "")
		if t.is_empty():
			continue
		if not spots.is_empty():
			var p: Array = spots.pop_front()
			t.cell = [int(p[0]), int(p[1])]
	Session.quick_party = []
	_rebuild_tokens()
	_refresh_token_list()
	c.start_session()
	c.save()
	if ai_gm.enabled():
		ai_gm.run_round("Begin the run: set the scene in %s, introduce the hook through an NPC and give the party a reason to act. Keep it short." % str(q.scenes[0].name))
	else:
		_log("[color=#9c2a1c]No AI GM is set up for this run: open Campaign, AI GM to pick a model.[/color]")


## Endless Quick Play: an adventure is done. Quick downtime or the full interlude?
func quick_downtime_box() -> void:
	var q := AiGm.quick_of(Session.campaign)
	var v := _open_modal("Adventure complete")
	v.name = "QuickDowntime"
	v.add_child(_rich("[b]%s[/b] is done. Time for some downtime before the next adventure.

[b]Quick[/b]: spend your EXP and take one interlude action each.
[b]Full interlude[/b]: three actions each - crafting, housing, training, mentors and more." % str(q.get("title", ""))))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	var qb := _button("Quick downtime", func():
		_close_modal()
		ai_gm.choose_downtime("quick"))
	qb.name = "DowntimeQuick"
	row.add_child(qb)
	var fb := _button("Full interlude", func():
		_close_modal()
		ai_gm.choose_downtime("full"))
	fb.name = "DowntimeFull"
	row.add_child(fb)
	qb.grab_focus.call_deferred()


var quick_bar: PanelContainer

## A bar at the top of the table with one button (Quick Play downtime); text "" hides it.
func quick_banner(text: String, button_text: String, cb: Callable) -> void:
	if quick_bar:
		quick_bar.queue_free()
		quick_bar = null
	if text == "":
		return
	quick_bar = PanelContainer.new()
	quick_bar.name = "QuickBar"
	quick_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	quick_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	quick_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	quick_bar.offset_bottom = -150
	quick_bar.z_index = 20               # over the side panels
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	quick_bar.add_child(h)
	var l := Label.new()
	l.text = text
	h.add_child(l)
	var b := _button(button_text, cb)
	b.name = "QuickBarButton"
	h.add_child(b)
	ui.get_child(0).add_child(quick_bar)
	_layout_turn_strip.call_deferred()


## The run ended (QuickRun "finish", or a wipe on game over).
func quick_done(wiped: bool) -> void:
	var q := AiGm.quick_of(Session.campaign)
	var v := _open_modal("The party has fallen" if wiped else "Run complete")
	v.name = "QuickDone"
	var why := "The run is over. It's saved under Campaigns: open it there to look back, or keep playing it with a GM." if wiped 		else "Well played! The run is saved under Campaigns, with the party's sheets and the story log."
	v.add_child(_rich("[b]%s[/b]
%s" % [str(q.get("title", "")), why]))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	row.add_child(_button("Back to the menu", func():
		camp_ui.save_now()
		Session.campaign = null
		Session.mode = ""
		Session.go("res://ui/menu/menu.tscn")))
	row.add_child(_button("Stay at the table", _close_modal))
