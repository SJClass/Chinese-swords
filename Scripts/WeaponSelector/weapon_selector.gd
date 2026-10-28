extends Node2D
## Weapon selector page (WeaponSelector.tscn): lists every weapon of GameLevels.json
## "Defenders" (GameManager.get_defenders(), in file order) as a WeaponSelectorItem in
## HFlowContainer_defenders. The placeholder cards the scene has there for designing
## are removed first.

const ITEM_SCENE := preload("res://scenes/WeaponSelector/WeaponSelectorItem.tscn")

@onready var defender_list: Container = find_child("HFlowContainer_defenders", true, false) as Container


func _ready() -> void:
	if defender_list == null:
		push_warning("WeaponSelector: HFlowContainer_defenders is missing; no weapons are listed.")
		return
	_populate()


func _populate() -> void:
	for child in defender_list.get_children():
		defender_list.remove_child(child)
		child.queue_free()
	for entry in GameManager.get_defenders():
		if not entry is Dictionary:
			push_warning("WeaponSelector: a Defenders entry isn't an object; skipped.")
			continue
		var item := ITEM_SCENE.instantiate()
		item.setup(entry)
		defender_list.add_child(item)
