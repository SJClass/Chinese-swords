extends Node2D
## Weapon selector page (WeaponSelector.tscn): lists every weapon of GameLevels.json
## "Defenders" (GameManager.get_defenders(), in file order) as a WeaponSelectorItem in
## HFlowContainer_defenders. The placeholder cards the scene has there for designing
## are removed first.
##
## Details: the panel in ScrollContainer_details shows the weapon last tapped (the
## first one when the page opens):
##   Label_title          WeaponName
##   TextureRect-icon     res://assets/Icons-weapons/<imageName>
##   Label2_description   Description, then each "perks" item on its own line

const ITEM_SCENE := preload("res://scenes/WeaponSelector/WeaponSelectorItem.tscn")
## Description + perks, as the Units list writes it.
const UnitListItem := preload("res://Scripts/UnitsList/unit_list_item.gd")
const ICON_DIR := "res://assets/Icons-weapons/"

@onready var defender_list: Container = find_child("HFlowContainer_defenders", true, false) as Container
## The details panel's parts (looked up inside it: the page header has a Label_title too).
@onready var details: Node = find_child("ScrollContainer_details", true, false)
@onready var detail_title: Label = details.find_child("Label_title", true, false) as Label if details else null
@onready var detail_icon: TextureRect = details.find_child("TextureRect-icon", true, false) as TextureRect if details else null
@onready var detail_description: Label = details.find_child("Label2_description", true, false) as Label if details else null


func _ready() -> void:
	if defender_list == null:
		push_warning("WeaponSelector: HFlowContainer_defenders is missing; no weapons are listed.")
		return
	_populate()


func _populate() -> void:
	for child in defender_list.get_children():
		defender_list.remove_child(child)
		child.queue_free()
	var first: Dictionary = {}
	for entry in GameManager.get_defenders():
		if not entry is Dictionary:
			push_warning("WeaponSelector: a Defenders entry isn't an object; skipped.")
			continue
		var item := ITEM_SCENE.instantiate()
		item.setup(entry)
		item.tapped.connect(_on_item_tapped)
		defender_list.add_child(item)
		if first.is_empty():
			first = entry
	if not first.is_empty():
		show_details(first)


func _on_item_tapped(item: Control) -> void:
	show_details(item.get_entry())


## Fills the details panel with one Defenders entry.
func show_details(entry: Dictionary) -> void:
	if detail_title:
		detail_title.text = str(entry.get("WeaponName", ""))
	if detail_icon:
		var image_name: Variant = entry.get("imageName")
		var path := ICON_DIR.path_join(image_name) if image_name is String and image_name != "" else ""
		var texture: Texture2D = load(path) as Texture2D if path != "" and ResourceLoader.exists(path) else null
		if texture == null:
			push_warning("WeaponSelector: no image for \"%s\" (imageName = %s)." % [entry.get("WeaponName", "?"), image_name])
		detail_icon.texture = texture
		detail_icon.visible = texture != null
	if detail_description:
		detail_description.text = UnitListItem.describe(entry)
