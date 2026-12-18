extends SceneTree
var passed := 0
var failed := 0
const WAND := "wand--one-handed-"
func check(ok: bool, label: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("PASS " if ok else "FAIL ", label)

func box(node: Node, label: String) -> CheckBox:
	for c in node.find_children("*", "CheckBox", true, false):
		if c.text == label: return c
	return null

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var a := OS.get_cmdline_user_args()
	if a.is_empty():
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(a[0])
	var dest := a[0].path_join("wand-regression.json")
	var creator = load("res://ui/creator/creator.tscn").instantiate()
	root.add_child(creator)
	await process_frame
	var b: CharacterBuilder = creator.b
	b.name = "Wand regression"
	b.set_race("human")
	b.items = {WAND:2, "small-weapons--one-handed-":1}
	b.manual_profs = ["Wand", "Small weapons"]
	b.equipped = {"main":"small-weapons--one-handed-","off":WAND,"armor":"","shield":""}
	creator._show_step(6)
	await process_frame
	var fire := box(creator.content,"Fire")
	check(fire != null and box(creator.content,"Arcane").disabled, "Unconfigured wand has one required Arcane built-in")
	if fire == null:
		quit(1)
		return
	fire.button_pressed=true
	await process_frame
	box(creator.content,"Arcane").button_pressed=false
	await process_frame
	check(box(creator.content,"Fire").disabled, "Sole configured built-in cannot be removed")
	b.bt_choices.append({"element":"water"})
	b.breakthroughs.append("elemental-affinity")
	creator.file_path = dest
	creator._save()
	check(creator.file_path==dest and FileAccess.file_exists(dest), "Creator saves a configured wand")
	creator.load_file(dest)
	check(creator.b.item_meta[WAND].wand_elements["1"]==["fire"], "Creator reload preserves configured built-in")
	var sheet = load("res://ui/sheet/sheet_pages.gd").sheet_data(creator.b)
	check(sheet.item_texts.any(func(e): return "Built-in elements: fire" in str(e.get("body",""))), "Printed-sheet item detail includes built-in")
	var table = load("res://ui/table/table.tscn").instantiate()
	root.add_child(table)
	await process_frame
	var tok: Dictionary = table.add_character_file(dest)
	var tid := int(tok.id)
	var ch: Character = table.characters[tid]
	var c: Combat = table.cmb()
	var w: Dictionary = c.profile(tok).weapons[1]
	check(w.item_id==WAND and w.built_in==["fire"] and w.range==60, "Off-hand wand keeps range and fire after table import")
	check(c.wand_choices(tok,w)==["fire","water"], "Wand offers only fitted elements and character mastery")
	tok.ap=3
	tok.mana=6
	var keep_rp: int=tok.get("rp",0)
	table.weapon_choice[tid]=1
	table._weapon_cards(tok,c.profile(tok))
	var picker: OptionButton
	for node in table.info_box.find_children("*","OptionButton",true,false):
		if node.item_count==2 and node.get_item_text(0)=="Fire":
			picker=node
	check(picker!=null,"Actual table wand card exposes element selector")
	if picker==null:
		quit(1)
		return
	picker.select(1)
	picker.item_selected.emit(1)
	check(tok.ap==3 and tok.mana==6 and tok.get("rp",0)==keep_rp, "Selecting Water consumes no resources")
	for k in ["light","heavy","precise"]:
		check(c.roll_attack(tok,k,w).dtype=="water","Selected mastery reaches "+k+" roll")
	check(c.roll_attack(tok,"thrown_light",w).dtype=="physical","Throwing the wand does not fire Magic Blast")
	var sword: Dictionary = c.profile(tok).weapons[0]
	check(c.roll_attack(tok,"light",sword).dtype=="physical","Switching weapon does not leak wand element")
	check(c.roll_attack(tok,"light",w,{"dtype":"holy"}).dtype=="holy","Explicit ability damage overrides wand choice")
	var spell := Abilities.card(table.rd.find("abilities","trueAbilityId","magic-blast"))
	check(Abilities.new(c).weapon_for(tok,spell,w).get("wand_key","")=="" and c.roll_attack(tok,"light",{},{"dtype":"arcane"}).dtype=="arcane","Magic Blast spell keeps its own weapon and element choice")
	var untyped := Abilities.card(table.rd.find("abilities","trueAbilityId","aimed-shot"))
	var weapon_ability := Abilities.new(c)
	var aw := weapon_ability.weapon_for(tok, untyped, w)
	check(aw.get("wand_key","") == w.wand_key and c.roll_attack(tok,"heavy",aw,weapon_ability.attack_mods(tok,untyped,w)).dtype=="water","Aimed Shot inherits the selected wand element")
	check(c.roll_attack(tok,"opp_light",w).dtype=="physical","A non-firing opportunity swing does not fire a wand")
	tok.wand_firing = ["bad"]
	check(c.roll_attack(tok,"light",w).dtype=="fire", "Malformed saved firing choices fall back safely")
	picker.item_selected.emit(1)
	check(tok.wand_firing is Dictionary and tok.wand_firing.get(w.wand_key,"")=="water","Host can repair malformed firing choices through the card")
	var role_stub = load("res://ui/table/table_net.gd").new(table)
	role_stub.role = "join"
	table.net = role_stub  # set the UI role without attaching the node or opening any connection
	table._weapon_cards(tok,c.profile(tok))
	var saw_client := false
	for node in table.info_box.find_children("*","OptionButton",true,false):
		if node.disabled and node.item_count==2 and node.get_item_text(0)=="Fire":
			node.item_selected.emit(0)
			saw_client = true
	var client_caption: bool = table.info_box.find_children("*","RichTextLabel",true,false).any(func(node): return "host sets element" in node.text)
	check(saw_client and client_caption and tok.wand_firing[w.wand_key]=="water","A remote-role card explains host ownership and rejects local element changes")
	table.net = null
	role_stub.free()
	var tab_file: String = a[0].path_join("wand-play.table.json")
	table.save_table(tab_file)
	table.load_table(tab_file)
	tok = table.state.token(tid)
	c=table.cmb()
	w=c.profile(tok).weapons[1]
	check(c.roll_attack(tok,"light",w).dtype=="water","Saving and reopening the table restores firing choice")
	tok.conditions={"mastery_frost":{"value":1}}
	check(c.wand_choices(tok,w).has("frost"),"Temporary mastery is offered")
	tok.wand_firing[w.wand_key]="frost"
	tok.conditions={}
	check(c.roll_attack(tok,"light",w).dtype=="fire","Expired mastery falls back to built-in")
	b=creator.b
	b.equipped={"main":WAND,"off":WAND,"armor":"","shield":""}
	b.item_meta[WAND].wand_elements["2"]=["dark","wind"]
	var both := Combat.weapons_for(b.build(),table.rd)
	check(both.size()==2 and both[0].built_in==["fire"] and both[1].built_in==["dark","wind"] and both[0].wand_key!=both[1].wand_key,"Identical held item IDs retain distinct copy profiles")
	b.item_meta[WAND].wand_slots={"main":2,"off":1}
	both=Combat.weapons_for(b.build(),table.rd)
	check(both[0].built_in==["dark","wind"] and both[1].built_in==["fire"],"Exchanging equipped copies preserves signatures")
	b.item_meta[WAND].wand_slots = ["invalid"]
	both=Combat.weapons_for(b.build(),table.rd)
	check(both[0].built_in==["fire"] and both[1].built_in==["dark","wind"],"Malformed saved slot mapping falls back to distinct copies")
	b.item_meta[WAND].wand_slots = {"main":{"invalid":true}, "off":null}
	both=Combat.weapons_for(b.build(),table.rd)
	check(both[0].wand_key != both[1].wand_key, "Malformed slot values use available copy numbers")
	b.equipped={}
	var legacy:=Combat.weapons_for(b.build(),table.rd)
	check(legacy.filter(func(x):return x.get("item_id","")==WAND).size()==2,"Carried-gear mode retains distinct configured copies")
	b.item_meta={}
	var plain:=Combat.weapons_for(b.build(),table.rd)
	check(plain.filter(func(x):return x.get("item_id","")==WAND)[0].built_in==["arcane"],"Old saves without wand metadata preserve Arcane default")
	var improvised := w.duplicate()
	improvised.improvised=true
	check(c.wand_choices(tok,improvised).is_empty() and c.roll_attack(tok,"light",improvised).dtype=="physical","An improvised wand has no group property")
	var attached:=w.duplicate()
	attached.artifice_damage_override=true
	attached.dtype="lightning"
	check(c.wand_choices(tok,attached).is_empty() and c.roll_attack(tok,"light",attached).dtype=="lightning","Powered artifice damage keeps precedence")
	print("WAND REGRESSION: %d passed, %d failed" % [passed,failed])
	quit(1 if failed else 0)
