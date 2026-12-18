extends "res://ui/table/table.gd"
## Use real card controls and target handlers without rendering the map in headless tests.

var last_roles: Array = []
var last_roll := {}
var reaction_choice := "opp_heavy"

func _auto_for(_t: Dictionary) -> bool:
	return false

func _ask_for(_t: Dictionary, _title: String, _body: String, options: Array) -> String:
	for option in options:
		if option.id == reaction_choice and option.ok:
			return reaction_choice
	return "skip"

func mini_attack(_att: Dictionary, _def: Dictionary, roles: Array = [], _fallback := "attack") -> void:
	last_roles = roles

func _attack_tricks(_att: Dictionary, _def: Dictionary, roll: Dictionary, _cover: String) -> Dictionary:
	# Capture the real roll immediately before the interactive defense window.
	last_roll = roll
	return {"negated": true}

func _recompute_reach() -> void:
	pass

func _show_info() -> void:
	pass
