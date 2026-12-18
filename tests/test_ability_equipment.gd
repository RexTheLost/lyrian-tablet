extends SceneTree
## Checks official ability entries against real item IDs, through eligibility, payment and targeting.
var rd := RulesData.open()
var state := TableState.new()
var chars := {}
var combat := Combat.new(state, Dice.new(), rd, chars)
var abilities := Abilities.new(combat)
var t: Dictionary
var passed := 0
var failed := 0
const SWORD := "light-sword--one-handed-"
const HEAVY := "heavy-blade--two-handed-"
const PISTOL := "pistol--one-handed-"
const BOW := "bow--two-handed-"
const CROSSBOW := "crossbow--one-handed-"
const MUSKET := "musket--two-handed-"
const SNIPER := "sniper-rifle--two-handed-"

func expect(value: bool, label: String) -> void:
	if value:
		passed += 1
	else:
		failed += 1
		print("FAIL ", label)

func card(id: String) -> Dictionary:
	return Abilities.card(rd.find("abilities", "trueAbilityId", id))

func gear(main := "", off := "", shield := "", armor := "") -> void:
	var ch := Character.new()
	ch.name = "Equipment test"
	ch.items = {SWORD: 1, HEAVY: 1, PISTOL: 1, BOW: 1, CROSSBOW: 1, MUSKET: 1, SNIPER: 1, "shield": 1, "shield--great-": 1, "shielding-potion": 1, "armor--heavy-": 1, "armor--clothing-": 1}
	ch.equipped = {"main": main, "off": off, "shield": shield, "armor": armor}
	chars[t.id] = ch

func allows(id: String) -> bool:
	return abilities.check(t, card(id)).ok

func _initialize() -> void:
	t = state.add_token({"name": "Tester", "cell": [2, 2], "side": "party", "kind": "pc", "mana": 99, "rp": 3, "ap": 10})
	gear(SWORD)
	for id in ["armor-up", "spiked-armor", "share-armor", "secret-art--shield-wall", "full-power-swing", "mighty-leap", "pinning-shot", "point-blank-shot", "penetrating-shot", "burst-fire"]:
		var ck := abilities.check(t, card(id))
		expect(not ck.ok and ck.why != "", "%s is unavailable without its required equipment" % id)
	var old_mana := int(t.mana)
	expect(abilities.pay(t, card("pinning-shot")).is_empty() and t.mana == old_mana, "an ineligible ability spends no mana")
	gear(SWORD, "", "shield--great-")
	expect(allows("armor-up") and allows("spiked-armor") and allows("secret-art--shield-wall"), "greatshield supplies shield conditions")
	expect(not allows("share-armor"), "a shield alone does not supply worn armor")
	gear(SWORD, "", "", "armor--heavy-")
	expect(allows("share-armor") and allows("armor-up") and not allows("secret-art--shield-wall"), "real worn armor satisfies armor, not shield")
	gear("", "", "shielding-potion", "armor--clothing-")
	expect(not allows("armor-up"), "clothing and a potion are not armor or a shield")
	gear(HEAVY)
	expect(allows("full-power-swing") and allows("mighty-leap") and allows("sweeping-stance"), "a two-handed melee weapon unlocks its named abilities")
	gear(BOW)
	expect(allows("pinning-shot") and not allows("mighty-leap") and not allows("burst-fire"), "a bow qualifies for Pinning Shot but not the melee or burst requirements")
	gear(MUSKET)
	expect(allows("burst-fire") and not allows("point-blank-shot"), "musket qualifies for Burst Fire but not a pistol-only shot")
	gear(SNIPER)
	expect(allows("penetrating-shot") and not allows("pinning-shot"), "sniper rifle qualifies only for its own shot")
	gear(SWORD, CROSSBOW)
	var sword: Dictionary = Combat.weapons_for(chars[t.id], rd)[0]
	var picked := abilities.weapon_for(t, card("pinning-shot"), sword)
	expect(allows("pinning-shot") and picked.get("group") == "Crossbow", "an eligible off-hand crossbow actually fires when a sword is selected")
	expect(abilities.range_for(t, card("penetrating-shot"), sword) <= 5, "an unavailable gun does not lend a sniper range")
	gear(SWORD, PISTOL)
	expect(allows("point-blank-shot") and allows("pistol-whip") and abilities.weapon_for(t, card("burst-fire"), sword).get("group") == "Pistol", "pistol-only and three-group abilities recognize the off hand")
	gear(PISTOL, CROSSBOW)
	var carried := Combat.weapons_for(chars[t.id], rd)
	expect(abilities.weapon_for(t, card("burst-fire"), carried[1]) == carried[1], "two qualifying weapons preserve the selected one")
	gear()
	var unrelated := abilities.check(t, card("armor-up"))
	var ordinary := card("pinning-shot").duplicate()
	ordinary.id = "unmapped-fixture"
	expect(abilities.check(t, ordinary).ok and not unrelated.ok, "unmapped abilities keep their original eligibility")
	var monster := state.add_token({"name": "Monster", "kind": "monster", "side": "enemy", "cell": [6, 2], "mana": 99, "rp": 3})
	expect(abilities.check(monster, card("pinning-shot")).ok, "a monster stat block has no player-equipment requirement")
	gear(SWORD, PISTOL)
	expect(abilities.valid_target(t, monster, card("burst-fire"), sword).ok and abilities.attack_mods(t, card("burst-fire"), sword).ranged, "targeting a foe 20 ft away and preparing the shot both use the off-hand pistol")
	gear()
	chars[t.id].equipped = {}
	expect(allows("pinning-shot") and allows("armor-up"), "legacy sheets without slots keep their prior ability behavior")
	expect(abilities.weapon_for(t, card("pinning-shot"), sword) == sword, "legacy ability calls preserve the supplied weapon")
	state.combat = {"active": true, "phase": "turns", "order": [int(t.id), int(monster.id)], "turn": 0, "round": 1}
	var twin := "twinblade--two-handed-"
	gear(twin)
	chars[t.id].items[twin] = 1
	chars[t.id].proficiencies = ["Twinblade"]
	var twin_weapon: Dictionary = combat.profile(t).weapons[0]
	expect(combat.dual_wield_index(t, twin_weapon, "light") == 0, "Twin Strike uses the equipped twinblade for the free second Light")
	expect(combat.dual_wield_index(t, twin_weapon, "heavy") == -1, "Twin Strike does not trigger on Heavy")
	t.dual_used = true
	expect(combat.dual_wield_index(t, twin_weapon, "light") == -1, "Twin Strike shares the once-per-turn dual wield limit")
	t.erase("dual_used")
	state.combat.turn = 1
	expect(combat.dual_wield_index(t, twin_weapon, "light") == -1, "Twin Strike cannot trigger on the opponent's turn")
	state.combat.turn = 0
	var equipped: Dictionary = chars[t.id].equipped
	chars[t.id].equipped = {}
	expect(combat.dual_wield_index(t, twin_weapon, "light") == -1, "legacy carried inventory does not implicitly enable Twin Strike")
	chars[t.id].equipped = equipped
	chars[t.id].proficiencies = ["Shields"]
	expect(combat.dual_wield_index(t, combat.profile(t).weapons[0], "light") == -1, "an improvised twinblade loses its weapon-group property")
	gear(HEAVY)
	expect(combat.dual_wield_index(t, combat.profile(t).weapons[0], "light") == -1, "other two-handed weapons still lack Twin Strike")
	print("ABILITY EQUIPMENT: ", passed, " passed, ", failed, " failed.")
	quit(1 if failed else 0)
