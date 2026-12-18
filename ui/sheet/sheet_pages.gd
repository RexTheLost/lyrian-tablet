class_name SheetPages
extends RefCounted
## Printable character sheets (the Sheet Maker): page 1 holds every field a character has, the
## optional extra pages hold the full text of each ability and item. Pages are laid out with the
## game's own fonts, drawn in an off-screen viewport and saved as a PDF (PdfWriter).
## Styles: "parchment" (the game's look) or "ink" (black lines on white, cheap to print).
## A blank sheet uses the same layout with empty boxes to fill in by hand.

const DPI := 200.0
const LETTER_PX := Vector2i(1700, 2200)      # 8.5 x 11 in at 200 dpi
const A4_PX := Vector2i(1654, 2339)          # 210 x 297 mm at 200 dpi
const MARGIN := 70

var style := "parchment"        # parchment | ink
var long := true                # true: summary + ability / item pages; false: one page
var paper := "letter"           # letter | a4

var ink := Color("3a2814")
var dim := Color("7a6446")
var accent := Color("8a5a1e")
var box_bg := Color(0.94, 0.886, 0.75, 0.55)
var box_edge := Color("8c622d")
var f_head: Font
var f_body: Font
var f_bold: Font
var f_italic: Font


func _init(style_ := "parchment", long_ := true, paper_ := "letter") -> void:
	style = style_
	long = long_
	paper = paper_
	if style == "ink":
		ink = Color.BLACK
		dim = Color(0.3, 0.3, 0.3)
		accent = Color.BLACK
		box_bg = Color(1, 1, 1, 0)
		box_edge = Color.BLACK
	f_head = UiTheme.font("Cinzel", 700)
	f_body = UiTheme.font("Alegreya", 400)
	f_bold = UiTheme.font("Alegreya", 700)
	var it := FontVariation.new()
	it.base_font = load(UiTheme.UI + "fonts/Alegreya-Italic.ttf")
	f_italic = it


func page_px() -> Vector2i:
	return A4_PX if paper == "a4" else LETTER_PX


func page_pt() -> Vector2:
	return PdfWriter.A4 if paper == "a4" else PdfWriter.LETTER


# ================================================================ the data on a sheet

## Everything printed, as plain strings. `b` = null gives a blank sheet.
static func sheet_data(b: CharacterBuilder, keep := {}) -> Dictionary:
	var d := {"blank": b == null}
	var ch: Character = b.build() if b != null else null
	var v := func(x) -> String: return "" if ch == null else str(x)
	d.name = v.call(ch.name if ch else "")
	d.race = v.call(ch.race_name if ch else "")
	d.subrace = v.call(ch.subrace_name if ch else "")
	d.clan = v.call(ch.clan_name if ch else "")
	d.size = v.call(ch.size if ch else "")
	d.spirit_core = v.call(ch.spirit_core if ch else "")
	d.exp_unspent = v.call(ch.exp_unspent if ch else "")
	d.ip = v.call(ch.ip if ch else "")
	d.clim = v.call(ch.clim if ch else "")
	d.ruleset = v.call(ch.ruleset if ch else "")
	d.main = []
	for s in RulesConst.MAIN_STATS:
		d.main.append([s.capitalize(), v.call(ch.stat(s) if ch else "")])
	d.sub = []
	for s in RulesConst.SUB_STATS:
		d.sub.append([s.capitalize(), v.call(ch.stat(s) if ch else "")])
	d.derived = []
	if ch:
		d.derived = [["HP", ch.max_hp()], ["Mana", ch.max_mana()], ["AP", ch.max_ap()], ["RP", ch.max_rp()],
			["Guard", ch.guard()], ["Guard (Blocking)", ch.block_guard()], ["Evasion", ch.evasion()], ["Evasion (Dodging)", ch.evasion() + 13],
			["Potency", ch.potency()], ["Save", "+%d" % ch.save_bonus()], ["Initiative", "%+d" % ch.initiative()], ["Speed", "%d ft" % ch.speed()],
			["Burden limit", ch.burden_limit], ["Size", ch.size]]
	else:
		for l in ["HP", "Mana", "AP", "RP", "Guard", "Guard (Blocking)", "Evasion", "Evasion (Dodging)", "Potency", "Save", "Initiative", "Speed", "Burden limit", "Size"]:
			d.derived.append([l, ""])
	d.skills = []
	for sk in RulesConst.SKILLS:
		d.skills.append({"name": sk, "sub": str(RulesConst.SKILLS[sk]),
			"ranks": v.call(int(ch.skills.get(sk, 0)) if ch else ""), "total": v.call("%+d" % ch.skill_total(sk) if ch else "")})
	d.other_skills = []
	if ch:
		for sk in ch.skills:
			if not RulesConst.SKILLS.has(sk):
				d.other_skills.append([str(sk), str(ch.skills[sk])])
		for discipline in ch.transmuter_points:
			d.other_skills.append(["Transmuter: " + str(discipline), "+%d (Transmuter abilities only)" % int(ch.transmuter_points[discipline])])
	d.expertises = []
	if ch:
		for k in ch.expertises:
			d.expertises.append([str(k), "+%d" % Character.expertise_value(ch.expertises[k])])
	d.classes = []
	d.breakthroughs = []
	d.items = []
	d.abilities = []
	d.item_texts = []
	d.attacks = []
	if b != null:
		var profile := Combat.character_profile(ch, b.rd)
		for w in profile.weapons:
			var title := str(w.get("wand_name", w.name)) + ((" · ranged" if w.ranged else " · melee") if w.has("switch_slot") else "")
			var row := {"name": title, "reach": int(w.range) if w.ranged else int(w.reach), "throw_range": Combat.THROWN_RANGE,
				"props": Combat.WeaponGroups.summary(w)}
			if w.has("wand_key"):
				row.built_in = w.built_in.duplicate()
				d.item_texts.append({"name": title + " · Magic Blast", "meta": "0 AP",
					"body": "Built-in elements: %s. You may also fire an element you have mastered." % ", ".join(w.built_in)})
			for kind in ["light", "heavy", "precise", "thrown_light", "thrown_heavy"]:
				row[kind] = Combat.base_attack_numbers(profile, kind, w)
			d.attacks.append(row)
		for c in b.classes:
			d.classes.append([str(b.class_data(c.id).get("name", c.id)), "%d / 8" % int(c.steps)])
		for id in b.breakthroughs:
			d.breakthroughs.append(str(b.breakthrough(id).get("name", id)))
		# PRIVATE BUILD (inventory): grouped by kind, one line per group of copies with its marks
		# (crafted mods, element, uses left, loaded shells, where it is stowed), and a burden line
		# (the built character's items: bought in the creator AND given by the GM since; the stock sheet
		# printed only the creator's)
		var inv_x := {"items": ch.items, "inventory": keep.get("inventory", {}), "crafted": keep.get("crafted", [])}
		var rows := {}
		var eq_now := CharacterBuilder.EquipmentSlots.resolve(ch.equipped, ch.items, b.rd)
		for g in Inventory.groups(inv_x):
			var it := b.item(str(g.item))
			var kind := str(Inventory.spec(str(g.item)).get("kind", "other"))
			var marks := Inventory.marks(inv_x, str(g.item), g.rec, int(g.n))
			if str(g.uid) == "" and eq_now.values().has(str(g.item)):
				marks.push_front("equipped")
			if not rows.has(kind):
				rows[kind] = []
			rows[kind].append(["%d×" % int(g.n), str(it.get("name", g.item)) + ((" (%s)" % ", ".join(marks)) if not marks.is_empty() else "")])
		for kind in Inventory.KIND_ORDER:
			if rows.has(kind):
				d.items.append(["", "— %s —" % Inventory.kind_label(kind)])
				d.items.append_array(rows[kind])
		for id in ch.items:
			var it := b.item(id)
			d.item_texts.append({"name": str(it.get("name", id)), "meta": _item_meta(it), "body": _clean(CharacterBuilder.text_of(it, "description"))})
		if not ch.items.is_empty():
			var carried := CharacterBuilder.from_dict(ch.to_dict(), b.rd).burden()      # as the table counts it (combat.gd burden_of)
			var relief := Inventory.burden_relief(inv_x, b.rd, keep.get("materials", {}))
			d.items.append(["", "Burden %d / %d%s" % [carried - int(relief.relief), ch.burden_limit, (" (" + "; ".join(relief.lines) + ")") if not (relief.lines as Array).is_empty() else ""]])
		for id in ch.abilities:
			d.abilities.append(_ability(b.rd, str(id)))
	d.proficiencies = ", ".join(ch.proficiencies) if ch else ""
	d.languages = ", ".join(ch.languages) if ch else ""
	d.injuries = []
	for inj in keep.get("injuries", []):
		d.injuries.append(str(inj.get("name", "")))
	return d


static func _clean(t: String) -> String:
	t = t.replace("�", "’").strip_edges()
	var re := RegEx.new()
	re.compile("<[^>]*>")
	return re.sub(t, "", true)


static func _item_meta(it: Dictionary) -> String:
	var m := []
	for k in [["type", ""], ["price", " Clim"], ["burden", " burden"]]:
		if str(it.get(k[0], "")) != "":
			m.append(str(it[k[0]]) + k[1])
	return "  ·  ".join(m)


static func _ability(rd: RulesData, id: String) -> Dictionary:
	var a := rd.by_index(id)
	if a.is_empty():
		return {"name": id, "meta": "", "body": ""}
	var cost := []
	for k in [["apCost", "AP"], ["rpCost", "RP"], ["manaCost", "Mana"]]:
		if str(a.get(k[0], "")) != "":
			cost.append("%s %s" % [a[k[0]], k[1]])
	var meta := []
	if not cost.is_empty():
		meta.append(", ".join(cost))
	if str(a.get("range", "")) != "":
		meta.append(str(a.range))
	if str(a.get("keywords", "")) != "":
		meta.append(str(a.keywords).replace(",", ", "))
	var body := _clean(CharacterBuilder.text_of(a, "description"))
	if body == "":
		var parts := []
		for k in ["benefit1", "benefit2", "benefit3", "benefit4"]:
			var p := _clean(CharacterBuilder.text_of(a, k))
			if p != "":
				parts.append(p)
		body = "\n".join(parts)
	if not str(a.get("requirement", "")).strip_edges() in ["", "-", "None"]:
		body = "Requires: %s\n%s" % [_clean(CharacterBuilder.text_of(a, "requirement")), body]
	return {"name": str(a.name), "meta": "  ·  ".join(meta), "short": ", ".join(cost), "body": body}


# ================================================================ building blocks

func _label(t: String, size: int, font: Font = null, col := Color(-1, 0, 0)) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_override("font", font if font else f_body)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col if col.r >= 0 else ink)
	return l


func _box(parent: Control, title := "", fill := true) -> VBoxContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = box_bg if fill else Color(0, 0, 0, 0)
	sb.border_color = box_edge
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8 if style == "parchment" else 2)
	sb.set_content_margin_all(12)
	p.add_theme_stylebox_override("panel", sb)
	parent.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	p.add_child(v)
	if title != "":
		v.add_child(_label(title.to_upper(), 24, f_head, accent))
	return v


## A labelled field: small caps label above, the value on a line (or an empty line to write on).
func _field(parent: Control, label: String, value: String, min_w := 0, big := false) -> void:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if min_w > 0:
		v.custom_minimum_size.x = min_w
	parent.add_child(v)
	v.add_child(_label(label.to_upper(), 17, f_head, dim))
	var val := _label(value, 40 if big else 28, f_bold)
	val.custom_minimum_size.y = 52 if big else 40
	val.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(val)
	var line := ColorRect.new()
	line.color = box_edge
	line.custom_minimum_size.y = 2
	v.add_child(line)


## A big stat square: the number in a box, the name under it.
func _stat(parent: Control, label: String, value: String) -> void:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(v)
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.35) if style == "parchment" else Color.WHITE
	sb.border_color = box_edge
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(10 if style == "parchment" else 2)
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size = Vector2(0, 86)
	v.add_child(p)
	var n := _label(value, 46, f_bold)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	p.add_child(n)
	var l := _label(label.to_upper(), 17, f_head, dim)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(l)


## A row: label on the left, value on the right, a thin line under it.
func _row(parent: Control, label: String, value: String, size := 22, label_font: Font = null) -> void:
	var h := HBoxContainer.new()
	parent.add_child(h)
	var l := _label(label, size, label_font)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	h.add_child(l)
	var r := _label(value, size, f_bold)
	r.custom_minimum_size.x = 90
	r.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(r)
	var line := ColorRect.new()
	line.color = Color(box_edge, 0.35)
	line.custom_minimum_size.y = 1
	parent.add_child(line)


func _text(parent: Control, t: String, size := 21, font: Font = null) -> Label:
	var l := _label(t, size, font)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(l)
	return l


func _wrap(t: String, size := 21) -> Label:
	var l := _label(t, size)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


## Empty writing lines (blank sheets, notes).
func _lines(parent: Control, n: int, h := 40) -> void:
	for i in n:
		var c := Control.new()
		c.custom_minimum_size.y = h - 2
		parent.add_child(c)
		var line := ColorRect.new()
		line.color = Color(box_edge, 0.45)
		line.custom_minimum_size.y = 2
		parent.add_child(line)


func _page_root(n_page: int, n_pages: int, d: Dictionary) -> Array:
	var sz := page_px()
	var page := Control.new()
	page.size = sz
	page.custom_minimum_size = sz
	if style == "parchment":
		var bg := TextureRect.new()      # warm paper, a little darker toward the edges
		var gt := GradientTexture2D.new()
		var gr := Gradient.new()
		gr.set_color(0, Color("f3e6c6"))
		gr.set_color(1, Color("e2cc9c"))
		gt.gradient = gr
		gt.fill = GradientTexture2D.FILL_RADIAL
		gt.fill_from = Vector2(0.5, 0.5)
		gt.fill_to = Vector2(1.15, 1.15)
		gt.width = 256
		gt.height = 256
		bg.texture = gt
		bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg.stretch_mode = TextureRect.STRETCH_SCALE
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		page.add_child(bg)
		var frame := Panel.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0, 0, 0, 0)
		sb.border_color = Color("8a5a1e")
		sb.set_border_width_all(5)
		sb.set_corner_radius_all(14)
		frame.add_theme_stylebox_override("panel", sb)
		frame.set_anchors_preset(Control.PRESET_FULL_RECT)
		frame.offset_left = 34
		frame.offset_top = 34
		frame.offset_right = -34
		frame.offset_bottom = -34
		page.add_child(frame)
	else:
		var bg := ColorRect.new()
		bg.color = Color.WHITE
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		page.add_child(bg)
	var v := VBoxContainer.new()
	v.position = Vector2(MARGIN, MARGIN)
	v.size = Vector2(sz.x - 2 * MARGIN, 0)
	v.custom_minimum_size.x = sz.x - 2 * MARGIN
	v.add_theme_constant_override("separation", 14)
	page.add_child(v)
	var foot := _label("Angel's Sword  ·  %s  ·  page %d of %d%s" % [
		str(d.get("name", "")) if str(d.get("name", "")) != "" else "Character sheet", n_page, n_pages,
		("  ·  rules " + str(d.ruleset)) if str(d.get("ruleset", "")) != "" else ""], 17, f_head, dim)
	foot.position = Vector2(MARGIN, sz.y - MARGIN + 6)
	page.add_child(foot)
	return [page, v]


# ================================================================ page 1: every field

func _summary(d: Dictionary, n_pages: int) -> Array:
	var pr := _page_root(1, n_pages, d)
	var v: VBoxContainer = pr[1]
	var blank := bool(d.blank)
	# title + identity
	var title := HBoxContainer.new()
	v.add_child(title)
	var t := _label("ANGEL'S SWORD", 30, f_head, accent)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_child(t)
	title.add_child(_label("Character Sheet", 30, f_italic, dim))
	var id := HBoxContainer.new()
	id.add_theme_constant_override("separation", 22)
	v.add_child(id)
	_field(id, "Name", str(d.name), 640, true)
	_field(id, "Race", str(d.race), 300, true)
	_field(id, "Subrace / Clan", " / ".join([str(d.subrace), str(d.clan)].filter(func(x): return x != "")), 300, true)
	var xp := HBoxContainer.new()
	xp.add_theme_constant_override("separation", 22)
	v.add_child(xp)
	_field(xp, "Spirit Core (EXP spent)", str(d.spirit_core))
	_field(xp, "Unspent EXP", str(d.exp_unspent))
	_field(xp, "Interlude Points", str(d.ip))
	_field(xp, "Clim", str(d.clim))
	_field(xp, "Size", str(d.size))
	# two columns
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 18)
	v.add_child(cols)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 14)
	left.custom_minimum_size.x = 640
	cols.add_child(left)
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 14)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(right)
	var ms := _box(left, "Main stats")
	var mrow := HBoxContainer.new()
	mrow.add_theme_constant_override("separation", 12)
	ms.add_child(mrow)
	for s in d.main:
		_stat(mrow, s[0], s[1])
	var ss := _box(left, "Sub stats")
	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 10)
	ss.add_child(srow)
	for s in d.sub:
		_stat(srow, s[0], s[1])
	var cb := _box(left, "Combat")
	var cg := GridContainer.new()
	cg.columns = 2
	cg.add_theme_constant_override("h_separation", 24)
	cb.add_child(cg)
	for r in d.derived:
		var cell := VBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.add_theme_constant_override("separation", 0)
		cg.add_child(cell)
		_row(cell, str(r[0]), str(r[1]))
	var tr := _box(left, "In play")
	for l in ["Current HP", "Current Mana", "Temporary HP", "Conditions"]:
		_row(tr, l, "")
	var ij := _box(left, "Injuries")
	if d.injuries.is_empty():
		_lines(ij, 2, 36)
	else:
		for n in d.injuries:
			_text(ij, "• " + str(n))
	if not blank:
		var attacks := _box(left, "Attacks")
		var rows: Array = d.get("attacks", [])
		for entry in rows.slice(0, 3):
			_text(attacks, "%s  ·  %d ft" % [entry.name, entry.reach], 20)
			_text(attacks, "Light %+d / %s   Heavy %+d / %s   Precise %+d / %s" % [
				entry.light.accuracy, entry.light.damage, entry.heavy.accuracy, entry.heavy.damage,
				entry.precise.accuracy, entry.precise.damage], 18)
			if entry.name != "Unarmed":
				_text(attacks, "Throw %d ft: light %+d / %s   heavy %+d / %s" % [
					entry.throw_range, entry.thrown_light.accuracy, entry.thrown_light.damage,
					entry.thrown_heavy.accuracy, entry.thrown_heavy.damage], 18)
			if str(entry.get("props", "")) != "":
				_text(attacks, str(entry.props), 16)
		if rows.size() > 3:
			_text(attacks, "%d more weapon profiles%s" % [rows.size() - 3, " in the following pages" if long else ""], 18)
	if blank and not long:
		var lab := _box(left, "Abilities")      # a one-page blank sheet: abilities fill the space here
		_lines(lab, 5, 38)
	# skills
	var sk := _box(right, "Skills")
	var head := HBoxContainer.new()
	sk.add_child(head)
	var hl := _label("Skill  (d20 + sub stat + skill + best expertise)", 16, f_head, dim)
	hl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(hl)
	var hr := _label("RANKS   TOTAL", 16, f_head, dim)
	head.add_child(hr)
	for sub in RulesConst.SUB_STATS:
		sk.add_child(_label(sub.capitalize(), 20, f_head, accent))
		for s in d.skills:
			if s.sub != sub:
				continue
			var h := HBoxContainer.new()
			sk.add_child(h)
			var nl := _label("   " + str(s.name), 21)
			nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			h.add_child(nl)
			var rk := _label(str(s.ranks), 21, f_body)
			rk.custom_minimum_size.x = 70
			rk.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			h.add_child(rk)
			var tt := _label(str(s.total), 21, f_bold)
			tt.custom_minimum_size.x = 80
			tt.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			h.add_child(tt)
			if blank:
				var sl := ColorRect.new()
				sl.color = Color(box_edge, 0.3)
				sl.custom_minimum_size.y = 1
				sk.add_child(sl)
	var ex := _box(right, "Expertises (each point counts double)")
	if d.expertises.is_empty():
		_lines(ex, 3 if blank else 1, 34)
	else:
		for e in d.expertises:
			_row(ex, str(e[0]), str(e[1]), 21)
	var ar := _box(right, "Artisan & gathering skills")
	if d.other_skills.is_empty():
		_lines(ar, 2 if blank else 1, 34)
	else:
		for e in d.other_skills:
			_row(ar, str(e[0]), str(e[1]), 21)
	# classes, breakthroughs, gear
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 18)
	v.add_child(row2)
	var cl := _box(row2, "Classes")
	cl.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if d.classes.is_empty():
		_lines(cl, 3 if blank else 1, 34)
	for c in d.classes:
		_row(cl, str(c[0]), str(c[1]), 21)
	var bt := _box(row2, "Breakthroughs")
	bt.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if d.breakthroughs.is_empty():
		_lines(bt, 3 if blank else 1, 34)
	else:
		_text(bt, ", ".join(d.breakthroughs), 21)
	var eq := _box(row2, "Equipment")
	eq.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if d.items.is_empty():
		_lines(eq, 3 if blank else 1, 34)
	for it in d.items:
		_text(eq, ("%s %s" % [it[0], it[1]]).strip_edges(), 21)
	var pl := _box(v, "")
	var pr1 := HBoxContainer.new()
	pl.add_child(pr1)
	pr1.add_child(_label("PROFICIENCIES  ", 18, f_head, accent))
	if blank:
		_lines(pl, 1, 30)
	else:
		pr1.add_child(_wrap(str(d.proficiencies) if str(d.proficiencies) != "" else "—", 20))
	var lr := HBoxContainer.new()
	pl.add_child(lr)
	lr.add_child(_label("LANGUAGES  ", 18, f_head, accent))
	if blank:
		_lines(pl, 1, 30)
	else:
		lr.add_child(_wrap(str(d.languages) if str(d.languages) != "" else "—", 20))
	# abilities: names and costs (the full text is on the ability pages)
	if blank:
		return pr      # blank: abilities are in the left column (one page) or on their own ruled page
	var ab := _box(v, "Abilities" + ("  (full text on the following pages)" if long and not d.abilities.is_empty() else ""))
	ab.name = "Abilities"
	if blank:
		_lines(ab, 2, 36)
		return pr
	else:
		var g := GridContainer.new()
		g.name = "AbilityGrid"
		g.columns = 3
		g.add_theme_constant_override("h_separation", 20)
		ab.add_child(g)
		for a in d.abilities:
			var l := _label("• %s%s" % [a.name, ("  (%s)" % a.short) if str(a.get("short", "")) != "" else ""], 19)
			l.custom_minimum_size.x = (page_px().x - 2 * MARGIN - 70) / 3
			l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			g.add_child(l)
	var nb := _box(v, "Notes")
	nb.name = "Notes"
	_lines(nb, 2, 36)
	return pr


## A blank full sheet's second page: ruled rows for abilities, then notes.
func _blank_abilities(d: Dictionary) -> Array:
	var pr := _page_root(2, 2, d)
	var v: VBoxContainer = pr[1]
	var ab := _box(v, "Abilities")
	var head := HBoxContainer.new()
	ab.add_child(head)
	for c in [["Name", 380], ["Cost", 170], ["Range", 150], ["Effect / notes", 0]]:
		var l := _label(str(c[0]).to_upper(), 17, f_head, dim)
		l.custom_minimum_size.x = c[1]
		if int(c[1]) == 0:
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(l)
	_lines(ab, 24, 54)
	var nb := _box(v, "Notes")
	_lines(nb, 8, 44)
	return pr


# ================================================================ render

## Draws every page and returns the images (await this).
func render(host: Node, d: Dictionary) -> Array[Image]:
	var sz := page_px()
	var vp := SubViewport.new()
	vp.size = sz
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.gui_disable_input = true
	host.add_child(vp)
	var out: Array[Image] = []
	var details: Array = []
	if long and not bool(d.blank):
		for a in d.abilities:
			details.append(a)
		if d.get("attacks", []).size() > 3:
			details.append({"heading": "Additional weapon profiles"})
			for e in d.attacks.slice(3):
				var body := "Light %+d / %s   Heavy %+d / %s   Precise %+d / %s" % [e.light.accuracy,
					e.light.damage, e.heavy.accuracy, e.heavy.damage, e.precise.accuracy, e.precise.damage]
				if e.name != "Unarmed":
					body += "\nThrow %d ft: light %+d / %s   heavy %+d / %s" % [e.throw_range,
						e.thrown_light.accuracy, e.thrown_light.damage, e.thrown_heavy.accuracy, e.thrown_heavy.damage]
				if str(e.get("props", "")) != "":
					body += "\n" + str(e.props)
				details.append({"name": e.name, "meta": "%d ft" % int(e.reach), "body": body})
		if not d.item_texts.is_empty():
			details.append({"heading": "Items"})
			for it in d.item_texts:
				details.append(it)
	# page 1 (fit the ability list: drop names from the end until it fits)
	var pr := _summary(d, 1)
	var page: Control = pr[0]
	var col: VBoxContainer = pr[1]
	vp.add_child(page)
	await _settle(host)
	var grid: GridContainer = col.find_child("AbilityGrid", true, false)
	# The content column starts below the top margin. Its budget ends above the actual footer.
	var footer: Label = page.get_child(-1)
	var limit := footer.position.y - col.position.y - 12.0
	if col.get_combined_minimum_size().y > limit:
		var notes: Control = col.find_child("Notes", true, false)
		if notes:
			notes.get_parent().queue_free()
			await _settle(host)
	# A one-page sheet can compact a little to keep names. On full sheets the following
	# pages already carry each ability in full. Measure the overflow label inside its grid.
	var summary_limit := limit if long else limit / 0.92
	if grid and col.get_combined_minimum_size().y > summary_limit and grid.get_child_count() > 0:
		var original_count := grid.get_child_count()
		var dropped := 0
		var more := _label("", 19, f_italic, dim)
		while dropped < original_count and col.get_combined_minimum_size().y > summary_limit:
			if more.get_parent():
				grid.remove_child(more)
			for i in mini(grid.columns, grid.get_child_count()):
				var entry := grid.get_child(-1)
				grid.remove_child(entry)
				entry.free()
				dropped += 1
			if dropped == original_count and long:
				more.text = "See the following pages for all %d abilities." % dropped
			else:
				more.text = "… and %d more%s" % [dropped, " (see the ability pages)" if long else ""]
			grid.add_child(more)
			await _settle(host)
	_fit_body(col, limit)
	# detail pages
	var detail_pages: Array = []
	var cur: Control = null
	var cur_v: VBoxContainer = null
	var dvp := SubViewport.new()
	dvp.size = sz
	dvp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	host.add_child(dvp)
	var n := 0
	for e in details:
		if cur == null:
			var p2 := _page_root(0, 0, d)
			cur = p2[0]
			cur_v = p2[1]
			dvp.add_child(cur)
			cur_v.add_child(_label("ABILITIES" if n == 0 else "ABILITIES & ITEMS (continued)", 28, f_head, accent))
		var block := _detail_block(e)
		cur_v.add_child(block)
		await _settle(host)
		if cur_v.get_combined_minimum_size().y > limit and cur_v.get_child_count() > 2:
			cur_v.remove_child(block)
			dvp.remove_child(cur)
			detail_pages.append(cur)
			var p3 := _page_root(0, 0, d)
			cur = p3[0]
			cur_v = p3[1]
			dvp.add_child(cur)
			cur_v.add_child(_label("ABILITIES & ITEMS (continued)", 28, f_head, accent))
			cur_v.add_child(block)
			await _settle(host)
		n += 1
	if cur != null:
		dvp.remove_child(cur)
		detail_pages.append(cur)
	dvp.queue_free()
	var total := 1 + detail_pages.size() + (1 if bool(d.blank) and long else 0)
	_set_footer(page, d, 1, total)
	await _settle(host)
	out.append(await _grab(vp, host))
	page.queue_free()
	for i in detail_pages.size():
		var dp: Control = detail_pages[i]
		_fit_body(dp.get_child(-2), limit)
		_set_footer(dp, d, i + 2, total)
		vp.add_child(dp)
		await _settle(host)
		out.append(await _grab(vp, host))
		dp.queue_free()
	if bool(d.blank) and long:
		var bp := _blank_abilities(d)
		_set_footer(bp[0], d, 2, 2)
		vp.add_child(bp[0])
		await _settle(host)
		_fit_body(bp[1], limit)
		out.append(await _grab(vp, host))
		(bp[0] as Control).queue_free()
	vp.queue_free()
	return out


## Oversized rows or long text may still exceed a single page after normal pagination.
## Scale only that page's content; the frame and footer keep their paper positions.
func _fit_body(body: VBoxContainer, limit: float) -> void:
	var height := body.get_combined_minimum_size().y
	if height > limit:
		var factor := limit / height
		body.scale = Vector2(factor, factor)
		body.position.x = (page_px().x - body.size.x * factor) * 0.5


func _detail_block(e: Dictionary) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	if e.has("heading"):
		v.add_child(_label(str(e.heading).to_upper(), 26, f_head, accent))
		return v
	var h := HBoxContainer.new()
	v.add_child(h)
	h.add_child(_label(str(e.name), 25, f_bold))
	if str(e.get("meta", "")) != "":
		var m := _label("   " + str(e.meta), 19, f_italic, dim)
		m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		m.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		h.add_child(m)
	if str(e.get("body", "")) != "":
		_text(v, str(e.body), 20)
	var line := ColorRect.new()
	line.color = Color(box_edge, 0.4)
	line.custom_minimum_size.y = 1
	v.add_child(line)
	return v


func _set_footer(page: Control, d: Dictionary, i: int, total: int) -> void:
	var foot: Label = page.get_child(page.get_child_count() - 1)
	foot.text = "Angel's Sword  ·  %s  ·  page %d of %d%s" % [
		str(d.get("name", "")) if str(d.get("name", "")) != "" else "Character sheet", i, total,
		("  ·  rules " + str(d.ruleset)) if str(d.get("ruleset", "")) != "" else ""]


func _settle(host: Node) -> void:
	for i in 2:
		await host.get_tree().process_frame


func _grab(vp: SubViewport, host: Node) -> Image:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	return vp.get_texture().get_image()


## Render and save a PDF. Returns "" or an error message.
## `sheet` (a character file's data) rides along as the PDF's character.json attachment, so the
## PDF can be imported back into the creator (CharImport).
func save_pdf(host: Node, d: Dictionary, path: String, sheet := {}) -> String:
	var imgs := await render(host, d)
	var pdf := PdfWriter.new()
	for img in imgs:
		pdf.add_image_page(img, page_pt())
	if not sheet.is_empty():
		pdf.attach_file("%s.json" % (str(sheet.get("name", "character")) if str(sheet.get("name", "")) != "" else "character"),
			JSON.stringify(sheet, "\t").to_utf8_buffer(), "application/json",
			"Lyrian Tablet character: open it with the creator's Open / import", true)
	var err := pdf.save(path)
	return "" if err == OK else "Couldn't write %s (error %d)." % [path, err]
