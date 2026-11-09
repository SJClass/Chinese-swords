extends MarginContainer
## One stage card in the Game Admin Panel's Levels page (StageItem.tscn): shows one
## entry of GameLevels.json "Levels" (call setup(level)).
##
##   LevelName -> Label_titile
##   levelIcon -> TextureRect_image (a file in ICON_DIR)

const ICON_DIR := "res://assets/Icons-stages/"
const KEY_LEVEL_NAME := "LevelName"
const KEY_LEVEL_ICON := "levelIcon"

@onready var title_label: Label = find_child("Label_titile", true, false)
@onready var image: TextureRect = find_child("TextureRect_image", true, false)

var data: Dictionary = {}


## Fills the card from one raw "Levels" entry.
func setup(level: Dictionary) -> void:
	data = level
	if not is_node_ready():
		await ready
	if title_label:
		var level_name := str(level.get(KEY_LEVEL_NAME, "")).strip_edges()
		title_label.text = level_name if level_name != "" else "(unnamed)"
	if image:
		image.texture = _load_icon(str(level.get(KEY_LEVEL_ICON, "")).strip_edges())


func _load_icon(file_name: String) -> Texture2D:
	if file_name == "":
		return null
	var path := ICON_DIR + file_name
	if not ResourceLoader.exists(path):
		push_warning("StageItem: level icon %s not found." % path)
		return null
	return load(path) as Texture2D
