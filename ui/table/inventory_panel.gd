class_name InventoryPanel
extends Node
## PRIVATE BUILD (not the author's code), 2026-12-11: the inventory on the table.
## `act` does every change on the host (a joined player's button sends the same dictionary as a
## "inv" intent, table.gd remote_intent); `open` is the window. Rules in rules/inventory.gd.
## Changes go through the table's sheet functions (adjust_character / store_sheet), so the file,
## the campaign copy and the player's device all get them.

var tb: Node3D
const ELEMENTS := ["arcane", "fire", "water", "earth", "wind", "lightning", "frost", "holy", "dark"]      # table.gd _choose_element "any"


func _init(table: Node3D) -> void:
	tb = table


func _name(id: String) -> String:
	return str(tb.rd.find("items", "itemId", id).get("name", id))


func _ch(t: Dictionary) -> Character:
	return tb.characters.get(int(t.get("id", -1)))


static func _fail(why: String) -> Dictionary:
	return {"ok": false, "why": why, "lines": []}


static func _done(lines: Array) -> Dictionary:
	return {"ok": true, "why": "", "lines": lines}


## Pays `ap` in a fight (on its turn); free out of one. "" = paid, else why not.
func _pay_ap(t: Dictionary, ap: int) -> String:
	if not tb.in_combat() or ap <= 0:
		return ""
	if not tb.cmb().is_current(t):
		return "%s can only do that on its turn." % t.name
	if int(t.get("ap", 0)) < ap:
		return "%s needs %d AP." % [t.name, ap]
	tb.cmb().spend_ap(t, ap)
	return ""


## The sheet after `sheet` with `delta` items added/removed (records already fixed by the caller).
func _store(t: Dictionary, sheet: Dictionary, clim := 0, delta := {}) -> void:
	tb.store_sheet(t, Encounter.adjust_sheet(tb.rd, sheet, 0, 0, clim, delta))


# ================================================================ the host's changes

## One inventory change. m: {"act", "item", "uid", ...}; gm = the GM asks (GM-only acts).
## {"ok", "why", "lines"}; the lines are already in the log when ok.
func act(t: Dictionary, m: Dictionary, gm := false) -> Dictionary:
	var ch := _ch(t)
	if ch == null:
		return _fail("No character sheet.")
	var id := str(m.get("item", ""))
	var uid := str(m.get("uid", ""))
	var sheet: Dictionary = tb.sheet_of(t)
	var r: Dictionary
	match str(m.get("act", "")):
		"use":
			r = _use_gm_run(t, sheet, id, uid)
		"equip":
			r = _equip(t, sheet, id, true)
		"unequip":
			r = _equip(t, sheet, id, false)
		"stow":
			r = _stow(t, sheet, id, uid, str(m.get("where", "")))
		"take_out":
			r = _take_out(t, sheet, id, uid)
		"drop":
			r = _drop(t, sheet, id, uid, int(m.get("n", 1)))
		"pick":
			r = _pick(t, sheet, int(m.get("index", -1)))
		"sell":
			r = _sell(t, sheet, id, uid, int(m.get("n", 1)), m.get("price"))
		"sell_material":
			r = _sell_material(t, sheet, str(m.get("material", "")), int(m.get("units", 0)), m.get("price"))
		"element":
			r = _set_element(t, sheet, id, uid, str(m.get("element", "")), int(m.get("n", 1)))
		"reload":
			r = _reload(t, sheet, id, uid)
		"spend_shell":
			r = _spend_shell(t, sheet, id, uid) if gm else _fail("Only the GM spends a shell by hand.")
		"note":
			r = _note(t, sheet, id, uid, str(m.get("note", "")))
		"gm_add":
			r = _gm_count(t, sheet, id, maxi(1, int(m.get("n", 1)))) if gm else _fail("GM only.")
		"gm_remove":
			r = _gm_count(t, sheet, id, -maxi(1, int(m.get("n", 1))), uid) if gm else _fail("GM only.")
		_:
			r = _fail("Unknown inventory action.")
	if r.ok:
		for l in r.lines:
			tb._log(str(l))
		tb._after_combat_change() if tb.in_combat() else null
	return r


## After an item card was used: a consumable copy is used up (from the copy that was used); a
## worn artifice (mask, fins) stays; a Return Stone with a Re-usable mod stays.
func used(t: Dictionary, id: String, uid: String) -> void:
	var sheet: Dictionary = tb.sheet_of(t)
	if sheet.is_empty():
		return
	var rec := Inventory.record(sheet, uid) if uid != "" else {}
	if not Inventory.used_up_on_use(sheet, id, rec):
		return
	var tk := Inventory.take(sheet, id, 1, uid)
	_store(t, tk.sheet, 0, {id: -1})


## The Small Shells an artifice reload took in a fight (combat.gd marks them on the token).
func take_reload_shells(t: Dictionary) -> void:
	var n := int(t.get("shell_taken", 0))
	if n <= 0:
		return
	t.erase("shell_taken")
	var sheet: Dictionary = tb.sheet_of(t)
	if sheet.is_empty():
		return
	_store(t, Inventory.take(sheet, "small-shell", n).sheet, 0, {"small-shell": -n})


func _use_gm_run(t: Dictionary, sheet: Dictionary, id: String, uid: String) -> Dictionary:
	if Inventory.plain_count(sheet, id) <= 0 and Inventory.record(sheet, uid).is_empty():
		return _fail("%s has no %s." % [t.name, _name(id)])
	var rec := Inventory.record(sheet, uid)
	if tb.in_combat() and str(rec.get("in", "")) == "pack":
		return _fail("Take it out of the backpack first (4 AP).")
	var sh := Inventory.shell_of(id)
	var spend_shell := not sh.is_empty() and str(sh.get("spend", "")) in ["use", "switch"]
	if spend_shell and Inventory.loaded(sheet, rec) <= 0:
		return _fail("%s is out of shells: reload it." % _name(id))
	var why := _pay_ap(t, Inventory.activation_ap(id))
	if why != "":
		return _fail(why)
	var lines := []
	var out := sheet
	var delta := {}
	if spend_shell:
		var c := Inventory.change_one(out, id, uid, {"loaded": Inventory.loaded(out, rec) - 1})
		out = c.sheet
		uid = str(c.uid)
	if Inventory.used_up_on_use(out, id, Inventory.record(out, uid)):
		out = Inventory.take(out, id, 1, uid).sheet
		delta[id] = -1
	var it: Dictionary = tb.rd.find("items", "itemId", id)
	var gm := str(Inventory.spec(id).get("gm", ""))
	var body := CharacterBuilder.text_of(it, "description").get_slice("Crafting:", 0).strip_edges()
	lines.append("[b]%s[/b] uses %s%s%s%s." % [t.name, _name(id), (" (%s)" % str(Inventory.spec(id).activation)) if tb.in_combat() and str(Inventory.spec(id).get("activation", "")) != "" else "",
		"; a shell is spent" if spend_shell else "", "; it is used up" if delta.has(id) else ""])
	lines.append("   GM resolves: %s" % (gm if gm != "" else body.left(300)))
	_store(t, out, 0, delta)
	return _done(lines)


## Equip / unequip. Out of a fight only: in a fight weapons and shields go through the hands
## buttons, armor and cloaks can't be changed (designer answer: "no rule allows it by default").
func _equip(t: Dictionary, sheet: Dictionary, id: String, on: bool) -> Dictionary:
	if tb.in_combat():
		return _fail("In a fight: draw, stow and swap with the hand buttons; armor and cloaks can't be changed.")
	var slot := str(Inventory.spec(id).get("slot", ""))
	if slot == "":
		return _fail("%s isn't worn or wielded." % _name(id))
	if on and int((sheet.get("items", {}) as Dictionary).get(id, 0)) <= 0:
		return _fail("%s has no %s." % [t.name, _name(id)])
	var out := sheet.duplicate(true)
	if slot in ["cloak", "accessory"]:
		var inv: Dictionary = out.get("inventory", {}) if typeof(out.get("inventory")) == TYPE_DICTIONARY else {}
		var worn: Dictionary = inv.get("worn", {})
		if on:
			worn[slot] = id
		elif str(worn.get(slot, "")) == id:
			worn.erase(slot)
		inv.worn = worn
		inv.v = 1
		out.inventory = inv
		_store(t, out)
		return _done(["%s %s %s." % [t.name, "puts on" if on else "takes off", _name(id)]])
	var cre: Dictionary = out.get("creation", {}) if typeof(out.get("creation")) == TYPE_DICTIONARY else {}
	var eq: Dictionary = (cre.get("equipped", {}) if not cre.is_empty() else out.get("equipped", {})).duplicate()
	if eq.is_empty():
		# his sheets without a chosen loadout count everything; start one from what is worn now
		eq = {"main": "", "off": "", "shield": "", "armor": ""}
		var cur: Character = _ch(t)
		for k in cur.items:
			var it: Dictionary = tb.rd.find("items", "itemId", str(k))
			if eq.armor == "" and CharacterBuilder.EquipmentSlots.accepts("armor", it):
				eq.armor = str(k)
			elif eq.shield == "" and CharacterBuilder.EquipmentSlots.accepts("shield", it):
				eq.shield = str(k)
	if slot == "main" and on:
		if eq.main != "" and eq.main != id and eq.off == "" and not CharacterBuilder.EquipmentSlots.two_hands(tb.rd.find("items", "itemId", id)):
			eq.off = eq.main
		eq.main = id
	elif on:
		eq[slot] = id
	else:
		for s in eq:
			if str(eq[s]) == id:
				eq[s] = ""
				break
	var owned: Dictionary = sheet.get("items", {})
	eq = CharacterBuilder.EquipmentSlots.resolve(eq, owned, tb.rd)
	if not cre.is_empty():
		cre.equipped = eq
		out.creation = cre
	else:
		out.equipped = eq
	_store(t, out)
	return _done(["%s %s %s." % [t.name, "equips" if on else "unequips", _name(id)]])


func _stow(t: Dictionary, sheet: Dictionary, id: String, uid: String, where: String) -> Dictionary:
	if not where in Inventory.STOW:
		return _fail("Stow where?")
	if tb.in_combat() and where == "pack":
		return _fail("Packing an item away is not a fight action.")
	var can := Inventory.can_stow(sheet, tb.rd, id, where)
	if not can.ok:
		return _fail(str(can.why))
	var c := Inventory.change_one(sheet, id, uid, {"in": where})
	if c.is_empty():
		return _fail("%s has no %s to stow." % [t.name, _name(id)])
	_store(t, c.sheet)
	return _done(["%s puts %s %s." % [t.name, _name(id), Inventory.WHERE[where]]])


func _take_out(t: Dictionary, sheet: Dictionary, id: String, uid: String) -> Dictionary:
	var rec := Inventory.record(sheet, uid)
	var where := str(rec.get("in", ""))
	if where == "":
		return _fail("It isn't stowed.")
	var ap := Inventory.PACK_AP if where == "pack" else 0      # rulebook "Non-combat items": 4 AP
	var why := _pay_ap(t, ap)
	if why != "":
		return _fail(why)
	var c := Inventory.change_one(sheet, id, uid, {"in": null})
	_store(t, c.sheet)
	return _done(["%s takes %s out%s." % [t.name, _name(id), (" (%d AP)" % ap) if tb.in_combat() and ap > 0 else ""]])


## Out of a fight: off the sheet onto the table's ground. In a fight the hand buttons drop
## (the item lands on the square and stays on the sheet: hands.gd).
func _drop(t: Dictionary, sheet: Dictionary, id: String, uid: String, n: int) -> Dictionary:
	if tb.in_combat():
		return _fail("In a fight, drop it with the hand buttons.")
	n = maxi(1, n)
	var have := Inventory.plain_count(sheet, id) if uid == "" else int(Inventory.record(sheet, uid).get("n", 0))
	if have < n:
		return _fail("%s has only %d." % [t.name, have])
	var rec := Inventory.record(sheet, uid).duplicate(true)
	var tk := Inventory.take(sheet, id, n, uid)
	rec.erase("uid")
	rec.erase("in")
	rec.erase("n")
	if rec.has("crafted"):
		# the mods go with the item: keep them on the ground record
		rec.mods = Inventory.mods_of(sheet, Inventory.record(sheet, uid))
		rec.erase("crafted")
	tb.state.ground.append({"item": id, "n": n, "rec": rec, "cell": [int(t.cell[0]), int(t.cell[1])], "by": str(t.name)})
	_store(t, tk.sheet, 0, {id: -n})
	return _done(["%s puts down %d× %s." % [t.name, n, _name(id)]])


func _pick(t: Dictionary, sheet: Dictionary, index: int) -> Dictionary:
	if tb.in_combat():
		return _fail("In a fight, pick items up with the hand buttons.")
	if index < 0 or index >= tb.state.ground.size():
		return _fail("Nothing there.")
	var g: Dictionary = tb.state.ground[index]
	var cell: Array = g.cell
	if maxi(absi(int(cell[0]) - int(t.cell[0])), absi(int(cell[1]) - int(t.cell[1]))) > 1:
		return _fail("%s must stand next to it." % t.name)
	var id := str(g.item)
	var n := int(g.n)
	var rec: Dictionary = (g.rec as Dictionary).duplicate(true)
	var out := sheet
	if rec.has("mods"):
		var crafted: Array = (out.get("crafted", []) as Array).duplicate(true) if typeof(out.get("crafted")) == TYPE_ARRAY else []
		crafted.append({"item": id, "name": _name(id), "mods": rec.mods})
		out = out.duplicate(true)
		out.crafted = crafted
		rec.erase("mods")
		rec.crafted = crafted.size() - 1
	if not rec.is_empty():
		out = Inventory.add(out, id, n, rec).sheet
	tb.state.ground.remove_at(index)
	_store(t, out, 0, {id: n})
	return _done(["%s picks up %d× %s." % [t.name, n, _name(id)]])


## Selling (owner ruling 2026-11-15): nothing is paid until the price it sold for is typed.
func _sell(t: Dictionary, sheet: Dictionary, id: String, uid: String, n: int, price) -> Dictionary:
	if price == null or str(price).strip_edges() == "" or not str(price).strip_edges().is_valid_int() or int(str(price)) < 0:
		return _fail("Type the price it sold for first.")
	n = maxi(1, n)
	var have := Inventory.plain_count(sheet, id) if uid == "" else int(Inventory.record(sheet, uid).get("n", 0))
	if have < n:
		return _fail("%s has only %d." % [t.name, have])
	var p := int(str(price))
	var tk := Inventory.take(sheet, id, n, uid)
	_store(t, tk.sheet, p, {id: -n})
	return _done(["%s sold %d× %s for %d Clim (standard %d each)." % [t.name, n, _name(id), p, Inventory.reference_price(tb.rd, id)]])


func _sell_material(t: Dictionary, sheet: Dictionary, mat: String, units: int, price) -> Dictionary:
	if price == null or not str(price).strip_edges().is_valid_int() or int(str(price)) < 0:
		return _fail("Type the price it sold for first.")
	var mats: Dictionary = (sheet.get("materials", {}) as Dictionary).duplicate() if typeof(sheet.get("materials")) == TYPE_DICTIONARY else {}
	if units <= 0 or int(mats.get(mat, 0)) < units:
		return _fail("%s has only %d %s." % [t.name, int(mats.get(mat, 0)), mat])
	mats[mat] = int(mats[mat]) - units
	if int(mats[mat]) <= 0:
		mats.erase(mat)
	var out := sheet.duplicate(true)
	out.materials = mats
	var p := int(str(price))
	_store(t, out, p)
	return _done(["%s sold %d %s for %d Clim (reference %d)." % [t.name, units, mat, p, Inventory.material_reference(mat, units)]])


## The element of a flask, grease or elixir is fixed when bought or crafted (ruling 6).
func _set_element(t: Dictionary, sheet: Dictionary, id: String, uid: String, el: String, n: int) -> Dictionary:
	if not bool(Inventory.spec(id).get("element", false)):
		return _fail("%s has no element to choose." % _name(id))
	if not el in ELEMENTS:
		return _fail("Pick an element.")
	if uid != "" and str(Inventory.record(sheet, uid).get("element", "")) != "":
		return _fail("Its element is already fixed.")
	var out := sheet
	if uid == "":
		n = mini(maxi(1, n), Inventory.plain_count(sheet, id))
		if n <= 0:
			return _fail("No copy without an element.")
		out = Inventory.add(sheet, id, n, {"element": el}).sheet
	else:
		out = Inventory.change_one(sheet, id, uid, {"element": el}).sheet
	_store(t, out)
	return _done(["%s: %s %s is %s." % [t.name, ("%d×" % n) if uid == "" else "", _name(id), el.capitalize()]])


## Reload an artifice item with a shell from the bag: Small 2 AP in a fight, Medium out of a fight
## only (rulebook: "Reload Artifice (Medium Shell): 1 minute").
func _reload(t: Dictionary, sheet: Dictionary, id: String, uid: String) -> Dictionary:
	var sh := Inventory.shell_of(id)
	if sh.is_empty():
		return _fail("%s takes no shell." % _name(id))
	var rec := Inventory.record(sheet, uid)
	if Inventory.loaded(sheet, rec) >= Inventory.shell_cap(sheet, rec):
		return _fail("%s is full." % _name(id))
	var shell := str(Inventory.SHELL_ITEMS.get(str(sh.size), ""))
	if shell == "":
		return _fail("%s takes a %s shell: GM resolves." % [_name(id), str(sh.size)])
	if int((sheet.get("items", {}) as Dictionary).get(shell, 0)) <= 0:
		return _fail("%s has no %s." % [t.name, _name(shell)])
	if tb.in_combat() and shell == "medium-shell":
		return _fail("A Medium Shell takes a minute to reload: not in a fight.")
	var why := _pay_ap(t, tb.cmb().RELOAD_AP if shell == "small-shell" else 0)
	if why != "":
		return _fail(why)
	var c := Inventory.change_one(sheet, id, uid, {"loaded": Inventory.loaded(sheet, rec) + 1})
	var out: Dictionary = Inventory.take(c.sheet, shell, 1).sheet
	_store(t, out, 0, {shell: -1})
	return _done(["%s reloads %s with a %s%s." % [t.name, _name(id), _name(shell), (" (%d AP)" % tb.cmb().RELOAD_AP) if tb.in_combat() else ""]])


## Per hour / day / arc / attunement shells: the GM spends one (ruling 11).
func _spend_shell(t: Dictionary, sheet: Dictionary, id: String, uid: String) -> Dictionary:
	if Inventory.shell_of(id).is_empty():
		return _fail("%s takes no shell." % _name(id))
	var rec := Inventory.record(sheet, uid)
	var l := Inventory.loaded(sheet, rec)
	if l <= 0:
		return _fail("%s is already empty." % _name(id))
	_store(t, Inventory.change_one(sheet, id, uid, {"loaded": l - 1}).sheet)
	return _done(["GM: %s's %s spends a shell (%d left)." % [t.name, _name(id), l - 1]])


func _note(t: Dictionary, sheet: Dictionary, id: String, uid: String, note: String) -> Dictionary:
	var c := Inventory.change_one(sheet, id, uid, {"note": note.left(80) if note.strip_edges() != "" else null})
	if c.is_empty():
		return _fail("No such item.")
	_store(t, c.sheet)
	return _done(["%s: %s noted \"%s\"." % [t.name, _name(id), note.left(80)]])


func _gm_count(t: Dictionary, sheet: Dictionary, id: String, n: int, uid := "") -> Dictionary:
	if tb.rd.find("items", "itemId", id).is_empty():
		return _fail("No such item.")
	var out := sheet
	if n < 0:
		var have := int((sheet.get("items", {}) as Dictionary).get(id, 0))
		n = -mini(-n, have)
		if n == 0:
			return _fail("%s has none." % t.name)
		out = Inventory.take(sheet, id, -n, uid).sheet
	_store(t, out, 0, {id: n})
	return _done(["GM: %s %s %d× %s." % [t.name, "gets" if n > 0 else "loses", absi(n), _name(id)]])


# ================================================================ the window

var who := -1
var flt := ""


## Sends an action: on the host it runs here, a joined player sends it as an intent.
func send(t: Dictionary, m: Dictionary) -> void:
	if tb.is_client():
		var mm := m.duplicate()
		mm.what = "inv"
		mm.id = int(t.id)
		tb.net.intent(mm)
		tb._close_modal()
		return
	var r := act(t, m, true)
	if not r.ok:
		tb._log("[color=#%s]%s[/color]" % [tb.C_BAD.to_html(false), str(r.why)])
	open(t)


func open(t: Dictionary) -> void:
	tb._close_modal()
	var ch := _ch(t)
	if ch == null:
		return
	who = int(t.id)
	var v: VBoxContainer = tb._open_modal("Inventory: %s" % t.name)
	(v.get_parent() as Control).custom_minimum_size = Vector2(900, 0)
	var sheet: Dictionary = tb.sheet_of(t)
	var relief := Inventory.burden_relief(sheet, tb.rd, ch.materials)
	var carried := maxi(0, CharacterBuilder.from_dict(ch.to_dict(), tb.rd).burden() - int(relief.relief)) if not sheet.has("creation") \
		else maxi(0, CharacterBuilder.from_dict(sheet.creation, tb.rd).burden() - int(relief.relief))
	var over := carried > ch.burden_limit
	v.add_child(tb._rich("Burden [b]%s%d / %d%s[/b]%s   ·   [b]%d Clim[/b]" % ["[color=#%s]" % tb.C_BAD.to_html(false) if over else "", carried, ch.burden_limit,
		"[/color]" if over else "", ("  (" + "; ".join(relief.lines) + ")") if not (relief.lines as Array).is_empty() else "", ch.clim]))
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(860, 520)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(box)
	var eq := CharacterBuilder.EquipmentSlots.resolve(ch.equipped, ch.items, tb.rd)
	var worn: Dictionary = ch.inventory.get("worn", {}) if typeof(ch.inventory) == TYPE_DICTIONARY else {}
	var by := {}
	for g in Inventory.groups(ch):
		var k := str(Inventory.spec(str(g.item)).get("kind", "other"))
		if not by.has(k):
			by[k] = []
		by[k].append(g)
	for kind in Inventory.KIND_ORDER:
		if not by.has(kind):
			continue
		box.add_child(tb._heading(Inventory.kind_label(kind)))
		for g in by[kind]:
			_row(box, t, ch, g, eq, worn)
	if ch.items.is_empty():
		box.add_child(tb._rich("[color=#%s]Nothing carried.[/color]" % tb.C_DIM.to_html(false)))
	# the ground near this character (out of a fight)
	var near := []
	for i in tb.state.ground.size():
		var gd: Dictionary = tb.state.ground[i]
		if maxi(absi(int(gd.cell[0]) - int(t.cell[0])), absi(int(gd.cell[1]) - int(t.cell[1]))) <= 1:
			near.append(i)
	if not near.is_empty():
		box.add_child(tb._heading("On the ground here"))
		for i in near:
			var gd: Dictionary = tb.state.ground[i]
			var hr := HBoxContainer.new()
			hr.add_child(_label("%d× %s (put down by %s)" % [int(gd.n), _name(str(gd.item)), str(gd.by)]))
			var ii: int = i
			hr.add_child(tb._button("Pick up", func(): send(t, {"act": "pick", "index": ii})))
			box.add_child(hr)
	var bottom := HBoxContainer.new()
	bottom.add_child(tb._button("Close", tb._close_modal))
	v.add_child(bottom)


func _label(s: String) -> Label:
	var l := Label.new()
	l.text = s
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.clip_text = true
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	return l


func _row(box: VBoxContainer, t: Dictionary, ch: Character, g: Dictionary, eq: Dictionary, worn: Dictionary) -> void:
	var id := str(g.item)
	var uid := str(g.uid)
	var rec: Dictionary = g.rec
	var s := Inventory.spec(id)
	var marks := Inventory.marks(ch, id, rec, int(g.n))
	if uid == "" and eq.values().has(id):
		marks.push_front("equipped")
	var hr := HBoxContainer.new()
	var l := _label("%d× %s%s" % [int(g.n), _name(id), ("   [" + " · ".join(marks) + "]") if not marks.is_empty() else ""])
	var it: Dictionary = tb.rd.find("items", "itemId", id)
	l.tooltip_text = CharacterBuilder.text_of(it, "description").get_slice("Crafting:", 0).strip_edges().left(900) + \
		(("\n\nGM: " + str(s.gm)) if str(s.get("gm", "")) != "" else "")
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	hr.add_child(l)
	var add := func(text: String, m: Dictionary):
		var mm := m.duplicate()
		mm.item = id
		mm.uid = uid
		hr.add_child(tb._button(text, func(): send(t, mm)))
	if bool(s.get("gm_run", false)) and str(s.get("activation", "")) != "":
		add.call("Use", {"act": "use"})
	var slot := str(s.get("slot", ""))
	if slot != "" and uid == "":
		var on: bool = eq.values().has(id) or worn.values().has(id)
		add.call("Unequip" if on else "Equip", {"act": "unequip" if on else "equip"})
	if not Inventory.shell_of(id).is_empty() and Inventory.loaded(ch, rec) < Inventory.shell_cap(ch, rec):
		add.call("Reload", {"act": "reload"})
		if not tb.is_client():
			add.call("Spend shell (GM)", {"act": "spend_shell"})
	if bool(s.get("element", false)) and str(rec.get("element", "")) == "":
		hr.add_child(tb._button("Element…", func(): _element_dialog(t, id, uid, int(g.n))))
	if str(rec.get("in", "")) != "":
		add.call("Take out%s" % (" (4 AP)" if tb.in_combat() and str(rec.in) == "pack" else ""), {"act": "take_out"})
	else:
		for w in Inventory.STOW:
			if Inventory.can_stow(ch, tb.rd, id, w).ok and not (tb.in_combat() and w == "pack"):
				add.call({"pack": "To pack", "rig": "To rig", "kit": "To kit"}[w], {"act": "stow", "where": w})
	if not tb.in_combat():
		add.call("Drop", {"act": "drop", "n": 1})
		hr.add_child(tb._button("Sell…", func(): sell_dialog(t, id, uid, int(g.n))))
	if not tb.is_client():
		add.call("+1 (GM)", {"act": "gm_add", "n": 1})
		add.call("−1 (GM)", {"act": "gm_remove", "n": 1})
	box.add_child(hr)
	# a container lists what is in it
	var holds := {"backpack": "pack", "winged-backpack": "pack", "alchemy-rig": "rig", "alchemy-rig--deluxe-": "rig", "adventurer-s-kit": "kit"}
	if holds.has(id) or id == "fuel-cartridge-pack":
		var inside := []
		if id == "fuel-cartridge-pack":
			for sid in Inventory.SHELL_ITEMS.values():
				if int(ch.items.get(sid, 0)) > 0:
					inside.append("%d× %s" % [int(ch.items[sid]), _name(sid)])
		else:
			for r in Inventory.records(ch):
				if str(r.get("in", "")) == str(holds[id]) and int(r.n) > 0:
					inside.append("%d× %s" % [int(r.n), _name(str(r.item))])
		var il := _label("      holds: " + (", ".join(inside) if not inside.is_empty() else "nothing"))
		il.modulate = Color(1, 1, 1, 0.75)
		box.add_child(il)


func _element_dialog(t: Dictionary, id: String, uid: String, n: int) -> void:
	var v: VBoxContainer = tb._open_modal("%s: which element?" % _name(id))
	v.add_child(tb._rich("The element is fixed when it is bought or crafted; it can't be changed later."))
	var hr := HBoxContainer.new()
	for el in ELEMENTS:
		var e: String = el
		hr.add_child(tb._button(e.capitalize(), func(): send(t, {"act": "element", "item": id, "uid": uid, "element": e, "n": n})))
	v.add_child(hr)
	v.add_child(tb._button("Cancel", func(): open(t)))


## The sell window (owner ruling 2026-11-15): the standard price is shown for reference only, and
## nothing is paid until the price it sold for is typed.
func sell_dialog(t: Dictionary, id: String, uid: String, have: int, back := true) -> void:
	var v: VBoxContainer = tb._open_modal("Sell %s" % _name(id))
	var ref := Inventory.reference_price(tb.rd, id)
	v.add_child(tb._rich("%s has %d.   Standard price: [b]%d Clim each[/b] (reference only: nothing sells by itself)." % [t.name, have, ref]))
	var hr := HBoxContainer.new()
	var nl := Label.new()
	nl.text = "How many"
	hr.add_child(nl)
	var n := SpinBox.new()
	n.min_value = 1
	n.max_value = maxi(1, have)
	n.value = 1
	hr.add_child(n)
	var pl := Label.new()
	pl.text = "   It sold for (Clim)"
	hr.add_child(pl)
	var price := LineEdit.new()
	price.placeholder_text = "type the price"
	price.custom_minimum_size = Vector2(160, 0)
	hr.add_child(price)
	v.add_child(hr)
	var b2 := HBoxContainer.new()
	var ok: Button = tb._button("Sell", func(): send(t, {"act": "sell", "item": id, "uid": uid, "n": int(n.value), "price": price.text.strip_edges()}))
	ok.disabled = true
	price.text_changed.connect(func(s): ok.disabled = not s.strip_edges().is_valid_int() or int(s) < 0)
	b2.add_child(ok)
	b2.add_child(tb._button("Cancel", func(): open(t) if back else tb._close_modal()))
	v.add_child(b2)


func sell_material_dialog(t: Dictionary, mat: String, have: int) -> void:
	var v: VBoxContainer = tb._open_modal("Sell %s" % mat)
	v.add_child(tb._rich("%s has %d units.   Reference: %s (rulebook market average; nothing sells by itself)." % [t.name, have,
		"4 units for 1 Clim" if mat == "Junk" else "2 units for 1 Clim"]))
	var hr := HBoxContainer.new()
	var n := SpinBox.new()
	n.min_value = 1
	n.max_value = maxi(1, have)
	n.value = have
	hr.add_child(n)
	var price := LineEdit.new()
	price.placeholder_text = "it sold for (Clim)"
	price.custom_minimum_size = Vector2(180, 0)
	hr.add_child(price)
	v.add_child(hr)
	var ok: Button = tb._button("Sell", func():
		var r := act(t, {"act": "sell_material", "material": mat, "units": int(n.value), "price": price.text.strip_edges()}, true) if not tb.is_client() else {}
		if tb.is_client():
			tb.net.intent({"what": "inv", "id": int(t.id), "act": "sell_material", "material": mat, "units": int(n.value), "price": price.text.strip_edges()})
		elif not r.ok:
			tb._log("[color=#%s]%s[/color]" % [tb.C_BAD.to_html(false), str(r.why)])
		tb._close_modal()
		tb.gm.refresh())
	ok.disabled = true
	price.text_changed.connect(func(s): ok.disabled = not s.strip_edges().is_valid_int() or int(s) < 0)
	v.add_child(ok)
	v.add_child(tb._button("Cancel", tb._close_modal))
