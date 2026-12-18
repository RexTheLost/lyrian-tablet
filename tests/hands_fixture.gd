extends "res://tests/weapon_group_fixture.gd"
## The scripted table, also keeping the action roles every mini was asked to play.

var played: Array = []


func mini_attack(att: Dictionary, def: Dictionary, roles: Array = [], fallback := "attack") -> void:
	played.append({"id": int(att.id), "roles": roles.duplicate(), "fallback": fallback})
	super(att, def, roles, fallback)
