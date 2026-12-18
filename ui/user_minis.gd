class_name UserMinis
extends RefCounted
## Your own 3D minis: a .glb / .gltf you import is stored as one self-contained .glb named by its
## content hash (saves/minis while developing, minis/ next to the exe in a build), with a small
## .json beside it: {name, anims: {role: animation name}}. Ids look like "user:<hash>".
## Online the file travels to the other players (TableNet, in chunks); the hash names it everywhere.

const MAX_BYTES := 10 * 1024 * 1024

static var _scenes := {}        # hash -> generated scene (duplicated per token)


static func dir() -> String:
	if OS.has_feature("template"):
		return preload("res://ui/session.gd").app_dir().path_join("minis")
	return ProjectSettings.globalize_path("res://saves/minis")


static func hash_of(id: String) -> String:
	return id.trim_prefix("user:")


static func path(h: String) -> String:
	return dir().path_join(h + ".glb")


static func has(h: String) -> bool:
	return FileAccess.file_exists(path(h))


static func meta(h: String) -> Dictionary:
	var j = JSON.parse_string(FileAccess.get_file_as_string(dir().path_join(h + ".json")))
	return j if j is Dictionary else {"name": "My mini", "anims": {}}


static func save_meta(h: String, m: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(dir())
	var f := FileAccess.open(dir().path_join(h + ".json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(m, "\t"))
	f.close()


## A catalog entry like data/minis.json's.
static func info(id: String) -> Dictionary:
	var h := hash_of(id)
	if not has(h):
		return {}
	var m := meta(h)
	return {"id": "user:" + h, "name": str(m.get("name", "My mini")), "group": "My minis", "file": path(h), "tags": "", "anims": m.get("anims", {}), "user": true}


static func list() -> Array:
	var out := []
	var d := DirAccess.open(dir())
	if d == null:
		return out
	for f in d.get_files():
		if f.ends_with(".glb"):
			if str(meta(f.get_basename()).get("dressed_of", "")) != "":
				continue       # a mini dressed in its character's gear (equip-on-mini prototype): not a mini of its own
			out.append(info("user:" + f.get_basename()))
	out.sort_custom(func(a, b): return str(a.name) < str(b.name))
	return out


## Imports a .glb / .gltf. Returns {id} or {why}.
static func import_file(src: String) -> Dictionary:
	var ext := src.get_extension().to_lower()
	if not ext in ["glb", "gltf"]:
		return {"why": "Pick a .glb or .gltf file."}
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_file(src, st) != OK:
		return {"why": "That file couldn't be read as a 3D model."}
	var bytes: PackedByteArray
	if ext == "glb":
		bytes = FileAccess.get_file_as_bytes(src)
	else:
		# a .gltf can have its buffers and textures in other files: write one .glb with everything
		var tmp := dir().path_join("_import.glb")
		DirAccess.make_dir_recursive_absolute(dir())
		if doc.write_to_filesystem(st, tmp) != OK:
			return {"why": "That .gltf couldn't be packed into one file."}
		bytes = FileAccess.get_file_as_bytes(tmp)
		DirAccess.remove_absolute(tmp)
	if bytes.size() > MAX_BYTES:
		return {"why": "That model is %.1f MB; the limit is 10 MB (so it can be sent to the other players)." % (bytes.size() / 1048576.0)}
	var h := save_bytes(bytes, {"name": src.get_file().get_basename().capitalize(), "anims": {}})
	if h == "":
		return {"why": "Couldn't save it."}
	return {"id": "user:" + h}


## Stores a mini's bytes (from an import or from the network). Returns its hash ("" on failure).
static func save_bytes(bytes: PackedByteArray, m: Dictionary, want_hash := "") -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	var h := ctx.finish().hex_encode().substr(0, 16)
	if want_hash != "" and h != want_hash:
		return ""          # damaged on the way
	DirAccess.make_dir_recursive_absolute(dir())
	var f := FileAccess.open(path(h), FileAccess.WRITE)
	if f == null:
		return ""
	f.store_buffer(bytes)
	f.close()
	if not FileAccess.file_exists(dir().path_join(h + ".json")):
		save_meta(h, m)
	return h


static func delete(id: String) -> void:
	var h := hash_of(id)
	DirAccess.remove_absolute(path(h))
	DirAccess.remove_absolute(dir().path_join(h + ".json"))
	_scenes.erase(h)


## A fresh copy of the model (null if it's missing or broken).
static func instantiate(id: String) -> Node3D:
	var h := hash_of(id)
	if not _scenes.has(h):
		if not has(h):
			return null
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		if doc.append_from_file(path(h), st) != OK:
			return null
		var n := doc.generate_scene(st)
		if n == null:
			return null
		PictureMini.use_vertex_colours(n)
		_scenes[h] = n
	return (_scenes[h] as Node).duplicate() as Node3D


## Animation names in the model (for the clip mapping).
static func animations(id: String) -> PackedStringArray:
	var n := instantiate(id)
	if n == null:
		return PackedStringArray()
	var ap := TokenMini._find_player(n)
	var out := ap.get_animation_list() if ap else PackedStringArray()
	n.free()
	return out


## A character file carries its own mini (made from a picture, or imported) so it works on another
## PC or in the other app (the Sheet Maker keeps its files in its own folder): "mini_file" =
## {hash, name, anims, glb (base64)}. Only for minis up to 3 MB.
const EMBED_MAX := 3 * 1024 * 1024


static func embed(d: Dictionary) -> void:
	d.erase("mini_file")
	var id := str(d.get("mini", ""))
	if not id.begins_with("user:") or not has(hash_of(id)):
		return
	var bytes := FileAccess.get_file_as_bytes(path(hash_of(id)))
	if bytes.is_empty() or bytes.size() > EMBED_MAX:
		return
	var m := meta(hash_of(id))
	d["mini_file"] = {"hash": hash_of(id), "name": str(m.get("name", "My mini")), "anims": m.get("anims", {}), "glb": Marshalls.raw_to_base64(bytes)}
	# PRIVATE BUILD 2026-12-17 (recipe in the character file; Claude Opus): a mini made from parts also carries what it
	# is made from, so another PC can edit, dress and recolour it (RECIPE-FORMAT.md)
	var rec := MiniRecipeFile.for_file(m)
	if not rec.is_empty():
		d.mini_file["recipe"] = rec


## Stores the mini a character file carries, if this PC doesn't have it yet. Returns true if stored.
static func adopt(d: Dictionary) -> bool:
	var e = d.get("mini_file")
	if not (e is Dictionary):
		return false
	var h := str(e.get("hash", ""))
	if h.length() != 16 or not h.is_valid_hex_number():
		return false
	# PRIVATE BUILD 2026-12-17 (recipe in the character file; Claude Opus): the parts it is made from, cleaned ({} if
	# missing, damaged or too new: then it is stored as before, as is)
	var rec := MiniRecipeFile.clean(e.get("recipe"), MiniRecipeFile.pack()) if e.has("recipe") else {}
	if has(h):
		# already here: a copy stored before without its recipe gets it now (one made here keeps its own)
		var mine := meta(h)
		if not rec.is_empty() and not (mine.get("recipe") is Dictionary):
			mine.merge(MiniRecipeFile.meta_from(rec, MiniRecipeFile.pack()), true)
			save_meta(h, mine)
		return false
	var raw := str(e.get("glb", ""))
	if raw.length() > EMBED_MAX * 2:
		return false
	var bytes := Marshalls.base64_to_raw(raw)
	var m := {"name": str(e.get("name", "My mini")).substr(0, 60), "anims": e.get("anims", {}) if e.get("anims") is Dictionary else {}}
	m.merge(MiniRecipeFile.meta_from(rec, MiniRecipeFile.pack()), true)
	return save_bytes(bytes, m, h) == h
