class_name GmTools
extends Node
## The GM window on the table (step 7): encounter builder over the bestiary, a "make an enemy"
## generator from the rulebook tables, skill-encounter events, group checks, awards (EXP / IP /
## Clim / items written into the character sheets) and fog of war / player view.
## Opened with the "GM tools" button in the top bar. Lives beside table.gd; `tb` is the table.

const TABS := ["Encounter", "Make enemy", "Events", "Checks", "Awards", "Rest", "Shop", "Map"]

var tb: Node3D
var panel: PanelContainer
var body: VBoxContainer
var tab := "Encounter"
var rested_recently: bool:
	get: return tb.state.rested_recently
	set(value): tb.state.rested_recently = value
var scroll: ScrollContainer
# encounter builder
var q := ""
var f_danger := ""
var f_rank := ""
var plan := {}          # monsterId -> count
var place_side := "enemy"
# make enemy
var me := {"name": "Bandit", "rank": "grunt", "hp": 2, "style": "Balanced", "kind": "Humanoid", "count": 1}
# events form
var ev_form := {"name": "Cave Collapse", "hp": 5, "hazard": 3, "dc": 15, "initiative": 0,
	"on_turn": "", "fail": "", "crit_fail": "Reduce the Hazard Counter by 1.", "description": "", "auto_hazard": true}
# checks / awards
var chk_skill := "Perception"
var chk_far := false          # what they look for is more than 60 ft away (a sniper scope helps)
var chk_dc := 15
var picked := {}        # token id -> bool (checks and awards)
var aw := {"exp": 100, "ip": 0, "clim": 0}
var aw_items := {}      # itemId -> qty
var aw_q := ""


func _init(table: Node3D) -> void:
	tb = table


func is_open() -> bool:
	return panel != null and panel.visible


func toggle() -> void:
	if panel == null:
		_build()
	panel.visible = not panel.visible
	tb._sync_tools()
	if panel.visible:
		refresh()
		var first: Control = tb._first_focusable(body)
		if first and tb.pad_active:
			first.grab_focus()


func _build() -> void:
	var root: Control = tb.ui.get_child(0)
	panel = tb._panel(root)
	panel.anchor_bottom = 1
	if tb.touch_ui():
		# phone: the whole space left of the side panel (Close or Panels gives the map back)
		panel.anchor_right = 1
		panel.offset_left = tb.drawer_left()
		panel.offset_top = 52
		panel.offset_right = -6      # phone: the full width (the token panel hides behind)
		panel.offset_bottom = -6
	else:
		panel.offset_left = tb.drawer_left()      # beside the toolbar, where the drawers open
		panel.offset_top = 52
		panel.offset_right = tb.drawer_left() + 620
		panel.offset_bottom = -6
	var v := VBoxContainer.new()
	panel.add_child(v)
	var top := HBoxContainer.new()
	v.add_child(top)
	var h: Label = tb._heading("GM tools")
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(h)
	top.add_child(tb._button("Close", toggle))
	var tabs := HFlowContainer.new()
	v.add_child(tabs)
	for t in TABS:
		var b: Button = tb._button(t, func(): tab = t; refresh())
		b.set_meta("tab", t)
		tabs.add_child(b)
	panel.set_meta("tabs", tabs)
	scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	v.add_child(scroll)
	body = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 6)
	scroll.add_child(body)
	panel.visible = false


func refresh() -> void:
	if panel == null or not panel.visible:
		return
	for b in (panel.get_meta("tabs") as Control).get_children():
		(b as Button).button_pressed = false
		b.toggle_mode = true
		b.set_pressed_no_signal(b.get_meta("tab") == tab)      # the open tab is gold
	for c in body.get_children():
		c.queue_free()
	match tab:
		"Encounter":
			_encounter_tab()
		"Make enemy":
			_make_enemy_tab()
		"Events":
			_events_tab()
		"Checks":
			_checks_tab()
		"Awards":
			_awards_tab()
		"Rest":
			_rest_tab()
		"Shop":
			_shop_tab()
		"Map":
			_map_tab()


func _t(bb: String) -> RichTextLabel:
	var r: RichTextLabel = tb._rich(bb)
	body.add_child(r)
	return r


func _dim(s: String) -> String:
	return "[color=#7a6446]%s[/color]" % s


func _party() -> Array:
	return tb.state.tokens.filter(func(t): return t.side == "party" and t.get("kind", "") == "pc" and not bool(t.get("dead", false)))


func _party_info() -> Array:
	var out := []
	for t in _party():
		var ch: Character = tb.characters.get(int(t.id))
		out.append({"sc": ch.spirit_core if ch else 800, "name": t.name})
	return out


func _spin(lo: int, hi: int, val: int, prefix: String, cb: Callable) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.value = val
	s.prefix = prefix
	s.value_changed.connect(cb)
	return s


func _option(items: Array, current: String, cb: Callable) -> OptionButton:
	var o := OptionButton.new()
	for it in items:
		o.add_item(str(it))
		if str(it) == current:
			o.select(o.item_count - 1)
	o.item_selected.connect(func(i): cb.call(str(items[i])))
	return o


func _line(text: String, placeholder: String, cb: Callable) -> LineEdit:
	var l := LineEdit.new()
	l.text = text
	l.placeholder_text = placeholder
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.text_changed.connect(cb)
	return l


func _row() -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 6)
	body.add_child(r)
	return r


# ================================================================ encounter builder

func _encounter_tab() -> void:
	var info := _party_info()
	var on_map := []
	for t in tb.state.tokens:
		if t.side == "enemy" and not bool(t.get("dead", false)):
			on_map.append({"rank": tb.cmb().profile(t).rank, "count": 1})
	var r := Encounter.rate(info, on_map)
	_t("Party: [b]%d[/b] character%s, average Spirit Core [b]%d[/b] → danger level [b]%s[/b]." % [r.party, "" if r.party == 1 else "s", r.avg_sc, r.danger])
	_t(_dim("Rulebook: 1 player = 1 heroic = 4 grunts; a boss = 4 players. Danger F 800-2000 SC, E 2000-3000, D 3000-4000, C 4000-5000."))
	_t("On the map now: enemies worth [b]%.2f[/b] players → [b]%s[/b]." % [r.weight, r.label])
	var fr := _row()
	var search := _line(q, "Search the bestiary…", func(s): q = s; _refresh_list())
	fr.add_child(search)
	fr.add_child(_option(["Any danger", "F", "E", "D", "C", "B", "EX"], f_danger if f_danger != "" else "Any danger", func(s): f_danger = "" if s == "Any danger" else s; refresh()))
	fr.add_child(_option(["Any rank", "grunt", "heroic", "boss"], f_rank if f_rank != "" else "Any rank", func(s): f_rank = "" if s == "Any rank" else s; refresh()))
	var list := VBoxContainer.new()
	list.name = "List"
	body.add_child(list)
	_fill_list(list)
	# the plan
	if not plan.is_empty():
		body.add_child(tb._heading("Planned encounter"))
		var ens := []
		for id in plan:
			var m: Dictionary = tb.rd.find("monsters", "monsterId", id)
			ens.append({"rank": Encounter.rank_of(m), "count": int(plan[id])})
			var pr := _row()
			var l: RichTextLabel = tb._rich("%d× [b]%s[/b] %s" % [int(plan[id]), m.name, _dim("(%s, %s)" % [Encounter.rank_of(m), m.dangerLevel])])
			pr.add_child(l)
			pr.add_child(tb._button(" − ", func(): _plan_add(id, -1)))
			pr.add_child(tb._button(" + ", func(): _plan_add(id, 1)))
		var pr2 := Encounter.rate(info, ens)
		_t("Plan: worth [b]%.2f[/b] players against %d → [b]%s[/b]." % [pr2.weight, pr2.party, pr2.label])
		var br := _row()
		br.add_child(_option(["enemy", "neutral", "party"], place_side, func(s): place_side = s))
		br.add_child(tb._button("Place on the map", _place_plan))
		br.add_child(tb._button("Clear plan", func(): plan.clear(); refresh()))


func _refresh_list() -> void:
	var list := body.get_node_or_null("List")
	if list:
		for c in list.get_children():
			c.queue_free()
		_fill_list(list)


func _fill_list(list: VBoxContainer) -> void:
	var n := 0
	for m in tb.rd.get_list("monsters"):
		if q != "" and not q.to_lower() in (str(m.name) + " " + str(m.type)).to_lower():
			continue
		if f_danger != "" and Encounter.danger_letter(m) != f_danger:
			continue
		if f_rank != "" and Encounter.rank_of(m) != f_rank:
			continue
		n += 1
		if n > 40:
			list.add_child(tb._rich(_dim("…more: narrow the search.")))
			break
		var row := HBoxContainer.new()
		list.add_child(row)
		var l: RichTextLabel = tb._rich("[b]%s[/b] %s" % [m.name, _dim("%s · %s · %s HP" % [m.type, m.dangerLevel, m.hp])])
		row.add_child(l)
		var id: String = m.monsterId
		row.add_child(tb._button("Info", _monster_card.bind(m)))
		row.add_child(tb._button("+ Plan", func(): _plan_add(id, 1)))


func _plan_add(id: String, d: int) -> void:
	plan[id] = int(plan.get(id, 0)) + d
	if int(plan[id]) <= 0:
		plan.erase(id)
	refresh()


func _place_plan() -> void:
	for id in plan:
		for i in int(plan[id]):
			tb.add_monster(id, place_side)
	tb._log("[b]GM[/b] places the planned encounter.")
	plan.clear()
	refresh()


func _monster_card(m: Dictionary) -> void:
	var v: VBoxContainer = tb._open_modal(str(m.name))
	var lines := ["%s · danger %s · %s HP · %s mana · AP %s · RP %s · Speed %s" % [m.type, m.dangerLevel, m.hp, m.mana, m.ap, m.rp, m.movementSpeed],
		"Power %s  Focus %s  Agility %s  Toughness %s   Evasion / Dodge %s   Guard / Block %s   Initiative %s" % [m.power, m.focus, m.agility, m.toughness, m.evasion, m.guard, m.initiative],
		"Light: %s   Heavy: %s" % [m.lightAttack, m.heavyAttack]]
	for pair in [["activeActions", "action"], ["abilities", "ability"]]:
		var lst: Dictionary = tb.rd.by_index(str(m.get(pair[0], "")))
		for i in range(1, 7):
			var ref := str(lst.get("%s%d" % [pair[1], i], ""))
			if ref != "":
				var cd := Abilities.card(tb.rd.by_index(ref))
				lines.append("[b]%s[/b] %s — %s" % [cd.name, _dim(tb._cost_text(cd)), str(cd.text)])
	if str(m.get("strategy_text", "")) != "":
		lines.append(_dim("Strategy: " + str(m.strategy_text)))
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(620, 380)
	v.add_child(sc)
	var r: RichTextLabel = tb._rich("\n".join(lines))
	r.custom_minimum_size.x = 600
	sc.add_child(r)
	var b: Button = tb._button("Close", tb._close_modal)
	v.add_child(b)
	b.grab_focus.call_deferred()


# ================================================================ make an enemy

func _make_enemy_tab() -> void:
	var info := _party_info()
	var r := Encounter.rate(info, [])
	_t(_dim("Built from the rulebook's Making Enemies tables. Main stats: grunt 13, heroic 18, boss 23, +1 per 800 SC of the party above 800 (now %d)." % r.avg_sc))
	var a := _row()
	a.add_child(_line(str(me.name), "Name", func(s): me.name = s))
	a.add_child(_line(str(me.kind), "Kind (Humanoid, Beast…)", func(s): me.kind = s))
	var b := _row()
	b.add_child(_option(["grunt", "heroic", "boss"], str(me.rank), func(s): me.rank = s; refresh()))
	b.add_child(_option(Encounter.LEVELS, Encounter.LEVELS[int(me.hp)], func(s): me.hp = Encounter.LEVELS.find(s); refresh()))
	b.add_child(_option(Encounter.STYLES.keys(), str(me.style), func(s): me.style = s; refresh()))
	var m := Encounter.make_enemy(str(me.name), str(me.rank), int(me.hp), int(r.avg_sc), str(me.style), str(me.kind))
	_t("[b]%s[/b] — %s, %s HP, AP %s, RP %s\nPower %s  Focus %s  Agility %s  Toughness %s   Evasion / Dodge %s   Guard / Block %s\nLight %s   Heavy %s" % [
		m.name, m.type, m.hp, m.ap, m.rp, m.power, m.focus, m.agility, m.toughness, m.evasion, m.guard, m.lightAttack, m.heavyAttack])
	var c := _row()
	c.add_child(_spin(1, 12, int(me.count), "Count ", func(v): me.count = int(v)))
	c.add_child(tb._button("Place on the map", func():
		for i in int(me.count):
			tb.add_custom_enemy(m)
		refresh()))
	c.add_child(tb._button("Save to my bestiary", func():
		var basename := MapEditor.usable_basename(str(m.name).strip_edges().to_lower().replace(" ", "-").validate_filename(), "enemy")
		var path := _my_dir().path_join(basename + ".json")
		if not await tb.confirm_library_save(path):
			return
		DirAccess.make_dir_recursive_absolute(_my_dir())
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f == null:
			tb._log("Could not save %s to the custom bestiary: %s." % [m.name, error_string(FileAccess.get_open_error())])
			return
		f.store_string(JSON.stringify(m, "\t"))
		f.close()
		tb._log("[b]GM[/b] saved %s to the custom bestiary." % m.name)
		refresh()))
	var saved := DirAccess.get_files_at(_my_dir()) if DirAccess.dir_exists_absolute(_my_dir()) else PackedStringArray()
	if not saved.is_empty():
		body.add_child(tb._heading("My bestiary"))
		for fn in saved:
			if not fn.ends_with(".json"):
				continue
			var d = JSON.parse_string(FileAccess.get_file_as_string(_my_dir().path_join(fn)))
			if typeof(d) != TYPE_DICTIONARY:
				continue
			var row := _row()
			row.add_child(tb._rich("[b]%s[/b] %s" % [d.get("name", fn), _dim("%s · %s HP" % [d.get("type", ""), d.get("hp", "?")])]))
			row.add_child(tb._button("Place", func(): tb.add_custom_enemy(d)))


static func _my_dir() -> String:
	if OS.has_feature("template"):
		return preload("res://ui/session.gd").app_dir().path_join("monsters")
	return ProjectSettings.globalize_path("res://saves/monsters")


# ================================================================ skill-encounter events

func _events_tab() -> void:
	var c: Combat = tb.cmb()
	_t(_dim("Events take turns in the initiative order. A Skill Check (or Skill Engage, 2 AP in combat) that meets the DC deals 1 damage; each skill can be used once per character per event. The hazard counter drops at the end of the event's turn; at 0 the event fails."))
	for ev in tb.state.events:
		var state_txt := " [color=#2f6b2a]cleared[/color]" if ev.cleared else (" [color=#9c2a1c]failed[/color]" if ev.failed else "")
		_t("[b]%s[/b]%s — HP %d / %d · hazard %d / %d · DC %d · initiative %d" % [ev.name, state_txt, int(ev.hp), int(ev.max_hp), int(ev.hazard), int(ev.max_hazard), int(ev.dc), int(ev.initiative)])
		for k in ["description", "on_turn", "fail", "crit_fail"]:
			if str(ev.get(k, "")) != "":
				_t(_dim("%s: %s" % [{"description": "Description", "on_turn": "On turn", "fail": "Fail", "crit_fail": "On player crit fail"}[k], ev[k]]))
		var row := _row()
		row.add_child(tb._button("HP −1", func(): _ev_log(c.damage_event(ev, 1))))
		row.add_child(tb._button("HP +1", func(): ev.hp = mini(int(ev.max_hp), int(ev.hp) + 1); ev.cleared = false; refresh()))
		row.add_child(tb._button("Hazard −1", func(): _ev_log(c.change_hazard(ev, -1))))
		row.add_child(tb._button("Hazard +1", func(): ev.hazard = int(ev.hazard) + 1; ev.failed = false; refresh()))
		row.add_child(tb._button("Remove", func():
			tb.state.events.erase(ev)
			if c.active():
				(tb.state.combat.order as Array).erase(c.event_order_id(ev))
			tb._after_combat_change()
			refresh()))
	body.add_child(tb._heading("New event"))
	var a := _row()
	a.add_child(_line(str(ev_form.name), "Name", func(s): ev_form.name = s))
	var b := _row()
	b.add_child(_spin(1, 99, int(ev_form.hp), "HP ", func(v): ev_form.hp = int(v)))
	b.add_child(_spin(1, 99, int(ev_form.hazard), "Hazard ", func(v): ev_form.hazard = int(v)))
	b.add_child(_spin(1, 60, int(ev_form.dc), "DC ", func(v): ev_form.dc = int(v)))
	b.add_child(_spin(0, 99, int(ev_form.initiative), "Init ", func(v): ev_form.initiative = int(v)))
	for k in [["description", "Description"], ["on_turn", "On turn (e.g. a rock falls: Hit 16, 2d8, Full Pierce)"], ["fail", "Fail (hazard reaches 0)"], ["crit_fail", "On player crit fail"]]:
		var r := _row()
		r.add_child(_line(str(ev_form[k[0]]), k[1], func(s): ev_form[k[0]] = s))
	var cb := CheckBox.new()
	cb.text = "Hazard counter drops by 1 at the end of each event turn"
	cb.button_pressed = bool(ev_form.auto_hazard)
	cb.toggled.connect(func(on): ev_form.auto_hazard = on)
	body.add_child(cb)
	var d := _row()
	d.add_child(tb._button("Add event", func():
		var ev := c.add_event(ev_form)
		tb._log("[b]GM[/b] adds the event [b]%s[/b] (HP %d, hazard %d, DC %d)." % [ev.name, int(ev.hp), int(ev.hazard), int(ev.dc)])
		tb._after_combat_change()
		refresh()))
	if not c.active():
		d.add_child(tb._button("Start skill encounter", func():
			tb.start_combat([], -1, "skill")
			refresh()))


func _ev_log(lines: Array) -> void:
	for l in lines:
		tb._log(l)
	tb._after_combat_change()
	refresh()


# ================================================================ group checks

func _pick_list(default_on := true) -> void:
	var row := HFlowContainer.new()
	body.add_child(row)
	for t in _party():
		if not picked.has(int(t.id)):
			picked[int(t.id)] = default_on
		var cb := CheckBox.new()
		cb.text = str(t.name)
		cb.button_pressed = bool(picked[int(t.id)])
		cb.toggled.connect(func(on): picked[int(t.id)] = on)
		row.add_child(cb)
	if _party().is_empty():
		_t(_dim("No player characters on the table."))


func _checks_tab() -> void:
	_t(_dim("Call for a check: every ticked character rolls d20 + skill against your DC."))
	var r := _row()
	r.add_child(_option(RulesConst.SKILLS.keys(), chk_skill, func(s): chk_skill = s))
	r.add_child(_spin(0, 60, chk_dc, "DC ", func(v): chk_dc = int(v)))
	var far := CheckBox.new()
	far.text = "Perception: more than 60 ft away (sniper scope +10)"
	far.button_pressed = chk_far
	far.toggled.connect(func(on): chk_far = on)
	body.add_child(far)
	_pick_list()
	var b := _row()
	b.add_child(tb._button("Roll the check", _group_check))
	b.add_child(tb._button("Roll saves (DC = Potency)", _group_save))


func _group_check() -> void:
	var ok := 0
	var n := 0
	tb._log("[b]GM[/b] calls for %s (DC %d):" % [chk_skill, chk_dc])
	for t in _party():
		if not picked.get(int(t.id), false):
			continue
		n += 1
		var bonus: int = tb.cmb().skill_bonus(t, chk_skill)
		if chk_far and chk_skill == "Perception":
			bonus += int(tb.cmb().scope_of(t).get("perception", 0))
		var d: int = tb.dice.d20()
		var pass_: bool = d + bonus >= chk_dc
		if pass_:
			ok += 1
		tb._log("   %s: d20 [%d] %+d = [b]%d[/b] %s" % [t.name, d, bonus, d + bonus, tb._mark(pass_)])
	tb._log("   %d of %d succeed." % [ok, n])
	if chk_skill == "Stealth":
		for t in _party():
			if picked.get(int(t.id), false) and tb.cmb().has_flag(t, "scout"):
				tb._log("   Scouting Ahead: %s moves ahead; the party's lowest roll is theirs." % t.name)
				break


func _group_save() -> void:
	tb._log("[b]GM[/b] calls for saves vs Potency %d:" % chk_dc)
	for t in _party():
		if picked.get(int(t.id), false):
			tb._log(tb.cmb().save_roll(t, chk_dc).text)


# ================================================================ awards

func _awards_tab() -> void:
	_t(_dim("Written into each ticked character's sheet (also kept when the sheet is reopened in the wizard). Spend it in the wizard or, later, in the campaign's interlude screen."))
	var r := _row()
	r.add_child(_spin(0, 100000, int(aw.exp), "EXP ", func(v): aw.exp = int(v)))
	r.add_child(_spin(0, 99, int(aw.ip), "IP ", func(v): aw.ip = int(v)))
	r.add_child(_spin(0, 10000000, int(aw.clim), "Clim ", func(v): aw.clim = int(v)))
	var ir := _row()
	ir.add_child(_line(aw_q, "Loot: search items…", func(s): aw_q = s; refresh_keep_focus()))
	if aw_q.length() >= 2:
		var n := 0
		for it in tb.rd.get_list("items"):
			if not aw_q.to_lower() in str(it.name).to_lower():
				continue
			n += 1
			if n > 8:
				break
			var row := _row()
			row.add_child(tb._rich("%s %s" % [it.name, _dim(str(it.cost))]))
			var id: String = it.itemId
			row.add_child(tb._button("+ Loot", func(): aw_items[id] = int(aw_items.get(id, 0)) + 1; refresh()))
	for id in aw_items:
		var row2 := _row()
		row2.add_child(tb._rich("Loot: %d× %s" % [int(aw_items[id]), tb.rd.find("items", "itemId", id).get("name", id)]))
		row2.add_child(tb._button("×", func(): aw_items.erase(id); refresh()))
	_pick_list()
	body.add_child(tb._button("Give to each ticked character", _give))


func refresh_keep_focus() -> void:
	refresh()


func _give() -> void:
	for t in _party():
		if not picked.get(int(t.id), false):
			continue
		if not tb.adjust_character(t, int(aw.exp), int(aw.ip), int(aw.clim), aw_items):
			tb._log("[color=#9c2a1c]%s has no character sheet.[/color]" % t.name)
			continue
		var out: Dictionary = tb.characters[int(t.id)].to_dict()
		var loot := ", ".join(aw_items.keys().map(func(k): return "%d× %s" % [int(aw_items[k]), tb.rd.find("items", "itemId", k).get("name", k)]))
		tb._log("[b]GM[/b] awards %s: %d EXP, %d IP, %d Clim%s. (Unspent EXP now %d.)" % [t.name, int(aw.exp), int(aw.ip), int(aw.clim),
			(", " + loot) if loot != "" else "", int(out.get("exp_unspent", 0))])
	aw_items.clear()
	refresh()


# ================================================================ fog of war

func _map_tab() -> void:
	_t(_dim("Fog hides squares from the players' view. In your view fog is shaded; tokens under fog or marked hidden are hidden from players."))
	var r := _row()
	r.add_child(tb._button("Paint fog", func(): tb.set_paint_brush(BattleMap.NAMES.size())))
	r.add_child(tb._button("Erase fog", func(): tb.set_paint_brush(BattleMap.NAMES.size() + 1)))
	var r2 := _row()
	r2.add_child(tb._button("Fog everything", func():
		for y in tb.state.map.height:
			for x in tb.state.map.width:
				tb.state.set_fog(Vector2i(x, y), true)
		tb._rebuild_fog()))
	r2.add_child(tb._button("Clear all fog", func():
		tb.state.fog.clear()
		tb._rebuild_fog()))
	# the scene: light, ground, cold (rulebook senses: darkvision, nightvision, thermal vision, light sources)
	_t("[b]Scene[/b]")
	var lights := {"Bright (day)": "bright", "Dim (moon, torches far off)": "dim", "Dark (no light)": "dark"}
	var cur_l := ""
	for k in lights:
		if lights[k] == tb.state.light:
			cur_l = k
	var lr := _row()
	var ll := Label.new()
	ll.text = "Light"
	ll.custom_minimum_size.x = 70
	lr.add_child(ll)
	lr.add_child(_option(lights.keys(), cur_l, func(v):
		tb.state.light = lights[v]
		tb._log("[b]GM[/b]: the light is %s." % {"bright": "bright (day)", "dim": "dim (weak light: ordinary eyes see 30 ft)", "dark": "dark (only light sources; darkvision 60 ft)"}[lights[v]])
		tb._rebuild_fog()
		tb._rebuild_tokens()))
	var sun := CheckButton.new()
	sun.text = "Sunlight (outdoors, day): vampires burn"
	sun.button_pressed = tb.state.sun
	sun.tooltip_text = "Curse of Vampirism: each round in sunlight without a parasol, 10 true damage and -10 max HP until a rest. Magical darkness shades a square."
	sun.toggled.connect(func(on):
		tb.state.sun = on
		tb._log("[b]GM[/b]: %s" % ("the sun is out (vampires without a parasol burn each round)." if on else "no sunlight here."))
		tb._show_info())
	_row().add_child(sun)
	var grounds := ["(none)", "plains", "forest", "jungle", "swamp", "city", "ruins", "cave", "mountains", "sea"]
	var gr := _row()
	var gl := Label.new()
	gl.text = "Ground"
	gl.custom_minimum_size.x = 70
	gr.add_child(gl)
	gr.add_child(_option(grounds, tb.state.environment if tb.state.environment != "" else "(none)", func(v):
		tb.state.environment = "" if v == "(none)" else v))
	var cr := _row()
	var cl := Label.new()
	cl.text = "Cold"
	cl.custom_minimum_size.x = 70
	cr.add_child(cl)
	var cs := _spin(0, 30, tb.state.cold, "", func(v): tb.state.cold = int(v))
	cs.suffix = "Frost dmg / turn"
	cs.custom_minimum_size.x = 220
	cr.add_child(cs)
	_t(_dim("Dark: only light sources and darkvision (60 ft) see; dim: ordinary eyes see 30 ft, nightvision 120 ft. What the party can't see is hidden from players. Sunlight burns vampires without a parasol. Ground: Freerunner / Forest Walker ignore difficult terrain there. Cold: Enduring Warmth protects."))
	_t("[b]Fog[/b]")
	var pv := CheckButton.new()
	pv.text = "Player view (see what the players see)"
	pv.button_pressed = tb.player_view
	pv.toggled.connect(func(on):
		tb.player_view = on
		tb._rebuild_fog()
		tb._rebuild_tokens())
	body.add_child(pv)
	if tb.selected >= 0:
		var t: Dictionary = tb.state.token(tb.selected)
		var hc := CheckBox.new()
		hc.text = "%s hidden from players" % t.name
		hc.button_pressed = bool(t.get("hidden", false))
		hc.toggled.connect(func(on):
			t.hidden = on
			tb._rebuild_tokens())
		body.add_child(hc)
	else:
		_t(_dim("Select a token to hide it from the players."))


# ================================================================ rest and food (rulebook Food and Rest)

var rest_acc := "camp"
var rest_night := true
var rest_plan := {}       # token id -> {action, target, food}


func _has_ab(t: Dictionary, id: String) -> bool:
	return tb.abl().list_for(t).any(func(cd): return str(cd.id) == id)


func _rest_tab() -> void:
	_t(_dim("A rest: everyone gets HP back (Toughness x 1 on the floor, x 2 at a camp or basic room, x 3 in luxury), takes one rest action and eats. A day without 40 food units or a ration brings a level of starvation."))
	var r := _row()
	var accs := {"Floor (Toughness x 1)": "floor", "Camp / basic room (x 2)": "camp", "Luxury (x 3)": "luxury"}
	var cur_a := ""
	for k in accs:
		if accs[k] == rest_acc:
			cur_a = k
	var al := Label.new()
	al.text = "Lodging"
	r.add_child(al)
	r.add_child(_option(accs.keys(), cur_a, func(v): rest_acc = accs[v]))
	var nc := CheckBox.new()
	nc.text = "At night"
	nc.button_pressed = rest_night
	nc.toggled.connect(func(on): rest_night = on)
	r.add_child(nc)
	var names := _party().map(func(o): return str(o.name))
	var short := {"none": "No action", "medical": "Medical Kit", "camping": "Camping Kit", "cook": "Cook (Culinary Kit)", "surgery": "Surgery Kit",
		"artificer": "Artificer's Kit", "patching": "Patch equipment", "sweet_dreams": "Sweet Dreams", "trail_mix": "Make Trail Mix", "make_shell": "Make a Small Shell"}
	var head := _row()
	for h in [["Character", 150], ["Rest action", 190], ["On whom", 150], ["Eats", 170]]:
		var hl := Label.new()
		hl.text = h[0]
		hl.custom_minimum_size.x = h[1]
		hl.add_theme_color_override("font_color", Color("8a5a1e"))
		head.add_child(hl)
	for t in _party():
		var p: Dictionary = rest_plan.get(int(t.id), {"action": "none", "target": str(t.name), "food": "ration"})
		rest_plan[int(t.id)] = p
		var sh: Dictionary = tb.sheet_of(t)
		var its: Dictionary = sh.get("items", {}) if typeof(sh.get("items")) == TYPE_DICTIONARY else {}
		var mats: Dictionary = sh.get("materials", {}) if typeof(sh.get("materials")) == TYPE_DICTIONARY else {}
		var row := _row()
		var l := Label.new()
		l.text = str(t.name)
		l.custom_minimum_size.x = 150
		l.clip_text = true
		row.add_child(l)
		var acts := Rest.ACTIONS.keys().filter(func(a): return (a != "sweet_dreams" or _has_ab(t, "sweet-dreams")) and (a != "trail_mix" or _has_ab(t, "trail-mix")) \
			and Rest.has_item(sh, Rest.needs_item(a)) and (a != "make_shell" or Rest.has_item(sh, "artificer-s-kit") or Rest.has_item(sh, "shell-converter")))
		var ao := _option(acts.map(func(a): return short.get(a, a)), short.get(str(p.action), "No action"), func(v):
			for a in short:
				if short[a] == v:
					p.action = a)
		ao.custom_minimum_size.x = 190
		ao.tooltip_text = "\n".join(acts.map(func(a): return Rest.ACTIONS[a]))
		row.add_child(ao)
		var to := _option(names, str(p.target), func(v): p.target = v)
		to.custom_minimum_size.x = 150
		row.add_child(to)
		var foods := ["ration (%d)" % int(its.get("military-ration", 0)), "cooked meal", "trail mix", "40 food units (%d)" % int(mats.get("Food", 0)), "nothing"]
		if _has_ab(t, "eat-anything"):
			foods.append("40 junk units (%d)" % int(mats.get("Junk", 0)))
		if _has_ab(t, "mana_eater"):
			foods = ["40 magical fuel (%d)" % int(mats.get("Magical Fuel", 0)), "nothing"]
		var cur_f := ""
		for f in foods:
			if str(f).begins_with(str(p.food)):
				cur_f = f
		var fo := _option(foods, cur_f, func(v): p.food = str(v).get_slice(" (", 0))
		fo.custom_minimum_size.x = 170
		row.add_child(fo)
		if int(sh.get("starvation", 0)) > 0:
			_t("   [color=#9c2a1c]%s is starving (level %d: -%d to every stat).[/color]" % [t.name, int(sh.starvation), int(sh.starvation)])
	if _party().is_empty():
		_t(_dim("No player characters on the table."))
		return
	if rested_recently:
		_t("[color=#9c2a1c]The party already rested, and no fight has happened since. Rest again only if time has passed (another day, a long trip).[/color]")
		body.add_child(tb._button("Rest again anyway", _do_rest))
	else:
		body.add_child(tb._button("Rest", _do_rest))


func _do_rest() -> void:
	var c: Combat = tb.cmb()
	rested_recently = true
	var acc := rest_acc
	for t in _party():
		if str(rest_plan.get(int(t.id), {}).get("action", "")) == "camping" and Rest.ACCOMMODATION[acc] < 2:
			acc = "camp"
			tb._log("   %s pitches a comfortable camp." % t.name)
	tb._log("[b]GM[/b]: the party rests (%s%s)." % [acc, ", night" if rest_night else ""])
	var by_name := {}
	for t in _party():
		by_name[str(t.name)] = t
	var cooked := 0
	var trail := 0
	var cook_buff := {}
	var medical_done := {}
	# rest actions first (meals get cooked, kits used)
	for t in _party():
		var p: Dictionary = rest_plan.get(int(t.id), {})
		var tg: Dictionary = by_name.get(str(p.get("target", "")), t)
		var sh: Dictionary = tb.sheet_of(t)
		match str(p.get("action", "none")):
			"medical", "sweet_dreams":
				if medical_done.has(int(tg.id)):
					tb._log("   (%s was already treated this rest)" % tg.name)
					continue
				medical_done[int(tg.id)] = true
				var amt := int(c.profile(tg).toughness) + 5
				tb._log("   %s tends to %s (%s): +%d HP." % [t.name, tg.name, "Medical Kit" if p.action == "medical" else "Sweet Dreams", amt])
				for l in c.heal(tg, amt):
					tb._log(l)
			"cook":
				var mats: Dictionary = sh.get("materials", {}) if typeof(sh.get("materials")) == TYPE_DICTIONARY else {}
				var n := mini(_party().size(), int(mats.get("Food", 0)) / 40)
				if n <= 0:
					tb._log("   %s has no food to cook." % t.name)
					continue
				mats.Food = int(mats.Food) - n * 40
				var sh2 := sh.duplicate(true)
				sh2.materials = mats
				# PRIVATE BUILD (inventory): one stock is a pack of 10 servings (its text; overseer ruling
				# 2026-12-11), one serving per meal; the flavours are those of the stock copies used
				var served := Inventory.serve(sh2, "gourmet-cooking-stock", n)
				if served.ok:
					cook_buff = Rest.stock_buff_mods(served.mods)
					tb.store_sheet(t, served.sheet)
					if int(served.spent) > 0:
						tb.adjust_character(t, 0, 0, 0, {"gourmet-cooking-stock": -int(served.spent)})
				else:
					tb.store_sheet(t, sh2)
				cooked += n
				tb._log("   %s cooks %d meals%s." % [t.name, n, (" (gourmet: %s)" % str(cook_buff)) if not cook_buff.is_empty() else ""])
			"trail_mix":
				var mats2: Dictionary = sh.get("materials", {}) if typeof(sh.get("materials")) == TYPE_DICTIONARY else {}
				var n2 := mini(5, int(mats2.get("Food", 0)) / 20)
				mats2.Food = int(mats2.get("Food", 0)) - n2 * 20
				var sh3 := sh.duplicate(true)
				sh3.materials = mats2
				tb.store_sheet(t, sh3)
				trail += n2
				tb._log("   %s mixes %d servings of trail mix." % [t.name, n2])
			"surgery":
				var ch: Character = tb.characters.get(int(t.id))
				var tsh: Dictionary = tb.sheet_of(tg).duplicate(true)
				var inj: Array = tsh.get("injuries", [])
				if ch == null or int(ch.skills.get("Medicine", 0)) < 5 or inj.is_empty():
					tb._log("   %s can't operate (needs 5 Medicine and an injury to treat)." % t.name)
					continue
				var d: int = tb.dice.d20()
				var tot: int = d + ch.skill_total("Medicine")
				var ok: bool = tot >= 15
				tb._log("   %s operates on %s: Medicine d20 %d = %d vs DC 15, %s." % [t.name, tg.name, d, tot, "the injury is negated for the campaign" if ok else "no luck"])
				if ok:
					inj.pop_front()
					tsh.injuries = inj
					tb.store_sheet(tg, tsh)
			"artificer", "patching":
				tb._log("   %s patches gear (%s)." % [t.name, Rest.ACTIONS[p.action]])
			"make_shell":
				# PRIVATE BUILD (inventory): the kit's "create an Artifice Shell" was only a log line
				var fm: Dictionary = (sh.get("materials", {}) as Dictionary).duplicate() if typeof(sh.get("materials")) == TYPE_DICTIONARY else {}
				if int(fm.get("Magical Fuel", 0)) < Rest.SHELL_FUEL:
					tb._log("   %s has too little Magical Fuel for a shell (%d of %d)." % [t.name, int(fm.get("Magical Fuel", 0)), Rest.SHELL_FUEL])
				else:
					fm["Magical Fuel"] = int(fm["Magical Fuel"]) - Rest.SHELL_FUEL
					var sh3 := sh.duplicate(true)
					sh3.materials = fm
					tb.store_sheet(t, Encounter.adjust_sheet(tb.rd, sh3, 0, 0, 0, {"small-shell": 1}))
					tb._log("   %s makes a Small Shell (%d Magical Fuel)." % [t.name, Rest.SHELL_FUEL])
	# HP back, food, starvation
	for t in _party():
		var p: Dictionary = rest_plan.get(int(t.id), {})
		var ch: Character = tb.characters.get(int(t.id))
		var sun_back := Combat.rest_sun(t)
		if sun_back > 0:
			tb._log("   %s's max HP returns (+%d, the sun's burns)." % [t.name, sun_back])
		var hp := Rest.rest_hp(int(c.profile(t).toughness), acc, _has_ab(t, "tireless_undead"), _has_ab(t, "hibernate"), rest_night)
		for l in c.heal(t, hp):
			tb._log(l)
		var sh: Dictionary = tb.sheet_of(t).duplicate(true)
		var ate := false
		var mana := 0
		sh.food_bonus = {}
		match str(p.get("food", "nothing")):
			"ration":
				if int((sh.get("items", {}) as Dictionary).get("military-ration", 0)) > 0:
					tb.adjust_character(t, 0, 0, 0, {"military-ration": -1})
					sh = tb.sheet_of(t).duplicate(true)
					sh.food_bonus = {}
					ate = true
					mana = 2
			"cooked meal":
				if cooked > 0:
					cooked -= 1
					ate = true
					mana = 2
					sh.food_bonus = cook_buff.duplicate()
			"trail mix":
				if trail > 0:
					trail -= 1
					ate = true
					mana = 0 if "mirane" in str(sh.get("race_name", "")).to_lower() else 1
			"40 food units", "40 junk units", "40 magical fuel":
				var mk: String = {"40 food units": "Food", "40 junk units": "Junk", "40 magical fuel": "Magical Fuel"}[str(p.food)]
				var mats3: Dictionary = sh.get("materials", {}) if typeof(sh.get("materials")) == TYPE_DICTIONARY else {}
				if int(mats3.get(mk, 0)) >= 40:
					mats3[mk] = int(mats3[mk]) - 40
					sh.materials = mats3
					ate = true
		var de := Rest.day_end(ate, int(sh.get("starvation", 0)), int(sh.get("hungry_days", 0)), _has_ab(t, "ruminant-metabolism"))
		sh.starvation = int(de.starvation)
		sh.hungry_days = int(de.hungry_days)
		sh.ate = ate
		tb.store_sheet(t, sh)
		if mana > 0 and c.injured(t, "Spirit Circuit Injury"):
			mana = 0     # Spirit Circuit Injury: "You do not regenerate mana from food."
		if mana > 0 and c.is_vampire(t):
			mana = 0     # Curse of Vampirism: "You no longer regenerate mana from eating ... resting"
		if mana > 0:
			var mx := int(c.profile(t).max_mana)
			t.mana = mini(mx, int(t.get("mana", mx)) + mana)
		tb._log("   %s: +%d HP%s%s." % [t.name, hp, (", +%d mana" % mana) if mana > 0 else (", ate" if ate else ", [color=#9c2a1c]didn't eat[/color]"),
			(" — starvation %d" % int(de.starvation)) if int(de.starvation) > 0 else ""])
	for t in _party():
		c.remove_condition(t, "oracle_used")       # Receive Oracle comes back after a rest
	tb._after_combat_change()


# ================================================================ the vendor (buy / sell)

var shop_who := ""
var shop_q := ""
var shop_n := 1
var shop_cat := "Alchemy"


func _shop_tab() -> void:
	_t(_dim("A vendor: buy at the official price (Bulk Orders: -10% for 5 or more; Overcharge and Discount: -5% and +10% when selling). Selling: type the price it sold for (the standard price is shown for reference only)."))
	var names := _party().map(func(o): return str(o.name))
	if names.is_empty():
		_t(_dim("No player characters on the table."))
		return
	if shop_who == "" or not names.has(shop_who):
		shop_who = str(names[0])
	var r := _row()
	r.add_child(_option(names, shop_who, func(v):
		shop_who = v
		refresh()))
	r.add_child(_spin(1, 99, shop_n, "x", func(v): shop_n = int(v)))
	var sq := LineEdit.new()
	sq.text = shop_q
	sq.placeholder_text = "Search items (Enter)"
	sq.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sq.text_submitted.connect(func(v):
		shop_q = v
		refresh())
	r.add_child(sq)
	var cats := ["All", "Alchemy", "Equipment", "Adventuring Essentials", "Artifice", "Crafting", "Mount"]
	var r2 := _row()
	var cl := Label.new()
	cl.text = "Goods"
	r2.add_child(cl)
	r2.add_child(_option(cats, shop_cat, func(v):
		shop_cat = v
		refresh()))
	var t: Dictionary = _party().filter(func(o): return str(o.name) == shop_who)[0]
	var bulk := _has_ab(t, "bulk-orders")
	var disc := _has_ab(t, "overcharge-and-discount")
	var ch: Character = tb.characters.get(int(t.id))
	_t("%s has [b]%d Clim[/b]%s%s." % [t.name, ch.clim if ch else 0, "  (Bulk Orders)" if bulk else "", "  (Overcharge and Discount)" if disc else ""])
	var shown := 0
	for it in tb.rd.get_list("items"):
		var cost := CharacterBuilder.leading_int(str(it.get("cost", "0")))
		if cost <= 0 or (shop_q != "" and not shop_q.to_lower() in str(it.name).to_lower()):
			continue
		if shop_cat != "All" and str(it.get("type", "")) != shop_cat:
			continue
		shown += 1
		if shown > 40:
			_t(_dim("... more: search or pick other goods."))
			break
		var row := _row()
		var pic := ItemArt.thumb(str(it.itemId), 40, str(it.name))
		if pic:
			row.add_child(pic)
		var l := Label.new()
		var own := int(ch.items.get(str(it.itemId), 0)) if ch else 0
		l.text = "%s — %d Clim%s" % [it.name, cost, ("   (has %d)" % own) if own > 0 else ""]
		if ch and ch.clim < Rest.buy_price(cost, shop_n, bulk, disc):
			l.modulate = Color(1, 1, 1, 0.5)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.clip_text = true
		row.add_child(l)
		var iid := str(it.itemId)
		var price := Rest.buy_price(cost, shop_n, bulk, disc)
		var bb: Button = tb._button("Buy %d for %d" % [shop_n, price], func():
			if ch == null or ch.clim < price:
				tb._log("[color=#9c2a1c]%s can't afford it.[/color]" % t.name)
				return
			tb.adjust_character(t, 0, 0, -price, {iid: shop_n})
			tb._log("%s buys %d x %s for %d Clim." % [t.name, shop_n, it.name, price])
			refresh()
			if bool(Inventory.spec(iid).get("element", false)):
				tb.inv._element_dialog(t, iid, "", shop_n))      # PRIVATE BUILD: fixed when bought (ruling 6)
		row.add_child(bb)
		var have := int(ch.items.get(iid, 0)) if ch else 0
		if have > 0:
			# PRIVATE BUILD (owner ruling 2026-11-15): no automatic selling; the price it sold for is typed
			row.add_child(tb._button("Sell…", func(): tb.inv.sell_dialog(t, iid, "", have, false)))
	# raw materials (rulebook: "All Materials sell on the market on average for 2 units for every 1 Clim,
	# with the exception of junk units which sell for 4 units for every clim")
	var sh0: Dictionary = tb.sheet_of(t)
	var mats: Dictionary = sh0.get("materials", {}) if typeof(sh0.get("materials")) == TYPE_DICTIONARY else {}
	var sellable := mats.keys().filter(func(k): return int(mats[k]) >= (4 if str(k) == "Junk" else 2))
	if not sellable.is_empty() and (shop_q == "" or sellable.any(func(k): return shop_q.to_lower() in str(k).to_lower())):
		_t("[b]Materials[/b] (2 units for 1 Clim, junk 4 for 1)")
		for k in sellable:
			if shop_q != "" and not shop_q.to_lower() in str(k).to_lower():
				continue
			var per := 4 if str(k) == "Junk" else 2
			var units := int(mats[k]) - int(mats[k]) % per
			var clim := units / per
			if disc:
				clim = int(clim * 1.1)
			var mrow := _row()
			var ml := Label.new()
			ml.text = "%s — has %d" % [k, int(mats[k])]
			ml.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			mrow.add_child(ml)
			var mk: String = k
			mrow.add_child(tb._button("Sell… (ref. %d for %d)" % [units, clim], func(): tb.inv.sell_material_dialog(t, mk, int(mats[mk]))))
