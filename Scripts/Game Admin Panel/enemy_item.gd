extends PanelContainer
## One enemy in a wave chip on the Missions tab (EnemyItem.tscn): its picture
## (TextureRect, res://assets/Icons-weapons/<imageName>) and how many come
## (Label_count, "×N"). Looks are in the scene. Call setup(enemy, count).

const ICON_DIR := "res://assets/Icons-weapons/"


func setup(enemy: Dictionary, count: int) -> void:
	tooltip_text = str(enemy.get("WeaponName", ""))
	var picture := find_child("TextureRect", true, false) as TextureRect
	if picture:
		var image_name: Variant = enemy.get("imageName")
		var path := ICON_DIR.path_join(image_name) if image_name is String and image_name != "" else ""
		picture.texture = load(path) as Texture2D if path != "" and ResourceLoader.exists(path) else null
	var label := find_child("Label_count", true, false) as Label
	if label:
		label.text = "×%d" % count
