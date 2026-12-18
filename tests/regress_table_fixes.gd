extends "res://tests/regress_weapon_groups.gd"
## PRIVATE BUILD 2026-12-13: six small table / rules fixes, played on the real table like the weapon
## groups' suite. Every fix has checks that fail on the game from before the fixes.
##   1. the turn bar after loading another table;
##   2. the top line of an area ability (name, shape and size, who it affects);
##   3. the weapon property line in body-text ink;
##   4. Rapid Correction offered only when the Focus it adds can turn the miss into a hit;
##   5. Secret Art: Full Combo's +4 song bonus, its drop to +1 after an ally's miss, and Offbeat
##      Recovery's second use protecting it;
##   6. a token's footprint follows its form's rules size (Arachne, Centaur, Lamia, Girtablilu: Large).
##   7. (added 2026-12-13, ranged/long-body round) Offbeat Recovery reaches as far as the user's Idol Song (30 ft), not 60 ft.
## Written so it also runs (and fails check by check) on the old game, where some functions are missing.

const SWORD := "light-sword--one-handed-"
const PISTOL := "pistol--one-handed-"
const AXE := "axe--one-handed-"
const COMBO := "secret-art--full-combo"
const OFFBEAT := "offbeat-recovery"
const PARCHMENT := Color8(198, 178, 147)      # the side panel's parchment, measured on a window picture


func run() -> void:
	create_timer(300.0).timeout.connect(func():
		print("FAIL: timed out")
		print("%d passed, %d failed" % [passed, failed + 1])
		quit(1))
	rd = RulesData.open()
	table = load("res://ui/table/table.tscn").instantiate()
	table.set_script(load("res://tests/weapon_group_fixture.gd"))
	root.add_child(table)
	await process_frame
	table.dice = dice
	for part in [turn_bar, area_line, property_ink, rapid_correction, full_combo, full_combo_offbeat, offbeat_range, form_sizes, token_sizes]:
		await part.call()
	print("Table fixes: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


# ---------------------------------------------------------------- 1. turn bar

## The names on the turn bar now (children already let go don't count) and whether it shows.
func bar() -> Dictionary:
	var names := []
	for ch in table.turn_strip.get_children():
		if ch is Button and not ch.is_queued_for_deletion():
			names.append(str(ch.text).trim_prefix("▶ "))
	return {"shown": (table.turn_strip.get_parent().get_parent() as Control).visible, "names": names}


func preview_table(fight: bool, rename := "") -> Dictionary:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://saves/tables/combat-preview.json"))
	for t in d.tokens:
		t.erase("character")
		if rename != "":
			t.name = "%s %s" % [rename, t.name]
	if fight:
		var ids: Array = d.tokens.map(func(t): return int(t.id))
		d.combat = {"active": true, "phase": "turns", "mode": "combat", "round": 2, "order": ids, "turn": 0, "concluded": []}
	else:
		d.combat = {}
	return d


func turn_bar() -> void:
	table.apply_state_dict(preview_table(true, "First"))
	table._refresh_turn_strip()        # (the first table's bar is up, whatever showed it)
	var a := bar()
	check(a.shown and a.names.has("First Practice Target"), "turn bar: set-up, the first fight's bar shows its names")
	# a table with no fight: the old bar must go
	var calm := OS.get_user_data_dir().path_join("table-fixes-calm.json")
	var f := FileAccess.open(calm, FileAccess.WRITE)
	f.store_string(JSON.stringify(preview_table(false, "Calm")))
	f.close()
	table.load_table(calm)
	var b := bar()
	check(not b.shown, "turn bar: loading a table with no fight hides the old table's bar")
	check(not b.names.any(func(n): return str(n).begins_with("First")), "turn bar: none of the old table's names are left on it")
	# a saved fight opens with its own bar at once
	table.apply_state_dict(preview_table(true, "Second"))
	var c := bar()
	check(c.shown, "turn bar: a loaded fight opens with its bar showing")
	check(c.names.has("Second Practice Target") and not c.names.any(func(n): return str(n).begins_with("First") or str(n).begins_with("Calm")),
		"turn bar: it lists the loaded fight's names only")
	check(int(table.cmb().current_id()) >= 0 and c.names.size() == (table.state.combat.order as Array).size(), "turn bar: one name per creature in the loaded turn order")


# ---------------------------------------------------------------- 2. area top line

func info_text() -> String:
	var out := ""
	for n in table.info_box.get_children():
		if n is RichTextLabel and not n.is_queued_for_deletion():
			out += n.text + "\n"
	return out


func area_line() -> void:
	arm(SWORD, {}, {"pal": [14, 9], "foe": [15, 11]}, ["purification-circle", "extending-spear"])
	table._select(ME)
	await table._use_ability(ME, card("purification-circle"))
	table.hover_cell = Vector2i(-1, -1)
	var s: String = table._target_status()
	check(s.begins_with("Purification Circle: 20 ft radius"), "area line: it starts with the card's name and its area (got \"%s\")" % s)
	check(s.contains("affects you and allies inside"), "area line: it says who the circle affects")
	check(s.contains("Click to place it (orange), then Confirm (Enter / Y)") and not s.contains("(red)"), "area line: the placing step is plain, no stray \"(red)\"")
	table._show_info()
	await process_frame
	check(info_text().contains("affects you and allies inside") and not info_text().contains("everyone inside is picked"),
		"area card in the side panel: it no longer says everyone inside is picked")
	table._cancel_target()
	# another template and side: everyone in a line
	var sp := card("extending-spear")
	table.pending_ab = sp
	table.pending_area = table.abl().area_of(sp)
	table.multi_targets = []
	table.target_mode = "ab_multi"
	s = table._target_status()
	check(s.begins_with("Extending Spear: 30 ft line, 5 ft wide, affects everyone else inside"), "area line: a line names its length, width and who (got \"%s\")" % s)
	table.multi_targets = [FOE]
	check(table._target_status().contains("(1 picked)"), "area line: it counts the creatures picked")
	table.target_mode = ""
	table.multi_targets = []
	# a single-target ability keeps its own line
	table.pending_ab = card("purification-circle")
	table.target_mode = "ab"
	check(table._target_status() == "Purification Circle: choose a target (red). Esc / B cancels.", "neighbour: a single-target line is unchanged")
	table.target_mode = ""


# ---------------------------------------------------------------- 3. weapon property ink

static func lum(c: Color) -> float:
	var ch := func(v: float) -> float: return v / 12.92 if v <= 0.03928 else pow((v + 0.055) / 1.055, 2.4)
	return 0.2126 * ch.call(c.r) + 0.7152 * ch.call(c.g) + 0.0722 * ch.call(c.b)


static func contrast(a: Color, b: Color) -> float:
	return (maxf(lum(a), lum(b)) + 0.05) / (minf(lum(a), lum(b)) + 0.05)


func property_ink() -> void:
	for e in [[AXE, "Wild Swing"], ["katana--one-handed-", "Keen"], ["musket--two-handed-", "Armor Pierce"]]:
		arm(e[0])
		var old: VBoxContainer = table.info_box
		table.info_box = VBoxContainer.new()
		table.add_child(table.info_box)
		table._weapon_cards(me, table.cmb().profile(me))
		var line := ""
		for n in table.info_box.get_children():
			if n is RichTextLabel and str(e[1]) in n.text:
				line = n.text
		table.info_box.queue_free()
		table.info_box = old
		var m := RegEx.create_from_string("\\[color=#([0-9a-fA-F]{6})\\]").search(line)
		var ink := Color("#" + m.get_string(1)) if m else Color.WHITE
		check(line != "", "property line (%s): the card shows %s" % e)
		check(contrast(ink, PARCHMENT) >= 4.5, "property line (%s): readable on the parchment (contrast %.1f, needs 4.5)" % [e[1], contrast(ink, PARCHMENT)])
		check(ink.to_html(false) == UiTheme.INK_BROWN.to_html(false), "property line (%s): the same ink as the body text" % e[1])


# ---------------------------------------------------------------- 4. Rapid Correction

## me shoots the pistol (Light) at a target with `ev` Evasion; the target takes it.
func shot(ev: int, d20: int) -> void:
	arm(PISTOL, {}, {"foe": [14, 10]}, ["rapid-correction"])
	me.rp = 3
	foe.custom.evasion = "%d / %d" % [ev, ev + 20]
	table.manual = [ME, FOE]
	table.answers = {"Missed": "0", "Practice Target is attacked": "none"}
	await hit(d20)


func rapid_correction() -> void:
	await shot(40, 5)
	var acc := int(last_roll().acc_bonus)
	var focus := int(table.cmb().profile(me).focus)
	check(focus > 0 and 5 + acc + focus < 40, "(set-up: a 5 misses 40 Evasion even with Focus %d)" % focus)
	check(not table.asked.has("Missed") and int(me.rp) == 3 and int(foe.hp) == 400, "Rapid Correction: not offered when its Focus can't reach the Evasion")
	var just := 5 + acc + focus      # Evasion the Precise shot just meets
	await shot(just, 5)
	check(table.asked.has("Missed") and int(me.rp) == 2 and int(foe.hp) < 400, "Rapid Correction: offered (and it hits) when the Focus just reaches the Evasion")
	await shot(just + 1, 5)
	check(not table.asked.has("Missed") and int(me.rp) == 3, "Rapid Correction: not offered one point short")
	# the Dodge counts: the Precise shot is checked against the Dodge Evasion
	arm(PISTOL, {}, {"foe": [14, 10]}, ["rapid-correction"])
	me.rp = 3
	foe.rp = 2
	foe.custom.evasion = "%d / %d" % [just - 4, just + 10]
	table.manual = [ME, FOE]
	table.answers = {"Missed": "0", "Practice Target is attacked": "dodge"}
	await hit(5)
	check(not table.asked.has("Missed") and int(me.rp) == 3, "Rapid Correction: not offered when the target's Dodge still beats it")
	# an automatic enemy shooter doesn't waste its RP either
	arm(PISTOL, {}, {"foe": [14, 10]}, ["rapid-correction"])
	me.rp = 3
	me.side = "enemy"
	foe.side = "party"
	foe.custom.evasion = "40 / 60"
	table.manual = [FOE]
	table.answers = {"Practice Target is attacked": "none"}
	await hit(5)
	check(int(me.rp) == 3, "Rapid Correction: an automatic shooter keeps its RP when it can't hit")


# ---------------------------------------------------------------- 5. Full Combo

func pal_card(id: String) -> Dictionary:
	for cd in table.abl().list_for(pal):
		if str(cd.id) == id:
			return cd
	return {}


func song_bonus() -> int:
	return int(table.cmb().aura_bonus(me, "damage"))


## pal sings Full Combo (and knows Offbeat Recovery) next to me and the target.
func sing() -> void:
	arm(SWORD, {"pal": [COMBO, OFFBEAT]}, {"pal": [11, 11]}, ["deckbreaker"])
	pal.rp = 3
	for l in table.abl().start_effect(pal, pal_card(COMBO)):
		table._log(l)


func combo_effect() -> Dictionary:
	for e in pal.get("effects", []):
		if str(e.get("id", "")) == COMBO:
			return e
	return {}


func full_combo() -> void:
	arm(SWORD, {"pal": [COMBO, OFFBEAT]}, {"pal": [11, 11]})
	dice.next_d20 = [15]
	await table.attack(me, foe, "heavy")
	var base := int(last_roll().get("dmg_bonus", 0))       # a Heavy attack's bonus with no song
	sing()
	check(not combo_effect().is_empty(), "(set-up: Full Combo is active)")
	check(song_bonus() == 4, "Full Combo: allies within 30 ft get +4 damage (got %d)" % song_bonus())
	foe.custom.evasion = "10 / 30"
	dice.next_d20 = [15]
	await table.attack(me, foe, "heavy")
	check(int(last_roll().get("dmg_bonus", -1)) == base + 8, "Full Combo: doubled on a Heavy attack (+8; got %d over %d)" % [int(last_roll().get("dmg_bonus", -1)) - base, base])
	# a plain miss by an ally (no Offbeat for a basic miss Lock On can't save)
	foe.custom.evasion = "40 / 60"
	table.manual = [1, FOE]
	table.answers = {"Missed": "0", "Practice Target is attacked": "none"}
	await hit(2)
	check(not table.asked.has("Missed") and int(pal.rp) == 3, "Full Combo: Offbeat isn't offered after a basic miss Lock On can't save")
	check(song_bonus() == 1, "Full Combo: an ally's miss drops the bonus to +1 (got %d)" % song_bonus())
	check(log_has("missed, so Preview Performer's song bonus drops to +1"), "Full Combo: the log says so")
	save_and_load()
	check(song_bonus() == 1, "Full Combo: still +1 after saving and opening the table")
	# a second miss changes nothing more; singing it again starts at +4
	await hit(2)
	check(song_bonus() == 1, "Full Combo: never below +1")
	pal.rp = 3
	pal.used = {}
	pal.ap = 4
	pal.mana = 9
	for l in table.abl().start_effect(pal, pal_card(COMBO)):
		table._log(l)
	check(song_bonus() == 4, "Full Combo: sung again, it is back to +4")
	# the singer's own miss: the text says "an ally"
	foe.custom.evasion = "40 / 60"
	dice.next_d20 = [2]
	await table.attack(pal, foe, "light")
	check(song_bonus() == 4, "Full Combo: the singer's own miss isn't an ally's miss")
	# an enemy's miss isn't an ally's either
	sing()
	foe.custom.lightAttack = "-40 Accuracy, 2d4+3"
	dice.next_d20 = [2]
	await table.attack(foe, me, "light")
	check(table.rolls.size() > 0 and int(table.rolls[-1].att) == FOE, "(set-up: the enemy attacked)")
	check(song_bonus() == 4, "Full Combo: an enemy's miss changes nothing")
	# a hit changes nothing
	sing()
	foe.custom.evasion = "10 / 30"
	dice.next_d20 = [15]
	await table.attack(me, foe, "light")
	check(song_bonus() == 4, "Full Combo: a hit keeps +4")


func full_combo_offbeat() -> void:
	# an ally's ability misses: Offbeat Recovery's second use keeps the +4
	sing()
	foe.custom.evasion = "40 / 60"
	table.manual = [1, FOE]
	table.answers = {"Missed": "0", "Practice Target is attacked": "none"}
	dice.next_d20 = [2]
	await use("deckbreaker", [foe])
	check(table.asked.has("Missed") and int(pal.rp) == 2, "Offbeat for Full Combo: offered after an ally's ability misses, 1 RP")
	check(song_bonus() == 4 and int(foe.hp) == 400, "Offbeat for Full Combo: the miss doesn't count (+4 stays), and it is still a miss")
	check(not bool(last_roll().get("lock_on", false)), "Offbeat for Full Combo: the attack doesn't gain Lock On")
	check(log_has("miss doesn't count against Secret Art: Full Combo"), "Offbeat for Full Combo: the log says so")
	# turned down: the miss counts
	sing()
	foe.custom.evasion = "40 / 60"
	table.manual = [1, FOE]
	table.answers = {"Missed": "-1", "Practice Target is attacked": "none"}
	dice.next_d20 = [2]
	await use("deckbreaker", [foe])
	check(table.asked.has("Missed") and int(pal.rp) == 3 and song_bonus() == 1, "Offbeat for Full Combo: turned down, the ability's miss drops it to +1")
	# nothing to protect: not offered
	sing()
	combo_effect().aura.value = 1
	foe.custom.evasion = "40 / 60"
	table.manual = [1, FOE]
	table.answers = {"Missed": "0", "Practice Target is attacked": "none"}
	dice.next_d20 = [2]
	await use("deckbreaker", [foe])
	check(not table.asked.has("Missed") and int(pal.rp) == 3, "Offbeat for Full Combo: not offered when the song is already at +1")
	# no Full Combo: an ability miss offers nothing (the first use is for basic attacks)
	arm(SWORD, {"pal": [OFFBEAT]}, {"pal": [11, 11]}, ["deckbreaker"])
	pal.rp = 3
	foe.custom.evasion = "40 / 60"
	table.manual = [1, FOE]
	table.answers = {"Missed": "0", "Practice Target is attacked": "none"}
	dice.next_d20 = [2]
	await use("deckbreaker", [foe])
	check(not table.asked.has("Missed") and int(pal.rp) == 3, "neighbour: without Full Combo, Offbeat isn't offered after an ability miss")


# ---------------------------------------------------------------- 7. Offbeat Recovery's range

## Offbeat Recovery (0.13.3) requirement: "An ally within your Idol Song's range misses a basic attack." Every Idol Song is
## 30 ft. me (at 10,10) makes a Light attack that only the target's Dodge makes miss; pal stands `cells` squares east of me.
func offbeat_at(cells: int, pal_knows: Array) -> void:
	arm(SWORD, {"pal": pal_knows}, {"pal": [10 + cells, 10]})
	pal.rp = 3
	foe.rp = 1
	foe.custom.guard = "0 / 0"
	table.manual = [1, FOE]
	table.answers = {"Missed": "0", "Practice Target is attacked": "dodge"}
	await hit(15)


func offbeat_range() -> void:
	await offbeat_at(6, [OFFBEAT])
	check(table.cmb().distance_ft(pal, me) == 30, "(set-up: the ally is 30 ft away; got %d)" % table.cmb().distance_ft(pal, me))
	check(table.asked.has("Missed") and int(pal.rp) == 2, "Offbeat range: offered to a user 30 ft from the ally (the Idol Song range)")
	await offbeat_at(7, [OFFBEAT])
	check(not table.asked.has("Missed") and int(pal.rp) == 3, "Offbeat range: not offered at 35 ft (past the Idol Song range)")
	await offbeat_at(11, [OFFBEAT])
	check(not table.asked.has("Missed") and int(pal.rp) == 3, "Offbeat range: not offered at 55 ft (the old flat 60 ft let it)")
	await offbeat_at(6, [OFFBEAT, "one-beat--one-heart"])
	check(table.asked.has("Missed") and int(pal.rp) == 2, "Offbeat range: a user who knows an Idol Song: offered at that song's 30 ft")
	await offbeat_at(8, [OFFBEAT, "one-beat--one-heart"])
	check(not table.asked.has("Missed") and int(pal.rp) == 3, "Offbeat range: ... and not at 40 ft")
	var a: Abilities = table.abl()
	check(a.has_method("idol_song_range") and int(a.call("idol_song_range", pal)) == 30, "Offbeat range: the user's Idol Song range is 30 ft")
	check(str(a.spec(pal_card(OFFBEAT)).get("trick", {}).get("range", "")) == "idol_song", "Offbeat range: the card's range follows the Idol Song (data)")
	# neighbours: other tricks keep their plain number ranges
	check(not a.has_method("trick_range") or int(a.call("trick_range", pal, {"range": 60})) == 60, "neighbour: a trick with a number range keeps it")


# ---------------------------------------------------------------- 6. token sizes

func form_size():
	return load("res://rules/form_size.gd") if ResourceLoader.exists("res://rules/form_size.gd") else null


func form_sizes() -> void:
	var fs = form_size()
	check(fs != null, "form size: the rules-size helper exists")
	if fs == null:
		failed += 5
		print("FAIL: form size: skipped 5 checks (no helper)")
		return
	for e in [["arachne_f", "Large"], ["arachne_m", "Large"], ["centaur_f", "Large"], ["lamia_m", "Large"], ["spider_f", "Medium"]]:
		check(fs.of_body(e[0], rd) == e[1], "form size: a %s body is %s by the rules (got %s)" % [e[0], e[1], fs.of_body(e[0], rd)])
	check(fs.of_body("std_f", rd) == "", "form size: a body with no race says nothing")
	for bt in ["arachne--spiderfolk-", "girtablilu--scorpionfolk-"]:
		var ch := Character.new()
		ch.size = "Medium"       # (a sheet saved without the size)
		ch.creation = {"breakthroughs": [bt]}
		check(fs.of_character(ch) == "Large", "form size: a character with %s is Large" % bt)
	var plain := Character.new()
	plain.size = "Small"
	check(fs.of_character(plain) == "Small", "form size: other characters keep their sheet's size")


func token(name: String) -> Dictionary:
	for t in table.state.tokens:
		if str(t.name) == name:
			return t
	return {}


func no_overlap() -> bool:
	var seen := {}
	for t in table.state.tokens:
		for c in table.state.cells_of(t):
			if seen.has(c):
				return false
			seen[c] = true
	return true


func token_sizes() -> void:
	table.load_table("res://saves/tables/miniature-fitting-room-r17b.json")
	for n in ["Arachne female / Default binding", "Arachne female / Fighter shirt", "Arachne male / Bare torso", "Arachne male / Fighter shirt"]:
		check(str(token(n).get("size", "")) == "Large", "token size: %s fills 2 x 2 squares (Large)" % n)
	for n in ["Spiderfolk / Fighter and rapier", "Lizard / Bard outfit and sword", "Heavy male / Medium armour, sword and shield"]:
		check(str(token(n).get("size", "")) == "Medium", "neighbour: %s stays Medium" % n)
	check(no_overlap(), "token size: grown tokens don't overlap anyone")
	table.load_table("res://saves/tables/mini-interchange-pack34-pairs.json")
	check(str(token("Centaur, female A").get("size", "")) == "Large" and str(token("Lamia, male B").get("size", "")) == "Large",
		"token size: Centaur and Lamia minis are Large through the same path")
	check(str(token("Heavy bear, male A").get("size", "")) == "Medium" and str(token("Standard, female A").get("size", "")) == "Medium",
		"neighbour: bear and standard bodies stay Medium")
	check(no_overlap(), "token size: no overlaps on the pairs table either")
	# choosing a Large-body mini grows the token; a bigger token isn't shrunk
	arm(SWORD)
	foe2.mini = ""
	table.set_mini(foe2, "user:a0cccf024ca32249")
	check(str(foe2.size) == "Large", "token size: picking an Arachne mini makes the token Large")
	table.state.set_size(foe2, "Huge")
	table.set_mini(foe2, "user:4ba63c3d8494a078")
	check(str(foe2.size) == "Huge", "token size: a Huge token with an Arachne mini stays Huge (never shrunk)")
	table.set_mini(foe, "")
	check(str(foe.size) == "Medium", "neighbour: a token with no parts mini keeps its size")
