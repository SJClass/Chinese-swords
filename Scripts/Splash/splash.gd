extends Node2D
## Opening splash (scenes/Splash/Splash.tscn, the project's main scene): a 10-second
## "WAR FIELD – Sector Defense" teaser played on the real battlefield with the real
## units, cut into shots:
##   0.0–1.5  dark → empty battlefield, slow push-in, red warning pulse, low rumble
##   1.5–3.0  ground column rolls in from the left; the heavy tank fires its cannon
##   3.0–4.5  helicopter gunship + missile helicopter attack the base
##   4.5–6.0  drone swarm; the Drone Catcher nets one and pulls it down
##   6.0–7.5  fighter jet streaks across; the bomber's bomb chain over the anti-air guns
##   7.5–8.5  the whole defence fires back, an aircraft goes down, flash to white
##   8.5–10   end card: WAR FIELD / SECTOR DEFENSE, COMING SOON slams in, Stay Tuned
## Then (or on any tap / click / key) it opens the landing page through SceneManager and
## clears the back-history, so the splash is never returned to.
## The battlefield's own waves are stopped and it can never record a level completion
## (victory_possible = false), so GameLevels.json is never touched.

const NEXT_SCENE := "res://scenes/LandingPage.tscn"
const WAR_SCENE := preload("res://scenes/WarScene.tscn")
const BG_TILES := preload("res://scenes/UI/CommonBGTiles.tscn")
const TITLE_FONT := preload("res://Fonts/BlackOpsOne-Regular.ttf")

const OLIVE_DARK := Color(0.10, 0.11, 0.06)
const ORANGE := Color(1.0, 0.62, 0.08)
const OUTLINE := Color(0.04, 0.04, 0.02)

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

## The defended base on the right, plus one forward MG nest the ground column meets.
## (type, battlefield-local position)
const DEFENDERS := [
	["mg", Vector2(1480, 250)], ["mg", Vector2(1480, 650)], ["sentry", Vector2(1360, 450)],
	["rocket", Vector2(1600, 360)], ["flak", Vector2(1620, 600)], ["sam", Vector2(1720, 200)],
	["catcher", Vector2(1220, 170)], ["mg", Vector2(470, 440)],
]
## Units, by time: (seconds, type, battlefield-local position, starting health share).
const UNITS := [
	[1.5, "heavy_tank", Vector2(150, 450), 1.0], [1.5, "ifv", Vector2(90, 310), 1.0],
	[1.5, "ifv", Vector2(70, 590), 1.0], [1.5, "ifv", Vector2(-10, 450), 1.0],
	[1.5, "soldier", Vector2(250, 370), 1.0], [1.5, "soldier", Vector2(240, 530), 1.0],
	[1.5, "rocket_soldier", Vector2(210, 250), 1.0], [1.5, "soldier", Vector2(170, 680), 1.0],
	[1.6, "rocket_soldier", Vector2(30, 230), 1.0], [1.7, "soldier", Vector2(20, 670), 1.0],
	[2.9, "gunship", Vector2(820, 360), 0.5], [3.0, "missile_heli", Vector2(760, 590), 0.6],
	[4.3, "drone_gun", Vector2(930, 150), 1.0], [4.4, "drone_rockets", Vector2(860, 300), 1.0],
	[4.5, "drone_gun", Vector2(800, 220), 1.0],
	[5.9, "jet", Vector2(150, 300), 0.6], [6.0, "bomber", Vector2(1050, 610), 0.6],
]
## Shots: (start s, camera centre (battlefield-local), zoom, centre at shot end, zoom at shot end).
const SHOTS := [
	[0.0, Vector2(1060, 448), 1.0, Vector2(1100, 448), 1.15],
	[1.5, Vector2(380, 455), 1.7, Vector2(440, 455), 1.8],
	[3.0, Vector2(1080, 470), 1.35, Vector2(1160, 450), 1.45],
	[4.5, Vector2(1080, 230), 1.7, Vector2(1120, 220), 1.8],
	[6.0, Vector2(760, 448), 1.05, Vector2(1100, 448), 1.1],
	[7.5, Vector2(960, 448), 1.0, Vector2(980, 448), 1.08],
]
## Camera shakes: (time, strength px).
const SHAKES := [[2.25, 7.0], [6.7, 9.0], [7.0, 9.0], [7.3, 11.0], [7.85, 12.0]]

@export_range(4.0, 30.0, 0.5, "suffix:s") var duration := 10.0
@export_range(1.0, 30.0, 0.1, "suffix:s") var end_card_at := 8.5

var war_scene: Node2D
var _time := 0.0
var _next_unit := 0
var _next_shot := 0
var _next_shake := 0
var _camera: Camera2D
var _shake := 0.0
var _shot_tween: Tween
var _overlay: CanvasLayer
var _black: ColorRect
var _alarm: ColorRect
var _white: ColorRect
var _end_card: Control
var _beats := {}
var _leaving := false
## The timeline starts once the background is filled (one frame after _ready).
var _started := false
var _aircraft: Array[Node2D] = []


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
	_place_defenders()
	_build_overlay()
	_build_end_card()
	_camera = Camera2D.new()
	add_child(_camera)
	_camera.make_current()
	# Ground everywhere any shot can look: fill the tiles once with the camera pulled far out.
	_camera.position = Vector2(960, 448)
	_camera.zoom = Vector2.ONE * 0.45
	await get_tree().process_frame
	if tiles.has_method("_fill"):
		tiles.call("_fill")
	_started = true
	_play_sound("res://audio/explosions/sector_destroyed.wav", -4.0, 0.35)  # low rumble


func _process(delta: float) -> void:
	if _leaving or not _started:
		return
	_time += delta
	while _next_shot < SHOTS.size() and _time >= SHOTS[_next_shot][0]:
		_cut_to(_next_shot)
		_next_shot += 1
	while _next_unit < UNITS.size() and _time >= UNITS[_next_unit][0]:
		_spawn(UNITS[_next_unit])
		_next_unit += 1
	while _next_shake < SHAKES.size() and _time >= SHAKES[_next_shake][0]:
		_shake = SHAKES[_next_shake][1]
		_next_shake += 1
	_run_beats()
	_update_shake(delta)
	if _time >= duration:
		_leave()


func _unhandled_input(event: InputEvent) -> void:
	var tap: bool = (event is InputEventMouseButton or event is InputEventScreenTouch) and event.pressed
	if tap or (event is InputEventKey and event.pressed and not event.echo):
		get_viewport().set_input_as_handled()
		_leave()


## Opens the landing page (once) and forgets the splash in the back-history.
func _leave() -> void:
	if _leaving:
		return
	_leaving = true
	SceneManager.change_scene(NEXT_SCENE)
	SceneManager.scene_changed.connect(func(_c, _p): SceneManager.clear_history(), CONNECT_ONE_SHOT)


# --- Battlefield ------------------------------------------------------------------

func _place_defenders() -> void:
	var ground: Node2D = war_scene.war_ground
	for entry: Array in DEFENDERS:
		var defender := (load(DEFENDER[entry[0]]) as PackedScene).instantiate() as Node2D
		defender.position = entry[1]
		ground.add_child(defender)


func _spawn(entry: Array) -> void:
	var enemy := (load(ENEMY[entry[1]]) as PackedScene).instantiate() as Node2D
	enemy.rotation_degrees = 90.0
	if enemy.get("is_air_unit") == true:
		war_scene.war_sky.add_child(enemy)
		enemy.global_position = war_scene.to_global(entry[2])
		_aircraft.append(enemy)
	else:
		enemy.position = entry[2]
		war_scene.war_ground.add_child(enemy)
		if entry[1] == "heavy_tank":
			enemy.set("firing_range", 460.0)  # reaches the forward MG nest during its shot
	if enemy.get("health") is float:
		enemy.set("health", enemy.get("health") * float(entry[3]))


## An aircraft still flying bursts into flames and goes down.
func _shoot_down_aircraft() -> void:
	for aircraft in _aircraft:
		if is_instance_valid(aircraft) and aircraft.has_method("take_damage") \
				and (not aircraft.has_method("is_alive") or aircraft.is_alive()):
			if aircraft.get_method_argument_count("take_damage") >= 2:
				aircraft.call("take_damage", 100000.0, self)
			else:
				aircraft.call("take_damage", 100000.0)
			return


# --- Camera ----------------------------------------------------------------------

## A hard cut to the shot's framing, then a slow push / pan through it.
func _cut_to(index: int) -> void:
	var shot: Array = SHOTS[index]
	var end_time: float = SHOTS[index + 1][0] if index + 1 < SHOTS.size() else end_card_at
	if _shot_tween:
		_shot_tween.kill()
	_camera.position = war_scene.to_global(shot[1])
	_camera.zoom = Vector2.ONE * float(shot[2])
	_shot_tween = create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_shot_tween.tween_property(_camera, "position", war_scene.to_global(shot[3]), end_time - shot[0])
	_shot_tween.tween_property(_camera, "zoom", Vector2.ONE * float(shot[4]), end_time - shot[0])


func _update_shake(delta: float) -> void:
	_camera.offset = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * _shake
	_shake = move_toward(_shake, 0.0, 40.0 * delta)


# --- Timed beats (overlay, sounds, end card) ----------------------------------------

func _run_beats() -> void:
	_beat(0.0, func(): create_tween().tween_property(_black, "color:a", 0.0, 1.1))
	_beat(0.35, _pulse_alarm)
	_beat(0.95, _pulse_alarm)
	_beat(5.95, func(): _play_sound("res://audio/weapons/rocket/rocket_flight.wav", 0.0, 1.6))  # jet whoosh
	_beat(7.8, _shoot_down_aircraft)
	_beat(8.3, func():
		var flash := create_tween()
		flash.tween_property(_white, "color:a", 1.0, 0.18))
	_beat(end_card_at, _show_end_card)


## Runs `action` once, the first frame at or after `at` seconds.
func _beat(at: float, action: Callable) -> void:
	if _time >= at and not _beats.has(at):
		_beats[at] = true
		action.call()


func _pulse_alarm() -> void:
	var pulse := create_tween()
	pulse.tween_property(_alarm, "color:a", 0.38, 0.12)
	pulse.tween_property(_alarm, "color:a", 0.0, 0.35)


func _play_sound(path: String, volume_db := 0.0, pitch := 1.0) -> void:
	var player := AudioStreamPlayer.new()
	player.stream = load(path)
	player.volume_db = volume_db
	player.pitch_scale = pitch
	add_child(player)
	player.play()
	player.finished.connect(player.queue_free)


func _build_overlay() -> void:
	_overlay = CanvasLayer.new()
	_overlay.layer = 40
	add_child(_overlay)
	# Red warning pulse: a vignette-like full-screen tint.
	_alarm = _full_rect(Color(0.85, 0.05, 0.03, 0.0))
	_white = _full_rect(Color(1, 1, 1, 0))
	_black = _full_rect(Color(0, 0, 0, 1))


func _full_rect(color: Color) -> ColorRect:
	var rect := ColorRect.new()
	rect.color = color
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(rect)
	return rect


# --- End card -----------------------------------------------------------------------

func _build_end_card() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 50
	add_child(layer)
	_end_card = ColorRect.new()
	(_end_card as ColorRect).color = OLIVE_DARK
	_end_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_end_card.set_anchors_preset(Control.PRESET_FULL_RECT)
	_end_card.visible = false
	layer.add_child(_end_card)
	var grid := Control.new()
	grid.name = "Grid"
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.set_anchors_preset(Control.PRESET_FULL_RECT)
	grid.draw.connect(func():
		var line := Color(0.75, 0.78, 0.5, 0.07)
		for x in range(0, int(grid.size.x) + 64, 64):
			grid.draw_line(Vector2(x, 0), Vector2(x, grid.size.y), line, 2.0)
		for y in range(0, int(grid.size.y) + 64, 64):
			grid.draw_line(Vector2(0, y), Vector2(grid.size.x, y), line, 2.0))
	_end_card.add_child(grid)
	var box := VBoxContainer.new()
	box.name = "Box"
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 14)
	_end_card.add_child(box)
	box.add_child(_title_label())
	box.add_child(_label("SECTOR DEFENSE", 46, Color(0.93, 0.9, 0.78), "Subtitle"))
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 46)
	box.add_child(spacer)
	box.add_child(_label("COMING SOON", 128, ORANGE, "ComingSoon"))
	box.add_child(_label("Stay Tuned", 50, Color.WHITE, "StayTuned"))


func _title_label() -> RichTextLabel:
	var title := RichTextLabel.new()
	title.name = "Title"
	title.bbcode_enabled = true
	title.fit_content = true
	title.scroll_active = false
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	title.add_theme_font_override("normal_font", TITLE_FONT)
	title.add_theme_font_size_override("normal_font_size", 156)
	title.add_theme_constant_override("outline_size", 12)
	title.add_theme_color_override("font_outline_color", OUTLINE)
	title.add_theme_constant_override("shadow_offset_x", 6)
	title.add_theme_constant_override("shadow_offset_y", 8)
	title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	title.text = "[center]WAR [color=#%s]FIELD[/color][/center]" % ORANGE.to_html(false)
	return title


func _label(text: String, size: int, color: Color, node_name: String) -> Label:
	var label := Label.new()
	label.name = node_name
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", TITLE_FONT)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_constant_override("outline_size", 10)
	label.add_theme_color_override("font_outline_color", OUTLINE)
	label.add_theme_constant_override("shadow_offset_x", 5)
	label.add_theme_constant_override("shadow_offset_y", 7)
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	return label


## The flash clears onto the card: title, then (after a beat of silence) COMING SOON
## slams in with an impact, a shake and a dust burst; Stay Tuned; the frame holds.
func _show_end_card() -> void:
	_end_card.visible = true
	var title := _end_card.find_child("Title", true, false) as Control
	var subtitle := _end_card.find_child("Subtitle", true, false) as Control
	var coming := _end_card.find_child("ComingSoon", true, false) as Control
	var tuned := _end_card.find_child("StayTuned", true, false) as Control
	for item in [title, subtitle, coming, tuned]:
		item.modulate.a = 0.0
	var card := create_tween()
	card.tween_property(_white, "color:a", 0.0, 0.25)
	card.parallel().tween_property(title, "modulate:a", 1.0, 0.25)
	card.tween_property(subtitle, "modulate:a", 1.0, 0.2)
	card.tween_interval(0.15)
	card.tween_callback(func():
		coming.pivot_offset = coming.size * 0.5
		coming.scale = Vector2.ONE * 2.0
		_play_sound("res://audio/impacts/heavy_impact_1.wav", 2.0, 0.8))
	card.tween_property(coming, "modulate:a", 1.0, 0.08)
	card.parallel().tween_property(coming, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	card.tween_callback(func():
		_dust_burst(coming.get_global_rect())
		_shake_card())
	card.tween_property(tuned, "modulate:a", 1.0, 0.3).set_delay(0.12)
	# "COMING SOON" glows.
	var glow := create_tween().set_loops()
	glow.tween_property(coming, "self_modulate", Color(1.25, 1.15, 0.9), 0.45)
	glow.tween_property(coming, "self_modulate", Color.WHITE, 0.45)


func _shake_card() -> void:
	var box := _end_card.find_child("Box", true, false) as Control
	var shake := create_tween()
	for i in 6:
		shake.tween_property(box, "position", Vector2(randf_range(-9, 9), randf_range(-7, 7)), 0.03)
	shake.tween_property(box, "position", Vector2.ZERO, 0.04)


func _dust_burst(around: Rect2) -> void:
	for side in [-1.0, 1.0]:
		var dust := CPUParticles2D.new()
		dust.one_shot = true
		dust.explosiveness = 0.95
		dust.amount = 40
		dust.lifetime = 0.9
		dust.position = Vector2(around.get_center().x + side * around.size.x * 0.32, around.end.y - 10)
		dust.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
		dust.emission_rect_extents = Vector2(around.size.x * 0.22, 6)
		dust.direction = Vector2(side * 0.6, -1.0)
		dust.spread = 50.0
		dust.initial_velocity_min = 60.0
		dust.initial_velocity_max = 220.0
		dust.gravity = Vector2(0, 260)
		dust.damping_min = 40.0
		dust.damping_max = 90.0
		dust.scale_amount_min = 4.0
		dust.scale_amount_max = 11.0
		var fade := Gradient.new()
		fade.set_color(0, Color(0.78, 0.7, 0.52, 0.85))
		fade.set_color(1, Color(0.6, 0.55, 0.42, 0.0))
		dust.color_ramp = fade
		_end_card.add_child(dust)
		dust.emitting = true
