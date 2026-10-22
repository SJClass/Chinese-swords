extends Node2D
## 10-second "WAR FIELD — Coming Soon" teaser (scenes/Teaser/Teaser.tscn), recorded
## with Godot's Movie Maker:
##   Godot --path . --write-movie Promo/WarField_Teaser.avi --fixed-fps 30 \
##         --resolution 1920x1080 res://scenes/Teaser/Teaser.tscn
##
## The real battlefield (WarScene) and real units run a fixed timeline: a ground column
## rolls in, helicopters, drones, a fighter jet and a bomber attack, the defenders fight
## back, then an end card. Its own waves are stopped and it can never record a level
## completion (victory_possible = false), so GameLevels.json is never touched.
## Quits by itself after `duration` seconds.

const WAR_SCENE := preload("res://scenes/WarScene.tscn")
const BG_TILES := preload("res://scenes/UI/CommonBGTiles.tscn")
const TITLE_FONT := preload("res://Fonts/BlackOpsOne-Regular.ttf")

const ENEMY := {
	"soldier": "res://scenes/Enemy/Soldier/Soldier.tscn",
	"rocket_soldier": "res://scenes/Enemy/SoldierWithRocket/SoldierWithRocket.tscn",
	"ifv": "res://scenes/Enemy/Tank-InfantryFightingVehicle/TankInfantryFightingVehicle.tscn",
	"heavy_tank": "res://scenes/Enemy/Tank-Heavy/TankHeavyVehicle.tscn",
	"gunship": "res://scenes/Enemy/Helicopter Gunship/HelicopterGunship.tscn",
	"missile_heli": "res://scenes/Enemy/Helicopter Missile launcher/HelicopterMissileLauncher.tscn",
	"drone_gun": "res://scenes/Enemy/Drones/DroneWithGun.tscn",
	"drone_rockets": "res://scenes/Enemy/Drones/DroneWithRockets.tscn",
	"jet": "res://scenes/Enemy/JetFighter/JetFighter.tscn",
	"bomber": "res://scenes/Enemy/JetBomber/JetBomber.tscn",
}
const DEFENDER := {
	"mg": "res://scenes/Defenders/Tower/MG/MG.tscn",
	"sentry": "res://scenes/Defenders/Tower/ShortGun/SGun.tscn",
	"rocket": "res://scenes/Defenders/Tower/Rocket Launcher/RocketLauncher.tscn",
	"flak": "res://scenes/Defenders/Tower/AntiAirCraftGun/AntiAirCraftGun.tscn",
	"sam": "res://scenes/Defenders/Tower/AntiAirDefenceSystem/AntiAirDefenceSystem.tscn",
	"catcher": "res://scenes/Defenders/Tower/DroneCatcher/DronCatcher.tscn",
}

## Defenders, as (type, fraction of the field's width, fraction of its height).
const DEFENDERS := [
	["mg", 0.30, 0.24], ["mg", 0.32, 0.76], ["sentry", 0.40, 0.50], ["rocket", 0.48, 0.34],
	["flak", 0.52, 0.66], ["sam", 0.60, 0.42], ["catcher", 0.38, 0.10],
]
## Timeline: (seconds, what, field-height fraction, x offset from the field's left edge).
const TIMELINE := [
	[0.0, "heavy_tank", 0.50, 260.0], [0.0, "ifv", 0.30, 360.0], [0.0, "ifv", 0.72, 330.0],
	[0.0, "soldier", 0.40, 470.0], [0.0, "soldier", 0.60, 440.0], [0.0, "rocket_soldier", 0.20, 400.0],
	[0.3, "soldier", 0.86, 300.0], [0.5, "rocket_soldier", 0.66, 240.0],
	[1.2, "gunship", 0.36, 260.0], [1.6, "missile_heli", 0.64, 220.0],
	[2.8, "drone_gun", 0.10, 420.0], [3.0, "drone_rockets", 0.20, 360.0], [3.2, "drone_gun", 0.84, 380.0],
	[4.0, "jet", 0.26, 120.0], [5.0, "bomber", 0.58, 160.0],
	[5.6, "ifv", 0.40, 120.0], [6.0, "drone_gun", 0.12, 300.0],
]
## Enemies start with this share of their health, so kills (and explosions) happen on
## camera within the 10 seconds.
const ENEMY_HEALTH_SHARE := 0.3

@export_range(4.0, 60.0, 0.5, "suffix:s") var duration := 10.0
## When the end card starts to fade in.
@export_range(1.0, 60.0, 0.1, "suffix:s") var end_card_at := 8.4

var war_scene: Node2D
var _time := 0.0
var _next_event := 0
var _camera: Camera2D
var _end_card: Control
var _end_card_shown := false


func _ready() -> void:
	var tiles := BG_TILES.instantiate()
	tiles.set("show_blocks", false)
	tiles.set("show_vehicles", false)
	add_child(tiles)
	war_scene = WAR_SCENE.instantiate()
	add_child(war_scene)
	war_scene.stop_all_enemy_spawning()
	war_scene.set("victory_possible", false)
	for enemy in get_tree().get_nodes_in_group(&"player"):
		enemy.queue_free()
	# The field centred in the frame.
	var field := _field()
	war_scene.position += (Vector2(1920.0, 1080.0) - field.size) * 0.5 - field.position
	_place_defenders()
	_setup_camera()
	_build_end_card()


func _process(delta: float) -> void:
	_time += delta
	while _next_event < TIMELINE.size() and _time >= TIMELINE[_next_event][0]:
		var event: Array = TIMELINE[_next_event]
		_spawn(event[1], event[2], event[3])
		_next_event += 1
	if not _end_card_shown and _time >= end_card_at:
		_show_end_card()
	if _time >= duration:
		get_tree().quit()


# --- Battlefield ----------------------------------------------------------------

func _field() -> Rect2:
	return war_scene.war_ground.get_battlefield_rect()


func _place_defenders() -> void:
	var ground: Node2D = war_scene.war_ground
	var field := _field()
	for entry: Array in DEFENDERS:
		var defender := (load(DEFENDER[entry[0]]) as PackedScene).instantiate() as Node2D
		defender.position = ground.to_local(field.position + field.size * Vector2(entry[1], entry[2]))
		ground.add_child(defender)


## Every unit appears already on the field (x_offset from its left edge), in action.
func _spawn(kind: String, y_fraction: float, x_offset: float) -> void:
	var ground: Node2D = war_scene.war_ground
	var field := _field()
	var scene := load(ENEMY[kind]) as PackedScene
	var enemy := scene.instantiate() as Node2D
	enemy.rotation_degrees = 90.0
	var at := Vector2(field.position.x + x_offset, field.position.y + field.size.y * y_fraction)
	if enemy.get("is_air_unit") == true:
		war_scene.war_sky.add_child(enemy)
		enemy.global_position = at
	else:
		enemy.position = ground.to_local(at)
		ground.add_child(enemy)
	if enemy.get("health") is float:
		enemy.set("health", enemy.get("health") * ENEMY_HEALTH_SHARE)


# --- Camera: push in on the entry, then pull back to the whole field --------------

func _setup_camera() -> void:
	_camera = Camera2D.new()
	add_child(_camera)
	_camera.position = Vector2(820.0, 560.0)
	_camera.zoom = Vector2.ONE * 1.25
	_camera.make_current()
	var move := create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	move.tween_property(_camera, "position", Vector2(960.0, 540.0), 4.5).set_delay(0.6)
	move.tween_property(_camera, "zoom", Vector2.ONE, 4.5).set_delay(0.6)


# --- End card -----------------------------------------------------------------------

func _build_end_card() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 50
	add_child(layer)
	_end_card = ColorRect.new()
	(_end_card as ColorRect).color = Color(0.10, 0.11, 0.06, 0.94)
	_end_card.set_anchors_preset(Control.PRESET_FULL_RECT)
	_end_card.modulate.a = 0.0
	layer.add_child(_end_card)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 18)
	_end_card.add_child(box)
	box.add_child(_title_label())
	box.add_child(_label("SECTOR DEFENSE", 44, Color(0.93, 0.9, 0.78)))
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 40)
	box.add_child(spacer)
	box.add_child(_label("COMING SOON", 120, Color(1.0, 0.62, 0.08), "ComingSoon"))
	box.add_child(_label("Stay Tuned", 48, Color.WHITE, "StayTuned"))


func _title_label() -> RichTextLabel:
	var title := RichTextLabel.new()
	title.bbcode_enabled = true
	title.fit_content = true
	title.scroll_active = false
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	title.custom_minimum_size = Vector2(1920, 0)
	title.add_theme_font_override("normal_font", TITLE_FONT)
	title.add_theme_font_size_override("normal_font_size", 150)
	title.add_theme_constant_override("outline_size", 10)
	title.add_theme_color_override("font_outline_color", Color(0.05, 0.05, 0.03))
	title.text = "[center]WAR [color=#ff9e14]FIELD[/color][/center]"
	return title


func _label(text: String, size: int, color: Color, node_name := "") -> Label:
	var label := Label.new()
	if node_name != "":
		label.name = node_name
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", TITLE_FONT)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_constant_override("outline_size", 8)
	label.add_theme_color_override("font_outline_color", Color(0.05, 0.05, 0.03))
	return label


func _show_end_card() -> void:
	_end_card_shown = true
	var coming := _end_card.find_child("ComingSoon", true, false) as Control
	var tuned := _end_card.find_child("StayTuned", true, false) as Control
	coming.modulate.a = 0.0
	tuned.modulate.a = 0.0
	var card := create_tween()
	card.tween_property(_end_card, "modulate:a", 1.0, 0.35)
	# "COMING SOON" slams in, then "Stay Tuned".
	card.tween_callback(func():
		coming.pivot_offset = coming.size * 0.5
		coming.scale = Vector2.ONE * 1.8)
	card.tween_property(coming, "modulate:a", 1.0, 0.12)
	card.parallel().tween_property(coming, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	card.tween_property(tuned, "modulate:a", 1.0, 0.3).set_delay(0.15)
