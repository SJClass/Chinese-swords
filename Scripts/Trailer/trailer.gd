extends "res://Scripts/Teaser/teaser.gd"
## Cinematic announcement trailer (scenes/Trailer/Trailer.tscn), 30 s, staged on the real
## battlefield with the game's own units, AI, projectiles and effects. Recorded with
## Movie Maker as a PNG sequence + WAV, then encoded to H.264 (see Promo/trailer_tools):
##   Godot --path . --write-movie <dir>/f.png --fixed-fps 60 --resolution 1920x1080 \
##         res://scenes/Trailer/Trailer.tscn
##
##   0–4    the approaching threat: slow pan, infantry and gun drones close in, the base
##          runs its gun drill. "THE BATTLE BEGINS..."
##   4–8    first counterattack: MGs, the Sentry Gun and AA guns open fire
##   8–13   escalation: armored column, attack helicopters, rocket drones; an outpost falls
##   13–19  advanced defences are deployed: tank traps + Laser Gun, Rocket Launcher Mk II
##          salvo, Drone Catcher nets, SAM / AA missiles
##   19–25  the final assault: jets, bombers, a heavy formation; MLRS, railgun, missile
##          strike, slow motion, chain of explosions
##   25–30  title: WAR FIELD / SECTOR DEFENSE, COMING SOON, STAY TUNED
##
## Only what Movie Maker records here is the picture and the battle's own sounds; the
## soundtrack (the game's own theme) is mixed in afterwards (Promo/trailer_tools/make_soundtrack.py, mix_audio.py).
## Like the teaser it stops the waves and can never record a level completion.

const T_ENEMY := {
	"soldier": "res://scenes/Enemy/Soldier/Soldier.tscn",
	"rocket_soldier": "res://scenes/Enemy/SoldierWithRocket/SoldierWithRocket.tscn",
	"ifv": "res://scenes/Enemy/Tank-InfantryFightingVehicle/TankInfantryFightingVehicle.tscn",
	"heavy_tank": "res://scenes/Enemy/Tank-Heavy/TankHeavyVehicle.tscn",
	"howitzer": "res://scenes/Enemy/HowitzerGunTanker/HowitzerGunTanker.tscn",
	"rocket_truck": "res://scenes/Enemy/RocketLaunchTruck/RocketLaunchTruck.tscn",
	"rail_bot": "res://scenes/Enemy/RailBotGun/RailBotGun.tscn",
	"apc": "res://scenes/Enemy/ArmoredPersonnelCarrier/ArmoredPersonnelCarrier.tscn",
	"gunship": "res://scenes/Enemy/Helicopter Gunship/HelicopterGunship.tscn",
	"missile_heli": "res://scenes/Enemy/Helicopter Missile launcher/HelicopterMissileLauncher.tscn",
	"drone_gun": "res://scenes/Enemy/Drones/DroneWithGun.tscn",
	"drone_rockets": "res://scenes/Enemy/Drones/DroneWithRockets.tscn",
	"jet": "res://scenes/Enemy/JetFighter/JetFighter.tscn",
	"bomber": "res://scenes/Enemy/JetBomber/JetBomber.tscn",
	"a10": "res://scenes/Enemy/A-10 Jet bomber/A10JetBomber.tscn",
	"stealth": "res://scenes/Enemy/StealthBomber/StealthBomber.tscn",
}
const T_DEFENDER := {
	"mg": "res://scenes/Defenders/Tower/MG/MG.tscn",
	"sentry": "res://scenes/Defenders/Tower/ShortGun/SGun.tscn",
	"flak": "res://scenes/Defenders/Tower/AntiAirCraftGun/AntiAirCraftGun.tscn",
	"rocket": "res://scenes/Defenders/Tower/Rocket Launcher/RocketLauncher.tscn",
	"mk2": "res://scenes/Defenders/Tower/Rocket Launcher Mk II/RocketLauncherMk2.tscn",
	"laser": "res://scenes/Defenders/Tower/LaserGun/LaserGun.tscn",
	"catcher": "res://scenes/Defenders/Tower/DroneCatcher/DronCatcher.tscn",
	"trap": "res://scenes/Defenders/MineAndTrap/Tank Trap/TankTrap.tscn",
	"scud": "res://scenes/Defenders/Tower/AntiAirCraftMissile/AntiAirCraftMissile.tscn",
	"sam": "res://scenes/Defenders/Tower/AntiAirDefenceSystem/AntiAirDefenceSystem.tscn",
	"mlrs": "res://scenes/Defenders/Multiple Launch Rocket System truck/MLRStruck.tscn",
	"railgun": "res://scenes/Defenders/Tower/Electromagnetic railgun/ElectromagneticRailgun.tscn",
	"heavy_strike": "res://scenes/Defenders/GroundMissile/GroundMissileHeavy.tscn",
}

const FIELD := Rect2(0, 0, 1920, 832)
const BAR_HEIGHT := 62.0

## The first line of defence, in place when the trailer opens: (type, position).
const START_DEFENDERS := [
	["mg", Vector2(1250, 300)], ["mg", Vector2(1250, 610)], ["sentry", Vector2(1400, 540)],
	["flak", Vector2(1480, 190)], ["flak", Vector2(1560, 720)], ["rocket", Vector2(1380, 370)],
]
## Defenders the player brings in later: (seconds, type, position).
const DEPLOY := [
	[13.10, "trap", Vector2(50, 0)], [13.25, "trap", Vector2(116, 0)],
	[13.40, "sam", Vector2(1700, 210)], [13.60, "laser", Vector2(1130, 330)],
	[13.95, "mk2", Vector2(1150, 640)], [14.15, "catcher", Vector2(1265, 745)],
	[14.30, "scud", Vector2(1700, 650)],
	[18.30, "mlrs", Vector2(1640, 448)], [18.55, "railgun", Vector2(1560, 310)],
]
## Enemies: (seconds, type, position, health share, heading in degrees (90 = east), speed or 0).
const T_UNITS := [
	# 1 · vanguard infantry and gun drones
	[0.0, "soldier", Vector2(900, 330), 0.5, 90.0, 0.0], [0.0, "soldier", Vector2(850, 400), 0.5, 90.0, 0.0],
	[0.0, "soldier", Vector2(920, 500), 0.5, 90.0, 0.0], [0.0, "soldier", Vector2(860, 570), 0.5, 90.0, 0.0],
	[0.0, "soldier", Vector2(780, 300), 0.6, 90.0, 0.0], [0.0, "soldier", Vector2(770, 620), 0.6, 90.0, 0.0],
	[0.0, "soldier", Vector2(560, 360), 0.8, 90.0, 0.0], [0.0, "soldier", Vector2(520, 450), 0.8, 90.0, 0.0],
	[0.0, "soldier", Vector2(580, 540), 0.8, 90.0, 0.0], [0.0, "soldier", Vector2(420, 400), 1.0, 90.0, 0.0],
	[0.0, "soldier", Vector2(400, 510), 1.0, 90.0, 0.0], [0.0, "soldier", Vector2(300, 330), 1.0, 90.0, 0.0],
	[0.0, "soldier", Vector2(280, 590), 1.0, 90.0, 0.0],
	[0.0, "soldier", Vector2(940, 420), 0.5, 90.0, 0.0], [0.0, "soldier", Vector2(880, 250), 0.6, 90.0, 0.0],
	[0.0, "soldier", Vector2(890, 660), 0.6, 90.0, 0.0], [0.0, "soldier", Vector2(800, 470), 0.7, 90.0, 0.0],
	[0.0, "drone_gun", Vector2(560, 170), 0.6, 90.0, 0.0], [0.0, "drone_gun", Vector2(430, 250), 0.7, 90.0, 0.0],
	[0.0, "drone_gun", Vector2(500, 720), 0.6, 90.0, 0.0],
	# 3 · the armored column, helicopters, rocket drones
	[7.85, "heavy_tank", Vector2(560, 448), 1.0, 90.0, 0.0], [7.85, "ifv", Vector2(430, 448), 1.0, 90.0, 0.0],
	[7.85, "rocket_truck", Vector2(300, 448), 1.0, 90.0, 0.0], [7.85, "howitzer", Vector2(150, 448), 1.0, 90.0, 0.0],
	[7.85, "ifv", Vector2(470, 620), 0.8, 90.0, 0.0], [7.85, "ifv", Vector2(380, 290), 1.0, 90.0, 0.0],
	[7.85, "rocket_soldier", Vector2(600, 360), 1.0, 90.0, 0.0], [7.85, "rocket_soldier", Vector2(520, 540), 1.0, 90.0, 0.0],
	[7.85, "rocket_soldier", Vector2(330, 370), 1.0, 90.0, 0.0], [7.85, "rocket_soldier", Vector2(250, 530), 1.0, 90.0, 0.0],
	[8.6, "gunship", Vector2(120, 230), 0.8, 90.0, 230.0], [9.0, "missile_heli", Vector2(60, 640), 0.9, 90.0, 215.0],
	[9.6, "drone_rockets", Vector2(180, 130), 1.0, 90.0, 0.0], [9.9, "drone_rockets", Vector2(120, 740), 1.0, 90.0, 0.0],
	# 4 · drones for the Drone Catcher
	[15.0, "drone_gun", Vector2(1020, 690), 1.0, 90.0, 0.0], [15.2, "drone_gun", Vector2(960, 560), 1.0, 90.0, 0.0],
	[15.5, "drone_rockets", Vector2(900, 760), 1.0, 90.0, 0.0],
	# 5 · the final assault: a heavy formation and the air force
	[16.6, "heavy_tank", Vector2(330, 300), 1.0, 90.0, 0.0], [16.6, "heavy_tank", Vector2(300, 600), 1.0, 90.0, 0.0],
	[16.6, "rail_bot", Vector2(200, 448), 1.0, 90.0, 0.0], [16.6, "apc", Vector2(160, 300), 1.0, 90.0, 0.0],
	[16.6, "howitzer", Vector2(120, 600), 1.0, 90.0, 0.0], [16.6, "ifv", Vector2(60, 448), 1.0, 90.0, 0.0],
	[16.6, "soldier", Vector2(400, 380), 1.0, 90.0, 0.0], [16.6, "soldier", Vector2(380, 520), 1.0, 90.0, 0.0],
	[16.6, "rocket_soldier", Vector2(250, 380), 1.0, 90.0, 0.0], [16.6, "rocket_soldier", Vector2(240, 520), 1.0, 90.0, 0.0],
	[16.6, "soldier", Vector2(110, 380), 1.0, 90.0, 0.0], [16.6, "soldier", Vector2(100, 520), 1.0, 90.0, 0.0],
	[18.9, "jet", Vector2(-160, 210), 1.0, 90.0, 520.0], [19.5, "jet", Vector2(-260, 660), 1.0, 84.0, 520.0],
	[19.2, "bomber", Vector2(-240, 448), 1.0, 90.0, 330.0], [19.9, "stealth", Vector2(260, -200), 1.0, 122.0, 300.0],
	[20.4, "a10", Vector2(-200, 330), 1.0, 96.0, 300.0], [20.2, "missile_heli", Vector2(-60, 560), 1.0, 90.0, 230.0],
	[20.6, "gunship", Vector2(-80, 140), 1.0, 90.0, 230.0],
]
## The edit: fast cuts, each one framed on whatever is happening at that moment.
## (seconds, anchor, offset, zoom, drift over the shot, zoom at shot end, follow)
## anchor: a battlefield position, a unit type (its first unit still alive) or
## [type, position] (the unit of that type nearest the position). With `follow` the
## camera keeps tracking the unit; otherwise it is framed once, at the cut.
const T_SHOTS := [
	# 1 · the approaching threat
	[0.0, Vector2(760, 440), Vector2.ZERO, 1.3, Vector2(130, 0), 1.3, false],
	[1.5, ["soldier", Vector2(900, 400)], Vector2(40, 20), 2.25, Vector2.ZERO, 2.42, true],
	[2.4, "drone_gun", Vector2(60, 40), 2.12, Vector2.ZERO, 2.3, true],
	[3.2, Vector2(1340, 440), Vector2.ZERO, 1.94, Vector2(40, 0), 2.11, false],
	# 2 · first counterattack
	[4.0, ["mg", Vector2(1250, 300)], Vector2(-150, 50), 2.25, Vector2(-30, 0), 2.42, false],
	[4.7, ["soldier", Vector2(1040, 430)], Vector2(60, 0), 2.19, Vector2.ZERO, 2.36, true],
	[5.3, ["mg", Vector2(1250, 610)], Vector2(-150, -50), 2.25, Vector2(-30, 0), 2.42, false],
	[5.9, "sentry", Vector2(-150, -20), 2.12, Vector2(-40, 0), 2.3, false],
	[6.5, "drone_gun", Vector2(30, 0), 2.0, Vector2.ZERO, 2.17, true],
	[7.25, ["flak", Vector2(1480, 190)], Vector2(-170, 90), 1.94, Vector2(-40, 0), 2.11, false],
	# 3 · escalation
	[8.0, "heavy_tank", Vector2(110, 0), 2.0, Vector2.ZERO, 1.93, true],
	[9.0, "gunship", Vector2(120, 40), 1.88, Vector2.ZERO, 2.05, true],
	[9.8, "rocket_truck", Vector2(110, 0), 2.19, Vector2.ZERO, 2.36, true],
	[10.5, "missile_heli", Vector2(130, -30), 1.88, Vector2.ZERO, 2.05, true],
	[11.2, ["ifv", Vector2(600, 290)], Vector2(100, 40), 2.12, Vector2.ZERO, 2.3, true],
	[11.8, ["mg", Vector2(1250, 300)], Vector2(-90, 30), 1.94, Vector2(-30, 0), 2.17, false],
	# 4 · advanced defences
	[13.0, "heavy_tank", Vector2(110, -10), 2.19, Vector2.ZERO, 2.36, false],
	[13.35, Vector2(1320, 430), Vector2.ZERO, 1.3, Vector2(-60, 10), 1.36, false],
	[14.4, "laser", Vector2(-170, 60), 2.06, Vector2(-30, 0), 2.24, false],
	[15.1, "mk2", Vector2(-190, -70), 2.0, Vector2(-40, 0), 2.17, false],
	[15.9, ["ifv", Vector2(730, 620)], Vector2(60, -20), 2.0, Vector2.ZERO, 2.17, false],
	[16.5, "catcher", Vector2(-150, -70), 2.12, Vector2(-20, 0), 2.3, false],
	[17.5, "heavy_tank", Vector2(80, -30), 2.12, Vector2.ZERO, 2.3, false],
	[18.25, Vector2(1590, 400), Vector2.ZERO, 2.0, Vector2(-30, 0), 2.17, false],
	# 5 · the final assault
	[19.0, Vector2(740, 430), Vector2.ZERO, 1.3, Vector2(90, 0), 1.34, false],
	[19.8, "jet", Vector2(160, 30), 1.88, Vector2.ZERO, 1.99, true],
	[20.4, "rail_bot", Vector2(110, 0), 2.12, Vector2.ZERO, 2.3, true],
	[20.9, "mlrs", Vector2(-190, 0), 1.88, Vector2(-40, 0), 2.02, false],
	[21.55, "jet", Vector2(120, 0), 1.88, Vector2.ZERO, 2.02, true],
	[22.2, "missile_heli", Vector2(90, 0), 1.94, Vector2.ZERO, 2.08, true],
	[22.7, "bomber", Vector2(120, 0), 1.45, Vector2.ZERO, 1.52, true],
	[23.2, Vector2(880, 440), Vector2.ZERO, 1.3, Vector2(50, 0), 1.36, false],
	[23.85, "stealth", Vector2(60, 0), 1.88, Vector2.ZERO, 2.02, true],
	[24.25, Vector2(940, 448), Vector2.ZERO, 1.3, Vector2(30, 0), 1.4, false],
]
## A soft dip to dark across the scene boundaries (seconds).
const DIPS := []
const T_SLOW_MO := [[23.3, 23.85, 0.4]]
const T_CUES := [
	[4.0, "whoosh.ogg", -8.0, 0.9], [8.0, "whoosh.ogg", -6.0, 0.8], [8.05, "tank.ogg", -8.0, 1.0],
	[8.6, "heli.ogg", 2.0, 1.0], [13.0, "whoosh.ogg", -7.0, 1.0], [19.0, "whoosh.ogg", -4.0, 0.7],
	[19.1, "jet_flyby.ogg", -5.0, 1.0], [20.1, "jet_flyby.ogg", -7.0, 1.12], [20.4, "heli.ogg", -2.0, 1.05],
]

## Forced hits count as the defenders' (vehicles check their damage source).
var shooter_group := &"defender"
## Log unit positions and deaths (for timing the edit).
@export var debug_timeline := false

var _units := {}
var _next_deploy := 0
var _next_dip := 0
var _follow_unit: Node2D
var _follow_offset := Vector2.ZERO
## Camera roll in radians: close shots are tilted a little, alternating sides.
var cam_roll := 0.0
var _post: ShaderMaterial
var _haze_layer: CanvasLayer
var _haze: Array[Sprite2D] = []
var _dip: ColorRect
var _line: Label
var _title_layer: CanvasLayer
var _log_second := -1
## Colour grade driven by tweens: x = brightness, y = saturation, z = warm tint.
var grade := Vector3(1.0, 1.0, 0.0)


func _ready() -> void:
	seed(20261111)
	duration = 30.0
	end_card_at = 25.0
	get_tree().node_added.connect(_on_node_added)
	_view = CanvasLayer.new()
	_view.name = "View"
	_view.layer = 1
	add_child(_view)
	var tiles := BG_TILES.instantiate()
	tiles.set("show_blocks", false)
	tiles.set("show_vehicles", false)
	_view.add_child(tiles)
	war_scene = WAR_SCENE.instantiate()
	_view.add_child(war_scene)
	war_scene.stop_all_enemy_spawning()
	war_scene.set("victory_possible", false)
	# The camera here zooms and pans: the battlefield is the whole painted ground, not
	# just the rows on screen at the moment (units would be squeezed into those).
	war_scene.war_ground.set("trim_battlefield_to_screen", false)
	if war_scene.sector:
		war_scene.sector.set("sector_max_damage", 1.0e9)
	for node in get_tree().get_nodes_in_group(&"player") + get_tree().get_nodes_in_group(&"defender"):
		if node != war_scene.sector:
			node.queue_free()
	for bar in war_scene.find_children("*", "ProgressBar", true, false):
		(bar as CanvasItem).modulate.a = 0.0
	_soft_dot = _make_soft_dot()
	_limiter = AudioEffectHardLimiter.new()
	_limiter.ceiling_db = -1.5
	AudioServer.add_bus_effect(0, _limiter)
	var music_bus := AudioServer.get_bus_index(&"Music")
	if music_bus >= 0:
		AudioServer.set_bus_mute(music_bus, true)
	_cues = T_CUES.duplicate()
	_cues.sort_custom(func(a, b): return a[0] < b[0])
	_paint_road_and_base()
	_build_atmosphere()
	_build_post()
	_build_overlay()
	_black.color = Color(0.015, 0.015, 0.01, 1.0)
	_vignette.visible = false  # the grade pass has its own
	for bar in _bars:
		bar.custom_minimum_size.y = BAR_HEIGHT
	_build_trailer_overlay()
	for entry: Array in START_DEFENDERS:
		var defender := _add_defender(entry[0], entry[1])
		defender.process_mode = Node.PROCESS_MODE_DISABLED  # holding fire until the enemy is close
		_base.append(defender)
	_warning.visible = false
	_apply_view()
	await get_tree().process_frame
	_fill_ground(tiles)
	await get_tree().process_frame
	_started = true
	print("[trailer] started at frame %d" % Engine.get_process_frames())


func _add_defender(kind: String, at: Vector2) -> Node2D:
	var defender := (load(T_DEFENDER[kind]) as PackedScene).instantiate() as Node2D
	defender.position = at
	war_scene.war_ground.add_child(defender)
	if not _units.has(kind):
		_units[kind] = []
	_units[kind].append(defender)
	return defender


## Health bars are game UI: the trailer hides them.
func _on_node_added(node: Node) -> void:
	if node is ProgressBar and war_scene and war_scene.is_ancestor_of(node):
		(node as CanvasItem).modulate.a = 0.0


func _process(delta: float) -> void:
	if not _started:
		return
	var real := delta / maxf(Engine.time_scale, 0.01)
	_time += real
	while _next_shot < T_SHOTS.size() and _time >= T_SHOTS[_next_shot][0]:
		_cut(_next_shot)
		_next_shot += 1
	while _next_unit < T_UNITS.size() and _time >= T_UNITS[_next_unit][0]:
		_spawn_unit(T_UNITS[_next_unit])
		_next_unit += 1
	while _next_deploy < DEPLOY.size() and _time >= DEPLOY[_next_deploy][0]:
		var at: Vector2 = DEPLOY[_next_deploy][2]
		if DEPLOY[_next_deploy][1] == "trap":  # right in front of the lead tank
			var lead := _first_alive("heavy_tank")
			at += lead.position if lead else Vector2(760, 448)
		_deploy(DEPLOY[_next_deploy][1], at)
		_next_deploy += 1
	while _next_dip < DIPS.size() and _time >= DIPS[_next_dip] - 0.1:
		_dip_to_dark()
		_next_dip += 1
	while _next_cue < _cues.size() and _time >= _cues[_next_cue][0]:
		var cue: Array = _cues[_next_cue]
		_play_sound(SFX + cue[1], cue[2], cue[3])
		_next_cue += 1
	var scale := 1.0
	for window: Array in T_SLOW_MO:
		if _time >= window[0] and _time < window[1]:
			scale = window[2]
	if _time < end_card_at:
		Engine.time_scale = scale
	_run_beats()
	_follow_target(real)
	_drift_haze(real)
	_shake = move_toward(minf(_shake, 15.0), 0.0, 40.0 * real)
	_apply_view()
	if debug_timeline and int(_time) != _log_second:
		_log_second = int(_time)
		_log_state()
	if _time >= duration and not _finished:
		_finished = true
		Engine.time_scale = 1.0
		finished.emit()
		if quit_at_end:
			get_tree().quit()


func _run_beats() -> void:
	_beat(0.15, func(): create_tween().tween_property(_black, "color:a", 0.0, 1.5).set_trans(Tween.TRANS_SINE))
	_beat(0.5, _start_drill)
	_beat(1.1, _show_line.bind("THE BATTLE BEGINS..."))
	_beat(3.3, _end_drill)
	_beat(3.7, func():
		for defender in _base:
			if is_instance_valid(defender):
				defender.process_mode = Node.PROCESS_MODE_INHERIT)
	_beat(3.45, func(): create_tween().tween_property(_line, "modulate:a", 0.0, 0.4))
	# 2 · first kills
	_beat(7.0, func(): _kill(_first_alive("drone_gun"), 0.8))
	_beat(7.6, func(): _kill(_nearest("drone_gun", Vector2(1400, 200)), 0.8))
	# 3 · the outpost falls
	_beat(12.35, func(): _kill(_nearest("mg", Vector2(1250, 300)), 1.1))
	# 4 · showcase kills
	_beat(13.8, func(): _kill(_first_alive("missile_heli"), 1.2))
	_beat(14.75, func(): _kill(_first_alive("gunship"), 1.2))
	_beat(16.15, func(): _kill(_nearest("ifv", Vector2(730, 620)), 1.3))
	_beat(18.0, func(): _kill(_first_alive("heavy_tank"), 1.5))
	# 5 · the defence answers
	_beat(21.2, func(): _call_strike(_formation_centre() + Vector2(150, 0)))
	_beat(21.95, func(): _kill(_first_alive("jet"), 1.3))
	_beat(22.5, func(): _kill(_first_alive("missile_heli"), 1.2))
	_beat(23.0, func(): _kill(_first_alive("bomber"), 1.4))
	_beat(23.4, func(): _kill(_first_alive("jet"), 1.3))
	_beat(23.7, func(): _kill(_first_alive("heavy_tank"), 1.5))
	_beat(24.08, func(): _kill(_first_alive("stealth"), 1.5))
	_beat(24.32, func(): _kill(_first_alive("heavy_tank"), 1.6))
	_beat(24.45, func(): _kill(_first_alive("rail_bot"), 1.4))
	_beat(24.55, func(): _blast(war_scene.to_global(Vector2(cam_local().x, 448)), 2.6))
	_beat(24.62, func(): create_tween().set_ignore_time_scale().tween_property(_white, "color:a", 1.0, 0.3).set_ease(Tween.EASE_IN))
	_beat(end_card_at, _show_title)
	_beat(29.45, func(): create_tween().tween_property(_black, "color:a", 1.0, 0.5))


func cam_local() -> Vector2:
	return war_scene.to_local(cam_position)


# --- Units ---------------------------------------------------------------------------

func _spawn_unit(entry: Array) -> void:
	var kind: String = entry[1]
	var enemy := (load(T_ENEMY[kind]) as PackedScene).instantiate() as Node2D
	enemy.rotation_degrees = entry[4]
	var air: bool = enemy.get("is_air_unit") == true
	if air:
		enemy.set("loop_across_screen", false)
	if float(entry[5]) > 0.0:
		enemy.set("flying_speed", float(entry[5]))
	if air:
		var parent: Node = war_scene.war_ground.call("_sky_parent_for", load(T_ENEMY[kind]))
		parent.add_child(enemy)
		enemy.global_position = war_scene.to_global(entry[2])
		_aircraft.append(enemy)
		if kind == "gunship" or kind == "missile_heli":
			var size := enemy.scale
			enemy.scale = size * 1.4
			create_tween().tween_property(enemy, "scale", size, 1.8).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	else:
		enemy.position = entry[2]
		war_scene.war_ground.add_child(enemy)
		if enemy.is_in_group(&"vehicle"):
			_attach_dust(enemy)
	if enemy.get("health") is float:
		enemy.set("health", enemy.get("health") * float(entry[3]))
	elif enemy.get("current_health") is float:
		enemy.set("current_health", enemy.get("current_health") * float(entry[3]))
	if not _units.has(kind):
		_units[kind] = []
	_units[kind].append(enemy)
	if debug_timeline and enemy.has_signal("enemy_destroyed"):
		enemy.connect("enemy_destroyed", func(_e): print("[trailer] %.2f  %s destroyed" % [_time, kind]))


func _alive(node: Variant) -> bool:
	return is_instance_valid(node) and not node.is_queued_for_deletion() \
		and (not node.has_method("is_alive") or node.is_alive())


func _first_alive(kind: String) -> Node2D:
	for node in _units.get(kind, []):
		if _alive(node):
			return node
	return null


func _nearest(kind: String, to: Vector2) -> Node2D:
	var best: Node2D = null
	for node in _units.get(kind, []):
		if _alive(node) and (best == null or node.position.distance_to(to) < best.position.distance_to(to)):
			best = node
	return best


## Middle of the ground formation still alive on the left half of the field.
func _formation_centre() -> Vector2:
	var sum := Vector2.ZERO
	var count := 0
	for kind in ["heavy_tank", "rail_bot", "apc", "howitzer"]:
		for node in _units.get(kind, []):
			if _alive(node):
				sum += node.position
				count += 1
	return sum / count if count > 0 else Vector2(600, 448)


func _kill(target: Node2D, size := 1.2) -> void:
	if not _alive(target):
		return
	var at := target.global_position
	target.call("take_damage", 1.0e6, self)
	_blast(at, size)


func _call_strike(at: Vector2) -> void:
	var strike := (load(T_DEFENDER["heavy_strike"]) as PackedScene).instantiate() as Node2D
	strike.position = at
	# its own impact shake moves the camera layer's offset, which would fight the cuts
	strike.set("impact_screen_shake", 0.0)
	get_tree().create_timer(2.6, true, false, false).timeout.connect(func(): _shake = maxf(_shake, 12.0))
	war_scene.war_ground.add_child(strike)
	strike.set("enabled", true)


## The player places a defender: tile highlight, the unit drops in, dust.
func _deploy(kind: String, at: Vector2) -> void:
	var defender := _add_defender(kind, at)
	if kind == "mlrs":
		defender.set("setup_speed_scale", 2.5)
	var size := defender.scale
	defender.scale = size * 1.5
	defender.modulate.a = 0.0
	var drop := create_tween().set_parallel()
	drop.tween_property(defender, "scale", size, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	drop.tween_property(defender, "modulate:a", 1.0, 0.12)
	var mark := Node2D.new()
	war_scene.add_child(mark)
	war_scene.move_child(mark, war_scene.war_ground.get_index())
	mark.global_position = war_scene.to_global(at)
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	mark.material = add
	mark.draw.connect(func():
		mark.draw_rect(Rect2(-40, -40, 80, 80), Color(1.0, 0.62, 0.12, 0.28))
		mark.draw_rect(Rect2(-40, -40, 80, 80), Color(1.0, 0.75, 0.3, 0.95), false, 4.0))
	var glow := create_tween()
	glow.tween_property(mark, "scale", Vector2.ONE * 1.25, 0.5).from(Vector2.ONE * 0.8).set_ease(Tween.EASE_OUT)
	glow.parallel().tween_property(mark, "modulate:a", 0.0, 0.5).set_ease(Tween.EASE_IN)
	glow.tween_callback(mark.queue_free)
	var fx := Node2D.new()
	fx.z_index = 20
	war_scene.add_child(fx)
	fx.global_position = war_scene.to_global(at)
	fx.add_child(_burst(16, 0.8, Vector2(60, 170), Vector2(0, -10), Vector2(14, 30), [
		Color(0.8, 0.74, 0.58, 0.7), Color(0.6, 0.55, 0.42, 0.0)], 0.95, 0.5))
	get_tree().create_timer(1.5).timeout.connect(fx.queue_free)
	_play_sound("res://audio/impacts/heavy_impact_%d.wav" % randi_range(1, 2), -9.0, randf_range(1.0, 1.2))
	_shake = maxf(_shake, 2.5)


## Dust kicked up behind a moving vehicle.
func _attach_dust(vehicle: Node2D) -> void:
	var dust := CPUParticles2D.new()
	dust.texture = _soft_dot
	dust.amount = 14
	dust.lifetime = 1.3
	dust.local_coords = false
	dust.position = Vector2(0, 46)
	dust.show_behind_parent = true
	dust.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	dust.emission_rect_extents = Vector2(26, 6)
	dust.direction = Vector2(0, 1)
	dust.spread = 35.0
	dust.initial_velocity_min = 8.0
	dust.initial_velocity_max = 30.0
	dust.gravity = Vector2(6, -8)
	dust.scale_amount_min = 0.14
	dust.scale_amount_max = 0.34
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.62, 0.54, 0.38, 0.0))
	ramp.add_point(0.2, Color(0.62, 0.54, 0.38, 0.3))
	ramp.set_color(1, Color(0.58, 0.52, 0.4, 0.0))
	dust.color_ramp = ramp
	vehicle.add_child(dust)


# --- Layered explosion -----------------------------------------------------------------

## The teaser's blast (flash, fireball, sparks, debris, smoke, ring, scorch, boom) plus
## flying chunks, late secondary pops and a fire that keeps burning under a smoke column.
func _blast(at: Vector2, size := 1.0) -> void:
	_big_explosion(at, size)
	var fx := Node2D.new()
	fx.z_index = 44
	war_scene.add_child(fx)
	fx.global_position = at
	# chunks thrown out, slowing down
	var chunks := _burst(int(10 * size) + 6, 1.3, Vector2(220, 520) * minf(size, 1.6), Vector2.ZERO, Vector2(5, 11), [
		Color(0.16, 0.13, 0.1, 1), Color(0.2, 0.16, 0.12, 0.9), Color(0.2, 0.16, 0.12, 0.0)], 1.0, 2.2)
	fx.add_child(chunks)
	# burning wreck: flames and a smoke column leaning with the wind
	var fire := _burst(int(14 * size) + 8, 0.7, Vector2(10, 46), Vector2(18, -70), Vector2(12, 26) * minf(size, 1.5), [
		Color(1, 0.9, 0.5, 0.0), Color(1, 0.62, 0.14, 0.9), Color(0.9, 0.25, 0.05, 0.6), Color(0.2, 0.15, 0.12, 0.0)], 0.0, 0.0, true)
	fire.one_shot = false
	fire.spread = 60.0
	fire.direction = Vector2.UP
	fx.add_child(fire)
	var smoke := _burst(int(16 * size) + 8, 3.2, Vector2(14, 40), Vector2(34, -46), Vector2(26, 60) * minf(size, 1.6), [
		Color(0.2, 0.19, 0.18, 0.0), Color(0.22, 0.2, 0.19, 0.5), Color(0.36, 0.34, 0.32, 0.0)], 0.0, 0.0)
	smoke.one_shot = false
	smoke.spread = 40.0
	smoke.direction = Vector2.UP
	smoke.show_behind_parent = true
	fx.add_child(smoke)
	for i in 2:
		get_tree().create_timer(0.14 + 0.16 * i, true, false, false).timeout.connect(func():
			if not is_instance_valid(fx):
				return
			var pop := _burst(12, 0.6, Vector2(40, 150), Vector2.ZERO, Vector2(12, 26) * size, [
				Color(1, 1, 0.85, 1), Color(1, 0.65, 0.15, 0.9), Color(0.25, 0.18, 0.14, 0.0)], 0.95, 0.0, true)
			pop.position = Vector2(randf_range(-34, 34), randf_range(-26, 26)) * size
			fx.add_child(pop))
	# the fire dies down, the smoke thins out
	var die := create_tween()
	die.tween_interval(5.0)
	die.tween_callback(func():
		fire.emitting = false
		smoke.emitting = false)
	die.tween_interval(3.5)
	die.tween_callback(fx.queue_free)


# --- Camera, depth, grade ---------------------------------------------------------------

func _cut(index: int) -> void:
	var shot: Array = T_SHOTS[index]
	var end_time: float = T_SHOTS[index + 1][0] if index + 1 < T_SHOTS.size() else end_card_at
	var target := _anchor_unit(shot[1])
	var at: Vector2 = cam_local()
	if shot[1] is Vector2:
		at = shot[1]
	elif target:
		at = war_scene.to_local(target.global_position)
	at += shot[2]
	_follow_unit = target if shot[6] else null
	var tilt := 0.0 if shot[3] < 1.5 else deg_to_rad(3.5) * (1.0 if index % 2 == 0 else -1.0)
	cam_roll = tilt
	create_tween().set_ignore_time_scale().tween_property(self, "cam_roll", tilt * 0.45, end_time - shot[0])
	_follow_offset = shot[2]
	_frame(war_scene.to_global(at), shot[3], war_scene.to_global(at + shot[4]), shot[5], end_time - shot[0])
	if _follow_unit:  # the tracking moves the camera: only the zoom is tweened
		_shot_tween.kill()
		_shot_tween = create_tween().set_ignore_time_scale().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		_shot_tween.tween_property(self, "cam_zoom", shot[5], end_time - shot[0])


func _anchor_unit(anchor: Variant) -> Node2D:
	if anchor is String:
		return _first_alive(anchor)
	if anchor is Array:
		return _nearest(anchor[0], anchor[1])
	return null


## A tracking shot: the camera eases after the unit it follows (leading it a little).
func _follow_target(real: float) -> void:
	if _follow_unit == null or not is_instance_valid(_follow_unit):
		return
	var lead: Vector2 = _follow_unit.global_position + _follow_offset
	cam_position = cam_position.lerp(lead, 1.0 - exp(-5.0 * real))


func _apply_view() -> void:
	var screen := get_viewport().get_visible_rect().size
	# keep every shot inside the battlefield (between the letterbox bars)
	var half := Vector2(screen.x, screen.y - BAR_HEIGHT * 2.0) * 0.5 / cam_zoom
	var origin := war_scene.to_global(FIELD.position)
	var end := war_scene.to_global(FIELD.end)
	var centre := Vector2(
		clampf(cam_position.x, origin.x + half.x, maxf(end.x - half.x, origin.x + half.x)),
		clampf(cam_position.y, origin.y + half.y, maxf(end.y - half.y, origin.y + half.y)))
	var jolt := Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * _shake
	var lens := Transform2D(cam_roll, Vector2.ONE * cam_zoom, 0.0, Vector2.ZERO)
	_view.transform = Transform2D(cam_roll, Vector2.ONE * cam_zoom, 0.0, screen * 0.5 - lens.basis_xform(centre) + jolt)
	# the haze hangs above the field, nearer the camera: it slides faster and looks bigger
	if _haze_layer:
		var near := cam_zoom * 1.25
		_haze_layer.transform = Transform2D(0.0, Vector2.ONE * near, 0.0, screen * 0.5 - centre * near * 1.45 + jolt * 1.4)
	if _post:
		_post.set_shader_parameter("grade", grade)


## Depth and grade in one pass over everything below it: a slight ground-plane tilt
## (the far side of the field recedes), haze towards the far side, gentle contrast,
## warm highlights, vignette.
func _build_post() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 30
	add_child(layer)
	var shader := Shader.new()
	shader.code = """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform float tilt = 0.085;
uniform float squeeze = 0.07;
uniform vec3 grade = vec3(1.0, 1.0, 0.0);
void fragment() {
	vec2 uv = SCREEN_UV;
	float v = uv.y;
	// perspective: the far (top) rows show more ground, the near rows are magnified
	uv.x = 0.5 + (uv.x - 0.5) * mix(1.0, 1.0 - tilt, v);
	uv.y = v + squeeze * v * (1.0 - v);
	vec3 c = texture(screen_tex, uv).rgb;
	// aerial haze on the far side
	float far = pow(1.0 - v, 1.6);
	c = mix(c, vec3(0.78, 0.8, 0.74), far * 0.2);
	// contrast and saturation
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(l), c, 1.1 * grade.y);
	c = mix(c, c * c * (3.0 - 2.0 * c), 0.28);
	// warm highlights, cool shadows
	c += vec3(0.035, 0.012, -0.03) * smoothstep(0.35, 0.95, l);
	c += vec3(-0.012, 0.0, 0.02) * (1.0 - smoothstep(0.0, 0.4, l));
	c = mix(c, c * vec3(1.25, 0.82, 0.5), grade.z);
	c *= grade.x;
	// vignette
	float d = length((SCREEN_UV - vec2(0.5)) * vec2(1.0, 0.85)) * 1.4142;
	c *= 1.0 - 0.42 * smoothstep(0.55, 1.25, d);
	COLOR = vec4(c, 1.0);
}
"""
	_post = ShaderMaterial.new()
	_post.shader = shader
	var rect := _full_rect(Color.WHITE)
	rect.material = _post
	layer.add_child(rect)


## Drifting cloud shadows on the ground and a haze layer between the field and the
## camera (parallax: it moves faster than the ground when the camera travels).
func _build_atmosphere() -> void:
	var shadows := Node2D.new()
	shadows.name = "CloudShadows"
	shadows.z_index = 30
	war_scene.add_child(shadows)
	for i in 7:
		var cloud := Sprite2D.new()
		cloud.texture = _soft_dot
		cloud.modulate = Color(0.0, 0.02, 0.04, randf_range(0.14, 0.22))
		cloud.scale = Vector2(randf_range(9.0, 15.0), randf_range(6.0, 9.0))
		cloud.position = Vector2(randf_range(-300, 2200), randf_range(-100, 950))
		cloud.rotation = randf_range(-0.3, 0.3)
		cloud.set_meta("speed", randf_range(14.0, 24.0))
		shadows.add_child(cloud)
		_haze.append(cloud)
	_haze_layer = CanvasLayer.new()
	_haze_layer.layer = 5
	add_child(_haze_layer)
	for i in 12:
		var wisp := Sprite2D.new()
		wisp.texture = _soft_dot
		wisp.modulate = Color(0.93, 0.92, 0.86, randf_range(0.05, 0.1))
		wisp.scale = Vector2(randf_range(8.0, 16.0), randf_range(3.5, 6.5))
		wisp.position = Vector2(randf_range(-400, 2400), randf_range(-200, 1100))
		wisp.set_meta("speed", randf_range(28.0, 52.0))
		_haze_layer.add_child(wisp)
		_haze.append(wisp)
	# dust motes in the air, close to the camera
	var motes := CPUParticles2D.new()
	motes.texture = _soft_dot
	motes.amount = 70
	motes.lifetime = 7.0
	motes.preprocess = 7.0
	motes.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	motes.emission_rect_extents = Vector2(1500, 700)
	motes.position = Vector2(960, 420)
	motes.direction = Vector2(1, -0.15)
	motes.spread = 20.0
	motes.gravity = Vector2.ZERO
	motes.initial_velocity_min = 25.0
	motes.initial_velocity_max = 70.0
	motes.scale_amount_min = 0.05
	motes.scale_amount_max = 0.13
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 0.96, 0.82, 0.0))
	ramp.add_point(0.3, Color(1, 0.96, 0.82, 0.4))
	ramp.set_color(1, Color(1, 0.96, 0.82, 0.0))
	motes.color_ramp = ramp
	_haze_layer.add_child(motes)


func _drift_haze(real: float) -> void:
	for item in _haze:
		item.position.x += float(item.get_meta("speed")) * real * Engine.time_scale
		if item.position.x > 2500.0:
			item.position.x = -500.0


func _dip_to_dark() -> void:
	var dip := create_tween().set_ignore_time_scale()
	dip.tween_property(_dip, "color:a", 0.9, 0.1)
	dip.tween_property(_dip, "color:a", 0.0, 0.22)


# --- Text and title -----------------------------------------------------------------

func _build_trailer_overlay() -> void:
	var layer := _bars[0].get_parent()
	_dip = _full_rect(Color(0.01, 0.01, 0.008, 0.0))
	layer.add_child(_dip)
	layer.move_child(_dip, _bars[0].get_index())
	_line = _overlay_label("", 40, CREAM, 16, OUTLINE)
	_line.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_line.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_line.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_line.offset_bottom = -150.0
	_line.add_theme_constant_override("shadow_offset_x", 3)
	_line.add_theme_constant_override("shadow_offset_y", 4)
	_line.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	_line.modulate.a = 0.0
	layer.add_child(_line)


func _show_line(text: String) -> void:
	_line.text = text
	_line.visible_ratio = 0.0
	_line.modulate.a = 1.0
	create_tween().tween_property(_line, "visible_ratio", 1.0, 0.9)


## The flash clears on the battlefield after the fight, dark and burning; the title
## stamps down over it, then COMING SOON and STAY TUNED.
func _show_title() -> void:
	Engine.time_scale = 1.0
	_follow_unit = null
	if _shot_tween:
		_shot_tween.kill()
	# the fight is over: silence it and hold the field
	for player in war_scene.find_children("*", "AudioStreamPlayer2D", true, false) + war_scene.find_children("*", "AudioStreamPlayer", true, false):
		player.set("volume_db", -80.0)
	var viewport_players := get_viewport().find_children("*", "AudioStreamPlayer2D", true, false)
	for player in viewport_players:
		player.set("volume_db", -80.0)
	war_scene.process_mode = Node.PROCESS_MODE_DISABLED
	grade = Vector3(0.34, 0.55, 0.35)
	cam_roll = 0.0
	cam_zoom = 1.3
	cam_position = war_scene.to_global(Vector2(960, 440))
	create_tween().tween_property(self, "cam_zoom", 1.42, 5.2).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_shake = 0.0
	var screen := get_viewport().get_visible_rect().size
	_title_layer = CanvasLayer.new()
	_title_layer.layer = 39  # under the white flash and the bars
	add_child(_title_layer)
	_title_layer.add_child(_radial(Color(0, 0, 0, 0.75), 0.25))
	var fx := Node2D.new()
	_title_layer.add_child(fx)
	# fires still burning along the field, smoke rolling over it
	for x in [0.07, 0.19, 0.33, 0.47, 0.6, 0.74, 0.86, 0.95]:
		var fire := _burst(26, 0.9, Vector2(14, 60), Vector2(26, -90), Vector2(9, 22), [
			Color(1, 0.85, 0.4, 0.0), Color(1, 0.55, 0.12, 0.5), Color(0.8, 0.2, 0.05, 0.3), Color(0.1, 0.08, 0.06, 0.0)], 0.0, 0.0, true)
		fire.one_shot = false
		fire.preprocess = 1.0
		fire.direction = Vector2.UP
		fire.spread = 35.0
		fire.position = Vector2(screen.x * x, screen.y * randf_range(0.62, 0.9))
		fx.add_child(fire)
	var smoke := _burst(26, 5.0, Vector2(20, 60), Vector2(26, -14), Vector2(220, 420), [
		Color(0.12, 0.12, 0.1, 0.0), Color(0.16, 0.15, 0.13, 0.42), Color(0.2, 0.19, 0.17, 0.0)], 0.0, 0.0)
	smoke.one_shot = false
	smoke.preprocess = 4.0
	smoke.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	smoke.emission_rect_extents = Vector2(screen.x * 0.6, 120)
	smoke.position = Vector2(screen.x * 0.45, screen.y * 0.8)
	smoke.direction = Vector2(1, -0.4)
	smoke.spread = 30.0
	fx.add_child(smoke)
	var title := Control.new()
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.set_anchors_preset(Control.PRESET_FULL_RECT)
	_title_layer.add_child(title)
	var war := _title_word("WAR", CREAM)
	var field := _title_word("FIELD", ORANGE)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 46)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_anchors_preset(Control.PRESET_CENTER)
	row.grow_horizontal = Control.GROW_DIRECTION_BOTH
	row.grow_vertical = Control.GROW_DIRECTION_BOTH
	row.offset_top = -330.0
	row.offset_bottom = -70.0
	row.add_child(war)
	row.add_child(field)
	title.add_child(row)
	var subtitle := _overlay_label("SECTOR DEFENSE", 66, CREAM, 30, OUTLINE)
	subtitle.set_anchors_preset(Control.PRESET_CENTER)
	subtitle.grow_horizontal = Control.GROW_DIRECTION_BOTH
	subtitle.grow_vertical = Control.GROW_DIRECTION_BOTH
	subtitle.offset_top = -40.0
	subtitle.offset_bottom = 40.0
	subtitle.visible_ratio = 0.0
	title.add_child(subtitle)
	var rule := ColorRect.new()
	rule.color = ORANGE
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule.set_anchors_preset(Control.PRESET_CENTER)
	rule.offset_left = -360.0
	rule.offset_right = 360.0
	rule.offset_top = 78.0
	rule.offset_bottom = 82.0
	rule.pivot_offset = Vector2(360, 2)
	rule.scale.x = 0.0
	title.add_child(rule)
	var coming := _end_label("COMING SOON", 92, ORANGE, 10, "ComingSoon")
	coming.add_theme_constant_override("shadow_outline_size", 22)
	coming.add_theme_constant_override("shadow_offset_x", 0)
	coming.add_theme_constant_override("shadow_offset_y", 0)
	coming.add_theme_color_override("font_shadow_color", Color(1.0, 0.55, 0.1, 0.45))
	var tuned := _end_label("STAY TUNED", 34, CREAM, 20, "StayTuned")
	for pair: Array in [[coming, 150.0, 270.0], [tuned, 286.0, 336.0]]:
		var label: Label = pair[0]
		label.set_anchors_preset(Control.PRESET_CENTER)
		label.grow_horizontal = Control.GROW_DIRECTION_BOTH
		label.grow_vertical = Control.GROW_DIRECTION_BOTH
		label.offset_top = pair[1]
		label.offset_bottom = pair[2]
		label.modulate.a = 0.0
		title.add_child(label)
	var embers := _burst(46, 3.0, Vector2(30, 100), Vector2(10, -40), Vector2(3, 7), [
		Color(1, 0.8, 0.3, 0.0), Color(1, 0.6, 0.15, 0.95), Color(1, 0.35, 0.05, 0.0)], 0.0, 0.0, true)
	embers.one_shot = false
	embers.preprocess = 2.0
	embers.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	embers.emission_rect_extents = Vector2(screen.x * 0.5, 20)
	embers.position = Vector2(screen.x * 0.5, screen.y + 10)
	embers.direction = Vector2.UP
	embers.spread = 20.0
	_title_layer.add_child(embers)
	for word in [war, field]:
		word.modulate.a = 0.0
	await get_tree().process_frame
	for word in [war, field]:
		word.pivot_offset = word.size * 0.5
		word.scale = Vector2.ONE * 3.2
	title.pivot_offset = screen * 0.5
	create_tween().tween_property(_white, "color:a", 0.0, 0.6).set_ease(Tween.EASE_OUT)
	var card := create_tween()
	card.tween_interval(0.07)
	# WAR, then FIELD, stamp down
	card.tween_property(war, "modulate:a", 1.0, 0.06)
	card.parallel().tween_property(war, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	card.tween_callback(func():
		_play_sound(SFX + "hit.ogg", -3.0, 0.9)
		_title_impact(_title_layer, war, 0.7)
		_jolt_control(title, 10.0))
	card.tween_interval(0.07)
	card.tween_property(field, "modulate:a", 1.0, 0.06)
	card.parallel().tween_property(field, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	card.tween_callback(func():
		_play_sound(SFX + "sub_boom.ogg", -3.0, 0.9)
		_play_sound(SFX + "hit.ogg", -5.0, 0.75)
		_title_impact(_title_layer, field, 1.0)
		_jolt_control(title, 16.0))
	card.tween_interval(0.15)
	card.tween_property(subtitle, "visible_ratio", 1.0, 0.45)
	card.parallel().tween_property(rule, "scale:x", 1.0, 0.5).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	card.tween_interval(0.38)
	card.tween_callback(func(): _play_sound("res://audio/impacts/heavy_impact_2.wav", -8.0, 0.8))
	card.tween_property(coming, "modulate:a", 1.0, 0.3)
	card.parallel().tween_property(coming, "scale", Vector2.ONE, 0.3).from(Vector2.ONE * 1.25).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	card.tween_interval(0.15)
	card.tween_property(tuned, "modulate:a", 1.0, 0.35)
	card.tween_callback(func():
		var glow := create_tween().set_loops()
		glow.tween_property(coming, "self_modulate", Color(1.2, 1.1, 0.95), 0.6)
		glow.tween_property(coming, "self_modulate", Color.WHITE, 0.6))
	await get_tree().process_frame
	coming.pivot_offset = coming.size * 0.5


# --- Timing log ---------------------------------------------------------------------

func _log_state() -> void:
	var parts: PackedStringArray = []
	for kind in _units:
		for node in _units[kind]:
			if _alive(node):
				var at: Vector2 = war_scene.to_local(node.global_position)
				parts.append("%s(%d,%d)" % [kind, at.x, at.y])
	print("[trailer] t=%d  %s" % [_log_second, " ".join(parts)])
