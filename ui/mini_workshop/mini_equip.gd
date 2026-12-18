extends RefCounted
## PRIVATE PROTOTYPE (equip on mini, 2026-12-11; not the author's code). The mini shows what the
## character has equipped: weapons and shields in its hands, armour over its own clothes, a worn cloak.
##
## Nothing saved changes. The mini's recipe (what the player built in the mini builder) stays as it is;
## dress() makes a VIEW recipe from it and the character's gear, and dressed_id() bakes that view once
## and keeps it in the minis folder as a hidden copy ("dressed_of" in its meta; My minis does not list it).
## A mini that was not built from parts, a token without a character sheet, or a sheet without a
## chosen loadout is shown exactly as before.

const Slots := preload("res://rules/equipment_slots.gd")

## Rules item id -> hand part (pack id "hand/<name>"). "" = held, but nothing is shown.
const ITEM_PART := {
	"light-sword--one-handed-": "sword_light",
	"longsword--one-handed-two-handed-": "sword_long",
	"heavy-blade--two-handed-": "sword_heavy",
	"katana--one-handed-": "katana", "katana--two-handed-": "katana", "timeworn-katana": "katana",
	"dueling-weapon--one-handed-": "rapier",
	"twinblade--two-handed-": "twinblade",
	"ghostblade": "sword",
	"staff--one-handed-": "staff", "staff--two-handed-": "staff",
	"shield": "shield", "shield--great-": "tower_shield",
	"axe--one-handed-": "axe", "axe--two-handed-": "great_axe",
	"bludgeoning-weapon--one-handed-": "mace", "bludgeoning-weapon--two-handed-": "hammer",
	"smith-s-hammer--one-handed-": "hammer", "smith-s-hammer--two-handed-": "hammer",
	"pickaxe--one-handed-": "pickaxe", "pickaxe--two-handed-": "pickaxe",
	"polearm--one-handed-": "spear", "polearm--two-handed-": "spear", "lance--one-handed-": "spear",
	"scythe--two-handed-": "scythe",
	"sickle": "sickle",
	"small-weapons--one-handed-": "dagger", "saboteur-thread-daggers--one-handed-": "dagger", "hori": "dagger",
	"thrown--one-handed-": "spear", "thrown--two-handed-": "spear", "set-of-missiles--one-handed-": "dagger",      # (throws round: the Thrown group's example is the javelin)
	"whip--one-handed-": "whip",
	"shepherd-s-sling--one-handed-": "sling",
	"bow--two-handed-": "bow",
	"crossbow--two-handed-": "crossbow", "crossbow--one-handed-": "hand_crossbow",
	"pistol--one-handed-": "pistol", "refractor-gun": "pistol", "stun-gun": "pistol", "shotgun--one-handed-": "pistol",
	"musket--two-handed-": "musket", "sniper-rifle--two-handed-": "musket", "adjustable-lens-refractor-gun": "musket",
	"shotgun--two-handed-": "musket",
	"cannon--two-handed-": "cannon",
	"chainsaw-artifice--two-handed-weapon-": "chainsaw",
	"giant-scissors--two-handed-": "giant_scissors",
	"wand--one-handed-": "wand", "wand--two-handed-": "wand",
	"shock-stick": "mace",
	"polaris-pair": "sword",
	"torch": "torch", "northi-lantern": "lantern",
	"gauntlets--one-handed-": "", "power-gauntlets": "",
}

## Rules armour item -> the outfit looks to try, first that fits the body wins ([] = the mini's own clothes).
## "+helmet" adds the open helmet when the body has head gear free; "steel" lifts the metal areas.
const ARMOR_LOOK := {
	"armor--clothing-": [],
	"armor--light-": ["outfit/armour_light", "outfit/armour_light_upper"],
	"armor--medium-": ["outfit/armour_medium", "outfit/armour_medium_upper"],
	"armor--heavy-": ["outfit/armour_heavy", "outfit/armour_heavy_upper", "outfit/armour_plate", "outfit/armour_medium+helmet", "outfit/armour_medium_upper+helmet"],   # armour_plate: the five bulky bodies (0.28.17 step 3)
}
const STEEL := {"metal": "#9ea4ac", "metal2": "#7f868f"}

## Worn cloak item -> cloak part and colour for its cloth (a Fire Robe is red, a Snow Cloak white).
const CLOAK_LOOK := {
	"cloak": ["cloak/cloak-hooded", ""],
	"snow-cloak": ["cloak/cloak-hooded", "#e8ecef"],
	"fire-robe": ["cloak/cloak-hooded", "#b2361c"],
}

static var _cache := {}        # view key -> user mini id (this session)
static var bake_ms := []       # how long each dressed bake took (for the tests and the report)


## The part for a rules item ("" if none, or it does not fit this body).
static func part_for(pack: Dictionary, item_id: String, body: String) -> String:
	var short := str(ITEM_PART.get(item_id, ""))
	if short == "":
		return ""
	var id := "hand/" + short
	return id if MiniAssembler.fits(pack, (pack.get("parts", {}) as Dictionary).get(id, {}), body) else ""


## The view recipe. `gear`: {"main", "off", "shield", "armor"} item ids (missing = nothing there),
## or EMPTY to keep the recipe's own hands and outfit; `cloak` = the worn cloak's item id ("" = none).
static func dress(pack: Dictionary, recipe: Dictionary, gear: Dictionary, cloak := "") -> Dictionary:
	var out := recipe.duplicate(true)
	if gear.is_empty() and cloak == "":
		return out
	var parts: Dictionary = out.get("parts", {})
	var colours: Dictionary = out.get("colours", {})
	var body := str(out.get("body", ""))
	if not gear.is_empty():
		parts.erase("hand_r")
		parts.erase("hand_l")
		var r := part_for(pack, str(gear.get("main", "")), body)
		var l := part_for(pack, str(gear.get("off", "")), body)
		var s := part_for(pack, str(gear.get("shield", "")), body)
		if r == "hand/bow" and l == "" and s == "":
			parts["hand_l"] = r       # a bow is held in the left hand (the bow shot is keyed that way)
		elif r != "":
			parts["hand_r"] = r
		if l != "":
			parts["hand_l"] = l
		elif s != "":
			parts["hand_l"] = s
		var looks: Array = ARMOR_LOOK.get(str(gear.get("armor", "")), [])
		for look in looks:
			var id := str(look).get_slice("+", 0)
			if MiniAssembler.fits(pack, (pack.get("parts", {}) as Dictionary).get(id, {}), body):
				parts["outfit"] = id
				# the armour's metal is its own; its cloth and leather take the character's colours
				for a in STEEL:
					colours["outfit:" + a] = STEEL[a]
				if str(look).ends_with("+helmet"):
					var hg := "headgear/open-helmet"
					if not parts.has("headgear") and MiniAssembler.fits(pack, (pack.get("parts", {}) as Dictionary).get(hg, {}), body) and MiniAssembler.allowed_with(pack, hg, parts):      # (hat fitting 2026-12-17: not over ears it cannot fit)
						parts["headgear"] = hg
						for a in STEEL:
							colours["headgear:" + a] = STEEL[a]
				break
	if cloak != "" and CLOAK_LOOK.has(cloak):
		var c: Array = CLOAK_LOOK[cloak]
		if MiniAssembler.fits(pack, (pack.get("parts", {}) as Dictionary).get(str(c[0]), {}), body):
			if not parts.has("cloak"):
				parts["cloak"] = str(c[0])
			if str(c[1]) != "":
				colours["cloak:cloth1"] = str(c[1])
	out["parts"] = parts
	out["colours"] = colours
	return out


## What a character wears and holds, for dress(): {} when the sheet has no chosen loadout.
## `held` = the in-fight hands (rules/hands.gd held()), {} = go by the loadout.
static func gear_of(ch: Character, rd: RulesData, held := {}) -> Dictionary:
	if ch == null or ch.equipped.is_empty() or rd == null:
		return {}
	var eq := Slots.resolve(ch.equipped, _owned(ch), rd)
	if eq.is_empty():
		return {}
	if not held.is_empty():
		for s in ["main", "off", "shield"]:
			eq[s] = str(held.get(s, ""))
	return eq


static func _owned(ch: Character) -> Dictionary:
	var own: Dictionary = ch.items.duplicate()
	for id in ch.armory:
		own[id] = int(own.get(id, 0)) + int(ch.armory[id])
	return own


## The worn cloak's item id (inventory "worn" on the sheet), "" when none.
static func cloak_of(sheet: Dictionary) -> String:
	var inv = sheet.get("inventory", {})
	if inv is Dictionary and (inv as Dictionary).get("worn") is Dictionary:
		return str(inv.worn.get("cloak", ""))
	return ""


## Is this user mini one we can dress (made from parts, its recipe kept)?
static func dressable(mini_id: String) -> bool:
	if not mini_id.begins_with("user:"):
		return false
	var m := UserMinis.meta(UserMinis.hash_of(mini_id))
	return str(m.get("made", "")) == "parts" and m.get("recipe") is Dictionary


## A short key for what the dressed mini shows (the table compares it to know when to remake the token).
static func key(base_id: String, gear: Dictionary, cloak: String) -> String:
	if gear.is_empty() and cloak == "":
		return ""
	return "%s|%s|%s|%s|%s|%s" % [base_id, gear.get("main", ""), gear.get("off", ""), gear.get("shield", ""), gear.get("armor", ""), cloak]


## The user mini id that shows `base_id` dressed in this gear: baked once, then reused. Falls back to
## `base_id` when anything is missing (no pack, the bake failed), so the table always has a mini.
static func dressed_id(pack: Dictionary, dir: String, base_id: String, gear: Dictionary, cloak := "") -> String:
	if (gear.is_empty() and cloak == "") or not dressable(base_id) or pack.is_empty():
		return base_id
	var base_meta := UserMinis.meta(UserMinis.hash_of(base_id))
	var view := dress(pack, base_meta.recipe, gear, cloak)
	view.erase("name")
	var k := JSON.stringify([dir, view, MiniAssembler.BAKE_FORMAT])   # a new bake format is baked again, not taken from the index
	if _cache.has(k) and UserMinis.has(UserMinis.hash_of(str(_cache[k]))):
		return str(_cache[k])
	# the same view on an unchanged recipe is the same as the mini itself: nothing to bake
	var plain := (base_meta.recipe as Dictionary).duplicate(true)
	plain.erase("name")
	if JSON.stringify(MiniAssembler.resolve(pack, plain)) == JSON.stringify(MiniAssembler.resolve(pack, view)):
		_cache[k] = base_id
		return base_id
	var idx := _index()
	var hk := str(k.hash())
	if idx.has(hk) and UserMinis.has(UserMinis.hash_of(str(idx[hk]))):
		_cache[k] = str(idx[hk])
		return str(idx[hk])
	var t0 := Time.get_ticks_msec()
	var r := MiniAssembler.bake_recipe(pack, dir, view, 1.0)
	bake_ms.append(Time.get_ticks_msec() - t0)
	var bytes: PackedByteArray = r.bytes
	if bytes.is_empty() or bytes.size() > UserMinis.MAX_BYTES:
		return base_id
	var meta := {"name": str(base_meta.get("name", "My mini")), "anims": MiniParts.animation_roles(pack, view, r), "made": "parts-dressed",
		"dressed_of": base_id, "recipe": view, "rig": "skinned" if r.skinned else "still", "body_height": base_meta.get("body_height", 1.0)}
	if r.skinned:
		meta["template"] = str(pack.get("bodies", {}).get(str(view.get("body", "")), {}).get("template", "person"))
	var h := UserMinis.save_bytes(bytes, meta)
	if h == "":
		return base_id
	UserMinis.save_meta(h, meta)
	idx[hk] = "user:" + h
	_save_index(idx)
	_cache[k] = "user:" + h
	return "user:" + h


static func _index() -> Dictionary:
	var p := UserMinis.dir().path_join("dressed_index.json")
	var j = JSON.parse_string(FileAccess.get_file_as_string(p)) if FileAccess.file_exists(p) else null
	return j if j is Dictionary else {}


static func _save_index(idx: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(UserMinis.dir())
	var f := FileAccess.open(UserMinis.dir().path_join("dressed_index.json"), FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(idx))
		f.close()
