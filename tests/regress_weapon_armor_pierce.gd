extends SceneTree
## Exercise the actual preview and resolution paths against the two printed Armor Pierce traits.

const MUSKET := "musket--two-handed-"
const SMALL_CROSSBOW := "crossbow--one-handed-"
const LARGE_CROSSBOW := "crossbow--two-handed-"

var passed := 0
var failed := 0

func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", label)

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var rd := RulesData.open()
	var ch := Character.from_dict(JSON.parse_string(FileAccess.get_file_as_string("res://saves/characters/preview-gadgeteer.json")))
	var state := TableState.new()
	state.map = BattleMap.new(40, 10)
	var att := state.add_token({"name": ch.name, "side": "party", "hp": 60, "cell": [1, 1]})
	var dst := state.add_token({"name": "Armored target", "side": "enemy", "hp": 100, "cell": [7, 1],
		"custom": {"evasion": "6 / 20", "guard": "4 / 8", "rp": "2"}})
	var c := Combat.new(state, Dice.new(23), rd, {int(att.id): ch})
	var musket: Dictionary = c.profile(att).weapons[0]
	check(musket.item_id == MUSKET and musket.range == 120 and not musket.get("improvised", false), "sample equips a proficient 120-ft Musket")
	var shot := c.roll_attack(att, "light", musket, {"expr": "12"})
	c.set_attack_d20(shot, 18)
	var before := dst.duplicate(true)
	var pv := c.preview(att, dst, shot, "none", "none")
	check(pv.guard == 3 and pv.damage == 9 and pv.raw == 12, "Musket ignores exactly one point")
	check(dst == before and c.guard_of(dst) == 4, "preview leaves the defender's Guard alone")
	var result := c.resolve(att, dst, shot, "none", "none")
	check(result.damage == pv.damage and dst.hp == 91 and c.guard_of(dst) == 4, "resolve matches preview without applying the trait twice")
	check("weapon ignores 1 Guard" in "\n".join(result.lines), "shared log identifies the ignored Guard")
	check(c.preview(att, dst, shot, "block", "none").damage == 5, "Block uses its increased Guard less one")
	check(c.preview(att, dst, shot, "block", "high", {"guard_bonus": 2}).damage == 2, "reaction and cover Guard enter the same calculation")
	var dodge := c.preview(att, dst, shot, "dodge", "none")
	check(dodge.hit and dodge.damage == 9 and dodge.evasion == 20, "successful hit against Dodge uses lowered Guard and unchanged Evasion")
	c.set_attack_d20(shot, 2)
	var miss := c.preview(att, dst, shot, "dodge", "none")
	check(not miss.hit and miss.damage == 0, "Guard reduction cannot turn a dodge into a hit")
	c.set_attack_d20(shot, 18)
	var precise := c.roll_attack(att, "precise", musket, {"expr": "12", "sure_hit": true})
	check(c.preview(att, dst, precise, "block", "none").damage == 12 - maxi(0, 7 - int(precise.pinpoint)), "Precise Pinpoint stacks with the weapon's one point")
	shot.half_pierce = true
	check(c.preview(att, dst, shot, "none", "none").damage == 12 and c.preview(att, dst, shot, "dodge", "none").damage == 9, "Half Pierce distinguishes accepting the hit from Dodge")
	shot.full_pierce = true
	check(c.preview(att, dst, shot, "block", "none").damage == 12, "Full Pierce cannot add damage past raw")
	shot.half_pierce = false
	shot.full_pierce = false
	c.set_attack_d20(shot, 20)
	check(c.preview(att, dst, shot, "none", "none").damage == 12 and c.preview(att, dst, shot, "block", "none").damage == 5, "natural 20 and its Block counter keep their own rules")
	c.set_attack_d20(shot, 18)
	dst.custom.guard = "0 / 0"
	check(c.preview(att, dst, shot, "none", "none").guard == 0 and c.preview(att, dst, shot, "none", "none").damage == 12, "Guard zero cannot become bonus damage")
	dst.custom.guard = "30 / 30"
	check(c.preview(att, dst, shot, "none", "none").damage == 1 and c.preview(att, dst, shot, "block", "none").damage == 0, "ordinary hit and Block retain their different damage floors")
	dst.custom.guard = "4 / 8"
	check(c.preview(att, dst, shot, "none", "none", {"shield": 9}).damage == 0, "post-Guard Shield absorbs remaining damage")
	dst.conditions = {"barrier": {"value": 15}}
	var barrier := c.preview(att, dst, shot, "none", "none")
	check(barrier.damage == 0 and barrier.absorbed == 12, "Armor Pierce does not pierce a Guard-zero barrier")
	shot.dtype = "fire"
	dst.conditions = {"fire_type": {"value": 1}}
	check(c.preview(att, dst, shot, "none", "none").damage == 4, "fire resistance halves nine after Guard and rounds down")
	dst.conditions = {"dr_fire": {"value": 100}}
	check(c.preview(att, dst, shot, "none", "none").damage == 0, "Immunity Elixir's flat damage reduction still stops the hit")
	dst.conditions = {}
	shot.dtype = "physical"
	dst.monster = "armor-pierce-immunity-fixture"
	c._monster_types[dst.monster] = {"mods": DamageTypes.mods_from_text("Immune to physical damage."), "dr": {}, "pierce": []}
	check(c.preview(att, dst, shot, "none", "none").damage == 0, "a zero physical damage multiplier still prevents all damage")
	dst.erase("monster")
	dst.conditions = {"sunder": {"value": 3}}
	check(c.preview(att, dst, shot, "none", "none").damage == 12 and c.guard_of(dst) == 1, "Sunder and the weapon's attack-local point combine once")
	dst.conditions = {}
	var tmp := shot.duplicate(true)
	tmp.erase("armor_pierce")
	check(c.preview(att, dst, tmp, "none", "none").damage == 8, "an older roll with no weapon property uses normal Guard")
	for kind in ["thrown_light", "thrown_heavy", "rock", "opp_light"]:
		var other := c.roll_attack(att, kind, musket)
		check(c.preview(att, dst, other, "none", "none").guard == 4, "%s receives no ranged weapon group benefit" % kind)
	var no_weapon := c.roll_attack(att, "heavy", {"name": "", "ranged": false}, {"expr": "12", "dtype": "fire"})
	check(c.preview(att, dst, no_weapon, "none", "none").guard == 4, "a weaponless ability does not borrow the equipped Musket")
	dst.cell = [25, 1]
	check(c.attack_check(att, dst, "light", musket).ok and c.preview(att, dst, shot, "none", "none").guard == 3, "Musket pierces at 120 ft inclusive")
	dst.cell = [26, 1]
	check(not c.attack_check(att, dst, "light", musket).ok, "base Musket cannot normally shoot 125 ft")
	ch.proficiencies = ["Bow"]
	var untrained: Dictionary = c.profile(att).weapons[0]
	dst.cell = [2, 1]
	check(untrained.improvised and c.preview(att, dst, c.roll_attack(att, "light", untrained), "none", "none").guard == 4, "improvised Musket loses the group bonus")
	ch.proficiencies = ["Crossbow"]
	for entry in [[SMALL_CROSSBOW, 1], [LARGE_CROSSBOW, 2]]:
		ch.items = {entry[0]: 1}
		ch.equipped = {"main": entry[0]}
		var bow: Dictionary = c.profile(att).weapons[0]
		var bolt := c.roll_attack(att, "heavy", bow, {"expr": "12", "sure_hit": true})
		dst.cell = [7, 1]
		check(c.preview(att, dst, bolt, "block", "none").guard == 8 - int(entry[1]), "%s applies its own benefit at 30 ft" % entry[0])
		dst.cell = [8, 1]
		check(c.attack_check(att, dst, "heavy", bow).ok and c.preview(att, dst, bolt, "none", "none").guard == 4, "%s still shoots at 35 ft without the close-range benefit" % entry[0])
		if entry[0] == LARGE_CROSSBOW:
			var interceptor := state.add_token({"name": "Interceptor", "side": "enemy", "hp": 30, "cell": [7, 1], "custom": {"guard": "1 / 2"}})
			var hp_before := int(dst.hp)
			var redirected := c.resolve(att, dst, bolt, "none", "none", {"redirect_to": interceptor.id})
			check(redirected.guard == 0 and redirected.guard_ignored_by_weapon == 1 and interceptor.hp == 18 and dst.hp == hp_before,
				"redirect from 35 to 30 ft checks the interceptor's position and clamps two points at zero Guard")
	await check_table_attack()
	print("Weapon Armor Pierce: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)

func check_table_attack() -> void:
	var table = load("res://ui/table/table.tscn").instantiate()
	root.add_child(table)
	await process_frame
	table.load_table("res://saves/tables/combat-preview.json")
	table.auto_party = true
	var pc: Dictionary = table.state.tokens.filter(func(t): return t.name == "Preview Gadgeteer")[0]
	var foe: Dictionary = table.state.tokens.filter(func(t): return t.name == "Practice Target")[0]
	# Set only the in-memory encounter to a determinate, unreacted shot.
	table.state.combat.turn = table.state.combat.order.find(int(pc.id))
	foe.rp = 0
	foe.custom.guard = "4 / 8"
	var hp_before := int(foe.hp)
	var ap_before := int(pc.ap)
	await table.attack(pc, foe, "light", {"expr": "12", "sure_hit": true})
	check(pc.ap == ap_before - 1 and foe.hp == hp_before - 9, "real table attack spends one AP and deals nine through four Guard")
	check("weapon ignores 1 Guard" in "\n".join(table.state.roll_log), "real table writes the Armor Pierce result to the GM log")
	table.queue_free()
	await process_frame
