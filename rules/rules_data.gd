class_name RulesData
extends RefCounted
## Loads one imported ruleset from data/rules/<version>/ (written by tools/import_rules.py).

const RULES_DIR := "res://data/rules"
const HOMEBREW_DIR := "res://data/homebrew"

var version := ""
var _cache := {}
var _by_index := {}


## The newest imported version, or "" if none.
static func latest_version() -> String:
	var best := ""
	var best_key := []
	for d in DirAccess.get_directories_at(RULES_DIR):
		if not FileAccess.file_exists("%s/%s/manifest.json" % [RULES_DIR, d]):
			continue
		var key := Array(d.split(".")).map(func(x): return int(x))
		if best == "" or key > best_key:
			best = d
			best_key = key
	return best


static func open(v := "") -> RulesData:
	var r := RulesData.new()
	r.version = v if v != "" else latest_version()
	assert(r.version != "", "no imported rules in %s" % RULES_DIR)
	return r


func manifest() -> Dictionary:
	return _read("manifest")


## A collection such as "classes", "abilities", "keywords", "monsters".
func get_list(collection: String) -> Array:
	return _read(collection)


## Look up any entry by its indexId (how classes and monsters point at abilities).
func by_index(index_id: String) -> Dictionary:
	if _by_index.is_empty():
		for coll in ["abilities", "key_abilities", "breakthroughs", "items", "keywords",
				"monster_abilities", "monster_actions", "monster_ability_lists",
				"monster_action_lists", "classes", "monsters", "ancestries", "primary_races"]:
			for e in get_list(coll):
				_by_index[e.indexId] = e
	return _by_index.get(index_id, {})


## A text document from the import: "rulebook", "settings_guide", "patch_notes".
func text(doc: String) -> String:
	var key := "text:" + doc
	if not _cache.has(key):
		_cache[key] = FileAccess.get_file_as_string("%s/%s/%s.txt" % [RULES_DIR, version, doc])
	return _cache[key]


func find(collection: String, field: String, value) -> Dictionary:
	for e in get_list(collection):
		if e.get(field) == value:
			return e
	return {}


func _read(n: String):
	if not _cache.has(n):
		var path := "%s/%s/%s.json" % [RULES_DIR, version, n]
		var txt := FileAccess.get_file_as_string(path)
		assert(txt != "", "missing rules file %s" % path)
		var data = JSON.parse_string(txt)
		if typeof(data) == TYPE_ARRAY:
			data.append_array(homebrew(n))
		_cache[n] = data
	return _cache[n]


## House-rule entries from data/homebrew/<collection>.json (e.g. the Scorpionfolk), added after
## the imported ones. Kept outside data/rules/ so a rules re-import never wipes them.
static func homebrew(collection: String) -> Array:
	var path := "%s/%s.json" % [HOMEBREW_DIR, collection]
	if not FileAccess.file_exists(path):
		return []
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data if typeof(data) == TYPE_ARRAY else []
