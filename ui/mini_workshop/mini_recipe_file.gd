class_name MiniRecipeFile
extends RefCounted
## PRIVATE BUILD 2026-12-17 (the mini's recipe in the character file; Claude Opus).
## A character file already carries its own mini ("mini_file": the finished .glb). For a mini made from parts it now
## also carries the parts it was made from: "mini_file": {..., "recipe": {...}}, so that on another PC (or in the
## Sheet Maker) the mini can be edited, dressed in the character's gear and recoloured as at home. The format is in
## RECIPE-FORMAT.md. What comes out of a file is untrusted: clean() keeps only known values within size limits, and
## anything missing, damaged or too new is ignored without an error (the mini then works as it did before: as is).

const FORMAT := 1                 # this build writes and reads format 1; a higher number is ignored (too new)
const MAX_JSON := 8192            # the whole recipe as JSON text, at most
const MAX_PARTS := 24
const MAX_COLOURS := 64
const PAINTS := ["defaults", "resin"]
const FIGURES := ["", "f", "m"]

static var _id_re: RegEx
static var _word_re: RegEx
static var _colour_re: RegEx


static func _res() -> void:
	if _id_re == null:
		_id_re = RegEx.create_from_string("^[a-z0-9_-]{1,40}/[a-z0-9_.-]{1,60}$")
		_word_re = RegEx.create_from_string("^[a-z0-9_ -]{1,40}$")
		_colour_re = RegEx.create_from_string("^#[0-9a-fA-F]{6}$")


## What goes in the file for a user mini: its recipe (no name) and, for an automatic mini, how it was picked.
## {} when the mini is not one made from parts.
static func for_file(meta: Dictionary) -> Dictionary:
	if str(meta.get("made", "")) != "parts" or not (meta.get("recipe") is Dictionary):
		return {}
	var r: Dictionary = meta.recipe
	var out := {"format": FORMAT, "body": str(r.get("body", "")), "parts": (r.get("parts", {}) as Dictionary).duplicate(true) if r.get("parts") is Dictionary else {},
		"colours": (r.get("colours", {}) as Dictionary).duplicate(true) if r.get("colours") is Dictionary else {}, "paint": str(r.get("paint", "resin"))}
	if meta.get("auto") is Dictionary:
		var a: Dictionary = meta.auto
		out["auto"] = {"race": str(a.get("race", "")), "class": str(a.get("class", "")), "figure": str(a.get("figure", "")), "look": int(a.get("look", 0))}
	return clean(out)


## The recipe from a file, cleaned: {} if it is missing, damaged, too big or too new. With a pack ({} = none
## known), the body, every part and every colour area must be ones the pack has.
static func clean(r, pack := {}) -> Dictionary:
	_res()
	if not (r is Dictionary):
		return {}
	var d: Dictionary = r
	if JSON.stringify(d).length() > MAX_JSON:
		return {}
	var f = d.get("format")
	if not (f is float or f is int) or int(f) != f or int(f) < 1 or int(f) > FORMAT:
		return {}
	var body = d.get("body")
	if not (body is String) or not _word_re.search(body) or str(body).contains(" "):
		return {}
	if not pack.is_empty() and not (pack.get("bodies", {}) as Dictionary).has(body):
		return {}
	var slots := {}
	for s in MiniParts.SLOTS:
		slots[str(s[0])] = true
	var parts = d.get("parts")
	if not (parts is Dictionary) or (parts as Dictionary).size() > MAX_PARTS:
		return {}
	var out_parts := {}
	for k in parts:
		var v = parts[k]
		if not (k is String) or not slots.has(k) or not (v is String) or not _id_re.search(v) or str(v).contains(".."):
			return {}
		if not pack.is_empty() and not (pack.get("parts", {}) as Dictionary).has(v):
			return {}
		out_parts[k] = v
	var areas := {}
	for a in pack.get("areas", []):
		if a is Array and not a.is_empty():
			areas[str(a[0])] = true
	var colours = d.get("colours", {})
	if not (colours is Dictionary) or (colours as Dictionary).size() > MAX_COLOURS:
		return {}
	var out_col := {}
	for k in colours:
		var v = colours[k]
		if not (k is String) or not (v is String) or not _colour_re.search(v):
			return {}
		var bits := str(k).split(":")
		if bits.size() > 2 or (bits.size() == 2 and not slots.has(bits[0])):
			return {}
		var area := bits[bits.size() - 1]
		if not _word_re.search(area) or area.contains(" ") or (not areas.is_empty() and not areas.has(area)):
			return {}
		out_col[k] = v
	var paint = d.get("paint", "resin")
	if not (paint is String) or not PAINTS.has(paint):
		return {}
	var out := {"format": FORMAT, "body": body, "parts": out_parts, "colours": out_col, "paint": paint}
	if d.has("auto"):
		var a = d.auto
		if not (a is Dictionary):
			return {}
		var look = a.get("look", 0)
		var fig = a.get("figure", "")
		var race = a.get("race", "")
		var cls = a.get("class", "")
		if not (look is float or look is int) or int(look) != look or look < 0 or look > 2147483647:
			return {}
		if not (fig is String) or not FIGURES.has(fig):
			return {}
		for w in [race, cls]:
			if not (w is String) or (w != "" and not _word_re.search(w)):
				return {}
		out["auto"] = {"race": race, "class": cls, "figure": fig, "look": int(look)}
	return out


## The meta a mini stored from a file gets from its cleaned recipe (merged over {name, anims}); the rig template and
## body height come from this PC's pack, as when the mini is made here.
static func meta_from(clean_recipe: Dictionary, pk := {}) -> Dictionary:
	if clean_recipe.is_empty():
		return {}
	var rec := {"v": 1, "body": clean_recipe.body, "parts": (clean_recipe.parts as Dictionary).duplicate(), "colours": (clean_recipe.colours as Dictionary).duplicate(), "paint": clean_recipe.paint}
	var m := {"made": "parts", "recipe": rec}
	if clean_recipe.has("auto"):
		m["auto"] = (clean_recipe.auto as Dictionary).duplicate()
	if not pk.is_empty():
		m["template"] = str(pk.get("bodies", {}).get(str(clean_recipe.body), {}).get("template", "person"))
		m["body_height"] = MiniAssembler.body_height(pk, str(clean_recipe.body))
	return m


## The pack the game builds minis from, for clean() ({} when there is none: then only the form is checked).
static func pack() -> Dictionary:
	var dir := str(MiniWorkshop.default_pack)
	if dir == "" or not FileAccess.file_exists(dir.path_join("pack.json")):
		return {}
	return MiniAssembler.load_pack(dir)
