extends "res://tests/class_ability_fixture.gd"
## The scripted table, also answering the GM's own questions (Shearing: is it armored?).

func _gm_choice(title: String, body: String, options: Array) -> String:
	return await _ask_for({}, title, body, options)
