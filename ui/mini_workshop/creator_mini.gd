class_name CreatorMini
extends VBoxContainer
## PRIVATE PROTOTYPE (not the author's code; Claude Opus, 2026-12-17). The character creator's mini: a live preview
## beside the steps, the "3D mini" row on the Review step, and the automatic starting mini.
## The creator (ui/creator/creator.gd, the author's file) calls only four things, each one marked line:
##   CreatorMini.attach(self, root)   the preview column, right of the steps (folds away on short screens)
##   CreatorMini.changed(self)        after every change (_refresh): rebuilds only when the mini really changed
##   CreatorMini.row(self, nc)        the "3D mini" row of the Review step
##   CreatorMini.before_save(self)    an automatic mini is baked into the character's own mini before the file is written
##
## The three kinds of mini, and how they are told apart (nothing new is written into the character file):
##   auto   "Built for this character": a parts mini made by MiniAuto. New characters start with it. Saved, it is an
##          ordinary "My minis" parts mini whose .json says "auto" (look number, figure). It is made again only while
##          it is still the automatic one, when the race, class or figure changes.
##   stock  "Stock mini (matches the race)": the author's automatic choice from his bundled minis (the mini key stays
##          empty, as before). Characters saved before this keep it; the picker's "Automatic" button gives it too.
##   chosen anything the player picked or edited (the picker, "Edit this mini"): never replaced.

const MiniEquip := preload("res://ui/mini_workshop/mini_equip.gd")
const MiniPackFolder := preload("res://ui/mini_workshop/mini_pack_folder.gd")   # (2026-12-18, code: Opus)
const DEBOUNCE := 0.25            # seconds of quiet before a changed mini is built (stepping through a list builds once)

var creator: Control
var pack := {}
var dir := ""
var keep_ref = null               # the creator's keep dictionary this state belongs to
var mode := "auto"
var look := 0
var figure := ""                  # "" = the look number chooses; "f" / "m" once the player picks
var last_mini := ""               # the keep's mini as last seen (a change by the picker is noticed)
var folded := false
var small := false
var preview: MiniPreview
var moves: MiniMoves
var caption: Label
var fold_btn: Button
var body_box: VBoxContainer
var float_panel: PanelContainer   # short screens: the mini floats over the right edge of the steps when shown
var _sig := ""                    # what the preview shows now
var _want_sig := ""
var _due := -1.0
var built := 0                    # how many times the preview was built (tests: typing must not build)
var build_ms: Array = []          # how long each build took
var sig_us: Array = []            # how long working out "did it change?" took, per call
var shown_recipe := {}            # the view recipe in the preview (auto / chosen parts minis)
var shown_id := ""                # the mini id shown (stock / chosen minis that are not parts minis)
var auto_info := {}               # MiniAuto.recipe() of the automatic mini (nearest-part notes and all)


static func of(c: Node) -> CreatorMini:
	return c.get_meta("creator_mini") if c.has_meta("creator_mini") and is_instance_valid(c.get_meta("creator_mini")) else null


## The preview column, added to the creator's row of columns.
static func attach(c: Control, into: Container) -> CreatorMini:
	var p := CreatorMini.new()
	p.creator = c
	c.set_meta("creator_mini", p)
	into.add_child(p)
	return p


static func changed(c: Node) -> void:
	var p := of(c)
	if p:
		p.refresh()


static func before_save(c: Node) -> void:
	var p := of(c)
	if p:
		p.save_auto()


static func row(c: Node, into: Container) -> void:
	var p := of(c)
	if p:
		p.build_row(into)


func _ready() -> void:
	name = "CreatorMini"
	dir = str(MiniWorkshop.default_pack)
	pack = MiniAssembler.load_pack(dir)
	var vs := get_viewport_rect().size
	small = vs.y < 760 or vs.x < 1280
	folded = small                     # short screens and phones: folded away until asked for
	add_theme_constant_override("separation", 4)
	custom_minimum_size.x = 0
	fold_btn = UiTheme.button("", "chess-knight", func(): set_folded(not folded), 40)
	fold_btn.name = "MiniFold"
	MiniColourTab._icon_fit(fold_btn)
	add_child(fold_btn)
	body_box = VBoxContainer.new()
	body_box.add_theme_constant_override("separation", 4)
	if small:
		# no room beside the steps: shown, it floats over their right edge, under the Show / Hide button
		float_panel = PanelContainer.new()
		float_panel.name = "MiniFloat"
		float_panel.top_level = true
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.16, 0.11, 0.07, 0.96)
		sb.border_color = Color("8a6a3a")
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(6)
		sb.set_content_margin_all(8)
		float_panel.add_theme_stylebox_override("panel", sb)
		add_child(float_panel)
		float_panel.add_child(body_box)
	else:
		add_child(body_box)
	if MiniPackFolder.is_stand_in(dir):
		body_box.add_child(MiniPackFolder.notice(use_pack, true))      # (2026-12-18) the stand-in says so, with a folder picker
	caption = Label.new()
	caption.name = "MiniCaption"
	caption.theme_type_variation = "Hint"
	caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	caption.add_theme_color_override("font_color", Color("e8d8b8"))
	body_box.add_child(caption)
	var box := Vector2(200, 210) if small else Vector2(396, 420)
	preview = MiniPreview.new(true, box)
	preview.stack_buttons(2 if small else 4, 98 if small else 96)      # the view buttons under the mini
	if not small:
		# the mini takes the height there is (taller screens, a taller mini); the buttons and moves below it
		body_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
		preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
		preview.preview_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview.preview_box.tooltip_text = "Your character's mini as the table shows it. Drag to turn it, wheel or pinch to zoom."
	body_box.add_child(preview)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		preview.auto_btn.add_theme_color_override(c, Color("e8d8b8"))      # "Spin" on the wood, readable
	moves = MiniMoves.new(true)
	moves.attack_roles = func() -> Array: return load("res://ui/table/table.gd").attack_roles("light", _weapon())
	moves.attack_name = func() -> String: return str(_weapon().get("name", ""))
	moves.has_shield = func() -> bool: return str(gear().get("shield", "")) != ""
	moves.on_fall = func(on: bool) -> void:
		if preview:
			preview.fall_view(on)
	body_box.add_child(moves)
	moves.said.add_theme_color_override("font_color", Color("e8d8b8"))      # (the column stands on the wood, not the parchment)
	set_folded(folded)
	if pack.is_empty():
		caption.text = "The parts pack is missing: no preview."
	refresh()


## (2026-12-18, code: Opus) A pack folder was chosen in the stand-in notice: the preview is built again from it.
func use_pack(new_dir: String) -> void:
	dir = new_dir
	pack = MiniAssembler.load_pack(dir)
	var n := body_box.get_node_or_null("PackNotice") if body_box else null
	if n:
		n.queue_free()
	if caption:
		caption.text = MiniPackFolder.just_chosen
	MiniPackFolder.just_chosen = ""
	_sig = ""
	_want_sig = ""
	refresh()


func set_folded(on: bool) -> void:
	folded = on
	if body_box:
		body_box.visible = not on
	if float_panel:
		float_panel.visible = not on
		_place_float()
	if fold_btn:
		fold_btn.text = "Show mini" if on else "Hide mini"
		fold_btn.tooltip_text = "Show the character's mini beside the steps" if on else "Fold the mini away (more room for the steps)"
	if not on:
		refresh()


# ---------------------------------------------------------------- which mini, and has it changed?

func _b() -> CharacterBuilder:
	return creator.get("b")


func _keep() -> Dictionary:
	return creator.get("keep")


## Works out the mode when the creator starts a new character, opens a file, or the picker set the mini.
func sync_state() -> void:
	var k := _keep()
	var mid := str(k.get("mini", ""))
	if not is_same(k, keep_ref):
		keep_ref = k
		last_mini = mid
		figure = ""
		var meta := _auto_meta(mid)
		if not meta.is_empty():
			mode = "auto"
			look = int(meta.get("look", 0))
			figure = str(meta.get("figure", ""))
		elif mid != "":
			mode = "chosen"
		elif str(creator.get("file_path")) == "" and not bool(creator.get("levelup")):
			mode = "auto"                      # a new character: built for it
			look = randi() % 100000
		else:
			mode = "stock"                     # saved before this (or the picker's Automatic): as it was
		return
	if mid != last_mini:
		last_mini = mid
		if mid == "":
			mode = "stock"                     # the picker's "Automatic (match race / type)"
		elif not _auto_meta(mid).is_empty():
			mode = "auto"
		else:
			mode = "chosen"


## The "auto" note of a saved automatic mini ({} = not one).
static func _auto_meta(id: String) -> Dictionary:
	if not id.begins_with("user:"):
		return {}
	var a = UserMinis.meta(UserMinis.hash_of(id)).get("auto")
	return a if a is Dictionary else {}


func inputs() -> Dictionary:
	return MiniAuto.inputs_of(_b(), figure, look)


func gear() -> Dictionary:
	var b := _b()
	if b == null or b.equipped.is_empty():
		return {}
	return MiniEquip.Slots.resolve(b.equipped, b.items, b.rd)


## Called after every change in the creator. Cheap: it only compares what the mini is made from.
func refresh() -> void:
	if creator == null or pack.is_empty():
		return
	var t0 := Time.get_ticks_usec()
	sync_state()
	var k := _keep()
	var s := JSON.stringify([mode, inputs() if mode == "auto" else str(k.get("mini", "")), gear(), MiniEquip.cloak_of(k),
		_stock_words() if mode == "stock" else ""])
	sig_us.append(Time.get_ticks_usec() - t0)
	if sig_us.size() > 200:
		sig_us.pop_front()
	if s == _sig or s == _want_sig:
		return
	_want_sig = s
	_due = DEBOUNCE
	_say()


## The floating panel at the right edge of the screen, just under the Show / Hide button, inside the screen.
func _place_float() -> void:
	if float_panel == null or not float_panel.visible or fold_btn == null:
		return
	var vs := get_viewport_rect().size
	var sz := float_panel.get_combined_minimum_size()
	float_panel.size = sz
	var y := fold_btn.get_global_rect().end.y + 4
	float_panel.global_position = Vector2(maxf(0.0, vs.x - sz.x - 6), clampf(y, 0.0, maxf(0.0, vs.y - sz.y)))


func _process(delta: float) -> void:
	if float_panel and float_panel.visible:
		_place_float()
	if _due < 0.0:
		return
	_due -= delta
	if _due < 0.0 and not folded:
		build_now()


## Builds the preview for what the character is now (the tests call it to skip the wait).
func build_now() -> void:
	_due = -1.0
	if creator == null or pack.is_empty():
		return
	var t0 := Time.get_ticks_msec()
	var view := view_recipe()
	var source: Node3D = null
	var roles := {}
	if not view.is_empty():
		if JSON.stringify(view) == JSON.stringify(shown_recipe) and preview.model != null:
			_sig = _want_sig
			_say()
			return                            # the same figure (only a name or a number changed)
		var r := MiniAssembler.bake_recipe(pack, dir, view, MiniWorkshop.SHADE)
		var bytes: PackedByteArray = r.bytes
		source = PictureMini.glb_to_scene(bytes) if not bytes.is_empty() else null
		roles = MiniParts.animation_roles(pack, view, r)
		shown_recipe = view
		shown_id = ""
	else:
		var id := _shown_id()
		if id == shown_id and shown_recipe.is_empty() and preview.model != null:
			_sig = _want_sig
			_say()
			return                            # the same stock or chosen mini
		shown_recipe = {}
		shown_id = id
		if shown_id != "":
			source = _instantiate(shown_id)
			var inf := MiniPicker.info(shown_id)
			roles = inf.get("anims", {}) if inf.get("anims") is Dictionary else {}
	preview.show_model(source, roles)
	moves.attach(preview.model)
	built += 1
	build_ms.append(Time.get_ticks_msec() - t0)
	_sig = _want_sig
	_say()


## The recipe the preview shows for an automatic or a chosen parts mini, dressed in the character's gear the way
## the table dresses it; {} for a mini that is not made of parts.
func view_recipe() -> Dictionary:
	var k := _keep()
	var base := {}
	if mode == "auto":
		auto_info = MiniAuto.recipe(pack, inputs(), _b().rd)
		base = auto_info.recipe
	elif mode == "chosen" and MiniEquip.dressable(str(k.get("mini", ""))):
		base = UserMinis.meta(UserMinis.hash_of(str(k.mini))).recipe
	if base.is_empty():
		return {}
	var v := MiniEquip.dress(pack, base, gear(), MiniEquip.cloak_of(k))
	v.erase("name")
	return v


func _shown_id() -> String:
	var k := _keep()
	if mode == "chosen":
		return str(k.get("mini", ""))
	if mode == "stock":
		return stock_id()
	return ""


## The author's automatic mini for this character, the table's own pick (table.gd auto_mini) for these words.
func stock_id() -> String:
	var t = load("res://ui/table/table.gd").new()
	var id := str(t.auto_mini(_stock_words(), str(_b().name)))
	t.free()
	return id


## The words the table matches a character's stock mini by (its _token_words: name, race, sub-race, clan, "human").
func _stock_words() -> String:
	var b := _b()
	var race_name := str(b.race().get("name", ""))
	var sub_name := str(b.subrace().get("name", ""))
	var clan_name := str(b.clan_entry().get("text", "")) if b.is_demon() else ""
	return ("%s %s %s %s human" % [b.name, race_name, sub_name, clan_name]).to_lower()


static func _instantiate(id: String) -> Node3D:
	if id.begins_with("user:"):
		return UserMinis.instantiate(id)
	var inf := MiniPicker.info(id)
	if inf.is_empty():
		return null
	var ps = load(str(inf.file))
	return (ps as PackedScene).instantiate() if ps is PackedScene else null


func _weapon() -> Dictionary:
	var b := _b()
	if b == null:
		return {"name": "Unarmed"}
	return MiniMoves.weapon_for_character(b.build(), b.rd)


func kind_words() -> String:
	match mode:
		"auto":
			return "Built for this character"
		"stock":
			return "Stock mini (matches the race)"
	var inf := MiniPicker.info(str(_keep().get("mini", "")))
	return "%s (your choice)" % str(inf.get("name", "Your mini"))


func _say() -> void:
	if caption == null:
		return
	caption.text = kind_words() + ("" if _due < 0.0 else "  (updating...)")


# ---------------------------------------------------------------- the Review step's row

func build_row(into: Container) -> void:
	sync_state()
	var row := HFlowContainer.new()
	row.name = "MiniRow"
	row.add_theme_constant_override("h_separation", 8)
	row.add_theme_constant_override("v_separation", 6)
	into.add_child(row)
	var l := Label.new()
	l.text = "3D mini  "
	l.add_theme_font_size_override("font_size", 18)
	row.add_child(l)
	var opt := OptionButton.new()
	opt.name = "MiniKind"
	opt.fit_to_longest_item = false
	opt.add_item("Built for this character (automatic)")
	opt.add_item("Stock mini (matches the race)")
	opt.set_item_tooltip(0, "A mini made from parts for this race, class and look; it changes with them until you edit it")
	opt.set_item_tooltip(1, "One of the game's own minis, matched to the race on the table (as before)")
	if mode == "chosen":
		opt.add_item(kind_words())
		opt.select(2)
	else:
		opt.select(0 if mode == "auto" else 1)
	opt.item_selected.connect(func(i):
		if i == 0:
			set_mode("auto")
		elif i == 1:
			set_mode("stock"))
	row.add_child(opt)
	if mode == "auto":
		var again := UiTheme.button("Different look", "perspective-dice-six-faces-random", func():
			look += 1
			_after_row_change(), 40)
		again.name = "DifferentLook"
		again.tooltip_text = "Another mini for the same character: other hair, colours and extras"
		MiniColourTab._icon_fit(again)
		row.add_child(again)
		var ins := inputs()
		if str(MiniAuto.table().get("races", {}).get(MiniAuto.race_key(str(_b().race_id), str(_b().subrace_id)), {}).get("only", "")) == "":
			var fig := OptionButton.new()
			fig.name = "MiniFigure"
			fig.add_item("Woman")
			fig.add_item("Man")
			fig.tooltip_text = "The figure's body (the sheet has no such choice)"
			fig.select(0 if MiniAuto.figure_of(ins) == "f" else 1)
			fig.item_selected.connect(func(i):
				figure = "f" if i == 0 else "m"
				_after_row_change())
			row.add_child(fig)
	if mode == "auto" or (mode == "chosen" and MiniEquip.dressable(str(_keep().get("mini", "")))):
		var ed := UiTheme.button("Edit this mini", "hammer-drop", edit_mini, 40)
		ed.name = "EditMini"
		ed.tooltip_text = "Open it in the parts builder; what you make there becomes this character's own mini"
		MiniColourTab._icon_fit(ed)
		row.add_child(ed)
	var choose := UiTheme.button("From picture..." if _sheet_maker() else "Choose...", "", choose_mini, 40)
	choose.name = "ChooseMini"
	choose.tooltip_text = "Pick any mini: the game's own, My minis, a picture, or build one from parts"
	row.add_child(choose)


## The Sheet Maker (no bundled minis: the picker makes one from a picture). Read at run time: the Session autoload
## is not known when this file is compiled for a test.
func _sheet_maker() -> bool:
	var s := creator.get_node_or_null("/root/Session")
	return s != null and bool(s.get("sheet_maker"))


func set_mode(m: String) -> void:
	var k := _keep()
	mode = m
	if m in ["auto", "stock"]:
		k.erase("mini")             # stock = no mini key, as before; auto is made into a mini when saved
	last_mini = str(k.get("mini", ""))
	_after_row_change()


func _after_row_change() -> void:
	refresh()
	creator.call("_rebuild")


## The picker the creator already has (its own overlay); what it picks is noticed by sync_state().
func choose_mini() -> void:
	creator.call("_choose_mini")


## "Edit this mini": the parts builder with this mini in it; what it saves and uses becomes the character's own.
func edit_mini() -> MiniWorkshop:
	var start := {}
	if mode == "auto":
		start = MiniAuto.recipe(pack, inputs(), _b().rd).recipe
		start["name"] = (str(_b().name) + " mini").strip_edges()
	else:
		start = MiniWorkshop.recipe_of(str(_keep().get("mini", "")))
	# (bug fix 2026-12-18) the builder opens with the hands the mini shows: the sheet's weapon, shield or two-handed
	# weapon, as the preview and the table dress it (the recipe alone has none); saving keeps them in the recipe
	var g := gear()
	if not g.is_empty() and start.get("parts") is Dictionary:
		var held: Dictionary = MiniEquip.dress(pack, start, g).parts
		for s in ["hand_r", "hand_l"]:
			start.parts.erase(s)
			if held.has(s):
				start.parts[s] = held[s]
	var ws := MiniWorkshop.new(start)
	ws.name = "EditMiniWorkshop"
	var shade := UiTheme.overlay(creator, ws)
	ws.made.connect(func(id: String):
		_keep()["mini"] = id
		last_mini = id
		mode = "auto" if not _auto_meta(id).is_empty() else "chosen"
		shade.queue_free()
		refresh()
		creator.call("_rebuild"))
	ws.closed.connect(func(): shade.queue_free())
	return ws


# ---------------------------------------------------------------- saving

## Before the character file is written: an automatic mini becomes a saved parts mini (the same figure saved
## before is reused), so the table, another PC and the Sheet Maker all see it. Chosen and stock: nothing to do.
func save_auto() -> String:
	sync_state()
	if mode != "auto" or pack.is_empty():
		return ""
	var k := _keep()
	auto_info = MiniAuto.recipe(pack, inputs(), _b().rd)
	var rec: Dictionary = auto_info.recipe
	var have := str(k.get("mini", ""))
	if not _auto_meta(have).is_empty():
		var old: Dictionary = (UserMinis.meta(UserMinis.hash_of(have)).get("recipe", {}) as Dictionary).duplicate(true)
		old.erase("name")
		if MiniAuto.norm(old) == MiniAuto.norm(rec) and UserMinis.has(UserMinis.hash_of(have)):
			return have
	var nm := ("%s (automatic)" % str(_b().name).strip_edges()) if str(_b().name).strip_edges() != "" else "Automatic mini"
	var res := MiniParts.save_recipe(pack, dir, rec, nm, MiniWorkshop.SHADE)
	if res.has("error"):
		return ""
	var h := UserMinis.hash_of(str(res.id))
	var meta := UserMinis.meta(h)
	meta["auto"] = {"look": look, "figure": figure, "race": str(inputs().race), "class": str(inputs()["class"])}
	UserMinis.save_meta(h, meta)
	k["mini"] = str(res.id)
	last_mini = str(res.id)
	return str(res.id)
