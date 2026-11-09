extends PanelContainer
## One enemy card in a Game Admin Panel wave (EnemyItem.tscn, inside the wave's
## HFlowContainer). Call setup(enemy, count) with the matching "enemies" entry of
## GameLevels.json and the wave's Count for it.
##
##   WeaponName     -> LabelName
##   target         -> LabelTarget (capitalised: "ground" -> "Ground")
##   Rank           -> LabelRank
##   CreationHealth -> LabelCreationTime
##   firingDamage   -> LabelFiringdamage
##   imageName      -> TextureRect (assets/Icons-weapons)
##   Count (wave)   -> the Count box
## A missing value shows "-".

const ICON_DIR := "res://assets/Icons-weapons/"
const ICON_PATH := "MarginContainer/HBoxContainer/TextureRect"
const COUNT_PATH := "MarginContainer/HBoxContainer/VBoxContainer/PanelContainer/MarginContainer/VBoxContainer/Label2"

## Label node name -> "enemies" key.
const FIELDS := {
	"LabelName": "WeaponName",
	"LabelTarget": "target",
	"LabelRank": "Rank",
	"LabelCreationTime": "CreationHealth",
	"LabelFiringdamage": "firingDamage",
}

var data: Dictionary = {}


func setup(enemy: Dictionary, count: Variant = null) -> void:
	data = enemy
	for label_name in FIELDS:
		var label := find_child(label_name, true, false) as Label
		if label:
			var text := _format(enemy.get(FIELDS[label_name]))
			label.text = text.capitalize() if FIELDS[label_name] == "target" and text != "-" else text
		else:
			push_warning("EnemyItem: no label %s." % label_name)
	var count_label := get_node_or_null(COUNT_PATH) as Label
	if count_label:
		count_label.text = _format(count)
	var icon := get_node_or_null(ICON_PATH) as TextureRect
	var image_name := str(enemy.get("imageName", ""))
	if icon and image_name != "":
		if ResourceLoader.exists(ICON_DIR + image_name):
			icon.texture = load(ICON_DIR + image_name)
		else:
			push_warning("EnemyItem: icon %s not found." % (ICON_DIR + image_name))


func _format(value: Variant) -> String:
	if value is int or value is float:
		var number := float(value)
		return str(int(number)) if is_equal_approx(number, roundf(number)) else str(snappedf(number, 0.01))
	if value == null or str(value).strip_edges() == "":
		return "-"
	return str(value)
