class_name MiniMoves
extends VBoxContainer
## PRIVATE PROTOTYPE (not the author's code; Claude Opus, 2026-12-17). "Try its moves": plays the mini's idle, walk,
## attack with what it holds, block, cast, hit and fall, one at a time or all one by one, then it is back to idle.
## It asks the mini (the table's own TokenMini) the same way the table does: the attack's roles come from the
## table's attack_roles() for the weapon in hand, a spell's from its ability_roles(), and a block is
## act(["block"], "") as in a fight. So what plays here is what will play on the table; a move the mini does not
## have is said in plain words (and nothing pretends to be it).

const MOVES := [["idle", "Stand"], ["walk", "Walk"], ["attack", "Attack"], ["block", "Block"], ["cast", "Cast a spell"], ["hit", "Take a hit"], ["fall", "Fall down"]]

var model: TokenMini
var compact := false
## -> Array: the action roles of an attack with what the mini holds (MiniMoves.roles_for_parts or roles_for_character).
var attack_roles: Callable = func() -> Array: return []
var attack_name: Callable = func() -> String: return ""
## -> bool: a shield in the off hand (a block is then "with the shield").
var has_shield: Callable = func() -> bool: return false
## (bool) -> void: pull the preview's view back while the figure lies down (MiniPreview.fall_view).
var on_fall: Callable = func(_on: bool) -> void: pass
var said: Label
var picker: OptionButton            # compact: one list instead of a row of buttons
var playing := ""                   # the move playing now ("" = idle)
var last := {}                      # move -> what it showed (the tests read it)
var _run := 0                       # bumped to stop a "one by one" run


func _init(small := false) -> void:
	compact = small
	name = "MiniMoves"
	add_theme_constant_override("separation", 2)
	if compact:
		var row := HBoxContainer.new()
		add_child(row)
		picker = OptionButton.new()
		picker.name = "MovePick"
		picker.fit_to_longest_item = false
		picker.custom_minimum_size = Vector2(150, 40)
		picker.tooltip_text = "Try one of its moves"
		picker.add_item("Try a move...")
		for m in MOVES:
			picker.add_item(str(m[1]))
		picker.add_item("All, one by one")
		picker.item_selected.connect(func(i):
			if i > 0 and i <= MOVES.size():
				play(str(MOVES[i - 1][0]))
			elif i == MOVES.size() + 1:
				play_all()
			picker.select(0))
		row.add_child(picker)
	else:
		var head := Label.new()
		head.text = "Try its moves"
		head.theme_type_variation = "Hint"
		add_child(head)
		var flow := HFlowContainer.new()
		flow.name = "MoveButtons"
		flow.add_theme_constant_override("h_separation", 4)
		flow.add_theme_constant_override("v_separation", 4)
		add_child(flow)
		for m in MOVES:
			var id := str(m[0])
			var b := UiTheme.button(str(m[1]), "", func(): play(id), 34)
			b.name = "Move_" + id
			b.tooltip_text = "Play its %s once, then back to standing" % str(m[1]).to_lower()
			b.add_theme_font_size_override("font_size", 15)
			flow.add_child(b)
		var all := UiTheme.button("All", "", play_all, 34)
		all.name = "Move_all"
		all.tooltip_text = "Every move once, one after the other"
		all.add_theme_font_size_override("font_size", 15)
		flow.add_child(all)
	said = Label.new()
	said.name = "MoveSaid"
	said.theme_type_variation = "Hint"
	said.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	said.custom_minimum_size.x = 240 if compact else 360
	add_child(said)


## A new figure in the preview: any move playing stops.
func attach(m: TokenMini) -> void:
	_run += 1
	on_fall.call(false)
	model = m
	playing = ""
	if said:
		said.text = ""


## Plays one move; -> what it showed (also in `said`).
func play(move: String) -> String:
	if model == null or not is_instance_valid(model):
		return _say(move, "No figure to move.")
	if model.anim == null:
		return _say(move, "This figure is a still model: it has no moves (on the table it only bobs, lunges, shakes or tips over).")
	_back_to_idle()
	playing = move
	match move:
		"idle":
			model.set_moving(false)
			return _say(move, "Stands ready." if model.clips.has("idle") else "Stand: it has no standing move; it stands still.")
		"walk":
			model.set_moving(true)
			_stop_walk_later(_run)
			return _say(move, "Walks." if model.clips.has("walk") else "Walk: it has no walk; on the table it bobs along.")
		"attack":
			var roles: Array = attack_roles.call()
			var what := str(attack_name.call())
			var got := _first_clip(roles, "attack")
			model.act(roles, "attack")
			var with := (" with " + what) if what != "" else ""
			if got[1] == "":
				return _say(move, "Attack%s: it has no attack move; on the table it lunges forward." % with)
			return _say(move, _attack_words(what))
		"block":
			var gb := _first_clip(["block"], "")
			if gb[1] == "":
				playing = ""
				return _say(move, "Block: it has no block move; on the table it stays as it is when it blocks.")
			model.act(["block"], "")
			var held := _short_name(str(attack_name.call()))
			return _say(move, "Blocks with the shield." if has_shield.call() else ("Blocks with the %s." % held if held != "" and held != "unarmed" else "Blocks with its arms."))
		"cast":
			var roles2: Array = load("res://ui/table/table.gd").ability_roles({"id": ""}, true, false, false, true, {})
			var gc := _first_clip(roles2, "attack")
			if gc[0] == "attack" or gc[1] == "":
				playing = ""
				return _say(move, "Cast: it has no casting move; on the table a spell plays its plain attack instead.")
			model.act(roles2, "attack")
			return _say(move, "Casts a spell.")
		"hit":
			model.hit()
			return _say(move, "Takes a hit." if model.clips.has("hit") else "Take a hit: it has no move for it; on the table it shakes.")
		"fall":
			model.set_down(true)
			on_fall.call(true)
			_get_up_later(_run)
			return _say(move, "Falls down, then stands up again here." if model.clips.has("down") else "Fall down: it has no move for it; on the table it tips over.")
	return _say(move, "Walks.")


## Every move once, one after the other, then back to idle.
func play_all() -> void:
	_run += 1
	var me := _run
	for m in MOVES:
		if me != _run or model == null or not is_instance_valid(model):
			return
		var r := _run
		play(str(m[0]))
		_run = r                  # (play() of a single move does not stop this run)
		await _wait_move(str(m[0]), me)
	if me == _run:
		_back_to_idle()
		playing = ""
		said.text += "\nAll its moves played; back to idle."


func _wait_move(move: String, me: int) -> void:
	var tree := get_tree()
	if tree == null:
		return
	var t := 0.0
	var most := 2.2 if move in ["idle", "walk"] else (3.2 if move == "fall" else 4.0)
	while t < most and me == _run and model and is_instance_valid(model):
		await tree.process_frame
		t += get_process_delta_time()
		if move in ["attack", "block", "cast", "hit"] and t > 0.3 and not model._busy:
			break
	await tree.create_timer(0.25).timeout


func _back_to_idle() -> void:
	if model == null or not is_instance_valid(model):
		return
	if model.down:
		model.set_down(false)
	on_fall.call(false)
	model.set_moving(false)


func _stop_walk_later(me: int) -> void:
	var tree := get_tree()
	if tree == null:
		return
	await tree.create_timer(2.0).timeout
	if me == _run and model and is_instance_valid(model) and playing == "walk":
		model.set_moving(false)
		playing = ""


func _get_up_later(me: int) -> void:
	var tree := get_tree()
	if tree == null:
		return
	await tree.create_timer(2.6).timeout
	if me == _run and model and is_instance_valid(model) and playing == "fall":
		model.set_down(false)
		on_fall.call(false)
		playing = ""


## [the role that will play, its clip] for these roles then the fallback, the way TokenMini.act picks.
func _first_clip(roles: Array, fallback: String) -> Array:
	for r in roles:
		if model.clips.has(str(r)):
			return [str(r), str(model.clips[str(r)])]
	if fallback != "" and model.clips.has(fallback):
		return [fallback, str(model.clips[fallback])]
	return [fallback, ""]


func _say(move: String, text: String) -> String:
	last[move] = text
	if said:
		said.text = text
	return text


## "Longsword (One-Handed/Two-Handed)" -> "longsword"
static func _short_name(n: String) -> String:
	var w := n.get_slice(" (", 0).strip_edges().to_lower()
	return str({"small weapons": "dagger", "bludgeoning weapon": "club", "set of missiles": "throwing knives", "heavy blade": "greatsword", "light sword": "sword"}.get(w, w))


## The attack in plain words: what it does with what it holds.
static func _attack_words(weapon: String) -> String:
	var w := _short_name(weapon)
	if w == "" or w == "unarmed":
		return "Attacks with its fists."
	if w.contains("bow") or w.contains("crossbow"):
		return "Shoots the %s." % w
	if w.contains("musket") or w.contains("pistol") or w.contains("gun") or w.contains("rifle"):
		return "Fires the %s." % w
	if w.contains("staff") or w.contains("wand"):
		return "Strikes with the %s." % w
	return "Attacks with the %s." % w


## (Kept for the record: a clip's own name, never shown to the player.) "CharacterArmature|Attack_Cut_1H" -> "Attack cut 1H"
static func _clip_words(clip: String) -> String:
	var short := clip.get_slice("|", clip.get_slice_count("|") - 1).replace("_", " ").strip_edges()
	return short.substr(0, 1).to_upper() + short.substr(1).to_lower().replace(" 1h", " 1H").replace(" 2h", " 2H") if short != "" else "?"


# ---------------------------------------------------------------- what the attack is (as the table works it out)

## The roles of an attack with what a parts recipe holds: its right-hand item, else its left, read back to the
## rules item it shows (MiniEquip.ITEM_PART) and given to the table's attack_roles(); empty hands are Unarmed.
static func roles_for_parts(recipe: Dictionary) -> Array:
	return load("res://ui/table/table.gd").attack_roles("light", weapon_for_parts(recipe))


static func weapon_for_parts(recipe: Dictionary) -> Dictionary:
	var parts: Dictionary = recipe.get("parts", {})
	for slot in ["hand_r", "hand_l"]:
		var short := str(parts.get(slot, "")).trim_prefix("hand/")
		if short == "" or short in ["shield", "tower_shield", "buckler", "torch", "lantern", "flask"]:
			continue
		var w := weapon_for_item(_item_for_part(short))
		if not w.is_empty():
			return w
	return {"name": "Unarmed", "ranged": false}


static var _rules: RulesData


static func _rd() -> RulesData:
	if _rules == null:
		_rules = RulesData.open()
	return _rules


## Hand parts that stand for a general weapon rather than one named item (MiniEquip's list goes item -> part).
const PART_ITEM := {"sword": "longsword--one-handed-two-handed-", "dagger": "small-weapons--one-handed-", "spear": "polearm--two-handed-",
	"hammer": "bludgeoning-weapon--two-handed-", "staff": "staff--two-handed-", "musket": "musket--two-handed-", "pistol": "pistol--one-handed-",
	"wand": "wand--one-handed-", "katana": "katana--one-handed-", "pickaxe": "pickaxe--two-handed-"}


## The rules item a hand part stands for: the general weapon it shows, else the first item in MiniEquip's list.
static func _item_for_part(short: String) -> String:
	if PART_ITEM.has(short):
		return str(PART_ITEM[short])
	var map: Dictionary = preload("res://ui/mini_workshop/mini_equip.gd").ITEM_PART
	var named := ""
	for id in map:
		if str(map[id]) == short:
			if str(id).contains("--"):
				return str(id)          # a general weapon ("axe--one-handed-"), not a named one
			if named == "":
				named = str(id)
	return named


## The weapon as the rules see it (name, ranged, group), or {} for an item that is not a weapon.
static func weapon_for_item(item_id: String, rd: RulesData = null) -> Dictionary:
	if item_id == "":
		return {}
	if rd == null:
		rd = _rd()
	var it := rd.find("items", "itemId", item_id)
	if it.is_empty() or not Combat.is_weapon(it):
		return {}
	var w := Combat.weapon_info(it)
	w["group"] = Proficiency.needed_for_item(rd, it)
	w["item_id"] = item_id
	return w


## A character's attack: the first of its weapons, as the table's attack picks it (Combat.weapons_for).
static func weapon_for_character(ch: Character, rd: RulesData) -> Dictionary:
	var ws := Combat.weapons_for(ch, rd)
	return ws[0] if not ws.is_empty() else {"name": "Unarmed", "ranged": false}
