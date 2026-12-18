class_name FormSize
extends RefCounted
## PRIVATE BUILD 2026-12-13 (table fixes): the size the rules give a token's form, so its footprint
## on the map follows the rules. Read from the rules data through CharacterBuilder.size(): a sub-race's
## "Size:" line (Centaur, Lamia: Large) and a breakthrough's "you become Large size" (Arachne, the
## homebrew Girtablilu: Character.BIG_FORMS).
##   - a character: its sheet's size, and at least Large with a big-form breakthrough (older sheets);
##   - a token with no sheet: the size of the body its parts-built mini was made on.
## Only ever raises a token (the GM may still make it bigger; a smaller token is the fault fixed here).

## Parts-pack body id prefix -> the sub-race (and breakthrough) whose rules size that body shows.
const BODY_FORMS := {
	"arachne": {"subrace": "spiderfolk", "bt": "arachne--spiderfolk-"},
	"girtablilu": {"subrace": "scorpionfolk", "bt": "girtablilu--scorpionfolk-"},
	"scorpion_large": {"subrace": "scorpionfolk", "bt": "girtablilu--scorpionfolk-"},
	"centaur": {"subrace": "centaur"},
	"lamia": {"subrace": "lamiafolk"},
	"spider": {"subrace": "spiderfolk"},
	"scorpion": {"subrace": "scorpionfolk"},
	"lizard": {"subrace": "lizardfolk"},
	"heavy_bear": {"subrace": "bearfolk"},
	"heavy_bull": {"subrace": "bullfolk"},
}

static var _cache := {}


## "Tiny" < "Small" < "Medium" < "Large" < "Huge" < "Gargantuan".
static func rank(size: String) -> int:
	return TableState.SIZES.find(size.capitalize())


static func larger(a: String, b: String) -> String:
	return b if rank(b) > rank(a) else a


## The rules size of a body id from the parts pack ("arachne_f", "centaur_m"...), or "" if unknown.
static func of_body(body: String, rd: RulesData = null) -> String:
	var key := ""
	for k in BODY_FORMS:
		if body.begins_with(k) and k.length() > key.length():
			key = k        # the longest prefix: "scorpion_large" before "scorpion"
	if key == "":
		return ""
	if _cache.has(key):
		return _cache[key]
	if rd == null:
		rd = RulesData.open()
	var b := CharacterBuilder.new(rd)
	b.set_race("chimera")
	b.subrace_id = str(BODY_FORMS[key].subrace)
	if BODY_FORMS[key].has("bt"):
		b.add_breakthrough(str(BODY_FORMS[key].bt))
	var size := b.size() if not b.subrace().is_empty() else ""
	_cache[key] = size
	return size


## The rules size of a built character (its sheet), at least Large with a big-form breakthrough.
static func of_character(ch: Character) -> String:
	if ch == null:
		return ""
	var size := str(ch.size).capitalize() if str(ch.size) != "" else "Medium"
	return larger(size, "Large") if Character.has_big_form(ch) else size


## The body a user mini was built on (parts builder recipe), or "".
static func mini_body(mini_id: String) -> String:
	if not mini_id.begins_with("user:"):
		return ""
	var m := UserMinis.meta(UserMinis.hash_of(mini_id))
	var r = m.get("recipe", {})
	return str(r.get("body", "")) if r is Dictionary else ""
