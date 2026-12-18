class_name ItemArt
extends RefCounted
## The official item pictures (tools/fetch_item_images.py -> assets/items/<version>/<itemId>.webp,
## <itemId>-lg.webp for the large one). Items without a picture (homebrew, crafted) get none.

const DIR := "res://assets/items"
static var _cache := {}
static var _versions: Array = []


static func safe_name(item_id: String) -> String:
	var out := ""
	for ch in item_id:
		var ok := (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch == "-" or ch == "_"
		out += ch if ok else "-"
	return out


## Picture folders, newest first (a sheet from an older ruleset falls back to newer pictures).
static func versions() -> Array:
	if _versions.is_empty():
		var d := DirAccess.open(DIR)
		if d:
			for v in d.get_directories():
				_versions.append(v)
		_versions.sort_custom(func(a, b): return _vkey(a) > _vkey(b))
	return _versions


static func _vkey(v: String) -> int:
	var n := 0
	for p in v.split("."):
		n = n * 1000 + int(p)
	return n


static func path(item_id: String, large := false, version := "") -> String:
	if item_id == "":
		return ""
	var file := safe_name(item_id) + ("-lg" if large else "") + ".webp"
	var order: Array = versions().duplicate()
	if version != "" and order.has(version):
		order.erase(version)
		order.push_front(version)
	for v in order:
		var p := "%s/%s/%s" % [DIR, v, file]
		if ResourceLoader.exists(p):
			return p
	return ""


static func texture(item_id: String, large := false, version := "") -> Texture2D:
	var key := "%s|%s|%s" % [item_id, large, version]
	if _cache.has(key):
		return _cache[key]
	var p := path(item_id, large, version)
	var t: Texture2D = load(p) if p != "" else null
	_cache[key] = t
	return t


static func has_art(item_id: String) -> bool:
	return path(item_id) != ""


## A square picture for lists; click it to see the large picture. null when the item has none.
static func thumb(item_id: String, px := 56, title := "") -> Control:
	var t := texture(item_id)
	if t == null:
		return null
	var r := TextureRect.new()
	r.texture = t
	r.custom_minimum_size = Vector2(px, px)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r.mouse_filter = Control.MOUSE_FILTER_STOP
	r.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	r.tooltip_text = "Click for a larger picture"
	r.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			show_large(r, item_id, title))
	return r


## A window with the large picture over `owner`'s scene.
static func show_large(owner: Node, item_id: String, title := "") -> void:
	var t := texture(item_id, true)
	if t == null:
		t = texture(item_id)
	if t == null or owner == null or not owner.is_inside_tree():
		return
	var w := AcceptDialog.new()
	w.title = title if title != "" else "Item"
	w.ok_button_text = "Close"
	var r := TextureRect.new()
	r.texture = t
	r.custom_minimum_size = Vector2(360, 360)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	w.add_child(r)
	w.confirmed.connect(w.queue_free)
	w.canceled.connect(w.queue_free)
	owner.get_tree().root.add_child(w)
	w.popup_centered()
