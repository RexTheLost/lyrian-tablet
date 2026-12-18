class_name MiniColours
extends RefCounted
## PRIVATE PROTOTYPE (not the author's code). What the builder's Colour tab offers: good swatches for
## each colour area, ready-made colour sets, tasteful random colours, the areas a figure really has,
## and the live recolouring of the preview (no new bake per click; Save bakes as before).
## The colours themselves stay in the recipe's existing format: "colours": {area or "slot:area": "#rrggbb"},
## "paint": "defaults" (the parts' own colours under them) or "resin" (grey under them). See MiniAssembler.colour_for.

## Swatches by kind of area: [name, colour].
const SKIN := [["Pale", "#f1d3c2"], ["Fair", "#e8b996"], ["Warm", "#d9a27e"], ["Olive", "#c08e62"], ["Tan", "#a8714a"], ["Brown", "#8a5636"], ["Deep brown", "#6a3f26"], ["Dark", "#4a2c1c"],
	["Ash grey", "#9a9a94"], ["Moss green", "#6f8a52"], ["Sea green", "#5f8a7a"], ["Dusk blue", "#6a7fa0"], ["Lilac", "#a08ab0"], ["Ember red", "#a8503c"], ["Stone", "#7a7068"], ["Chalk", "#e6e2da"]]
const HAIR := [["Black", "#1c1a1a"], ["Dark brown", "#2e2018"], ["Brown", "#5a3a22"], ["Chestnut", "#7a4a2a"], ["Auburn", "#8a3a22"], ["Copper", "#b5602e"], ["Honey", "#b88a4a"], ["Blond", "#d8c07a"],
	["Platinum", "#e8e0c8"], ["Grey", "#8a8a88"], ["White", "#eeeeea"], ["Midnight blue", "#2a3460"], ["Teal", "#2e7a78"], ["Forest", "#3a5a32"], ["Rose", "#c0647a"], ["Violet", "#5e3a7a"]]
const FUR := [["Black", "#1e1c1a"], ["Dark brown", "#3a2a22"], ["Brown", "#6b4a2e"], ["Russet", "#8a4a26"], ["Tawny", "#a8783e"], ["Sand", "#c8a878"], ["Cream", "#e2d4b4"], ["White", "#ecebe6"],
	["Grey", "#7a7874"], ["Slate", "#4e5258"], ["Silver", "#b4b4b0"], ["Ginger", "#c06a2a"]]
const BODY2 := [["Black", "#1e1c1a"], ["Dark brown", "#3b3430"], ["Bay", "#7a4e2e"], ["Chestnut", "#8a4a26"], ["Dun", "#b0905e"], ["Grey", "#7a7874"], ["White", "#e2e0da"], ["Olive scale", "#6b6a3e"],
	["Jade scale", "#3e6a4e"], ["Sea scale", "#2e5a6a"], ["Rust scale", "#8a3e2a"], ["Gold scale", "#b08d3a"], ["Violet", "#4e3a5e"], ["Bone", "#d8cdb0"], ["Charcoal", "#2b2420"], ["Ash", "#5e5a56"]]
const EYE := [["White", "#f2efe6"], ["Ivory", "#e8e0c8"], ["Pale gold", "#e8d690"], ["Grey", "#9a9a98"], ["Black", "#141414"], ["Blood red", "#8a1e1e"]]
const IRIS := [["Blue", "#3b6ea5"], ["Sky", "#6a9ec8"], ["Green", "#3e7a4a"], ["Hazel", "#7a6a3a"], ["Brown", "#5a3a22"], ["Dark", "#1d1d22"], ["Grey", "#7a8288"], ["Amber", "#c08a2a"],
	["Gold", "#d8b040"], ["Violet", "#6a4a9a"], ["Red", "#a82a2a"], ["Ice", "#cfe4ee"]]
const CLOTH := [["Crimson", "#9b2a2a"], ["Wine", "#6a1e2a"], ["Rust", "#a8502a"], ["Ochre", "#c0902e"], ["Mustard", "#b8a03a"], ["Moss", "#5e6a32"], ["Forest", "#2f5a36"], ["Teal", "#2a6a6a"],
	["Sky", "#6a90b8"], ["Royal blue", "#2c4a8a"], ["Navy", "#1e2a4a"], ["Purple", "#5a3478"], ["Plum", "#6a2e52"], ["Rose", "#b86a7a"], ["Brown", "#5a3e2a"], ["Sand", "#c8b48a"],
	["Cream", "#e8dcc0"], ["White", "#ecebe6"], ["Grey", "#7a7a7a"], ["Charcoal", "#33343a"], ["Black", "#1c1c20"]]
const LEATHER := [["Tan", "#a8784a"], ["Saddle", "#8a5a32"], ["Brown", "#6a4428"], ["Dark brown", "#3e2a1c"], ["Black", "#1e1a18"], ["Oxblood", "#5a1e1e"], ["Olive", "#4e4a2e"], ["Grey", "#5e5a56"],
	["Natural", "#c8a878"], ["Red", "#8a2e22"], ["Green", "#2e4a32"], ["Blue", "#2a3a5a"]]
const METAL := [["Steel", "#9ea4ac"], ["Iron", "#7f868f"], ["Dark iron", "#4a4e56"], ["Blackened", "#2a2c30"], ["Silver", "#c8ccd0"], ["Gold", "#d2b25a"], ["Old gold", "#a8863a"], ["Brass", "#b8a04e"],
	["Bronze", "#9a6a34"], ["Copper", "#b8723e"], ["Verdigris", "#5e9a86"], ["Blued steel", "#4a5a7a"]]
const WOOD := [["Pale", "#c8a878"], ["Oak", "#9a7448"], ["Walnut", "#6a4a2e"], ["Dark", "#3e2a1c"], ["Red", "#7a3e2a"], ["Driftwood", "#8a8478"], ["Ebony", "#221c18"], ["Painted red", "#8a2a22"], ["Painted green", "#3a5a3a"], ["Painted blue", "#2e4a6a"]]
const BONE := [["Ivory", "#ece2c8"], ["Bone", "#d8cdb0"], ["Aged", "#b8a67e"], ["White", "#f2f0ea"], ["Grey", "#8a8680"], ["Black horn", "#262220"], ["Brown horn", "#5a4232"], ["Red", "#8a3a2e"]]
const GEM := [["Ruby", "#b0202a"], ["Garnet", "#6e1a22"], ["Amber", "#d0862a"], ["Topaz", "#e0b83a"], ["Emerald", "#1e8a4a"], ["Jade", "#5ea07a"], ["Turquoise", "#2ea0a8"], ["Sapphire", "#2448b0"],
	["Amethyst", "#7a3aa8"], ["Rose", "#e07a9a"], ["Pearl", "#eeeae0"], ["Onyx", "#18181c"]]
const GLOW := [["Blue", "#4a9aff"], ["Cyan", "#4ae0e8"], ["Green", "#5ae07a"], ["Gold", "#ffd060"], ["Orange", "#ff8a3a"], ["Red", "#ff4a4a"], ["Pink", "#ff7ad0"], ["Violet", "#a070ff"], ["White", "#f4f4ff"]]

const BY_AREA := {"skin": SKIN, "body2": BODY2, "hair": HAIR, "fur": FUR, "eye": EYE, "iris": IRIS,
	"cloth1": CLOTH, "cloth2": CLOTH, "cloth3": CLOTH, "leather": LEATHER, "metal": METAL, "metal2": METAL,
	"wood": WOOD, "bone": BONE, "gem": GEM, "glow": GLOW}

## Ready-made colour sets: cloth, leather and metal (and wood) only, unless a set says otherwise
## ("Bone Collector" also sets bone; "Stormcaller" also sets glow). Our own names.
const SETS := [
	["Forest Warden", {"cloth1": "#3f5e36", "cloth2": "#6b5a3a", "cloth3": "#c9b98f", "leather": "#5a3d24", "metal": "#8a8f86", "metal2": "#6a6e66", "wood": "#6a4a2e"}],
	["Royal Court", {"cloth1": "#2c3f8a", "cloth2": "#c9a54a", "cloth3": "#f0e6d0", "leather": "#3a2416", "metal": "#d2b25a", "metal2": "#a8863a", "wood": "#3e2a1c"}],
	["Ember Guard", {"cloth1": "#9b2a1e", "cloth2": "#2a2224", "cloth3": "#d8a24a", "leather": "#3a2a20", "metal": "#6e6660", "metal2": "#b8723e", "wood": "#3e2a1c"}],
	["Night Stalker", {"cloth1": "#26262e", "cloth2": "#3d3a4a", "cloth3": "#6a6577", "leather": "#1e1a1a", "metal": "#4a4e56", "metal2": "#2a2c30", "wood": "#221c18"}],
	["Desert Wanderer", {"cloth1": "#d9c49a", "cloth2": "#a8643a", "cloth3": "#f0e8d6", "leather": "#8a5a32", "metal": "#b8a04e", "metal2": "#9a6a34", "wood": "#9a7448"}],
	["Sea Raider", {"cloth1": "#1f4e6e", "cloth2": "#e8e2d0", "cloth3": "#a3322a", "leather": "#4a3424", "metal": "#a6a9ad", "metal2": "#b8873a", "wood": "#6a4a2e"}],
	["Winter Pass", {"cloth1": "#e6e8ea", "cloth2": "#6f8fae", "cloth3": "#3c4a5a", "leather": "#6e5a48", "metal": "#c8ccd0", "metal2": "#9ea4ac", "wood": "#8a8478"}],
	["Temple Acolyte", {"cloth1": "#e8dcc0", "cloth2": "#c0862e", "cloth3": "#7a2e2e", "leather": "#5c4030", "metal": "#d2b25a", "metal2": "#a8863a", "wood": "#7a3e2a"}],
	["Bog Witch", {"cloth1": "#4b4a2e", "cloth2": "#5e3a4e", "cloth3": "#8a7a56", "leather": "#3a2e22", "metal": "#5e9a86", "metal2": "#5a5e50", "wood": "#3e2a1c"}],
	["Autumn Market", {"cloth1": "#b0602a", "cloth2": "#6a2e2a", "cloth3": "#e0c890", "leather": "#6a4428", "metal": "#9a7a4a", "metal2": "#9a6a34", "wood": "#9a7448"}],
	["Stormcaller", {"cloth1": "#3a4a6a", "cloth2": "#8a96a8", "cloth3": "#d8c060", "leather": "#2e2a2e", "metal": "#9ea4ac", "metal2": "#4a5a7a", "wood": "#4a4e56", "glow": "#4ae0e8"}],
	["Bone Collector", {"cloth1": "#3a3530", "cloth2": "#6a1e1e", "cloth3": "#d8cdb0", "leather": "#2a2420", "metal": "#6a6a60", "metal2": "#4a4e56", "wood": "#3e2a1c", "bone": "#d8cdb0"}],
]

## Areas a random pick leaves alone (the person under the clothes).
const KEEP_ON_RANDOM := ["skin", "body2", "hair", "fur", "eye", "iris"]
const NEUTRAL := ["#e8dcc0", "#ecebe6", "#c8b48a", "#7a7a7a", "#33343a", "#1c1c20", "#5a3e2a"]


## The plain name of an area, from the pack (the converter's list), else the id.
static func area_name(pack: Dictionary, area: String) -> String:
	for a in pack.get("areas", []):
		if a is Array and a.size() > 1 and str(a[0]) == area:
			return str(a[1]).get_slice(" (", 0)
	return area.capitalize()


## The swatches for an area: [[name, "#rrggbb"], ...].
static func swatches(area: String) -> Array:
	return BY_AREA.get(area, CLOTH)


## The name of a colour if it is one of the swatches ("" if not).
static func swatch_name(area: String, hex: String) -> String:
	for s in swatches(area):
		if str(s[1]).to_lower() == hex.to_lower():
			return str(s[0])
	return ""


## The colour areas the figure in the preview really has, in the pack's order, from the bake's keys:
## [{area, name, slots: [slot...], colour "#rrggbb" (the first piece's), colours (every one in use), mixed: bool}]. `only_slot` ""
## lists the whole figure; else only that piece's areas.
static func areas_of(pack: Dictionary, recipe: Dictionary, keys: Array, only_slot := "") -> Array:
	var order: Array = pack.get("areas", []).map(func(a): return str(a[0]) if a is Array else str(a))
	var found := {}
	for k in keys:
		var slot := str(k[0])
		var area := str(k[1])
		if area == "" or (only_slot != "" and slot != only_slot):
			continue
		var hex := "#" + key_colour(pack, recipe, k).to_html(false)
		if not found.has(area):
			found[area] = {"area": area, "name": area_name(pack, area), "slots": [], "colour": hex, "colours": [hex], "mixed": false}
		if not (found[area].slots as Array).has(slot):
			found[area].slots.append(slot)
		if not (found[area].colours as Array).has(hex):
			found[area].colours.append(hex)
			found[area].mixed = true
	var out := []
	for a in order:
		if found.has(a):
			out.append(found[a])
	for a in found:
		if not order.has(a):
			out.append(found[a])
	return out


## The pieces the figure wears, for the "Colour on" choice: [[slot, shown name]] (body first).
static func pieces_of(pack: Dictionary, recipe: Dictionary, keys: Array) -> Array:
	var slots := []
	for k in keys:
		if str(k[1]) != "" and not slots.has(str(k[0])):
			slots.append(str(k[0]))
	var out := []
	if slots.has("body"):
		out.append(["body", "Body"])
	for s in MiniParts.SLOTS:
		if slots.has(s[0]):
			var id := str(recipe.get("parts", {}).get(s[0], ""))
			out.append([s[0], "%s: %s" % [s[1], str(pack.get("parts", {}).get(id, {}).get("name", id))]])
	for s in slots:
		if s != "body" and not out.any(func(o): return o[0] == s):
			out.append([s, MiniParts.slot_name(s)])
	return out


## The colour a key ([slot, area, part colours]) gets under a recipe: MiniAssembler.colour_for, unchanged.
static func key_colour(pack: Dictionary, recipe: Dictionary, k: Array) -> Color:
	var pd = k[2] if k.size() > 2 else {}
	return MiniAssembler.colour_for(str(k[1]), str(k[0]), recipe.get("colours", {}), pd if pd is Dictionary else {},
		pack.get("region_defaults", {}), Color(str(pack.get("resin", "#6b6b6e"))), str(recipe.get("paint", "resin")) == "defaults")


# ---------------------------------------------------------------- changes to a recipe (each returns nothing; the recipe is edited)

## One area, on the whole figure: every piece's own setting for it goes too.
static func set_area(recipe: Dictionary, area: String, hex: String, slot := "") -> void:
	var c: Dictionary = recipe.get("colours", {})
	if slot != "":
		c[slot + ":" + area] = hex
	else:
		clear_area(recipe, area)
		c = recipe.get("colours", {})
		c[area] = hex
	recipe["colours"] = c


## Back to the colour under the recipe (the part's own, or resin) for one area; `slot` = that piece only.
static func clear_area(recipe: Dictionary, area: String, slot := "") -> void:
	var c: Dictionary = recipe.get("colours", {})
	for key in c.keys():
		if (slot == "" and (key == area or str(key).ends_with(":" + area))) or (slot != "" and key == slot + ":" + area):
			c.erase(key)
	recipe["colours"] = c


static func apply_set(recipe: Dictionary, colours: Dictionary) -> void:
	for a in colours:
		set_area(recipe, a, str(colours[a]))


## Tasteful random colours: a main cloth, a second one that is not the same, a neutral third,
## leather, metal and wood from their own swatches. Skin, hair, fur and eyes are left alone.
static func random_colours(rng: RandomNumberGenerator) -> Dictionary:
	var main: Array = CLOTH.slice(0, 16)            # the coloured cloths (not the neutrals)
	var a := rng.randi() % main.size()
	var b := (a + 3 + rng.randi() % (main.size() - 6)) % main.size()     # never the same or a near one
	return {"cloth1": main[a][1], "cloth2": main[b][1], "cloth3": NEUTRAL[rng.randi() % NEUTRAL.size()],
		"leather": LEATHER[rng.randi() % 8][1], "metal": METAL[rng.randi() % METAL.size()][1],
		"metal2": METAL[rng.randi() % 4][1], "wood": WOOD[rng.randi() % 7][1]}


# ---------------------------------------------------------------- the preview, recoloured live

## The preview's meshes recoloured for `recipe` without a new bake, using the map the live bake made
## (MiniAssembler.bake_recipe(..., live = true): stats.paint). The colour of each vertex is worked out
## the way the bake does it: area colour x shading, stored linear. False if the model does not match
## the map (then the caller bakes again).
static func recolour(model: Node, paint: Dictionary, pack: Dictionary, recipe: Dictionary) -> bool:
	var mi := figure_mesh(model, paint)
	if mi == null:
		return false
	var keys: Array = paint.keys
	var cols := []
	for k in keys:
		cols.append(key_colour(pack, recipe, k))
	var old := mi.mesh as ArrayMesh
	var mesh := ArrayMesh.new()
	for s in old.get_surface_count():
		var arr := old.surface_get_arrays(s)
		var pm: Dictionary = paint.surfaces[s]
		var kk: PackedInt32Array = pm.k
		var ss = pm.s
		var c := PackedColorArray()
		c.resize(kk.size())
		for i in kk.size():
			var base: Color = cols[kk[i]]
			var f: float = ss[i] if i < ss.size() else 1.0
			c[i] = Color(base.r * f, base.g * f, base.b * f, 1.0).srgb_to_linear()
		arr[Mesh.ARRAY_COLOR] = c
		var flags := old.surface_get_format(s) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, flags)
		mesh.surface_set_material(s, old.surface_get_material(s))
		mesh.surface_set_name(s, old.surface_get_name(s))
	mi.mesh = mesh
	return true


## The baked figure's mesh in a model, if its surfaces are the ones in the map (same vertex count and
## places, checked on a sample), else null.
static func figure_mesh(model: Node, paint: Dictionary) -> MeshInstance3D:
	if model == null or paint.is_empty():
		return null
	for n in model.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.has_meta("pick") or mi.mesh == null or mi.mesh.get_surface_count() != (paint.surfaces as Array).size():
			continue
		var ok := true
		for s in mi.mesh.get_surface_count():
			var v: PackedVector3Array = mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			var want: PackedVector3Array = paint.surfaces[s].v
			if v.size() != want.size():
				ok = false
				break
			for i in range(0, v.size(), maxi(1, v.size() / 50)):
				if not v[i].is_equal_approx(want[i]) and v[i].distance_to(want[i]) > 0.0005:
					ok = false
					break
		if ok:
			return mi
	return null


## A copy of the figure's mesh with each colour key in its own flat colour (for clicking the figure):
## key i is the colour (i + 1) in base 6, one digit per channel, stored linear so it reads back exact.
static func key_mesh(src: ArrayMesh, paint: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for s in src.get_surface_count():
		var arr := src.surface_get_arrays(s)
		var kk: PackedInt32Array = paint.surfaces[s].k
		var c := PackedColorArray()
		c.resize(kk.size())
		for i in kk.size():
			var n := kk[i] + 1
			c[i] = Color8((n % 6) * 51, (n / 6 % 6) * 51, (n / 36 % 6) * 51).srgb_to_linear()
		arr[Mesh.ARRAY_COLOR] = c
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, src.surface_get_format(s) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
	return mesh


## The key a pixel of that copy shows (-1 for none: the background, or an edge between two keys).
static func key_of_pixel(c: Color) -> int:
	if c.a < 0.9:
		return -1
	var d := [c.r * 5.0, c.g * 5.0, c.b * 5.0]
	for x in d:
		if absf(x - roundf(x)) > 0.25:
			return -1
	return int(roundf(d[0])) + int(roundf(d[1])) * 6 + int(roundf(d[2])) * 36 - 1


## The colours a set shows on its button: main cloth, second cloth, leather, metal.
static func set_dots(colours: Dictionary) -> Array:
	var out := []
	for a in ["cloth1", "cloth2", "leather", "metal"]:
		if colours.has(a):
			out.append(str(colours[a]))
	return out
