class_name UiTheme
extends RefCounted
## One high-contrast theme for every screen: selected / toggled = gold with dark text,
## keyboard / controller focus = thick gold outline, hover = lighter background.

const GOLD := Color("e2b55a")
const INK := Color("16171d")
const BTN := Color("2c3042")
const BTN_HOVER := Color("3d4360")
const BTN_DISABLED := Color("23252f")
const PANEL := Color("2e3244")


static func _box(bg: Color, border := Color(0, 0, 0, 0), width := 0, radius := 6) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(6)
	s.content_margin_left = 10
	s.content_margin_right = 10
	if width > 0:
		s.border_color = border
		s.set_border_width_all(width)
	return s


static func make(font_size := 16) -> Theme:
	var t := Theme.new()
	t.default_font_size = font_size
	var focus := _box(Color(0, 0, 0, 0), GOLD, 3)
	focus.set_expand_margin_all(2)
	for type in ["Button", "OptionButton", "MenuButton", "CheckBox", "CheckButton"]:
		t.set_stylebox("normal", type, _box(BTN))
		t.set_stylebox("hover", type, _box(BTN_HOVER))
		t.set_stylebox("pressed", type, _box(GOLD))
		t.set_stylebox("hover_pressed", type, _box(GOLD.lightened(0.12)))
		t.set_stylebox("disabled", type, _box(BTN_DISABLED))
		t.set_stylebox("focus", type, focus)
		t.set_color("font_color", type, Color(0.93, 0.94, 0.97))
		t.set_color("font_hover_color", type, Color.WHITE)
		t.set_color("font_pressed_color", type, INK)
		t.set_color("font_hover_pressed_color", type, INK)
		t.set_color("font_focus_color", type, Color.WHITE)
		t.set_color("font_disabled_color", type, Color(0.5, 0.52, 0.58))
	# check boxes: keep the box transparent so the tick shows; gold text when ticked
	for type in ["CheckBox", "CheckButton"]:
		t.set_stylebox("normal", type, _box(Color(0, 0, 0, 0)))
		t.set_stylebox("pressed", type, _box(Color(GOLD, 0.18)))
		t.set_stylebox("hover_pressed", type, _box(Color(GOLD, 0.28)))
		t.set_stylebox("hover", type, _box(Color(1, 1, 1, 0.06)))
		t.set_color("font_pressed_color", type, GOLD.lightened(0.2))
		t.set_color("font_hover_pressed_color", type, GOLD.lightened(0.3))
	# text fields and spin boxes
	t.set_stylebox("normal", "LineEdit", _box(Color("1d1f29"), Color("4a5070"), 1))
	t.set_stylebox("focus", "LineEdit", _box(Color("1d1f29"), GOLD, 3))
	# lists: selected row = gold
	t.set_stylebox("panel", "ItemList", _box(Color("1d1f29")))
	t.set_stylebox("selected", "ItemList", _box(GOLD, Color(0, 0, 0, 0), 0, 4))
	t.set_stylebox("selected_focus", "ItemList", _box(GOLD, Color.WHITE, 2, 4))
	t.set_stylebox("focus", "ItemList", _box(Color(0, 0, 0, 0), GOLD, 3))
	t.set_stylebox("hovered", "ItemList", _box(Color(1, 1, 1, 0.08), Color(0, 0, 0, 0), 0, 4))
	t.set_color("font_selected_color", "ItemList", INK)
	t.set_color("font_hovered_color", "ItemList", Color.WHITE)
	# popup menus (OptionButton lists)
	t.set_stylebox("panel", "PopupMenu", _box(Color("1d1f29"), Color("4a5070"), 1))
	t.set_stylebox("hover", "PopupMenu", _box(GOLD, Color(0, 0, 0, 0), 0, 4))
	t.set_color("font_hover_color", "PopupMenu", INK)
	t.set_stylebox("panel", "PanelContainer", _box(PANEL, Color(0, 0, 0, 0), 0))
	return t

# --- Fantasy parchment look (0.23): dark wood behind, parchment panels, gold-trimmed wooden
# buttons, Cinzel headings + Alegreya body. Labels default to dark ink (they sit on parchment);
# the "OnWood" label variation is for text straight on the wood background.

const INK_BROWN := Color("3a2814")
const PARCH_TEXT := Color("f3e4c0")
const TRIM := Color("c4964a")
const UI := "res://assets/ui/"


static func font(name: String, weight := 400) -> Font:
	var f := FontVariation.new()
	f.base_font = load(UI + "fonts/%s.ttf" % name)
	f.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
	return f


static func icon(name: String) -> Texture2D:
	return load(UI + "icons/%s.svg" % name)


static func _tex(file: String, margin: int, content := 10) -> StyleBoxTexture:
	var s := StyleBoxTexture.new()
	s.texture = load(UI + "tex/" + file)
	s.set_texture_margin_all(margin)
	s.set_content_margin_all(content)
	return s


static func parchment(font_size := 18) -> Theme:
	var t := Theme.new()
	t.default_font = font("Alegreya", 500)
	t.default_font_size = font_size
	var focus := _box(Color(0, 0, 0, 0), Color("ffd27a"), 3, 9)
	focus.set_expand_margin_all(3)
	for type in ["Button", "OptionButton", "MenuButton"]:
		var n := _tex("btn.png", 12, 10)
		n.content_margin_left = 16
		n.content_margin_right = 16
		t.set_stylebox("normal", type, n)
		var h := n.duplicate()
		h.texture = load(UI + "tex/btn_hover.png")
		t.set_stylebox("hover", type, h)
		var pr := n.duplicate()
		pr.texture = load(UI + "tex/btn_pressed.png")
		t.set_stylebox("pressed", type, pr)
		t.set_stylebox("hover_pressed", type, pr)
		var di := n.duplicate()
		di.texture = load(UI + "tex/btn_disabled.png")
		t.set_stylebox("disabled", type, di)
		t.set_stylebox("focus", type, focus)
		t.set_color("font_color", type, PARCH_TEXT)
		t.set_color("font_hover_color", type, Color("fff6dc"))
		t.set_color("font_focus_color", type, Color("fff6dc"))
		t.set_color("font_pressed_color", type, INK_BROWN)
		t.set_color("font_hover_pressed_color", type, INK_BROWN)
		t.set_color("font_disabled_color", type, Color("8a7a60"))
		t.set_color("icon_normal_color", type, Color("e8c47c"))
		t.set_color("icon_hover_color", type, Color("ffe2a0"))
		t.set_color("icon_focus_color", type, Color("ffe2a0"))
		t.set_color("icon_pressed_color", type, INK_BROWN)
		t.set_color("icon_hover_pressed_color", type, INK_BROWN)
		t.set_color("icon_disabled_color", type, Color("6e604a"))
		t.set_constant("h_separation", type, 10)
	_parchment_widgets(t)
	t.set_stylebox("panel", "PanelContainer", _tex("parchment.png", 40, 34))
	t.set_color("font_color", "Label", INK_BROWN)
	t.set_type_variation("Title", "Label")
	t.set_font("font", "Title", font("Cinzel", 700))
	t.set_font_size("font_size", "Title", 46)
	t.set_color("font_color", "Title", Color("6e4415"))
	t.set_color("font_shadow_color", "Title", Color(1, 0.95, 0.8, 0.5))
	t.set_constant("shadow_offset_y", "Title", 1)
	t.set_type_variation("Heading", "Label")
	t.set_font("font", "Heading", font("Cinzel", 600))
	t.set_font_size("font_size", "Heading", 22)
	t.set_color("font_color", "Heading", Color("6e4415"))
	t.set_type_variation("Subtitle", "Label")
	t.set_font("font", "Subtitle", font("Alegreya-Italic", 500))
	t.set_color("font_color", "Subtitle", Color("6b5232"))
	t.set_type_variation("OnWood", "Label")
	t.set_color("font_color", "OnWood", Color("cdb88e"))
	t.set_color("font_shadow_color", "OnWood", Color(0, 0, 0, 0.7))
	t.set_constant("shadow_offset_y", "OnWood", 1)
	return t


## Full-screen dark wood with a soft vignette; add as the first child of a screen.
static func wood_backdrop() -> Control:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var w := TextureRect.new()
	w.texture = load(UI + "tex/wood_dark.jpg")
	w.stretch_mode = TextureRect.STRETCH_TILE
	w.set_anchors_preset(Control.PRESET_FULL_RECT)
	w.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(w)
	var g := Gradient.new()
	g.set_color(0, Color(0, 0, 0, 0))
	g.set_color(1, Color(0, 0, 0, 0.75))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.05, 1.05)
	var v := TextureRect.new()
	v.texture = gt
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(v)
	return root


const PAPER := Color("f0e2bf")      # fields and list wells on parchment
const PAPER_EDGE := Color("8c622d")
const WOOD := Color("2a1d12")       # popups, tooltips and overlay bars
const GOLD_SEL := Color("d6a850")


static func _flat(bg: Color, border: Color, width := 1, radius := 5, margin := 8) -> StyleBoxFlat:
	var s := _box(bg, border, width, radius)
	s.set_content_margin_all(margin)
	return s


static func _parchment_widgets(t: Theme) -> void:
	# text fields / spin boxes
	t.set_stylebox("normal", "LineEdit", _flat(PAPER, PAPER_EDGE, 1, 5, 8))
	t.set_stylebox("focus", "LineEdit", _flat(PAPER, Color("b07a26"), 3, 5, 8))
	t.set_stylebox("read_only", "LineEdit", _flat(PAPER.darkened(0.06), PAPER_EDGE, 1, 5, 8))
	for type in ["LineEdit", "TextEdit"]:
		t.set_color("font_color", type, INK_BROWN)
		t.set_color("font_placeholder_color", type, Color("8f7a58"))
		t.set_color("caret_color", type, INK_BROWN)
		t.set_color("selection_color", type, Color(GOLD_SEL, 0.45))
		t.set_color("font_uneditable_color", type, Color("6b5a40"))
	t.set_stylebox("normal", "TextEdit", _flat(PAPER, PAPER_EDGE, 1, 5, 8))
	t.set_stylebox("focus", "TextEdit", _flat(PAPER, Color("b07a26"), 3, 5, 8))
	# check boxes, radio buttons, switches: ink text on parchment, our own drawn boxes
	for type in ["CheckBox", "CheckButton"]:
		t.set_stylebox("normal", type, _box(Color(0, 0, 0, 0)))
		t.set_stylebox("pressed", type, _box(Color(0, 0, 0, 0)))
		t.set_stylebox("hover", type, _box(Color(0.55, 0.38, 0.17, 0.12)))
		t.set_stylebox("hover_pressed", type, _box(Color(0.55, 0.38, 0.17, 0.12)))
		t.set_stylebox("disabled", type, _box(Color(0, 0, 0, 0)))
		t.set_stylebox("focus", type, _box(Color(0, 0, 0, 0), Color("b07a26"), 2))
		for c in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
			t.set_color(c, type, INK_BROWN)
		t.set_color("font_disabled_color", type, Color("9a8a6c"))
		t.set_constant("h_separation", type, 8)
	t.set_icon("checked", "CheckBox", load(UI + "tex/check_on.png"))
	t.set_icon("unchecked", "CheckBox", load(UI + "tex/check_off.png"))
	t.set_icon("radio_checked", "CheckBox", load(UI + "tex/radio_on.png"))
	t.set_icon("radio_unchecked", "CheckBox", load(UI + "tex/radio_off.png"))
	t.set_icon("checked", "CheckButton", load(UI + "tex/switch_on.png"))
	t.set_icon("unchecked", "CheckButton", load(UI + "tex/switch_off.png"))
	# drop-down lists and right-click menus: dark wood with gold hover
	t.set_stylebox("panel", "PopupMenu", _flat(WOOD, TRIM, 2, 6, 6))
	t.set_stylebox("hover", "PopupMenu", _flat(GOLD_SEL, Color(0, 0, 0, 0), 0, 4, 4))
	t.set_color("font_color", "PopupMenu", PARCH_TEXT)
	t.set_color("font_hover_color", "PopupMenu", INK_BROWN)
	t.set_color("font_disabled_color", "PopupMenu", Color("7a6a50"))
	t.set_color("font_separator_color", "PopupMenu", Color("cdb88e"))
	t.set_constant("v_separation", "PopupMenu", 8)
	# lists
	t.set_stylebox("panel", "ItemList", _flat(PAPER, PAPER_EDGE, 1, 5, 4))
	t.set_stylebox("focus", "ItemList", _flat(Color(0, 0, 0, 0), Color("b07a26"), 2, 5, 4))
	t.set_stylebox("selected", "ItemList", _flat(GOLD_SEL, Color(0, 0, 0, 0), 0, 4, 2))
	t.set_stylebox("selected_focus", "ItemList", _flat(GOLD_SEL, INK_BROWN, 1, 4, 2))
	t.set_stylebox("hovered", "ItemList", _flat(Color(0.55, 0.38, 0.17, 0.15), Color(0, 0, 0, 0), 0, 4, 2))
	t.set_stylebox("cursor", "ItemList", _flat(Color(0, 0, 0, 0), Color("b07a26"), 1, 4, 2))
	t.set_stylebox("cursor_unfocused", "ItemList", _flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 4, 2))
	t.set_color("font_color", "ItemList", INK_BROWN)
	t.set_color("font_hovered_color", "ItemList", INK_BROWN)
	t.set_color("font_selected_color", "ItemList", INK_BROWN)
	t.set_color("guide_color", "ItemList", Color(0.55, 0.38, 0.17, 0.2))
	# trees (file dialogs)
	t.set_stylebox("panel", "Tree", _flat(PAPER, PAPER_EDGE, 1, 5, 4))
	t.set_stylebox("selected", "Tree", _flat(GOLD_SEL, Color(0, 0, 0, 0), 0, 3, 2))
	t.set_stylebox("selected_focus", "Tree", _flat(GOLD_SEL, INK_BROWN, 1, 3, 2))
	t.set_color("font_color", "Tree", INK_BROWN)
	t.set_color("font_selected_color", "Tree", INK_BROWN)
	# scroll bars: thin brown
	for type in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", type, _flat(Color(0.35, 0.22, 0.1, 0.18), Color(0, 0, 0, 0), 0, 5, 3))
		t.set_stylebox("grabber", type, _flat(Color("9a6c32"), Color(0, 0, 0, 0), 0, 5, 3))
		t.set_stylebox("grabber_highlight", type, _flat(Color("b88a44"), Color(0, 0, 0, 0), 0, 5, 3))
		t.set_stylebox("grabber_pressed", type, _flat(GOLD_SEL, Color(0, 0, 0, 0), 0, 5, 3))
	# sliders and bars
	t.set_stylebox("slider", "HSlider", _flat(Color("c9b083"), PAPER_EDGE, 1, 4, 2))
	t.set_stylebox("grabber_area", "HSlider", _flat(GOLD_SEL, PAPER_EDGE, 1, 4, 2))
	t.set_stylebox("grabber_area_highlight", "HSlider", _flat(GOLD_SEL.lightened(0.1), PAPER_EDGE, 1, 4, 2))
	t.set_stylebox("background", "ProgressBar", _flat(Color("c9b083"), PAPER_EDGE, 1, 4, 0))
	t.set_stylebox("fill", "ProgressBar", _flat(GOLD_SEL, Color(0, 0, 0, 0), 0, 4, 0))
	t.set_color("font_color", "ProgressBar", INK_BROWN)
	# tabs
	t.set_stylebox("panel", "TabContainer", _flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 0, 6))
	t.set_stylebox("tab_selected", "TabContainer", _flat(GOLD_SEL, PAPER_EDGE, 1, 5, 8))
	t.set_stylebox("tab_unselected", "TabContainer", _flat(Color("d9c394"), PAPER_EDGE, 1, 5, 8))
	t.set_stylebox("tab_hovered", "TabContainer", _flat(Color("e6d2a6"), PAPER_EDGE, 1, 5, 8))
	t.set_stylebox("tab_focus", "TabContainer", _flat(Color(0, 0, 0, 0), Color("b07a26"), 2, 5, 8))
	for c in ["font_selected_color", "font_unselected_color", "font_hovered_color"]:
		t.set_color(c, "TabContainer", INK_BROWN)
		t.set_color(c, "TabBar", INK_BROWN)
	# rich text, tooltips, popups, plain panels
	t.set_color("default_color", "RichTextLabel", INK_BROWN)
	t.set_font("italics_font", "RichTextLabel", font("Alegreya-Italic", 500))
	t.set_font("bold_font", "RichTextLabel", font("Alegreya", 800))
	t.set_stylebox("panel", "TooltipPanel", _flat(WOOD, TRIM, 1, 5, 8))
	t.set_color("font_color", "TooltipLabel", PARCH_TEXT)
	t.set_stylebox("panel", "PopupPanel", _tex("parchment.png", 40, 26))
	t.set_stylebox("panel", "Panel", _tex("parchment.png", 40, 26))
	t.set_stylebox("panel", "AcceptDialog", _tex("parchment.png", 40, 26))
	t.set_color("title_color", "Window", PARCH_TEXT)
	t.set_stylebox("embedded_border", "Window", _flat(WOOD, TRIM, 2, 6, 6))
	t.set_stylebox("separator", "HSeparator", _flat(Color(0.55, 0.38, 0.17, 0.45), Color(0, 0, 0, 0), 0, 0, 0))
	t.set_constant("separation", "HSeparator", 10)
	# panel variations: "Row" = an inset strip on parchment (list rows); "WoodBar" = dark bar over
	# the 3D table (toolbars, drawer edges); labels on it should use "OnWood".
	t.set_type_variation("Row", "PanelContainer")
	t.set_stylebox("panel", "Row", _flat(Color(0.55, 0.38, 0.17, 0.12), Color(0.55, 0.38, 0.17, 0.35), 1, 6, 8))
	t.set_type_variation("WoodBar", "PanelContainer")
	t.set_stylebox("panel", "WoodBar", _flat(Color(WOOD, 0.94), TRIM, 2, 8, 6))
	t.set_type_variation("Error", "Label")
	t.set_color("font_color", "Error", Color("9c2a1c"))
	t.set_type_variation("Hint", "Label")
	t.set_color("font_color", "Hint", Color("7a6446"))
	t.set_font_size("font_size", "Hint", 14)


## A button with a game icon in front of its word(s).
static func button(text: String, icon_name: String, cb: Callable, min_h := 44) -> Button:
	var b := Button.new()
	b.text = text
	if icon_name != "":
		b.icon = icon(icon_name)
		b.expand_icon = true
		b.add_theme_constant_override("icon_max_width", 22)
	b.custom_minimum_size.y = min_h
	b.pressed.connect(cb)
	return b


## The standard full screen: wood backdrop, one centred parchment panel with an icon + Cinzel
## heading. Returns the panel's content box (fill it with the screen's controls).
static func screen(host: Control, title: String, icon_name: String, width := 560) -> VBoxContainer:
	host.add_child(wood_backdrop())
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = width
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	var head := HBoxContainer.new()
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	head.add_theme_constant_override("separation", 12)
	v.add_child(head)
	if icon_name != "":
		var ic := TextureRect.new()
		ic.texture = icon(icon_name)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.custom_minimum_size = Vector2(40, 40)
		ic.modulate = Color("8a5a1e")
		head.add_child(ic)
	var l := Label.new()
	l.theme_type_variation = "Title"
	l.add_theme_font_size_override("font_size", 36)
	l.text = title
	head.add_child(l)
	v.add_child(HSeparator.new())
	return v


## A modal window drawn INSIDE the game window: a dark shade over everything with one centred
## parchment panel that scrolls when the screen is short. Use it instead of PopupPanel when the
## content opens a native file dialog: a PopupPanel closes as soon as that dialog takes focus.
## Returns the shade (free it to close) and fills it with `content`.
static func overlay(host: Control, content: Control) -> ColorRect:
	var shade := ColorRect.new()
	shade.name = "Overlay"
	shade.color = Color(0, 0, 0, 0.5)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	host.add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _tex("parchment.png", 40, 34))   # opaque even where screens restyle panels
	center.add_child(panel)
	var scroll := ScrollContainer.new()
	panel.add_child(scroll)
	scroll.add_child(content)
	var room := host.get_viewport_rect().size * 0.92 - Vector2(24, 24)
	var want := content.get_combined_minimum_size() + Vector2(16, 8)
	scroll.custom_minimum_size = Vector2(minf(want.x, room.x), minf(want.y, room.y))
	return shade


## Parchment look for a Godot-drawn window (dialogs, the built-in file browser): a parchment body,
## a dark wood frame and title bar, the menu's buttons and fonts.
static func style_window(w: Window) -> void:
	var t := parchment(16)
	var body := _tex("parchment.png", 40, 18)
	t.set_stylebox("panel", "AcceptDialog", body)
	var frame := _flat(Color("3b2a1a"), Color("c9a25e"), 2, 6, 0)
	frame.expand_margin_left = 6
	frame.expand_margin_right = 6
	frame.expand_margin_bottom = 6
	frame.expand_margin_top = 30
	t.set_stylebox("embedded_border", "Window", frame)
	t.set_stylebox("embedded_unfocused_border", "Window", frame)
	t.set_color("title_color", "Window", Color("f0d9a6"))
	t.set_font("title_font", "Window", font("Cinzel", 600))
	t.set_font_size("title_font_size", "Window", 16)
	w.theme = t


## A small section heading inside a panel.
static func heading(text: String) -> Label:
	var l := Label.new()
	l.theme_type_variation = "Heading"
	l.text = text
	return l
