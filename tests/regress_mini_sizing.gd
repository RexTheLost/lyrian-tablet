extends SceneTree
## PRIVATE BUILD 2026-12-15 (mini sizing; code by Claude Opus): the height table (rules/mini_height.gd), the
## fit in TokenMini.setup, and on the real (scripted) table that a mini's height never changes a token's
## footprint, its squares, its picking or its movement, and that saved tables and characters load as before.
## usage: godot --headless --path <project> --script res://tests/regress_mini_sizing.gd
## (LYRIAN_MINI_PACK set: also two minis built from the live parts pack.)

const MH := preload("res://rules/mini_height.gd")

var passed := 0
var failed := 0
var rd: RulesData
var table


func ok(cond: bool, label: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", label)


func near(a: float, b: float, tol := 0.002) -> bool:
	return absf(a - b) <= tol


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	rd = RulesData.open()
	table_checks()
	fit_checks()
	await table_level()
	await saved_tables()
	await pack_minis()
	print("mini sizing: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


func character(race: String, sub: String, bts := [], size := "") -> Character:
	var b := CharacterBuilder.new(rd)
	b.name = "T " + sub
	b.set_race(race)
	if sub != "":
		b.subrace_id = sub
	for bt in bts:
		b.add_breakthrough(str(bt))
	var ch := b.build()
	if size != "":
		ch.size = size
	return ch


## 1. the table of heights, from the rules data
func table_checks() -> void:
	ok(BattleMap.SIZE_CELLS == {"Tiny": 1, "Small": 1, "Medium": 1, "Large": 2, "Huge": 3, "Gargantuan": 4}, "footprints per size are the rulebook's (unchanged)")
	ok(MH.HUMAN_CELLS == 0.95 and TokenMini.HUMAN_CELLS == 0.95, "a human stands 0.95 squares, as before")
	for e in [["Gnome", "Small"], ["Mothfolk", "Small"], ["Ratfolk", "Small"], ["Willo Wisp", "Small"], ["Pixie", "Tiny"],
			["Centaur", "Large"], ["Lamiafolk", "Large"], ["Spiderfolk", "Medium"], ["Bearfolk", "Medium"], ["Human", "Medium"]]:
		ok(MH.base_size(rd, str(e[0])) == str(e[1]), "%s is %s in the rules data" % e)
	var want := [
		[["human", "", []], 1.0], [["chimera", "bearfolk", []], 1.13], [["chimera", "bullfolk", []], 1.13],
		[["chimera", "cowfolk", []], 0.93], [["fae", "gnome", []], 0.6], [["chimera", "mothfolk", []], 0.6],
		[["chimera", "ratfolk", []], 0.6], [["fae", "willo-wisp", []], 0.6], [["fae", "pixie", []], 0.3],
		[["chimera", "centaur", []], 1.2], [["chimera", "lamiafolk", []], 1.1], [["chimera", "spiderfolk", []], 1.0],
		[["chimera", "spiderfolk", ["arachne--spiderfolk-"]], 1.15], [["chimera", "lizardfolk", []], 1.0],
		[["chimera", "bullfolk", ["large-specimen--nio--bullfolk--bearfolk-or-male-oni-"]], 1.13 * 1.5],
		[["chimera", "cowfolk", ["small-specimen--cowfolk-"]], 0.93 * 0.6],
	]
	for w in want:
		var a: Array = w[0]
		var ch := character(str(a[0]), str(a[1]), a[2])
		var p := MH.plan(ch, "", str(ch.size), rd)
		ok(p.mode == "person" and near(float(p.person), float(w[1]), 0.001), "person scale %s %s = %s (got %s, %s)" % [a[1] if a[1] != "" else a[0], a[2], w[1], p.person, p.why])
	# the sheet's size, not the token's, sets a character's height; the token's size only its squares
	var gnome := character("fae", "gnome")
	ok(near(float(MH.plan(gnome, "std_m", "Large", rd).person), 0.6), "a Gnome on a Large token still stands as a Gnome")
	# no character: the body's race, and a token size other than the body's own steps it
	ok(near(float(MH.plan(null, "heavy_bear_m", "Medium", rd).person), 1.13), "a bear body alone stands as a Bearfolk")
	ok(near(float(MH.plan(null, "std_m", "Small", rd).person), 0.6), "a standard body on a Small token stands as Small")
	ok(near(float(MH.plan(null, "std_f", "Large", rd).person), 1.5), "a standard body on a Large token: 1.5")
	ok(near(float(MH.plan(null, "centaur_m", "Large", rd).person), 1.2), "a centaur body: 1.2, no step on top")
	ok(near(float(MH.plan(null, "arachne_f", "Large", rd).person), 1.15), "an Arachne body: 1.15")
	# no race at all: the token's size, as before for Medium and up
	for e in [["Tiny", 0.3], ["Small", 0.6], ["Medium", 1.0], ["Large", 2.0], ["Huge", 3.0], ["Gargantuan", 4.0]]:
		var p2 := MH.plan(null, "", str(e[0]), rd)
		ok(p2.mode == "size" and near(float(p2.person), float(e[1])), "no race, %s: %s x a human" % e)
	ok(MH.key(MH.plan(gnome, "", "Small", rd)) != MH.key(MH.plan(character("human", ""), "", "Medium", rd)), "the plan's key differs by race")


## A test figure: a body 1.8 tall standing on y = 0, a held item from y = -0.2 to 2.4 (built_mini_held_r).
func figure(width := 0.5, held := true) -> Node3D:
	var top := Node3D.new()
	var mi := MeshInstance3D.new()
	var am := ArrayMesh.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(width, 1.8, 0.3)
	var arr := bm.get_mesh_arrays()
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	for i in v.size():
		v[i].y += 0.9
	arr[Mesh.ARRAY_VERTEX] = v
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	am.surface_set_material(0, StandardMaterial3D.new())
	if held:
		var hm := BoxMesh.new()
		hm.size = Vector3(0.05, 2.6, 0.05)
		var a2 := hm.get_mesh_arrays()
		var v2: PackedVector3Array = a2[Mesh.ARRAY_VERTEX]
		for i in v2.size():
			v2[i] += Vector3(0.4, 1.1, 0)
		a2[Mesh.ARRAY_VERTEX] = v2
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a2)
		var mat := StandardMaterial3D.new()
		mat.resource_name = "built_mini_held_r"
		am.surface_set_material(1, mat)
	mi.mesh = am
	top.add_child(mi)
	return top


## 2. the fit itself
func fit_checks() -> void:
	var old := TokenMini.new()
	old.setup(figure(), 1)
	ok(near(old.height - 0.08, 0.95), "no plan: as before, the whole figure 0.95 squares tall")
	ok(near(old.model.position.y + (-0.2) * old.model.scale.x, 0.08), "no plan: as before, its lowest point on the base")
	old.free()
	var m := TokenMini.new()
	m.setup(figure(), 1, 0.08, {}, {"mode": "person", "person": 1.0, "body_height": 1.0})
	var k: float = m.model.scale.x
	ok(near(k, 0.95 / 1.8), "person 1.0: the body (held item left out) is 0.95 squares tall")
	ok(near(m.model.position.y, 0.08), "the feet stand on the base, not the item's tip")
	ok(near(m.height, 0.08 + 2.4 * k), "height (for the HP bar) is the top of everything")
	m.free()
	var g := TokenMini.new()
	g.setup(figure(), 1, 0.08, {}, {"mode": "person", "person": 0.6, "body_height": 1.0})
	ok(near((g.height - 0.08) / (2.4 * 0.95 / 1.8), 0.6, 0.003), "person 0.6: 0.6 x the human")
	g.free()
	var c := TokenMini.new()
	c.setup(figure(), 2, 0.08, {}, {"mode": "person", "person": 1.2, "body_height": 1.083})
	ok(near(c.model.scale.x, 0.95 * 1.2 * 1.083 / 1.8), "a Large body: its own height (1.083) times the person scale, not 2 squares")
	c.free()
	var s := TokenMini.new()
	s.setup(figure(0.5, false), 2, 0.08, {}, {"mode": "size", "person": 2.0})
	ok(near(s.height - 0.08, 1.9), "no race, Large: 1.9 squares, as before")
	s.free()
	var wide := TokenMini.new()
	wide.setup(figure(3.0, false), 1, 0.08, {}, {"mode": "person", "person": 1.13, "body_height": 1.0})
	ok(near(wide.model.scale.x * 3.0, 1.05), "a wide figure still never spills out of its footprint (1.05)")
	wide.free()


func token(id: int, name: String, cell: Vector2i, size: String, mini: String, ch: Character = null) -> Dictionary:
	var t := {"id": id, "name": name, "cell": [cell.x, cell.y], "size": size, "side": "party" if ch else "enemy", "hp": 20, "max_hp": 20, "mini": mini}
	if ch:
		t["kind"] = "pc"
		t["sheet"] = ch.to_dict()
	return t


func base_table(w: int, h: int) -> Dictionary:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://saves/tables/combat-preview.json"))
	d.map = BattleMap.new(w, h).to_dict()
	d.combat = {}
	d.bg = ""
	d.bg_rect = []
	d.tokens = []
	return d


func open_table() -> void:
	if table == null:
		table = load("res://ui/table/table.tscn").instantiate()
		root.add_child(table)
		await process_frame


## Everything the rules and the clicks see of each token: size, squares, picking, movement.
func rules_view() -> Dictionary:
	var out := {}
	for t in table.state.tokens:
		var cells: Array = table.state.cells_of(t)
		var picks := cells.all(func(cc): return int(table._token_here(cc).get("id", -1)) == int(t.id))
		out[int(t.id)] = [str(t.size), str(t.cell), str(cells), picks, table.state.climb_reach(t, 30).size()]
	return out


func mini_of(id: int):
	var n: Node3D = table.token_nodes.get(id)
	return n.get_node_or_null("Mini") if n else null


## 3. on the table
func table_level() -> void:
	await open_table()
	var ses = root.get_node_or_null("Session")
	if ses:
		ses.settings["minis"] = true
	var d := base_table(16, 10)
	d.tokens = [
		token(1, "Hum", Vector2i(1, 1), "Medium", "poly/adventurer_a", character("human", "")),
		token(2, "Gno", Vector2i(3, 1), "Small", "poly/adventurer_a", character("fae", "gnome")),
		token(3, "Pix", Vector2i(5, 1), "Tiny", "poly/adventurer_a", character("fae", "pixie")),
		token(4, "Bea", Vector2i(7, 1), "Medium", "poly/adventurer_a", character("chimera", "bearfolk")),
		token(5, "Cen", Vector2i(9, 1), "Large", "poly/horse", character("chimera", "centaur")),
		token(6, "Gob", Vector2i(1, 5), "Small", "poly/goblin"),
		token(7, "Gia", Vector2i(3, 5), "Large", "poly/giant"),
		token(8, "Dra", Vector2i(6, 5), "Huge", "poly/dragon_b"),
		token(9, "Orc", Vector2i(10, 5), "Medium", "poly/orc"),
	]
	d.next_id = 10
	table.apply_state_dict(d)
	await process_frame
	var hum = mini_of(1)
	ok(hum != null, "the human's mini is made")
	if hum == null:
		return
	var hb: AABB = TokenMini._bounds(hum.model)
	var body0: float = (TokenMini.body_top(hum.model, hb) - TokenMini.feet_y(hum.model, hb)) * hum.model.scale.x
	ok(near(body0, 0.95, 0.005), "the human's body stands 0.95 squares (got %.3f)" % body0)
	var h0: float = hum.height - 0.08
	for e in [[2, 0.6], [3, 0.3], [4, 1.13]]:
		var m = mini_of(int(e[0]))
		ok(m != null and near((m.height - 0.08) / h0, float(e[1]), 0.01), "token %d stands %s x the human (same mini)" % e)
	for e in [[6, 0.6 * 0.95], [7, 1.9], [9, 0.95]]:
		var m2 = mini_of(int(e[0]))
		ok(m2 != null and (near(m2.height - 0.08, float(e[1]), 0.01) or m2.model.scale.x * maxf(TokenMini._bounds(m2.model).size.x, TokenMini._bounds(m2.model).size.z) >= 1.04 * BattleMap.size_cells(str(table.state.tokens[int(e[0]) - 1].size))),
			"monster %d: %s squares (or held to its footprint)" % e)
	# every mini stays inside its footprint, and the HP bar sits just over its mini
	for t in table.state.tokens:
		var m3 = mini_of(int(t.id))
		if m3 == null:
			continue
		var n := BattleMap.size_cells(str(t.size))
		var b: AABB = TokenMini._bounds(m3.model)
		ok(maxf(b.size.x, b.size.z) * m3.model.scale.x <= 1.05 * n + 0.001, "%s fits its %dx%d footprint" % [t.name, n, n])
		var bar: Node3D = table.token_nodes[int(t.id)].get_node("Face/HpBar")
		ok(near(bar.position.y, m3.height + 0.15), "%s: the HP bar is just over the mini" % t.name)
		var lab: Node3D = table.token_nodes[int(t.id)].get_node("Label")
		ok(near(lab.position.y, bar.position.y + 0.25), "%s: the name plate is over the bar" % t.name)
		ok(str(m3.get_meta("height_rule", "")) != "", "%s says which height rule it used" % t.name)
	# the rules see the same with minis on and off
	var with_minis := rules_view()
	if ses:
		ses.settings["minis"] = false
		table._rebuild_tokens()
		await process_frame
		ok(mini_of(1) == null, "minis off: no minis")
		ok(rules_view() == with_minis, "sizes, squares, picking and movement are the same with and without minis")
		ses.settings["minis"] = true
		table._rebuild_tokens()
		await process_frame
	# a sheet that changes race remakes the mini at the new height (its signature changes)
	var t2: Dictionary = table.state.tokens[1]
	var sig0: String = table._token_sig(t2)
	table.characters[2] = character("human", "")
	ok(table._token_sig(t2) != sig0, "a change of race changes the token's signature (the mini is made again)")
	table.characters[2] = character("fae", "gnome")
	ok(table._token_sig(t2) == sig0, "and back")
	ok(str(t2.size) == "Small" and str(t2.cell) == str([3, 1]), "the Gnome token is still Small, on the same square")


## 4. the saved sample tables: sizes, squares, picking and movement do not depend on the minis, and the
## characters' sheets are not touched by making minis
func saved_tables() -> void:
	await open_table()
	var ses = root.get_node_or_null("Session")
	if ses == null:
		return
	for f in DirAccess.get_files_at("res://saves/tables"):
		if not f.ends_with(".json"):
			continue
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://saves/tables/" + f))
		if not (d is Dictionary):
			continue
		ses.settings["minis"] = false
		table.apply_state_dict((d as Dictionary).duplicate(true))
		await process_frame
		var plain := rules_view()
		var sheets := {}
		for id in table.characters:
			sheets[id] = JSON.stringify(table.characters[id].to_dict())
		ses.settings["minis"] = true
		table.apply_state_dict((d as Dictionary).duplicate(true))
		await process_frame
		ok(rules_view() == plain, "%s: the same sizes, squares, picking and movement with minis as without" % f)
		var same := true
		for id in table.characters:
			same = same and sheets.get(id, "") == JSON.stringify(table.characters[id].to_dict())
		ok(same, "%s: its characters load the same" % f)
	ses.settings["minis"] = true


## 5. minis built from the live parts pack (when the matrix names it): the real bodies, baked in memory
## (nothing is saved: the figures are made from the baked bytes, as the table would make them)
func pack_minis() -> void:
	var dir := OS.get_environment("LYRIAN_MINI_PACK")
	if dir == "" or not FileAccess.file_exists(dir.path_join("pack.json")):
		print("(no parts pack named: the built-mini checks are skipped)")
		return
	var pack := MiniAssembler.load_pack(dir)
	var cases := [
		["Hum", "std_m", {"outfit": "outfit/fighter", "hand_r": "hand/sword"}, character("human", ""), "Medium", 0.95],
		["Gno", "std_m", {"outfit": "outfit/fighter"}, character("fae", "gnome"), "Small", 0.57],
		["Cen", "centaur_m", {"outfit": "outfit/fighter_upper"}, character("chimera", "centaur"), "Large", 0.95 * 1.2],
		["Ara", "arachne_f", {"outfit": "outfit/fighter_upper"}, character("chimera", "spiderfolk", ["arachne--spiderfolk-"]), "Large", 0.95 * 1.15],
		["Bea", "heavy_bear_m", {"outfit": "outfit/martial"}, character("chimera", "bearfolk"), "Medium", 0.95 * 1.13],
		["Cen2", "centaur_m", {"outfit": "outfit/fighter_upper"}, null, "Large", 0.95 * 1.2],
	]
	for c in cases:
		var recipe := {"body": c[1], "parts": c[2]}
		var r := MiniAssembler.bake_recipe(pack, dir, recipe, 1.0)
		var bytes: PackedByteArray = r.get("bytes", PackedByteArray())
		ok(not bytes.is_empty(), "baked a %s mini" % c[1])
		if bytes.is_empty():
			continue
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		if doc.append_from_buffer(bytes, "", st) != OK:
			ok(false, "the baked %s mini loads" % c[1])
			continue
		var model := doc.generate_scene(st) as Node3D
		var bh := MiniAssembler.body_height(pack, str(c[1]))
		var p := MH.plan(c[3], str(c[1]), str(c[4]), rd)
		p["body_height"] = bh
		var m := TokenMini.new()
		root.add_child(m)
		var n := BattleMap.size_cells(str(c[4]))
		m.setup(model, n, 0.08, {}, p)
		var b: AABB = TokenMini._bounds(m.model)
		var stands: float = (TokenMini.body_top(m.model, b) - TokenMini.feet_y(m.model, b)) * m.model.scale.x
		var want: float = float(c[5]) * bh
		ok(near(stands, want, 0.01) or maxf(b.size.x, b.size.z) * m.model.scale.x >= 1.05 * n - 0.001,
			"built %s (%s): the body stands %.3f squares (got %.3f, %s)" % [c[0], c[1], want, stands, p.why])
		ok(maxf(b.size.x, b.size.z) * m.model.scale.x <= 1.05 * n + 0.001, "built %s fits its %dx%d footprint" % [c[0], n, n])
		ok(near(m.model.position.y + TokenMini.feet_y(m.model, b) * m.model.scale.x, 0.08, 0.002), "built %s: its feet on the base" % c[0])
		if n > 1:
			ok(m.height < 1.45, "built %s: a Large body stands under 1.45 squares (it was 1.9)" % c[0])
		m.queue_free()
