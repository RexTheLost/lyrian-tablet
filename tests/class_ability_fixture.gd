extends "res://ui/table/table.gd"
## The real table with scripted answers: tokens in `manual` are asked, `answers` (by prompt title)
## picks the option, everyone else plays automatically. Keeps every attack roll that reached a defender.

var manual: Array = []
var answers := {}
var asked: Array = []
var rolls: Array = []


func _auto_for(t: Dictionary) -> bool:
	return not manual.has(int(t.get("id", -1)))


func _ask_for(_t: Dictionary, title: String, _body: String, options: Array) -> String:
	asked.append(title)
	var want := str(answers.get(title, ""))
	for o in options:
		if str(o.id) == want and bool(o.get("ok", true)):
			return want
	return str(options[0].id)


func _choose_reaction(att: Dictionary, def: Dictionary, roll: Dictionary, cover: String) -> Dictionary:
	var rr: Dictionary = await super(att, def, roll, cover)
	rolls.append({"att": int(att.id), "def": int(def.id), "roll": roll.duplicate(true), "reaction": str(rr.reaction)})
	return rr
