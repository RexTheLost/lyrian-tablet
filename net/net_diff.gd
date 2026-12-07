class_name NetDiff
## Online play: the shared table view as a stream of small updates. The host diffs the view it
## sent last against the new one (diff_view); each player applies that to their copy (apply_diff).
## Used by ui/table/table_net.gd; checked by test_net_diff in tests/run_tests.gd.


## What changed from one shared view to the next ({} = nothing). Tokens and sheets go one by one,
## the log as lines dropped from the top + lines added, anything else as its whole new value.
static func diff_view(a: Dictionary, b: Dictionary) -> Dictionary:
	var out := {}
	var sa: Dictionary = a.state
	var sb: Dictionary = b.state
	var set_ := {}
	for k in sb:
		if k == "tokens" or k == "log":
			continue
		if not sa.has(k) or sa[k] != sb[k]:
			set_[k] = sb[k]
	var gone: Array = sa.keys().filter(func(k): return not sb.has(k))
	if not set_.is_empty():
		out.set = set_
	if not gone.is_empty():
		out.unset = gone
	# tokens by id
	var old := {}
	for t in sa.get("tokens", []):
		old[int(t.id)] = t
	var upd: Array = []
	var order: Array = []
	for t in sb.get("tokens", []):
		var id := int(t.id)
		order.append(id)
		if not old.has(id) or old[id] != t:
			upd.append(t)
		old.erase(id)
	var old_order: Array = (sa.get("tokens", []) as Array).map(func(t): return int(t.id))
	if old_order != order:
		out.tokens = {"upd": upd, "order": order}      # added, removed or reordered: the full id list
	elif not upd.is_empty():
		out.tokens = {"upd": upd}
	# log: the newest lines are appended, the oldest fall off the top
	var la: Array = sa.get("log", [])
	var lb: Array = sb.get("log", [])
	if la != lb:
		var drop := -1
		for s in la.size() + 1:
			var keep := la.size() - s
			if keep <= lb.size() and la.slice(s) == lb.slice(0, keep):
				drop = s
				break
		if drop < 0:
			out.log = {"all": lb}
		else:
			out.log = {"drop": drop, "add": lb.slice(la.size() - drop)}
	# sheets by token id
	var su := {}
	for k in b.sheets:
		if not a.sheets.has(k) or a.sheets[k] != b.sheets[k]:
			su[k] = b.sheets[k]
	var sd: Array = a.sheets.keys().filter(func(k): return not b.sheets.has(k))
	if not su.is_empty() or not sd.is_empty():
		out.sheets = {"upd": su, "del": sd}
	if a.players != b.players:
		out.players = b.players
	if a.people != b.people:
		out.people = b.people
	return out


## Player: applies a shared update to the table we hold (same shape as snapshot_for's).
static func apply_diff(snap: Dictionary, d: Dictionary) -> void:
	var st: Dictionary = snap.state
	for k in d.get("set", {}):
		st[k] = d.set[k]
	for k in d.get("unset", []):
		st.erase(k)
	if d.has("tokens"):
		var by := {}
		for t in st.get("tokens", []):
			by[int(t.id)] = t
		for t in d.tokens.get("upd", []):
			by[int(t.id)] = t
		var list: Array = []
		if d.tokens.has("order"):
			for id in d.tokens.order:
				if by.has(int(id)):
					list.append(by[int(id)])
		else:
			for t in st.get("tokens", []):
				list.append(by[int(t.id)])
		st.tokens = list
	if d.has("log"):
		if d.log.has("all"):
			st.log = d.log.all
		else:
			var lg: Array = st.get("log", [])
			st.log = lg.slice(int(d.log.get("drop", 0))) + d.log.get("add", [])
	if d.has("sheets"):
		for k in d.sheets.get("upd", {}):
			snap.sheets[k] = d.sheets.upd[k]
		for k in d.sheets.get("del", []):
			snap.sheets.erase(k)
	if d.has("players"):
		snap.players = d.players
	if d.has("people"):
		snap.people = d.people
