extends SceneTree
## PRIVATE PROTOTYPE. Headless checks for the parts builder, in the style of tests/run_tests.gd.
##   godot --headless --path <proto> --script res://tests/test_mini_parts.gd
## Minis it saves go to res://saves/minis of this private copy.

const DIR := "res://assets/mini_parts"
## Triangle budgets per slot (INTEGRATION-PLAN.md 5.2; outfit number pending the parts chat).
const BUDGET := {"body": 3500, "head": 2500, "hair": 1200, "outfit": 6000, "cloak": 1500, "wings": 1500, "ears": 600, "horns": 600, "tail": 600, "hand": 600, "armour": 600, "headgear": 600, "backgear": 600}

var passed := 0
var failed := 0
var pack := {}


func check(cond: bool, label: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", label)


func eq(got, want, label: String) -> void:
	check(got == want, "%s (got %s, want %s)" % [label, got, want])


func _initialize() -> void:
	pack = MiniAssembler.load_pack(DIR)
	var only := OS.get_environment("TEST_ONLY")
	for m in get_method_list():
		if m.name.begins_with("test_") and (only == "" or str(m.name).contains(only)):
			call(m.name)
	_screens.call_deferred()


## The checks that need a screen in the tree run once the tree is going.
func _screens() -> void:
	await process_frame
	var host := Control.new()
	host.theme = UiTheme.parchment(18)
	root.add_child(host)
	await process_frame
	screen_panel(host)
	await process_frame
	screen_picker(host)
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


static func tris_of(n: Node) -> int:
	var t := 0
	for mi in MiniAssembler._meshes(n):
		for s in (mi as MeshInstance3D).mesh.get_surface_count():
			var arr := (mi as MeshInstance3D).mesh.surface_get_arrays(s)
			var idx = arr[Mesh.ARRAY_INDEX]
			t += ((idx as PackedInt32Array).size() if idx != null and not (idx as PackedInt32Array).is_empty() else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
	return t


func names(n: Node) -> Array:
	return MiniAssembler._meshes(n).map(func(m): return str(m.name))


func test_pack_reads() -> void:
	check(not pack.is_empty(), "pack.json reads")
	check(pack.get("bodies", {}).size() >= 1, "at least one body")
	check(pack.get("parts", {}).size() >= 6, "parts listed")


func test_every_part_is_sound() -> void:
	var slots := MiniParts.SLOTS.map(func(s): return s[0])
	for bid in pack.bodies:
		var b: Dictionary = pack.bodies[bid]
		var n := MiniAssembler.part_scene(DIR, str(b.file))
		check(n != null, "body %s file reads" % bid)
		if n:
			var have := names(n)
			for piece in b.get("pieces", []):
				check(have.has(str(piece)), "body %s has the piece '%s'" % [bid, piece])
			check(tris_of(n) <= BUDGET.body, "body %s within %d triangles (%d)" % [bid, BUDGET.body, tris_of(n)])
			n.free()
	for id in pack.parts:
		var e: Dictionary = pack.parts[id]
		var sl := str(e.get("slot", ""))
		check(sl == "hand" or slots.has(sl), "%s: slot '%s' is a known slot" % [id, sl])
		check(not (e.get("fits", []) as Array).is_empty(), "%s: says which bodies it fits" % id)
		check(not (e.get("regions", []) as Array).is_empty(), "%s: lists its colour areas" % id)
		for bid in pack.bodies:
			var fits: Array = e.get("fits", [])
			if not (fits.has("*") or fits.has(bid)):
				continue
			var f := MiniAssembler._file_of(e, bid)
			check(f != "", "%s: has a file for body %s" % [id, bid])
			var n := MiniAssembler.part_scene(DIR, f)
			check(n != null, "%s: file reads" % id)
			if n == null:
				continue
			check(tris_of(n) <= int(BUDGET.get(sl, 600)), "%s: within %d triangles (%d)" % [id, int(BUDGET.get(sl, 600)), tris_of(n)])
			# every surface names a colour area, and only areas the manifest lists
			for mi in MiniAssembler._meshes(n):
				for s in (mi as MeshInstance3D).mesh.get_surface_count():
					var rg := MiniAssembler.region_of(mi, s)
					check(rg != "" and (e.regions as Array).has(rg), "%s: surface area '%s' is listed" % [id, rg])
			n.free()
			check(MiniParts.thumb(pack, DIR, id, bid) != null, "%s: has a thumbnail" % id)
		if str(e.get("attach", "body")) not in ["body", "hand"]:
			check(pack.bodies.values()[0].attach.has(str(e.attach)), "%s: attach point '%s' exists on the body" % [id, e.attach])
		for h in e.get("hides", []):
			check((pack.bodies.values()[0].pieces as Array).has(str(h)), "%s: hides a real body piece '%s'" % [id, h])


func test_outfit_replaces_the_body() -> void:
	var bare := MiniAssembler.assemble(pack, DIR, {"body": "std_m", "parts": {}})
	check(names(bare).has("rest") and names(bare).has("head"), "bare body shows head and rest")
	bare.free()
	var m := MiniAssembler.assemble(pack, DIR, {"body": "std_m", "parts": {"outfit": "outfit/robe"}})
	check(not names(m).has("rest"), "an outfit takes the covered body piece out")
	check(names(m).has("head"), "the head stays under an outfit")
	m.free()


func test_swap_head() -> void:
	var m := MiniAssembler.assemble(pack, DIR, {"body": "std_m", "parts": {"head": "head/short"}})
	check(not names(m).has("head"), "a swap head takes the body's own head out")
	check(m.get_node_or_null("head") != null, "the swap head is there")
	var areas := {}
	for mi in MiniAssembler._meshes(m.get_node("head")):
		for s in (mi as MeshInstance3D).mesh.get_surface_count():
			areas[MiniAssembler.region_of(mi, s)] = true
	check(areas.has("skin") and areas.has("hair"), "one head part carries skin and hair areas")
	m.free()


func test_attach_points() -> void:
	var m := MiniAssembler.assemble(pack, DIR, {"body": "std_m", "parts": {"ears": "ears/cat", "hand_r": "hand/staff", "hand_l": "hand/staff"}})
	var top := MiniAssembler._vec(pack.bodies.std_m.attach.head_top)
	check((m.get_node("ears") as Node3D).position.distance_to(top) < 0.03, "ears sit at head_top")
	check((m.get_node("hand_r") as Node3D).position.x < -0.1, "a hand item in the right hand is on the right")
	check((m.get_node("hand_l") as Node3D).position.x > 0.1, "the same item fits the left hand")
	m.free()
	# a swap head brings its own head_top
	var m2 := MiniAssembler.assemble(pack, DIR, {"body": "std_m", "parts": {"head": "head/short", "ears": "ears/cat"}})
	var own := MiniAssembler._vec(pack.parts["head/short"].attach_points.head_top)
	check((m2.get_node("ears") as Node3D).position.distance_to(own) < 0.03, "ears follow the swap head's own point")
	m2.free()


func test_clash_rules() -> void:
	var both := {"body": "std_m", "parts": {"cloak": "cloak/hooded", "ears": "ears/cat"}}
	var r := MiniAssembler.resolve(pack, both)
	check(not r.parts.has("cloak") and r.parts.has("ears"), "hooded cloak + ears: the cloak comes off by default")
	eq(MiniAssembler.notes.size(), 1, "the clash is explained in one line")
	r = MiniAssembler.resolve(pack, both, "cloak")
	check(r.parts.has("cloak") and not r.parts.has("ears"), "the part just picked wins the clash")
	r = MiniAssembler.resolve(pack, {"body": "std_m", "parts": {"cloak": "cloak/hooded", "outfit": "outfit/robe"}})
	check(not r.parts.has("cloak"), "a slim cloak does not go over a bulky outfit")
	r = MiniAssembler.resolve(pack, {"body": "std_m", "parts": {"cloak": "cloak/fur_cape", "outfit": "outfit/robe", "ears": "ears/cat"}})
	eq(r.parts.size(), 3, "parts that do not clash are all kept")
	check(MiniAssembler.notes.is_empty(), "no note when nothing clashes")
	r = MiniAssembler.resolve(pack, {"body": "std_m", "parts": {"head": "head/short", "hair": "hair/tied"}}, "head")
	check(r.parts.has("head") and not r.parts.has("hair"), "long hair comes off a head that has its own hair")


func test_bake() -> void:
	var rec := {"body": "std_m", "parts": {"outfit": "outfit/traveller", "head": "head/short", "cloak": "cloak/fur_cape", "hand_r": "hand/staff"}, "colours": {"hair": "#6e2a1a", "skin": "#c89f7e"}}
	var m := MiniAssembler.assemble(pack, DIR, rec)
	var before := tris_of(m)
	var st := {}
	var bytes := MiniAssembler.bake(m, st)
	m.free()
	check(bytes.size() > 1000, "bake gives a file")
	eq(int(st.tris), before, "no triangle lost in the bake")
	check(bytes.size() <= UserMinis.EMBED_MAX, "small enough to travel in a character file (%d bytes)" % bytes.size())
	check(before <= MiniAssembler.TARGET_TRIS, "a dressed figure is within the triangle target (%d)" % before)
	var back := PictureMini.glb_to_scene(bytes)
	check(back != null, "the baked file reads back")
	if back:
		var ms := MiniAssembler._meshes(back)
		eq(ms.size(), 1, "baked to one mesh")
		eq((ms[0] as MeshInstance3D).mesh.get_surface_count(), 1, "one material")
		check(((ms[0] as MeshInstance3D).mesh.surface_get_format(0) & Mesh.ARRAY_FORMAT_COLOR) != 0, "colours are in the vertices")
		var cols: PackedColorArray = (ms[0] as MeshInstance3D).mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		var want := Color("#6e2a1a").srgb_to_linear()
		var found := false
		for c in cols:
			if absf(c.r - want.r) < 0.02 and absf(c.g - want.g) < 0.02 and absf(c.b - want.b) < 0.02:
				found = true
				break
		check(found, "the hair colour is stored linear")
		back.free()


func test_random_is_always_valid() -> void:
	var rng := RandomNumberGenerator.new()
	var seen := {}
	for i in 60:
		rng.seed = i + 1
		var r := MiniParts.random_recipe(pack, "std_m", rng)
		var again := MiniAssembler.resolve(pack, r)
		check(again.parts == r.parts and MiniAssembler.notes.is_empty(), "random figure %d has no clash" % i)
		check(r.parts.has("outfit"), "random figure %d is dressed" % i)
		var m := MiniAssembler.assemble(pack, DIR, r)
		check(m != null, "random figure %d builds" % i)
		if m:
			m.free()
		seen[JSON.stringify(r.parts)] = true
	check(seen.size() >= 10, "the dice give variety (%d different figures in 60)" % seen.size())


func test_filters_and_search() -> void:
	check(MiniParts.for_slot(pack, "ears", "std_m", "catfolk").has("ears/cat"), "catfolk filter shows cat ears")
	check(not MiniParts.for_slot(pack, "ears", "std_m", "human").has("ears/cat"), "human filter hides cat ears")
	check(MiniParts.for_slot(pack, "outfit", "std_m", "human").size() == 2, "parts with no race tag show under every race")
	eq(MiniParts.for_slot(pack, "outfit", "std_m", "", "mage"), ["outfit/robe"], "search by a tag word")
	check(MiniParts.for_slot(pack, "hand_l", "std_m").has("hand/staff"), "hand items are offered for either hand")
	check(MiniParts.for_slot(pack, "tail", "std_m").is_empty(), "an empty slot offers nothing")


func screen_panel(host: Control) -> void:
	var p := MiniWorkshop.new()
	host.add_child(p)
	check(p.model != null, "the panel opens with a figure in the preview")
	eq(p.slot_btns.size(), MiniParts.SLOTS.size(), "one button per slot")
	check((p.slot_btns["tail"] as Button).disabled, "a slot with no parts yet is greyed out")
	check(not (p.find_child("ColourTab", true, false) as Button).disabled, "the Colour tab is there and can be pressed (2026-12-17 Colour screen)")
	p.slot = "outfit"
	p._pick("outfit/robe")
	eq(str(p.recipe.parts.get("outfit", "")), "outfit/robe", "picking a part puts it in the recipe")
	check((p.slot_btns["outfit"] as Button).text.contains("Mage robe"), "the slot list names the part")
	p.slot = "ears"
	p._pick("ears/cat")
	p.slot = "cloak"
	p._pick("cloak/hooded")
	check(p.recipe.parts.has("cloak") and not p.recipe.parts.has("ears"), "in the panel the newest pick wins a clash")
	check(p.note.visible and p.note.text != "", "and the panel says why")
	p._pick("")
	check(not p.recipe.parts.has("cloak"), "'None' takes a part off")
	p._randomise()
	check(p.recipe.parts.has("outfit") and p.model != null, "Randomise gives a dressed figure")
	check(p.stats.text.contains("triangles"), "the live count shows")
	# save -> an ordinary My minis mini with its recipe; reopening it restores the parts
	p.title = "Test figure"
	var got := [""]
	p.made.connect(func(id): got[0] = id)
	var id := p._save(true)
	check(id.begins_with("user:") and got[0] == id, "Use this mini saves and hands the id back")
	check(UserMinis.has(UserMinis.hash_of(id)), "the baked file is in My minis")
	eq(str(UserMinis.info(id).get("name", "")), "Test figure", "under its name")
	var rec := MiniWorkshop.recipe_of(id)
	check(rec.get("parts", {}) == p.recipe.parts, "its recipe is kept beside it")
	var p2 := MiniWorkshop.new(rec)
	host.add_child(p2)
	check(p2.recipe.parts == p.recipe.parts and p2.name_edit.text == "Test figure", "opening it again restores parts and name")
	check(UserMinis.instantiate(id) != null, "the table's loader reads it")
	p.queue_free()
	p2.queue_free()


func screen_picker(host: Control) -> void:
	var pk := MiniPicker.new("")
	host.add_child(pk)
	var b := pk.find_child("BuildFromParts", true, false) as Button
	check(b != null, "the mini picker has 'Build from parts…'")
	var panel := pk.open_workshop_panel()
	check(panel != null and panel.is_inside_tree(), "it opens the builder inside the picker")
	check(not pk.list.is_visible_in_tree(), "the picker's own controls step aside")
	panel.closed.emit()
	check(pk.list.visible, "Close brings the picker back")
	host.queue_free()
