extends Node2D
## The arcade race scene: the race and the screen on top of it.

func _ready() -> void:
	var race = load("res://arcade/race.gd").new()
	add_child(race)
	var hud = load("res://arcade/hud.gd").new()
	hud.race = race
	add_child(hud)
