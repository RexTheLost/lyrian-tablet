class_name MiniParts
extends RefCounted
## PRIVATE PROTOTYPE (not the author's code). What the parts pack offers: the slots, which parts fit
## a slot and a body, thumbnails, a random recipe. The pack itself is read by MiniAssembler.

## Slot id, the name shown, and what "nothing here" is called. A hand item fits either hand slot.
const SLOTS := [
	["head", "Head / short hair", "Bald head"],
	["hair", "Long hair", "None"],
	["outfit", "Outfit", "None"],
	["armour", "Armour", "None"],
	["ears", "Ears", "None"],
	["horns", "Horns", "None"],
	["tail", "Tail", "None"],
	["wings", "Wings", "None"],
	["cloak", "Cloak / cape", "None"],
	["headgear", "Head gear", "None"],
	["backgear", "Back gear", "None"],
	["belt", "Belt", "None"],
	["hand_r", "Right hand", "Empty"],
	["hand_l", "Left hand", "Empty"],
]

static var _thumbs := {}


static func slot_name(slot: String) -> String:
	for s in SLOTS:
		if s[0] == slot:
			return s[1]
	return slot


static func none_name(slot: String) -> String:
	for s in SLOTS:
		if s[0] == slot:
			return s[2]
	return "None"


## The part ids that can go in `slot` on `body`, in the pack's order. `filter_tag` (a Race filter
## pick) hides parts made for another race; `search` matches the name and the tags. `worn` (slot -> id, the
## recipe's parts): a part that cannot be worn with them (a "clash" by part id: a hat that cannot fit over these
## ears) is not offered (PRIVATE BUILD 2026-12-17, hat fitting; Claude Opus).
static func for_slot(pack: Dictionary, slot: String, body: String, filter_tag := "", search := "", worn := {}) -> Array:
	var want := "hand" if slot.begins_with("hand_") else slot
	var races: Array = []
	for group in pack.get("filters", {}).values():
		races.append_array(group)
	var words := search.to_lower().strip_edges().split(" ", false)
	var out := []
	for id in pack.get("parts", {}):
		var e: Dictionary = pack.parts[id]
		if str(e.get("slot", "")) != want:
			continue
		if not MiniAssembler.fits(pack, e, body):
			continue
		if not worn.is_empty() and not MiniAssembler.allowed_with(pack, str(id), worn):
			continue
		var tags := str(e.get("tags", "")).split(" ", false)
		if filter_tag != "":
			var racial := false
			for t in tags:
				if races.has(t):
					racial = true
			if racial and not tags.has(filter_tag):
				continue
		var hay := ("%s %s" % [e.get("name", ""), e.get("tags", "")]).to_lower()
		var ok := true
		for w in words:
			if not hay.contains(w):
				ok = false
		if ok:
			out.append(id)
	return out


## A part's small picture: <dir>/thumbs/<its file without .glb>.png (null if there is none).
static func thumb(pack: Dictionary, dir: String, id: String, body: String) -> Texture2D:
	var f := MiniAssembler._file_of(pack.parts.get(id, {}), MiniAssembler.wear_body(pack, body))
	if f == "":
		return null
	var p := dir.path_join("thumbs").path_join(f.trim_suffix(".glb") + ".png")
	if _thumbs.has(p):
		return _thumbs[p]
	var tex: Texture2D = null
	if p.begins_with("res://") and ResourceLoader.exists(p):
		tex = load(p) as Texture2D
	elif FileAccess.file_exists(p):
		var img := Image.load_from_file(p)
		if img:
			tex = ImageTexture.create_from_image(img)
	_thumbs[p] = tex
	return tex


## A random, valid recipe for a body (the dice button). Always dressed; the rest is a coin flip.
static func random_recipe(pack: Dictionary, body: String, rng: RandomNumberGenerator, filter_tag := "") -> Dictionary:
	var parts := {}
	for s in SLOTS:
		var slot: String = s[0]
		var ids := for_slot(pack, slot, body, filter_tag)
		if ids.is_empty():
			continue
		var chance := 1.0 if slot == "outfit" else (0.25 if slot == "hand_l" else 0.55)
		if rng.randf() < chance:
			parts[slot] = ids[rng.randi() % ids.size()]
	var r := {"v": 1, "pack": int(pack.get("pack_version", 0)), "body": body, "parts": parts, "colours": {}}
	return MiniAssembler.resolve(pack, r)


## Bakes a recipe and stores it as a "My minis" mini (the builder's Save and "Use this mini").
## A mini whose parts all have skinned files is saved rigged, with his six clips inside; otherwise
## it is saved as a still figure. -> {id, skinned, why, stats, bytes} or {error}
static func save_recipe(pack: Dictionary, dir: String, recipe: Dictionary, nm: String, shade := 1.0) -> Dictionary:
	var r := MiniAssembler.bake_recipe(pack, dir, recipe, shade)
	return save_baked(pack, recipe, nm, r)


## The same clip overrides for the workshop's preview and the saved mini on the table.
static func animation_roles(pack: Dictionary, recipe: Dictionary, r: Dictionary) -> Dictionary:
	var anims := {}
	if r.skinned:
		# his table finds these by name anyway; written out so the file says what it carries
		anims = {"idle": "CharacterArmature|Idle", "walk": "CharacterArmature|Walk", "attack": "CharacterArmature|Sword_Slash", "hit": "CharacterArmature|HitRecieve", "down": "CharacterArmature|Death"}
		var tname := str(pack.get("bodies", {}).get(str(recipe.get("body", "")), {}).get("template", "person"))
		var tp: Dictionary = pack.get("rig_templates", {}).get(tname, {})
		if tp.get("anims") is Dictionary:
			anims = (tp.anims as Dictionary).duplicate()
		# a body may set a role itself ("-" = his table's simple motion, e.g. a planted coil cannot fall flat)
		var ba = pack.get("bodies", {}).get(str(recipe.get("body", "")), {}).get("anims")
		if ba is Dictionary:
			anims.merge(ba, true)
		# our own moves, when the bake put any in: the attack that fits the hands, and extra roles
		# (cast, heavy...) that his table plays once it has the action hook
		for role in r.stats.get("roles", {}):
			if str(anims.get(role, "")) != "-":
				anims[role] = r.stats.roles[role]
	return anims


## Store the bytes already shown in the workshop (or baked by save_recipe).
static func save_baked(pack: Dictionary, recipe: Dictionary, nm: String, r: Dictionary) -> Dictionary:
	var bytes: PackedByteArray = r.bytes
	if bytes.is_empty() or bytes.size() > UserMinis.MAX_BYTES:
		return {"error": "That figure could not be saved."}
	var keep: Dictionary = recipe.duplicate(true)
	if not pack.get("bodies", {}).get(str(recipe.get("body", "")), {}).get("default_parts", []).is_empty():
		keep["parts"] = MiniAssembler.resolve(pack, recipe).parts
	keep["name"] = nm
	var anims := animation_roles(pack, recipe, r)
	var meta := {"name": nm, "anims": anims, "made": "parts", "recipe": keep, "rig": "skinned" if r.skinned else "still"}
	if r.skinned:
		meta["template"] = str(pack.get("bodies", {}).get(str(recipe.get("body", "")), {}).get("template", "person"))
	# the height of the bare body (top of the head), so ears, hats and staffs need not shrink the figure
	meta["body_height"] = MiniAssembler.body_height(pack, str(recipe.get("body", "")))
	var h := UserMinis.save_bytes(bytes, meta)
	if h == "":
		return {"error": "Couldn't save it."}
	UserMinis.save_meta(h, meta)       # (the same figure saved before keeps its file; its name is updated)
	return {"id": "user:" + h, "skinned": r.skinned, "why": r.why, "stats": r.stats, "bytes": bytes.size()}


## A short name made from the parts, for a mini the player has not named.
static func auto_name(pack: Dictionary, recipe: Dictionary) -> String:
	var bits := []
	for slot in ["outfit", "cloak", "ears"]:
		var id := str(recipe.get("parts", {}).get(slot, ""))
		if id != "":
			bits.append(str(pack.parts.get(id, {}).get("name", "")).get_slice(" (", 0))
	return ", ".join(bits) if not bits.is_empty() else "Plain figure"
