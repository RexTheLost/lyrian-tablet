class_name Campaign
extends RefCounted
## A campaign (step 9): a folder on the GM's device holding campaign.json and one file per scene.
##   campaigns/<id>/campaign.json   - settings, party copies, scenes list, log, journal, quests,
##                                    GM notes, session summaries, the interlude in progress
##   campaigns/<id>/scenes/<id>.json - a saved table (TableState.to_dict())
## Everything the AI GM (step 11) will need as story memory is plain structured text here.

const INTERLUDE_MODES := ["auto", "approve", "tracking"]

var dir := ""                    # absolute folder
var id := ""
var name := "New campaign"
var created := 0
var settings := {"interlude_mode": "approve"}
var party := {}                  # character key -> {"sheet": {...}, "player": key, "updated": unix}
var scenes: Array = []           # [{"id", "name"}]
var current_scene := ""
var log: Array = []              # [{"at", "session", "kind", "text"}]  (automatic events)
var journal: Array = []          # [{"id", "at", "author", "author_key", "text"}]
var quests: Array = []           # [{"id", "title", "notes", "done", "at"}]
var notes: Array = []            # GM only: [{"id", "at", "session", "text"}]
var sessions: Array = []         # [{"n", "started", "ended", "summary"}]
var session := 0                 # current session number (0 = none started)
var interlude := {}              # rules/interlude.gd: {"active", "ip", "chars": {char key: {...}}, "requests": [...]}
var crafts := {}                 # char key -> crafting session (rules/crafting.gd), or {"pending": true}
var gathers := {}                # char key -> gathering session
var outcrops: Array = []         # resource nodes the GM placed (rules/crafting.gd make_outcrop)
var ai := {}                     # AI GM (ui/table/ai_director.gd): declared, pending checks, history, proposals
var houses: Array = []           # rules/housing.gd houses (with their facilities)
var _next := 1


static func campaigns_dir() -> String:
	if OS.has_feature("template"):
		return preload("res://ui/session.gd").app_dir().path_join("campaigns")
	return ProjectSettings.globalize_path("res://saves/campaigns")


static func slug(text: String) -> String:
	var s := ""
	for ch in text.to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			s += ch
		elif s != "" and not s.ends_with("-"):
			s += "-"
	s = s.trim_suffix("-")
	return s if s != "" else "campaign"


## [{"id", "name", "dir", "sessions", "updated"}], newest first.
static func list_all() -> Array:
	var out: Array = []
	var root := campaigns_dir()
	if not DirAccess.dir_exists_absolute(root):
		return out
	for d in DirAccess.get_directories_at(root):
		var p := root.path_join(d).path_join("campaign.json")
		if not FileAccess.file_exists(p):
			continue
		var j = JSON.parse_string(FileAccess.get_file_as_string(p))
		if typeof(j) != TYPE_DICTIONARY:
			continue
		out.append({"id": d, "name": str(j.get("name", d)), "dir": root.path_join(d),
			"sessions": int(j.get("session", 0)), "updated": FileAccess.get_modified_time(p)})
	out.sort_custom(func(a, b): return int(a.updated) > int(b.updated))
	return out


## A new campaign folder with one empty scene.
static func create(title: String, root := "") -> Campaign:
	var c := Campaign.new()
	c.name = title.strip_edges() if title.strip_edges() != "" else "New campaign"
	if root == "":
		root = campaigns_dir()
	var base := slug(c.name)
	var cid := base
	var n := 2
	while DirAccess.dir_exists_absolute(root.path_join(cid)):
		cid = "%s-%d" % [base, n]
		n += 1
	c.id = cid
	c.dir = root.path_join(cid)
	c.created = int(Time.get_unix_time_from_system())
	DirAccess.make_dir_recursive_absolute(c.dir.path_join("scenes"))
	c.add_scene("First scene")
	c.add_log("campaign", "Campaign \"%s\" started." % c.name)
	c.save()
	return c


static func open(folder: String) -> Campaign:
	var p := folder.path_join("campaign.json")
	if not FileAccess.file_exists(p):
		return null
	var j = JSON.parse_string(FileAccess.get_file_as_string(p))
	if typeof(j) != TYPE_DICTIONARY:
		return null
	var c := Campaign.new()
	c.from_dict(j)
	c.dir = folder
	c.id = folder.get_file()
	return c


func to_dict() -> Dictionary:
	return {"format": 1, "name": name, "created": created, "settings": settings, "party": party,
		"scenes": scenes, "current_scene": current_scene, "log": log, "journal": journal,
		"quests": quests, "notes": notes, "sessions": sessions, "session": session,
		"interlude": interlude, "crafts": crafts, "gathers": gathers, "outcrops": outcrops, "ai": ai, "houses": houses, "next": _next}


func from_dict(d: Dictionary) -> void:
	name = str(d.get("name", name))
	created = int(d.get("created", 0))
	var st = d.get("settings", {})
	if typeof(st) == TYPE_DICTIONARY:
		settings.merge(st, true)
	for k in ["party", "interlude", "crafts", "gathers", "ai"]:
		var v = d.get(k, {})
		set(k, v if typeof(v) == TYPE_DICTIONARY else {})
	for k in ["scenes", "log", "journal", "quests", "notes", "sessions", "outcrops", "houses"]:
		var v = d.get(k, [])
		set(k, v if typeof(v) == TYPE_ARRAY else [])
	current_scene = str(d.get("current_scene", ""))
	session = int(d.get("session", 0))
	_next = int(d.get("next", 1))


## PRIVATE BUILD 2026-12-18 (safe saves; Claude Opus): saved through rules/safe_file.gd (temporary file,
## rename, one .bak); returns the error instead of dropping it. only_if_changed: the autosave's skip.
func save(only_if_changed := false) -> Error:
	if dir == "":
		return OK
	DirAccess.make_dir_recursive_absolute(dir.path_join("scenes"))
	const SafeFile := preload("res://rules/safe_file.gd")
	return SafeFile.write_text(dir.path_join("campaign.json"), JSON.stringify(to_dict(), "\t"), only_if_changed)


func new_id() -> String:
	_next += 1
	return str(_next - 1)


static func now() -> int:
	return int(Time.get_unix_time_from_system())


# ---------------------------------------------------------------- scenes

func scene_path(sid: String) -> String:
	return dir.path_join("scenes").path_join(sid + ".json")


func add_scene(title: String, table: Dictionary = {}) -> String:
	var sid := "s" + new_id()
	scenes.append({"id": sid, "name": title})
	if table.is_empty():
		var st := TableState.new()
		st.map.name = title
		table = st.to_dict()
	save_scene(sid, table)
	if current_scene == "":
		current_scene = sid
	return sid


func scene(sid: String) -> Dictionary:
	for s in scenes:
		if str(s.id) == sid:
			return s
	return {}


func rename_scene(sid: String, title: String) -> void:
	var s := scene(sid)
	if not s.is_empty():
		s.name = title


func remove_scene(sid: String) -> bool:
	if scenes.size() <= 1:
		return false
	for i in scenes.size():
		if str(scenes[i].id) == sid:
			scenes.remove_at(i)
			break
	if FileAccess.file_exists(scene_path(sid)):
		DirAccess.remove_absolute(scene_path(sid))
	if current_scene == sid:
		current_scene = str(scenes[0].id)
	return true


## PRIVATE BUILD 2026-12-18 (safe saves; Claude Opus): as save() above.
func save_scene(sid: String, table: Dictionary, only_if_changed := false) -> Error:
	DirAccess.make_dir_recursive_absolute(dir.path_join("scenes"))
	const SafeFile := preload("res://rules/safe_file.gd")
	return SafeFile.write_text(scene_path(sid), JSON.stringify(table, "\t"), only_if_changed)


func load_scene(sid: String) -> Dictionary:
	var p := scene_path(sid)
	if not FileAccess.file_exists(p):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(p))
	return d if typeof(d) == TYPE_DICTIONARY else {}


# ---------------------------------------------------------------- party (campaign copies)

## The key a character is kept under: its owner's player key + name (a player can bring several).
static func char_key(sheet: Dictionary, owner_key := "") -> String:
	return "%s:%s" % [owner_key, str(sheet.get("name", "?"))]


func keep_sheet(key: String, sheet: Dictionary, owner_key := "") -> void:
	party[key] = {"sheet": sheet.duplicate(true), "player": owner_key, "updated": now()}


func sheet_of(key: String) -> Dictionary:
	return (party.get(key, {}) as Dictionary).get("sheet", {})


## What differs between the campaign's copy and the sheet a player brought:
## [{"what", "campaign", "brought"}] (empty = the same in everything that matters).
static func sheet_diff(kept: Dictionary, brought: Dictionary) -> Array:
	var out: Array = []
	var a := _summary(kept)
	var b := _summary(brought)
	for k in a.keys():
		if str(a[k]) != str(b.get(k, "")):
			out.append({"what": k, "campaign": a[k], "brought": b.get(k, "")})
	return out


static func _summary(s: Dictionary) -> Dictionary:
	var out := {"EXP unspent": int(s.get("exp_unspent", 0)), "IP": int(s.get("ip", 0)), "Clim": int(s.get("clim", 0)),
		"Spirit Core": int(s.get("spirit_core", 0))}
	for f in [["Classes", "class_steps"], ["Items", "items"], ["Materials", "materials"]]:
		var d: Dictionary = s.get(f[1], {}) if typeof(s.get(f[1])) == TYPE_DICTIONARY else {}
		var parts := []
		for k in d:
			parts.append("%s %d" % [k, int(d[k])])
		parts.sort()
		out[f[0]] = ", ".join(parts)
	var inj: Array = s.get("injuries", []) if typeof(s.get("injuries")) == TYPE_ARRAY else []
	out["Injuries"] = ", ".join(inj.map(func(x): return str(x.get("name", x)) if typeof(x) == TYPE_DICTIONARY else str(x)))
	var cr: Dictionary = s.get("creation", {}) if typeof(s.get("creation")) == TYPE_DICTIONARY else {}
	var bts: Array = cr.get("breakthroughs", []) if typeof(cr.get("breakthroughs")) == TYPE_ARRAY else []
	out["Breakthroughs"] = ", ".join(bts.map(func(x): return str(x)))
	return out


# ---------------------------------------------------------------- log, journal, quests, notes

func add_log(kind: String, text: String) -> void:
	log.append({"at": now(), "session": session, "kind": kind, "text": text})


func add_journal(author: String, author_key: String, text: String) -> Dictionary:
	var e := {"id": new_id(), "at": now(), "author": author, "author_key": author_key, "text": text}
	journal.append(e)
	return e


## Authors edit their own entries; the GM (is_gm) edits any. Empty text deletes it.
func edit_journal(eid: String, text: String, editor_key: String, is_gm: bool) -> bool:
	for i in journal.size():
		var e: Dictionary = journal[i]
		if str(e.id) == eid:
			if not is_gm and str(e.author_key) != editor_key:
				return false
			if text.strip_edges() == "":
				journal.remove_at(i)
			else:
				e.text = text
			return true
	return false


func add_quest(title: String, notes_text := "") -> Dictionary:
	var q := {"id": new_id(), "title": title, "notes": notes_text, "done": false, "at": now()}
	quests.append(q)
	add_log("quest", "New quest: %s" % title)
	return q


func quest(qid: String) -> Dictionary:
	for q in quests:
		if str(q.id) == qid:
			return q
	return {}


func set_quest_done(qid: String, done: bool) -> void:
	var q := quest(qid)
	if q.is_empty() or bool(q.done) == done:
		return
	q.done = done
	add_log("quest", ("Quest done: %s" if done else "Quest reopened: %s") % q.title)


func add_note(text: String) -> Dictionary:
	var n := {"id": new_id(), "at": now(), "session": session, "text": text}
	notes.append(n)
	return n


# ---------------------------------------------------------------- sessions

func start_session() -> int:
	session += 1
	sessions.append({"n": session, "started": now(), "ended": 0, "summary": ""})
	add_log("session", "Session %d started." % session)
	return session


func end_session(summary: String) -> void:
	if sessions.is_empty():
		start_session()
	var s: Dictionary = sessions[-1]
	s.ended = now()
	s.summary = summary
	add_log("session", "Session %d ended.%s" % [int(s.n), (" " + summary) if summary != "" else ""])


## The player-safe view sent to online players (no GM notes, no other players' requests).
func public_view() -> Dictionary:
	return {"name": name, "log": log.slice(maxi(0, log.size() - 300)), "journal": journal, "quests": quests,
		"sessions": sessions.map(func(s): return {"n": s.n, "summary": s.summary}), "session": session,
		"interlude": {"active": bool(interlude.get("active", false)), "ip": int(interlude.get("ip", 0)),
			"chars": interlude.get("chars", {})},
		"scenes": scenes, "current_scene": current_scene,
		"settings": {"interlude_mode": settings.get("interlude_mode", "approve")},      # never the room key / AI settings
		"crafts": crafts, "gathers": gathers, "outcrops": outcrops, "houses": houses,
		"ai_on": bool((settings.get("ai", {}) as Dictionary).get("enabled", false)) if typeof(settings.get("ai")) == TYPE_DICTIONARY else false,
		"ai_round": {"declared": ai.get("declared", {}), "pending": ai.get("pending", [])}}
