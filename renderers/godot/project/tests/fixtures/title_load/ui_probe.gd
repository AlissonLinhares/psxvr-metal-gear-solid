extends "res://save_ui.gd"

func _ready() -> void:
	add_child(preload("res://tests/fixtures/title_load/probe.gd").new())
