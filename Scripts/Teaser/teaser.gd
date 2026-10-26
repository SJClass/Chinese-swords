extends Node2D
## Cinematic "WAR FIELD" teaser (scenes/Teaser/Teaser.tscn), played on the real
## battlefield with every defender and enemy type, recorded with Movie Maker:
##   Godot --path . --write-movie Promo/WarField_Teaser.avi --fixed-fps 30 \
##         --resolution 1920x1080 res://scenes/Teaser/Teaser.tscn
## The opening splash (Splash.tscn) plays it too, without the "COMING SOON" lines.
##
##   (first)    title intro, ~3.4 s, not skippable in the splash: WAR / FIELD stamp down,
##              SECTOR DEFENSE reveals, embers and smoke, then the title punches
##              through to the opening screen; the timeline below starts after it
##   0.0–3.2    olive screen, rumble, "SECTOR 7 · 05:00 HRS" → the base wakes: siren, WARNING
##   3.2–4.6    roll-call: quick cuts on SAM, Scud, Laser Gun, Railgun, Drone Catcher (named)
##   4.6–6.4    the armored column rolls along the road (heavy tank, Rail Bot Gun, APC,
##              rocket truck, IFV), soldier files beside it; a ballistic missile
##              launcher drives up beside the road
##   6.4–8.0    it runs into the minefield and a tank trap
##   8.0–9.6    attack helicopters strike the base
##   9.6–10.9   drone swarm; the Drone Catcher nets one; a cargo plane comes in
##   10.9–12.9  fighter jet, then the bomber's carpet-bombing in slow motion; the cargo
##              plane's paratroopers drift down, the ballistic missile arcs at the SAM,
##              and a heavy missile strike is called in on the column
##   12.9–14.0  the defence fights back: the strike lands, aircraft and the heavy tank go
##              down; riser, flash
##   14.0–17.6  end card
## Times are real seconds (the slow-motion stretch slows the battle, not the edit).
## Audio: the score (audio/teaser/warfield_teaser_score.ogg) is started so its hit lands
## on the end card; before it, effects in audio/teaser/ and the units' own battle
## sounds. heli.ogg, march.ogg and march_crowd.ogg are excerpts of real recordings from
## Pixabay (Pixabay Content License): "Helicopter Flying Over" (TheFealdoProject),
## "marching-loop" (freesound_community), "Army Marching Steps Ambience Noise"
## (Alex_Jauk); the other effects are generated.
## The battlefield's waves are stopped and it can never record a level completion
## (victory_possible = false): GameLevels.json is untouched.

## The sequence reached its end (`duration`). The opening splash plays this teaser and
## moves on to the landing page on it.
signal finished
## The opening title (WAR FIELD / SECTOR DEFENSE) has played out and the teaser proper
## starts. The splash allows skipping only from here.
signal intro_finished

const WAR_SCENE := preload("res://scenes/WarScene.tscn")
const BG_TILES := preload("res://scenes/UI/CommonBGTiles.tscn")
## The end card is the landing page itself (same background, same title), so the
## opening splash can hand over to it without a visible change.
const LANDING := preload("res://scenes/LandingPage.tscn")
const TITLE_FONT := preload("res://Fonts/BlackOpsOne-Regular.ttf")
const SFX := "res://audio/teaser/"
const SCORE := "res://audio/teaser/warfield_teaser_score.ogg"
## Where the score's big hit is, in its own timeline (it is started so this lands on
## the end card).
const SCORE_HIT := 8.5

const OPENING_BG := Color("293116")
const CAPTION_COLOR := Color("e89a09")
const ORANGE := Color(1.0, 0.58, 0.16)
const CREAM := Color(0.96, 0.93, 0.84)
const OUTLINE := Color(0.05, 0.05, 0.03)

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
	"rail_bot": "res://scenes/Enemy/RailBotGun/RailBotGun.tscn",
	"apc": "res://scenes/Enemy/ArmoredPersonnelCarrier/ArmoredPersonnelCarrier.tscn",
	"rocket_truck": "res://scenes/Enemy/RocketLaunchTruck/RocketLaunchTruck.tscn",
	"ballistic": "res://scenes/Enemy/Ballistic missiles/BallisticMissiles.tscn",
	"airdrop": "res://scenes/Enemy/AirDropFlight/AirDropFlight.tscn",
}
const DEFENDER := {
	"mg": "res://scenes/Defenders/Tower/MG/MG.tscn",
	"sentry": "res://scenes/Defenders/Tower/ShortGun/SGun.tscn",
	"rocket": "res://scenes/Defenders/Tower/Rocket Launcher/RocketLauncher.tscn",
	"laser": "res://scenes/Defenders/Tower/LaserGun/LaserGun.tscn",
	"flak": "res://scenes/Defenders/Tower/AntiAirCraftGun/AntiAirCraftGun.tscn",
	"scud": "res://scenes/Defenders/Tower/AntiAirCraftMissile/AntiAirCraftMissile.tscn",
	"sam": "res://scenes/Defenders/Tower/AntiAirDefenceSystem/AntiAirDefenceSystem.tscn",
	"catcher": "res://scenes/Defenders/Tower/DroneCatcher/DronCatcher.tscn",
	"mine": "res://scenes/Defenders/MineAndTrap/Mine/Mine.tscn",
	"trap": "res://scenes/Defenders/MineAndTrap/Tank Trap/TankTrap.tscn",
	"railgun": "res://scenes/Defenders/Tower/Electromagnetic railgun/ElectromagneticRailgun.tscn",
	"heavy_strike": "res://scenes/Defenders/GroundMissile/GroundMissileHeavy.tscn",
}

## The road the column drives along (battlefield-local, centre line and width).
const ROAD_Y := 448.0
const ROAD_WIDTH := 92.0
## The defended base: a strip on the right of the field.
const BASE_X := 1560.0
## Spread out like a real position: heavy systems deep in the base, an MG, the Sentry
## Gun and the Scud forward as outposts, staggered above and below the road with wide
## gaps (the PRACTICE table refers to these by index).
const DEFENDERS := [
	["sam", Vector2(1770, 110)], ["scud", Vector2(1490, 170)], ["mg", Vector2(1310, 300)],
	["rocket", Vector2(1730, 330)], ["laser", Vector2(1610, 448)], ["sentry", Vector2(1370, 620)],
	["flak", Vector2(1760, 610)], ["mg", Vector2(1530, 770)], ["catcher", Vector2(1810, 830)],
	["railgun", Vector2(1610, 230)],
]
## Roll-call cuts: (start s, defender type, zoom).
const ROLL_CALL := [[3.2, "sam", 1.9], [3.48, "scud", 1.9], [3.76, "laser", 1.9], [4.04, "railgun", 1.9], [4.32, "catcher", 1.9]]
## The base gets ready (while the siren winds down and through the roll-call): every
## turret sweeps through practice aims; these practice shots are fired on cue so each
## roll-call close-up has action in it. (seconds, defender index in DEFENDERS, burst size)
const DRILL_START := 2.4
const DRILL_END := 4.6
const PRACTICE := [
	[2.6, 5, 3], [2.95, 2, 4], [3.3, 2, 4], [3.62, 2, 3], [3.98, 4, 1], [4.06, 5, 4],
	[4.3, 7, 4], [4.45, 6, 3],
]
## Units, by time: (seconds, type, battlefield-local position, starting health share).
const UNITS := [
	# the armored column on the road, soldier files beside it
	[4.3, "heavy_tank", Vector2(640, ROAD_Y), 1.0], [4.3, "rail_bot", Vector2(510, ROAD_Y), 1.0],
	[4.3, "apc", Vector2(390, ROAD_Y), 1.0], [4.3, "rocket_truck", Vector2(270, ROAD_Y), 1.0],
	[4.3, "ifv", Vector2(150, ROAD_Y), 1.0],
	# a ballistic missile launcher off the road (it fires once BALLISTIC_FIRE_AT arms it)
	[4.3, "ballistic", Vector2(700, 270), 1.0],
	[4.3, "soldier", Vector2(700, ROAD_Y - 88), 1.0], [4.3, "soldier", Vector2(630, ROAD_Y - 88), 1.0],
	[4.3, "rocket_soldier", Vector2(560, ROAD_Y - 88), 1.0], [4.3, "soldier", Vector2(490, ROAD_Y - 88), 1.0],
	[4.3, "soldier", Vector2(420, ROAD_Y - 88), 1.0], [4.3, "rocket_soldier", Vector2(350, ROAD_Y - 88), 1.0],
	[4.3, "soldier", Vector2(280, ROAD_Y - 88), 1.0], [4.3, "soldier", Vector2(210, ROAD_Y - 88), 1.0],
	[4.3, "soldier", Vector2(700, ROAD_Y + 88), 1.0], [4.3, "rocket_soldier", Vector2(630, ROAD_Y + 88), 1.0],
	[4.3, "soldier", Vector2(560, ROAD_Y + 88), 1.0], [4.3, "soldier", Vector2(490, ROAD_Y + 88), 1.0],
	[4.3, "soldier", Vector2(420, ROAD_Y + 88), 1.0], [4.3, "rocket_soldier", Vector2(350, ROAD_Y + 88), 1.0],
	[4.3, "soldier", Vector2(280, ROAD_Y + 88), 1.0], [4.3, "soldier", Vector2(210, ROAD_Y + 88), 1.0],
	# helicopters strike the base
	# (they take off behind the battle, off-screen, and fly in descending)
	[6.9, "gunship", Vector2(250, 300), 0.45], [7.0, "missile_heli", Vector2(190, 610), 0.6],
	# drone swarm
	[9.2, "drone_gun", Vector2(1500, 680), 1.0], [9.3, "drone_rockets", Vector2(1420, 540), 1.0],
	[9.4, "drone_gun", Vector2(1560, 790), 1.0], [9.5, "drone_gun", Vector2(1380, 740), 1.0],
	[9.5, "drone_rockets", Vector2(1470, 860), 1.0],
	# a cargo plane drops paratroopers (out of shot until the wide jet shot)
	[10.4, "airdrop", Vector2(430, 720), 1.0],
	# jets
	[10.85, "jet", Vector2(520, 250), 0.5], [11.0, "bomber", Vector2(760, ROAD_Y - 10), 0.5],
]
## Shots: (start s, camera centre (battlefield-local), zoom, centre at shot end, zoom at shot end).
## The roll-call cuts (ROLL_CALL) are inserted between 3.2 and 4.6.
const SHOTS := [
	[0.0, Vector2(1180, 448), 1.0, Vector2(1240, 448), 1.15],
	[4.6, Vector2(560, ROAD_Y), 1.9, Vector2(650, ROAD_Y), 2.0],
	[6.4, Vector2(860, ROAD_Y), 1.7, Vector2(900, ROAD_Y), 1.8],
	[8.0, Vector2(1000, 470), 1.45, Vector2(1140, 460), 1.5],
	[9.6, Vector2(1560, 690), 1.55, Vector2(1600, 670), 1.65],
	[10.9, Vector2(1120, 440), 1.2, Vector2(1180, 448), 1.28],
	[12.9, Vector2(1150, 448), 1.05, Vector2(1190, 448), 1.12],
]
## Bomb chain along the road ahead of the column: (seconds, battlefield-local x).
const BOMBS := [[11.35, 980.0], [11.5, 1070.0], [11.65, 1160.0], [11.8, 1250.0], [11.95, 1340.0], [12.1, 1430.0], [12.25, 1500.0]]
## The ballistic missile launcher gets its long range (until then it just drives): it
## deploys, fires at the SAM and the missile lands during the slow-motion bombing.
const BALLISTIC_FIRE_AT := 8.9
## The heavy missile strike is called in on the column (three missiles from behind
## the base, landing as the defence fights back).
const STRIKE_AT := 10.6
## Slow motion: (start s, end s, time scale).
const SLOW_MO := [[11.45, 12.15, 0.35]]
## Generated sound cues: (seconds, file in audio/teaser/, volume dB, pitch).
## (The caption's typewriter clicks are played per letter by _type_caption.)
const CUES := [
	# opening: background rumble, typewriter (below), carriage bell, air-raid siren
	[0.0, "rumble.ogg", -4.0, 1.0], [0.35, "hit.ogg", -6.0, 1.0], [1.08, "type_bell.ogg", -10.0, 1.0],
	[1.35, "siren.ogg", -6.0, 1.0],
	# roll-call: whooshes + hurried military preparation underneath, and the troops
	# start marching (real recordings: clear boots in step + the squad around them),
	# carrying on under the column shot
	[3.15, "prep.ogg", 8.0, 1.0],
	[3.15, "march.ogg", 3.0, 1.0], [3.15, "march_crowd.ogg", -1.0, 1.0],
	[3.2, "whoosh.ogg", -9.0, 1.1], [3.48, "whoosh.ogg", -9.0, 0.95], [3.76, "whoosh.ogg", -9.0, 1.2],
	[4.04, "whoosh.ogg", -9.0, 1.05], [4.32, "whoosh.ogg", -9.0, 1.0],
	# the column: soldiers marching and tanks travelling
	[4.6, "whoosh.ogg", -2.0, 0.8], [4.55, "tank.ogg", -6.0, 1.0],
	[6.4, "whoosh.ogg", -6.0, 0.9],
	# helicopters: a real fly-over recording, swelling as they come in, peaking overhead
	[8.0, "whoosh.ogg", -8.0, 1.0], [7.0, "heli.ogg", 6.0, 1.0],
	[9.6, "whoosh.ogg", -6.0, 1.1],
	# jets: supersonic fly-by
	[10.85, "whoosh.ogg", -1.0, 0.7], [10.95, "jet_flyby.ogg", -5.0, 1.0],
	[12.5, "riser.ogg", -5.0, 1.0],
]

@export_range(4.0, 40.0, 0.5, "suffix:s") var duration := 17.6
@export_range(1.0, 40.0, 0.1, "suffix:s") var end_card_at := 14.0
## Quit when the sequence ends (for Movie Maker recordings).
@export var quit_at_end := true
## End card lines for the promo video. The opening splash turns them off (it is an
## intro, not an announcement): its card ends on WAR FIELD / SECTOR DEFENSE.
@export var show_coming_soon := true
@export_range(-30.0, 6.0, 0.5, "suffix:dB") var score_volume_db := -2.0

var war_scene: Node2D
var _time := 0.0
var _started := false
## True once the title intro is over (the timeline then runs from 0).
var intro_done := false
var _next_unit := 0
var _next_shot := 0
var _next_roll := 0
var _next_shake_bomb := 0
var _next_cue := 0
## CUES in time order (the table is grouped by sequence, not sorted).
var _cues: Array = []
## The "camera": the battlefield lives on its own canvas layer, moved and scaled like
## a camera. (A Camera2D would change the viewport's canvas transform, and units read
## that to find the battlefield's on-screen rows and the sky's edges: zoomed shots
## would squeeze them.)
var _view: CanvasLayer
var cam_position := Vector2(960, 448)
var cam_zoom := 1.0
var _shake := 0.0
var _shot_tween: Tween
var _beats := {}
var _aircraft: Array[Node2D] = []
var _defenders := {}
## Every placed base defender, in DEFENDERS order.
var _base: Array[Node2D] = []
var _next_practice := 0
var _drill_tweens: Array[Tween] = []
var _black: ColorRect
var _white: ColorRect
var _alarm: ColorRect
var _warning: Label
var _caption: Label
var _name_tag: Label
var _bars: Array[ColorRect] = []
var _vignette: Control
## The landing page shown as the end card (created when it is shown).
var landing: Node
var _finished := false
var _soft_dot: Texture2D
## Master-bus limiter while the teaser plays (explosions, score and battle sounds stack
## up); removed again when it ends.
var _limiter: AudioEffectHardLimiter
## The ballistic missile launcher (armed at BALLISTIC_FIRE_AT).
var _ballistic: Node2D


func _ready() -> void:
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
	for node in get_tree().get_nodes_in_group(&"player") + get_tree().get_nodes_in_group(&"defender"):
		node.queue_free()  # the battlefield's own sample units: the teaser stages its own
	_soft_dot = _make_soft_dot()
	_limiter = AudioEffectHardLimiter.new()
	_limiter.ceiling_db = -1.0
	_limiter.pre_gain_db = 0.0
	AudioServer.add_bus_effect(0, _limiter)
	_cues = CUES.duplicate()
	_cues.sort_custom(func(a, b): return a[0] < b[0])
	_paint_road_and_base()
	_place_defenders()
	_build_overlay()
	_build_end_card()
	_apply_view()
	await get_tree().process_frame
	if not is_inside_tree():
		return  # left already (splash skipped)
	_fill_ground(tiles)
	await _play_title_intro()
	if not is_inside_tree():
		return
	intro_done = true
	intro_finished.emit()
	_started = true


func _process(delta: float) -> void:
	if not _started:
		return
	# Real seconds, whatever the slow motion.
	var real := delta / maxf(Engine.time_scale, 0.01)
	_time += real
	while _next_shot < SHOTS.size() and _time >= SHOTS[_next_shot][0]:
		_cut_to(_next_shot)
		_next_shot += 1
	while _next_roll < ROLL_CALL.size() and _time >= ROLL_CALL[_next_roll][0]:
		_roll_call(ROLL_CALL[_next_roll])
		_next_roll += 1
	while _next_unit < UNITS.size() and _time >= UNITS[_next_unit][0]:
		_spawn(UNITS[_next_unit])
		_next_unit += 1
	while _next_shake_bomb < BOMBS.size() and _time >= BOMBS[_next_shake_bomb][0]:
		_big_explosion(war_scene.to_global(Vector2(BOMBS[_next_shake_bomb][1], ROAD_Y + randf_range(-28.0, 28.0))), 1.15)
		_next_shake_bomb += 1
	while _next_practice < PRACTICE.size() and _time >= PRACTICE[_next_practice][0]:
		var shot: Array = PRACTICE[_next_practice]
		_practice_fire(_base[shot[1]], shot[2])
		_next_practice += 1
	while _next_cue < _cues.size() and _time >= _cues[_next_cue][0]:
		var cue: Array = _cues[_next_cue]
		_play_sound(SFX + cue[1], cue[2], cue[3])
		_next_cue += 1
	_update_slow_motion()
	_run_beats()
	_shake = move_toward(_shake, 0.0, 45.0 * real)
	_apply_view()
	if _time >= duration and not _finished:
		_finished = true
		Engine.time_scale = 1.0
		finished.emit()
		if quit_at_end:
			get_tree().quit()


func _exit_tree() -> void:
	Engine.time_scale = 1.0  # never leave the game in slow motion (e.g. splash skipped)
	for i in AudioServer.get_bus_effect_count(0):
		if AudioServer.get_bus_effect(0, i) == _limiter:
			AudioServer.remove_bus_effect(0, i)
			break


func _update_slow_motion() -> void:
	var scale := 1.0
	for window: Array in SLOW_MO:
		if _time >= window[0] and _time < window[1]:
			scale = window[2]
	Engine.time_scale = scale


# --- Battlefield ------------------------------------------------------------------

## A dirt road across the field to the base, and the base's packed-earth strip, drawn
## on the ground under every unit.
func _paint_road_and_base() -> void:
	var ground := Node2D.new()
	ground.name = "TeaserGround"
	war_scene.add_child(ground)
	war_scene.move_child(ground, war_scene.war_ground.get_index())
	ground.draw.connect(func():
		var dirt := Color(0.62, 0.5, 0.34)
		var edge := Color(0.48, 0.38, 0.25)
		var top := ROAD_Y - ROAD_WIDTH * 0.5
		ground.draw_rect(Rect2(BASE_X - 40.0, -200, 2400, 1300), Color(0.6, 0.57, 0.44, 0.75))
		ground.draw_line(Vector2(BASE_X - 40.0, -200), Vector2(BASE_X - 40.0, 1100), Color(0.36, 0.33, 0.24, 0.8), 4.0)
		ground.draw_rect(Rect2(-600, top, BASE_X + 560, ROAD_WIDTH), dirt)
		ground.draw_line(Vector2(-600, top), Vector2(BASE_X - 40.0, top), edge, 4.0)
		ground.draw_line(Vector2(-600, top + ROAD_WIDTH), Vector2(BASE_X - 40.0, top + ROAD_WIDTH), edge, 4.0)
		# tyre ruts
		for lane in [-18.0, 18.0]:
			var x := -600.0
			while x < BASE_X - 40.0:
				ground.draw_line(Vector2(x, ROAD_Y + lane), Vector2(x + 34.0, ROAD_Y + lane), Color(0.5, 0.4, 0.27, 0.7), 3.0)
				x += 58.0)
	ground.queue_redraw()


func _place_defenders() -> void:
	for entry: Array in DEFENDERS:
		var defender := _add_defender(entry[0], entry[1])
		_base.append(defender)
		if not _defenders.has(entry[0]):
			_defenders[entry[0]] = defender


func _add_defender(kind: String, at: Vector2) -> Node2D:
	var defender := (load(DEFENDER[kind]) as PackedScene).instantiate() as Node2D
	defender.position = at
	war_scene.war_ground.add_child(defender)
	return defender


func _spawn(entry: Array) -> void:
	var enemy := (load(ENEMY[entry[1]]) as PackedScene).instantiate() as Node2D
	enemy.rotation_degrees = 90.0
	if entry[1] == "jet":
		enemy.set("flying_speed", 560.0)  # it should streak past, not cruise
	var helicopter: bool = entry[1] == "gunship" or entry[1] == "missile_heli"
	if helicopter:
		enemy.set("flying_speed", 260.0)  # sweeping in fast
	if entry[1] == "airdrop":
		# Fast across the shot, two quick groups dropped straight under it.
		enemy.set("flying_speed", 210.0)
		enemy.set("group_interval", 2.4)
		enemy.set("max_groups", 2)
		enemy.set("landing_reference_health", 1.0e9)
	if entry[1] == "ballistic":
		enemy.set("firing_range", 0.0)  # armed later (BALLISTIC_FIRE_AT)
		enemy.set("missile_speed", 620.0)
		_ballistic = enemy
	if enemy.get("is_air_unit") == true:
		war_scene.war_sky.add_child(enemy)
		enemy.global_position = war_scene.to_global(entry[2])
		_aircraft.append(enemy)
		if helicopter:
			# Coming down from altitude into the fight: starts large, settles to its size.
			var size := enemy.scale
			enemy.scale = size * 1.5
			create_tween().tween_property(enemy, "scale", size, 1.6) \
				.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	else:
		enemy.position = entry[2]
		war_scene.war_ground.add_child(enemy)
	if enemy.get("health") is float:
		enemy.set("health", enemy.get("health") * float(entry[3]))


## The column's vehicles, front first.
func _column_vehicles() -> Array:
	var vehicles: Array = war_scene.war_ground.get_children().filter(func(n):
		return n.is_in_group(&"vehicle") and is_instance_valid(n) and not n.is_queued_for_deletion() \
			and absf(n.position.y - ROAD_Y) < 60.0 \
			and (not n.has_method("is_alive") or n.is_alive()))
	vehicles.sort_custom(func(a, b): return a.position.x > b.position.x)
	return vehicles


## A mine just ahead of the lead vehicle (it drives onto it), with a cinematic blast
## when it goes off.
func _lay_mine() -> void:
	var vehicles := _column_vehicles()
	if vehicles.is_empty():
		return
	var lead: Node2D = vehicles[0]
	var mine := _add_defender("mine", lead.position + Vector2(64, 0))
	mine.tree_exiting.connect(func():
		# Only when the mine itself went off (it frees itself after its blast), not when
		# the whole teaser is torn down (e.g. the splash handing over to the landing page).
		if is_inside_tree() and mine.is_queued_for_deletion():
			_big_explosion(mine.global_position, 1.3))


## A tank trap under the second vehicle: it slows and burns.
func _lay_tank_trap() -> void:
	var vehicles := _column_vehicles()
	if vehicles.size() < 2:
		return
	var second: Node2D = vehicles[1]
	_add_defender("trap", second.position + Vector2(40, 0))


## The ballistic missile launcher gets its range: it targets the SAM and fires.
func _arm_ballistic() -> void:
	if is_instance_valid(_ballistic):
		_ballistic.set("firing_range", 1300.0)


## A heavy missile strike (three missiles from behind the base) on the column, aimed
## a little ahead of the heavy tank (where it will be when they land).
func _call_missile_strike() -> void:
	var vehicles := _column_vehicles()
	if vehicles.is_empty():
		return
	var lead: Node2D = vehicles[0]
	var strike := (load(DEFENDER["heavy_strike"]) as PackedScene).instantiate() as Node2D
	strike.position = lead.position + Vector2(70, 0)
	war_scene.war_ground.add_child(strike)
	strike.set("enabled", true)


## An aircraft still flying (and, with `ground`, the heavy tank) is destroyed with a
## cinematic blast.
func _shoot_down(ground := false) -> void:
	var targets: Array = []
	if ground:
		targets = war_scene.war_ground.get_children().filter(func(n):
			return n.scene_file_path.get_file() == "TankHeavyVehicle.tscn")
	else:
		targets = _aircraft
	for target in targets:
		if is_instance_valid(target) and target.has_method("take_damage") \
				and (not target.has_method("is_alive") or target.is_alive()):
			var at: Vector2 = target.global_position
			target.call("take_damage", 100000.0, self)
			_big_explosion(at, 1.5 if ground else 1.2)
			return


# --- Title intro (before the timeline) ------------------------------------------------

## WAR and FIELD stamp down one after the other (clang, boom, dust, sparks, jolts), a
## shine sweeps over them, SECTOR DEFENSE reveals letter by letter, embers rise and
## smoke drifts while the title holds, then it punches through towards the camera in an
## amber flash, clearing to the opening screen. About 3.4 s; not skippable.
func _play_title_intro() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 60
	add_child(layer)
	var screen := get_viewport().get_visible_rect().size
	layer.add_child(_full_rect(OPENING_BG))
	var grid := Control.new()
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.set_anchors_preset(Control.PRESET_FULL_RECT)
	grid.draw.connect(func():
		var line := Color(0.85, 0.85, 0.55, 0.05)
		for x in range(0, int(grid.size.x) + 64, 64):
			grid.draw_line(Vector2(x, 0), Vector2(x, grid.size.y), line, 2.0)
		for y in range(0, int(grid.size.y) + 64, 64):
			grid.draw_line(Vector2(0, y), Vector2(grid.size.x, y), line, 2.0))
	layer.add_child(grid)
	layer.add_child(_radial(Color(0, 0, 0, 0.7), 0.3))
	# smoke (behind the title) and embers (in front), both rising
	var fx := Node2D.new()
	layer.add_child(fx)
	var smoke := _burst(18, 4.0, Vector2(10, 40), Vector2(0, -12), Vector2(160, 300), [
		Color(0.2, 0.2, 0.15, 0.0), Color(0.25, 0.25, 0.2, 0.35), Color(0.3, 0.3, 0.25, 0.0)], 0.0, 0.0)
	smoke.one_shot = false
	smoke.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	smoke.emission_rect_extents = Vector2(screen.x * 0.55, 60)
	smoke.position = Vector2(screen.x * 0.5, screen.y * 0.78)
	smoke.direction = Vector2.UP
	smoke.spread = 25.0
	fx.add_child(smoke)
	# the title
	var title := Control.new()
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(title)
	var war := _title_word("WAR", CREAM)
	var field := _title_word("FIELD", ORANGE)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 46)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_anchors_preset(Control.PRESET_CENTER)
	row.grow_horizontal = Control.GROW_DIRECTION_BOTH
	row.grow_vertical = Control.GROW_DIRECTION_BOTH
	row.add_child(war)
	row.add_child(field)
	title.add_child(row)
	var subtitle := _overlay_label("SECTOR DEFENSE", 64, CREAM, 30, OUTLINE)
	subtitle.set_anchors_preset(Control.PRESET_CENTER)
	subtitle.grow_horizontal = Control.GROW_DIRECTION_BOTH
	subtitle.grow_vertical = Control.GROW_DIRECTION_BOTH
	subtitle.offset_top = 150.0
	subtitle.offset_bottom = 230.0
	subtitle.visible_ratio = 0.0
	title.add_child(subtitle)
	var embers := _burst(40, 2.6, Vector2(30, 90), Vector2(0, -40), Vector2(3, 7), [
		Color(1, 0.8, 0.3, 0.0), Color(1, 0.6, 0.15, 0.95), Color(1, 0.35, 0.05, 0.0)], 0.0, 0.0, true)
	embers.one_shot = false
	embers.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	embers.emission_rect_extents = Vector2(screen.x * 0.5, 20)
	embers.position = Vector2(screen.x * 0.5, screen.y + 10)
	embers.direction = Vector2.UP
	embers.spread = 20.0
	fx.add_child(embers)
	# a soft glint (a stretched soft dot) that sweeps across the letters
	var shine := TextureRect.new()
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	shine.material = add
	shine.texture = _soft_dot
	shine.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shine.stretch_mode = TextureRect.STRETCH_SCALE
	shine.size = Vector2(140, 330)
	shine.pivot_offset = shine.size * 0.5
	shine.rotation = deg_to_rad(18)
	shine.modulate = Color(1, 0.92, 0.75, 0.0)
	shine.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.add_child(shine)
	for word in [war, field]:
		word.modulate.a = 0.0
	_play_sound(SFX + "rumble.ogg", -6.0, 0.9)
	await get_tree().process_frame  # laid out
	if not is_inside_tree():
		return
	for word in [war, field]:
		word.pivot_offset = word.size * 0.5
		word.scale = Vector2.ONE * 3.2
	title.pivot_offset = screen * 0.5
	var shake_target := title
	var intro := create_tween()
	intro.tween_interval(0.3)
	# WAR stamps down
	intro.tween_property(war, "modulate:a", 1.0, 0.06)
	intro.parallel().tween_property(war, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	intro.tween_callback(func():
		_play_sound(SFX + "hit.ogg", -2.0, 0.9)
		_title_impact(layer, war, 0.7)
		_jolt_control(shake_target, 10.0))
	intro.tween_interval(0.14)
	# FIELD stamps down harder
	intro.tween_property(field, "modulate:a", 1.0, 0.06)
	intro.parallel().tween_property(field, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	intro.tween_callback(func():
		_play_sound(SFX + "sub_boom.ogg", -3.0, 0.9)
		_play_sound(SFX + "hit.ogg", -4.0, 0.75)
		_title_impact(layer, field, 1.0)
		_jolt_control(shake_target, 16.0))
	intro.tween_interval(0.2)
	# shine sweep + subtitle reveal
	intro.tween_callback(func():
		var rect := row.get_global_rect()
		shine.position = Vector2(rect.position.x - 160, rect.position.y - 40)
		var sweep := create_tween()
		sweep.tween_property(shine, "modulate:a", 0.55, 0.08)
		sweep.parallel().tween_property(shine, "position:x", rect.end.x + 20, 0.55).set_trans(Tween.TRANS_SINE)
		sweep.tween_property(shine, "modulate:a", 0.0, 0.1)
		_play_sound(SFX + "whoosh.ogg", -6.0, 1.3))
	intro.tween_property(subtitle, "visible_ratio", 1.0, 0.45)
	# hold: the title breathes, the riser builds
	intro.tween_callback(func(): _play_sound(SFX + "riser.ogg", -7.0, 1.15))
	intro.tween_property(title, "scale", Vector2.ONE * 1.04, 1.25).set_trans(Tween.TRANS_SINE)
	# punch through towards the camera, amber flash
	intro.tween_callback(func():
		_play_sound(SFX + "sub_boom.ogg", -4.0, 1.0)
		_play_sound(SFX + "whoosh.ogg", -2.0, 0.7)
		var flash := _full_rect(Color(1.0, 0.62, 0.15, 0.55))
		var add_flash := CanvasItemMaterial.new()
		add_flash.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		flash.material = add_flash
		layer.add_child(flash)
		create_tween().tween_property(flash, "modulate:a", 0.0, 0.45))
	intro.tween_property(title, "scale", Vector2.ONE * 6.0, 0.45).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
	intro.parallel().tween_property(title, "modulate:a", 0.0, 0.4).set_ease(Tween.EASE_IN)
	intro.parallel().tween_property(fx, "modulate:a", 0.0, 0.45)
	await intro.finished
	layer.queue_free()


func _title_word(text: String, color: Color) -> Label:
	var word := Label.new()
	word.text = text
	word.mouse_filter = Control.MOUSE_FILTER_IGNORE
	word.add_theme_font_override("font", TITLE_FONT)
	word.add_theme_font_size_override("font_size", 230)
	word.add_theme_color_override("font_color", color)
	word.add_theme_constant_override("outline_size", 12)
	word.add_theme_color_override("font_outline_color", OUTLINE)
	word.add_theme_constant_override("shadow_offset_x", 9)
	word.add_theme_constant_override("shadow_offset_y", 12)
	word.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	return word


## Dust and sparks bursting from under a word as it lands.
func _title_impact(layer: CanvasLayer, word: Control, strength: float) -> void:
	var rect := word.get_global_rect()
	var at := Vector2(rect.get_center().x, rect.end.y - 30)
	var holder := Node2D.new()
	layer.add_child(holder)
	holder.position = at
	var dust := _burst(int(28 * strength) + 10, 1.1, Vector2(80, 300) * strength, Vector2(0, 60), Vector2(30, 70) * strength, [
		Color(0.75, 0.68, 0.5, 0.8), Color(0.55, 0.5, 0.38, 0.0)], 0.95, 0.4)
	dust.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	dust.emission_rect_extents = Vector2(rect.size.x * 0.45, 8)
	dust.direction = Vector2.UP
	dust.spread = 80.0
	holder.add_child(dust)
	var sparks := _burst(int(30 * strength), 0.7, Vector2(260, 720) * strength, Vector2(0, 500), Vector2(3, 6), [
		Color(1, 0.95, 0.6, 1), Color(1, 0.5, 0.1, 0.0)], 1.0, 0.0, true)
	sparks.direction = Vector2.UP
	sparks.spread = 75.0
	holder.add_child(sparks)
	get_tree().create_timer(2.0).timeout.connect(holder.queue_free)


func _jolt_control(item: Control, strength: float) -> void:
	var rest := item.position
	var shake := create_tween()
	for i in 6:
		var k := 1.0 - i / 6.0
		shake.tween_property(item, "position", rest + Vector2(randf_range(-1, 1), randf_range(-1, 1)) * strength * k, 0.035)
	shake.tween_property(item, "position", rest, 0.035)


# --- Base drill (practice aims and shots) --------------------------------------------

## Turrets stop their own idle logic and sweep through practice aims.
func _start_drill() -> void:
	for defender in _base:
		var gun := defender.get("gun") as Node2D
		if gun == null or not is_instance_valid(defender):
			continue
		defender.set_meta("rest", gun.rotation)
		defender.process_mode = Node.PROCESS_MODE_DISABLED
		var sweep := create_tween().set_ignore_time_scale()
		var rest := gun.rotation
		sweep.tween_interval(randf_range(0.0, 0.25))
		for i in 5:
			sweep.tween_property(gun, "rotation", rest + deg_to_rad(randf_range(-55.0, 55.0)), randf_range(0.28, 0.45)) \
				.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			sweep.tween_interval(randf_range(0.05, 0.15))
		_drill_tweens.append(sweep)


## The drill is over: guns back to rest, normal turret behaviour again.
func _end_drill() -> void:
	for tween in _drill_tweens:
		if tween.is_valid():
			tween.kill()
	_drill_tweens.clear()
	for defender in _base:
		if not is_instance_valid(defender) or not defender.has_meta("rest"):
			continue
		var gun := defender.get("gun") as Node2D
		if gun:
			create_tween().set_ignore_time_scale().tween_property(gun, "rotation", float(defender.get_meta("rest")), 0.25)
		defender.process_mode = Node.PROCESS_MODE_INHERIT


## A short practice burst from a turret's barrel: tracers and muzzle flashes (the Laser
## Gun fires a test beam instead).
func _practice_fire(defender: Node2D, rounds: int) -> void:
	if not is_instance_valid(defender):
		return
	var gun := defender.get("gun") as Node2D
	if gun == null:
		return
	var barrel := deg_to_rad(float(defender.get("barrel_direction_degrees"))) if defender.get("barrel_direction_degrees") != null else -PI * 0.5
	var laser := defender.get("laser_beam") != null
	for i in rounds:
		get_tree().create_timer(i * 0.07, true, false, true).timeout.connect(func():
			if not is_instance_valid(gun):
				return
			var direction := Vector2.from_angle(gun.global_rotation + barrel)
			var point := defender.get("firing_point") as Node2D
			var muzzle: Vector2 = point.global_position if point else gun.global_position + direction * 36.0
			if laser:
				_laser_flash(muzzle, direction)
			else:
				_tracer(muzzle, direction)
				_play_sound("res://audio/weapons/mg/mg_shot_%d.wav" % randi_range(1, 3), -13.0, randf_range(0.95, 1.1)))


func _tracer(from: Vector2, direction: Vector2) -> void:
	var round_fx := Node2D.new()
	round_fx.z_index = 44
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	round_fx.material = add
	war_scene.add_child(round_fx)
	round_fx.global_position = from
	round_fx.rotation = direction.angle()
	round_fx.draw.connect(func():
		round_fx.draw_line(Vector2(-34, 0), Vector2.ZERO, Color(1, 0.8, 0.35, 0.9), 3.0)
		round_fx.draw_circle(Vector2.ZERO, 2.5, Color(1, 1, 0.8, 1)))
	var flash := Node2D.new()
	flash.material = add
	war_scene.add_child(flash)
	flash.global_position = from
	flash.draw.connect(func(): flash.draw_circle(Vector2.ZERO, 9.0, Color(1, 0.85, 0.45, 0.8)))
	var fly := create_tween().set_parallel().set_ignore_time_scale()
	fly.tween_property(round_fx, "global_position", from + direction * 380.0, 0.32)
	fly.tween_property(round_fx, "modulate:a", 0.0, 0.32).set_ease(Tween.EASE_IN)
	fly.tween_property(flash, "scale", Vector2.ONE * 1.6, 0.06)
	fly.tween_property(flash, "modulate:a", 0.0, 0.08)
	fly.chain().tween_callback(func():
		round_fx.queue_free()
		flash.queue_free())


func _laser_flash(from: Vector2, direction: Vector2) -> void:
	var beam := Node2D.new()
	beam.z_index = 44
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	beam.material = add
	war_scene.add_child(beam)
	beam.global_position = from
	beam.rotation = direction.angle()
	beam.draw.connect(func():
		beam.draw_line(Vector2.ZERO, Vector2(520, 0), Color(1, 0.2, 0.15, 0.55), 10.0)
		beam.draw_line(Vector2.ZERO, Vector2(520, 0), Color(1, 0.85, 0.8, 0.95), 3.0)
		beam.draw_circle(Vector2.ZERO, 10.0, Color(1, 0.6, 0.5, 0.9)))
	var fade := create_tween().set_ignore_time_scale()
	fade.tween_interval(0.18)
	fade.tween_property(beam, "modulate:a", 0.0, 0.18)
	fade.tween_callback(beam.queue_free)
	_play_sound(SFX + "whoosh.ogg", -12.0, 2.2)


# --- Cinematic explosion ------------------------------------------------------------

## Flash, fireball, sparks, debris, rising smoke, shockwave ring, a scorch mark left on
## the ground, a sub-bass boom and a camera jolt.
func _big_explosion(at: Vector2, size := 1.0) -> void:
	var fx := Node2D.new()
	fx.z_index = 45
	war_scene.add_child(fx)
	fx.global_position = at
	_scorch(at, size)
	# smoke first (drawn under the fire), lingering and drifting
	fx.add_child(_burst(14, 2.6, Vector2(15, 60), Vector2(-6, -28), Vector2(26, 52) * size, [
		Color(0.35, 0.33, 0.3, 0.0), Color(0.3, 0.28, 0.26, 0.55), Color(0.42, 0.4, 0.38, 0.0)], 0.6, 0.2))
	fx.add_child(_burst(26, 0.9, Vector2(60, 230), Vector2.ZERO, Vector2(16, 34) * size, [
		Color(1, 1, 0.85, 1), Color(1, 0.7, 0.15, 0.95), Color(0.85, 0.25, 0.05, 0.7), Color(0.2, 0.15, 0.12, 0.0)], 0.95, 0.0, true))
	fx.add_child(_burst(30, 0.55, Vector2(320, 640), Vector2.ZERO, Vector2(2.5, 5) * size, [
		Color(1, 0.95, 0.6, 1), Color(1, 0.55, 0.1, 0.0)], 1.0, 0.0, true))
	fx.add_child(_burst(12, 1.0, Vector2(160, 360), Vector2.ZERO, Vector2(4, 8) * size, [
		Color(0.22, 0.18, 0.14, 1), Color(0.22, 0.18, 0.14, 0.0)], 1.0, 0.0))
	# white-hot flash
	var flash := Node2D.new()
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	flash.material = add
	flash.set_meta("r", 20.0 * size)
	flash.draw.connect(func():
		var r: float = flash.get_meta("r")
		flash.draw_circle(Vector2.ZERO, r, Color(1, 0.85, 0.55, 0.55))
		flash.draw_circle(Vector2.ZERO, r * 0.55, Color(1, 1, 0.9, 0.8)))
	fx.add_child(flash)
	var pop := create_tween().set_parallel().set_ignore_time_scale(false)
	pop.tween_method(func(r: float):
		flash.set_meta("r", r)
		flash.queue_redraw(), 20.0 * size, 110.0 * size, 0.18).set_ease(Tween.EASE_OUT)
	pop.tween_property(flash, "modulate:a", 0.0, 0.3)
	_shockwave(at, size)
	_play_sound(SFX + "sub_boom.ogg", -7.0, randf_range(0.85, 1.05))
	_play_sound("res://audio/explosions/vehicle_explosion_%d.wav" % randi_range(1, 2), -7.0, randf_range(0.75, 0.95))
	_shake = maxf(_shake, 11.0 * size)
	get_tree().create_timer(4.0, true, false, false).timeout.connect(fx.queue_free)


## One-shot particle burst with a soft round texture and a colour ramp.
func _burst(amount: int, lifetime: float, speed: Vector2, gravity: Vector2, scale_range: Vector2,
		colors: Array, explosiveness: float, damping: float, additive := false) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.one_shot = true
	p.amount = amount
	p.lifetime = lifetime
	p.explosiveness = explosiveness
	p.texture = _soft_dot
	p.spread = 180.0
	p.initial_velocity_min = speed.x
	p.initial_velocity_max = speed.y
	p.gravity = gravity
	p.damping_min = 40.0 + damping * 100.0
	p.damping_max = 120.0 + damping * 100.0
	p.scale_amount_min = scale_range.x / 32.0
	p.scale_amount_max = scale_range.y / 32.0
	p.angular_velocity_min = -180.0
	p.angular_velocity_max = 180.0
	var ramp := Gradient.new()
	ramp.set_color(0, colors[0])
	ramp.set_color(1, colors[-1])
	for i in range(1, colors.size() - 1):
		ramp.add_point(float(i) / (colors.size() - 1), colors[i])
	p.color_ramp = ramp
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.4))
	grow.add_point(Vector2(0.3, 1.0))
	grow.add_point(Vector2(1, 1.15))
	p.scale_amount_curve = grow
	if additive:
		var add := CanvasItemMaterial.new()
		add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		p.material = add
	p.emitting = true
	return p


## A 64 px soft round particle (white centre fading out).
func _make_soft_dot() -> Texture2D:
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1, 1, 1, 1))
	gradient.set_color(1, Color(1, 1, 1, 0))
	gradient.add_point(0.55, Color(1, 1, 1, 0.75))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.width = 64
	texture.height = 64
	return texture


## A dark burn mark left on the ground (under the units), fading out slowly.
func _scorch(at: Vector2, size: float) -> void:
	var mark := Node2D.new()
	war_scene.add_child(mark)
	war_scene.move_child(mark, war_scene.war_ground.get_index())  # on the ground, under the units
	mark.global_position = at
	mark.rotation = randf() * TAU
	mark.draw.connect(func():
		mark.draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.75))
		mark.draw_circle(Vector2.ZERO, 46.0 * size, Color(0.12, 0.1, 0.08, 0.35))
		mark.draw_circle(Vector2.ZERO, 30.0 * size, Color(0.08, 0.07, 0.05, 0.4)))
	mark.queue_redraw()
	var fade := create_tween()
	fade.tween_interval(3.0)
	fade.tween_property(mark, "modulate:a", 0.0, 3.0)
	fade.tween_callback(mark.queue_free)


func _shockwave(at: Vector2, size := 1.0) -> void:
	var ring := Node2D.new()
	ring.z_index = 46
	war_scene.add_child(ring)
	ring.global_position = at
	ring.set_meta("r", 10.0)
	ring.draw.connect(func():
		var r: float = ring.get_meta("r")
		ring.draw_arc(Vector2.ZERO, r, 0.0, TAU, 56, Color(1, 0.96, 0.86, 0.95), 5.0)
		ring.draw_circle(Vector2.ZERO, r, Color(1, 0.9, 0.7, 0.08)))
	var grow := create_tween().set_parallel()
	grow.tween_method(func(r: float):
		ring.set_meta("r", r)
		ring.queue_redraw(), 12.0, 165.0 * size, 0.5).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	grow.tween_property(ring, "modulate:a", 0.0, 0.5).set_ease(Tween.EASE_IN)
	grow.chain().tween_callback(ring.queue_free)


# --- Camera ----------------------------------------------------------------------

## Places the battlefield layer so `cam_position` is at the screen's centre at `cam_zoom`
## (plus the shake).
func _apply_view() -> void:
	var screen := get_viewport().get_visible_rect().size
	var jolt := Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * _shake
	_view.transform = Transform2D(0.0, Vector2.ONE * cam_zoom, 0.0, screen * 0.5 - cam_position * cam_zoom + jolt)


## Ground tiles everywhere any shot can look (the shared background only fills the
## screen it is on).
func _fill_ground(tiles: Node) -> void:
	var layer := tiles.get("background") as TileMapLayer
	var source: int = tiles.get("_source") if tiles.get("_source") != null else -1
	if layer == null or source < 0:
		return
	var atlas: Vector2i = tiles.get("_atlas")
	var alternative: int = tiles.get("_alternative")
	for x in range(-12, 44):
		for y in range(-10, 28):
			if layer.get_cell_source_id(Vector2i(x, y)) == -1:
				layer.set_cell(Vector2i(x, y), source, atlas, alternative)

## A hard cut to the shot's framing, then a slow push / pan through it (in real time,
## unaffected by the slow motion).
func _cut_to(index: int) -> void:
	var shot: Array = SHOTS[index]
	var end_time: float = SHOTS[index + 1][0] if index + 1 < SHOTS.size() else end_card_at
	_frame(war_scene.to_global(shot[1]), shot[2], war_scene.to_global(shot[3]), shot[4], end_time - shot[0])


func _frame(from: Vector2, zoom: float, to: Vector2, end_zoom: float, length: float) -> void:
	if _shot_tween:
		_shot_tween.kill()
	cam_position = from
	cam_zoom = zoom
	_shot_tween = create_tween().set_parallel().set_ignore_time_scale().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_shot_tween.tween_property(self, "cam_position", to, length)
	_shot_tween.tween_property(self, "cam_zoom", end_zoom, length)


## A quick close-up on one defender with its name tag (JSON WeaponName).
func _roll_call(entry: Array) -> void:
	var defender: Node2D = _defenders.get(entry[1])
	if defender == null:
		return
	var at := defender.global_position
	_frame(at + Vector2(-40, 10), entry[2], at + Vector2(10, 0), entry[2] + 0.15, 0.36)
	_name_tag.text = _defender_name(defender.scene_file_path.get_file())
	_name_tag.modulate.a = 1.0
	_name_tag.position.x = -30.0
	create_tween().set_ignore_time_scale().tween_property(_name_tag, "position:x", 0.0, 0.2) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_play_sound(SFX + "hit.ogg", -12.0, randf_range(1.1, 1.3))


func _defender_name(scene_file: String) -> String:
	for entry in GameManager.get_defenders():
		if entry is Dictionary and entry.get("SceneName") == scene_file:
			return str(entry.get("WeaponName", "")).to_upper()
	return scene_file.get_basename().to_upper()


# --- Timed beats ------------------------------------------------------------------

func _run_beats() -> void:
	_beat(0.3, _type_caption.bind("SECTOR 7   ·   05:00 HRS"))
	_beat(1.6, func():
		create_tween().set_ignore_time_scale().tween_property(_caption, "modulate:a", 0.0, 0.3)
		create_tween().set_ignore_time_scale().tween_property(_black, "color:a", 0.0, 0.7))
	_beat(1.7, _show_bars)
	_beat(2.25, _warning_pulse)
	_beat(2.7, _warning_pulse)
	_beat(4.55, func(): create_tween().set_ignore_time_scale().tween_property(_name_tag, "modulate:a", 0.0, 0.1))
	_beat(DRILL_START, _start_drill)
	_beat(DRILL_END, _end_drill)
	_beat(score_start(), func(): _play_sound(SCORE, score_volume_db))
	_beat(6.45, _lay_mine)
	_beat(7.05, _lay_tank_trap)
	_beat(BALLISTIC_FIRE_AT, _arm_ballistic)
	_beat(STRIKE_AT, _call_missile_strike)
	_beat(13.05, _shoot_down)
	_beat(13.35, _shoot_down.bind(true))
	_beat(13.65, _shoot_down)
	_beat(13.8, func(): create_tween().set_ignore_time_scale().tween_property(_white, "color:a", 1.0, 0.2))
	_beat(end_card_at, func():
		Engine.time_scale = 1.0
		for bar in _bars:
			bar.visible = false
		_show_end_card())
	if not show_coming_soon:
		_beat(end_card_at + 1.5, _reveal_landing_menu)


## The score starts here so its hit lands on the end card.
func score_start() -> float:
	return maxf(0.0, end_card_at - SCORE_HIT)


## Runs `action` once, the first frame at or after `at` seconds.
func _beat(at: float, action: Callable) -> void:
	if _time >= at and not _beats.has(at):
		_beats[at] = true
		action.call()


func _type_caption(text: String) -> void:
	_caption.text = text
	_caption.visible_characters = 0
	_caption.modulate.a = 1.0
	var type := create_tween().set_ignore_time_scale()
	# A key click for every letter as it appears (not for spaces).
	type.tween_method(func(count: int):
		if count > _caption.visible_characters:
			_caption.visible_characters = count
			if text[count - 1] != " ":
				_play_sound(SFX + "type_key.ogg", -6.0, randf_range(0.9, 1.15)), 0, text.length(), 0.7)


func _show_bars() -> void:
	for bar in _bars:
		create_tween().set_ignore_time_scale().tween_property(bar, "custom_minimum_size:y", 92.0, 0.5) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _warning_pulse() -> void:
	var pulse := create_tween().set_parallel().set_ignore_time_scale()
	pulse.tween_property(_alarm, "modulate:a", 1.0, 0.1)
	pulse.tween_property(_warning, "modulate:a", 1.0, 0.06)
	pulse.chain().tween_property(_alarm, "modulate:a", 0.0, 0.3)
	pulse.parallel().tween_property(_warning, "modulate:a", 0.0, 0.3).set_delay(0.06)


func _play_sound(path: String, volume_db := 0.0, pitch := 1.0) -> void:
	if not ResourceLoader.exists(path):
		push_warning("Teaser: missing sound %s." % path)
		return
	var player := AudioStreamPlayer.new()
	player.stream = load(path)
	player.volume_db = volume_db
	player.pitch_scale = pitch
	add_child(player)
	player.play()
	player.finished.connect(player.queue_free)


# --- Overlays -----------------------------------------------------------------------

## A full-screen elliptical vignette: clear inside `inner` (0 = centre, 1 = the
## screen's edge), fading to `edge` at the borders.
func _radial(edge: Color, inner := 0.45) -> ColorRect:
	var shader := Shader.new()
	shader.code = """
shader_type canvas_item;
uniform vec4 edge_color : source_color;
uniform float inner = 0.45;
void fragment() {
	float d = length((UV - vec2(0.5)) * 2.0) / 1.4142;
	COLOR = vec4(edge_color.rgb, edge_color.a * smoothstep(inner, 1.0, d));
}
"""
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("edge_color", edge)
	material.set_shader_parameter("inner", inner)
	var rect := _full_rect(Color.WHITE)
	rect.material = material
	return rect


func _full_rect(color: Color) -> ColorRect:
	var rect := ColorRect.new()
	rect.color = color
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	return rect


func _spaced_font(spacing: int) -> FontVariation:
	var font := FontVariation.new()
	font.base_font = TITLE_FONT
	font.spacing_glyph = spacing
	return font


func _build_overlay() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 40
	add_child(layer)
	_vignette = _radial(Color(0, 0, 0, 0.55), 0.35)  # cinematic vignette
	layer.add_child(_vignette)
	_alarm = _radial(Color(0.92, 0.1, 0.05, 0.85), 0.42)
	_alarm.modulate.a = 0.0
	layer.add_child(_alarm)
	_warning = _overlay_label("WARNING", 46, Color(1, 0.94, 0.9), 22, Color(0.4, 0.02, 0.0))
	_warning.set_anchors_preset(Control.PRESET_CENTER)
	_warning.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_warning.grow_vertical = Control.GROW_DIRECTION_BOTH
	layer.add_child(_warning)
	# letterbox bars (grow in after the opening caption)
	for top in [true, false]:
		var bar := _full_rect(Color.BLACK)
		bar.set_anchors_preset(Control.PRESET_TOP_WIDE if top else Control.PRESET_BOTTOM_WIDE)
		bar.grow_vertical = Control.GROW_DIRECTION_END if top else Control.GROW_DIRECTION_BEGIN
		bar.custom_minimum_size = Vector2(0, 0)
		layer.add_child(bar)
		_bars.append(bar)
	# roll-call name tag, lower left above the bottom bar
	_name_tag = _overlay_label("", 46, CREAM, 10, OUTLINE)
	_name_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_name_tag.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_name_tag.offset_left = 120.0
	_name_tag.offset_top = -190.0
	_name_tag.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	_name_tag.modulate.a = 0.0
	var tag_bar := ColorRect.new()
	tag_bar.color = ORANGE
	tag_bar.position = Vector2(-26, 8)
	tag_bar.size = Vector2(10, 44)
	_name_tag.add_child(tag_bar)
	layer.add_child(_name_tag)
	_white = _full_rect(Color(1, 1, 1, 0))
	layer.add_child(_white)
	_black = _full_rect(OPENING_BG)
	layer.add_child(_black)
	_caption = _overlay_label("", 34, CAPTION_COLOR, 12, OUTLINE)
	_caption.set_anchors_preset(Control.PRESET_CENTER)
	_caption.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_caption.grow_vertical = Control.GROW_DIRECTION_BOTH
	_caption.modulate.a = 0.0
	layer.add_child(_caption)


func _overlay_label(text: String, size: int, color: Color, spacing: int, outline: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", _spaced_font(spacing))
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_constant_override("outline_size", 6)
	label.add_theme_color_override("font_outline_color", outline)
	return label


func _build_end_card() -> void:
	pass  # the end card is the landing page, created when it is shown


func _landing_title() -> Control:
	return landing.get_node_or_null("UI/Panel/VBoxContainer/Panel") as Control


func _landing_menu_rows() -> Array[Control]:
	var rows: Array[Control] = []
	for row_name in ["HBoxContainer", "HBoxContainer2", "HBoxContainer3"]:
		var row := landing.get_node_or_null("UI/Panel/VBoxContainer/" + row_name) as Control
		if row:
			rows.append(row)
	return rows


## The flash clears onto the landing page itself: the battlefield goes away, the
## landing page's own title slams down from huge into its place (impact, small jolt).
## Its menu stays hidden: the splash reveals it just before handing over to the real
## landing page; the promo shows COMING SOON / STAY TUNED where the menu would be.
func _show_end_card() -> void:
	# The battle is over and out of sight.
	_view.visible = false
	war_scene.process_mode = Node.PROCESS_MODE_DISABLED
	for node in get_tree().get_nodes_in_group(&"player"):
		node.queue_free()
	_vignette.visible = false
	landing = LANDING.instantiate()
	landing.set_script(null)  # a picture of the page: no menu actions here
	add_child(landing)
	var ui := landing.get_node_or_null("UI") as CanvasLayer
	if ui:
		ui.layer = 45  # under the white flash (40 is the flash's layer: keep the flash on top)
		_white.get_parent().layer = 46
	for control in landing.find_children("*", "Control", true, false):
		(control as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for row in _landing_menu_rows():
		row.modulate.a = 0.0
	if show_coming_soon:
		_add_coming_soon()
	var title := _landing_title()
	if title == null:
		create_tween().tween_property(_white, "color:a", 0.0, 0.3)
		return
	title.modulate.a = 0.0
	await get_tree().process_frame  # laid out
	if not is_inside_tree():
		return
	title.pivot_offset = Vector2(title.size.x * 0.5, 150.0)
	title.scale = Vector2.ONE * 3.4
	var card := create_tween()
	card.tween_property(_white, "color:a", 0.0, 0.35)
	card.parallel().tween_property(title, "modulate:a", 1.0, 0.1)
	card.parallel().tween_property(title, "scale", Vector2.ONE, 0.34).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	card.tween_callback(func():
		_play_sound("res://audio/impacts/heavy_impact_2.wav", -8.0, 0.85)
		_jolt(title))


## A short jolt of the title as it lands.
func _jolt(item: Control) -> void:
	var rest := item.position
	var shake := create_tween()
	for offset in [Vector2(0, 10), Vector2(0, -6), Vector2(0, 3), Vector2.ZERO]:
		shake.tween_property(item, "position", rest + offset, 0.045)


## The landing page's menu fades in, row by row: the frame now matches the real
## landing page, which the splash then switches to without a transition.
func _reveal_landing_menu() -> void:
	if landing == null:
		return
	var delay := 0.0
	for row in _landing_menu_rows():
		var fade := create_tween()
		fade.tween_interval(delay)
		fade.tween_property(row, "modulate:a", 1.0, 0.35)
		delay += 0.15


## Promo only: COMING SOON (glowing) and STAY TUNED in place of the landing menu.
func _add_coming_soon() -> void:
	var box := landing.get_node_or_null("UI/Panel/VBoxContainer") as VBoxContainer
	if box == null:
		return
	for row in _landing_menu_rows():
		row.visible = false
	var coming := _end_label("COMING SOON", 96, ORANGE, 10, "ComingSoon")
	coming.add_theme_constant_override("shadow_outline_size", 22)
	coming.add_theme_constant_override("shadow_offset_x", 0)
	coming.add_theme_constant_override("shadow_offset_y", 0)
	coming.add_theme_color_override("font_shadow_color", Color(1.0, 0.55, 0.1, 0.45))
	var tuned := _end_label("STAY TUNED", 32, CREAM, 18, "StayTuned")
	box.add_child(coming)
	box.add_child(tuned)
	coming.modulate.a = 0.0
	tuned.modulate.a = 0.0
	var show := create_tween()
	show.tween_interval(0.75)
	show.tween_property(coming, "modulate:a", 1.0, 0.25)
	show.tween_property(tuned, "modulate:a", 1.0, 0.25).set_delay(0.1)
	var glow := create_tween().set_loops()
	glow.tween_property(coming, "self_modulate", Color(1.2, 1.1, 0.95), 0.5)
	glow.tween_property(coming, "self_modulate", Color.WHITE, 0.5)


func _end_label(text: String, size: int, color: Color, spacing: int, node_name: String) -> Label:
	var label := Label.new()
	label.name = node_name
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", _spaced_font(spacing))
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_constant_override("outline_size", 6)
	label.add_theme_color_override("font_outline_color", OUTLINE)
	label.add_theme_constant_override("shadow_offset_x", 4)
	label.add_theme_constant_override("shadow_offset_y", 5)
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.5))
	return label
