extends Node2D
## One card in the Game Admin Panel's Defender / Enemy pages (DefenderItem.tscn): shows
## one entry of GameLevels.json "Defenders" or "enemies" (call setup(entry)).
##
##   WeaponName           -> Label_title             imageName -> TextureRect (Icons-weapons)
##   Rank                 -> Value-Rank              ProgressBar_rank                (max 10)
##   Health               -> Value-health            ProgressBar_health              (max 1000)
##   creationTime         -> Value_creation_time     ProgressBar_time                (max 10)
##   CreationHealth       -> Value_creation_health   ProgressBar_creation-health     (max 10)
##   firingDamage         -> Value-Firing-damage     ProgressBar_damage              (max 50)
##   minimum-firing-range -> Value-Minimum-range     ProgressBar_minimum_range       (max 500)
##   maximum-firing-range -> Value-maximum-range     ProgressBar_maximum-range       (max 1000)
##   target               -> Value_target            right-hand ProgressBar_creation-health
##                                                   (air / ground = 50, both = 100, max 100)
##   Description          -> Label_description
## A key missing from the entry shows "-" and an empty bar.
##
## The root is a Node2D, so it takes no room in a container: content_size_changed
## reports the card's size (the admin panel sizes a holder Control from it), and the
## background Panel is stretched to the same size.

signal content_size_changed(size: Vector2)

const ICON_DIR := "res://assets/Icons-weapons/"
const VALUES := "MarginContainer/VBoxContainer/HBoxContainer/"
const LEFT_BARS := "MarginContainer/VBoxContainer/HBoxContainer/MarginContainer/VBoxContainer_ProgressBar/"
const RIGHT_BARS := "MarginContainer/VBoxContainer/HBoxContainer/MarginContainer2/VBoxContainer_ProgressBar/"

## JSON key -> [value label, progress bar, bar maximum].
const FIELDS := {
	"Rank": ["VBoxContainer2/Value-Rank", LEFT_BARS + "ProgressBar_rank", 10.0],
	"Health": ["VBoxContainer2/Value-health", LEFT_BARS + "ProgressBar_health", 1000.0],
	"creationTime": ["VBoxContainer2/Value_creation_time", LEFT_BARS + "ProgressBar_time", 10.0],
	"CreationHealth": ["VBoxContainer2/Value_creation_health", LEFT_BARS + "ProgressBar_creation-health", 10.0],
	"firingDamage": ["VBoxContainer4/Value-Firing-damage", RIGHT_BARS + "ProgressBar_damage", 500.0],
	"minimum-firing-range": ["VBoxContainer4/Value-Minimum-range", RIGHT_BARS + "ProgressBar_minimum_range", 1000.0],
	"maximum-firing-range": ["VBoxContainer4/Value-maximum-range", RIGHT_BARS + "ProgressBar_maximum-range", 1000.0],
}
const TARGET_LABEL := "VBoxContainer4/Value_target"
const TARGET_BAR := RIGHT_BARS + "ProgressBar_creation-health"
const TARGET_BAR_MAX := 100.0
## "target" value -> [shown text, bar value].
const TARGETS := {
	"air": ["Air", 50.0],
	"ground": ["Ground", 50.0],
	"both": ["Air, Ground", 100.0],
	"none": ["None", 0.0],
}

@onready var content: Control = $MarginContainer
@onready var background: Control = $Panel

var data: Dictionary = {}


func _ready() -> void:
	content.resized.connect(_on_content_resized)
	_on_content_resized.call_deferred()


## Fills the card from one Defenders / enemies entry.
func setup(entry: Dictionary) -> void:
	data = entry
	_set_label("MarginContainer/VBoxContainer/Label_title", str(entry.get("WeaponName", entry.get("SceneName", ""))))
	_set_label("MarginContainer/VBoxContainer/Label_description", str(entry.get("Description", "")))
	var icon := get_node_or_null(VALUES + "TextureRect") as TextureRect
	var image_name := str(entry.get("imageName", ""))
	if icon and image_name != "" and ResourceLoader.exists(ICON_DIR + image_name):
		icon.texture = load(ICON_DIR + image_name)
	for key in FIELDS:
		var field: Array = FIELDS[key]
		var value: Variant = entry.get(key)
		var is_number := value is int or value is float
		_set_label(VALUES + field[0], _format(value) if is_number else "-")
		_set_bar(field[1], float(value) if is_number else 0.0, field[2])
	var target := str(entry.get("target", "")).strip_edges().to_lower()
	var shown: Array = TARGETS.get(target, [target.capitalize() if target != "" else "-", 0.0])
	_set_label(VALUES + TARGET_LABEL, shown[0])
	_set_bar(TARGET_BAR, shown[1], TARGET_BAR_MAX)


func get_content_size() -> Vector2:
	return content.size


func _on_content_resized() -> void:
	background.position = content.position
	background.size = content.size
	content_size_changed.emit(content.size)


func _set_label(path: String, text: String) -> void:
	var label := get_node_or_null(path) as Label
	if label:
		label.text = text
	else:
		push_warning("DefenderItem: no label at %s." % path)


func _set_bar(path: String, value: float, maximum: float) -> void:
	var bar := get_node_or_null(path) as ProgressBar
	if bar == null:
		push_warning("DefenderItem: no progress bar at %s." % path)
		return
	bar.min_value = 0.0
	bar.max_value = maximum
	bar.value = clampf(value, 0.0, maximum)


func _format(value: Variant) -> String:
	var number := float(value)
	return str(int(number)) if is_equal_approx(number, roundf(number)) else str(snappedf(number, 0.01))
