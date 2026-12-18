class_name CampaignPanel
extends Node
## The campaign window on the table (step 9), opened with "Campaign" in the top bar.
## GM: Scenes, Session, Interlude, Log, Journal, Quests, Notes (private). Online players see Log,
## Journal (they write too), Quests and Interlude from the view the GM's game shares.
## The campaign itself (rules/campaign.gd) lives in Session.campaign on the GM's device only.

const GM_TABS := ["Scenes", "Session", "Story", "AI GM", "Interlude", "Spend", "Craft", "Housing", "Log", "Journal", "Quests", "Notes"]
const PLAYER_TABS := ["Story", "Interlude", "Spend", "Craft", "Housing", "Log", "Journal", "Quests"]
const AUTOSAVE := 20.0

var tb: Node3D
var panel: PanelContainer
var body: VBoxContainer
var tab := "Log"
var _save_t := 0.0
var _save_fail := ""     # PRIVATE BUILD 2026-12-18 (safe saves; Claude Opus): the save failure last logged
var gather_gm_bonus := 0      # PRIVATE BUILD (inventory): the GM's bonus box for gathering (tools give no number)
var _sent_hash := 0
var _share_t := 0.0             # PRIVATE BUILD 2026-12-18 (host load; Claude Opus): time since the last share check
var _edit_id := ""               # journal entry being edited
var _new_scene_name := "New scene"
var _summary := ""


func _init(table: Node3D) -> void:
	tb = table


func camp() -> Campaign:
	return Session.campaign if not tb.is_client() else null


func is_gm() -> bool:
	return not tb.is_client()


## Is there a campaign at this table (the GM's, or one shared with this player)?
func active() -> bool:
	return camp() != null or not tb.campaign_view.is_empty()


## The campaign as this screen may show it.
func view() -> Dictionary:
	if camp():
		var v := camp().public_view()
		v.notes = camp().notes
		return v
	return tb.campaign_view


func is_open() -> bool:
	return panel != null and panel.visible


func close() -> void:
	if is_open():
		panel.visible = false
		tb._sync_tools()


func toggle() -> void:
	if panel == null:
		_build()
	panel.visible = not panel.visible
	tb._sync_tools()
	if panel.visible:
		var tabs: Array = GM_TABS if is_gm() else PLAYER_TABS
		if not tabs.has(tab):
			tab = tabs[0]
		refresh()


## The table opened a campaign scene (GM / offline).
func after_open() -> void:
	var c := camp()
	if c == null:
		return
	tb._log("[color=#8a5a1e]Campaign [b]%s[/b] — scene: %s.%s[/color]" % [c.name, str(c.scene(c.current_scene).get("name", "?")),
		"" if not AiGm.quick_of(c).is_empty() else (" Session %d." % c.session) if c.session > 0 else " Start a session from Campaign → Session."])


## PRIVATE BUILD 2026-12-18 (safe saves; Claude Opus): only_if_changed (the autosave) skips a file whose text
## is the same as its last good save; a failed save goes to the table log once, not every 20 s.
func save_now(only_if_changed := false) -> void:
	var c := camp()
	if c == null:
		return
	const SafeFile := preload("res://rules/safe_file.gd")
	var why := ""
	if c.save_scene(c.current_scene, tb.state.to_dict(), only_if_changed) != OK:
		why = SafeFile.last_error
	if c.save(only_if_changed) != OK:
		why = SafeFile.last_error
	if why != "" and why != _save_fail:
		tb._log("[color=#b03a2e]Campaign not saved: %s. The last saved copy is unchanged.[/color]" % why)
	_save_fail = why


func _exit_tree() -> void:
	save_now()


func _process(delta: float) -> void:
	var c := camp()
	if c == null:
		return
	_save_t += delta
	if _save_t >= AUTOSAVE:
		_save_t = 0.0
		save_now(true)      # PRIVATE BUILD 2026-12-18 (safe saves; Claude Opus): skip when nothing changed
	# online: share the campaign view with the players when it changes
	# PRIVATE BUILD 2026-12-18 (host load; Claude Opus): checked on the table's 0.25 s timer, not every frame
	_share_t += delta
	if _share_t < TableNet.SNAPSHOT_EVERY:
		return
	_share_t = 0.0
	if tb.net and tb.net.role == "host" and tb.net.link.open and not tb.net.peers.is_empty():
		var v := c.public_view()
		var h := JSON.stringify(v).hash()
		if h != _sent_hash:
			_sent_hash = h
			for pid in tb.net.peers:
				tb.net.link.send(int(pid), {"k": "camp", "view": v})


## A player just joined: send the view straight away.
func send_to(peer: int) -> void:
	if camp():
		tb.net.link.send(peer, {"k": "camp", "view": camp().public_view()})


## The player's game got the GM's campaign view.
func got_view(v: Dictionary) -> void:
	var first: bool = tb.campaign_view.is_empty()
	tb.campaign_view = v
	var b: Control = tb.ui.get_child(0).find_child("CampaignButton", true, false)
	if b:
		b.visible = true
	if first:
		tb._log("[color=#8a5a1e]This table is the campaign [b]%s[/b]. Campaign (top bar) has the log, journal, quests and interludes.[/color]" % str(v.get("name", "")))
	refresh()


# ================================================================ UI

func _build() -> void:
	var root: Control = tb.ui.get_child(0)
	panel = tb._panel(root)
	panel.anchor_bottom = 1
	if tb.touch_ui():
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
	var h: Label = tb._heading("Campaign")
	h.name = "Title"
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(h)
	top.add_child(tb._button("Close", toggle))
	var tabs := HFlowContainer.new()
	v.add_child(tabs)
	panel.set_meta("tabs", tabs)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.follow_focus = true
	v.add_child(sc)
	body = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 6)
	sc.add_child(body)
	panel.visible = false


func refresh() -> void:
	if panel == null or not panel.visible:
		return
	var tabs: HFlowContainer = panel.get_meta("tabs")
	for c in tabs.get_children():
		c.queue_free()
	for t in (GM_TABS if is_gm() else PLAYER_TABS):
		var b: Button = tb._button(t, func(): tab = t; refresh())
		b.toggle_mode = true
		b.set_pressed_no_signal(t == tab)      # the open tab is gold
		tabs.add_child(b)
	(panel.find_child("Title", true, false) as Label).text = "Campaign — %s" % str(view().get("name", ""))
	for c in body.get_children():
		c.queue_free()
	match tab:
		"Scenes":
			_scenes_tab()
		"Session":
			_session_tab()
		"Interlude":
			_interlude_tab()
		"Spend":
			_spend_tab()
		"Craft":
			_craft_tab()
		"Story":
			_story_tab()
		"Housing":
			_housing_tab()
		"AI GM":
			_ai_tab()
		"Log":
			_log_tab()
		"Journal":
			_journal_tab()
		"Quests":
			_quests_tab()
		"Notes":
			_notes_tab()


func _t(bb: String) -> RichTextLabel:
	var r: RichTextLabel = tb._rich(bb)
	r.fit_content = true
	return r


func _row() -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	body.add_child(h)
	return h


## A row of buttons that wraps onto more lines instead of running off the screen.
func _flow_row() -> HFlowContainer:
	var h := HFlowContainer.new()
	h.add_theme_constant_override("h_separation", 6)
	h.add_theme_constant_override("v_separation", 6)
	body.add_child(h)
	return h


## A session's log in a fixed-height box under its buttons (the buttons don't move as it grows).
func _session_log(lines: Array) -> void:
	if lines.is_empty():
		return
	var sc := ScrollContainer.new()
	sc.custom_minimum_size.y = 120
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(vb)
	for line in lines:
		vb.add_child(_t("  " + _dim(str(line))))
	body.add_child(sc)
	var to_end := func():
		if is_instance_valid(sc):
			sc.scroll_vertical = int(sc.get_v_scroll_bar().max_value)
	to_end.call_deferred()


func _edit(text: String, placeholder: String, cb: Callable) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.placeholder_text = placeholder
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.text_changed.connect(cb)
	return e


static func when(unix: int) -> String:
	if unix <= 0:
		return ""
	var d := Time.get_datetime_dict_from_unix_time(unix)
	return "%04d-%02d-%02d" % [d.year, d.month, d.day]


func _dim(s: String) -> String:
	return "[color=#7a6446]%s[/color]" % s


# ---------------------------------------------------------------- scenes (GM)

func _scenes_tab() -> void:
	var c := camp()
	body.add_child(_t(_dim("Each scene is a map with its own tokens, terrain and fog. Switching saves this one; the party's tokens come along and every player follows.")))
	for s in c.scenes:
		var sid := str(s.id)
		var r := _row()
		var cur := sid == c.current_scene
		var l := Label.new()
		l.text = ("▶ " if cur else "   ") + str(s.name)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if cur:
			l.add_theme_color_override("font_color", Color("8a5a1e"))
		r.add_child(l)
		if not cur:
			r.add_child(tb._button("Switch here", switch_scene.bind(sid)))
		var ren: Button = tb._button("Rename", func(): _rename_scene(sid))
		r.add_child(ren)
		if c.scenes.size() > 1:
			var del: Button = tb._button("Delete", func(): _delete_scene(sid))
			r.add_child(del)
	var r2 := _row()
	r2.add_child(_edit(_new_scene_name, "New scene's name", func(t): _new_scene_name = t))
	r2.add_child(tb._button("New empty scene", func(): _add_scene(false)))
	r2.add_child(tb._button("Copy this map", func(): _add_scene(true)))


func _add_scene(copy: bool) -> void:
	var c := camp()
	var title := _new_scene_name.strip_edges() if _new_scene_name.strip_edges() != "" else "New scene"
	var d := {}
	if copy:
		d = tb.state.to_dict().duplicate(true)
		d.tokens = (d.tokens as Array).filter(func(t): return str(t.get("kind", "")) != "pc")
		d.erase("seats")
		d.erase("log")
		d.map.name = title
	c.add_scene(title, d)
	c.add_log("scene", "New scene: %s" % title)
	c.save()
	refresh()


func _rename_scene(sid: String) -> void:
	var c := camp()
	var v: VBoxContainer = tb._open_modal("Rename scene")
	var e := LineEdit.new()
	e.text = str(c.scene(sid).get("name", ""))
	v.add_child(e)
	var r := HBoxContainer.new()
	v.add_child(r)
	r.add_child(tb._button("Rename", func():
		c.rename_scene(sid, e.text.strip_edges())
		c.save()
		tb._close_modal()
		refresh()))
	r.add_child(tb._button("Cancel", tb._close_modal))
	e.grab_focus.call_deferred()


func _delete_scene(sid: String) -> void:
	var c := camp()
	var ok: String = await tb._ask("Delete scene?", "Delete [b]%s[/b] and its map? This can't be undone." % str(c.scene(sid).get("name", "")),
		[{"id": "yes", "label": "Delete it"}, {"id": "no", "label": "Keep it"}])
	if ok != "yes":
		return
	var was_current := sid == c.current_scene
	if was_current:
		var other := ""
		for s in c.scenes:
			if str(s.id) != sid:
				other = str(s.id)
				break
		switch_scene(other)
	c.remove_scene(sid)
	c.save()
	refresh()


## Save this scene, open another; the party's tokens (and who controls them) come along.
func switch_scene(sid: String) -> void:
	var c := camp()
	if c == null or sid == c.current_scene or c.scene(sid).is_empty():
		return
	if tb.in_combat():
		tb._log("[color=#9c2a1c]End the fight before switching scenes.[/color]")
		return
	var here: Dictionary = tb.state.to_dict()
	var pcs: Array = (here.tokens as Array).filter(func(t): return str(t.get("kind", "")) == "pc")
	var seats: Dictionary = here.get("seats", {}).duplicate(true)
	# the scene keeps its own tokens but not the party (they travel)
	var saved := here.duplicate(true)
	saved.tokens = (saved.tokens as Array).filter(func(t): return str(t.get("kind", "")) != "pc")
	saved.seats = {}
	c.save_scene(c.current_scene, saved)
	var d := c.load_scene(sid)
	if d.is_empty():
		var st := TableState.new()
		st.map.name = str(c.scene(sid).name)
		d = st.to_dict()
	d.tokens = (d.get("tokens", []) as Array).filter(func(t): return str(t.get("kind", "")) != "pc")
	d.log = here.get("log", [])
	tb.apply_state_dict(d)
	# bring the party: new ids in this scene, seats remapped
	var remap := {}
	for t in pcs:
		var nt: Dictionary = t.duplicate(true)
		var old := int(nt.id)
		nt.erase("id")
		var n := BattleMap.size_cells(str(nt.get("size", "Medium")))
		var cell: Vector2i = tb.state.free_cell_near(Vector2i(3, tb.state.map.height / 2), n)
		nt.cell = [cell.x, cell.y]
		var added: Dictionary = tb.state.add_token(nt)
		remap[old] = int(added.id)
	for k in seats:
		seats[k].tokens = (seats[k].get("tokens", []) as Array).map(func(x): return remap.get(int(x), -1)).filter(func(x): return x >= 0)
	tb.state.seats = seats
	tb.reload_characters()      # the travelling characters under their new token ids
	tb._rebuild_tokens()
	tb._refresh_token_list()
	c.current_scene = sid
	c.add_log("scene", "The party moved to %s." % str(c.scene(sid).name))
	c.save()
	tb._log("[color=#8a5a1e]Scene: [b]%s[/b][/color]" % str(c.scene(sid).name))
	if tb.vr:
		tb.vr.tabletop()
	refresh()


# ---------------------------------------------------------------- session (GM)

func _session_tab() -> void:
	var c := camp()
	if c.session == 0 or int(c.sessions[-1].get("ended", 0)) > 0:
		body.add_child(_t("No session running. %s" % _dim("Sessions so far: %d." % c.sessions.size())))
		body.add_child(tb._button("Start session %d" % (c.session + 1), func():
			c.start_session()
			_apply_rest()
			c.save()
			tb._log("[color=#8a5a1e]Session %d started.[/color]" % c.session)
			refresh()))
	else:
		body.add_child(_t("[b]Session %d[/b] is running (started %s)." % [c.session, when(int(c.sessions[-1].started))]))
		body.add_child(tb._button("End session…", func(): end_session_wizard()))
	if not c.sessions.is_empty():
		body.add_child(tb._heading("Past sessions"))
		for i in range(c.sessions.size() - 1, -1, -1):
			var s: Dictionary = c.sessions[i]
			body.add_child(_t("[b]Session %d[/b] %s  %s" % [int(s.n), _dim(when(int(s.started))), str(s.get("summary", ""))]))


## Rest from the last interlude: the party's temporary HP / Mana wait for the first fight.
func _apply_rest() -> void:
	for t in party_tokens():
		var s: Dictionary = tb.sheet_of(t)
		if int(s.get("temp_hp", 0)) > 0 or int(s.get("temp_mana", 0)) > 0:
			t.rest_temp_hp = int(s.get("temp_hp", 0))
			t.rest_temp_mana = int(s.get("temp_mana", 0))
			s.temp_hp = 0
			s.temp_mana = 0
			tb.store_sheet(t, s)
			tb._log("[b]%s[/b] is well rested: +%d temporary HP / +%d Mana in the first fight." % [t.name, int(t.rest_temp_hp), int(t.rest_temp_mana)])


## The party at the table: character tokens.
func party_tokens() -> Array:
	return tb.state.tokens.filter(func(t): return str(t.get("kind", "")) == "pc")


func key_of_token(t: Dictionary) -> String:
	return Campaign.char_key(tb.sheet_of(t), str(t.get("owner", "")))


func token_of_key(key: String) -> Dictionary:
	for t in party_tokens():
		if key_of_token(t) == key:
			return t
	return {}


## End of session: summary, awards for the party, then the interlude's IP (rulebook guide).
func end_session_wizard() -> void:
	var c := camp()
	var v: VBoxContainer = tb._open_modal("End session %d" % c.session)
	v.add_child(_t("What happened this session? (goes into the campaign log)"))
	var te := TextEdit.new()
	te.custom_minimum_size = Vector2(540, 100)
	te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	v.add_child(te)
	v.add_child(_t("[b]Awards[/b] for the ticked characters (written into their sheets):"))
	var picks := {}
	for t in party_tokens():
		var cb := CheckBox.new()
		cb.text = str(t.name)
		cb.button_pressed = true
		picks[int(t.id)] = cb
		v.add_child(cb)
	if picks.is_empty():
		v.add_child(_t(_dim("No characters on the table.")))
	var ar := HBoxContainer.new()
	v.add_child(ar)
	var exp_box := SpinBox.new()
	exp_box.max_value = 5000
	exp_box.step = 25
	exp_box.value = 100
	exp_box.prefix = "EXP"
	ar.add_child(exp_box)
	var clim_box := SpinBox.new()
	clim_box.max_value = 100000
	clim_box.step = 50
	clim_box.prefix = "Clim"
	ar.add_child(clim_box)
	v.add_child(_t("[b]Interlude[/b] before the next session:"))
	var ip_opt := OptionButton.new()
	for i in 4:
		ip_opt.add_item(["0 IP: no break (not much happened)", "1 IP: days (a short adventure)",
			"2 IP: weeks (a medium adventure)", "3 IP: months (a long adventure)"][i], i)
	ip_opt.select(1)
	v.add_child(ip_opt)
	var r := HBoxContainer.new()
	v.add_child(r)
	r.add_child(tb._button("End session", func():
		finish_session(te.text.strip_edges(), int(exp_box.value), int(clim_box.value), ip_opt.get_selected_id(),
			picks.keys().filter(func(id): return (picks[id] as CheckBox).button_pressed))
		tb._close_modal()))
	r.add_child(tb._button("Cancel", tb._close_modal))


## What the wizard does (tests call it directly).
func finish_session(summary: String, e: int, cl: int, ip: int, token_ids: Array) -> void:
	var c := camp()
	var names := []
	for id in token_ids:
		var t: Dictionary = tb.state.token(int(id))
		if (e > 0 or cl > 0) and tb.adjust_character(t, e, 0, cl, {}):
			names.append(str(t.name))
	c.end_session(summary)
	if not names.is_empty():
		c.add_log("award", "%s: +%d EXP%s." % [", ".join(names), e, (", +%d Clim" % cl) if cl > 0 else ""])
	if ip > 0:
		Interlude.start(c, ip, party_tokens().map(func(t): return {"key": key_of_token(t), "name": str(t.name)}))
	save_now()
	tb._log("[color=#8a5a1e]Session %d ended.%s[/color]" % [c.session, (" Interlude: %d IP each (Campaign, Interlude tab)." % ip) if ip > 0 else ""])
	tab = "Interlude" if ip > 0 else "Session"
	refresh()


# ---------------------------------------------------------------- interlude

const MODE_TEXT := {"auto": "Auto: the app resolves every action",
	"approve": "Approve: clear-cut actions apply; judgment ones come to you",
	"tracking": "Tracking: actions are recorded; you apply the effects"}


func _interlude_tab() -> void:
	var v := view()
	var il: Dictionary = v.get("interlude", {})
	var c := camp()
	if c:
		var mr := _row()
		var ml := Label.new()
		ml.text = "Actions: "
		mr.add_child(ml)
		var mo := OptionButton.new()
		for i in Campaign.INTERLUDE_MODES.size():
			mo.add_item(MODE_TEXT[Campaign.INTERLUDE_MODES[i]], i)
		mo.select(maxi(0, Campaign.INTERLUDE_MODES.find(str(c.settings.get("interlude_mode", "approve")))))
		mo.item_selected.connect(func(i): c.settings.interlude_mode = Campaign.INTERLUDE_MODES[i]; c.save())
		mo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mr.add_child(mo)
	if not bool(il.get("active", false)):
		body.add_child(_t("No interlude running. %s" % _dim("The end-session wizard starts one, or start one here.")))
		if c:
			var r := _row()
			for ip in [1, 2, 3]:
				r.add_child(tb._button("Start: %d IP" % ip, func():
					Interlude.start(c, ip, party_tokens().map(func(t): return {"key": key_of_token(t), "name": str(t.name)}))
					c.save()
					refresh()))
		return
	body.add_child(_t("[b]Interlude[/b]: %d IP each this arc. Unspent IP is lost when it ends; the first errand is free." % int(il.get("ip", 0))))
	if c:
		var reqs: Array = (c.interlude.get("requests", []) as Array).filter(func(q): return str(q.status) == "waiting")
		if not reqs.is_empty():
			body.add_child(tb._heading("Waiting for you"))
		for q in reqs:
			body.add_child(_t("[b]%s[/b]: %s%s %s" % [str(q.name), str(Interlude.ACTIONS[q.action].name), Interlude._detail_text(q.detail),
				_dim(str(q.get("roll", "")))]))
			var rr := _row()
			var ans := TextEdit.new()       # answers can run long: a wrapping box
			ans.placeholder_text = "Your answer (what they find, the price, the item's properties...)"
			ans.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			ans.custom_minimum_size.y = 70
			rr.add_child(ans)
			var qid := str(q.id)
			rr.add_child(tb._button("Send", func():
				Interlude.answer(c, qid, ans.text.strip_edges() if ans.text.strip_edges() != "" else "Done.")
				c.save()
				refresh()))
	var chars: Dictionary = il.get("chars", {})
	for key in chars:
		var me: Dictionary = chars[key]
		body.add_child(tb._heading("%s: %d IP, %d errand%s left" % [str(me.name), int(me.ip), int(me.ep), "" if int(me.ep) == 1 else "s"]))
		for e in me.get("done", []):
			body.add_child(_t("  - " + str(e.get("result", e.get("name", "")))))
		var t := token_of_key(str(key))
		var mine: bool = c != null or (not t.is_empty() and tb.my_tokens.has(int(t.id)))
		if mine and (int(me.ip) > 0 or int(me.ep) > 0):
			body.add_child(tb._button("Choose an action for %s..." % str(me.name), action_dialog.bind(str(key))))
	if c:
		body.add_child(tb._button("End the interlude (next arc)", func():
			Interlude.finish(c)
			c.save()
			refresh()))


## Pick an interlude action, then its details.
func action_dialog(key: String) -> void:
	var t := token_of_key(key)
	var sheet: Dictionary = tb.sheet_of(t) if not t.is_empty() else {}
	var outer: VBoxContainer = tb._open_modal("Interlude action: %s" % str(sheet.get("name", key)))
	var sc := ScrollContainer.new()      # the list is taller than a phone screen
	sc.custom_minimum_size = Vector2(560, minf(560.0, tb.get_viewport().get_visible_rect().size.y - 200.0))
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(v)
	for id in Interlude.ORDER:
		var a: Dictionary = Interlude.ACTIONS[id]
		var chk: Dictionary = Interlude.can(camp(), key, id, sheet, tb.rd) if camp() else _client_can(key, id, sheet)
		var cost := ("%d IP" % int(a.ip)) if not bool(a.get("errand", false)) else "errand"
		var b: Button = tb._button("%s (%s): %s" % [a.name, cost, a.text], _action_details.bind(key, id))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.disabled = not bool(chk.ok)
		if b.disabled:
			b.text += "  [%s]" % str(chk.why)
		v.add_child(b)
	outer.add_child(tb._button("Cancel", tb._close_modal))


## Online player's own check (the GM's game checks again).
func _client_can(key: String, id: String, sheet: Dictionary) -> Dictionary:
	var me: Dictionary = tb.campaign_view.get("interlude", {}).get("chars", {}).get(key, {})
	var a: Dictionary = Interlude.ACTIONS[id]
	if me.is_empty():
		return {"ok": false, "why": "not in this interlude"}
	if bool(a.get("errand", false)):
		return {"ok": int(me.ep) > 0 or int(me.ip) > 0, "why": "no points left"}
	if id == "recover" and (sheet.get("injuries", []) as Array).is_empty():
		return {"ok": false, "why": "no injuries"}
	return {"ok": int(me.ip) >= int(a.ip), "why": "no IP left"}


func _action_details(key: String, id: String) -> void:
	var t := token_of_key(key)
	var sheet: Dictionary = tb.sheet_of(t) if not t.is_empty() else {}
	var a: Dictionary = Interlude.ACTIONS[id]
	var v: VBoxContainer = tb._open_modal(str(a.name))
	v.add_child(_t(str(a.text)))
	var detail := {}
	match id:
		"recover", "infirmary":
			_detail_opt(v, detail, "injury", "Injury ", sheet.get("injuries", []))
		"hatch", "grow", "train_animal":
			var stage: String = {"hatch": "egg", "grow": "young", "train_animal": "grown"}[id]
			var ans: Array = (sheet.get("animals", []) as Array).filter(func(a): return str(a.stage) == stage)
			var names: Array = ans.map(func(a): return "%s (%s)" % [a.name, a.species])
			_detail_opt(v, detail, "animal_label", "Animal ", names)
			detail.animal = str(ans[0].id) if not ans.is_empty() else ""
			v.get_child(v.get_child_count() - 1).get_child(1).item_selected.connect(func(i): detail.animal = str(ans[i].id))
		"heal":
			var opts := []
			for o in party_tokens():
				if int(o.id) != int(t.get("id", -1)):
					for inj in o.get("injuries", []):
						opts.append("%s: %s" % [o.name, inj])
			if opts.is_empty():
				v.add_child(_t(_dim("Nobody else at the table has an injury.")))
			else:
				_detail_opt(v, detail, "pick", "Heal ", opts)
		"gather":
			_detail_opt(v, detail, "material", "Material ", Interlude.GATHER_MATERIALS)
		"research":
			_detail_text(v, detail, "topic", "Topic (e.g. the history of Westria)")
			_detail_opt(v, detail, "skill", "Skill ", RulesConst.SKILLS.keys())
		"investigate":
			_detail_text(v, detail, "topic", "Topic, person or organization")
		"appraise":
			_detail_text(v, detail, "items", "Which items (up to two)")
		"shop":
			_detail_text(v, detail, "items", "What you sell")
		"mentor":
			# students: party members (they spend an EP and can unlock the class) and anyone else by name
			var picked := {}
			var others := {"text": ""}
			var sync := func():
				var names: Array = picked.keys().filter(func(k): return bool(picked[k]))
				for x in str(others.text).split(",", false):
					if str(x).strip_edges() != "":
						names.append(str(x).strip_edges())
				detail.student = ", ".join(names)
			for o in party_tokens():
				if int(o.id) == int(t.get("id", -1)):
					continue
				var cb := CheckBox.new()
				cb.text = str(o.name)
				var nm := str(o.name)
				cb.toggled.connect(func(on): picked[nm] = on; sync.call())
				v.add_child(cb)
			var oe := LineEdit.new()
			oe.placeholder_text = "Others (NPCs), separated by commas"
			oe.text_changed.connect(func(x): others.text = x; sync.call())
			v.add_child(oe)
			v.add_child(_t(_dim("One student at a time; a Dojo teaches 1 / 2 / 4 more (one use per interlude). Each party student spends an errand point and can unlock the class without IP (Campaign, Spend).")))
		"appraise_ws":
			_detail_text(v, detail, "items", "Which item")
		"class_action":
			_detail_text(v, detail, "note", "Which ability, and what you do")
		"repair", "siphon":
			_detail_text(v, detail, "items", "Which item")
		"biohack":
			var genes := []
			for sr in tb.rd.get_list("ancestries"):
				if "chimera" in str(sr.get("primaryRace", sr.get("race", ""))).to_lower() or "chimera" in str(sr.get("name", "")).to_lower():
					for k in ["trait1", "trait2", "trait3", "ability1", "ability2"]:
						var ab: Dictionary = tb.rd.by_index(str(sr.get(k, "")))
						if not ab.is_empty() and ab.has("trueAbilityId"):
							genes.append(ab)
			_detail_opt(v, detail, "gene_label", "Gene ", genes.map(func(g): return str(g.name)))
			detail.gene = str(genes[0].trueAbilityId) if not genes.is_empty() else ""
			if not genes.is_empty():
				v.get_child(v.get_child_count() - 1).get_child(1).item_selected.connect(func(i): detail.gene = str(genes[i].trueAbilityId))
		"glove":
			_detail_opt(v, detail, "type", "Glove ", ["gamma", "sigma", "delta"])
			_detail_opt(v, detail, "skill", "Delta skill ", RulesConst.SKILLS.keys())
		"sow":
			_detail_text(v, detail, "seed", "Seed (e.g. carrots, rare herb)")
			_detail_opt(v, detail, "material", "Grows ", ["Food", "Alchemy units", "Herbs"])
			_detail_text(v, detail, "units", "Yield per plot (units, from the GM)")
			_detail_text(v, detail, "difficulty", "Difficulty per plot (from the GM)")
			_detail_text(v, detail, "plots", "Plots (1-10)")
			_detail_opt(v, detail, "qi_label", "Infuse Qi ", ["no", "yes"])
			v.get_child(v.get_child_count() - 1).get_child(1).item_selected.connect(func(i): detail.qi = i == 1)
			_detail_opt(v, detail, "bountiful_label", "Bountiful Harvest ", ["no", "yes"])
			v.get_child(v.get_child_count() - 1).get_child(1).item_selected.connect(func(i): detail.bountiful = i == 1)
		"deconstruct":
			var its: Array = (sheet.get("items", {}) as Dictionary).keys()
			var nm: Array = its.map(func(k): return str(tb.rd.find("items", "itemId", str(k)).get("name", k)))
			_detail_opt(v, detail, "item_label", "Item ", nm)
			detail.item = str(its[0]) if not its.is_empty() else ""
			v.get_child(v.get_child_count() - 1).get_child(1).item_selected.connect(func(i): detail.item = str(its[i]))
			_detail_opt(v, detail, "material", "Into ", ["Iron", "Pine", "Hunter (leather)", "Alchemy units", "Magical Fuel", "Junk"])
		"procure":
			_detail_text(v, detail, "item", "Which base item (and how many)")
		"talisman":
			var ch := Character.from_dict(sheet)
			var sp: Array = []
			for idx in ch.abilities:
				var e: Dictionary = tb.rd.by_index(str(idx))
				if "Spell" in str(e.get("keywords", "")):
					sp.append(e)
			_detail_opt(v, detail, "spell_label", "Spell ", sp.map(func(e): return str(e.name)))
			detail.spell = str(sp[0].trueAbilityId) if not sp.is_empty() else ""
			v.get_child(v.get_child_count() - 1).get_child(1).item_selected.connect(func(i): detail.spell = str(sp[i].trueAbilityId))
	var r2 := HBoxContainer.new()
	v.add_child(r2)
	r2.add_child(tb._button("Do it", func():
		tb._close_modal()
		do_action(key, id, detail)))
	r2.add_child(tb._button("Back", action_dialog.bind(key)))


func _detail_opt(v: Control, detail: Dictionary, field: String, label: String, items: Array) -> void:
	var r := HBoxContainer.new()
	var l := Label.new()
	l.text = label
	r.add_child(l)
	var o := OptionButton.new()
	for it in items:
		o.add_item(str(it))
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail[field] = str(items[0]) if not items.is_empty() else ""
	o.item_selected.connect(func(i): detail[field] = str(items[i]))
	r.add_child(o)
	v.add_child(r)


func _detail_text(v: Control, detail: Dictionary, field: String, placeholder: String) -> void:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.text_changed.connect(func(x): detail[field] = x)
	v.add_child(e)


## Takes an interlude action (the GM's game runs it; a player's game asks the GM's game).
func do_action(key: String, id: String, detail: Dictionary, peer := 0) -> void:
	var c := camp()
	if c == null:
		tb.net.intent({"what": "camp_interlude", "key": key, "action": id, "detail": detail})
		return
	var t := token_of_key(key)
	if t.is_empty() or not Interlude.ACTIONS.has(id):
		return
	var sheet: Dictionary = tb.sheet_of(t)
	var chk := Interlude.can(c, key, id, sheet, tb.rd)
	if not chk.ok:
		if peer > 0:
			tb.net.toast(peer, "%s: %s" % [Interlude.ACTIONS[id].name, chk.why])
		return
	var target := {}
	var target_sheet := {}
	if id == "heal" and str(detail.get("pick", "")) != "":
		var parts := str(detail.pick).split(": ", true, 1)
		for o in party_tokens():
			if str(o.name) == parts[0]:
				target = o
				target_sheet = tb.sheet_of(o)
				detail.injury = parts[1] if parts.size() > 1 else ""
	var mode := str(c.settings.get("interlude_mode", "approve"))
	var res := Interlude.resolve(tb.rd, c, key, id, sheet, detail, tb.dice, mode, target_sheet)
	if not (res.sheet as Dictionary).is_empty():
		tb.store_sheet(t, res.sheet)
	if not target.is_empty() and not (res.target_sheet as Dictionary).is_empty():
		tb.store_sheet(target, res.target_sheet)
	tb._log("[color=#8a5a1e][Interlude][/color] " + str(res.text))
	if id == "mentor" and mode != "tracking":
		for nm in res.get("students", []):
			for o in party_tokens():
				if str(o.name) != str(nm) or int(o.id) == int(t.id):
					continue
				var tr := Interlude.teach(tb.rd, c, key_of_token(o), tb.sheet_of(o))
				if tr.ok:
					tb.store_sheet(o, tr.sheet)
					tb._log("[color=#8a5a1e][Interlude][/color] %s learns from %s: 1 errand point spent, +1 IP to unlock the class (no IP of their own)." % [o.name, t.name])
				else:
					tb._log("[color=#8a5a1e][Interlude][/color] " + str(tr.why) + ".")
	c.save()
	if id == "craft" and mode != "tracking":
		open_crafting(key)
	refresh()


## The interlude's Crafting action: the character may now pick what to craft (Craft tab).
func open_crafting(key: String) -> void:
	var c := camp()
	if c:
		c.crafts[key] = {"kind": "craft", "pending": true}
		c.save()
	tab = "Craft"
	refresh()


# ---------------------------------------------------------------- log

func _log_tab() -> void:
	var v := view()
	var lg: Array = v.get("log", [])
	if lg.is_empty():
		body.add_child(_t(_dim("Nothing has happened yet.")))
	elif Speech.available():
		# text to speech: the newest session's entries, oldest first
		var rr := HBoxContainer.new()
		rr.add_theme_constant_override("separation", 4)
		var newest := int(lg[-1].get("session", 0))
		rr.add_child(tb._button("Read this session aloud", func():
			Speech.stop()
			for e in lg:
				if int(e.get("session", 0)) == newest:
					Speech.say(str(e.get("text", "")))))
		rr.add_child(tb._button("Stop", Speech.stop))
		body.add_child(rr)
	var last_session := -1
	for i in range(lg.size() - 1, maxi(-1, lg.size() - 301), -1):
		var e: Dictionary = lg[i]
		var sn := int(e.get("session", 0))
		if sn != last_session:
			last_session = sn
			body.add_child(tb._heading("Session %d" % sn if sn > 0 else "Before the first session"))
		body.add_child(_t("%s  %s" % [_dim(when(int(e.get("at", 0)))), str(e.get("text", ""))]))


# ---------------------------------------------------------------- journal

var _journal_new := ""


func _journal_tab() -> void:
	var v := view()
	body.add_child(_t(_dim("Everyone at the table can read the journal. Write what your character saw, found or wants to remember.")))
	var te := TextEdit.new()
	te.custom_minimum_size.y = 90
	te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	te.text = _journal_new
	te.placeholder_text = "New journal entry…"
	te.text_changed.connect(func(): _journal_new = te.text)
	body.add_child(te)
	body.add_child(tb._button("Add to the journal", func():
		if _journal_new.strip_edges() == "":
			return
		journal_add(_journal_new.strip_edges())
		_journal_new = ""
		refresh()))
	var my_key := str(Session.settings.get("player_key", ""))
	var entries: Array = v.get("journal", [])
	for i in range(entries.size() - 1, -1, -1):
		var e: Dictionary = entries[i]
		var eid := str(e.id)
		var mine := is_gm() or str(e.get("author_key", "")) == my_key
		body.add_child(tb._heading("%s  —  %s" % [str(e.get("author", "?")), when(int(e.get("at", 0)))]))
		if _edit_id == eid:
			var ed := TextEdit.new()
			ed.custom_minimum_size.y = 90
			ed.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
			ed.text = str(e.text)
			body.add_child(ed)
			var r := _row()
			r.add_child(tb._button("Save", func(): journal_edit(eid, ed.text); _edit_id = ""; refresh()))
			r.add_child(tb._button("Cancel", func(): _edit_id = ""; refresh()))
		else:
			body.add_child(_t(str(e.text)))
			if mine:
				var r2 := _row()
				r2.add_child(tb._button("Edit", func(): _edit_id = eid; refresh()))
				r2.add_child(tb._button("Delete", func(): journal_edit(eid, ""); refresh()))


func _author() -> String:
	if is_gm():
		return "GM"
	var mine: Array = tb.my_tokens
	if not mine.is_empty():
		return str(tb.state.token(int(mine[0])).get("name", Session.player_name()))
	return Session.player_name()


func journal_add(text: String) -> void:
	if camp():
		camp().add_journal(_author(), str(Session.settings.get("player_key", "")), text)
		camp().save()
	else:
		tb.net.intent({"what": "camp_journal_add", "text": text, "author": _author()})


func journal_edit(eid: String, text: String) -> void:
	if camp():
		camp().edit_journal(eid, text, str(Session.settings.get("player_key", "")), true)
		camp().save()
	else:
		tb.net.intent({"what": "camp_journal_edit", "eid": eid, "text": text})


# ---------------------------------------------------------------- quests

var _quest_title := ""
var _quest_notes := ""


func _quests_tab() -> void:
	var v := view()
	var qs: Array = v.get("quests", [])
	if is_gm():
		var r := _row()
		r.add_child(_edit(_quest_title, "New quest or lead", func(t): _quest_title = t))
		r.add_child(tb._button("Add", func():
			if _quest_title.strip_edges() == "":
				return
			camp().add_quest(_quest_title.strip_edges(), _quest_notes.strip_edges())
			camp().save()
			_quest_title = ""
			_quest_notes = ""
			refresh()))
		body.add_child(_edit(_quest_notes, "Details (optional)", func(t): _quest_notes = t))
	if qs.is_empty():
		body.add_child(_t(_dim("No quests yet.")))
	for done in [false, true]:
		var some := qs.filter(func(q): return bool(q.get("done", false)) == done)
		if some.is_empty():
			continue
		body.add_child(tb._heading("Done" if done else "Open"))
		for q in some:
			var r2 := _row()
			if is_gm():
				var cb := CheckBox.new()
				cb.button_pressed = done
				var qid := str(q.id)
				cb.toggled.connect(func(on): camp().set_quest_done(qid, on); camp().save(); refresh())
				r2.add_child(cb)
			var l: RichTextLabel = _t(("[s]%s[/s]" if done else "[b]%s[/b]") % str(q.title) + (("  " + _dim(str(q.notes))) if str(q.get("notes", "")) != "" else ""))
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			r2.add_child(l)


# ---------------------------------------------------------------- notes (GM only)

var _note_new := ""


func _notes_tab() -> void:
	var c := camp()
	body.add_child(_t(_dim("Only you see these: secrets, NPCs, places, what the players don't know yet.")))
	var te := TextEdit.new()
	te.custom_minimum_size.y = 90
	te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	te.text = _note_new
	te.placeholder_text = "New note…"
	te.text_changed.connect(func(): _note_new = te.text)
	body.add_child(te)
	body.add_child(tb._button("Add note", func():
		if _note_new.strip_edges() == "":
			return
		c.add_note(_note_new.strip_edges())
		c.save()
		_note_new = ""
		refresh()))
	for i in range(c.notes.size() - 1, -1, -1):
		var n: Dictionary = c.notes[i]
		body.add_child(_t("%s  %s" % [_dim("Session %d · %s" % [int(n.get("session", 0)), when(int(n.get("at", 0)))]), str(n.text)]))


# ================================================================ online (GM side)

## A player's campaign intent (journal, interlude actions, spending, crafting).
func remote(peer: int, key: String, who: String, m: Dictionary) -> void:
	var c := camp()
	if c == null:
		return
	match str(m.get("what", "")):
		"camp_journal_add":
			var text := str(m.get("text", "")).strip_edges().substr(0, 4000)
			if text != "":
				c.add_journal(str(m.get("author", who)).substr(0, 60), key, text)
				c.save()
		"camp_interlude":
			var ckey := str(m.get("key", ""))
			var tk := token_of_key(ckey)
			var seat_tokens: Array = (tb.state.seats.get(key, {}).get("tokens", []) as Array).map(func(x): return int(x))
			if tk.is_empty() or not seat_tokens.has(int(tk.id)):
				tb.net.toast(peer, "That isn't your character.")
			else:
				do_action(ckey, str(m.get("action", "")), m.get("detail", {}) if typeof(m.get("detail")) == TYPE_DICTIONARY else {}, peer)
		"camp_spend":
			var st: Dictionary = tb.state.token(int(m.get("token", -1)))
			var seat_tok: Array = (tb.state.seats.get(key, {}).get("tokens", []) as Array).map(func(x): return int(x))
			if st.is_empty() or not seat_tok.has(int(st.id)) or typeof(m.get("creation")) != TYPE_DICTIONARY:
				tb.net.toast(peer, "That isn't your character.")
			else:
				var why := commit_purchase(st, m.creation)
				if why != "":
					tb.net.toast(peer, why)
		"camp_craft":
			var ck := str(m.get("key", ""))
			var ct := token_of_key(ck)
			var mine: Array = (tb.state.seats.get(key, {}).get("tokens", []) as Array).map(func(x): return int(x))
			if ct.is_empty() or not mine.has(int(ct.id)):
				tb.net.toast(peer, "That isn't your character.")
			else:
				craft_op(ck, str(m.get("op", "")), m.get("args", {}) if typeof(m.get("args")) == TYPE_DICTIONARY else {}, peer)
		"camp_house":
			house_op(str(m.get("op", "")), m.get("args", {}) if typeof(m.get("args")) == TYPE_DICTIONARY else {}, peer, key)
		"camp_declare":
			var dt: Dictionary = tb.state.token(int(m.get("token", -1)))
			var own: Array = (tb.state.seats.get(key, {}).get("tokens", []) as Array).map(func(x): return int(x))
			if not dt.is_empty() and own.has(int(dt.id)):
				tb.ai_gm.declare(str(dt.name), str(m.get("text", "")).left(500))
		"camp_roll":
			var own2: Array = (tb.state.seats.get(key, {}).get("tokens", []) as Array).map(func(x): return int(x))
			for p in tb.ai_gm.ai().get("pending", []):
				if str(p.id) == str(m.get("id", "")) and own2.has(int(p.token)):
					tb.ai_gm.roll_pending(str(p.id))
					break
		"camp_journal_edit":
			if not c.edit_journal(str(m.get("eid", "")), str(m.get("text", "")).substr(0, 4000), key, false):
				tb.net.toast(peer, "You can only change your own journal entries.")
			c.save()
	refresh()


# ================================================================ sheet clash (step 9 F)

## A player joined with `brought`. If the campaign keeps a different copy of that character, the
## GM sees what changed and picks which one to use. Returns the sheet to use.
func pick_sheet(player: String, owner_key: String, brought: Dictionary) -> Dictionary:
	var c := camp()
	if c == null:
		return brought
	var key := Campaign.char_key(brought, owner_key)
	var kept := c.sheet_of(key)
	if kept.is_empty():
		return brought
	var diff := Campaign.sheet_diff(kept, brought)
	if diff.is_empty():
		return brought
	var lines := ["[b]%s[/b] brought [b]%s[/b], and it differs from the campaign's copy:" % [player, str(brought.get("name", "?"))]]
	for d in diff:
		lines.append("  %s: campaign [b]%s[/b], theirs [b]%s[/b]" % [d.what, str(d.campaign) if str(d.campaign) != "" else "-", str(d.brought) if str(d.brought) != "" else "-"])
	var pick: String = await tb._ask("Which sheet?", "\n".join(lines), [
		{"id": "campaign", "label": "Use the campaign's copy (their file is updated to match)"},
		{"id": "theirs", "label": "Use the sheet they brought"}])
	c.add_log("sheet", "%s joined with %s; the GM used %s." % [player, str(brought.get("name", "?")),
		"the campaign's copy" if pick == "campaign" else "the sheet they brought"])
	return kept if pick == "campaign" else brought


# ================================================================ spending (step 9 D)

## New classes: only during an interlude (or at a table that isn't a campaign).
func new_class_allowed() -> bool:
	return bool(view().get("interlude", {}).get("active", false))


func _my_party() -> Array:
	if is_gm():
		return party_tokens()
	return party_tokens().filter(func(t): return tb.my_tokens.has(int(t.id)))


func _spend_tab() -> void:
	body.add_child(_t(_dim("Spend awarded EXP on class steps and breakthroughs at any rest. New classes are learned during an interlude (Learn Class gives the IP to unlock one). %s" %
		("An interlude is running: new classes are open." if new_class_allowed() else ""))))
	var mine := _my_party()
	if mine.is_empty():
		body.add_child(_t(_dim("No character of yours at the table.")))
	for t in mine:
		var sheet: Dictionary = tb.sheet_of(t)
		var ch := Character.from_dict(sheet)
		body.add_child(tb._heading("%s: %d EXP to spend, %d IP" % [ch.name, ch.exp_unspent, ch.ip]))
		if (sheet.get("creation", {}) as Dictionary).is_empty():
			body.add_child(_t(_dim("Made outside the creator: spend by hand.")))
			continue
		var b := CharacterBuilder.from_dict(sheet.creation, tb.rd)
		var r := _row()
		for c in b.classes:
			if int(c.steps) >= 8:
				continue
			var nm := str(b.class_data(c.id).get("name", c.id))
			var cid := str(c.id)
			var tid := int(t.id)
			var btn: Button = tb._button("%s step %d (100 EXP)" % [nm, int(c.steps) + 1], func(): quick_buy(tid, cid))
			btn.disabled = ch.exp_unspent < 100
			r.add_child(btn)
		body.add_child(tb._button("Level up %s: classes, breakthroughs, skill points..." % ch.name, open_levelup.bind(int(t.id))))


## Buys the next step of a class straight from the table. Steps that need choices (class skill
## points, heart, soul) send you to the level-up screen.
func quick_buy(token_id: int, class_id: String) -> void:
	var t: Dictionary = tb.state.token(token_id)
	var sheet: Dictionary = tb.sheet_of(t)
	var b := CharacterBuilder.from_dict(sheet.creation, tb.rd)
	b.set_class_steps(class_id, int(b.class_entry(class_id).steps) + 1)
	var r := LevelUp.apply(tb.rd, sheet, b.to_dict(), new_class_allowed())
	if not r.ok:
		tb._log("[color=#9c2a1c]%s — use Level up to make the choices this step needs.[/color]" % str(r.why))
		return
	send_purchase(t, b.to_dict())


## The level-up screen (the creator's spending steps) over the table.
func open_levelup(token_id: int) -> void:
	var t: Dictionary = tb.state.token(token_id)
	var sheet: Dictionary = tb.sheet_of(t)
	var cr: Control = load("res://ui/creator/creator.tscn").instantiate()
	cr.set_meta("vr_screen", true)      # Quest: one big screen, not cut into panels
	tb.ui.get_child(0).add_child(cr)
	cr.open_levelup(sheet, new_class_allowed(), func(out: Dictionary):
		cr.queue_free()
		if not out.is_empty():
			send_purchase(t, out.get("creation", {}))
		refresh())


## GM: apply; player: the GM's game checks and applies it.
func send_purchase(t: Dictionary, creation: Dictionary) -> void:
	if is_gm():
		var why := commit_purchase(t, creation)
		if why != "":
			tb._log("[color=#9c2a1c]%s[/color]" % why)
	else:
		tb.net.intent({"what": "camp_spend", "token": int(t.id), "creation": creation})
	refresh()


## Checks a purchase against the current sheet and saves it. Returns "" or why not.
func commit_purchase(t: Dictionary, creation: Dictionary) -> String:
	var before: Dictionary = tb.sheet_of(t)
	var r := LevelUp.apply(tb.rd, before, creation, new_class_allowed())
	if not r.ok:
		return str(r.why)
	var what := LevelUp.describe(tb.rd, before, r.sheet)
	if what == "":
		return ""
	tb.store_sheet(t, r.sheet)
	tb._log("[b]%s[/b] spends EXP: %s." % [t.name, what])
	if camp():
		camp().add_log("spend", "%s learned %s." % [t.name, what])
		camp().save()
	refresh()
	return ""


# ================================================================ crafting + gathering (step 9 E)

func _craft_tab() -> void:
	var v := view()
	var crafts: Dictionary = v.get("crafts", {})
	var gathers: Dictionary = v.get("gathers", {})
	var mine := _my_party()
	body.add_child(_t(_dim("Crafting happens in an interlude (the Crafting action, 1 IP). Gathering needs an outcrop the GM places; each one can be worked once per session per character.")))
	for t in mine:
		var key := key_of_token(t)
		var sheet: Dictionary = tb.sheet_of(t)
		var mats: Dictionary = sheet.get("materials", {}) if typeof(sheet.get("materials")) == TYPE_DICTIONARY else {}
		var mtxt := ", ".join(mats.keys().map(func(k): return "%s %d" % [k, int(mats[k])]))
		body.add_child(tb._heading("%s: materials %s" % [t.name, mtxt if mtxt != "" else "none"]))
		var cs: Dictionary = crafts.get(key, {})
		if bool(cs.get("pending", false)):
			body.add_child(tb._button("Choose what %s crafts..." % t.name, _craft_pick_dialog.bind(key)))
		elif not cs.is_empty():
			_craft_session_ui(key, cs)
		var gs: Dictionary = gathers.get(key, {})
		if not gs.is_empty():
			_gather_session_ui(key, gs)
	var outs: Array = v.get("outcrops", [])
	body.add_child(tb._heading("Outcrops"))
	if camp():
		body.add_child(tb._button("Place a new outcrop...", _outcrop_dialog))
		# PRIVATE BUILD (inventory, overseer ruling 5): a gathering tool gives no number in its text, so
		# the GM sets a bonus for the next gathering started here (-20..30)
		var gb := _flow_row()
		var gbl := Label.new()
		gbl.text = "GM gathering bonus (tools, help)"
		gb.add_child(gbl)
		var gbs := SpinBox.new()
		gbs.min_value = -20
		gbs.max_value = 30
		gbs.value = gather_gm_bonus
		gbs.value_changed.connect(func(x): gather_gm_bonus = int(x))
		gb.add_child(gbs)
		# PRIVATE BUILD 2026-12-18 (bug fix; Claude Fable): _flow_row() has already added the row; adding it again printed an engine error each time the tab opened
	if outs.is_empty():
		body.add_child(_t(_dim("None placed.")))
	for o in outs:
		var vt := str(o.variation)
		body.add_child(_t("[b]%s[/b] (%s, tier %d %s): HP %d, NP %d, LP %d, yield %d %s%s. %s%s" % [str(o.name), str(o.skill), int(o.tier),
			str(o.difficulty), int(o.hp), int(o.np), int(o.lp), int(o.yield), str(o.material),
			(", lucky %d %s" % [int(o.lucky_yield), str(o.lucky_material)]) if int(o.lucky_yield) > 0 else "",
			vt, (": " + str(Crafting.VARIATION_TEXT.get(vt, ""))) if vt != "Normal" else ""]))
		var r := _flow_row()
		for t in mine:
			var key2 := key_of_token(t)
			var done := int((o.get("attempts", {}) as Dictionary).get(key2, -1)) == int(v.get("session", 0))
			var oid0 := str(o.id)
			var b: Button = tb._button("%s gathers here" % t.name, func(): craft_op(key2, "gather_start", {"outcrop": oid0}))
			b.disabled = int(o.hp) <= 0 or done or not (gathers.get(key2, {}) as Dictionary).is_empty()
			if int(o.hp) <= 0:
				b.text = "Worked out"
			elif done:
				b.text = "%s: again next session" % t.name
			r.add_child(b)
		if camp():
			var oid := str(o.id)
			r.add_child(tb._button("Remove", func():
				camp().outcrops = camp().outcrops.filter(func(x): return str(x.id) != oid)
				camp().save()
				refresh()))


func _craft_session_ui(key: String, s: Dictionary) -> void:
	var bar := ProgressBar.new()
	bar.value = clampf(float(s.points) / maxf(1.0, float(s.hp)), 0.0, 1.0) * 100.0
	bar.show_percentage = false
	bar.custom_minimum_size.y = 14
	body.add_child(_t("[b]Crafting %s[/b] (%s, crafting bonus %+d): [b]%d / %d[/b] points, %d dice left%s" % [str(s.name), str(s.type), int(s.bonus),
		int(s.points), int(s.hp), int(s.dice), ("  mods: " + ", ".join(s.mods)) if not (s.mods as Array).is_empty() else ""]))
	body.add_child(bar)
	if bool(s.ended):
		body.add_child(tb._button("Done", func(): craft_op(key, "craft_clear", {})))
		_session_log(s.log)
		return
	if int(s.dice) <= 0:
		body.add_child(_t(_dim("No dice left: add a mod if one still applies, then End crafting.")))
	var r := _flow_row()
	for id in Crafting.CRAFT_ACTIONS:
		var a: Dictionary = Crafting.CRAFT_ACTIONS[id]
		var aid: String = id
		var b: Button = tb._button("%s (%d)" % [a.name, int(a.dice)], func(): craft_op(key, "craft", {"action": aid}))
		b.tooltip_text = str(a.text)
		b.disabled = not Crafting.can_craft(s, id).ok
		r.add_child(b)
	var auto_abs := _session_abilities(key, "craft")
	if not auto_abs.is_empty():
		var ra := _row()
		for a in auto_abs:
			var aid: String = a.id
			var b: Button = tb._button("%s (%d)" % [a.name, int(a.spec.get("dice", 0))], func(): craft_op(key, "class_craft", {"ability": aid}))
			b.tooltip_text = str(a.get("note", ""))
			ra.add_child(b)
	var r2 := _row()
	r2.add_child(tb._button("Other class ability...", _ability_dialog.bind(key)))
	r2.add_child(tb._button("Add a mod...", _mod_dialog.bind(key)))
	r2.add_child(tb._button("End crafting", func(): craft_op(key, "craft_end", {})))
	_session_log(s.log)


func _gather_session_ui(key: String, s: Dictionary) -> void:
	body.add_child(_t("[b]Gathering at %s[/b] (bonus %+d%s): NP [b]%d / %d[/b], LP [b]%d / %d[/b], %d strike dice left" % [str(s.name), int(s.bonus),
		(", focus +%d" % int(s.focus)) if int(s.focus) > 0 else "", int(s.np), int(s.need_np), int(s.lp), int(s.need_lp), int(s.dice)]))
	if bool(s.ended):
		body.add_child(tb._button("Done", func(): craft_op(key, "gather_clear", {})))
		_session_log(s.log)
		return
	var r := _flow_row()
	for id in Crafting.GATHER_ACTIONS:
		var a: Dictionary = Crafting.GATHER_ACTIONS[id]
		var aid: String = id
		var ok: bool = Crafting.can_gather(s, id).ok
		if id == "novice":
			for into in ["np", "lp"]:
				var into_s: String = into
				var bn: Button = tb._button("%s into %s" % [a.name, into.to_upper()], func(): craft_op(key, "gather", {"action": aid, "into": into_s}))
				bn.disabled = not ok
				r.add_child(bn)
			continue
		var b: Button = tb._button("%s (%d)" % [a.name, int(a.dice)], func(): craft_op(key, "gather", {"action": aid}))
		b.tooltip_text = str(a.text)
		b.disabled = not ok
		r.add_child(b)
	var auto_abs := _session_abilities(key, "gather")
	if not auto_abs.is_empty():
		var ra := _row()
		for a in auto_abs:
			var aid: String = a.id
			var b: Button = tb._button("%s (%d)" % [a.name, int(a.spec.get("dice", 1))], func(): craft_op(key, "class_gather", {"ability": aid}))
			b.tooltip_text = str(a.get("note", ""))
			ra.add_child(b)
	body.add_child(tb._button("Stop gathering", func(): craft_op(key, "gather_end", {})))
	_session_log(s.log)


func _craft_pick_dialog(key: String) -> void:
	var t := token_of_key(key)
	var sheet: Dictionary = tb.sheet_of(t)
	var outer: VBoxContainer = tb._open_modal("What does %s craft?" % str(sheet.get("name", "")))
	var items := Crafting.craftable(tb.rd)
	var pick := {"item": -1, "material": "", "units": 0, "bonus": 0}
	var q := LineEdit.new()
	q.placeholder_text = "Search items..."
	outer.add_child(q)
	var list := ItemList.new()
	list.custom_minimum_size = Vector2(560, 260)
	outer.add_child(list)
	var fill := func(text: String) -> void:
		list.clear()
		for i in items.size():
			var it: Dictionary = items[i]
			if text == "" or text.to_lower() in str(it.name).to_lower() or text.to_lower() in str(it.type).to_lower():
				var idx := list.add_item("%s: %s, %d crafting HP, your bonus %+d" % [it.name, it.type, int(it.hp), Crafting.craft_bonus(sheet, str(it.type))])
				list.set_item_metadata(idx, i)
	fill.call("")
	q.text_changed.connect(func(x): fill.call(x))
	list.item_selected.connect(func(i): pick.item = int(list.get_item_metadata(i)))
	var mats: Dictionary = sheet.get("materials", {}) if typeof(sheet.get("materials")) == TYPE_DICTIONARY else {}
	var mr := HBoxContainer.new()
	outer.add_child(mr)
	var ml := Label.new()
	ml.text = "Material (the GM sets the cost): "
	mr.add_child(ml)
	var mo := OptionButton.new()
	mo.add_item("none / provided")
	for k in mats:
		mo.add_item("%s (%d)" % [k, int(mats[k])])
	mo.item_selected.connect(func(i): pick.material = "" if i == 0 else str(mats.keys()[i - 1]))
	mr.add_child(mo)
	var units := SpinBox.new()
	units.max_value = 1000
	units.step = 10
	units.suffix = "units"
	units.value_changed.connect(func(x): pick.units = int(x))
	mr.add_child(units)
	var br := HBoxContainer.new()
	outer.add_child(br)
	var bl := Label.new()
	bl.text = "Other modifiers (tools, the GM): "
	br.add_child(bl)
	var bonus := SpinBox.new()
	bonus.min_value = -20
	bonus.max_value = 30
	bonus.value_changed.connect(func(x): pick.bonus = int(x))
	br.add_child(bonus)
	# or building work on a house / facility (a house craft can't fail)
	var projects := [["", "No: craft the item above"]]
	for h in view().get("houses", []):
		if not bool(h.finished):
			projects.append([str(h.id), "Work on %s (house)" % h.name])
		for f in h.get("facilities", []):
			if bool(f.get("building", false)):
				projects.append(["%s:%s" % [h.id, f.name], "Work on %s's %s" % [h.name, f.name]])
	pick.project = ""
	if projects.size() > 1:
		var po := OptionButton.new()
		for p in projects:
			po.add_item(str(p[1]))
		po.item_selected.connect(func(i): pick.project = str(projects[i][0]))
		outer.add_child(po)
	var msg := Label.new()
	msg.add_theme_color_override("font_color", Color("9c2a1c"))
	outer.add_child(msg)
	var r := HBoxContainer.new()
	outer.add_child(r)
	r.add_child(tb._button("Start crafting", func():
		if str(pick.project) != "":
			tb._close_modal()
			craft_op(key, "craft_start", {"project": str(pick.project), "bonus": int(pick.bonus)})
			return
		if int(pick.item) < 0:
			msg.text = "Pick an item first."
			return
		tb._close_modal()
		craft_op(key, "craft_start", {"item": str(items[int(pick.item)].itemId), "material": pick.material, "units": int(pick.units), "bonus": int(pick.bonus)})))
	r.add_child(tb._button("Cancel", tb._close_modal))


func _ability_dialog(key: String) -> void:
	var t := token_of_key(key)
	var ch := Character.from_dict(tb.sheet_of(t))
	var v: VBoxContainer = tb._open_modal("Use a class crafting ability")
	var abil := []
	for id in ch.abilities:
		var ab: Dictionary = tb.rd.find("abilities", "indexId", str(id))
		if "craft" in str(ab.get("description_text", ab.get("description", ""))).to_lower():
			abil.append(ab)
	var form := {"name": str(abil[0].name) if not abil.is_empty() else "Ability", "points": 0, "dice": 0, "rapid": false}
	if abil.is_empty():
		v.add_child(_t(_dim("None of this character's abilities mention crafting. You can still add points by hand.")))
	else:
		var o := OptionButton.new()
		for ab in abil:
			o.add_item(str(ab.name))
		var card: RichTextLabel = _t(tb._card_bb(abil[0]))
		o.item_selected.connect(func(i): form.name = str(abil[i].name); card.text = tb._card_bb(abil[i]))
		v.add_child(o)
		v.add_child(card)
	var r := HBoxContainer.new()
	v.add_child(r)
	var pts := SpinBox.new()
	pts.min_value = -50
	pts.max_value = 100
	pts.prefix = "points"
	pts.value_changed.connect(func(x): form.points = int(x))
	r.add_child(pts)
	var dc := SpinBox.new()
	dc.max_value = 5
	dc.prefix = "dice"
	dc.value_changed.connect(func(x): form.dice = int(x))
	r.add_child(dc)
	var rp := CheckBox.new()
	rp.text = "Rapid"
	rp.toggled.connect(func(on): form.rapid = on)
	r.add_child(rp)
	var r2 := HBoxContainer.new()
	v.add_child(r2)
	r2.add_child(tb._button("Use it", func(): tb._close_modal(); craft_op(key, "ability", form)))
	r2.add_child(tb._button("Cancel", tb._close_modal))


func _mod_dialog(key: String) -> void:
	var v: VBoxContainer = tb._open_modal("Add a modification")
	v.add_child(_t(_dim("A mod spends crafting points (from your class's modification abilities). The item then counts as modified.")))
	var form := {"name": "", "cost": 0}
	var e := LineEdit.new()
	e.placeholder_text = "Mod name (e.g. Recurve)"
	e.text_changed.connect(func(x): form.name = x)
	v.add_child(e)
	var cost := SpinBox.new()
	cost.max_value = 200
	cost.prefix = "costs"
	cost.suffix = "points"
	cost.value_changed.connect(func(x): form.cost = int(x))
	v.add_child(cost)
	# fixed-cost mods from your crafting core abilities (Efficient Dilution, Stone Grinding, stocks...)
	var s: Dictionary = camp().crafts.get(key, {}) if camp() else {}
	for cat in _session_abilities(key, "mod_catalog"):
		for m in cat.spec:
			if str(m.get("only", "")) != "" and str(s.get("type", "")) != str(m.only):
				continue
			var md: Dictionary = m
			var mb: Button = tb._button("%s (%d points)" % [md.name, int(md.cost)], func():
				tb._close_modal()
				craft_op(key, "mod", {"name": str(md.name), "cost": int(md.cost)}))
			mb.tooltip_text = str(md.get("text", ""))
			v.add_child(mb)
	var r := HBoxContainer.new()
	v.add_child(r)
	r.add_child(tb._button("Add mod", func(): tb._close_modal(); craft_op(key, "mod", form)))
	r.add_child(tb._button("Cancel", tb._close_modal))


func _outcrop_dialog() -> void:
	var v: VBoxContainer = tb._open_modal("Place an outcrop")
	var form := {"name": "Iron outcrop", "tier": 1, "difficulty": "Standard", "skill": "Mining", "material": "Iron", "lucky": "Dark Iron"}
	for f in [["name", "Name"], ["material", "Yield material"], ["lucky", "Lucky yield material"]]:
		var e := LineEdit.new()
		e.text = str(form[f[0]])
		e.placeholder_text = f[1]
		var fk: String = f[0]
		e.text_changed.connect(func(x): form[fk] = x)
		v.add_child(e)
	var r := HBoxContainer.new()
	v.add_child(r)
	var to := OptionButton.new()
	to.add_item("Tier 1")
	to.add_item("Tier 2")
	to.item_selected.connect(func(i): form.tier = i + 1)
	r.add_child(to)
	var diffs := ["Safe", "Easy", "Standard", "Tough", "Greedy"]
	var dop := OptionButton.new()
	for d in diffs:
		dop.add_item(d)
	dop.select(2)
	dop.item_selected.connect(func(i): form.difficulty = diffs[i])
	r.add_child(dop)
	var so := OptionButton.new()
	for sk in Crafting.GATHER_SKILLS:
		so.add_item(sk)
	so.item_selected.connect(func(i): form.skill = Crafting.GATHER_SKILLS[i])
	r.add_child(so)
	v.add_child(_t(_dim("NP, LP, HP and yields come from the rulebook's node table; a d20 picks the variation (explosive, rich, muddy...).")))
	var r2 := HBoxContainer.new()
	v.add_child(r2)
	r2.add_child(tb._button("Place it", func():
		place_outcrop(str(form.name), int(form.tier), str(form.difficulty), str(form.skill), str(form.material), str(form.lucky))
		tb._close_modal()))
	r2.add_child(tb._button("Cancel", tb._close_modal))


func place_outcrop(title: String, tier: int, difficulty: String, skill: String, material: String, lucky: String) -> Dictionary:
	var o := Crafting.make_outcrop(tb.dice, title, tier, difficulty, skill, material, lucky)
	camp().outcrops.append(o)
	camp().add_log("gather", "An outcrop: %s (%s)." % [o.name, o.variation])
	camp().save()
	refresh()
	return o


## Every crafting / gathering step runs in the GM's game (players' games ask it).
func craft_op(key: String, op: String, args: Dictionary, peer := 0) -> void:
	var c := camp()
	if c == null:
		tb.net.intent({"what": "camp_craft", "key": key, "op": op, "args": args})
		return
	var t := token_of_key(key)
	if t.is_empty():
		return
	var sheet: Dictionary = tb.sheet_of(t)
	match op:
		"craft_start":
			if not bool((c.crafts.get(key, {}) as Dictionary).get("pending", false)):
				if peer > 0:
					tb.net.toast(peer, "Crafting starts with the interlude's Crafting action.")
				return
			var item := {}
			for it in Crafting.craftable(tb.rd):
				if str(it.itemId) == str(args.get("item", "")):
					item = it
			if str(args.get("project", "")) != "":
				# building work: a house craft can't fail; its points go to the project at the end
				var pid := str(args.project)
				for h in c.houses:
					if pid == str(h.id) or pid.begins_with(str(h.id) + ":"):
						item = {"itemId": "", "name": ("%s: %s" % [h.name, pid.get_slice(":", 1)]) if ":" in pid else str(h.name), "type": "Carpentry", "hp": 0}
				if item.is_empty():
					return
				var hs := Crafting.start_craft(item, sheet, clampi(int(args.get("bonus", 0)), -20, 30))
				hs.project = pid
				c.crafts[key] = hs
				_say(t, "works on %s." % item.name)
				c.save()
				refresh()
				return
			if item.is_empty():
				return
			var paid := Crafting.pay_material(sheet, str(args.get("material", "")), int(args.get("units", 0)))
			if paid.is_empty():
				if peer > 0:
					tb.net.toast(peer, "Not enough of that material.")
				return
			if int(args.get("units", 0)) > 0:
				tb.store_sheet(t, paid)
			var fac := Housing.craft_bonus(c.houses, str(item.type))
			if int(fac.bonus) > 0:
				Housing.use_facility(fac.found)
			c.crafts[key] = Crafting.start_craft(item, paid, clampi(int(args.get("bonus", 0)), -20, 30) + int(fac.bonus))
			if int(fac.bonus) > 0:
				_say(t, "uses the %s: +%d." % [fac.found.facility.name, int(fac.bonus)])
			_say(t, "starts crafting %s (%d crafting HP)%s." % [item.name, int(item.hp),
				(", paying %d %s" % [int(args.units), args.material]) if int(args.get("units", 0)) > 0 else ""])
			var no_tool := Inventory.missing_tool(sheet, str(item.type))
			if no_tool != "":
				# PRIVATE BUILD (inventory, overseer ruling 5): warn, don't block
				_say(t, "has no core tool for %s (%s): the GM's call." % [str(item.type), ", ".join(Array(no_tool.split(" or ")).map(func(i): return str(tb.rd.find("items", "itemId", i).get("name", i))))])
		"craft":
			var s: Dictionary = c.crafts.get(key, {})
			if s.get("kind", "") != "craft" or bool(s.get("pending", false)):
				return
			var line := Crafting.craft_action(s, str(args.get("action", "")), tb.dice)
			if line != "":
				_say(t, line)
			if bool(s.get("ended", false)):
				_craft_done(t, s)
		"ability":
			var s2: Dictionary = c.crafts.get(key, {})
			if s2.get("kind", "") == "craft" and not bool(s2.get("pending", false)):
				var l2 := Crafting.ability(s2, str(args.get("name", "Ability")).substr(0, 60), clampi(int(args.get("points", 0)), -50, 100),
					clampi(int(args.get("dice", 0)), 0, 5), bool(args.get("rapid", false)))
				if l2 != "":
					_say(t, l2)
		"mod":
			var s3: Dictionary = c.crafts.get(key, {})
			if s3.get("kind", "") == "craft" and not bool(s3.get("pending", false)):
				var l3 := Crafting.add_mod(s3, str(args.get("name", "Mod")).substr(0, 60), maxi(0, int(args.get("cost", 0))))
				if l3 != "":
					_say(t, l3)
		"class_craft", "class_gather":
			for a in _session_abilities(key, "craft" if op == "class_craft" else "gather"):
				if str(a.id) != str(args.get("ability", "")):
					continue
				var sess: Dictionary = (c.crafts if op == "class_craft" else c.gathers).get(key, {})
				if sess.is_empty() or bool(sess.get("pending", false)):
					break
				var res := Crafting.class_craft(sess, str(a.name), a.spec, tb.dice) if op == "class_craft" else Crafting.class_gather(sess, str(a.name), a.spec, tb.dice)
				if res.begins_with("!"):
					if peer > 0:
						tb.net.toast(peer, res.substr(1))
					else:
						tb._log("[color=#9c2a1c]%s: %s[/color]" % [a.name, res.substr(1)])
				else:
					_say(t, res)
					if op == "class_gather" and Crafting.GATHER_ACTIONS.keys().all(func(x): return not Crafting.can_gather(sess, x).ok):
						_gather_done(t, sess)
		"craft_end":
			var s4: Dictionary = c.crafts.get(key, {})
			if s4.get("kind", "") == "craft" and not bool(s4.get("pending", false)) and not bool(s4.get("ended", true)):
				Crafting.end_craft(s4)
				_craft_done(t, s4)
		"craft_clear":
			if bool((c.crafts.get(key, {}) as Dictionary).get("ended", false)):
				c.crafts.erase(key)
		"gather_start":
			var o := {}
			for x in c.outcrops:
				if str(x.id) == str(args.get("outcrop", "")):
					o = x
			if o.is_empty() or int(o.hp) <= 0 or not (c.gathers.get(key, {}) as Dictionary).is_empty():
				return
			if int((o.attempts as Dictionary).get(key, -1)) == c.session:
				if peer > 0:
					tb.net.toast(peer, "Once per outcrop per session.")
				return
			o.attempts[key] = c.session
			var gtb := clampi(gather_gm_bonus, -20, 30)
			c.gathers[key] = Crafting.start_gather(o, sheet, gtb)
			var gtools := Inventory.gathering_tools(sheet, tb.rd, str(o.skill))
			_say(t, "starts gathering at %s (%s node)%s%s." % [o.name, o.variation, (", GM bonus %+d" % gtb) if gtb != 0 else "",
				(" — has %s: the GM sets any tool bonus" % ", ".join(gtools)) if not gtools.is_empty() else ""])
		"gather":
			var g: Dictionary = c.gathers.get(key, {})
			if g.is_empty() or bool(g.get("ended", false)):
				return
			var gl := Crafting.gather_action(g, str(args.get("action", "")), tb.dice, "lp" if str(args.get("into", "np")) == "lp" else "np")
			if gl != "":
				_say(t, gl)
			if Crafting.GATHER_ACTIONS.keys().all(func(a): return not Crafting.can_gather(g, a).ok):
				_gather_done(t, g)
		"gather_end":
			var g2: Dictionary = c.gathers.get(key, {})
			if not g2.is_empty() and not bool(g2.get("ended", false)):
				_gather_done(t, g2)
		"gather_clear":
			if bool((c.gathers.get(key, {}) as Dictionary).get("ended", false)):
				c.gathers.erase(key)
	c.save()
	refresh()


## The character's class abilities that run themselves in a crafting / gathering session.
func _session_abilities(key: String, kind: String) -> Array:
	var t := token_of_key(key)
	var ch: Character = tb.characters.get(int(t.get("id", -1)))
	var out: Array = []
	if ch == null:
		return out
	for idx in ch.abilities:
		var ab: Dictionary = tb.rd.find("abilities", "indexId", str(idx))
		var sp: Dictionary = Abilities.effects_table().get(str(ab.get("trueAbilityId", "")), {})
		if sp.has(kind):
			out.append({"id": str(ab.trueAbilityId), "name": str(ab.name), "spec": sp[kind], "note": str(sp.get("note", ""))})
	return out


func _say(t: Dictionary, text: String) -> void:
	tb._log("[color=#8a5a1e][Craft][/color] %s: %s" % [t.name, text])


func _craft_done(t: Dictionary, s: Dictionary) -> void:
	if str(s.get("project", "")) != "":
		var pid := str(s.project)
		for h in camp().houses:
			if pid == str(h.id) or pid.begins_with(str(h.id) + ":"):
				var proj: Dictionary = h if not ":" in pid else Housing.facility(h, pid.get_slice(":", 1))
				var got := Housing.contribute(proj, "points", int(s.points))
				s.log[-1] = "Building work: +%d crafting points on %s." % [got, s.name]
				s.success = true
		_say(t, str(s.log[-1]))
		camp().add_log("housing", "%s: %s" % [t.name, s.log[-1]])
		return
	if bool(s.success):
		tb.store_sheet(t, Crafting.craft_result(tb.rd, tb.sheet_of(t), s))
	var line: String = s.log[-1]
	_say(t, line)
	camp().add_log("craft", "%s: %s" % [t.name, line])


func _gather_done(t: Dictionary, g: Dictionary) -> void:
	var c := camp()
	var o := {}
	for x in c.outcrops:
		if str(x.id) == str(g.outcrop):
			o = x
	if o.is_empty():
		g.ended = true
		return
	var res := Crafting.end_gather(g, o)
	var sheet := Crafting.add_materials(tb.sheet_of(t), res.materials)
	if bool(res.injury):
		var inj: String = Combat.INJURIES[int(tb.dice.roll(1, 10).total) - 1]
		var have: Array = sheet.get("injuries", []) if typeof(sheet.get("injuries")) == TYPE_ARRAY else []
		have.append(inj)
		sheet.injuries = have
		res.text += " %s: %s." % [t.name, inj]
	tb.store_sheet(t, sheet)
	if int(g.damage) > 0:
		t.hp = maxi(0, int(t.hp) - int(g.damage))
		tb._update_token_label(t)
	tb._log("[color=#8a5a1e][Gather][/color] %s: %s" % [t.name, res.text])
	c.add_log("gather", "%s: %s" % [t.name, res.text])


# ================================================================ AI GM (step 11)

var _declare_text := {}


## Everyone: what your character does this round, checks the AI asked for, and (GM) its proposals.
func _story_tab() -> void:
	var v := view()
	var on: bool = tb.ai_gm.enabled() if camp() else bool(v.get("ai_on", false))
	if not on:
		body.add_child(_t(_dim("The AI GM is off. %s" % ("Turn it on in the AI GM tab." if is_gm() else "The GM can turn it on."))))
		return
	if camp() and bool(AiGm.quick_of(camp()).get("downtime", {}).get("active", false)):
		body.add_child(_t("[b]Downtime[/b] between adventures. %s" % _dim("Spend EXP in Spend, interlude actions in Interlude.")))
		if str(AiGm.quick_of(camp()).downtime.get("kind", "")) == "":
			var dr := _row()
			dr.add_child(tb._button("Quick downtime", func(): tb._close_modal(); tb.ai_gm.choose_downtime("quick")))
			dr.add_child(tb._button("Full interlude", func(): tb._close_modal(); tb.ai_gm.choose_downtime("full")))
		else:
			body.add_child(tb._button("Continue the adventure", tb.ai_gm.continue_run))
		return
	var rnd: Dictionary = v.get("ai_round", {})
	if camp():
		rnd = {"declared": tb.ai_gm.ai().declared, "pending": tb.ai_gm.ai().pending}
	var declared: Dictionary = rnd.get("declared", {})
	if camp() and tb.ai_gm.thinking:
		body.add_child(_t("[color=#6a3fa0]The AI GM is thinking...[/color]"))
	elif camp() and tb.ai_gm.status != "":
		body.add_child(_t("[color=#9c2a1c]%s[/color]" % tb.ai_gm.status))
	if tb.in_combat():
		body.add_child(_t(_dim("A fight is on: use the normal table controls; the AI GM plays the enemies.")))
	else:
		body.add_child(_t(_dim("Say what your character does (or press Pass). When everyone has, or after a minute, the GM answers the whole group.")))
		for t in _my_party():
			var nm := str(t.name)
			var r := _row()
			var l := Label.new()
			l.text = nm + " "
			r.add_child(l)
			if declared.has(nm):
				var done: RichTextLabel = _t(_dim(str(declared[nm])))
				done.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				r.add_child(done)
				continue
			var e := LineEdit.new()
			e.placeholder_text = "What %s does or says..." % nm
			e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			e.text = str(_declare_text.get(nm, ""))
			e.text_changed.connect(func(x): _declare_text[nm] = x)
			var tid := int(t.id)
			e.text_submitted.connect(func(x): declare(tid, x))
			r.add_child(e)
			r.add_child(tb._button("Say it", func(): declare(tid, str(_declare_text.get(nm, "")))))
			r.add_child(tb._button("Pass", func(): declare(tid, "(waits / does nothing special)")))
		var waiting := party_tokens().map(func(t): return str(t.name)).filter(func(n): return not declared.has(n))
		if not waiting.is_empty():
			body.add_child(_t(_dim("Waiting for: %s" % ", ".join(waiting))))
		if camp():
			body.add_child(tb._button("Ask the GM now", func(): tb.ai_gm.run_round()))
	var pend: Array = rnd.get("pending", [])
	if not pend.is_empty():
		body.add_child(tb._heading("Checks to roll"))
	for p in pend:
		var r2 := _row()
		var l2: RichTextLabel = _t("[b]%s[/b]: %s (DC %d)" % [p.who, ("%s check" % p.skill) if str(p.kind) == "check" else "save", int(p.dc)])
		l2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r2.add_child(l2)
		var mine: bool = is_gm() or tb.my_tokens.has(int(p.token))
		if mine:
			var pid := str(p.id)
			r2.add_child(tb._button("Roll", func(): roll_check(pid)))
	if camp():
		var props: Array = tb.ai_gm.ai().proposals
		if not props.is_empty():
			body.add_child(tb._heading("The AI suggests"))
		for p in props:
			var r3 := _row()
			var act: Dictionary = p.action
			var txt := AiGm.describe(act) if str(act.get("type", "")) != "enemy" else "%s: %s" % [tb.state.token(int(act.token)).get("name", "?"), act.option.label]
			var l3: RichTextLabel = _t(txt)
			l3.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			r3.add_child(l3)
			var pid2 := str(p.id)
			r3.add_child(tb._button("Do it", func(): tb.ai_gm.decide(pid2, true)))
			r3.add_child(tb._button("Skip", func(): tb.ai_gm.decide(pid2, false)))


func declare(token_id: int, text: String) -> void:
	if text.strip_edges() == "":
		return
	var t: Dictionary = tb.state.token(token_id)
	_declare_text.erase(str(t.get("name", "")))
	if camp():
		tb.ai_gm.declare(str(t.name), text)
	else:
		tb.net.intent({"what": "camp_declare", "token": token_id, "text": text})
	refresh()


func roll_check(pid: String) -> void:
	if camp():
		tb.ai_gm.roll_pending(pid)
	else:
		tb.net.intent({"what": "camp_roll", "id": pid})


## GM: the AI GM's settings (kept in the campaign; the API key only on this device).
func _ai_tab() -> void:
	var cf: Dictionary = tb.ai_gm.cfg()
	var c := camp()
	var save := func() -> void:
		c.save()
	var en := CheckButton.new()
	en.text = "AI GM on"
	en.button_pressed = bool(cf.get("enabled", false))
	en.toggled.connect(func(on): cf.enabled = on; save.call(); refresh())
	body.add_child(en)
	var r := _row()
	var mo := OptionButton.new()
	mo.add_item("Full GM: it runs the game")
	mo.add_item("Co-GM: it helps you (you confirm its moves)")
	mo.select(0 if str(cf.get("mode", "full")) == "full" else 1)
	mo.item_selected.connect(func(i): cf.mode = "full" if i == 0 else "co"; save.call())
	r.add_child(mo)
	var to := OptionButton.new()
	var tones := AiGm.TONES.keys()
	for k in tones:
		to.add_item("Tone: %s" % k)
	to.select(maxi(0, tones.find(str(cf.get("tone", "heroic")))))
	to.item_selected.connect(func(i): cf.tone = tones[i]; save.call())
	r.add_child(to)
	var ec := CheckBox.new()
	ec.text = "Plays the enemies' turns"
	ec.button_pressed = bool(cf.get("enemies", true))
	ec.toggled.connect(func(on): cf.enemies = on; save.call())
	body.add_child(ec)
	var hc := CheckBox.new()
	hc.name = "AiHeroes"
	hc.text = "Also plays the heroes (watch the AI play both sides)"
	hc.button_pressed = bool(cf.get("heroes", false))
	hc.toggled.connect(func(on): cf.heroes = on; save.call())
	body.add_child(hc)
	body.add_child(tb._heading("Model"))
	var mbox := VBoxContainer.new()
	mbox.add_theme_constant_override("separation", 6)
	body.add_child(mbox)
	ModelSetup.build(mbox, cf, func(): tb.ai_gm._apply_cfg(); save.call(), refresh, tb.ai_gm.llm, not AiGm.quick_of(c).is_empty())
	if ModelSetup.preset_of(cf) == "scripted":
		return
	body.add_child(tb._heading("Story outline (optional)"))
	body.add_child(_t(_dim("A premise, places, villains, what the party is after. Leave it empty and the AI invents the adventure. Quests, notes and the session summaries are its memory too.")))
	var ol := TextEdit.new()
	ol.custom_minimum_size.y = 110
	ol.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	ol.text = str(cf.get("outline", ""))
	ol.text_changed.connect(func(): cf.outline = ol.text; save.call())
	body.add_child(ol)


# ================================================================ housing + animals (step 12)

func _housing_tab() -> void:
	var v := view()
	var houses: Array = v.get("houses", [])
	body.add_child(_t(_dim("Buy a plot, then build: crafting points (the interlude's Crafting action, hired builders) plus lumber, metal and alchemy units. A house craft can't fail; progress is kept. Facilities give bonuses to interlude actions.")))
	for t in _my_party():
		body.add_child(tb._button("Buy a plot for %s..." % t.name, _plot_dialog.bind(int(t.id))))
	for h in houses:
		_house_ui(h)
	# animals
	body.add_child(tb._heading("Animals"))
	if camp():
		body.add_child(tb._button("Give an animal / egg...", _animal_dialog))
	var any := false
	for t in party_tokens():
		var animals: Array = tb.sheet_of(t).get("animals", []) if typeof(tb.sheet_of(t).get("animals")) == TYPE_ARRAY else []
		for a in animals:
			any = true
			body.add_child(_t("[b]%s[/b]'s %s (%s): %s%s" % [t.name, a.name, a.species, a.stage,
				(" — next: %s (an interlude action)" % Housing.next_step(a)) if Housing.next_step(a) != "" else (" — rideable" if str(a.get("becomes", "")) != "" else "")]))
	if not any:
		body.add_child(_t(_dim("No animals yet. The GM gives eggs or young animals; hatch them in a Stable, raise them with Growth Potions and train them in interludes.")))


func _house_ui(h: Dictionary) -> void:
	var mine := is_gm() or _my_party().any(func(t): return key_of_token(t) == str(h.owner))
	body.add_child(tb._heading("%s: %s house, %s (%s)" % [h.name, h.size, h.location, h.owner_name]))
	if not bool(h.finished):
		body.add_child(_t(_project_text(h)))
		if mine:
			var r := _row()
			var hid := str(h.id)
			r.add_child(tb._button("Add materials...", _materials_dialog.bind(hid, "")))
			var labor := int(Housing.HOUSES[h.size][1])
			r.add_child(tb._button("Hire builders (%d Clim)" % labor, func(): house_op("hire", {"house": hid})))
			if camp():
				r.add_child(tb._button("Add crafting points...", _points_dialog.bind(hid, "")))
	else:
		var u := Housing.upgrade_cost(h)
		body.add_child(_t(_dim("Finished. Facility slots: %d / %d." % [(h.facilities as Array).size(), int(Housing.SLOTS[h.size])])))
		for f in h.facilities:
			var eff: Dictionary = Housing.EFFECTS.get(str(f.name), {})
			var uses: Array = eff.get("uses", eff.get("slots", [0, 0, 0]))
			var lvl := int(f.get("level", 0))
			var line := "[b]%s[/b] level %d" % [f.name, lvl]
			if lvl > 0:
				line += " — %s; %d / %d %s used this interlude" % [str(eff.get("text", ("+%d %s" % [int(eff.bonus[lvl - 1]), eff.craft]) if eff.has("craft") else "")),
					int((h.get("uses", {}) as Dictionary).get(str(f.name), 0)), int(uses[lvl - 1]), "slots" if eff.has("slots") else "uses"]
			body.add_child(_t(line))
			if bool(f.get("building", false)):
				body.add_child(_t("  building level %d: %s" % [lvl + 1, _project_text(f)]))
				if mine:
					var r2 := _row()
					var hid2 := str(h.id)
					var fn := str(f.name)
					r2.add_child(tb._button("Add materials...", _materials_dialog.bind(hid2, fn)))
					if camp():
						r2.add_child(tb._button("Add crafting points...", _points_dialog.bind(hid2, fn)))
			elif mine and lvl < 3:
				var hid3 := str(h.id)
				var fn3 := str(f.name)
				var chk := Housing.can_build_facility(tb.rd, h, fn3)
				var b: Button = tb._button("Build level %d" % (lvl + 1), func(): house_op("facility", {"house": hid3, "name": fn3}))
				b.disabled = not chk.ok
				if not chk.ok:
					b.tooltip_text = str(chk.why)
				_row().add_child(b)
		if mine:
			var r3 := _row()
			var hid4 := str(h.id)
			r3.add_child(tb._button("Add a facility...", _facility_dialog.bind(hid4)))
			if not u.is_empty():
				r3.add_child(tb._button("Upgrade to %s (plot %d Clim)" % [u.size, int(u.plot)], func(): house_op("upgrade", {"house": hid4})))


func _project_text(p: Dictionary) -> String:
	var parts := []
	for k in p.need:
		var done := int(p.done.get(k, 0))
		var need := int(p.need[k])
		var col := "7fcf8a" if done >= need else "e6b450"
		parts.append("[color=#%s]%s %d / %d[/color]" % [col, "crafting points" if k == "points" else k, done, need])
	return ", ".join(parts)


func _plot_dialog(token_id: int) -> void:
	var t: Dictionary = tb.state.token(token_id)
	var v: VBoxContainer = tb._open_modal("Buy a plot for %s" % t.name)
	var form := {"location": Housing.LOCATIONS[0], "size": "Tiny", "name": "%s's house" % str(t.name).split(" ")[0]}
	var e := LineEdit.new()
	e.text = str(form.name)
	e.text_changed.connect(func(x): form.name = x)
	v.add_child(e)
	var cost := _t("")
	var upd := func() -> void:
		var h: Array = Housing.HOUSES[form.size]
		cost.text = "Plot: [b]%d Clim[/b] (you have %d). Then the house needs %d crafting points, %d lumber, %d metal, %d alchemy units (hired builders: about %d Clim, %d weeks)." % [
			Housing.plot_cost(str(form.location), str(form.size)), int(tb.sheet_of(t).get("clim", 0)), int(h[0]), int(h[3]), int(h[4]), int(h[5]), int(h[1]), int(h[2])]
	var r := HBoxContainer.new()
	v.add_child(r)
	var lo := OptionButton.new()
	for l in Housing.LOCATIONS:
		lo.add_item(l)
	lo.item_selected.connect(func(i): form.location = Housing.LOCATIONS[i]; upd.call())
	r.add_child(lo)
	var so := OptionButton.new()
	for s in Housing.SIZES:
		so.add_item(s)
	so.item_selected.connect(func(i): form.size = Housing.SIZES[i]; upd.call())
	r.add_child(so)
	v.add_child(cost)
	upd.call()
	var r2 := HBoxContainer.new()
	v.add_child(r2)
	r2.add_child(tb._button("Buy it", func():
		tb._close_modal()
		house_op("buy", {"token": token_id, "location": form.location, "size": form.size, "name": str(form.name).strip_edges()})))
	r2.add_child(tb._button("Cancel", tb._close_modal))


func _materials_dialog(house_id: String, facility_name: String) -> void:
	var v: VBoxContainer = tb._open_modal("Add materials")
	var mine := _my_party()
	var form := {"token": int(mine[0].id) if not mine.is_empty() else -1, "material": "", "as": "Lumber", "units": 0}
	var mats_of := func(tid: int) -> Dictionary:
		var s: Dictionary = tb.sheet_of(tb.state.token(tid))
		return s.get("materials", {}) if typeof(s.get("materials")) == TYPE_DICTIONARY else {}
	var co := OptionButton.new()
	for t in mine:
		co.add_item(str(t.name))
	v.add_child(co)
	var mo := OptionButton.new()
	v.add_child(mo)
	var fill := func() -> void:
		mo.clear()
		var m: Dictionary = mats_of.call(int(form.token))
		for k in m:
			mo.add_item("%s (%d)" % [k, int(m[k])])
		form.material = str(m.keys()[0]) if not m.is_empty() else ""
	co.item_selected.connect(func(i): form.token = int(mine[i].id); fill.call())
	mo.item_selected.connect(func(i): form.material = str((mats_of.call(int(form.token)) as Dictionary).keys()[i]))
	fill.call()
	var r := HBoxContainer.new()
	v.add_child(r)
	var l := Label.new()
	l.text = "counts as "
	r.add_child(l)
	var cats := ["Lumber", "Metal", "Alchemy", "Magical Fuel", "Calligraphy", "Food", "Medical", "Junk", "Artifice"]
	var ao := OptionButton.new()
	for cat in cats:
		ao.add_item(cat)
	ao.item_selected.connect(func(i): form["as"] = cats[i])
	r.add_child(ao)
	var un := SpinBox.new()
	un.max_value = 1000
	un.step = 10
	un.suffix = "units"
	un.value_changed.connect(func(x): form.units = int(x))
	r.add_child(un)
	var r2 := HBoxContainer.new()
	v.add_child(r2)
	r2.add_child(tb._button("Add", func():
		tb._close_modal()
		house_op("materials", {"house": house_id, "facility": facility_name, "token": int(form.token), "material": form.material, "as": form["as"], "units": int(form.units)})))
	r2.add_child(tb._button("Cancel", tb._close_modal))


func _points_dialog(house_id: String, facility_name: String) -> void:
	var v: VBoxContainer = tb._open_modal("Add crafting points")
	v.add_child(_t(_dim("For work done off the table (or by NPCs).")))
	var sp := SpinBox.new()
	sp.max_value = 10000
	sp.step = 10
	v.add_child(sp)
	var r := HBoxContainer.new()
	v.add_child(r)
	r.add_child(tb._button("Add", func():
		tb._close_modal()
		house_op("points", {"house": house_id, "facility": facility_name, "n": int(sp.value)})))
	r.add_child(tb._button("Cancel", tb._close_modal))


func _facility_dialog(house_id: String) -> void:
	var c_houses: Array = view().get("houses", [])
	var h := {}
	for x in c_houses:
		if str(x.id) == house_id:
			h = x
	var v: VBoxContainer = tb._open_modal("Add a facility")
	for fname in Housing.EFFECTS:
		if not Housing.facility(h, fname).is_empty():
			continue
		var chk := Housing.can_build_facility(tb.rd, h, fname)
		var eff: Dictionary = Housing.EFFECTS[fname]
		var desc := str(eff.get("text", ("+2 / +4 / +6 %s" % eff.craft) if eff.has("craft") else ""))
		var need: Dictionary = chk.get("need", {})
		var b: Button = tb._button("%s: %s%s" % [fname, desc, ("  (level 1: %s)" % ", ".join(need.keys().map(func(k): return "%d %s" % [int(need[k]), "points" if k == "points" else k]))) if not need.is_empty() else ""],
			func(): tb._close_modal(); house_op("facility", {"house": house_id, "name": fname}))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.disabled = not chk.ok
		if not chk.ok:
			b.text += "  [%s]" % chk.why
		v.add_child(b)
	v.add_child(tb._button("Cancel", tb._close_modal))


func _animal_dialog() -> void:
	var v: VBoxContainer = tb._open_modal("Give an animal")
	var party := party_tokens()
	var form := {"token": int(party[0].id) if not party.is_empty() else -1, "name": "", "species": "", "becomes": "", "stage": "egg", "dc_hatch": 15, "dc_train": 15, "potions": 1}
	var co := OptionButton.new()
	for t in party:
		co.add_item(str(t.name))
	co.item_selected.connect(func(i): form.token = int(party[i].id))
	v.add_child(co)
	for f in [["name", "Name (e.g. Sky)"], ["species", "What it is (e.g. Pegasus foal, Wyvern egg)"]]:
		var e := LineEdit.new()
		e.placeholder_text = f[1]
		var fk: String = f[0]
		e.text_changed.connect(func(x): form[fk] = x)
		v.add_child(e)
	var mounts := Mounts.all(tb.rd).filter(func(m): return bool(m.can_fight))
	var bo := OptionButton.new()
	bo.add_item("Not a mount")
	for m in mounts:
		bo.add_item("Becomes a rideable %s" % m.name)
	bo.item_selected.connect(func(i): form.becomes = "" if i == 0 else str(mounts[i - 1].item))
	v.add_child(bo)
	var r := HBoxContainer.new()
	v.add_child(r)
	var so := OptionButton.new()
	for s in ["egg", "young", "grown"]:
		so.add_item(s)
	so.item_selected.connect(func(i): form.stage = ["egg", "young", "grown"][i])
	r.add_child(so)
	for f in [["dc_hatch", "hatch DC"], ["dc_train", "train DC"], ["potions", "Growth Potions"]]:
		var sp := SpinBox.new()
		sp.min_value = 1 if f[0] == "potions" else 5
		sp.max_value = 10 if f[0] == "potions" else 40
		sp.value = form[f[0]]
		sp.prefix = f[1]
		var fk2: String = f[0]
		sp.value_changed.connect(func(x): form[fk2] = int(x))
		r.add_child(sp)
	var r2 := HBoxContainer.new()
	v.add_child(r2)
	r2.add_child(tb._button("Give", func():
		tb._close_modal()
		house_op("give_animal", form)))
	r2.add_child(tb._button("Cancel", tb._close_modal))


## Every housing step runs in the GM's game (players' games ask it).
func house_op(op: String, args: Dictionary, peer := 0, key := "") -> void:
	var c := camp()
	if c == null:
		tb.net.intent({"what": "camp_house", "op": op, "args": args})
		return
	var own_tokens: Array = []
	if peer > 0:
		own_tokens = (tb.state.seats.get(key, {}).get("tokens", []) as Array).map(func(x): return int(x))
	var allowed := func(t: Dictionary) -> bool:
		return peer == 0 or (not t.is_empty() and own_tokens.has(int(t.id)))
	var find_house := func(id: String) -> Dictionary:
		for h in c.houses:
			if str(h.id) == id:
				return h
		return {}
	var owner_tok := func(h: Dictionary) -> Dictionary:
		return token_of_key(str(h.get("owner", "")))
	var say := func(text: String) -> void:
		tb._log("[color=#8a5a1e][Housing][/color] " + text)
		c.add_log("housing", text)
	match op:
		"buy":
			var t: Dictionary = tb.state.token(int(args.get("token", -1)))
			if t.is_empty() or not allowed.call(t):
				return
			var cost := Housing.plot_cost(str(args.get("location", "")), str(args.get("size", "")))
			var s: Dictionary = tb.sheet_of(t)
			if cost <= 0 or int(s.get("clim", 0)) < cost:
				if peer > 0:
					tb.net.toast(peer, "Not enough Clim for that plot.")
				else:
					tb._log("[color=#9c2a1c]%s doesn't have %d Clim.[/color]" % [t.name, cost])
				return
			tb.adjust_character(t, 0, 0, -cost, {})
			var h := Housing.new_house(c.new_id(), str(args.get("name", "House")).left(60), key_of_token(t), str(t.name), str(args.location), str(args.size))
			c.houses.append(h)
			say.call("%s buys a %s plot (%s) for %d Clim and starts building %s." % [t.name, args.size, args.location, cost, h.name])
		"materials":
			var h2: Dictionary = find_house.call(str(args.get("house", "")))
			var t2: Dictionary = tb.state.token(int(args.get("token", -1)))
			if h2.is_empty() or t2.is_empty() or not allowed.call(t2):
				return
			var proj: Dictionary = h2 if str(args.get("facility", "")) == "" else Housing.facility(h2, str(args.facility))
			var cat := str(args.get("as", "Lumber"))
			if proj.is_empty() or not (proj.need as Dictionary).has(cat):
				tb._log("[color=#9c2a1c]That project doesn't need %s.[/color]" % cat)
				return
			var want := mini(int(args.get("units", 0)), int(proj.need[cat]) - int(proj.done.get(cat, 0)))
			var paid := Crafting.pay_material(tb.sheet_of(t2), str(args.get("material", "")), want)
			if paid.is_empty() or want <= 0:
				return
			tb.store_sheet(t2, paid)
			Housing.contribute(proj, cat, want)
			say.call("%s adds %d %s (as %s) to %s." % [t2.name, want, args.material, cat, h2.name if str(args.get("facility", "")) == "" else "the %s" % args.facility])
		"hire":
			var h3: Dictionary = find_house.call(str(args.get("house", "")))
			var ot: Dictionary = owner_tok.call(h3)
			if h3.is_empty() or ot.is_empty() or not allowed.call(ot) or bool(h3.finished):
				return
			var price := int(Housing.HOUSES[h3.size][1])
			if int(tb.sheet_of(ot).get("clim", 0)) < price:
				tb._log("[color=#9c2a1c]%s needs %d Clim to hire builders.[/color]" % [ot.name, price])
				return
			tb.adjust_character(ot, 0, 0, -price, {})
			var got := Housing.contribute(h3, "points", int(h3.need.points))
			say.call("%s hires builders for %d Clim: +%d crafting points on %s%s." % [ot.name, price, got, h3.name, " (the last points wait for the materials)" if not bool(h3.finished) else ""])
		"points":
			if peer > 0:
				return      # the GM only
			var h4: Dictionary = find_house.call(str(args.get("house", "")))
			var proj4: Dictionary = h4 if str(args.get("facility", "")) == "" else Housing.facility(h4, str(args.facility))
			if not proj4.is_empty():
				var got4 := Housing.contribute(proj4, "points", int(args.get("n", 0)))
				say.call("+%d crafting points on %s." % [got4, h4.name])
		"upgrade":
			var h5: Dictionary = find_house.call(str(args.get("house", "")))
			var ot5: Dictionary = owner_tok.call(h5)
			var u := Housing.upgrade_cost(h5)
			if h5.is_empty() or ot5.is_empty() or not allowed.call(ot5) or u.is_empty():
				return
			if int(tb.sheet_of(ot5).get("clim", 0)) < int(u.plot):
				tb._log("[color=#9c2a1c]%s needs %d Clim for the bigger plot.[/color]" % [ot5.name, int(u.plot)])
				return
			tb.adjust_character(ot5, 0, 0, -int(u.plot), {})
			Housing.start_upgrade(h5)
			say.call("%s buys more land (%d Clim) and starts upgrading %s to a %s house." % [ot5.name, int(u.plot), h5.name, h5.size])
		"facility":
			var h6: Dictionary = find_house.call(str(args.get("house", "")))
			var ot6: Dictionary = owner_tok.call(h6)
			if h6.is_empty() or (peer > 0 and not allowed.call(ot6)):
				return
			if Housing.start_facility(tb.rd, h6, str(args.get("name", ""))):
				say.call("Building %s (level %d) at %s." % [args.name, int(Housing.facility(h6, str(args.name)).level) + 1, h6.name])
		"give_animal":
			if peer > 0:
				return
			var t7: Dictionary = tb.state.token(int(args.get("token", -1)))
			if t7.is_empty():
				return
			var s7: Dictionary = tb.sheet_of(t7)
			var animals: Array = s7.get("animals", []) if typeof(s7.get("animals")) == TYPE_ARRAY else []
			var nm := str(args.get("name", "")).strip_edges()
			animals.append(Housing.new_animal(c.new_id(), nm if nm != "" else "Little one", str(args.get("species", "animal")), str(args.get("becomes", "")),
				str(args.get("stage", "egg")), int(args.get("dc_hatch", 15)), int(args.get("dc_train", 15)), int(args.get("potions", 1))))
			s7.animals = animals
			tb.store_sheet(t7, s7)
			say.call("%s receives %s (%s, %s)." % [t7.name, animals.back().name, animals.back().species, animals.back().stage])
	c.save()
	refresh()
