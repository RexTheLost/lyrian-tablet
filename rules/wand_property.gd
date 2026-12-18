extends RefCounted
## Copies are numbered within each official wand item ID. A missing configuration
## reproduces the legacy Arcane shot. Slot preferences reference the copy number.
const IDS := ["wand--one-handed-", "wand--two-handed-"]

static func dictionary(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


static func copy_number(value: Variant, count: int) -> int:
	var n := int(value) if value is int or value is float else 1
	return clampi(n, 1, count)


static func built_ins(meta: Dictionary, copy: int) -> Array:
	var out := []
	var stored = meta.get("wand_elements", {})
	if stored is Dictionary:
		var values = stored.get(str(copy), [])
		if values is Array:
			for element in values:
				if Combat.ELEMENTS.has(element) and not out.has(element):
					out.append(element)
	return ["arcane"] if out.is_empty() else out


static func held_copy(meta: Dictionary, count: int, slot: String, both: bool) -> int:
	var prefs := dictionary(meta.get("wand_slots"))
	var main := copy_number(prefs.get("main"), count)
	if slot == "main":
		return main
	var off := copy_number(prefs.get("off"), count)
	return (2 if main == 1 else 1) if both and off == main else off


## In carried-gear mode identical unconfigured copies can use the same profile.
static func inventory_copies(meta: Dictionary, count: int) -> Array:
	var copies := []
	var configured = meta.get("wand_elements", {})
	if configured is Dictionary:
		for key in configured:
			var n := str(key).to_int()
			if n >= 1 and n <= count and str(n) == str(key):
				copies.append(n)
	copies.sort()
	var first_default := 1
	for n in copies:
		if n != first_default:
			break
		first_default += 1
	if first_default <= count:
		copies.append(first_default)
	copies.sort()
	return copies


static func copy_title(name_: String, copy: int, count: int) -> String:
	return "%s #%d" % [name_, copy] if count > 1 else name_
