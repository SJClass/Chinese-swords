extends PanelContainer
## One mission row on the Units & Towers page's Missions tab (LevelsItem.tscn), for
## one GameLevels.json Levels[].SubLevel entry (call setup()). Looks are in the
## scene; this fills values. Nodes are found by name:
##   Label_id        "<stage>-<mission>"
##   Label_supply    StartingBudget (+ bonus)
##   Label_enemies   totalEneny
##   HFlowContainer_waves   one copy of Wave_template per wave: Label_wave ("W1 ·
##                   EARLY") and, in HBoxContainer_units, one EnemyItem per Enemy item
##                   (matched by EnemiesId, else by its Name scene file)
##   TextureRect_reward / Label_reward   the defender UnlockDefenderId unlocks ("-")
## A missing value shows "-".

const ENEMY_ITEM_SCENE := preload("res://scenes/Game Admin Panel/EnemyItem.tscn")
const ICON_DIR := "res://assets/Icons-weapons/"

var data: Dictionary = {}


## `enemies` maps EnemiesId and SceneName -> "enemies" entry; `defenders` maps
## DefenderId -> "Defenders" entry.
func setup(sub_level: Dictionary, code: String, enemies: Dictionary, defenders: Dictionary) -> void:
	data = sub_level
	if not is_node_ready():
		await ready
	_set_text("Label_id", code)
	var budget: Variant = sub_level.get("StartingBudget")
	var bonus: Variant = sub_level.get("bonus")
	var supply := float(budget) + (float(bonus) if bonus is int or bonus is float else 0.0) if budget is int or budget is float else -1.0
	_set_text("Label_supply", str(int(supply)) if supply >= 0.0 else "-")
	var total: Variant = sub_level.get("totalEneny")
	_set_text("Label_enemies", str(int(total)) if total is int or total is float else "-")
	_fill_waves(sub_level.get("Waves", []), enemies)
	_fill_reward(sub_level.get("UnlockDefenderId"), defenders)


func _fill_waves(waves: Variant, enemies: Dictionary) -> void:
	var flow := find_child("HFlowContainer_waves", true, false) as Container
	var template := find_child("Wave_template", true, false) as Control
	if flow == null or template == null:
		return
	template.visible = false
	for child in flow.get_children():
		if child != template:
			child.queue_free()
	if not waves is Array:
		return
	for i in waves.size():
		var wave: Variant = waves[i]
		if not wave is Dictionary:
			continue
		var chip := template.duplicate() as Control
		chip.name = "Wave_%d" % (i + 1)
		chip.visible = true
		flow.add_child(chip)
		var label := chip.find_child("Label_wave", true, false) as Label
		if label:
			label.text = "W%d · %s" % [i + 1, str(wave.get("WaveName", "")).to_upper().trim_suffix(" WAVE")]
		var units := chip.find_child("HBoxContainer_units", true, false) as Container
		var items: Variant = wave.get("Enemy", [])
		if units == null or not items is Array:
			continue
		for item in items:
			if not item is Dictionary:
				continue
			var id: Variant = item.get("EnemiesId")
			var enemy: Dictionary = enemies.get(int(id), {}) if (id is int or id is float) else {}
			if enemy.is_empty():
				enemy = enemies.get(item.get("Name"), {})
			var count: Variant = item.get("Count")
			var unit := ENEMY_ITEM_SCENE.instantiate()
			units.add_child(unit)
			unit.setup(enemy, int(count) if (count is int or count is float) else 1)


func _fill_reward(unlock: Variant, defenders: Dictionary) -> void:
	var defender: Dictionary = defenders.get(int(unlock), {}) if (unlock is int or unlock is float) else {}
	_set_text("Label_reward", str(defender.get("WeaponName", "-")))
	var picture := find_child("TextureRect_reward", true, false) as TextureRect
	if picture:
		var image_name: Variant = defender.get("imageName")
		var path := ICON_DIR.path_join(image_name) if image_name is String and image_name != "" else ""
		picture.texture = load(path) as Texture2D if path != "" and ResourceLoader.exists(path) else null
		picture.visible = picture.texture != null


func _set_text(node_name: String, text: String) -> void:
	var label := find_child(node_name, true, false) as Label
	if label:
		label.text = text
