class_name Inventory
extends RefCounted
## PRIVATE BUILD (not the author's code), 2026-12-11. The inventory rules, on plain data.
##
## His `items` {itemId: count} stays the total and the only truth for what is owned. A copy that differs
## from a plain bought one gets a record in the sheet's `inventory` key:
##   {"v": 1, "next": n, "copies": [{"uid", "item", "n", "crafted": index in `crafted`, "uses_left",
##    "loaded", "element", "in": "pack" | "rig" | "kit", "note", "broken", "patched", "used"}],
##    "worn": {"cloak": itemId, "accessory": itemId}}
## Plain copies = count - the records' n. Records never add items: if a count went down elsewhere (the
## stock game, his creator, a trade) the records shrink to fit (`records`).
## Old sheets: each `crafted` entry with no record gets one here (3 for alchemy: rulebook "Alchemists
## always craft at least 3"), only in memory until something changes; so a sheet without the key
## behaves as before.
## What each item is (kind, slot, uses, shell, container, material cap, tool) is data/item_kinds.json.

const KINDS_PATH := "res://data/item_kinds.json"
const SHELL_ITEMS := {"S": "small-shell", "M": "medium-shell"}
const BASE_CAP := 1000          # units of one material a character can keep (crafting.gd)
const PACK_AP := 4              # rulebook "Non-combat items": retrieving one takes 4 AP
const BARRELS := {"Double Barrel": 2, "Triple Barrel": 3, "Quadruple Barrel": 4, "Quintuple Barrel": 5}
const STOW := ["pack", "rig", "kit"]

static var _kinds := {}


static func kinds() -> Dictionary:
	if _kinds.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string(KINDS_PATH))
		_kinds = (d.get("items", {}) if typeof(d) == TYPE_DICTIONARY else {})
		if _kinds.is_empty():
			_kinds = {"_none": {}}
	return _kinds


static func spec(id: String) -> Dictionary:
	return kinds().get(id, {})


## {items, inv, crafted} from a Character or a sheet dictionary.
static func parts(x) -> Dictionary:
	if x is Dictionary:
		var its = x.get("items", {})
		var inv = x.get("inventory", {})
		var cr = x.get("crafted", [])
		return {"items": its if typeof(its) == TYPE_DICTIONARY else {}, "inv": inv if typeof(inv) == TYPE_DICTIONARY else {},
			"crafted": cr if typeof(cr) == TYPE_ARRAY else []}
	if x == null:
		return {"items": {}, "inv": {}, "crafted": []}
	return {"items": x.items, "inv": x.inventory if typeof(x.inventory) == TYPE_DICTIONARY else {}, "crafted": x.crafted}


## The records, made to fit what is owned (a list of copies; crafted ones with n = 0 are kept so an
## old crafted entry is not given a record again).
static func records(x) -> Array:
	var p := parts(x)
	var left := {}
	for k in p.items:
		left[str(k)] = int(p.items[k])
	var out: Array = []
	var pointed := {}
	for r in p.inv.get("copies", []):
		if typeof(r) != TYPE_DICTIONARY:
			continue
		var rr: Dictionary = (r as Dictionary).duplicate(true)
		var id := str(rr.get("item", ""))
		if rr.has("crafted"):
			rr.crafted = int(rr.crafted)
			pointed[int(rr.crafted)] = true
		var n := clampi(int(rr.get("n", 0)), 0, int(left.get(id, 0)))
		if n <= 0 and not rr.has("crafted"):
			continue
		rr.n = n
		left[id] = int(left.get(id, 0)) - n
		out.append(rr)
	for i in (p.crafted as Array).size():
		var cr = p.crafted[i]
		if pointed.has(i) or typeof(cr) != TYPE_DICTIONARY:
			continue
		var id := str(cr.get("item", ""))
		var want := 1
		if str(spec(id).get("kind", "")) == "consumable" and int(spec(id).get("uses", 0)) == 1:
			want = 3
		var n := mini(want, int(left.get(id, 0)))
		if n <= 0:
			continue
		var rec := {"uid": "c%d" % i, "item": id, "n": n, "crafted": i}
		if int(spec(id).get("uses", 0)) > 1:
			rec.per = int(spec(id).uses) + (2 if (cr.get("mods", []) as Array).has("Use Every Last Drop") else 0)
			rec.left = int(rec.per) * n
		out.append(rec)
		left[id] = int(left.get(id, 0)) - n
	return out


static func plain_count(x, id: String) -> int:
	var n := int(parts(x).items.get(id, 0))
	for r in records(x):
		if str(r.item) == id:
			n -= int(r.n)
	return maxi(0, n)


## Every group of copies: [{uid ("" = the plain ones), item, n, rec}], n > 0 only.
static func groups(x) -> Array:
	var out: Array = []
	var p := parts(x)
	var recs := records(x)
	for id in p.items:
		var pl := plain_count(x, str(id))
		if pl > 0:
			out.append({"uid": "", "item": str(id), "n": pl, "rec": {}})
		for r in recs:
			if str(r.item) == str(id) and int(r.n) > 0:
				out.append({"uid": str(r.uid), "item": str(id), "n": int(r.n), "rec": r})
	return out


static func record(x, uid: String) -> Dictionary:
	for r in records(x):
		if str(r.uid) == uid:
			return r
	return {}


## The crafted mods of a copy ([] for a plain one).
static func mods_of(x, rec: Dictionary) -> Array:
	if not rec.has("crafted"):
		return []
	var cr: Array = parts(x).crafted
	var i := int(rec.crafted)
	return (cr[i].get("mods", []) as Array).duplicate() if i >= 0 and i < cr.size() and typeof(cr[i]) == TYPE_DICTIONARY else []


static func count_in(x, id: String, where: String) -> int:
	var n := 0
	for r in records(x):
		if str(r.item) == id and str(r.get("in", "")) == where:
			n += int(r.n)
	return n


# ---------------------------------------------------------------- changing copies (pure: a new sheet)

static func _write(sheet: Dictionary, recs: Array) -> Dictionary:
	var out := sheet.duplicate(true)
	var inv: Dictionary = parts(out).inv.duplicate(true)
	inv.v = 1
	inv.copies = recs
	out.inventory = inv
	return out


static func _uid(sheet: Dictionary) -> String:
	var inv: Dictionary = parts(sheet).inv
	var n := int(inv.get("next", 1))
	var used := records(sheet).map(func(r): return str(r.uid))
	while used.has("k%d" % n):
		n += 1
	return "k%d" % n


static func _bump(sheet: Dictionary, uid: String) -> Dictionary:
	var inv: Dictionary = (sheet.inventory as Dictionary)
	inv.next = maxi(int(inv.get("next", 1)), int(uid.trim_prefix("k")) + 1) if uid.begins_with("k") else int(inv.get("next", 1))
	return sheet


## n copies of `id` come off the sheet's records (the count itself is changed by the caller through
## adjust_sheet). From the copy `uid` if given, else the plain ones, then the records. Returns
## {"sheet", "taken": [{uid, n, rec}]}.
static func take(sheet: Dictionary, id: String, n: int, uid := "") -> Dictionary:
	var recs := records(sheet)
	var taken: Array = []
	var need := n
	var order: Array = []
	if uid != "":
		order.append(uid)
	order.append("")
	for r in recs:
		if str(r.item) == id and not order.has(str(r.uid)):
			order.append(str(r.uid))
	for u in order:
		if need <= 0:
			break
		if u == "":
			var pl := plain_count(sheet, id)
			var k := mini(pl, need)
			if k > 0:
				taken.append({"uid": "", "n": k, "rec": {}})
				need -= k
			continue
		for r in recs:
			if str(r.uid) == u and str(r.item) == id and int(r.n) > 0:
				var k2 := mini(int(r.n), need)
				r.n = int(r.n) - k2
				taken.append({"uid": u, "n": k2, "rec": r.duplicate(true)})
				need -= k2
	recs = recs.filter(func(r): return int(r.n) > 0 or r.has("crafted"))
	return {"sheet": _write(sheet, recs), "taken": taken}


## Adds a record for n new copies that differ (fields), before adjust_sheet adds them to the count.
## Plain copies need no call. Returns {"sheet", "uid"}.
static func add(sheet: Dictionary, id: String, n: int, fields: Dictionary) -> Dictionary:
	var recs := records(sheet)
	if fields.is_empty():
		return {"sheet": _write(sheet, recs), "uid": ""}
	var uid := _uid(sheet)
	var r := fields.duplicate(true)
	r.uid = uid
	r.item = id
	r.n = n
	recs.append(r)
	return {"sheet": _bump(_write(sheet, recs), uid), "uid": uid}


## One copy of `id` (the copy `uid`, else a plain one) gets these fields; splits it off its group.
## {"sheet", "uid"} or {} if there is no such copy.
static func change_one(sheet: Dictionary, id: String, uid: String, fields: Dictionary) -> Dictionary:
	var recs := records(sheet)
	var src := {}
	for r in recs:
		if str(r.uid) == uid and str(r.item) == id:
			src = r
	if uid != "" and (src.is_empty() or int(src.n) <= 0):
		return {}
	if uid == "" and plain_count(sheet, id) <= 0:
		return {}
	if not src.is_empty() and int(src.n) == 1:
		for k in fields:
			if fields[k] == null:
				src.erase(k)
			else:
				src[k] = fields[k]
		return {"sheet": _write(sheet, recs), "uid": uid}
	var nu := _uid(sheet)
	var one := src.duplicate(true) if not src.is_empty() else {"item": id}
	if not src.is_empty():
		src.n = int(src.n) - 1      # the split copy keeps its crafted pointer: both carry its mods
	one.uid = nu
	one.n = 1
	for k in fields:
		if fields[k] == null:
			one.erase(k)
		else:
			one[k] = fields[k]
	recs.append(one)
	return {"sheet": _bump(_write(sheet, recs), nu), "uid": nu}


# ---------------------------------------------------------------- uses

static func consumable(id: String) -> bool:
	return int(spec(id).get("uses", 0)) > 0


## Uses (servings) left in a group of copies: a record keeps "left" (all its copies together) and "per"
## (a full copy); plain copies are full.
static func per_copy(id: String, rec: Dictionary) -> int:
	return int(rec.get("per", spec(id).get("uses", 1)))


static func uses_left(id: String, rec: Dictionary, n: int) -> int:
	return int(rec.get("left", per_copy(id, rec) * n))


## Serves `need` uses of a multi-use item (Gourmet Cooking Stock: one per serving), crafted copies
## first. {"ok", "sheet", "spent": copies used up, "mods": the crafted mods of the copies used}
static func serve(sheet: Dictionary, id: String, need: int) -> Dictionary:
	var recs := records(sheet)
	var gs: Array = groups(sheet).filter(func(g): return str(g.item) == id)
	gs.sort_custom(func(a, b): return (a.rec as Dictionary).has("crafted") and not (b.rec as Dictionary).has("crafted"))
	var total := 0
	for g in gs:
		total += uses_left(id, g.rec, int(g.n))
	if need <= 0 or total < need:
		return {"ok": false, "sheet": sheet, "spent": 0, "mods": []}
	var spent := 0
	var mods := []
	for g in gs:
		if need <= 0:
			break
		var per := per_copy(id, g.rec)
		var left := uses_left(id, g.rec, int(g.n))
		var k := mini(left, need)
		need -= k
		left -= k
		var keep := ceili(float(left) / float(per)) if per > 0 else 0
		spent += int(g.n) - keep
		for m in mods_of(sheet, g.rec):
			if not mods.has(m):
				mods.append(m)
		if str(g.uid) != "":
			for r in recs:
				if str(r.uid) == str(g.uid):
					r.n = keep
					r.left = left
		elif left % per != 0:
			# the plain copy that was opened becomes its own record
			recs.append({"uid": "", "item": id, "n": 1, "left": left % per})
	var out := _write(sheet, recs.filter(func(r): return int(r.n) > 0 or r.has("crafted")))
	for r in out.inventory.copies:
		if str(r.uid) == "":
			r.uid = _uid(out)
			_bump(out, str(r.uid))
	return {"ok": true, "sheet": out, "spent": spent, "mods": mods}


## Is a copy used up when used? (Return Stone with a Re-usable mod is not.)
static func used_up_on_use(x, id: String, rec: Dictionary) -> bool:
	if not consumable(id):
		return false
	var keep: Array = spec(id).get("reusable_mods", [])
	for m in mods_of(x, rec):
		for k in keep:
			if str(m).begins_with(str(k)):      # "Re-usable" / "Re-usable+", with or without "(50 points)"
				return false
	return true


# ---------------------------------------------------------------- shells

static func shell_of(id: String) -> Dictionary:
	return spec(id).get("shell", {})


static func shell_cap(x, rec: Dictionary) -> int:
	var cap := 1
	for m in mods_of(x, rec):
		cap = maxi(cap, int(BARRELS.get(str(m), 1)))
	return cap


## Shells loaded in a copy (a bought artifice comes loaded: guess, the rules don't say).
static func loaded(x, rec: Dictionary) -> int:
	return int(rec.get("loaded", shell_cap(x, rec)))


# ---------------------------------------------------------------- burden and containers

static func _burden_of_item(rd: RulesData, id: String) -> int:
	var bv := str(rd.find("items", "itemId", id).get("burden", ""))
	var m := RegEx.create_from_string("^\\s*(\\d+)").search(bv)
	return int(m.get_string(1)) if m else 0


static func _owns(x, id: String) -> bool:
	return int(parts(x).items.get(id, 0)) > 0


## Burden the containers take off ({"relief", "lines": [what and why]}). Only the Fuel Cartridge Pack
## (shells, up to 20, burden 0) and the Adventurer's Kit (5 burden of Adventuring Essentials stowed in
## it) reduce burden: the Alchemy Rig and the Backpack don't say so (overseer ruling 2026-12-11). Bags
## weigh 0 while they hold nothing beyond the base 1000 units of their materials.
static func burden_relief(x, rd: RulesData, materials := {}) -> Dictionary:
	var out := {"relief": 0, "lines": []}
	if rd == null:
		return out
	var p := parts(x)
	if _owns(x, "fuel-cartridge-pack"):
		var shells := 0
		for id in SHELL_ITEMS.values():
			shells += _burden_of_item(rd, id) * int(p.items.get(id, 0))
		var r := mini(20, shells)
		if r > 0:
			out.relief += r
			out.lines.append("Fuel Cartridge Pack: shells -%d" % r)
	if _owns(x, "adventurer-s-kit"):
		var kit := 0
		for r in records(x):
			if str(r.get("in", "")) == "kit":
				kit += _burden_of_item(rd, str(r.item)) * int(r.n)
		var r2 := mini(5, kit)
		if r2 > 0:
			out.relief += r2
			out.lines.append("Adventurer's Kit: -%d" % r2)
	for bag in ["botany-bag", "food-bag", "mining-bag"]:
		if _owns(x, bag) and _bag_empty(bag, materials):
			var b := _burden_of_item(rd, bag) * int(p.items.get(bag, 0))
			if b > 0:
				out.relief += b
				out.lines.append("%s (empty): -%d" % [rd.find("items", "itemId", bag).get("name", bag), b])
	return out


static func _matches(cap: Dictionary, material: String) -> bool:
	var m: Array = cap.get("match", [])
	if m.has("*"):
		return true
	var low := material.to_lower()
	return m.any(func(k): return str(k) in low)


static func _bag_empty(bag: String, materials: Dictionary) -> bool:
	var cap: Dictionary = spec(bag).get("material_cap", {})
	for k in materials:
		if _matches(cap, str(k)) and int(materials[k]) > BASE_CAP:
			return false
	return true


## Units of one material this character can keep: 1000, + bags for their materials, + cart and mule.
static func material_cap(x, material: String) -> int:
	var p := parts(x)
	var cap := BASE_CAP
	for id in p.items:
		var mc: Dictionary = spec(str(id)).get("material_cap", {})
		if not mc.is_empty() and _matches(mc, material):
			cap += int(mc.get("units", 0)) * int(p.items[id])
	return cap


## Can this copy go in that container? {"ok", "why"}
static func can_stow(x, rd: RulesData, id: String, where: String) -> Dictionary:
	var it := rd.find("items", "itemId", id)
	var hosts := {"pack": ["backpack", "winged-backpack"], "rig": ["alchemy-rig", "alchemy-rig--deluxe-"], "kit": ["adventurer-s-kit"]}
	var host := ""
	for h in hosts.get(where, []):
		if _owns(x, h):
			host = h
	if host == "":
		return {"ok": false, "why": "no %s" % {"pack": "backpack", "rig": "alchemy rig", "kit": "adventurer's kit"}.get(where, where)}
	var ct: Dictionary = spec(host).get("container", {})
	var holds: Array = ct.get("holds", [])
	var fits: bool = holds.has("*") or holds.has(str(it.get("subType", ""))) or holds.has(str(it.get("type", ""))) or (ct.get("also", []) as Array).has(id)
	if (ct.get("not", []) as Array).has(str(it.get("subType", ""))) or id == host:
		fits = false
	if str(spec(id).get("kind", "")) in ["mount", "airship part"]:
		fits = false      # a horse doesn't go in a backpack
	if not fits:
		return {"ok": false, "why": "the %s doesn't hold %s" % [str(rd.find("items", "itemId", host).get("name", host)), str(it.get("name", id))]}
	var cap := int(ct.get("burden", 0))
	if cap > 0:
		if where == "rig":
			# "You can only equip one alchemy rig": the bigger one owned counts
			for h in hosts.rig:
				if _owns(x, h):
					cap = maxi(cap, int(spec(h).get("container", {}).get("burden", 0)))
		var used := 0
		for r in records(x):
			if str(r.get("in", "")) == where:
				used += _burden_of_item(rd, str(r.item)) * int(r.n)
		if used + _burden_of_item(rd, id) > cap:
			return {"ok": false, "why": "the %s is full (%d of %d burden)" % [str(rd.find("items", "itemId", host).get("name", host)), used, cap]}
	return {"ok": true, "why": ""}


# ---------------------------------------------------------------- selling

## The standard price of one (reference only: the owner's ruling of 2026-11-15, nothing sells by itself).
static func reference_price(rd: RulesData, id: String) -> int:
	var m := RegEx.create_from_string("^\\s*(\\d+)").search(str(rd.find("items", "itemId", id).get("cost", "")))
	return int(m.get_string(1)) if m else 0


## Raw materials: rulebook "2 units for every 1 Clim, junk 4" (reference only).
static func material_reference(material: String, units: int) -> int:
	return units / (4 if material == "Junk" else 2)


# ---------------------------------------------------------------- tools

## The core crafting tool for a craft type is owned? ("" = no tool needed)
static func missing_tool(x, craft_type: String) -> String:
	var need := []
	for id in kinds():
		if (spec(str(id)).get("tool", []) as Array).has(craft_type):
			need.append(str(id))
	if need.is_empty():
		return ""
	for id in need:
		if _owns(x, id):
			return ""
	return " or ".join(need)


## Gathering tools owned for this skill (names only: the texts give no number, so no bonus is added).
static func gathering_tools(x, rd: RulesData, skill: String) -> Array:
	var out := []
	for id in parts(x).items:
		if str(spec(str(id)).get("gather", "")) == skill and int(parts(x).items[id]) > 0:
			out.append(str(rd.find("items", "itemId", str(id)).get("name", id)))
	return out


# ---------------------------------------------------------------- the 208-item check

## Every item has an automatic path or is GM-run ({} = all fine, else id -> why).
static func coverage(rd: RulesData) -> Dictionary:
	var bad := {}
	for it in rd.get_list("items"):
		var id := str(it.itemId)
		var s := spec(id)
		if s.is_empty():
			bad[id] = "not in item_kinds.json"
		elif (s.get("auto", []) as Array).is_empty() and not bool(s.get("gm_run", false)):
			bad[id] = "neither automatic nor GM-run"
	for id in kinds():
		if rd.find("items", "itemId", str(id)).is_empty():
			bad[str(id)] = "in item_kinds.json but not an item"
	return bad


# ---------------------------------------------------------------- showing it

const KIND_ORDER := ["held in hand", "equip slot", "relic", "weapon attachment or mod", "consumable", "ammo/shell/fuel",
	"kit/tool", "storage", "material", "mount", "airship part", "other"]
const KIND_LABEL := {"held in hand": "Held items", "equip slot": "Weapons, armor and worn", "relic": "Relics",
	"weapon attachment or mod": "Attachments and artifices", "consumable": "Consumables", "ammo/shell/fuel": "Shells and fuel",
	"kit/tool": "Kits and tools", "storage": "Storage", "material": "Material items", "mount": "Mounts",
	"airship part": "Airship", "other": "Other"}
const WHERE := {"pack": "in the backpack", "rig": "in the rig", "kit": "in the kit"}


static func kind_label(kind: String) -> String:
	return str(KIND_LABEL.get(kind, kind.capitalize()))


## Short marks for a group of copies: crafted mods, element, uses left, shells loaded, where, worn, GM.
static func marks(x, id: String, rec: Dictionary, n: int) -> Array:
	var out := []
	var mods := mods_of(x, rec)
	if not mods.is_empty():
		out.append("crafted: " + ", ".join(mods))
	elif rec.has("crafted"):
		out.append("crafted")
	if str(rec.get("element", "")) != "":
		out.append(str(rec.element).capitalize())
	var per := int(spec(id).get("uses", 0))
	if per > 1 or rec.has("left"):
		out.append("%d / %d uses" % [uses_left(id, rec, n), per_copy(id, rec) * n])
	if not shell_of(id).is_empty():
		out.append("shells %d/%d" % [loaded(x, rec), shell_cap(x, rec)])
	if WHERE.has(str(rec.get("in", ""))):
		out.append(str(WHERE[str(rec.in)]))
	var worn: Dictionary = parts(x).inv.get("worn", {})
	if worn.values().has(id) and str(rec.get("uid", "")) == "":
		out.append("worn")
	if str(rec.get("note", "")) != "":
		out.append(str(rec.note))
	if bool(spec(id).get("gm_run", false)):
		out.append("GM resolves")
	return out


## The AP an item's activation costs in a fight (0 when it names none).
static func activation_ap(id: String) -> int:
	var m := RegEx.create_from_string("(\\d+)\\s*AP").search(str(spec(id).get("activation", "")))
	return int(m.get_string(1)) if m else 0
