class_name RulebookView
extends Control
## The rulebook in the game: the official Rulebook, Setting guide and Keywords of the current rules
## version (data/rules/<version>/rulebook.html, settings_guide.html, keywords.json), split into
## sections at their headings. A contents list on the left, the section on the right, and a search
## box that lists every section with a match (matches highlighted). Opened from the main menu,
## the creator and the table: RulebookView.open(host).

const BOOKS := ["Rulebook", "Setting guide", "Keywords"]
const INK := Color("3a2814")
const HIT := Color("f2c75c")
const MAX_RESULTS := 200

var version := ""
var book := 0
var sections: Array = []        # [{title, level, bb, plain}] of the open book
var shown := -1                 # index of the section on the right
var query := ""
var results: Array = []         # [{book, section, count, snippet}]

var book_pick: OptionButton
var search_box: LineEdit
var list: ItemList              # contents, or search results while searching
var page: RichTextLabel
var title_label: Label
var count_label: Label
var close_cb: Callable

static var _books_cache := {}   # "version|book" -> sections


## Opens the rulebook over `host` (its own layer, so it sits above any screen). Returns the view.
static func open(host: Node, start_query := "") -> RulebookView:
	var layer := CanvasLayer.new()
	layer.layer = 90
	layer.name = "RulebookLayer"
	host.get_tree().root.add_child(layer)
	var v := RulebookView.new()
	v.name = "Rulebook"
	v.close_cb = layer.queue_free
	layer.add_child(v)
	if start_query != "":
		v.search(start_query)
	return v


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiTheme.parchment(16)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.55)
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	var vp := get_viewport_rect().size
	var mx := int(vp.x * 0.04)
	var my := int(vp.y * 0.04)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, mx)
	for side in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, my)
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme._tex("parchment.png", 40, 22))
	margin.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	# top bar: book, search, close
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	v.add_child(top)
	var h := Label.new()
	h.theme_type_variation = "Heading"
	h.text = "Rulebook"
	top.add_child(h)
	book_pick = OptionButton.new()
	for b in BOOKS:
		book_pick.add_item(b)
	book_pick.item_selected.connect(func(i: int):
		open_book(i)
		if query != "":
			search(query))
	top.add_child(book_pick)
	search_box = LineEdit.new()
	search_box.name = "Search"
	search_box.placeholder_text = "Search all books (e.g. grapple, cover, burning)"
	search_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search_box.clear_button_enabled = true
	search_box.text_submitted.connect(search)
	search_box.text_changed.connect(func(t: String):
		if t.strip_edges() == "":
			search(""))
	top.add_child(search_box)
	var go := Button.new()
	go.text = "Search"
	go.pressed.connect(func(): search(search_box.text))
	top.add_child(go)
	var close := Button.new()
	close.name = "Close"
	close.text = "Close"
	close.pressed.connect(close_view)
	top.add_child(close)
	# body: list | page
	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(split)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = clampf(vp.x * 0.24, 200, 380)
	split.add_child(left)
	count_label = Label.new()
	count_label.add_theme_color_override("font_color", Color("7a6446"))
	count_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(count_label)
	list = ItemList.new()
	list.name = "Contents"
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.item_selected.connect(_on_pick)
	list.item_activated.connect(_on_pick)
	list.max_text_lines = 2
	left.add_child(list)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 3.0
	right.custom_minimum_size.x = 320
	split.add_child(right)
	var nav := HBoxContainer.new()
	right.add_child(nav)
	var prev := Button.new()
	prev.text = "◀ Previous"
	prev.pressed.connect(func(): _step(-1))
	nav.add_child(prev)
	title_label = Label.new()
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.clip_text = true
	title_label.add_theme_font_override("font", UiTheme.font("Cinzel", 600))
	title_label.add_theme_font_size_override("font_size", 20)
	nav.add_child(title_label)
	var next := Button.new()
	next.text = "Next ▶"
	next.pressed.connect(func(): _step(1))
	nav.add_child(next)
	page = RichTextLabel.new()
	page.name = "Page"
	page.bbcode_enabled = true
	page.selection_enabled = true
	page.context_menu_enabled = true
	page.focus_mode = Control.FOCUS_ALL
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_theme_color_override("default_color", INK)
	page.add_theme_font_size_override("normal_font_size", 17)
	page.add_theme_font_size_override("bold_font_size", 17)
	page.add_theme_color_override("table_border", Color("8c622d"))
	right.add_child(page)
	version = RulesData.open().version
	open_book(0)
	search_box.grab_focus.call_deferred()


func _unhandled_input(ev: InputEvent) -> void:
	if ev.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if query != "":
			search_box.text = ""
			search("")
		else:
			close_view()


func close_view() -> void:
	if close_cb.is_valid():
		close_cb.call()
	else:
		queue_free()


# ---------------------------------------------------------------- books

func open_book(i: int) -> void:
	book = clampi(i, 0, BOOKS.size() - 1)
	if book_pick and book_pick.selected != book:
		book_pick.select(book)
	sections = load_book(version, book)
	shown = -1
	if query == "":
		_fill_contents()
	if not sections.is_empty():
		show_section(0)


## Sections of a book: [{title, level, bb, plain}]. Cached per version.
static func load_book(ver: String, which: int) -> Array:
	var key := "%s|%d" % [ver, which]
	if _books_cache.has(key):
		return _books_cache[key]
	var dir := "res://data/rules/%s/" % ver
	var out: Array = []
	match which:
		0:
			out = split_html(FileAccess.get_file_as_string(dir + "rulebook.html"))
		1:
			out = split_html(FileAccess.get_file_as_string(dir + "settings_guide.html"))
		2:
			out = _keyword_sections(dir + "keywords.json")
	_books_cache[key] = out
	return out


static func _keyword_sections(path: String) -> Array:
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	var kws: Array = []
	if d is Array:
		kws = d
	elif d is Dictionary and d.size() == 1:
		kws = d.values()[0]
	kws.sort_custom(func(a, b): return str(a.get("name", "")) < str(b.get("name", "")))
	var out: Array = []
	for k in kws:
		var html := str(k.get("description", ""))
		if html == "":
			html = "<p>%s</p>" % str(k.get("description_text", ""))
		var bb := html_to_bb(html).strip_edges()
		out.append({"title": str(k.get("name", "")), "level": 3, "bb": bb, "plain": plain_of(bb)})
	return out


## Split the site's HTML at its h2-h4 headings into sections (text before the first heading is
## its own "Start" section). h5/h6 stay inside their section as bold lines.
static func split_html(html: String) -> Array:
	var out: Array = []
	if html.strip_edges() == "":
		return out
	var re := RegEx.create_from_string("<h([2-4])[^>]*>(.*?)</h\\1>")
	var at := 0
	var title := "Start"
	var level := 2
	for m in re.search_all(html):
		var body := html.substr(at, m.get_start() - at)
		if at > 0 or body.strip_edges() != "":
			_add_section(out, title, level, body)
		title = plain_of(html_to_bb(m.get_string(2))).strip_edges().trim_suffix(":")
		level = int(m.get_string(1))
		at = m.get_end()
	_add_section(out, title, level, html.substr(at))
	return out


static func _add_section(out: Array, title: String, level: int, body: String) -> void:
	var bb := html_to_bb(body).strip_edges()
	if bb == "" and title == "Start":
		return
	out.append({"title": title if title != "" else "(untitled)", "level": level, "bb": bb, "plain": plain_of(bb)})


## The site's HTML as RichTextLabel BBCode: paragraphs, bold/italic, lists, tables, small headings.
static func html_to_bb(html: String) -> String:
	var s := html
	s = s.replace("\r", "").replace("\n", " ")
	# brackets in the text would be read as BBCode tags
	s = s.replace("[", "[lb]").replace("]", "[rb]").replace("[lb[rb]", "[lb]")
	var rep := [
		["<br\\s*/?>", "\n"],
		["<h[5-6][^>]*>", "\n[b]"], ["</h[5-6]>", "[/b]\n"],
		["<h[2-4][^>]*>", "\n[font_size=20][b]"], ["</h[2-4]>", "[/b][/font_size]\n"],
		["<(strong|b)\\b[^>]*>", "[b]"], ["</(strong|b)>", "[/b]"],
		["<(em|i)\\b[^>]*>", "[i]"], ["</(em|i)>", "[/i]"],
		["<li[^>]*>", "\n  •  "], ["</li>", ""],
		["</?(ul|ol)[^>]*>", "\n"],
		["<table[^>]*>", "\n[table=__COLS__]"], ["</table>", "[/table]\n"],
		["<td[^>]*>", "[cell padding=6,2,6,2]"], ["</td>", "[/cell]"],
		["</?(tbody|thead|tr|figure|span|div|a)[^>]*>", ""],
		["<p[^>]*>", ""], ["</p>", "\n\n"],
		["<[^>]+>", ""],
	]
	# tables need their column count: the widest row
	var tre := RegEx.create_from_string("<table.*?</table>")
	for tm in tre.search_all(s):
		var t := tm.get_string()
		var cols := 1
		for row in t.split("</tr>"):
			cols = maxi(cols, row.count("<td"))
		s = s.replace(t, t.replace("<table", "<table data-cols=\"%d\"" % cols))
	var colre := RegEx.create_from_string("<table data-cols=\"(\\d+)\"[^>]*>")
	for cm in colre.search_all(s):
		s = s.replace(cm.get_string(), "\n[table=%s]" % cm.get_string(1))
	for r in rep:
		s = RegEx.create_from_string(r[0]).sub(s, r[1], true)
	s = s.replace("&nbsp;", " ").replace("&lt;", "<").replace("&gt;", ">").replace("&quot;", "\"").replace("&#39;", "'").replace("&amp;", "&")
	# tidy blank lines and spaces
	s = RegEx.create_from_string("[ \\t]+\\n").sub(s, "\n", true)
	s = RegEx.create_from_string("\\n{3,}").sub(s, "\n\n", true)
	s = RegEx.create_from_string(" {2,}(?!•)").sub(s, " ", true)
	return s


## BBCode without its tags (for searching and snippets).
static func plain_of(bb: String) -> String:
	var s := RegEx.create_from_string("\\[(?!lb\\]|rb\\])[^\\[\\]]*\\]").sub(bb, "", true)
	return s.replace("[lb]", "[").replace("[rb]", "]")


# ---------------------------------------------------------------- contents + pages

func _fill_contents() -> void:
	list.clear()
	for i in sections.size():
		var sct: Dictionary = sections[i]
		var indent := "" if int(sct.level) <= 2 else ("    " if int(sct.level) == 3 else "        ")
		list.add_item(indent + str(sct.title))
		list.set_item_metadata(i, {"book": book, "section": i})
	count_label.text = "%s — %d sections. Search finds a word in every book." % [BOOKS[book], sections.size()]


func show_section(i: int) -> void:
	if i < 0 or i >= sections.size():
		return
	shown = i
	var sct: Dictionary = sections[i]
	title_label.text = str(sct.title)
	var bb := str(sct.bb)
	if query != "":
		bb = highlight(bb, query)
	page.text = bb
	page.scroll_to_line(0)
	if query != "":
		var line := _first_hit_line(str(sct.plain), query)
		if line > 0:
			page.scroll_to_line.call_deferred(maxi(0, line - 1))
	if query == "" and list.item_count > i and not list.is_selected(i):
		list.select(i)
		list.ensure_current_is_visible()


func _first_hit_line(plain: String, q: String) -> int:
	var at := plain.to_lower().find(q.to_lower())
	if at < 0:
		return -1
	return plain.substr(0, at).count("\n")


func _step(d: int) -> void:
	if query != "" and not results.is_empty():
		var cur := -1
		for i in results.size():
			if int(results[i].book) == book and int(results[i].section) == shown:
				cur = i
		var n := clampi(cur + d, 0, results.size() - 1)
		list.select(n)
		_open_result(n)
		return
	show_section(clampi(shown + d, 0, sections.size() - 1))


func _on_pick(i: int) -> void:
	if query != "":
		_open_result(i)
	else:
		show_section(i)


func _open_result(i: int) -> void:
	if i < 0 or i >= results.size():
		return
	var r: Dictionary = results[i]
	if int(r.book) != book:
		book = int(r.book)
		book_pick.select(book)
		sections = load_book(version, book)
	show_section(int(r.section))


# ---------------------------------------------------------------- search

## Search every book for `q` (case-insensitive). An empty query goes back to the contents.
func search(q: String) -> void:
	query = q.strip_edges()
	if search_box and search_box.text != q:
		search_box.text = q
	if query == "":
		results = []
		_fill_contents()
		show_section(maxi(shown, 0))
		return
	results = find_all(version, query)
	list.clear()
	var total := 0
	for r in results:
		total += int(r.count)
		var idx := list.add_item("%s  (%d)\n%s" % [r.title, r.count, r.snippet])
		list.set_item_tooltip(idx, "%s — %s" % [BOOKS[int(r.book)], r.title])
	count_label.text = ("No matches for “%s”." % query) if results.is_empty() else \
		"“%s”: %d matches in %d sections%s." % [query, total, results.size(), " (first %d shown)" % MAX_RESULTS if results.size() >= MAX_RESULTS else ""]
	if not results.is_empty():
		list.select(0)
		_open_result(0)


## [{book, section, title, count, snippet}] for every section containing `q`, best first.
static func find_all(ver: String, q: String) -> Array:
	var out: Array = []
	var ql := q.to_lower()
	for bi in BOOKS.size():
		var secs := load_book(ver, bi)
		for si in secs.size():
			var sct: Dictionary = secs[si]
			var pl := str(sct.plain).to_lower()
			var n := pl.count(ql)
			var in_title := str(sct.title).to_lower().find(ql) >= 0
			if n == 0 and not in_title:
				continue
			out.append({"book": bi, "section": si, "title": str(sct.title), "count": n,
				"score": n + (50 if in_title else 0) + (5 if bi == 0 else 0),
				"snippet": snippet(str(sct.plain), q)})
	out.sort_custom(func(a, b): return int(a.score) > int(b.score))
	if out.size() > MAX_RESULTS:
		out.resize(MAX_RESULTS)
	return out


static func snippet(plain: String, q: String, width := 90) -> String:
	var at := plain.to_lower().find(q.to_lower())
	if at < 0:
		return plain.substr(0, width).replace("\n", " ").strip_edges()
	var from := maxi(0, at - width / 3)
	var s := plain.substr(from, width).replace("\n", " ").strip_edges()
	return ("…" if from > 0 else "") + s + ("…" if from + width < plain.length() else "")


## Mark every match of `q` in the text (never inside a BBCode tag).
static func highlight(bb: String, q: String) -> String:
	if q == "":
		return bb
	var parts := RegEx.create_from_string("(\\[[^\\[\\]]*\\])").search_all(bb)
	var out := ""
	var at := 0
	var esc := RegEx.create_from_string("([.\\\\+*?^$(){}|\\[\\]])").sub(q, "\\\\$1", true)
	var hit := RegEx.create_from_string("(?i)(" + esc + ")")
	var mark := "[bgcolor=#%s]$1[/bgcolor]" % HIT.to_html(false)
	for m in parts:
		out += hit.sub(bb.substr(at, m.get_start() - at), mark, true)
		out += m.get_string()
		at = m.get_end()
	out += hit.sub(bb.substr(at), mark, true)
	return out
