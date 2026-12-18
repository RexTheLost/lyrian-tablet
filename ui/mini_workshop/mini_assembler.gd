class_name MiniAssembler
extends RefCounted
## PROOF ONLY (private prototype, not the author's code). Builds a mini from a parts pack:
##   load_pack(dir)                 -> the manifest (pack.json) as a Dictionary
##   assemble(pack, dir, recipe)    -> Node3D with the chosen parts in place and coloured (for a preview)
##   bake(model)                    -> .glb bytes: one mesh, one material, colours as vertex colours
## A recipe: {"body": "std_m", "parts": {slot: part id}, "colours": {area or "slot:area": "#rrggbb"},
##            "paint": "resin" (all grey but the eyes; the default) or "defaults" (each part's own colours)}
## `dir` is "res://assets/mini_parts" (bundled: imported scenes, read with load()) or a loose folder
## on disk (read at run time with GLTFDocument, the way UserMinis reads a loose .glb).

static var notes: Array = []       # what the clash rules did, for the builder to show


static func load_pack(dir: String) -> Dictionary:
	var j = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("pack.json")))
	return j if j is Dictionary else {}


## One part file as a scene. `how` says which way it was read ("load" or "gltf"), for the proof report.
static func part_scene(dir: String, rel: String, how := [""]) -> Node3D:
	var p := dir.path_join(rel)
	if p.begins_with("res://") and ResourceLoader.exists(p):
		var ps := load(p) as PackedScene
		if ps:
			how[0] = "load"
			return ps.instantiate() as Node3D
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_file(p, st) != OK:
		return null
	how[0] = "gltf"
	return doc.generate_scene(st) as Node3D


static func _file_of(entry: Dictionary, body: String) -> String:
	var f = entry.get("file", "")
	if f is Dictionary:
		return str(f.get(body, f.get("*", "")))
	return str(f)


## PRIVATE BUILD 2026-12-17 (hat fitting; Claude Opus). Head gear with "fit_hair" has a copy fitted to each hair:
## the one for the hair worn (or, with no hair part, the hair-cut head, else no hair at all). `kind` is "file" (by
## the standard body) or "skinned" (by the body). "" = use the plain file (it fits the widest hair). A hair add-on
## named in "fit_hair_pass" (a tail only) is looked past, to the head under it.
static func fitted_file(e: Dictionary, parts: Dictionary, kind: String, id: String) -> String:
	var fh = e.get("fit_hair")
	if not (fh is Dictionary):
		return ""
	var keys := []
	var hair := str(parts.get("hair", ""))
	if hair != "" and not (e.get("fit_hair_pass", []) as Array).has(hair):
		keys.append(hair)
	else:
		var head := str(parts.get("head", ""))
		if head != "" and (fh as Dictionary).has(head):
			keys.append(head)
		else:
			keys.append("bald")
	var m = (fh as Dictionary).get(keys[0], {})
	if m is Dictionary and (m as Dictionary).get(kind) is Dictionary:
		return str(((m as Dictionary)[kind] as Dictionary).get(id, ""))
	return ""


## PRIVATE BUILD 2026-12-17 (hat fitting; Claude Opus). False when part `id` cannot be worn with the parts in
## `parts` (slot -> id): one of them names the other in its "clash" list (by part id). The builder does not offer
## such a part; resolve() leaves one of the two off.
static func allowed_with(pack: Dictionary, id: String, parts: Dictionary) -> bool:
	var e: Dictionary = pack.get("parts", {}).get(id, {})
	var mine: Array = e.get("clash", [])
	var slot := str(e.get("slot", ""))
	for s in parts:
		var other := str(parts[s])
		if str(s) == slot or other == id:
			continue
		if mine.has(other) or (pack.get("parts", {}).get(other, {}).get("clash", []) as Array).has(id):
			return false
	return true


## The body whose part files this body wears: itself, or (a long body) the standard body its upper is.
static func wear_body(pack: Dictionary, body_id: String) -> String:
	return str(pack.get("bodies", {}).get(body_id, {}).get("wears", body_id))


## Can this part go on this body? A long body wears the standard body's parts; a body without legs
## ("outfit_kinds": ["upper"]) takes only outfits cut under the waist ("kind": "upper").
static func fits(pack: Dictionary, e: Dictionary, body_id: String) -> bool:
	if e.is_empty():
		return false
	var b: Dictionary = pack.get("bodies", {}).get(body_id, {})
	if str(e.get("slot", "")) == "outfit" and not (b.get("outfit_kinds", ["full"]) as Array).has(str(e.get("kind", "full"))):
		return false
	if (b.get("no_slots", []) as Array).has(str(e.get("slot", ""))) and not str(e.get("tags", "")).split(" ", false).has("long-body-ok"):
		return false               # (a full cloak hangs through a horse body: only a short cut is legal)
	if (e.get("not_on", []) as Array).has(body_id):
		return false               # (a part that fits the borrowed body's shape but not this one: a raised hood on the spider)
	var f: Array = e.get("fits", [])
	return f.has("*") or f.has(body_id) or f.has(wear_body(pack, body_id))


## How tall the bare body is (top of its head), in the mini's own units: 1.0 for a standard body.
static func body_height(pack: Dictionary, body_id: String) -> float:
	var p = pack.get("bodies", {}).get(body_id, {}).get("attach", {}).get("head_top")
	return snappedf(point_frame(p).origin.y, 0.001) if p != null else 1.0


static func _vec(a, fallback := Vector3.ZERO) -> Vector3:
	if a is Array and a.size() == 3:
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return fallback


## An attach point as a frame: where it is and which way it faces. A point is either [x, y, z]
## (position only, upright, facing front) or {"at": [x, y, z], "up": [x, y, z], "fwd": [x, y, z]}.
static func point_frame(p) -> Transform3D:
	if p is Array:
		return Transform3D(Basis.IDENTITY, _vec(p))
	if not (p is Dictionary):
		return Transform3D.IDENTITY
	var up := _vec(p.get("up"), Vector3.UP).normalized()
	var fwd := _vec(p.get("fwd"), Vector3.BACK)        # +Z is the front of a mini
	fwd = (fwd - up * fwd.dot(up))
	if fwd.length() < 0.001:
		fwd = up.cross(Vector3.RIGHT)
	fwd = fwd.normalized()
	return Transform3D(Basis(up.cross(fwd).normalized(), up, fwd), _vec(p.get("at")))


## The simple clash rules of the proof: a part that names a slot or a tag in "clash" loses to it
## (it is dropped, with a note). The real builder switches to a variant instead when one exists.
## `keep_slot` = the slot the player just changed: in a clash that one stays and the other goes.
static func resolve(pack: Dictionary, recipe: Dictionary, keep_slot := "") -> Dictionary:
	notes.clear()
	var parts: Dictionary = (recipe.get("parts", {}) as Dictionary).duplicate()
	var tags := {}
	for slot in parts:
		for t in str(pack.parts.get(parts[slot], {}).get("tags", "")).split(" ", false):
			tags[t] = slot
	for slot in parts.keys():
		if not parts.has(slot):
			continue           # already taken off by an earlier clash
		var e: Dictionary = pack.parts.get(parts[slot], {})
		for c in e.get("clash", []):
			var other := ""
			if parts.has(str(c)) and str(c) != slot:
				other = str(c)
			elif tags.has(str(c)) and tags[str(c)] != slot and parts.has(tags[str(c)]):
				other = str(tags[str(c)])
			else:
				# PRIVATE BUILD 2026-12-17 (hat fitting; Claude Opus): a clash can name a part (a hat that cannot fit
				# over these ears)
				for o in parts:
					if o != slot and str(parts[o]) == str(c):
						other = str(o)
			if other != "":
				var lose: String = other if slot == keep_slot else slot
				var win: String = slot if slot == keep_slot else other
				notes.append("%s does not go with %s: %s left off." % [pack.parts.get(parts[lose], {}).get("name", lose), pack.parts.get(parts[win], {}).get("name", win), pack.parts.get(parts[lose], {}).get("name", lose)])
				parts.erase(lose)
				break
	# closed head gear covers ears and horns: they are left off under it (open gear keeps them)
	for slot in parts.keys():
		if not parts.has(slot):
			continue
		# "covers" names slots; "hides_areas" names areas of the head (top_ears, side_ears, horns,
		# antennae): a part that says which area it sits on is left off when that area is taken
		var top_part: Dictionary = pack.parts.get(parts[slot], {})
		for c in top_part.get("covers", []):
			if parts.has(str(c)) and str(c) != slot:
				notes.append("%s is hidden under %s." % [pack.parts.get(parts[str(c)], {}).get("name", c), top_part.get("name", slot)])
				parts.erase(str(c))
		# PRIVATE BUILD 2026-12-17 (hat fitting; Claude Opus): "covers_parts" {part id: shorter part id or ""} names
		# single parts (a hair too long or too full for this helmet): it is worn as the shorter part named, or left
		# off ("" or one that does not fit this body). The helmet always stays: a character who equips one wears it.
		# Only the mini made changes; the recipe keeps the hair (off with the helmet, the hair is back).
		var cp = top_part.get("covers_parts", {})
		if cp is Dictionary:
			for other in parts.keys():
				if other == slot or not (cp as Dictionary).has(str(parts[other])):
					continue
				var was := str(parts[other])
				var short := str(cp[was])
				var se: Dictionary = pack.parts.get(short, {})
				if short != "" and str(se.get("slot", "")) == str(other) and fits(pack, se, str(recipe.get("body", ""))):
					parts[other] = short
					notes.append("%s is worn as %s under %s." % [pack.parts.get(was, {}).get("name", was), se.get("name", short), top_part.get("name", slot)])
				else:
					parts.erase(other)
					notes.append("%s is tucked under %s." % [pack.parts.get(was, {}).get("name", was), top_part.get("name", slot)])
		var areas: Array = top_part.get("hides_areas", [])
		if not areas.is_empty():
			for other in parts.keys():
				if other != slot and areas.has(str(pack.parts.get(parts[other], {}).get("area", ""))):
					notes.append("%s does not fit under %s." % [pack.parts.get(parts[other], {}).get("name", other), top_part.get("name", slot)])
					parts.erase(other)
	var body_id := str(recipe.get("body", ""))
	var defaults: Array = pack.get("bodies", {}).get(body_id, {}).get("default_parts", [])
	for fallback in defaults:
		var entry: Dictionary = pack.parts.get(fallback, {})
		var slot := str(entry.get("slot", ""))
		var picked: Dictionary = pack.parts.get(parts.get(slot, ""), {})
		if slot != "" and fits(pack, entry, body_id):
			if picked.get("slot", "") != slot or not fits(pack, picked, body_id):
				parts[slot] = fallback
	if not defaults.is_empty():
		# Restoring a default after an edit must reproduce the same surface order and library ID.
		parts.sort()
	var out := recipe.duplicate()
	out["parts"] = parts
	return out


## A garment can cover an extra body piece on a particular anatomy.
static func _add_hidden_pieces(hidden: Dictionary, part: Dictionary, body_id: String) -> void:
	for piece in part.get("hides", []):
		hidden[str(piece)] = true
	var by_body = part.get("hides_on")
	if by_body is Dictionary:
		var extra = by_body.get(body_id)
		if extra is Array:
			for piece in extra:
				hidden[str(piece)] = true


static func assemble(pack: Dictionary, dir: String, recipe_in: Dictionary, how := [""], keep_slot := "") -> Node3D:
	var recipe := resolve(pack, recipe_in, keep_slot)
	var body_id := str(recipe.get("body", ""))
	var body: Dictionary = pack.get("bodies", {}).get(body_id, {})
	if body.is_empty():
		return null
	var wid := wear_body(pack, body_id)          # whose part files are used
	var lift := _vec(body.get("upper_offset"))   # a long body: its upper half sits this much higher
	var root := Node3D.new()
	root.name = "BuiltMini"
	var bnode := part_scene(dir, str(body.file), how)
	if bnode == null:
		root.free()
		return null
	bnode.name = "body"
	tag_part(bnode, "body", body.get("default_colours"))
	root.add_child(bnode)
	# body pieces covered by a chosen part are taken out
	var hidden := {}
	var parts: Dictionary = (recipe.get("parts", {}) as Dictionary).duplicate()
	# a part that does not fit this body is left off before it can hide anything
	for slot in parts.keys():
		if not fits(pack, pack.parts.get(parts[slot], {}), body_id):
			notes.append("%s does not fit this body." % parts[slot])
			parts.erase(slot)
	for slot in parts:
		_add_hidden_pieces(hidden, pack.parts.get(parts[slot], {}), body_id)
	# a held item that needs a certain hand: that hand is swapped in for the body's open hand
	var hand_of := {}
	for slot in parts:
		var need := str(pack.parts.get(parts[slot], {}).get("needs_hand", ""))
		if need == "" or not (slot in ["hand_r", "hand_l"]):
			continue
		var hid := hand_for(pack, wid, str(slot), need)
		if hid == "":
			notes.append("No %s hand for this body: %s is held in the open hand." % [need, pack.parts[parts[slot]].get("name", parts[slot])])
			continue
		hand_of[slot] = hid
		hidden[str(pack.parts[hid].get("replaces", slot))] = true
	# clothing-ranged2 (2026-12-13): the bulky and beast bodies' hand pieces carry no finger weights, so their open hand cannot close.
	# With a two-hand weapon (shoulder gun, heavy blade, pole) or a bow in ONE hand, the other hand (on the fore-end, the hilt or the
	# string) is swapped for that body's grip hand too, so it closes on the weapon instead of lying flat.
	var support := {}
	if wid in RIGID_HANDS:
		for slot in ["hand_r", "hand_l"]:
			var other := "hand_l" if slot == "hand_r" else "hand_r"
			if not hand_of.has(slot) or parts.has(other):
				continue
			var item := str(parts[slot]).get_file()
			if not (item in SHOULDER_GUNS or item in TWO_HAND_BLADES or item in STAFF_LIKE or item in BOWS):
				continue
			var hid2 := hand_for(pack, wid, other, "grip")
			if hid2 != "":
				support[other] = hid2
				hidden[str(pack.parts[hid2].get("replaces", other))] = true
	for mi in _meshes(bnode):
		if hidden.has(str(mi.name)):
			mi.get_parent().remove_child(mi)
			mi.free()
	# attach points: the body's, overridden by a chosen part that brings its own (a swap head)
	var points: Dictionary = (body.get("attach", {}) as Dictionary).duplicate()
	for slot in parts:
		var ap = pack.parts.get(parts[slot], {}).get("attach_points")
		if ap is Dictionary:
			points.merge(ap, true)
	# each part at its attach point ("body" = already in the body's own frame; "hand" = the hand
	# slot it was put in)
	for slot in parts:
		var e: Dictionary = pack.parts.get(parts[slot], {})
		if not fits(pack, e, body_id):
			notes.append("%s does not fit this body." % parts[slot])
			continue
		var rel := _file_of(e, wid)
		# a one-sided item (axe head, gun butt, bow) has a mirrored still for the left hand (equip-on-mini prototype)
		if slot == "hand_l" and e.has("file_l"):
			var fl := _file_of({"file": e.file_l}, wid)
			if fl != "":
				rel = fl
		# a cloak or cape has a wider cut for wearing over an outfit
		if parts.has("outfit") and slot != "outfit" and e.get("wide") is Dictionary and e.wide.has(wid):
			rel = str(e.wide[wid])
		# ears and the like have a cut for a head with no hair
		if e.get("bald") is Dictionary and e.bald.has(wid) and not parts.has("hair"):      # also with a short-hair replacement head
			rel = str(e.bald[wid])
		var fitted := fitted_file(e, parts, "file", wid)      # PRIVATE BUILD 2026-12-17 (hat fitting; Claude Opus)
		if fitted != "":
			rel = fitted
		var n := part_scene(dir, rel, how)
		if n == null:
			notes.append("%s could not be read." % parts[slot])
			continue
		n.name = str(slot)
		var at := str(e.get("attach", "body"))
		if at == "hand":
			at = str(slot)
		var frame := Transform3D(Basis.IDENTITY, lift)     # a part in the body's own frame rides the upper half
		if hand_of.has(slot):
			# the swapped-in hand (already in the body's frame), then the item on that hand's own grip point
			var he: Dictionary = pack.parts[hand_of[slot]]
			var hn := part_scene(dir, _file_of(he, wid), how)
			if hn:
				hn.name = "grip_" + str(slot)
				tag_part(hn, "body", body.get("default_colours"))       # (a hand is the body's own skin)
				hn.position = lift
				root.add_child(hn)
			var gp = (he.get("points", {}) as Dictionary).get(wid, {}).get("grip")
			frame = point_frame(gp) if gp != null else point_frame(points.get(at))
			if gp != null:
				frame.origin += lift          # the hand's own point is in the standard body's frame
		elif at != "body":
			frame = point_frame(points.get(at))
		# the part's own origin is its anchor: +Y lies along the point's "up", +Z along its "fwd"
		var local := Transform3D(Basis(Vector3.UP, deg_to_rad(float(e.get("rot", 0.0)))).scaled(Vector3.ONE * float(e.get("scale", 1.0))), _vec(e.get("offset")))
		n.transform = frame * local
		tag_part(n, str(slot), e.get("default_colours"), body.get("default_colours"))
		root.add_child(n)
	for slot in support:
		var hn2 := part_scene(dir, _file_of(pack.parts[support[slot]], wid), how)
		if hn2:
			hn2.name = "grip_" + str(slot)
			tag_part(hn2, "body", body.get("default_colours"))
			hn2.position = lift
			root.add_child(hn2)
	paint(root, recipe.get("colours", {}), Color(str(pack.get("resin", "#6b6b6e"))), pack.get("region_defaults", {}), str(recipe.get("paint", "resin")) == "defaults")
	return root


## The hand piece of this body that holds things the way an item needs ("grip"), for a hand slot
## ("hand_r" / "hand_l"); "" if the pack has none.
static func hand_for(pack: Dictionary, body_id: String, slot: String, need: String) -> String:
	for id in pack.parts:
		var e: Dictionary = pack.parts[id]
		if str(e.get("slot", "")) == "hand_shape" and str(e.get("replaces", "")) == slot and (e.get("fits", []) as Array).has(body_id) and str(e.get("tags", "")).split(" ", false).has(need):
			return str(id)
	return ""


static func _meshes(top: Node) -> Array:
	var out := []
	var stack: Array = [top]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		if n is MeshInstance3D and (n as MeshInstance3D).mesh:
			out.append(n)
	return out


## The region of a surface, from its material's name: "rg_cloth1" -> "cloth1" ("" if it has none).
static func region_of(mi: MeshInstance3D, surface: int) -> String:
	var m := mi.mesh.surface_get_material(surface)
	var nm := str(m.resource_name) if m else ""
	return nm.trim_prefix("rg_").get_slice(".", 0) if nm.begins_with("rg_") else ""


## Says which slot a loaded part fills and which colours the part itself suggests for its areas.
## `under`: the body's own colours, used for areas the part says nothing about (the skin and eyes
## of an outfit's swap head, the skin of a grip hand).
static func tag_part(n: Node, slot: String, part_defaults, under = null) -> void:
	var d: Dictionary = (under as Dictionary).duplicate() if under is Dictionary else {}
	if part_defaults is Dictionary:
		d.merge(part_defaults, true)
	for mi in _meshes(n):
		mi.set_meta("slot", slot)
		mi.set_meta("defaults", d)


## The colour of one area of one part. First hit wins:
##   1. the recipe, for this slot only     colours["cloak:cloth1"]
##   2. the recipe, for the area anywhere  colours["cloth1"]
##   3. the part's own default_colours     (only when the recipe says "paint": "defaults")
##   4. the pack's region_defaults         (eyes: they read even on an all-grey mini)
##   5. the resin colour
static func colour_for(area: String, slot: String, colours: Dictionary, part_defaults: Dictionary, defaults: Dictionary, resin: Color, use_part := false) -> Color:
	for key in [slot + ":" + area, area]:
		if colours.has(key) and Color.html_is_valid(str(colours[key])):
			return Color(str(colours[key]))
	if use_part and part_defaults.has(area) and Color.html_is_valid(str(part_defaults[area])):
		return Color(str(part_defaults[area]))
	if defaults.has(area):
		return Color(str(defaults[area]))
	return resin


## Colours every surface by its area (each mini gets its own materials: the part files are shared).
## `defaults`: areas that have their own colour even on an all-grey mini (eyes), unless the recipe sets one.
## `use_part`: also use each part's own default colours (the recipe's "paint": "defaults").
static func paint(root: Node3D, colours: Dictionary, resin: Color, defaults := {}, use_part := false) -> void:
	for mi in _meshes(root):
		var slot := str(mi.get_meta("slot", ""))
		var pd: Dictionary = mi.get_meta("defaults", {})
		for s in (mi as MeshInstance3D).mesh.get_surface_count():
			var rg := region_of(mi, s)
			var mat := StandardMaterial3D.new()
			mat.roughness = 0.7
			mat.albedo_color = colour_for(rg, slot, colours, pd, defaults, resin, use_part)
			mat.set_meta("region", rg)
			(mi as MeshInstance3D).set_surface_override_material(s, mat)


## What a Colour tab would list for a recipe, from the pack alone (no files read): one entry for each
## area of each chosen part: {slot, part, area, colour "#rrggbb", from: "recipe" | "part" | "pack" | "resin"}.
static func colour_areas(pack: Dictionary, recipe_in: Dictionary) -> Array:
	var recipe := resolve(pack, recipe_in)
	var colours: Dictionary = recipe.get("colours", {})
	var use_part := str(recipe.get("paint", "resin")) == "defaults"
	var defaults: Dictionary = pack.get("region_defaults", {})
	var resin := Color(str(pack.get("resin", "#6b6b6e")))
	var out := []
	var rows := [["body", str(recipe.get("body", "")), pack.get("bodies", {}).get(str(recipe.get("body", "")), {})]]
	for slot in recipe.get("parts", {}):
		rows.append([str(slot), str(recipe.parts[slot]), pack.get("parts", {}).get(recipe.parts[slot], {})])
	for r in rows:
		var e: Dictionary = r[2]
		var pd: Dictionary = (rows[0][2].get("default_colours", {}) as Dictionary).duplicate() if rows[0][2].get("default_colours") is Dictionary else {}
		if e.get("default_colours") is Dictionary:
			pd.merge(e.default_colours, true)
		for area in e.get("regions", []):
			var a := str(area)
			var from := "resin"
			if (colours.has(str(r[0]) + ":" + a) and Color.html_is_valid(str(colours[str(r[0]) + ":" + a]))) or (colours.has(a) and Color.html_is_valid(str(colours[a]))):
				from = "recipe"
			elif use_part and pd.has(a) and Color.html_is_valid(str(pd[a])):
				from = "part"
			elif defaults.has(a):
				from = "pack"
			out.append({"slot": r[0], "part": r[1], "area": a, "from": from, "colour": "#" + colour_for(a, str(r[0]), colours, pd, defaults, resin, use_part).to_html(false)})
	return out


## The workshop's live recolouring: which colour each baked vertex was painted from. A key is
## [slot, area, the part's own colours], exactly what colour_for() is asked with.
static func _paint_key(keys: Dictionary, mi: MeshInstance3D, s: int) -> int:
	var mat := mi.get_surface_override_material(s)
	var id := JSON.stringify([str(mi.get_meta("slot", "")), str(mat.get_meta("region", "")) if mat else "", mi.get_meta("defaults", {})])
	if not keys.has(id):
		keys[id] = keys.size()
	return keys[id]


static func _paint_keys(keys: Dictionary) -> Array:
	return keys.keys().map(func(id): return JSON.parse_string(id))


## Everything in `root` as one mesh with one material; each surface's colour goes into its vertices.
## Returns .glb bytes (empty on failure). stats gets {tris, surfaces, parts}.
## `shade` > 0 also bakes soft shadow into the colours (creases, under the chin, between arm and
## body go darker; the figure is a little darker towards the feet), so a one-colour resin mini still
## shows its shape from the table's high camera. 1.0 = the normal strength.
## Triangle budget of a baked mini: over TARGET the bake thins the mesh (every part by the same share, never the
## head, the hands or held items), HARD is the most a recipe may weigh before thinning.
const TARGET_TRIS := 16000
const HARD_TRIS := 20000
static var target_tris := TARGET_TRIS      # (tests change these to compare)
static var hard_tris := HARD_TRIS
## Never thinned: the body's own skin (head, hands) and the hair round the face.
const NO_CUT := ["body", "head", "hand", "hand_r", "hand_l", "grip_hand_r", "grip_hand_l", "hair"]
const REDUCE_FLOOR := 0.35         # no part is thinned below this share of its own triangles


## Over the target, every part that may be thinned gives up the SAME share of its triangles
## (outfit, cloak, wings, tail, back gear alike), so no one part goes rough while another stays fine.
static func _cut_plan(by_group: Dictionary, total: int, target: int, cut_to: Dictionary) -> void:
	if target <= 0 or total <= target:
		return
	var can := 0
	for g in by_group:
		if not NO_CUT.has(g):
			for e in by_group[g]:
				can += e[1]
	if can <= 0:
		return
	var keep := clampf(1.0 - float(total - target) / can, REDUCE_FLOOR, 1.0)
	for g in by_group:
		if not NO_CUT.has(g):
			for e in by_group[g]:
				cut_to[e[0]] = keep



## Fewer triangles for one surface: returns the new index list (the vertices stay as they are).
static func _thin(arr: Array, want_tris: int) -> PackedInt32Array:
	var st := SurfaceTool.new()
	st.create_from_arrays(arr)
	var out := st.generate_lod(1.0, maxi(want_tris, 1) * 3)      # 1.0 = any error allowed: the count decides
	return out


static func bake(root: Node3D, stats := {}, shade := 0.0, target := 0) -> PackedByteArray:
	# over the target: decide how many triangles each thinnable part gives up
	var cut_to := {}               # MeshInstance3D -> share of its triangles to keep
	var total := 0
	var by_group := {}
	for mi_ in _meshes(root):
		var top: Node = mi_
		while top.get_parent() != root and top.get_parent() != null:
			top = top.get_parent()
		var t := 0
		for s in (mi_ as MeshInstance3D).mesh.get_surface_count():
			var a := (mi_ as MeshInstance3D).mesh.surface_get_arrays(s)
			t += ((a[Mesh.ARRAY_INDEX] as PackedInt32Array).size() if a[Mesh.ARRAY_INDEX] != null else (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
		total += t
		if not by_group.has(str(top.name)):
			by_group[str(top.name)] = []
		by_group[str(top.name)].append([mi_, t])
	stats["tris_before"] = total
	stats["over_hard"] = total > hard_tris
	_cut_plan(by_group, total, target, cut_to)
	var thinned := {}
	var all_v := PackedVector3Array()
	var all_n := PackedVector3Array()
	var all_c := PackedColorArray()
	var all_i := PackedInt32Array()
	var surfaces := 0
	var want_pm := bool(stats.get("want_paint", false))     # the workshop's preview: remember what each vertex is, to recolour it live
	var pkeys := {}
	var all_k := PackedInt32Array()
	for mi_ in _meshes(root):
		var mi := mi_ as MeshInstance3D
		var xf := Transform3D()
		var cur: Node = mi
		while cur != null and cur != root:
			if cur is Node3D:
				xf = (cur as Node3D).transform * xf
			cur = cur.get_parent()
		var nb := xf.basis.inverse().transposed()
		for s in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			if verts.is_empty():
				continue
			var normals = arr[Mesh.ARRAY_NORMAL]
			var idx = arr[Mesh.ARRAY_INDEX]
			if cut_to.has(mi) and idx != null:
				var was: int = (idx as PackedInt32Array).size() / 3
				var fewer := _thin(arr, int(was * float(cut_to[mi])))
				if not fewer.is_empty() and fewer.size() < (idx as PackedInt32Array).size():
					idx = fewer
				var top2: Node = mi
				while top2.get_parent() != root:
					top2 = top2.get_parent()
				thinned[str(top2.name)] = int(thinned.get(str(top2.name), 0)) + was - (idx as PackedInt32Array).size() / 3
			var om := mi.get_surface_override_material(s) as BaseMaterial3D
			var col := om.albedo_color if om else Color(0.42, 0.42, 0.43)
			var pk := _paint_key(pkeys, mi, s) if want_pm else 0
			var has_n: bool = normals != null and (normals as PackedVector3Array).size() == verts.size()
			var count := all_v.size()
			if idx != null and not (idx as PackedInt32Array).is_empty():
				# only the vertices still in use are kept
				var remap := {}
				for k in idx:
					if not remap.has(k):
						remap[k] = all_v.size()
						if want_pm:
							all_k.append(pk)
						all_c.append(col)
						all_n.append((nb * normals[k]).normalized() if has_n else Vector3.UP)
						all_v.append(xf * verts[k])
					all_i.append(remap[k])
				surfaces += 1
				continue
			for i in verts.size():
				if want_pm:
					all_k.append(pk)
				all_c.append(col)
				all_n.append((nb * normals[i]).normalized() if has_n else Vector3.UP)
				all_v.append(xf * verts[i])
			if false:
				pass
			else:
				for k in verts.size():
					all_i.append(count + k)
			surfaces += 1
	if all_v.is_empty():
		return PackedByteArray()
	var ks := _shade(all_v, all_n, all_c, all_i, shade) if shade > 0.0 else PackedFloat64Array()
	if want_pm:
		stats["paint"] = {"keys": _paint_keys(pkeys), "surfaces": [{"k": all_k, "s": ks, "v": all_v}]}
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in all_v.size():
		st.set_color(all_c[i].srgb_to_linear())      # glTF COLOR_0 is linear; his loader shows it as linear
		st.set_normal(all_n[i])
		st.add_vertex(all_v[i])
	for k in all_i:
		st.add_index(k)
	var mesh := st.commit()
	var mat := StandardMaterial3D.new()
	mat.resource_name = "built_mini"
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.7
	mesh.surface_set_material(0, mat)
	var holder := Node3D.new()
	holder.name = "Mini"
	var out := MeshInstance3D.new()
	out.name = "mini"
	out.mesh = mesh
	holder.add_child(out)
	out.owner = holder
	stats["tris"] = all_i.size() / 3
	stats["thinned"] = thinned
	stats["surfaces"] = surfaces
	stats["verts"] = all_v.size()
	var bytes := PictureMini.scene_to_glb(holder)      # the author's own exporter
	holder.free()
	return bytes


## The skinned bake (rig route b). `src` holds ONE skeleton with his bone names and any number of
## skinned surfaces (body pieces and parts, all bound in the same pose). Out comes a mini like his
## own rigged ones: his template scene (res://assets/rig/person.glb) with its bones moved to ours,
## one merged skinned mesh with colour x shading in the vertex colours, and his six clips inside.
## Nothing in his code changes: TokenMini finds the clips by their names.
## Tuning switches for the skinned bake (tests flip them to compare).
static var relax_arms_deg := 12.0      # only arms with an empty hand (see bake_skinned)
static var weld := true
## the held items' own surfaces in a baked mini (by material name, which the glb keeps)
const HELD_TAG := {"hand_r": 1, "hand_l": 2}
const HELD_MAT := ["built_mini", "built_mini_held_r", "built_mini_held_l"]
## bumped when a baked mini changes shape inside (2: held items in their own surfaces)
const BAKE_FORMAT := 3          # 3 (throws round 2026-12-11): the throw roles (attack_throw by technique, throw_lob, throw_under)

const RIG_TEMPLATE := "res://assets/rig/person.glb"
## Our own moves: a library of clip files (one per body shape) with a moves.json that says which
## file serves which body. Looked for in the parts pack (<pack>/moves/), then beside his person.glb.
## `moves_dir` lets a test name a folder ("-" = behave as if there were none).
static var moves_dir := ""
const TWO_HAND_BLADES := ["sword_heavy", "sword_long", "katana", "great_axe", "chainsaw", "giant_scissors"]
const STAB_BLADES := ["rapier", "sword_light", "dagger", "whip"]
const HOLD_SWORDS := ["sword", "sword_light", "rapier"]      # one-hand swords: the low-guard idle hold (Idle_Sword)
const STAFF_LIKE := ["staff", "twinblade", "spear", "scythe"]
const CAST_TOOLS := ["staff", "wand"]
## equip-on-mini prototype: the new hand parts and the moves they use (moves.json choose_attack)
const SHIELDS := ["shield", "tower_shield", "buckler"]
const CHOP := ["axe", "mace", "hammer", "pickaxe", "sickle"]
const BOWS := ["bow"]
const SHOOTERS := ["pistol", "hand_crossbow", "wand", "crossbow", "musket", "cannon"]
const SWINGS := ["flask", "sling"]
const LIGHTS := ["flask", "lantern"]      # PRIVATE BUILD 2026-12-17 (weapon handling 2): held things that are no weapon
const LONG_NO_DRAW := ["giant_scissors", "twinblade"]      # PRIVATE BUILD 2026-12-18 (weapon fix 3): never drawn one-handed from the hip
## PRIVATE BUILD 2026-12-18 (weapon fix 4; Claude Opus): bodies whose cannon goes into the chest or belly in that shoulder shot
## (heavy_m measured: 58 -> 302 points); they keep the one-hand gun shot (see _cannon_shot_for_body)
static var cannon_shot_skip_prefix := "heavy"
## PRIVATE BUILD 2026-12-18 (weapon fix 4; Claude Opus): the cannon's shot beside a flask or lantern ("" = the one-hand gun shot,
## whose start and end hang the cannon through the thigh). The light's arm is kept at the side in it (light_keep).
static var cannon_shot_beside_light := "Attack_Rifle_Shot"
## priority 4: two-handed guns shoot from the shoulder; a spear held in both hands thrusts head first
const SHOULDER_GUNS := ["crossbow", "musket", "cannon"]
const PISTOLS := ["pistol", "hand_crossbow"]      # ranged holds (2026-12-13): one-hand guns, held low at the side (Idle_Pistol)
const THRUSTERS := ["spear"]
## PRIVATE BUILD 2026-12-17 (weapon handling; Claude Opus): the pole hold of pick_moves' "arm_hold": [clip, share of its length,
## turns in degrees: "out" = upper arm away from the body, "lean_out" / "lean_fwd" = the pole's top away from the body / forward
## (the hand turns, the pole keeps the hold's own direction otherwise)]; pole_hold_body: the turns for one body instead.
## His Idle at its first frame (the pole upright, head up, foot on the ground) with the upper arm 20 degrees out from the body,
## so the pole stands clear of the leg, the head and a spider body's back legs; see weapon-handling-pictures for the tried holds.
static var pole_hold := ["Idle", 0.0, {"out": 20.0}]
static var pole_hold_body := {"heavy_m": {"out": 28.0}, "heavy_bull_m": {"out": 26.0}}     # their longer arms: the foot stays above the ground
## 2hsword round 2 (2026-12-17): the two-hand blade's attacks that keep the upper arms low enough for an outfit flagged no_arms_up
## (they take turns, in this order); see pick_moves
const NO_UP_2H := ["Attack_Thrust_Sword_2H", "Attack_Rising_2H"]
const RIGID_HANDS := ["heavy_m", "heavy_f", "heavy_bear_m", "heavy_boar_m", "heavy_bull_m", "lizard_m"]     # hand pieces with no finger weights


## Which moves a figure can use, from what its hands hold: role -> clip names to try, in order.
## No "attack" entry (or none of its clips in the file) means his own Sword_Slash stays the attack.
## `no_up`: a worn part is flagged `no_arms_up` (it tears when the arms lift): his slash for the attack,
## the bolt for every cast, no cheer.
## PRIVATE BUILD 2026-12-18 (weapon fix 4; Claude Opus): the cannon's shoulder shot beside a light is dropped (back to the one-hand
## gun shot) on bodies named cannon_shot_skip_prefix*, where it put the cannon into the chest or belly
static func _cannon_shot_for_body(moves: Dictionary, parts: Dictionary, body_id: String) -> Dictionary:
	var a = moves.get("attack")
	if cannon_shot_skip_prefix == "" or not body_id.begins_with(cannon_shot_skip_prefix) or not (a is Array) or (a as Array).size() < 2:
		return moves
	if cannon_shot_beside_light == "" or not str(a[0]).begins_with(cannon_shot_beside_light):
		return moves
	var items := [str(parts.get("hand_r", "")).get_file(), str(parts.get("hand_l", "")).get_file()]
	if not items.has("cannon"):
		return moves
	var out := moves.duplicate()
	out["attack"] = (a as Array).slice(1)
	return out


static func pick_moves(parts: Dictionary, quad := false, no_up := false, swaps := {}) -> Dictionary:
	if quad:
		# throws round (2026-12-11): the arms have no bones, so every throw is the whole-body Attack_Rear_Throw (moves_p4_<body>.glb)
		# long-body round (2026-12-13): the strike is the planted Attack_Upper_Cut (legs stay down, the human half turns the stiff
		# sword arm round and the point comes forward, clear of the horse body); older packs: the rearing strike
		return {"attack": ["Attack_Upper_Cut", "Attack_Rear_Strike"], "cast": ["Cast_Rear"], "attack_throw": ["Attack_Rear_Throw", "Attack_Rear_Strike"],
			"throw_lob": ["Attack_Rear_Throw"], "throw_under": ["Attack_Rear_Throw"]}
	var right_item := str(parts.get("hand_r", "")).get_file()
	var left_item := str(parts.get("hand_l", "")).get_file()
	# fix round against the standard (2026-12-13): which shield hold: a buckler is punched forward, a strapped shield is held across
	var sh_raw := right_item if right_item in SHIELDS else (left_item if left_item in SHIELDS else "")
	var sh_nm := "Buckler" if sh_raw == "buckler" else "Shield"
	var sh_sx := "_Bk" if sh_raw == "buckler" else "_Sh"
	if right_item in SHIELDS:
		right_item = "shield"
	if left_item in SHIELDS:
		left_item = "shield"
	var shield := right_item == "shield" or left_item == "shield"
	# PRIVATE BUILD 2026-12-17 (weapon handling 2; Claude Opus): a flask or lantern is no weapon. Held beside a weapon, the weapon's
	# hand does the work with that weapon's one-hand move, as beside a shield, and draws it (before: the flask or lantern hand drew,
	# struck, or joined a two-weapon attack). A bow or gun beside a light gets its move beside a shield (the bash, the one-hand shot).
	var light := ""
	for h in [[right_item, left_item, "R"], [left_item, right_item, "L"]]:
		if h[0] in LIGHTS and h[1] != "" and h[1] != "shield" and not (h[1] in LIGHTS):
			light = h[2]
	var r := "" if right_item == "shield" or light == "R" else right_item
	var l := "" if left_item == "shield" or light == "L" else left_item
	var one := r if r != "" else l
	var left := r == "" and l != ""              # the only weapon is in the left hand: mirrored moves
	var sfx := "_L" if left else ""
	var attack := []
	if r == "" and l == "":
		if right_item == "shield" and left_item == "shield":
			attack = ["Attack_Kick"]
		else:
			attack = ["Attack_Punch_L" if right_item == "shield" else "Attack_Punch"]
	elif shield or light != "":
		if one == "whip":
			attack = ["Attack_Whip_Lash" + sfx, "Attack_Stab_1H" + sfx]     # weapon-holds 7b: the whip's own lash (older packs: the stab)
		elif one in STAB_BLADES:
			attack = ["Attack_Stab_1H" + sfx]
		elif one in CHOP:
			attack = ["Attack_Axe_Chop" + sfx]
		elif one in PISTOLS:
			attack = ["Attack_Pistol_Shot" + sfx, "Attack_Gun_Shot" + sfx]     # ranged holds: one arm out, from and back to the low hold
		elif one in SHOOTERS:
			attack = ["Attack_Gun_Shot" + sfx]
			if one == "cannon" and light != "" and cannon_shot_beside_light != "":
				attack = [cannon_shot_beside_light + sfx] + attack     # PRIVATE BUILD 2026-12-18 (weapon fix 4): see cannon_shot_beside_light
		else:
			attack = ["Attack_Light_B" + sfx]
	elif (r == "" or l == "") and one in THRUSTERS:
		attack = ["Attack_Thrust_2H" + sfx, "Attack_Staff_Strike" + sfx]     # head first (older packs: the staff strike)
	elif (r == "" or l == "") and one in SHOULDER_GUNS:
		attack = ["Attack_Rifle_Shot" + sfx, "Attack_Shot_2H" + sfx, "Attack_Gun_Shot" + sfx]     # ranged holds: shouldered, from and back to the two-hand low ready (older packs: P4's shot, then the pistol shot)
	elif (r == "" or l == "") and one == "scythe":
		attack = ["Attack_Scythe_Reap" + sfx, "Attack_Staff_Strike" + sfx]     # weapon-holds 7b: the scythe's own low reap (older packs: the staff strike)
	elif (r == "" or l == "") and one in STAFF_LIKE:
		attack = ["Attack_Staff_Strike" + sfx]     # both hands on one long shaft
	elif (r == "" or l == "") and one in TWO_HAND_BLADES:
		attack = ["Attack_Heavy_2H" + sfx]         # the free hand joins on the hilt
	elif r != "" and l != "" and not (r in STAFF_LIKE) and not (l in STAFF_LIKE):
		attack = ["Attack_Dual"]                   # a one-hand weapon in each hand
	else:
		# one weapon does the work: the right hand's, unless that is a staff held beside a blade
		var w := r if (r != "" and not (r in STAFF_LIKE and l != "")) else l
		var wl := w == l and w != r
		if w == "whip":
			attack = ["Attack_Whip_Lash" + ("_L" if wl else ""), "Attack_Stab_1H" + ("_L" if wl else "")]
		elif w in STAB_BLADES:
			attack = ["Attack_Stab_1H" + ("_L" if wl else "")]
		elif w in CHOP:
			attack = ["Attack_Axe_Chop" + ("_L" if wl else "")]
		elif w in BOWS:
			# ranged holds: the full draw to the jaw, from and back to the low bow hold (older packs: the first bow shot). Both hold
			# the bow in the LEFT hand; _L is the mirror.
			attack = ["Attack_Bow_Draw" + ("" if wl else "_L"), "Attack_Bow_Shot" + ("" if wl else "_L")]
		elif w in PISTOLS:
			attack = ["Attack_Pistol_Shot" + ("_L" if wl else ""), "Attack_Gun_Shot" + ("_L" if wl else "")]
		elif w in SHOOTERS:
			attack = ["Attack_Gun_Shot" + ("_L" if wl else "")]
		elif w == "sling":
			attack = ["Attack_Sling" + ("_L" if wl else ""), "Attack_Light_B" + ("_L" if wl else "")]     # throws round: the side whirl (older packs: the backhand)
		elif w in SWINGS:
			attack = ["Attack_Light_B" + ("_L" if wl else "")]
		elif w in STAFF_LIKE:
			attack = ["Attack_Staff_Strike" + ("_L" if wl else "")]
		else:
			# weapon-holds 7b: our own one-hand forehand cut (plain sword, torch, lantern, anything else in one hand); it replaced
			# his Sword_Slash, which held the blade at the mouth. Older packs without it: his slash (right) or the chop (left).
			if w == "torch":
				attack = ["Attack_Torch_Jab" + ("_L" if wl else ""), "Attack_Cut_1H" + ("_L" if wl else "")]     # the flame pushed at the target
			else:
				attack = ["Attack_Cut_1H_L", "Attack_Axe_Chop_L"] if wl else ["Attack_Cut_1H"]
	# 2hsword round 2 (2026-12-17): a two-hand blade in an outfit that tears with the arms up keeps its LOW attacks (NO_UP_2H: the
	# thrust and the rising cut take turns; the level cut winds up as high as the descending cut, so both of those go). A worn part's swap_moves can still send one of
	# them back to his slash for one body. Older packs without these clips: his slash, as before.
	var low_2h := no_up and not attack.is_empty() and str(attack[0]).begins_with("Attack_Heavy_2H")
	if no_up:
		attack = []                                 # his Sword_Slash: the arms stay low
	if low_2h:
		attack = [NO_UP_2H[0] + sfx]
	var out := {}
	if not attack.is_empty():
		out["attack"] = attack
	# moves.json choose_cast: the EMPTY hand casts; a staff is the casting tool; the right hand's
	# weapon sends the cast to the left hand
	# a second light attack for a one-hand weapon, so repeats differ (the hook alternates the two)
	var a0 := str(attack[0]) if not attack.is_empty() else ""
	if not no_up and ((a0 == "" and r != "") or a0.begins_with("Attack_Stab_1H") or a0.begins_with("Attack_Cut_1H") or a0.begins_with("Attack_Torch_Jab") or a0 == "Attack_Axe_Chop_L"):
		out["attack_b"] = ["Attack_Light_B_L" if a0.ends_with("_L") else "Attack_Light_B"]
	# 2hsword (2026-12-17): a two-hand blade alternates the descending cut (Oberhau) with the level cut (Mittelhau); older packs
	# without Attack_Sweep_2H keep the one cut
	if not no_up and a0.begins_with("Attack_Heavy_2H"):
		out["attack_b"] = ["Attack_Sweep_2H" + sfx]
		out["attack_c"] = ["Attack_Thrust_Sword_2H" + sfx]
	if low_2h and NO_UP_2H.size() > 1:
		out["attack_b"] = [NO_UP_2H[1] + sfx, NO_UP_2H[0] + sfx]     # (a pack without the rising cut: the thrust again)
	var bolt := "Cast_Bolt" if (right_item == "" or right_item in CAST_TOOLS or left_item == "shield") else "Cast_Bolt_L"
	# the two-arm casts only with empty hands or a casting tool: a blade is never thrown up
	var two_arm: bool = not shield and light == "" and not no_up and (r == "" or r in CAST_TOOLS) and (l == "" or l in CAST_TOOLS)
	out["cast"] = [bolt]
	out["cast_area"] = ["Cast_Area" if two_arm else bolt]
	out["cast_self"] = ["Cast_Self" if two_arm else bolt]
	out["channel"] = ["Cast_Channel" if two_arm else bolt]
	# 2hsword (2026-12-17): with a two-hand blade the FREE hand casts and the blade stays at the hip, point forward (Cast_Bolt_L let
	# it hang along the leg); older packs: the plain bolt
	if not shield and light == "" and (r == "" or l == "") and one in TWO_HAND_BLADES:     # PRIVATE BUILD 2026-12-18 (weapon handling 2: not beside a light)
		for ck in ["cast", "cast_area", "cast_self", "channel"]:
			out[ck] = ["Cast_Bolt_2HB" + sfx] + (out[ck] as Array)
	if no_up and right_item == "" and left_item == "":
		# both hands free in an outfit that tears with the arms up: the two-hand push, below the shoulders
		out["cast_area"] = ["Cast_Bolt_2H"]
		out["cast_self"] = ["Cast_Bolt_2H"]
	out["miss"] = ["React_Miss" + sfx]                                        # the flinch when a blow just misses
	var guard_right := right_item == "shield" if shield else left
	out["block"] = ["Block_Shield_L" if guard_right else "Block_Shield"]
	out["dodge"] = ["Dodge"]
	if not no_up:
		out["cheer"] = ["Cheer" + sfx]
	# priority 4: the throw (thrown weapons, missiles, flasks, a rock: from the weapon hand), the draw, the off-hand's strike
	# throws round (2026-12-11): the throw's technique follows what is thrown (THROWS-AUDIT.md Part B); the knife throw is the
	# fallback for older packs. Flasks and bottles use a FREE hand: the right if it is empty, else the left.
	# PRIVATE BUILD 2026-12-17 (weapon handling; Claude Opus): a shield in the right hand and a weapon in the left: the LEFT hand
	# throws its own item (before: the right, shield, hand was given the throw, and its arm is held in the guard, so nobody threw)
	var tl := "_L" if left or (right_item == "shield" and l == "") else ""
	var thrown_item := l if tl == "_L" else (r if r != "" else l)
	var free_l := "_L" if right_item != "" and left_item == "" else ("" if right_item == "" else "_L")
	out["throw_under"] = ["Attack_Throw_Under" + free_l]                      # arms stay low: fine in every outfit
	if not no_up:
		var tech := "Attack_Throw"
		if thrown_item in THRUSTERS or thrown_item == "staff":
			tech = "Attack_Throw_Spear"
		elif thrown_item in CHOP:
			tech = "Attack_Throw_Axe"
		elif thrown_item in TWO_HAND_BLADES or thrown_item in ["scythe", "twinblade"]:
			tech = "Attack_Throw_2H"
		out["attack_throw"] = [tech + tl] if tech == "Attack_Throw" else [tech + tl, "Attack_Throw" + tl]
		out["throw_lob"] = ["Attack_Throw_Lob" + free_l, "Attack_Throw_Under" + free_l]
	else:
		out["throw_lob"] = ["Attack_Throw_Under" + free_l]                    # an outfit that tears with the arms up: the underhand toss
	if not no_up:
		if (r == "" or l == "") and one in STAFF_LIKE:
			out["draw"] = ["Ready_Pole" + sfx, "Draw_Weapon" + sfx]     # weapon-holds 7b: a pole has no scabbard: a two-handed ready guard
		elif (r == "" or l == "") and one in TWO_HAND_BLADES and not shield:     # (beside a shield: the one-hand draw)
			out["draw"] = ["Draw_Weapon_2H" + sfx, "Draw_Weapon" + sfx]     # sword fix 2026-12-13: both hands on the handle at the guard (older packs: the one-hand draw)
		elif r != "" or l != "":
			out["draw"] = ["Draw_Weapon" + sfx]
	if light != "" and out.has("draw"):
		out["draw"] = ["Draw_Weapon" + sfx]       # PRIVATE BUILD 2026-12-17 (weapon handling 2): one hand draws, the other keeps the light
	if light != "" and one in SHOOTERS:      # PRIVATE BUILD 2026-12-18 (weapon fix 4): pistols too (their free hand went to the hip and the light into it)
		# PRIVATE BUILD 2026-12-18 (weapon handling 2; Claude Opus): a gun beside a light shoots one-handed; the light's arm is kept
		# as his Idle holds it in the shot (the shot was keyed with that hand under the gun). A Dictionary, not a role (see bake_skinned)
		out["light_keep"] = {"side": light, "roles": ["attack", "attack_b"]}
	# PRIVATE BUILD 2026-12-18 (weapon fix 1; Claude Opus): the flask or lantern is never the guard hand. The block clip stays (it raises
	# that arm), but the light's arm is kept as his Idle holds it (light_keep "block"), so nothing is raised: raising the WEAPON arm
	# instead put the weapon into the body (sweep: up to 212 points on heavy_m, guns and twinblade on std_m)
	if light != "" and not shield:
		var lkb: Dictionary = out.get("light_keep", {"side": light, "roles": []})
		lkb["roles"] = (lkb["roles"] as Array) + ["block"]
		out["light_keep"] = lkb
	if right_item == "shield" and left_item == "shield":
		# PRIVATE BUILD 2026-12-17 (weapon handling 2; Claude Opus): a shield in each hand: no hand is free, so there is no throw: the
		# table falls back to the kick (before: one shield hand cast and the other threw). The casts stay as they were (the right
		# shield arm casts, the left hangs): both two-arm casts tried (Cast_Bolt_2H, Cast_Bolt_2HB) put one shield through the other
		for role in ["attack_throw", "throw_lob", "throw_under"]:
			out.erase(role)
	if r != "" and l != "" and not (r in STAFF_LIKE) and not (l in STAFF_LIKE):
		out["attack_offhand"] = ["Attack_Offhand"]
	# idle hold fix (2026-12-13): a sword in hand is held in a low guard while the mini stands (and walks: the walk takes the
	# holding arm(s) from this clip, see _hold_walk), never hanging down along the leg. Older packs: his Idle and Walk.
	if (r == "" or l == "") and one in TWO_HAND_BLADES and not shield and light == "":     # (beside a shield: held one-handed, below) PRIVATE BUILD 2026-12-18 (weapon handling 2): beside a light too
		out["idle"] = ["Idle_2H" + sfx]
		out["walk"] = ["Walk_Guard_2H" + sfx]     # 2hsword round 2: our own walk in guard (older packs: his walk + the guard arms, _hold_walk)
	elif (r in HOLD_SWORDS or r in TWO_HAND_BLADES) and (l in HOLD_SWORDS or l in TWO_HAND_BLADES):
		out["idle"] = ["Idle_Dual"]          # (a heavy blade with a second blade attacks as dual: both are held in the low guard)
	elif r in HOLD_SWORDS or r in TWO_HAND_BLADES:
		out["idle"] = ["Idle_Sword"]         # (a heavy blade with something else in the other hand: held one-handed)
	elif l in HOLD_SWORDS or l in TWO_HAND_BLADES:
		out["idle"] = ["Idle_Sword_L"]
	# ranged holds (2026-12-13): a bow held low in the bow hand; a shoulder gun in the two-hand low ready; a pistol low at the side,
	# muzzle at the ground ahead. The shot clips start and end in these holds. Older packs: his Idle and Walk.
	elif (r == "" or l == "") and one in BOWS and not shield:
		out["idle"] = ["Idle_Bow" if l != "" else "Idle_Bow_L"]       # (Idle_Bow holds the bow in the LEFT hand, like the shot)
	elif (r == "" or l == "") and one in SHOULDER_GUNS and not shield and light == "":     # PRIVATE BUILD 2026-12-18 (weapon handling 2): not beside a light
		out["idle"] = ["Idle_Rifle" + sfx]
	elif r in PISTOLS and not (l in PISTOLS):
		out["idle"] = ["Idle_Pistol"]
	elif l in PISTOLS and r == "":
		out["idle"] = ["Idle_Pistol_L"]
	# guard in the reactions (2026-12-13): with a sword held in its low guard, the block and the hit reaction keep the blade in a
	# guard and start and end in the hold pose (before: his HitRecieve let it hang point-down along the leg). Older packs: as before.
	var hold := str((out.get("idle", [""]) as Array)[0])
	# reactions round 2 (2026-12-13): the near-miss flinch keeps the blade(s) in that guard too (React_Miss let the point fly straight
	# up). Older packs: React_Miss.
	if hold.begins_with("Idle_2H"):
		out["block"] = ["Block_2H" + sfx] + out["block"]
		out["hit"] = ["Hit_2H" + sfx]
		out["miss"] = ["React_Miss_2H" + sfx] + out["miss"]
	elif hold == "Idle_Dual":
		out["block"] = ["Block_Dual"] + out["block"]
		out["hit"] = ["Hit_Dual"]
		out["miss"] = ["React_Miss_Dual"] + out["miss"]
	elif hold == "Idle_Sword":
		out["block"] = ["Block_Sword" if left_item == "shield" else "Block_Blade"] + out["block"]     # a shield takes the blow; else the blade
		out["hit"] = ["Hit_Sword"]
		out["miss"] = ["React_Miss_Sword"] + out["miss"]
	elif hold == "Idle_Sword_L":
		out["block"] = ["Block_Sword_L" if right_item == "shield" else "Block_Blade_L"] + out["block"]
		out["hit"] = ["Hit_Sword_L"]
		out["miss"] = ["React_Miss_Sword_L"] + out["miss"]
	# fix round against the standard (2026-12-13): ONE shield. It is presented in the hold (face to the enemy, forearm level in
	# front; a buckler punched forward) and stays in front through the attack, the draw, the hit and the near-miss. With a sword:
	# Idle_Shield / Idle_Buckler and the _Sh / _Bk variants of the sword clips (the cut goes over the shield's edge, the thrust
	# beside it; never the backhand across the shield). With anything else: Guard_Shield / Guard_Buckler (the shield arm of that
	# hold is kept in the other clips, see _arm_keep). Older packs: the clips picked above.
	if shield and (right_item == "shield") != (left_item == "shield"):
		if hold == "Idle_Sword" or hold == "Idle_Sword_L":
			var stab := one in STAB_BLADES
			var cut := "Attack_Cut_1H" + sh_sx + sfx
			var thrust := "Attack_Stab_1H" + sh_sx + sfx
			out["idle"] = ["Idle_" + sh_nm + sfx] + out["idle"]
			if not no_up and out.has("attack"):
				out["attack"] = [thrust if stab else cut] + out["attack"]
				out["attack_b"] = [cut if stab else thrust] + (out.get("attack_b", []) as Array)
			out["block"] = ["Block_Sword" + ("_Bk" if sh_raw == "buckler" else "") + sfx] + out["block"]
			out["hit"] = ["Hit_Sword" + sh_sx + sfx] + out["hit"]
			out["miss"] = ["React_Miss_Sword" + sh_sx + sfx] + out["miss"]
			if out.has("draw"):
				out["draw"] = ["Draw_Weapon" + sh_sx + sfx] + out["draw"]
		elif not out.has("idle"):
			var gs := "_L" if right_item == "shield" else ""
			out["idle"] = ["Guard_" + sh_nm + gs]
			out["block"] = ["Block_Guard_" + sh_nm + gs] + out["block"]
	# boar fighter round 2 (2026-12-17): single moves a worn part's cloth cannot follow, each swapped for the gentler move of the
	# same kind (`swaps` = worn_move_swaps; a key ending "_G" only where the shield arm is kept from Guard_*, see _arm_keep; a key
	# ending "_RE" only while the right hand holds nothing, for gentler moves whose right arm would carry a held item into the face)
	if not swaps.is_empty():
		var guard := str((out.get("idle", [""]) as Array)[0]).begins_with("Guard_")
		var free_r := right_item == ""
		for role in out.keys():
			if not (out[role] is Array):
				continue      # PRIVATE BUILD 2026-12-18 (weapon fix 1; Claude Opus): "light_keep" is a Dictionary, not a role (before: turned into its key list)
			var lst := []
			for c in out[role]:
				var k := str(c)
				var v = c
				for kk in ([k + "_G_RE"] if guard and free_r else []) + ([k + "_G"] if guard else []) + ([k + "_RE"] if free_r else []) + [k]:
					if swaps.has(kk):
						v = swaps[kk]
						break
				lst.append(v)
			out[role] = lst
	# PRIVATE BUILD 2026-12-17 (weapon handling; Claude Opus): a pole (staff, spear, scythe, twinblade) in the right hand beside a
	# one-hand weapon in the left. The left weapon's moves were keyed with the right arm free, so that arm swung the pole down
	# through the thigh and knee. Now the right arm (shoulder to fingers) is held from a pole hold in this mini's clips, as the
	# presented shield's arm is (see bake_skinned; "arm_hold" is a Dictionary, not a role: the role lookup skips it). The pole's own
	# moves (its throw, and the casts when the pole is a staff) keep their arm; the left hand draws its own weapon.
	if r in STAFF_LIKE and l != "" and not (l in STAFF_LIKE):
		var own := ["attack_throw"]
		if right_item in CAST_TOOLS:
			own += ["cast", "cast_area", "cast_self", "channel"]
		if out.has("draw"):
			out["draw"] = ["Draw_Weapon_L"]
		out["arm_hold"] = {"side": "R", "from": str(pole_hold[0]), "at": float(pole_hold[1]), "own": own,
				"turn": pole_hold[2] if pole_hold.size() > 2 else {}}
	# PRIVATE BUILD 2026-12-18 (weapon fix 3; Claude Opus): giant scissors or a twinblade drawn by ONE hand (beside a light, or
	# beside the held pole) came out of the hip blade first, through the hip and the side. No clip draws them one-handed, so these
	# minis get no draw (the table then shows none, as for a mini without the clip).
	if out.has("draw") and (light != "" or out.has("arm_hold")) and (l if out.has("arm_hold") else one) in LONG_NO_DRAW:
		out.erase("draw")
	# PRIVATE BUILD 2026-12-18 (weapon fix 2; Claude Opus): a LEFT-hand throw beside a shield or a light in the right hand. The
	# throw clips were keyed with the other hand empty, so the shield or light arm folded onto the chest (the shield and the
	# light sank into it). Now that arm is kept as the mini holds it (bake_skinned "throw_keep": the presented shield of
	# Idle_Shield / Idle_Buckler, else his Idle). A shield in Guard_* is kept already (_arm_keep), so not here.
	var lkf = out.get("light_keep")
	if lkf is Dictionary and (lkf.get("roles", []) as Array).has("block") and not str((out.get("block", [""]) as Array)[0]).begins_with("Block_Shield"):
		lkf["roles"] = (lkf["roles"] as Array).filter(func(x): return x != "block")      # PRIVATE BUILD 2026-12-18 (weapon fix 1): only the Block_Shield clips raise the light's arm
		if (lkf["roles"] as Array).is_empty():
			out.erase("light_keep")
	var tk := []
	for role in ["attack_throw", "throw_lob", "throw_under"]:
		if out.get(role) is Array and not (out[role] as Array).is_empty() and str(out[role][0]).ends_with("_L"):
			tk.append(role)
	var idle_now := str((out.get("idle", [""]) as Array)[0]) if out.get("idle") is Array else ""
	if not tk.is_empty() and (right_item == "shield" or light == "R") and left_item != "shield" and not idle_now.begins_with("Guard_"):
		out["throw_keep"] = {"side": "R", "roles": tk}
	return out


## Idle hold fix (2026-12-13): while a sword is held in its low guard (Idle_Sword, Idle_Sword_L, Idle_2H, Idle_2H_L, Idle_Dual),
## the walk keeps the legs and body of his Walk and takes the holding arm(s), hand and fingers from the hold clip, so the blade
## does not swing down along the leg as the mini walks. Adds the clip beside his Walk; returns its name ("" when there is no Walk).
static func _hold_walk(ap: AnimationPlayer, tsk: Skeleton3D, hold_name: String) -> String:
	var short := hold_name.get_slice("|", hold_name.get_slice_count("|") - 1)
	var left_side := short.ends_with("_L") != (short.begins_with("Idle_Bow") or short.begins_with("Guard_"))      # (Idle_Bow and Guard_* hold their item in the LEFT hand)
	var both := short.begins_with("Idle_2H") or short == "Idle_Dual" or short.begins_with("Idle_Rifle") or short.begins_with("Idle_Shield") or short.begins_with("Idle_Buckler")
	var sides := ["Shoulder.L", "Shoulder.R"] if both else (["Shoulder.L"] if left_side else ["Shoulder.R"])
	var hold: Animation = null
	var walk: Animation = null
	var lib: AnimationLibrary = null
	var walk_name := ""
	for ln in ap.get_animation_library_list():
		var L := ap.get_animation_library(ln)
		for an in L.get_animation_list():
			if str(an) == hold_name:
				hold = L.get_animation(an)
			if str(an).get_slice("|", str(an).get_slice_count("|") - 1) == "Walk":
				walk = L.get_animation(an)
				walk_name = str(an)
				lib = L
	if hold == null or walk == null or lib == null:
		return ""
	var arm := {}
	for b in tsk.get_bone_count():
		var p := b
		while p >= 0:
			if tsk.get_bone_name(p) in sides:
				arm[tsk.get_bone_name(b)] = true
				break
			p = tsk.get_bone_parent(p)
	var out: Animation = walk.duplicate(true)
	for t in hold.get_track_count():
		var bn := str(hold.track_get_path(t).get_concatenated_subnames())
		if not arm.has(bn) or hold.track_get_key_count(t) == 0:
			continue
		var ty := hold.track_get_type(t)
		var w := out.find_track(hold.track_get_path(t), ty)
		if w < 0:
			w = out.add_track(ty)
			out.track_set_path(w, hold.track_get_path(t))
		for k in range(out.track_get_key_count(w) - 1, -1, -1):
			out.track_remove_key(w, k)
		out.track_insert_key(w, 0.0, hold.track_get_key_value(t, 0))
	out.loop_mode = Animation.LOOP_LINEAR
	var name := walk_name.trim_suffix("Walk") + "Walk_" + short.trim_prefix("Idle_")
	if lib.has_animation(name):
		lib.remove_animation(name)
	lib.add_animation(name, out)
	return name


## fix round against the standard (2026-12-13): a shield held beside anything but a sword (Guard_Shield / Guard_Buckler). The
## clips of that mini were keyed without a shield, so their shield arm would drop to the side: each of them is copied with the
## shield arm (shoulder to fingers) of the hold's first key instead. Returns the new name ("" when a clip is missing).
static func _arm_keep(ap: AnimationPlayer, tsk: Skeleton3D, hold_name: String, clip_name: String, side_bone := "") -> String:
	var short := hold_name.get_slice("|", hold_name.get_slice_count("|") - 1)
	var side := "Shoulder.R" if short.ends_with("_L") else "Shoulder.L"
	if side_bone != "":
		side = side_bone      # PRIVATE BUILD 2026-12-18 (weapon handling 2): the arm named by the caller (a light's arm)
	var hold: Animation = null
	var src: Animation = null
	var lib: AnimationLibrary = null
	for ln in ap.get_animation_library_list():
		var L := ap.get_animation_library(ln)
		for an in L.get_animation_list():
			if str(an) == hold_name:
				hold = L.get_animation(an)
			if str(an) == clip_name:
				src = L.get_animation(an)
				lib = L
	if hold == null or src == null or lib == null:
		return ""
	var arm := {}
	for b in tsk.get_bone_count():
		var p := b
		while p >= 0:
			if tsk.get_bone_name(p) == side:
				arm[tsk.get_bone_name(b)] = true
				break
			p = tsk.get_bone_parent(p)
	var out: Animation = src.duplicate(true)
	for t in hold.get_track_count():
		var bn := str(hold.track_get_path(t).get_concatenated_subnames())
		if not arm.has(bn) or hold.track_get_key_count(t) == 0:
			continue
		var ty := hold.track_get_type(t)
		var w := out.find_track(hold.track_get_path(t), ty)
		if w < 0:
			w = out.add_track(ty)
			out.track_set_path(w, hold.track_get_path(t))
		for k in range(out.track_get_key_count(w) - 1, -1, -1):
			out.track_remove_key(w, k)
		out.track_insert_key(w, 0.0, hold.track_get_key_value(t, 0))
	var name := clip_name + "_G"
	if lib.has_animation(name):
		lib.remove_animation(name)
	lib.add_animation(name, out)
	return name


## PRIVATE BUILD 2026-12-17 (weapon handling; Claude Opus): the turns of the arm under `side` (shoulder to fingers) in `hold` at
## `at` seconds, track path -> Quaternion, with the extra turns of `turn` (see pole_hold): "out" turns the upper arm away from
## the body about the body's forward line; the wrist then turns back so the pole keeps the hold's direction, plus "lean_out"
## (its top away from the body) and "lean_fwd" (its top forward). The directions come from this skeleton in the hold's pose.
static func _pole_pose(tsk: Skeleton3D, hold: Animation, at: float, side: String, turn: Dictionary) -> Dictionary:
	var rot := {}
	var node := ""
	for t in hold.get_track_count():
		var b := tsk.find_bone(str(hold.track_get_path(t).get_concatenated_subnames()))
		if b >= 0 and hold.track_get_type(t) == Animation.TYPE_ROTATION_3D and hold.track_get_key_count(t) > 0:
			rot[b] = hold.rotation_track_interpolate(t, at)
			node = str(hold.track_get_path(t)).get_slice(":", 0)
	var g := {}            # bone -> global Transform3D in the hold's pose (turns only from the hold, places from the rest)
	for b0 in tsk.get_bone_count():
		var chain := []
		var p := b0
		while p >= 0 and not g.has(p):
			chain.push_front(p)
			p = tsk.get_bone_parent(p)
		for b in chain:
			var pt: Transform3D = g[tsk.get_bone_parent(b)] if tsk.get_bone_parent(b) >= 0 else Transform3D()
			var q: Quaternion = rot.get(b, tsk.get_bone_rest(b).basis.get_rotation_quaternion())
			g[b] = pt * Transform3D(Basis(q), tsk.get_bone_rest(b).origin)
	var s := side.get_slice(".", 1)
	var o := "L" if s == "R" else "R"
	var sh := tsk.find_bone(side)
	var ua := tsk.find_bone("UpperArm." + s)
	var la := tsk.find_bone("LowerArm." + s)
	var wr := tsk.find_bone("Wrist." + s)
	var arm := {}
	for b in tsk.get_bone_count():
		var p2 := b
		while p2 >= 0:
			if p2 == sh:
				arm[b] = true
				break
			p2 = tsk.get_bone_parent(p2)
	var out := {}
	for b in rot:
		if arm.has(b):
			out[node + ":" + tsk.get_bone_name(b)] = rot[b]
	if turn.is_empty() or min(sh, ua, la, wr) < 0 or tsk.find_bone("Shoulder." + o) < 0 or tsk.find_bone("Head") < 0 or tsk.find_bone("Hips") < 0:
		return out
	var sd: Vector3 = ((g[sh] as Transform3D).origin - (g[tsk.find_bone("Shoulder." + o)] as Transform3D).origin).normalized()
	var up: Vector3 = (g[tsk.find_bone("Head")] as Transform3D).origin - (g[tsk.find_bone("Hips")] as Transform3D).origin
	up = (up - sd * up.dot(sd)).normalized()
	var fw := up.cross(sd).normalized()
	var a := deg_to_rad(float(turn.get("out", 0.0)))
	var reach: Vector3 = (g[wr] as Transform3D).origin - (g[ua] as Transform3D).origin
	if (Basis(fw, a) * reach - reach).dot(sd) < 0.0:
		a = -a                   # the turn that takes the hand away from the body
	var ra := Basis(fw, a)
	var lo := deg_to_rad(float(turn.get("lean_out", 0.0)))
	if (Basis(fw, lo) * up - up).dot(sd) < 0.0:
		lo = -lo
	var lf := deg_to_rad(float(turn.get("lean_fwd", 0.0)))
	if (Basis(sd, lf) * up - up).dot(fw) < 0.0:
		lf = -lf
	var rl := Basis(sd, lf) * Basis(fw, lo)
	var ua_new := ra * (g[ua] as Transform3D).basis.orthonormalized()
	var la_new := ra * (g[la] as Transform3D).basis.orthonormalized()
	var wr_new := rl * (g[wr] as Transform3D).basis.orthonormalized()
	out[node + ":" + tsk.get_bone_name(ua)] = ((g[sh] as Transform3D).basis.orthonormalized().inverse() * ua_new).get_rotation_quaternion()
	out[node + ":" + tsk.get_bone_name(wr)] = (la_new.inverse() * wr_new).get_rotation_quaternion()
	return out


## PRIVATE BUILD 2026-12-17 (weapon handling; Claude Opus): like _arm_keep, for a pole held beside a weapon in the other hand: the
## clip is copied with the arm's turns `pose` (from _pole_pose), all through. Only the turns are taken (the clip keeps its own
## bone places, already fitted to this body). The copy's name keeps a final "_L" last (Attack_Cut_1H_L -> Attack_Cut_1H_PH_L),
## because the table reads the acting hand from it. Returns "" when the clip is missing.
static func _arm_hold(ap: AnimationPlayer, pose: Dictionary, clip_name: String) -> String:
	var src: Animation = null
	var lib: AnimationLibrary = null
	for ln in ap.get_animation_library_list():
		var L := ap.get_animation_library(ln)
		if L.has_animation(clip_name):
			src = L.get_animation(clip_name)
			lib = L
	if src == null:
		return ""
	var out: Animation = src.duplicate(true)
	for path in pose:
		var w := out.find_track(NodePath(path), Animation.TYPE_ROTATION_3D)
		if w < 0:
			w = out.add_track(Animation.TYPE_ROTATION_3D)
			out.track_set_path(w, NodePath(path))
		for k in range(out.track_get_key_count(w) - 1, -1, -1):
			out.track_remove_key(w, k)
		out.track_insert_key(w, 0.0, pose[path])
	var name := clip_name.trim_suffix("_L") + "_PH_L" if clip_name.ends_with("_L") else clip_name + "_PH"
	if lib.has_animation(name):
		lib.remove_animation(name)
	lib.add_animation(name, out)
	return name


## boar fighter round 2 (2026-12-17): a worn part may list, per body, the few moves its cloth cannot follow and the gentler move of
## the same kind to play instead: "swap_moves": {body_id: {clip: clip}} (a key "<clip>_G": only beside a presented shield;
## "<clip>_RE": only while the right hand holds nothing; "<clip>_G_RE": both).
static func worn_move_swaps(pack: Dictionary, parts: Dictionary, body_id: String) -> Dictionary:
	var out := {}
	for slot in parts:
		var f = (pack.get("parts", {}) as Dictionary).get(parts[slot], {}).get("swap_moves", {})
		if f is Dictionary and (f as Dictionary).get(body_id) is Dictionary:
			out.merge((f as Dictionary)[body_id], true)
	return out


## True when a worn part says it must not be used with arms-up moves: `no_arms_up` is true, or names
## this body (a list, or a dictionary body -> true).
static func worn_no_arms_up(pack: Dictionary, parts: Dictionary, body_id: String) -> bool:
	for slot in parts:
		var f = (pack.get("parts", {}) as Dictionary).get(parts[slot], {}).get("no_arms_up", false)
		if (f is bool and f) or (f is Array and (f as Array).has(body_id)) or (f is Dictionary and bool((f as Dictionary).get(body_id, false))):
			return true
	return false


## True when a moves library can be found for this pack (see moves_scene).
static func has_moves(dir: String) -> bool:
	if moves_dir == "-":
		return false
	for d in ([moves_dir] if moves_dir != "" else [dir.path_join("moves"), "res://assets/rig"]):
		if FileAccess.file_exists(str(d).path_join("moves.json")) or FileAccess.file_exists(str(d).path_join("moves_person.glb")):
			return true
	return false


## The moves file for a body as a scene (the caller frees it); `info.loops` = clip names that loop.
## Null when there is no moves library or no file for this body.
static func moves_scene(dir: String, body_id: String, quad: bool, info := {}) -> Node3D:
	if moves_dir == "-":
		return null
	var tries := [moves_dir] if moves_dir != "" else [dir.path_join("moves"), "res://assets/rig"]
	for d in tries:
		var file := "" if quad else "moves_person.glb"
		var jp := str(d).path_join("moves.json")
		var js = JSON.parse_string(FileAccess.get_file_as_string(jp)) if FileAccess.file_exists(jp) else null
		if js is Dictionary:
			file = str((js.get("file_for_body", {}) as Dictionary).get(body_id, file))
			var loops := []
			for c in (js.get("clips", []) as Array) + (js.get("centaur_clips", []) as Array) + (js.get("arachne_clips", []) as Array):
				if c is Dictionary and bool(c.get("loop", false)):
					loops.append(str(c.get("name", "")))
			info["loops"] = loops
		var p := str(d).path_join(file)
		if file == "" or not FileAccess.file_exists(p):
			continue
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		if doc.append_from_file(p, st) != OK:
			continue
		info["file"] = file
		var top := doc.generate_scene(st) as Node3D
		# equip-on-mini prototype (priority 4): more clip files for this body (extra_files_for_body); their clips join
		# the first file's player (a name already there is kept as it was)
		if js is Dictionary and top:
			var ap0 := TokenMini._find_player(top)
			for extra in ((js.get("extra_files_for_body", {}) as Dictionary).get(body_id, []) as Array):
				var ep := str(d).path_join(str(extra))
				var doc2 := GLTFDocument.new()
				var st2 := GLTFState.new()
				if ap0 == null or not FileAccess.file_exists(ep) or doc2.append_from_file(ep, st2) != OK:
					continue
				var more := doc2.generate_scene(st2) as Node3D
				var ap2 := TokenMini._find_player(more) if more else null
				if ap2:
					var lib0: AnimationLibrary = ap0.get_animation_library(ap0.get_animation_library_list()[0])
					for ln in ap2.get_animation_library_list():
						for an in ap2.get_animation_library(ln).get_animation_list():
							if not lib0.has_animation(an):
								lib0.add_animation(an, ap2.get_animation_library(ln).get_animation(an))
					info["extra"] = (info.get("extra", []) as Array) + [str(extra)]
				if more:
					more.free()
		return top
	return null
const RIG_CLIPS := ["Idle", "Walk", "Run", "Sword_Slash", "HitRecieve", "Death"]


static func bake_skinned(src: Node3D, stats := {}, shade := 0.0, target := 0) -> PackedByteArray:
	var sk := AutoRig._find_skeleton(src)
	if sk == null:
		return PackedByteArray()
	var nb := sk.get_bone_count()
	var binds := {}                # skeleton bone -> bind pose (the first surface that names it wins)
	var bind_spread := 0.0
	var all_v := PackedVector3Array()
	var all_n := PackedVector3Array()
	var all_c := PackedColorArray()
	var all_i := PackedInt32Array()
	var all_b := PackedInt32Array()
	var all_w := PackedFloat32Array()
	var all_g := PackedByteArray()  # per vertex: 0 = the figure, 1 = the item held in the right hand, 2 = in the left (own surfaces, so a thrown one can be hidden)
	var surfaces := 0
	var unskinned := 0
	var want_pm := bool(stats.get("want_paint", false))     # the workshop's preview (see bake())
	var pkeys := {}
	var all_k := PackedInt32Array()
	var sk_top := AutoRig._to_top(sk, src)
	# the bind poses every vertex is brought to: those of the biggest skinned surface
	var ref: MeshInstance3D = null
	for mi_ in _meshes(src):
		var c := mi_ as MeshInstance3D
		if c.skin and (ref == null or c.mesh.get_faces().size() > ref.mesh.get_faces().size()):
			ref = c
	if ref == null:
		return PackedByteArray()
	for i in ref.skin.get_bind_count():
		var rb := ref.skin.get_bind_bone(i)
		if rb < 0:
			rb = sk.find_bone(str(ref.skin.get_bind_name(i)))
		if rb >= 0:
			binds[rb] = ref.skin.get_bind_pose(i)
	# a file may keep its mesh in other units than its skeleton (the bind poses then carry a scale):
	# bring the bind poses to skeleton units; each surface's vertices follow through `fix` below
	if not binds.is_empty():
		var b0: int = binds.keys()[0]
		var to_units := sk.get_bone_global_rest(b0) * (binds[b0] as Transform3D)
		if absf(to_units.basis.get_scale().x - 1.0) > 0.001:
			stats["mesh_to_skeleton_scale"] = snappedf(to_units.basis.get_scale().x, 0.00001)
			for b in binds.keys():
				binds[b] = (binds[b] as Transform3D) * to_units.affine_inverse()
	# the weight rule: over the target the thinnable groups give up triangles (as in the static bake)
	var cut_to := {}
	var total := 0
	var by_group := {}
	for mi_ in _meshes(src):
		var g := str(mi_.get_meta("group", ""))
		var t := (mi_ as MeshInstance3D).mesh.get_faces().size() / 3
		total += t
		if not by_group.has(g):
			by_group[g] = []
		by_group[g].append([mi_, t])
	stats["tris_before"] = total
	stats["over_hard"] = total > hard_tris
	_cut_plan(by_group, total, target, cut_to)
	for mi_ in _meshes(src):
		var mi := mi_ as MeshInstance3D
		# this surface's bone numbers are places in its own skin: map them to skeleton bones.
		# Its own bind poses may differ from the reference ones by one fixed transform (a part
		# exported at another scale): `fix` carries its vertices over.
		var map := PackedInt32Array()
		var fix := Transform3D()
		var rigid_bone := -1
		if mi.skin:
			var got := false
			for i in mi.skin.get_bind_count():
				var b := mi.skin.get_bind_bone(i)
				if b < 0:
					b = sk.find_bone(str(mi.skin.get_bind_name(i)))
				map.append(b)
				if b >= 0 and binds.has(b):
					var f := (binds[b] as Transform3D).affine_inverse() * mi.skin.get_bind_pose(i)
					if not got:
						fix = f
						got = true
					else:
						bind_spread = maxf(bind_spread, f.origin.distance_to(fix.origin))
		else:
			# no weights: a rigid thing hung on one bone (a held item under a BoneAttachment3D)
			var up: Node = mi.get_parent()
			var local := mi.transform
			while up != null and not (up is BoneAttachment3D) and up != src:
				if up is Node3D:
					local = (up as Node3D).transform * local
				up = up.get_parent()
			if up is BoneAttachment3D:
				rigid_bone = sk.find_bone((up as BoneAttachment3D).bone_name)
			if rigid_bone < 0 or not binds.has(rigid_bone):
				unskinned += 1
				continue
			fix = (binds[rigid_bone] as Transform3D) * sk.get_bone_global_rest(rigid_bone) * local
			# (the item sits where it is at the skeleton's rest pose, then follows that bone)
		var to_skel := fix
		var nbm := to_skel.basis.inverse().transposed()
		for s in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			if verts.is_empty():
				continue
			var normals = arr[Mesh.ARRAY_NORMAL]
			var has_n: bool = normals != null and (normals as PackedVector3Array).size() == verts.size()
			var vc = arr[Mesh.ARRAY_COLOR]
			var bones = arr[Mesh.ARRAY_BONES]
			var weights = arr[Mesh.ARRAY_WEIGHTS]
			var per := 0 if bones == null else (bones as PackedInt32Array).size() / verts.size()
			var mat := (mi.get_surface_override_material(s) if mi.get_surface_override_material(s) else mi.mesh.surface_get_material(s)) as BaseMaterial3D
			var col := mat.albedo_color if mat else Color(0.42, 0.42, 0.43)
			var count := all_v.size()
			var gtag: int = HELD_TAG.get(str(mi.get_meta("slot", "")), 0)
			var pk := _paint_key(pkeys, mi, s) if want_pm else 0
			for i in verts.size():
				if want_pm:
					all_k.append(pk)
				all_g.append(gtag)
				all_v.append(to_skel * verts[i])
				all_n.append((nbm * normals[i]).normalized() if has_n else Vector3.UP)
				all_c.append(col * (vc[i] as Color).linear_to_srgb() if vc != null and mat and mat.vertex_color_use_as_albedo else col)
				# the four heaviest bones of this vertex
				var best := []
				for q in per:
					var w: float = weights[i * per + q]
					if w > 0.0:
						var bi: int = bones[i * per + q]
						best.append([w, map[bi] if bi < map.size() else bi])
				best.sort_custom(func(x, y): return x[0] > y[0])
				var sum := 0.0
				if rigid_bone >= 0:
					best = [[1.0, rigid_bone]]
				for q in mini(4, best.size()):
					sum += best[q][0]
				for q in 4:
					all_b.append(maxi(best[q][1], 0) if q < best.size() else 0)
					all_w.append(best[q][0] / maxf(sum, 1e-9) if q < best.size() else 0.0)
			var idx = arr[Mesh.ARRAY_INDEX]
			if cut_to.has(mi) and idx != null:
				var fewer := _thin(arr, int((idx as PackedInt32Array).size() / 3 * float(cut_to[mi])))
				if not fewer.is_empty() and fewer.size() < (idx as PackedInt32Array).size():
					idx = fewer
			if idx != null and not (idx as PackedInt32Array).is_empty():
				for k in idx:
					all_i.append(count + k)
			else:
				for k in verts.size():
					all_i.append(count + k)
			surfaces += 1
	if all_v.is_empty():
		return PackedByteArray()
	# his template: same bone names. Its clips and its own rest turns stay (a bone no clip drives
	# then stands as it does in his game); only the bone PLACES become ours, taken from the bind poses.
	# A body on another template (a centaur on his four-legged rig) brings that skeleton ALREADY fitted
	# to it, with his clips re-fitted to match, inside its own skinned file: then the source's own
	# skeleton and clips are the template, and nothing is re-seated or re-scaled.
	var own := bool(src.get_meta("own_rig", false))
	var tpl := src if own else (load(RIG_TEMPLATE) as PackedScene).instantiate() as Node3D
	var tsk := AutoRig._find_skeleton(tpl)
	var his_bind := {}             # his bone -> where it is in his bind pose (skeleton space)
	var tref: MeshInstance3D = null
	for old in (_meshes(tpl) if not own else []):
		var c := old as MeshInstance3D
		if c.skin and (tref == null or c.mesh.get_faces().size() > tref.mesh.get_faces().size()):
			tref = c
	if tref:
		for i in tref.skin.get_bind_count():
			var hb := tref.skin.get_bind_bone(i)
			if hb < 0:
				hb = tsk.find_bone(str(tref.skin.get_bind_name(i)))
			if hb >= 0:
				his_bind[hb] = tref.skin.get_bind_pose(i).affine_inverse()
	for old in _meshes(tpl):
		old.get_parent().remove_child(old)
		old.free()
	if not own:
		tsk.transform = AutoRig._to_top(tsk.get_parent(), tpl).affine_inverse() * sk_top
	var our_bind := {}             # his bone -> where OUR bone of that name is in our bind pose
	var missing := []
	for b in tsk.get_bone_count():
		var ours := sk.find_bone(tsk.get_bone_name(b))
		if ours >= 0 and binds.has(ours):
			our_bind[b] = (binds[ours] as Transform3D).affine_inverse()
		else:
			missing.append(tsk.get_bone_name(b))
	# how much bigger or smaller our figure is than his, in skeleton units
	var k := 1.0
	var hd := tsk.find_bone("Head")
	var ft := tsk.find_bone("Foot.L")
	if hd >= 0 and ft >= 0 and his_bind.has(hd) and his_bind.has(ft) and our_bind.has(hd) and our_bind.has(ft):
		k = (our_bind[hd] as Transform3D).origin.distance_to((our_bind[ft] as Transform3D).origin) / maxf((his_bind[hd] as Transform3D).origin.distance_to((his_bind[ft] as Transform3D).origin), 1e-9)
	# our whole bind figure may stand somewhere else than his (turned round, lower): find that one
	# move from the top bone and take it out, so the baked mesh stands where his does
	var move := Transform3D()
	for b in tsk.get_bone_count():
		if tsk.get_bone_parent(b) < 0 and his_bind.has(b) and our_bind.has(b):
			var his_top: Transform3D = his_bind[b]
			his_top.origin *= k
			move = (our_bind[b] as Transform3D) * his_top.affine_inverse()
			break
	if not move.is_equal_approx(Transform3D()):
		var back := move.affine_inverse()
		for b in our_bind.keys():
			our_bind[b] = back * (our_bind[b] as Transform3D)
		for i in all_v.size():
			all_v[i] = back * all_v[i]
			all_n[i] = (back.basis * all_n[i]).normalized()
		stats["bind_figure_moved_back"] = {"turn_deg": str((move.basis.get_euler() * 57.2958).snappedf(0.1)), "shift": str(move.origin.snappedf(0.0001))}
	var ks := PackedFloat64Array()
	if shade > 0.0:
		# shading wants the figure upright in the mini's own space
		var up_v := PackedVector3Array()
		var up_n := PackedVector3Array()
		for i in all_v.size():
			up_v.append(sk_top * all_v[i])
			up_n.append((sk_top.basis * all_n[i]).normalized())
		ks = _shade(up_v, up_n, all_c, all_i, shade)
	# how far our limbs point away from his in the bind pose (a bind offset shows as a stiff pose)
	var off := {}
	for pair in [["UpperArm.L", "LowerArm.L"], ["LowerArm.L", "Wrist.L"], ["UpperArm.R", "LowerArm.R"], ["LowerArm.R", "Wrist.R"], ["UpperLeg.L", "LowerLeg.L"], ["Shoulder.L", "UpperArm.L"]]:
		var a := tsk.find_bone(pair[0])
		var c := tsk.find_bone(pair[1])
		if a >= 0 and c >= 0 and his_bind.has(a) and his_bind.has(c) and our_bind.has(a) and our_bind.has(c):
			var dh := ((his_bind[c] as Transform3D).origin - (his_bind[a] as Transform3D).origin).normalized()
			var do_ := ((our_bind[c] as Transform3D).origin - (our_bind[a] as Transform3D).origin).normalized()
			off["%s to %s" % pair] = {"deg_apart": snappedf(rad_to_deg(dh.angle_to(do_)), 0.1), "his_dir": str(dh.snappedf(0.01)), "our_dir": str(do_.snappedf(0.01))}
	stats["bind_limb_directions"] = off
	var old_at := {}               # his bone -> the place its position keys are measured from
	var new_at := {}
	# parents first (a bone's parent always has a lower number)
	for b in tsk.get_bone_count():
		var par := tsk.get_bone_parent(b)
		var r := tsk.get_bone_rest(b)
		if par < 0:
			# a top bone keeps his rest: that is what stands the figure up and turns it to the front
			old_at[b] = r.origin
			r.origin *= k
			new_at[b] = r.origin
		elif his_bind.has(b) and our_bind.has(b):
			# under a top bone the frame is that bone as it stands in play; elsewhere the parent's bind pose
			var top := tsk.get_bone_parent(par) < 0
			var f_his: Transform3D = (old_at["g%d" % par] if top else his_bind.get(par, Transform3D()))
			var f_our: Transform3D = (new_at["g%d" % par] if top else our_bind.get(par, Transform3D()))
			old_at[b] = (f_his.affine_inverse() * (his_bind[b] as Transform3D)).origin
			r.origin = (f_our.affine_inverse() * (our_bind[b] as Transform3D)).origin
			new_at[b] = r.origin
		else:
			old_at[b] = r.origin
			new_at[b] = r.origin
		if par < 0:
			var was := tsk.get_bone_rest(b)
			old_at["g%d" % b] = was
			new_at["g%d" % b] = r
		tsk.set_bone_rest(b, r)
		tsk.set_bone_pose_position(b, r.origin)
	# only the vertices a triangle still uses, and ONE copy of each (same place, facing, colour and bones)
	var box := AABB(all_v[0], Vector3.ZERO)
	for v in all_v:
		box = box.expand(v)
	var qs := 1.0 / maxf(box.size.length() * 0.00002, 1e-12)
	var seen := {}
	var keep := PackedInt32Array()
	var new_i := PackedInt32Array()
	for q in all_i:
		var key := [Vector3i((all_v[q] * qs).round()), Vector3i((all_n[q] * 24.0).round()), (all_k[q] if want_pm else all_c[q].to_rgba32()) if weld else q, all_b[q * 4] | (all_b[q * 4 + 1] << 8) | (all_b[q * 4 + 2] << 16) | (all_b[q * 4 + 3] << 24), all_g[q]]
		if not seen.has(key):
			seen[key] = keep.size()
			keep.append(q)
		new_i.append(seen[key])
	stats["verts_before_weld"] = all_v.size()
	# one surface for the figure, then one per held item (the same look; a thrown weapon's surface can be left out
	# while its copy flies, see TokenMini.hide_held). Each keeps only its own vertices.
	var mesh := ArrayMesh.new()
	var pmap := []
	for tag in [0, 1, 2]:
		var seen_at := {}
		var pm := {"k": PackedInt32Array(), "s": PackedFloat64Array(), "v": PackedVector3Array()}
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var tri := PackedInt32Array()
		for t in range(0, new_i.size(), 3):
			if int(all_g[keep[new_i[t]]]) != tag:
				continue
			for c3 in 3:
				var kk: int = new_i[t + c3]
				if not seen_at.has(kk):
					seen_at[kk] = seen_at.size()
					var i: int = keep[kk]
					if want_pm:
						pm.k.append(all_k[i])
						pm.s.append(ks[i] if not ks.is_empty() else 1.0)
						pm.v.append(all_v[i])
					st.set_color(all_c[i].srgb_to_linear())
					st.set_normal(all_n[i])
					st.set_bones(PackedInt32Array([_tb(tsk, sk, all_b[i * 4]), _tb(tsk, sk, all_b[i * 4 + 1]), _tb(tsk, sk, all_b[i * 4 + 2]), _tb(tsk, sk, all_b[i * 4 + 3])]))
					st.set_weights(PackedFloat32Array([all_w[i * 4], all_w[i * 4 + 1], all_w[i * 4 + 2], all_w[i * 4 + 3]]))
					st.add_vertex(all_v[i])
				tri.append(seen_at[kk])
		if tri.is_empty():
			continue
		pmap.append(pm)
		for q in tri:
			st.add_index(q)
		st.commit(mesh)
		var mat2 := StandardMaterial3D.new()
		mat2.resource_name = HELD_MAT[tag]
		mat2.vertex_color_use_as_albedo = true
		mat2.roughness = 0.7
		mesh.surface_set_material(mesh.get_surface_count() - 1, mat2)
	var skin := Skin.new()
	for b in tsk.get_bone_count():
		var ours := sk.find_bone(tsk.get_bone_name(b))
		var pose: Transform3D
		if our_bind.has(b):
			pose = (our_bind[b] as Transform3D).affine_inverse()
		else:
			var g := Transform3D()
			var c := b
			while c >= 0:
				g = tsk.get_bone_rest(c) * g
				c = tsk.get_bone_parent(c)
			pose = g.affine_inverse()
		skin.add_named_bind(tsk.get_bone_name(b), pose)
	var out := MeshInstance3D.new()
	out.name = "mini"
	out.mesh = mesh
	out.skin = skin
	tsk.add_child(out)
	out.owner = tpl
	out.skeleton = NodePath("..")
	var ap := TokenMini._find_player(tpl)
	var kept := []
	# optional: let the upper arms hang closer to the body in every clip (his clips hold the arms out
	# for his blocky model). One fixed turn per arm, worked out in the Idle pose.
	var relax := {}                # bone -> turn, in its parent's frame
	if ap and relax_arms_deg != 0.0:
		for lib_name in ap.get_animation_library_list():
			for an in ap.get_animation_library(lib_name).get_animation_list():
				if not str(an).ends_with("|Idle") and str(an) != "Idle":
					continue
				var idle := ap.get_animation_library(lib_name).get_animation(an)
				for t in idle.get_track_count():
					var bn := tsk.find_bone(str(idle.track_get_path(t).get_concatenated_subnames()))
					if bn >= 0 and idle.track_get_type(t) == Animation.TYPE_ROTATION_3D and idle.track_get_key_count(t) > 0:
						tsk.set_bone_pose_rotation(bn, idle.track_get_key_value(t, 0))
		var down := (sk_top.basis.inverse() * Vector3.DOWN).normalized()
		for side in ["L", "R"]:
			if (src.get_meta("holds", []) as Array).has(side):
				continue           # an arm that holds something keeps his pose (a staff would tip over)
			var ua := tsk.find_bone("UpperArm." + side)
			var la := tsk.find_bone("LowerArm." + side)
			if ua < 0 or la < 0:
				continue
			var d := (tsk.get_bone_global_pose(la).origin - tsk.get_bone_global_pose(ua).origin).normalized()
			var axis := d.cross(down)
			if axis.length() < 0.01:
				continue
			var pb := tsk.get_bone_global_pose(tsk.get_bone_parent(ua)).basis.orthonormalized()
			relax[ua] = Quaternion(pb.inverse() * Basis(axis.normalized(), deg_to_rad(relax_arms_deg)) * pb)
		tsk.reset_bone_poses()
		stats["arms_relaxed_deg"] = relax_arms_deg
	# A body may bring a clip of its own for a role (a lamia's "Death": the top slumps over the planted
	# coil). It was made on this body's skeleton, so it replaces the template's clip of the same name
	# and is used as it is: no re-seating, no re-scaling.
	var body_clips := {}           # short name -> Animation
	var sap := TokenMini._find_player(src) if not own else null
	if sap:
		for lib_name in sap.get_animation_library_list():
			for an in sap.get_animation_library(lib_name).get_animation_list():
				body_clips[str(an).get_slice("|", str(an).get_slice_count("|") - 1)] = sap.get_animation_library(lib_name).get_animation(an)
	var own_used := []
	# Our own moves (a second file of clips on his skeleton): the ones this figure can use are put
	# beside his clips and then treated exactly like his below. Cast moves keep their arms as keyed.
	var added := {}                # short clip name -> true
	var no_relax := []
	var roles_out := {}            # role -> full animation name, for the mini's "anims"
	var want: Dictionary = src.get_meta("moves", {})
	var hold_src: Animation = null      # PRIVATE BUILD 2026-12-17 (weapon handling): the pole hold, see "arm_hold"
	var mv_info := {}
	if ap and not want.is_empty():
		var mv := moves_scene(str(src.get_meta("pack_dir", "")), str(src.get_meta("body_id", "")), own, mv_info)
		var map := TokenMini._find_player(mv) if mv else null
		if map:
			var have := {}             # short name -> Animation
			for lib_name in map.get_animation_library_list():
				for an in map.get_animation_library(lib_name).get_animation_list():
					have[str(an).get_slice("|", str(an).get_slice_count("|") - 1)] = map.get_animation_library(lib_name).get_animation(an)
			var lib0: AnimationLibrary = null
			var stem := ""
			var prefix := ""
			for lib_name in ap.get_animation_library_list():
				for an in ap.get_animation_library(lib_name).get_animation_list():
					if str(an) == "Idle" or str(an).ends_with("|Idle"):
						lib0 = ap.get_animation_library(lib_name)
						stem = str(an).trim_suffix("Idle")
						var idle2 := lib0.get_animation(an)
						for t in idle2.get_track_count():
							if idle2.track_get_path(t).get_subname_count() > 0:
								prefix = str(idle2.track_get_path(t)).get_slice(":", 0)
								break
			var bone_of := {}          # a bone's name as a saved file may spell it ("Foot_L") -> ours ("Foot.L")
			for b in tsk.get_bone_count():
				bone_of[tsk.get_bone_name(b).replace(".", "_")] = tsk.get_bone_name(b)
			if lib0 != null and prefix != "":
				for role in want:
					if not want[role] is Array:
						continue
					for cand in want[role]:
						if not have.has(str(cand)):
							continue
						if not added.has(str(cand)):
							var mine2: Animation = (have[str(cand)] as Animation).duplicate(true)
							for t in range(mine2.get_track_count() - 1, -1, -1):
								var bn2 := str(mine2.track_get_path(t).get_concatenated_subnames())
								if tsk.find_bone(bn2) < 0:
									bn2 = str(bone_of.get(bn2.replace(".", "_"), ""))
								if bn2 == "":
									mine2.remove_track(t)
									continue
								mine2.track_set_path(t, NodePath(prefix + ":" + bn2))
							mine2.loop_mode = Animation.LOOP_LINEAR if (mv_info.get("loops", []) as Array).has(str(cand)) else Animation.LOOP_NONE
							lib0.add_animation(stem + str(cand), mine2)
							added[str(cand)] = true
							no_relax.append(str(cand))      # our moves are keyed to be right without the empty-arm turn
						roles_out[role] = stem + str(cand)
						break
				# PRIVATE BUILD 2026-12-17 (weapon handling; Claude Opus): the pole hold of "arm_hold", on this skeleton
				var ah0 = want.get("arm_hold")
				if ah0 is Dictionary and have.has(str(ah0.get("from", ""))):
					hold_src = (have[str(ah0.from)] as Animation).duplicate(true)
					for t in range(hold_src.get_track_count() - 1, -1, -1):
						var bn3 := str(hold_src.track_get_path(t).get_concatenated_subnames())
						if tsk.find_bone(bn3) < 0:
							bn3 = str(bone_of.get(bn3.replace(".", "_"), ""))
						if bn3 == "":
							hold_src.remove_track(t)
							continue
						hold_src.track_set_path(t, NodePath(prefix + ":" + bn3))
		if mv:
			mv.free()
	if ap:
		for lib_name in ap.get_animation_library_list():
			var lib := ap.get_animation_library(lib_name)
			for an in lib.get_animation_list():
				var short := str(an).get_slice("|", str(an).get_slice_count("|") - 1)
				if (not own and not short in RIG_CLIPS and not added.has(short)) or kept.has(short):
					lib.remove_animation(an)
					continue
				kept.append(short)
				var anim := lib.get_animation(an)
				if body_clips.has(short):
					# the track paths of the template's clip say where its skeleton is; the body's clip gets the same
					var prefix := ""
					for t in anim.get_track_count():
						if anim.track_get_path(t).get_subname_count() > 0:
							prefix = str(anim.track_get_path(t)).get_slice(":", 0)
							break
					var mine: Animation = (body_clips[short] as Animation).duplicate(true)
					for t in range(mine.get_track_count() - 1, -1, -1):
						var bn := str(mine.track_get_path(t).get_concatenated_subnames())
						if tsk.find_bone(bn) < 0:
							mine.remove_track(t)
							continue
						mine.track_set_path(t, NodePath(prefix + ":" + bn))
						if mine.track_get_type(t) == Animation.TYPE_ROTATION_3D and relax.has(tsk.find_bone(bn)):
							for key in mine.track_get_key_count(t):
								mine.track_set_key_value(t, key, (relax[tsk.find_bone(bn)] as Quaternion) * (mine.track_get_key_value(t, key) as Quaternion))
					mine.loop_mode = anim.loop_mode
					lib.remove_animation(an)
					lib.add_animation(an, mine)
					own_used.append(short)
					continue
				for t in anim.get_track_count():
					var bone := tsk.find_bone(str(anim.track_get_path(t).get_concatenated_subnames()))
					if bone < 0:
						continue
					if anim.track_get_type(t) == Animation.TYPE_ROTATION_3D and relax.has(bone) and not no_relax.has(short):
						for key in anim.track_get_key_count(t):
							anim.track_set_key_value(t, key, (relax[bone] as Quaternion) * (anim.track_get_key_value(t, key) as Quaternion))
					if anim.track_get_type(t) != Animation.TYPE_POSITION_3D:
						continue
					var o: Vector3 = old_at[bone]
					var nr: Vector3 = new_at[bone]
					# a bone right under the top bone moves in the figure's own upright space: its height
					# is scaled from the ground by OUR height for that bone, so a figure that lies down
					# lies on the base and does not sink (our hips are not exactly k times his)
					var from_ground := tsk.get_bone_parent(bone) >= 0 and tsk.get_bone_parent(tsk.get_bone_parent(bone)) < 0 and absf(o.y) > 0.0005 and nr.y / o.y > 0.0
					for key in anim.track_get_key_count(t):
						var v: Vector3 = anim.track_get_key_value(t, key)
						var w := nr + (v - o) * k
						if from_ground:
							w.y = v.y * (nr.y / o.y)
						anim.track_set_key_value(t, key, w)
	if ap and (str(roles_out.get("idle", "")).contains("Idle_") or str(roles_out.get("idle", "")).contains("Guard_")):
		var wn := "" if str(roles_out.get("walk", "")).contains("Walk_Guard_") else _hold_walk(ap, tsk, str(roles_out.idle))     # (2hsword round 2: our walk in guard is a clip of its own)
		if wn != "":
			roles_out["walk"] = wn
			kept.append(wn.get_slice("|", wn.get_slice_count("|") - 1))
		if str(roles_out.idle).contains("Guard_"):
			# fix round against the standard (2026-12-13): the presented shield stays in front in this mini's other clips too
			for role in roles_out.keys():
				if role in ["idle", "walk", "block"] or not (roles_out[role] is String):
					continue
				var gn := _arm_keep(ap, tsk, str(roles_out.idle), str(roles_out[role]))
				if gn != "":
					roles_out[role] = gn
					kept.append(gn.get_slice("|", gn.get_slice_count("|") - 1))
	# PRIVATE BUILD 2026-12-18 (weapon handling 2; Claude Opus): pick_moves "light_keep": the light's arm in these roles' clips is
	# kept as his Idle holds it (first key), so the light hand stays at the side in a gun's shot
	var lk = want.get("light_keep")
	if ap and lk is Dictionary:
		var his_idle := ""
		for ln in ap.get_animation_library_list():
			for an in ap.get_animation_library(ln).get_animation_list():
				if str(an).get_slice("|", str(an).get_slice_count("|") - 1) == "Idle":
					his_idle = str(an)
		for role in (lk.get("roles", []) as Array):
			if his_idle != "" and roles_out.get(role) is String:
				var kn := _arm_keep(ap, tsk, his_idle, str(roles_out[role]), "Shoulder." + str(lk.get("side", "L")))
				if kn != "":
					roles_out[role] = kn
					kept.append(kn.get_slice("|", kn.get_slice_count("|") - 1))
	# PRIVATE BUILD 2026-12-18 (weapon fix 2; Claude Opus): pick_moves "throw_keep": in a left-hand throw the right arm (shield or
	# light) is kept as the mini holds it: the presented shield of its Idle_Shield / Idle_Buckler, else his Idle (first key)
	var tkp = want.get("throw_keep")
	if ap and tkp is Dictionary:
		var src_hold := str(roles_out.get("idle", "")) if (str(roles_out.get("idle", "")).contains("Idle_Shield") or str(roles_out.get("idle", "")).contains("Idle_Buckler")) else ""
		if src_hold == "":
			for ln in ap.get_animation_library_list():
				for an in ap.get_animation_library(ln).get_animation_list():
					if str(an).get_slice("|", str(an).get_slice_count("|") - 1) == "Idle":
						src_hold = str(an)
		for role in (tkp.get("roles", []) as Array):
			if src_hold != "" and roles_out.get(role) is String and not str(roles_out[role]).ends_with("_G"):
				var tn := _arm_keep(ap, tsk, src_hold, str(roles_out[role]), "Shoulder." + str(tkp.get("side", "R")))
				if tn != "":
					roles_out[role] = tn
					kept.append(tn.get_slice("|", tn.get_slice_count("|") - 1))
	# PRIVATE BUILD 2026-12-17 (weapon handling; Claude Opus): the pole arm held from the pole hold in every clip of this mini but the
	# pole's own moves (pick_moves "arm_hold"); his Idle, Walk and HitRecieve too when the mini has no hold clip of its own
	var ah = want.get("arm_hold")
	if ap and ah is Dictionary and hold_src == null:
		for ln in ap.get_animation_library_list():
			for an in ap.get_animation_library(ln).get_animation_list():
				if str(an).get_slice("|", str(an).get_slice_count("|") - 1) == str(ah.get("from", "")):
					hold_src = ap.get_animation_library(ln).get_animation(an)      # (one of his clips)
	if ap and ah is Dictionary and hold_src != null:
		var his := {"idle": "Idle", "walk": "Walk", "hit": "HitRecieve"}
		for role in his:
			if not roles_out.has(role):
				for ln in ap.get_animation_library_list():
					for an in ap.get_animation_library(ln).get_animation_list():
						if str(an).get_slice("|", str(an).get_slice_count("|") - 1) == his[role]:
							roles_out[role] = str(an)
		var turn: Dictionary = pole_hold_body.get(str(src.get_meta("body_id", "")), ah.get("turn", {}))
		var pose := _pole_pose(tsk, hold_src, hold_src.length * float(ah.get("at", 0.5)), "Shoulder." + str(ah.get("side", "R")), turn)
		# A clip with no turn for a bone of the pole arm (the lamia's Death has no wrist) keeps that bone as the clip before left it:
		# the hold, whose wrist is turned to keep the pole upright, so the falling pole went through the body. Such a clip gets the
		# arm as this mini's own idle (before the hold) leaves it, as it was without the hold (a copy; clips with all the arm's tracks
		# are not touched)
		var idle0: Animation = hold_src
		if roles_out.get("idle") is String and ap.has_animation(str(roles_out["idle"])):
			idle0 = ap.get_animation(str(roles_out["idle"]))
		var plain := _pole_pose(tsk, idle0, idle0.length * float(ah.get("at", 0.5)), "Shoulder." + str(ah.get("side", "R")), {})
		for ln in ap.get_animation_library_list():
			var lib1 := ap.get_animation_library(ln)
			for an in lib1.get_animation_list():
				var miss := []
				for path in plain:
					# (helper 3, 2026-12-18: the arm only, not the fingers: a finger the clip leaves unturned keeps the grip it had)
					if not (str(path).get_slice(":", 1).get_slice(".", 0) in ["Shoulder", "UpperArm", "LowerArm", "Wrist"]):
						continue
					if lib1.get_animation(an).find_track(NodePath(path), Animation.TYPE_ROTATION_3D) < 0:
						miss.append(path)
				if miss.is_empty():
					continue
				var fill: Animation = lib1.get_animation(an).duplicate(true)
				for path in miss:
					var w2 := fill.add_track(Animation.TYPE_ROTATION_3D)
					fill.track_set_path(w2, NodePath(path))
					fill.track_insert_key(w2, 0.0, plain[path])
					# a second key a hair apart (0.03 degrees): a track whose keys are all the same is left out
					# when the saved mini is read back, and the clip would keep the bone as the clip before left it again
					fill.track_insert_key(w2, maxf(fill.length, 0.001), (plain[path] as Quaternion) * Quaternion(Vector3.RIGHT, 0.0005))
				lib1.remove_animation(an)
				lib1.add_animation(an, fill)
		for role in roles_out.keys():
			if role in (ah.get("own", []) as Array) or not (roles_out[role] is String):
				continue
			var pn := _arm_hold(ap, pose, str(roles_out[role]))
			if pn != "":
				roles_out[role] = pn
				kept.append(pn.get_slice("|", pn.get_slice_count("|") - 1))
	if want_pm:
		stats["paint"] = {"keys": _paint_keys(pkeys), "surfaces": pmap}
	stats["tris"] = all_i.size() / 3
	stats["verts"] = keep.size()
	stats["surfaces"] = surfaces
	stats["surfaces_without_weights"] = unskinned
	stats["bones"] = tsk.get_bone_count()
	stats["bones_missing_in_source"] = missing
	stats["bind_spread"] = snappedf(bind_spread, 0.0001)
	stats["clip_scale"] = snappedf(k, 0.001)
	stats["clips"] = kept
	stats["clips_from_body"] = own_used
	stats["moves"] = added.keys()
	stats["roles"] = roles_out
	stats["moves_file"] = str(mv_info.get("file", ""))
	stats["template"] = "own" if own else "person"
	var bytes := PictureMini.scene_to_glb(tpl)
	if not own:
		tpl.free()
	return bytes


## The recipe built from the SKINNED part files, on one skeleton, ready for bake_skinned(); null when
## the body or any chosen part has no skinned file (`why[0]` says which): the static bake is used then.
static func assemble_skinned(pack: Dictionary, dir: String, recipe_in: Dictionary, why := [""]) -> Node3D:
	var recipe := resolve(pack, recipe_in)
	var body_id := str(recipe.get("body", ""))
	var body: Dictionary = pack.get("bodies", {}).get(body_id, {})
	if str(body.get("skinned", "")) == "":
		why[0] = "this body has no skinned file"
		return null
	# a body whose top half is the standard body on the same skeleton takes that body's skinned parts
	var sk_id := str(body.get("skinned_parts_from", body_id))
	var parts: Dictionary = (recipe.get("parts", {}) as Dictionary).duplicate()
	for slot in parts.keys():
		if not fits(pack, pack.parts.get(parts[slot], {}), body_id):
			parts.erase(slot)
	var hidden := {}
	var files := []                # [file, group]
	for slot in parts:
		var e: Dictionary = pack.parts[parts[slot]]
		_add_hidden_pieces(hidden, e, body_id)
		var rel := ""
		if slot in ["hand_r", "hand_l"]:
			rel = str((e.get("skinned_side", {}) as Dictionary).get(sk_id, {}).get(slot, ""))
			var need := str(e.get("needs_hand", ""))
			if need != "":
				# the hand that holds it: one that has a skinned file
				var hand := ""
				for id in pack.parts:
					var he: Dictionary = pack.parts[id]
					if str(he.get("slot", "")) == "hand_shape" and str(he.get("replaces", "")) == slot and str(he.get("tags", "")).split(" ", false).has(need) and (he.get("skinned", {}) as Dictionary).has(sk_id):
						hand = str(he.skinned[sk_id])
						hidden[str(he.get("replaces", slot))] = true
						break
				if hand == "":
					why[0] = "no skinned %s hand for the %s" % [need, MiniParts.slot_name(slot).to_lower()]
					return null
				files.append([hand, "hand", "body", body.get("default_colours")])
		elif e.get("bald") is Dictionary and (e.bald as Dictionary).has(wear_body(pack, body_id)) and not parts.has("hair"):
			# no scalp hair worn: the bald cut is the right one, and it must have its own skinned file
			rel = str((e.get("skinned_bald", {}) as Dictionary).get(sk_id, ""))
			if rel == "":
				why[0] = "%s has no skinned file for a head without hair" % str(e.get("name", parts[slot]))
				return null
		elif parts.has("outfit") and slot != "outfit" and (e.get("skinned_wide", {}) as Dictionary).has(sk_id):
			rel = str(e.skinned_wide[sk_id])
		else:
			rel = str((e.get("skinned", {}) as Dictionary).get(sk_id, ""))
			var fitted := fitted_file(e, parts, "skinned", sk_id)      # PRIVATE BUILD 2026-12-17 (hat fitting; Claude Opus)
			if fitted != "":
				rel = fitted
		if rel == "":
			why[0] = "%s has no skinned file" % str(e.get("name", parts[slot]))
			return null
		files.append([rel, str(slot), str(slot), e.get("default_colours")])
	# clothing-ranged2 (2026-12-13), as in assemble(): a rigid-hand body's other hand closes on a two-hand weapon or a bow
	if sk_id in RIGID_HANDS:
		for slot in ["hand_r", "hand_l"]:
			var other := "hand_l" if slot == "hand_r" else "hand_r"
			if not parts.has(slot) or parts.has(other) or hidden.has(other):
				continue
			var item := str(parts[slot]).get_file()
			if str(pack.parts[parts[slot]].get("needs_hand", "")) != "grip" or not (item in SHOULDER_GUNS or item in TWO_HAND_BLADES or item in STAFF_LIKE or item in BOWS):
				continue
			for id in pack.parts:
				var he: Dictionary = pack.parts[id]
				if str(he.get("slot", "")) == "hand_shape" and str(he.get("replaces", "")) == other and str(he.get("tags", "")).split(" ", false).has("grip") and (he.get("skinned", {}) as Dictionary).has(sk_id):
					files.append([str(he.skinned[sk_id]), "hand", "body", body.get("default_colours")])
					hidden[other] = true
					break
	var quad := str(body.get("template", "person")) != "person"
	var no_up := worn_no_arms_up(pack, parts, body_id)
	# (empty hands stay the OPEN hands: the punch and the cheer close them into fists inside the clip)
	var scenes := []
	var b := part_scene(dir, str(body.skinned))
	if b == null:
		why[0] = "the body's skinned file could not be read"
		return null
	for mi in _meshes(b):
		mi.set_meta("group", "head" if str(mi.name) == "head" else ("hand" if str(mi.name).begins_with("hand_") else "body"))
	tag_part(b, "body", body.get("default_colours"))
	scenes.append(b)
	for f in files:
		var n := part_scene(dir, f[0])
		if n == null:
			why[0] = "%s could not be read" % f[0]
			for sc in scenes:
				sc.free()
			return null
		for mi in _meshes(n):
			mi.set_meta("group", "hand" if str(f[1]).begins_with("hand_") else f[1])
		tag_part(n, str(f[2]), f[3], body.get("default_colours"))
		scenes.append(n)
	var top := join_skinned(scenes, hidden.keys())
	if top:
		var holds := []
		if parts.has("hand_r"):
			holds.append("R")
		if parts.has("hand_l"):
			holds.append("L")
		top.set_meta("holds", holds)
		# Bodies sharing a rig template can supply a different set of authored moves.
		var move_roles = body.get("move_roles")
		top.set_meta("moves", move_roles if move_roles is Dictionary else _cannon_shot_for_body(pick_moves(parts, quad, no_up, worn_move_swaps(pack, parts, body_id)), parts, body_id))
		top.set_meta("pack_dir", dir)
		top.set_meta("body_id", body_id)
		top.set_meta("own_rig", str(body.get("template", "person")) != "person")
		paint(top, recipe.get("colours", {}), Color(str(pack.get("resin", "#6b6b6e"))), pack.get("region_defaults", {}), str(recipe.get("paint", "resin")) == "defaults")
	return top


## A recipe baked the best way there is: skinned (it moves on his table) when every chosen part has
## a skinned file, else the static bake. -> {bytes, skinned, why, stats}
## `live`: the workshop's preview, whose colours change without a new bake (stats.paint, see MiniColours).
static func bake_recipe(pack: Dictionary, dir: String, recipe: Dictionary, shade := 0.0, live := false) -> Dictionary:
	var why := [""]
	var stats := {"want_paint": true} if live else {}
	var top := assemble_skinned(pack, dir, recipe, why)
	if top:
		var bytes := bake_skinned(top, stats, shade, target_tris)
		top.free()
		if not bytes.is_empty():
			return {"bytes": bytes, "skinned": true, "why": "", "stats": stats}
		why[0] = "the skinned bake failed"
	var m := assemble(pack, dir, recipe)
	if m == null:
		return {"bytes": PackedByteArray(), "skinned": false, "why": why[0], "stats": stats}
	stats = {"want_paint": true} if live else {}
	var out := bake(m, stats, shade, target_tris)
	m.free()
	return {"bytes": out, "skinned": false, "why": why[0], "stats": stats}


## Skinned part files (each with its own copy of the same skeleton) put on ONE skeleton: the first
## scene keeps its skeleton, the others hand their surfaces over. `hide` = body piece names left out.
## Returns the first scene, ready for paint() and bake_skinned().
static func join_skinned(scenes: Array, hide := []) -> Node3D:
	if scenes.is_empty():
		return null
	var top := scenes[0] as Node3D
	var sk := AutoRig._find_skeleton(top)
	if sk == null:
		return null
	for mi in _meshes(top):
		if hide.has(str(mi.name)):
			mi.get_parent().remove_child(mi)
			mi.free()
	for i in range(1, scenes.size()):
		var other := scenes[i] as Node3D
		var osk := AutoRig._find_skeleton(other)
		if osk == null or osk.get_bone_count() != sk.get_bone_count():
			notes.append("A part's skeleton does not match the body's; left off.")
			continue
		var same := true
		for b in sk.get_bone_count():
			if sk.get_bone_name(b) != osk.get_bone_name(b):
				same = false
		if not same:
			notes.append("A part's bones are in another order; left off.")
			continue
		for mi in _meshes(other):
			mi.get_parent().remove_child(mi)
			mi.owner = null            # (it leaves its own file's scene)
			sk.add_child(mi)
			(mi as MeshInstance3D).skeleton = NodePath("..")
		other.free()
	return top


static func _tb(tsk: Skeleton3D, sk: Skeleton3D, ours: int) -> int:
	return maxi(tsk.find_bone(sk.get_bone_name(ours)), 0)


## Soft baked shadow, without ray casting: the figure's surface is dropped into a grid of small
## cells; a vertex is darker the more filled cells lie a short way out along and around its normal.
static func _shade(verts: PackedVector3Array, normals: PackedVector3Array, cols: PackedColorArray, idx: PackedInt32Array, strength: float) -> PackedFloat64Array:
	var ks := _shade_k(verts, normals, idx, strength)
	for i in verts.size():
		cols[i] = Color(cols[i].r * ks[i], cols[i].g * ks[i], cols[i].b * ks[i], 1.0)
	return ks


## The shading factor of each vertex (what _shade multiplies the colours by).
static func _shade_k(verts: PackedVector3Array, normals: PackedVector3Array, idx: PackedInt32Array, strength: float) -> PackedFloat64Array:
	const CELL := 0.02
	var ks := PackedFloat64Array()
	ks.resize(verts.size())
	var lo := verts[0]
	var hi := verts[0]
	for v in verts:
		lo = lo.min(v)
		hi = hi.max(v)
	var filled := {}
	for t in range(0, idx.size(), 3):
		var a := verts[idx[t]]
		var b := verts[idx[t + 1]]
		var c := verts[idx[t + 2]]
		var n := int(ceil(maxf(a.distance_to(b), maxf(b.distance_to(c), c.distance_to(a))) / (CELL * 0.7)))
		n = clampi(n, 1, 12)
		for i in n + 1:
			for j in n + 1 - i:
				var q := a + (b - a) * (float(i) / n) + (c - a) * (float(j) / n)
				filled[Vector3i(((q - lo) / CELL).floor())] = true
	var height := maxf(hi.y - lo.y, 0.01)
	for i in verts.size():
		var nrm := normals[i]
		var side := nrm.cross(Vector3.UP if absf(nrm.y) < 0.9 else Vector3.RIGHT).normalized()
		var side2 := nrm.cross(side)
		var hit := 0.0
		var total := 0.0
		for d: float in [0.035, 0.065, 0.1]:
			for dir: Vector3 in [nrm, (nrm + side * 0.8).normalized(), (nrm - side * 0.8).normalized(), (nrm + side2 * 0.8).normalized(), (nrm - side2 * 0.8).normalized()]:
				var w: float = 1.0 - d * 5.0
				total += w
				if filled.has(Vector3i(((verts[i] + dir * d - lo) / CELL).floor())):
					hit += w
		var ao := 1.0 - 0.75 * strength * (hit / total)
		var ramp := lerpf(1.0 - 0.22 * strength, 1.0 + 0.06 * strength, (verts[i].y - lo.y) / height)
		ks[i] = clampf(ao * ramp, 0.2, 1.1)
	return ks
