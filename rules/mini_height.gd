extends RefCounted
## PRIVATE BUILD 2026-12-15 (mini sizing; code by Claude Opus): how tall a token's 3D mini stands.
##
## The mini's HEIGHT comes from its race and body; its FOOTPRINT (squares it fills, reach, movement,
## collision, picking) still comes only from the token's rules size and is never changed here.
## Before this, every mini was scaled to 0.95 x its squares, so a Gnome or Pixie stood as tall as a human
## and a Large Centaur, Lamia or Arachne carried a human half nearly twice a human's size.
##
## One number per race: "person" = the size of the figure's person next to a human (1.0). A human stands
## HUMAN_CELLS squares tall (the height every Medium mini already had). The rulebook gives no heights in
## feet; where it says something about size it is followed, everything else is marked "our choice".
## Used through preload("res://rules/mini_height.gd") (no class_name: nothing new in the class cache).

const HUMAN_CELLS := 0.95

## sub-race / race / form (lower case) -> [person, source]
const RACE := {
	"human": [1.0, "our choice (the height every Medium mini had)"],
	"bearfolk": [1.13, "rulebook: 'Most stand a head taller than the average human'"],
	"bullfolk": [1.13, "rulebook: 'Bullfolk tower over those around them' (how much: our choice, as Bearfolk)"],
	"cowfolk": [0.93, "rulebook: 'Cowfolk possess short and curvy figures' (how much: our choice)"],
	"gnome": [0.6, "rulebook: Size Small (height: our choice)"],
	"mothfolk": [0.6, "rulebook: Size Small (height: our choice)"],
	"ratfolk": [0.6, "rulebook: Size Small (height: our choice)"],
	"willo wisp": [0.6, "rulebook: Size Small (height: our choice)"],
	"pixie": [0.3, "rulebook: Size Tiny, 'tiny flying beings', 'diminutive' (height: our choice, kept readable)"],
	"centaur": [1.2, "rulebook: Size Large (person 1.2 x human: our choice; the body is short, see the report)"],
	"lamiafolk": [1.1, "rulebook: Size Large (person 1.1 x human: our choice)"],
	"arachne": [1.15, "rulebook: Arachne 'you become Large size' (person 1.15 x human: our choice)"],
	"girtablilu": [1.15, "homebrew: Girtablilu 'you become Large size' (person 1.15 x human: our choice, as Arachne)"],
}
## Any other race or sub-race (Medium in the rules): a human's height (our choice).
const OTHER := [1.0, "our choice: no height in the rules, Medium, as a human"]

## A size the sheet has that its race does not (Large Specimen, Small Specimen): the person grows or
## shrinks by these steps, relative to the race's own size (our choice).
const SIZE_STEP := {"Tiny": 0.3, "Small": 0.6, "Medium": 1.0, "Large": 1.5, "Huge": 2.25, "Gargantuan": 3.0}

## A mini with no race (a monster, a bundled or imported mini on a token without a character): its
## height comes from the token's size, as before for Medium and bigger (0.95 x squares; our choice for
## Tiny and Small, which used to stand as tall as a Medium one).
const NO_RACE := {"Tiny": 0.3, "Small": 0.6, "Medium": 1.0, "Large": 2.0, "Huge": 3.0, "Gargantuan": 4.0}

## Parts-pack body id prefix -> the race whose height it shows when no character says otherwise.
const BODY_RACE := {
	"std": "human", "heavy_m": "human", "heavy_f": "human",
	"heavy_bull": "bullfolk", "heavy_bear": "bearfolk", "heavy_boar": "pigfolk",
	"lizard": "lizardfolk", "spider": "spiderfolk", "scorpion": "scorpionfolk",
	"centaur": "centaur", "lamia": "lamiafolk", "arachne": "arachne",
	"girtablilu": "girtablilu", "scorpion_large": "girtablilu",
}
## The forms that are Large by their body (no size step on top).
const BIG_BODIES := ["centaur", "lamiafolk", "arachne", "girtablilu"]
## Character.BIG_FORMS breakthrough -> form
const FORM_OF_BT := {"arachne--spiderfolk-": "arachne", "girtablilu--scorpionfolk-": "girtablilu"}

static var _base_size := {}      # sub-race / race name -> its own rules size


static func person_of(key: String) -> Array:
	return RACE.get(key.to_lower(), OTHER)


## The longest matching body prefix's race ("" = not a parts-pack body).
static func race_of_body(body: String) -> String:
	var best := ""
	for k in BODY_RACE:
		if body.begins_with(k) and k.length() > best.length():
			best = k
	return str(BODY_RACE[best]) if best != "" else ""


## The rules size a race / sub-race has on its own ("Size: Small" in its text), by name. Medium if unsaid.
static func base_size(rd, name: String) -> String:
	var key := name.to_lower()
	if _base_size.has(key):
		return _base_size[key]
	var size := "Medium"
	if rd != null and name != "":
		var e: Dictionary = rd.find("ancestries", "name", name)
		if e.is_empty():
			e = rd.find("primary_races", "name", name)
		var txt := str(e.get("description_text", e.get("description", "")))
		var m := RegEx.create_from_string("Size\\s*:\\s*([A-Za-z]+)").search(txt)
		if m:
			var s := m.get_string(1)
			size = str({"T": "Tiny", "S": "Small", "M": "Medium", "L": "Large", "H": "Huge"}.get(s, s)).capitalize()
	if not SIZE_STEP.has(size):
		size = "Medium"
	_base_size[key] = size
	return size


## The plan for one mini: {"mode": "person"|"size", "person": x, "why": text} (mode "size": "person" is the
## multiple of a human's height for the whole figure). `ch` = the token's Character (or null), `body` =
## the parts-pack body its mini was built on ("" if none), `token_size` = the token's rules size.
static func plan(ch, body: String, token_size: String, rd = null) -> Dictionary:
	if ch != null and (str(ch.subrace_name) != "" or str(ch.race_name) != ""):
		var key := str(ch.subrace_name) if str(ch.subrace_name) != "" else str(ch.race_name)
		var form := ""
		for bt in (ch.creation.get("breakthroughs", []) as Array if ch.creation is Dictionary else []):
			if FORM_OF_BT.has(str(bt)):
				form = FORM_OF_BT[str(bt)]
		var r: Array = person_of(form if form != "" else key)
		var p := float(r[0])
		var why := "%s: %s" % [form if form != "" else key, r[1]]
		if form == "" and not BIG_BODIES.has(key.to_lower()):
			var own := base_size(rd, key)
			var now := str(ch.size).capitalize() if str(ch.size) != "" else own
			if SIZE_STEP.has(now) and now != own:
				p *= float(SIZE_STEP[now]) / float(SIZE_STEP[own])
				why += "; sheet is %s, race is %s (x%s, our choice)" % [now, own, snappedf(float(SIZE_STEP[now]) / float(SIZE_STEP[own]), 0.01)]
		return {"mode": "person", "person": snappedf(p, 0.0001), "why": why}
	var race := race_of_body(body)
	if race != "":
		var r2: Array = person_of(race)
		var p2 := float(r2[0])
		var why2 := "body %s -> %s: %s" % [body, race, r2[1]]
		var ts := token_size.capitalize()
		if not BIG_BODIES.has(race) and SIZE_STEP.has(ts) and ts != "Medium":
			p2 *= float(SIZE_STEP[ts])
			why2 += "; token is %s (x%s, our choice)" % [ts, SIZE_STEP[ts]]
		return {"mode": "person", "person": snappedf(p2, 0.0001), "why": why2}
	var ts2 := token_size.capitalize() if NO_RACE.has(token_size.capitalize()) else "Medium"
	return {"mode": "size", "person": float(NO_RACE[ts2]), "why": "no race: token size %s" % ts2}


## A text that changes when the plan does (part of the token's signature, so the mini is made again).
static func key(p: Dictionary) -> String:
	return "%s:%s" % [p.get("mode", ""), p.get("person", "")]
