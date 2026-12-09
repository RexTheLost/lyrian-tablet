class_name Encounter
extends RefCounted
## GM helpers from the rulebook's "Enemies" / "Making Enemies" sections (step 7).
## - Balance: 1 player = 1 heroic = 4 grunts; a boss = 4 players.
## - Danger level by party Spirit Core: F 800-2000, E 2000-3000, D 3000-4000, C 4000-5000.
## - Making enemies: HP and main-stat tables per rank; main-stat total about 13-14 (grunt),
##   18-19 (heroic), 22-24 (boss) against new players, +1 per ~800 EXP of party Spirit Core.

const WEIGHT := {"grunt": 0.25, "heroic": 1.0, "boss": 4.0}
const DANGER := [["F", 800], ["E", 2000], ["D", 3000], ["C", 4000], ["B", 5000]]
const LEVELS := ["Very Low", "Low", "Average", "High", "Very High"]
## HP per rank and level (the table's "<5" / "50+" ends taken as the number shown).
const HP := {"grunt": [5, 20, 25, 40, 50], "heroic": [30, 45, 60, 75, 90], "boss": [150, 180, 210, 250, 300]}
const STAT_TOTAL := {"grunt": 13, "heroic": 18, "boss": 23}
const BASE_SC := 800
## Where the stat points go: power, focus, agility, toughness weights.
const STYLES := {
	"Balanced": [1, 1, 1, 1], "Bruiser (Power)": [2, 1, 1, 1.4], "Caster (Focus)": [0.8, 2, 1, 1],
	"Skirmisher (Agility)": [1, 1, 2, 0.8], "Tank (Toughness)": [1, 0.8, 0.8, 2]}


static func danger_for(sc: int) -> String:
	var best := "F"
	for d in DANGER:
		if sc >= int(d[1]):
			best = d[0]
	return best


## Danger letter of a bestiary entry ("F+", "F (B)" -> its first letter).
static func danger_letter(m: Dictionary) -> String:
	var s := str(m.get("dangerLevel", "")).strip_edges()
	return s.substr(0, 2) if s.begins_with("EX") else s.substr(0, 1)


static func rank_of(m: Dictionary) -> String:
	var type := str(m.get("type", ""))
	if type.begins_with("Grunt"):
		return "grunt"
	if type.begins_with("Boss") or "Boss" in type:
		return "boss"
	return "heroic"


## The monsters without the odd ones far tougher than their rank and danger usually are (over
## twice the median HP of their rank + danger: a 250 HP Heroic F slime among 70 HP ones). The
## rank weights assume a typical monster, so generated fights (Quick Play, the AI GM's spawn
## list) leave the odd ones out; the GM can still place them by hand.
static func typical(monsters: Array) -> Array:
	var hps := {}
	for m in monsters:
		var k := "%s|%s" % [rank_of(m), danger_letter(m)]
		if not hps.has(k):
			hps[k] = []
		hps[k].append(CharacterBuilder.leading_int(m.get("hp", "0")))
	for k in hps:
		(hps[k] as Array).sort()
	return monsters.filter(func(m):
		var v: Array = hps["%s|%s" % [rank_of(m), danger_letter(m)]]
		return CharacterBuilder.leading_int(m.get("hp", "0")) <= int(v[v.size() / 2]) * 2)


## {party: player count, avg_sc, weight: enemies in player-equivalents, ratio, label}
static func rate(players: Array, enemies: Array) -> Dictionary:
	var sc := 0
	for p in players:
		sc += int(p.get("sc", 0))
	var n := players.size()
	var w := 0.0
	for e in enemies:
		w += float(WEIGHT.get(str(e.get("rank", "heroic")), 1.0)) * int(e.get("count", 1))
	var ratio := w / maxf(1.0, float(n))
	var label := "no party"
	if n > 0:
		if w == 0.0:
			label = "no enemies"
		elif ratio < 0.6:
			label = "easy"
		elif ratio < 0.9:
			label = "moderate"
		elif ratio <= 1.25:
			label = "challenging (the rulebook's even fight)"
		elif ratio < 2.0:
			label = "hard"
		else:
			label = "deadly"
	var avg := sc / maxi(1, n)
	return {"party": n, "avg_sc": avg, "weight": w, "ratio": ratio, "label": label, "danger": danger_for(avg)}


## A stat block in the bestiary's format (so Combat.monster_profile reads it).
## rank: grunt / heroic / boss; hp_level: 0-4 (Very Low .. Very High); party_sc: average
## Spirit Core (adds +1 stat point per 800 above 800); style: a STYLES key.
static func make_enemy(name: String, rank: String, hp_level: int, party_sc: int, style := "Balanced",
		kind := "Humanoid") -> Dictionary:
	var total := int(STAT_TOTAL.get(rank, 18)) + maxi(0, (party_sc - BASE_SC) / 800)
	var wts: Array = STYLES.get(style, STYLES.Balanced)
	var sum := 0.0
	for x in wts:
		sum += float(x)
	var keys := ["power", "focus", "agility", "toughness"]
	var vals := []
	var given := 0
	for i in 4:
		var v := maxi(1, int(floor(total * float(wts[i]) / sum)))
		vals.append(v)
		given += v
	# hand out what rounding left, to the most weighted stats first
	var order := [0, 1, 2, 3]
	order.sort_custom(func(a, b): return float(wts[a]) > float(wts[b]))
	var k := 0
	while given < total:
		vals[order[k % 4]] += 1
		given += 1
		k += 1
	var st := {}
	for i in 4:
		st[keys[i]] = int(vals[i])
	var ap := 2 if rank == "grunt" else (6 if rank == "boss" else 4)
	var rp := 1 if rank == "grunt" else 2 + int(st.agility) + (2 if rank == "boss" else 0)
	var hp: int = HP.get(rank, HP.heroic)[clampi(hp_level, 0, 4)]
	var ev := RulesConst.BASE_EVASION + int(st.agility)
	return {"name": name, "type": "%s %s" % [rank.capitalize(), kind], "dangerLevel": danger_for(party_sc),
		"hp": str(hp), "mana": str(RulesConst.BASE_MANA + int(st.power)), "ap": str(ap), "rp": str(rp),
		"initiative": "%+d" % int(st.agility), "focus": str(st.focus), "power": str(st.power),
		"agility": str(st.agility), "toughness": str(st.toughness),
		"evasion": "%d / %d" % [ev, ev + RulesConst.DODGE_EVASION_BONUS],
		"guard": "%d / %d" % [int(st.toughness), 2 * int(st.toughness)], "movementSpeed": "20ft",
		"fitness": "2", "cunning": "2", "reason": "2", "awareness": "2", "presence": "2",
		"lightAttack": "%+d Accuracy, 2d4+%d" % [int(st.focus), int(st.power)],
		"heavyAttack": "%+d Accuracy, 4d6+%d" % [int(st.focus), 2 * int(st.power)],
		"custom": true}


## Give a saved character EXP, IP, Clim and items. The awards go into the sheet's creation data
## (CharacterBuilder.awards) and the sheet is rebuilt, so the wizard keeps them. Returns the new
## sheet dictionary (already written to `path`), or {} if the file isn't a character.
static func award(data: RulesData, path: String, exp: int, ip: int, clim: int, items := {}) -> Dictionary:
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(d) != TYPE_DICTIONARY:
		return {}
	var out := adjust_sheet(data, d, exp, ip, clim, items)
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "\t"))
	f.close()
	return out


## The same change on a sheet dictionary (amounts may be negative: trades, spending).
static func adjust_sheet(data: RulesData, d: Dictionary, exp: int, ip: int, clim: int, items := {}) -> Dictionary:
	var out: Dictionary
	if d.has("creation") and typeof(d.creation) == TYPE_DICTIONARY and not d.creation.is_empty():
		var b := CharacterBuilder.from_dict(d.creation, data)
		b.awards.exp = int(b.awards.exp) + exp
		b.awards.ip = int(b.awards.ip) + ip
		b.awards.clim = int(b.awards.clim) + clim
		for k in items:
			b.awards.items[k] = int(b.awards.items.get(k, 0)) + int(items[k])
		out = b.build().to_dict()
		for k in Character.CAMPAIGN_KEYS:      # the rebuild doesn't know the campaign state: keep it
			if d.has(k):
				out[k] = d[k]
		out["complete"] = b.is_complete()
		# crafting / gathering skills the Creator's choices don't hold (an older or hand-made file)
		var old_sk: Dictionary = d.get("skills", {}) if typeof(d.get("skills")) == TYPE_DICTIONARY else {}
		for s in old_sk:
			if not s in RulesConst.SKILLS and int(old_sk[s]) > int(out.skills.get(s, 0)):
				out.skills[s] = int(old_sk[s])
	else:
		out = d
		out.exp_unspent = int(d.get("exp_unspent", 0)) + exp
		out.ip = int(d.get("ip", 0)) + ip
		out.clim = int(d.get("clim", 0)) + clim
		var its: Dictionary = out.get("items", {})
		for k in items:
			its[k] = int(its.get(k, 0)) + int(items[k])
		out.items = its
	for k in (out.get("items", {}) as Dictionary).keys():
		if int(out.items[k]) <= 0:
			out.items.erase(k)
	return out
