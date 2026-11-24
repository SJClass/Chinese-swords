extends Node2D
## "WAR FIELD" promo teaser, second version (scenes/Teaser/Teaser2.tscn): 15 seconds of
## hard cuts over one live battle, with the game's own units, AI, projectiles, effects
## and sounds. The war is spread over an area several times the game's field: outposts
## scattered across it, enemy groups in front of, between and behind them, aircraft
## overhead. The camera stays close and jumps from place to place, so the whole is never
## seen, only felt. Radio chatter runs over the cuts.
##
## Everything it stages (units, the larger battlefield, overlay, sounds) lives inside
## this scene and goes with it: nothing is added to the game itself, and the staged
## battlefield is freed as soon as the title card is up.
##
##   0.0–1.2    black, radio static, typed "SECTOR 7 · 0500 HRS" (radio: enemy inbound)
##   1.2–2.3    the western thrust: heavy tank, armour and infantry         GROUND ASSAULT
##   2.3–3.3    the west outpost fires on it; the minefield goes up
##   3.3–4.3    bombers overhead                                           AIR RAID
##   4.3–5.3    the north outpost against the rail bots (radio: open fire)  RETURN FIRE
##   5.3–6.3    attack helicopters and the tiltrotor sweep in
##   6.3–7.3    the main line: the laser tower burns a tank
##   7.3–8.3    drones dive on the south outpost                           DRONE SWARM
##   8.3–9.3    transport plane, paratroopers (radio: paratroopers)        PARATROOPERS
##   9.3–10.3   the MLRS truck's salvo                                     MISSILE STRIKE
##   10.3–11.8  slow motion: a ground missile lands on the thrust; elsewhere on the
##              field, out of shot or half in it, other units go up        HOLD THE LINE
##   11.8–15.0  end card: the landing page itself, its title slamming into place; the
##              promo shows COMING SOON / STAY TUNED where the menu would be, the
##              splash fades the menu in and then hands over to the real landing page
##              without a visible change
##
## One of every unit type (only infantry and mines repeat). No rocket truck: its row
## changes drag it across a staged shot.
##
## Record it off-screen like the trailer (a covered window freezes Movie Maker on macOS,
## and the game mutes itself when its window loses focus): a capture scene that plays
## this one in a 1920x1080 SubViewport, draws each frame with RenderingServer.force_draw,
## saves it and keeps the master bus un-muted, see Scripts/Trailer/trailer_capture.gd.
## It has the first teaser's interface (finished, intro_finished, quit_at_end,
## show_coming_soon, intro_done, landing) and the same kind of end card (a preview copy
## of the landing page in `landing`), so the splash can play either.

signal finished
signal intro_finished

const WAR_SCENE := preload("res://scenes/ZGame/WarScene.tscn")
const BG_TILES := preload("res://scenes/UI/CommonBGTiles.tscn")
## The end card is the landing page itself (same background, same title), so the
## opening splash can hand over to it without a visible change.
const LANDING := preload("res://scenes/LandingPage.tscn")
const TITLE_FONT := preload("res://Fonts/BlackOpsOne-Regular.ttf")
const SFX := "res://audio/teaser2/"
const THEME := "res://audio/music/war_theme.wav"

const ORANGE := Color(1.0, 0.58, 0.16)
const CREAM := Color(0.96, 0.93, 0.84)
const OUTLINE := Color(0.05, 0.05, 0.03)

const ENEMY := {
	"soldier": "res://scenes/Enemy/Soldier/Soldier.tscn",
	"rocket_soldier": "res://scenes/Enemy/SoldierWithRocket/SoldierWithRocket.tscn",
	"ifv": "res://scenes/Enemy/Tank-InfantryFightingVehicle/TankInfantryFightingVehicle.tscn",
	"heavy_tank": "res://scenes/Enemy/Tank-Heavy/TankHeavyVehicle.tscn",
	"apc": "res://scenes/Enemy/ArmoredPersonnelCarrier/ArmoredPersonnelCarrier.tscn",
	"howitzer": "res://scenes/Enemy/HowitzerGunTanker/HowitzerGunTanker.tscn",
	"wheeled": "res://scenes/Enemy/Wheeled Howitzer Gun tanker/WheeledHowitzer.tscn",
	"para_tank": "res://scenes/Enemy/Para Tank/ParaTank.tscn",
	"rail_bot": "res://scenes/Enemy/RailBotGun/RailBotGun.tscn",
	"rail_bot_heavy": "res://scenes/Enemy/RailBotHeavyGun/RailBotHeavyGun.tscn",
	"ballistic": "res://scenes/Enemy/Ballistic missiles/BallisticMissiles.tscn",
	"gunship": "res://scenes/Enemy/Helicopter Gunship/HelicopterGunship.tscn",
	"missile_heli": "res://scenes/Enemy/Helicopter Missile launcher/HelicopterMissileLauncher.tscn",
	"tiltrotor": "res://scenes/Enemy/Heavy-lift tiltrotor/HeavyLiftTiltrotor.tscn",
	"jet": "res://scenes/Enemy/JetFighter/JetFighter.tscn",
	"bomber": "res://scenes/Enemy/JetBomber/JetBomber.tscn",
	"a10": "res://scenes/Enemy/A-10 Jet bomber/A10JetBomber.tscn",
	"stealth": "res://scenes/Enemy/StealthBomber/StealthBomber.tscn",
	"airdrop": "res://scenes/Enemy/AirDropFlight/AirDropFlight.tscn",
	"drone_gun": "res://scenes/Enemy/Drones/DroneWithGun.tscn",
	"drone_rockets": "res://scenes/Enemy/Drones/DroneWithRockets.tscn",
	"suicide_light": "res://scenes/Enemy/Suicide-light-drone/SuicideLightDrone.tscn",
	"suicide_heavy": "res://scenes/Enemy/suicide-Heavy-drone/SuicideHeavyDrone.tscn",
}
const DEFENDER := {
	"mg": "res://scenes/Defenders/Tower/MG/MG.tscn",
	"mg_power": "res://scenes/Defenders/Tower/MG-Power/MG-Power.tscn",
	"mg_heavy": "res://scenes/Defenders/Tower/MG-heavy-artillery/MG-heavy-artillery.tscn",
	"sgun": "res://scenes/Defenders/Tower/ShortGun/SGun.tscn",
	"sgun_heavy": "res://scenes/Defenders/Tower/ShortGunHeavy/ShortGunHeavy.tscn",
	"flak": "res://scenes/Defenders/Tower/AntiAirCraftGun/AntiAirCraftGun.tscn",
	"aa_missile": "res://scenes/Defenders/Tower/AntiAirCraftMissile/AntiAirCraftMissile.tscn",
	"sam": "res://scenes/Defenders/Tower/AntiAirDefenceSystem/AntiAirDefenceSystem.tscn",
	"artillery": "res://scenes/Defenders/Tower/ArtilleryGunSystem/ArtilleryGunSystem.tscn",
	"heavy_artillery": "res://scenes/Defenders/Tower/HeavyArtilleryGunSystem/HeavyArtilleryGunSystem.tscn",
	"rocket": "res://scenes/Defenders/Tower/Rocket Launcher/RocketLauncher.tscn",
	"rocket_mk2": "res://scenes/Defenders/Tower/Rocket Launcher Mk II/RocketLauncherMk2.tscn",
	"rocket_heavy": "res://scenes/Defenders/Tower/RocketLauncherHeavy/RocketLauncherHeavy.tscn",
	"laser": "res://scenes/Defenders/Tower/LaserGun/LaserGun.tscn",
	"laser_tower": "res://scenes/Defenders/Tower/Laser defense tower/LaserDefenseTower.tscn",
	"railgun": "res://scenes/Defenders/Tower/Electromagnetic railgun/ElectromagneticRailgun.tscn",
	"catcher": "res://scenes/Defenders/Tower/DroneCatcher/DronCatcher.tscn",
	"mlrs": "res://scenes/Defenders/Multiple Launch Rocket System truck/MLRStruck.tscn",
	"trap": "res://scenes/Defenders/MineAndTrap/Tank Trap/TankTrap.tscn",
	"wall": "res://scenes/Defenders/MineAndTrap/SandBagWall/SandBagWall.tscn",
	"mine": "res://scenes/Defenders/MineAndTrap/Mine/Mine.tscn",
}
## The missile strike called in for the finale (a target marker, not a unit).
const GROUND_MISSILE := "res://scenes/Defenders/GroundMissile/GroundMissile.tscn"

## Battlefield-local layout. The game's own field is 1856 x 832 with the base at its
## right edge; the promo fights over STAGE, several times that, in every direction.
const STAGE := Rect2(-2600, -1900, 7000, 4400)
## Ground tiles painted for it (cells of 64 px), wherever a shot can look.
const STAGE_TILES := Rect2i(-42, -31, 112, 72)
## The defences, one of each type, in outposts across the stage: [kind, position].
const DEFENCES := [
	# west outpost, first in the thrust's way
	["mg", Vector2(300, 300)], ["sgun", Vector2(310, 500)], ["flak", Vector2(430, 400)],
	["wall", Vector2(180, 400)],
	# north outpost
	["sgun_heavy", Vector2(850, -300)], ["aa_missile", Vector2(970, -410)],
	["laser", Vector2(830, -150)],
	# south outpost
	["mg_power", Vector2(700, 1100)], ["catcher", Vector2(830, 1210)],
	["artillery", Vector2(910, 1040)], ["trap", Vector2(560, 1150)],
	# the main line in front of the base
	["laser_tower", Vector2(1300, 416)], ["mg_heavy", Vector2(1290, 640)],
	["railgun", Vector2(1400, 240)], ["rocket_mk2", Vector2(1520, 330)],
	["rocket_heavy", Vector2(1530, 530)], ["rocket", Vector2(1420, 720)],
	["sam", Vector2(1670, 200)], ["heavy_artillery", Vector2(1680, 480)],
	["mlrs", Vector2(1250, 880)],
]
## Minefields ahead of the outposts (battlefield positions).
const MINES := [
	Vector2(40, 290), Vector2(-40, 420), Vector2(50, 540), Vector2(-150, 330),
	Vector2(600, -330), Vector2(520, 1160), Vector2(1110, 430),
]
## The enemy's vehicles, one of each, in groups across the stage: [kind, position].
const VEHICLES := [
	# the western thrust, heading for the west outpost
	["heavy_tank", Vector2(-260, 300)], ["ifv", Vector2(-400, 440)], ["apc", Vector2(-310, 570)],
	# north group
	["rail_bot", Vector2(480, -300)], ["rail_bot_heavy", Vector2(350, -430)],
	# south group
	["howitzer", Vector2(330, 1150)], ["wheeled", Vector2(190, 1270)],
	# already past the outposts, on the main line
	["para_tank", Vector2(1090, 420)], ["ballistic", Vector2(760, 640)],
]
## Infantry squads, scattered: [centre, soldiers, spread (px)].
const SQUADS := [
	[Vector2(-300, 420), 14, Vector2(210, 170)],  # with the western thrust
	[Vector2(-900, 420), 6, Vector2(200, 220)],   # its rear, far out west
	[Vector2(400, -360), 6, Vector2(170, 130)],   # north
	[Vector2(260, 1200), 6, Vector2(170, 130)],   # south
	[Vector2(1040, 430), 6, Vector2(120, 170)],   # past the outposts, on the main line
	[Vector2(1150, 130), 5, Vector2(110, 90)],
]
## Aircraft, one of each type: [time, kind, battlefield position, health multiplier].
const ARRIVALS := [
	[2.8, "bomber", Vector2(-120, 160), 5.0], [2.8, "a10", Vector2(-260, 60), 5.0],
	[2.8, "stealth", Vector2(-270, 330), 5.0],
	[4.6, "gunship", Vector2(520, -350), 5.0], [4.6, "missile_heli", Vector2(440, -210), 5.0],
	[4.6, "tiltrotor", Vector2(320, -480), 5.0],
	[6.6, "suicide_heavy", Vector2(430, 1120), 4.0], [6.6, "suicide_light", Vector2(390, 1220), 4.0],
	[6.6, "drone_gun", Vector2(340, 1050), 4.0], [6.6, "drone_rockets", Vector2(310, 1280), 4.0],
	[7.3, "airdrop", Vector2(900, 380), 8.0],
	[9.9, "jet", Vector2(-700, 250), 5.0],
]
## The cuts: [time, subject, zoom from, zoom to, drift (px), caption]. The subject is a
## unit kind (followed while it lives), a battlefield point, or "strike" (where the
## ground missile is coming down).
const SHOTS := [
	[1.2, "heavy_tank", 1.6, 1.75, Vector2(90, 30), "GROUND ASSAULT"],
	[2.3, "mg", 1.75, 1.95, Vector2(-80, 40), ""],
	[3.3, "bomber", 1.6, 1.8, Vector2(60, 10), "AIR RAID"],
	[4.3, "sgun_heavy", 1.8, 2.05, Vector2(-70, 0), "RETURN FIRE"],
	[5.3, "missile_heli", 1.7, 1.95, Vector2(40, 0), ""],
	[6.3, "laser_tower", 2.0, 2.4, Vector2(-90, 0), ""],
	[7.3, "suicide_heavy", 1.8, 2.0, Vector2(40, 0), "DRONE SWARM"],
	[8.3, "airdrop", 1.6, 1.4, Vector2(0, 40), "PARATROOPERS"],
	[9.3, "mlrs", 1.7, 1.5, Vector2(0, -90), "MISSILE STRIKE"],
	[10.3, "strike", 1.5, 1.7, Vector2(110, 0), "HOLD THE LINE"],
]
## When the ground missile strike is called on the western thrust (it lands in the finale).
const STRIKE_CALL_AT := 8.9
## The MLRS truck holds its fire until its own shot is near (left alone it empties
## its twelve rockets in the first seconds).
const MLRS_FREE_AT := 8.3
## Radio and effect cues: [time, file, volume dB].
const CUES := [
	[0.0, "static.wav", -14.0], [0.15, "radio_1.wav", -1.0], [1.2, "siren.wav", -15.0],
	[4.35, "radio_2.wav", 0.0], [8.1, "radio_3.wav", 0.0], [10.35, "radio_4.wav", 1.0],
	[11.8, "boom.wav", 2.0], [13.1, "boom.wav", -5.0],
]
## The finale: everything slows down while a chain of units goes up.
const SLOW_FROM := 10.45
const SLOW_SCALE := 0.4
const CHAIN_FROM := 10.4
const CHAIN_EVERY := 0.36

@export_range(6.0, 30.0, 0.1, "suffix:s") var duration := 15.0
@export_range(4.0, 30.0, 0.1, "suffix:s") var end_card_at := 11.8
## Quit when the sequence ends (for recordings).
@export var quit_at_end := true
## "COMING SOON" on the title card (the splash would turn it off).
@export var show_coming_soon := true
@export_range(-30.0, 6.0, 0.5, "suffix:dB") var music_volume_db := -9.0

var war_scene: Node2D
## Same interface as the first teaser: false while the opening line plays (the splash
## doesn't let that be skipped, so a stray key press at launch can't throw the intro
## away), true from the first shot on.
var intro_done := false
## The landing page shown as the end card (created when it is shown).
var landing: Node = null

var _ground: Node2D
var _view: CanvasLayer
var _time := 0.0
var _started := false
var _finished := false
var cam_position := Vector2.ZERO
var cam_zoom := 1.0
var _shake := 0.0
var _follow: Node2D
var _follow_offset := Vector2.ZERO
var _drift := Vector2.ZERO
var _drift_from := 0.0
var _drift_length := 1.0
var _zoom_from := 1.0
var _zoom_to := 1.0
var _next_shot := 0
var _next_arrival := 0
var _next_cue := 0
var _chain_next := 0.0
var _chain_hits: Array[Vector2] = []
var _strike_point := Vector2.ZERO
var _strike_called := false
var _mlrs_freed := false
var _units := {}  # kind -> Array[Node2D], in spawn order
var _overlay: CanvasLayer
var _black: ColorRect
var _flash: ColorRect
var _caption: Label
var _opening: Label
var _bars: Array[ColorRect] = []
var _card_shown := false
var _limiter: AudioEffectHardLimiter
var _music: AudioStreamPlayer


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
	# This camera zooms and pans: the battlefield is the whole painted ground, not just
	# the rows on screen at the moment.
	war_scene.war_ground.set("trim_battlefield_to_screen", false)
	# ...and it reaches far beyond the game's field: the war is everywhere.
	war_scene.war_ground.set("battlefield_override", STAGE)
	_ground = war_scene.war_ground
	# The game board's own ground (its border, entry zone, walls and path) would mark
	# where the real field ends: hidden, the open ground runs on in every direction.
	for board in ["GroundSurround", "GroundSurroundPath", "Background", "Path"]:
		var layer := war_scene.get_node_or_null(board) as CanvasItem
		if layer:
			layer.visible = false
	for holder: CanvasItem in [war_scene.war_ground, war_scene.war_sky]:
		holder.self_modulate.a = 0.0  # its own tiles only: the units on it stay visible
	for node in get_tree().get_nodes_in_group(&"player") + get_tree().get_nodes_in_group(&"defender"):
		if node.has_signal("sector_destroyed"):
			# The base itself stays, and can't fall during the promo.
			node.set("sector_max_damage", 1.0e9)
			continue
		node.queue_free()  # the battlefield's own sample units: the promo stages its own
	_limiter = AudioEffectHardLimiter.new()
	_limiter.ceiling_db = -1.0
	AudioServer.add_bus_effect(0, _limiter)
	get_tree().node_added.connect(_hide_health_bar)
	_build_overlay()
	_place_defences()
	_place_army()
	_frame_point(VEHICLES[0][1], 1.6, 1.6, Vector2.ZERO, 1.0)
	_apply_view()
	await get_tree().process_frame
	if not is_inside_tree():
		return
	if tiles.has_method("paint"):
		tiles.paint(STAGE_TILES)
	_music = _play(THEME, music_volume_db)
	_type_opening()
	_started = true


func _exit_tree() -> void:
	Engine.time_scale = 1.0  # never leave the game in slow motion
	if get_tree() and get_tree().node_added.is_connected(_hide_health_bar):
		get_tree().node_added.disconnect(_hide_health_bar)
	for i in AudioServer.get_bus_effect_count(0):
		if AudioServer.get_bus_effect(0, i) == _limiter:
			AudioServer.remove_bus_effect(0, i)
			break


func _process(delta: float) -> void:
	if not _started:
		return
	var real := delta / maxf(Engine.time_scale, 0.01)  # real seconds, whatever the slow motion
	_time += real
	while _next_cue < CUES.size() and _time >= CUES[_next_cue][0]:
		_play(SFX + CUES[_next_cue][1], CUES[_next_cue][2])
		_next_cue += 1
	while _next_arrival < ARRIVALS.size() and _time >= ARRIVALS[_next_arrival][0]:
		_arrive(ARRIVALS[_next_arrival])
		_next_arrival += 1
	if not _mlrs_freed and _time >= MLRS_FREE_AT:
		_mlrs_freed = true
		var truck := _pick("mlrs")
		if truck:
			truck.process_mode = Node.PROCESS_MODE_INHERIT
	if not _strike_called and _time >= STRIKE_CALL_AT:
		_strike_called = true
		_call_strike()
	if not intro_done and _time >= SHOTS[0][0]:
		intro_done = true
		intro_finished.emit()
	while _next_shot < SHOTS.size() and _time >= SHOTS[_next_shot][0]:
		_cut_to(SHOTS[_next_shot], (SHOTS[_next_shot + 1][0] if _next_shot + 1 < SHOTS.size() else end_card_at) - SHOTS[_next_shot][0])
		_next_shot += 1
	if _time >= SLOW_FROM and _time < end_card_at:
		Engine.time_scale = SLOW_SCALE
		if _time >= _chain_next:
			_chain_next = maxf(_chain_next, CHAIN_FROM) + CHAIN_EVERY
			_blow_one_up()
	elif _time >= end_card_at and not _card_shown:
		_card_shown = true
		Engine.time_scale = 1.0
		_show_end_card()
	_shake = move_toward(_shake, 0.0, 60.0 * real)
	if _ground:  # gone once the title card is up
		_update_camera()
		_apply_view()
	if _time >= duration and not _finished:
		_finished = true
		Engine.time_scale = 1.0
		finished.emit()
		if quit_at_end:
			get_tree().quit()


# --- Staging ----------------------------------------------------------------------

func _place_defences() -> void:
	for entry: Array in DEFENCES:
		var defender := (load(DEFENDER[entry[0]]) as PackedScene).instantiate() as Node2D
		defender.position = entry[1]
		if entry[0] == "mlrs":
			defender.set("setup_speed_scale", 2.0)  # legs out quickly: its salvo has a shot to make
		_ground.add_child(defender)
		if entry[0] == "mlrs":
			defender.process_mode = Node.PROCESS_MODE_DISABLED  # until MLRS_FREE_AT
		_toughen(defender, 8.0)  # each is the only one of its kind: it must last the promo
		_remember(entry[0], defender)
	for at: Vector2 in MINES:
		var mine := (load(DEFENDER["mine"]) as PackedScene).instantiate() as Node2D
		mine.position = at
		_ground.add_child(mine)


## The ground war, already under way when the picture opens: one of each vehicle in
## groups across the stage, infantry squads scattered around them (seeded, so every
## run stages the same battle).
func _place_army() -> void:
	for entry: Array in VEHICLES:
		_add_enemy(entry[0], entry[1], 6.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for squad: Array in SQUADS:
		for i in int(squad[1]):
			var spread: Vector2 = squad[2]
			var at: Vector2 = squad[0] + Vector2(rng.randf_range(-spread.x, spread.x), rng.randf_range(-spread.y, spread.y))
			_add_enemy("rocket_soldier" if i % 4 == 3 else "soldier", at, 2.0)


## A ground missile strike on the western thrust, a little ahead of its lead tank (where
## it will be when the missile lands). The finale's shot looks at that spot.
func _call_strike() -> void:
	var lead := _pick("heavy_tank")
	if lead == null:
		lead = _pick("ifv")
	_strike_point = (lead.position + Vector2(60, 20)) if lead else VEHICLES[0][1]
	var strike := (load(GROUND_MISSILE) as PackedScene).instantiate() as Node2D
	strike.position = _strike_point
	# It starts beyond the edge of the shot on screen when it is called, far from here:
	# faster than in the game, so it lands inside the finale.
	strike.set("missile_speed", 1400.0)
	_ground.add_child(strike)
	strike.set("enabled", true)


func _arrive(entry: Array) -> void:
	var enemy := _add_enemy(entry[1], entry[2], entry[3])
	match entry[1]:
		"jet":
			enemy.set("flying_speed", 520.0)  # streaks past
		"bomber", "a10", "stealth":
			enemy.set("flying_speed", 300.0)
		"gunship", "missile_heli", "tiltrotor":
			enemy.set("flying_speed", 240.0)  # sweeping in fast
		"airdrop":
			enemy.set("flying_speed", 150.0)
			enemy.set("group_interval", 0.4)
			enemy.set("max_groups", 4)
			enemy.set("landing_reference_health", 1.0e9)


func _add_enemy(kind: String, at: Vector2, health_scale: float) -> Node2D:
	var enemy := (load(ENEMY[kind]) as PackedScene).instantiate() as Node2D
	enemy.rotation_degrees = 90.0
	if enemy.get("is_air_unit") == true:
		war_scene.war_sky.add_child(enemy)
		enemy.global_position = _ground.to_global(at)
	else:
		enemy.position = at
		_ground.add_child(enemy)
	_toughen(enemy, health_scale)
	_remember(kind, enemy)
	return enemy


## More health, so a unit lasts until its shot (and the finale).
func _toughen(unit: Node, health_scale: float) -> void:
	for property in ["max_health", "health", "current_health"]:
		if unit.get(property) is float:
			unit.set(property, unit.get(property) * health_scale)


## A promo shot is no place for dozens of health bars: every bar that appears on the
## battlefield while this plays (staged units, paratroopers, deployed troops) is made
## invisible. The bars still work; nothing in the units is changed.
func _hide_health_bar(node: Node) -> void:
	if node is ProgressBar and war_scene and war_scene.is_ancestor_of(node):
		(node as ProgressBar).modulate.a = 0.0


func _remember(kind: String, unit: Node2D) -> void:
	if not _units.has(kind):
		_units[kind] = []
	_units[kind].append(unit)


func _alive(unit: Variant) -> bool:
	if not is_instance_valid(unit) or (unit as Node).is_queued_for_deletion():
		return false
	return not unit.has_method("is_alive") or unit.is_alive()


## The living unit of `kind` to look at (the newest, if there is more than one).
func _pick(kind: String) -> Node2D:
	var best: Node2D
	for unit in _units.get(kind, []):
		if _alive(unit):
			best = unit
	return best


## The finale's chain: now and then an enemy somewhere on the stage goes up (hit in
## the name of a defender, the only damage enemies accept). Each is picked as far as
## possible from the ones before, so the blasts are spread over the whole war, most of
## them out of shot or at its edge, instead of piling up in front of the camera.
func _blow_one_up() -> void:
	var gun: Node = _pick("artillery")
	var candidates: Array[Node2D] = []
	for kind in ["bomber", "ifv", "gunship", "apc", "a10", "missile_heli", "howitzer", "stealth", "wheeled", "para_tank", "rail_bot", "rail_bot_heavy", "tiltrotor", "ballistic"]:
		for unit in _units.get(kind, []):
			if _alive(unit):
				candidates.append(unit)
	if candidates.is_empty() or gun == null:
		return
	var strike_at := _ground.to_global(_strike_point)
	var victim: Node2D
	if _chain_hits.is_empty():
		# the first one close to the shot, so the chain is seen to start
		for unit in candidates:
			if victim == null or unit.global_position.distance_squared_to(strike_at) < victim.global_position.distance_squared_to(strike_at):
				victim = unit
	else:
		var best := -1.0
		for unit in candidates:
			var nearest := INF
			for point in _chain_hits:
				nearest = minf(nearest, unit.global_position.distance_squared_to(point))
			if nearest > best:
				best = nearest
				victim = unit
	_chain_hits.append(victim.global_position)
	if victim.has_method("take_damage"):
		victim.take_damage(1.0e7, gun)
	if victim.global_position.distance_to(cam_position) < 900.0 * absf(_ground.global_scale.x):
		_shake = 10.0  # felt only when it is near the shot


# --- Camera -----------------------------------------------------------------------

func _cut_to(shot: Array, length: float) -> void:
	_play(SFX + "swish.wav", -9.0)
	_shake = 9.0
	_flash.color.a = 0.28
	create_tween().set_ignore_time_scale().tween_property(_flash, "color:a", 0.0, 0.18)
	var subject: Variant = shot[1]
	if subject is String and subject == "strike":
		subject = _strike_point
	var target: Node2D = _pick(subject) if subject is String else null
	if target:
		_follow = target
		_drift = shot[4]
		_zoom_from = shot[2]
		_zoom_to = shot[3]
		_drift_from = _time
		_drift_length = length
	else:
		# a point, or a unit that is already gone: then where the main line stands
		_frame_point(subject if subject is Vector2 else Vector2(1250, 430), shot[2], shot[3], shot[4], length)
	_show_caption(shot[5])


func _frame_point(point: Vector2, zoom_from: float, zoom_to: float, drift: Vector2, length: float) -> void:
	_follow = null
	_follow_offset = point
	_drift = drift
	_zoom_from = zoom_from
	_zoom_to = zoom_to
	_drift_from = _time
	_drift_length = length


## The shot's slow push through its framing, around what it follows.
func _update_camera() -> void:
	var t := clampf((_time - _drift_from) / maxf(_drift_length, 0.01), 0.0, 1.0)
	cam_zoom = lerpf(_zoom_from, _zoom_to, t)
	var scale_x := absf(_ground.global_scale.x)
	var drift := _drift * (t - 0.5) * scale_x
	if _follow == null:
		cam_position = _ground.to_global(_follow_offset) + drift
	elif _alive(_follow) or is_instance_valid(_follow):
		cam_position = _follow.global_position + drift
	# (a followed unit that is gone: the camera holds where it was)


## The battlefield lives on its own canvas layer, moved and scaled like a camera, so the
## viewport's own canvas transform (which units read) stays untouched. Zoom 1 shows the
## 1920-wide design at any recording size.
func _apply_view() -> void:
	var screen := get_viewport().get_visible_rect().size
	var zoom := cam_zoom * (screen.x / 1920.0) / maxf(absf(_ground.global_scale.x), 0.001)
	var jolt := Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * _shake * (screen.x / 1920.0)
	_view.transform = Transform2D(0.0, Vector2.ONE * zoom, 0.0, screen * 0.5 - cam_position * zoom + jolt)


# --- Overlay: bars, captions, opening, title card --------------------------------------

func _build_overlay() -> void:
	_overlay = CanvasLayer.new()
	_overlay.layer = 20
	add_child(_overlay)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(root)
	var screen := get_viewport().get_visible_rect().size
	var unit := screen.y / 1080.0
	for top in [true, false]:  # cinema bars
		var bar := ColorRect.new()
		bar.color = Color.BLACK
		bar.size = Vector2(screen.x, 86.0 * unit)
		bar.position = Vector2(0, 0.0 if top else screen.y - 86.0 * unit)
		root.add_child(bar)
		_bars.append(bar)
	_caption = _label(root, 54.0 * unit, ORANGE)
	_caption.position = Vector2(70.0 * unit, screen.y - 86.0 * unit - 96.0 * unit)
	_caption.modulate.a = 0.0
	_flash = ColorRect.new()
	_flash.color = Color(1, 1, 1, 0)
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_flash)
	_black = ColorRect.new()
	_black.color = Color.BLACK
	_black.set_anchors_preset(Control.PRESET_FULL_RECT)
	_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_black)
	_opening = _label(root, 64.0 * unit, CREAM)
	_opening.position = Vector2.ZERO
	_opening.size = screen
	_opening.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_opening.vertical_alignment = VERTICAL_ALIGNMENT_CENTER


func _label(parent: Node, font_size: float, color: Color) -> Label:
	var label := Label.new()
	label.add_theme_font_override("font", TITLE_FONT)
	label.add_theme_font_size_override("font_size", int(font_size))
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", OUTLINE)
	label.add_theme_constant_override("outline_size", int(maxf(font_size * 0.14, 2.0)))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label


## The opening line types itself over black, then the picture cuts in with the first shot.
func _type_opening() -> void:
	_opening.text = "SECTOR 7  ·  0500 HRS"
	_opening.visible_ratio = 0.0
	var tween := create_tween().set_ignore_time_scale()
	tween.tween_property(_opening, "visible_ratio", 1.0, 0.75)
	tween.tween_interval(0.5)
	tween.tween_callback(func():
		_opening.visible = false
		_black.visible = false)


func _show_caption(text: String) -> void:
	if text == "":
		create_tween().set_ignore_time_scale().tween_property(_caption, "modulate:a", 0.0, 0.12)
		return
	_caption.text = text
	_caption.modulate.a = 1.0
	_caption.scale = Vector2.ONE * 1.25
	create_tween().set_ignore_time_scale().tween_property(_caption, "scale", Vector2.ONE, 0.16) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## The flash clears onto the landing page itself: the battlefield goes away and the
## landing page's own title slams down from huge into its place. Its menu stays hidden:
## the splash fades it in just before handing over to the real landing page; the promo
## shows COMING SOON / STAY TUNED where the menu would be.
func _show_end_card() -> void:
	_caption.visible = false
	for bar in _bars:
		bar.visible = false
	_flash.color.a = 0.95
	_shake = 0.0
	# The battle is over: the whole staged battlefield goes at once (its units, what they
	# spawned since, projectiles, effects), so nothing keeps running under the card.
	_units.clear()
	_follow = null
	_ground = null
	if is_instance_valid(war_scene):
		war_scene.queue_free()
	war_scene = null
	_view.visible = false
	landing = LANDING.instantiate()
	landing.set("preview_only", true)  # a picture of the page: no menu actions here
	add_child(landing)
	var ui := landing.get_node_or_null("UI") as CanvasLayer
	if ui:
		ui.layer = 18  # under this scene's overlay (the flash), over everything else
	for control in landing.find_children("*", "Control", true, false):
		(control as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for row in _landing_menu_rows():
		row.modulate.a = 0.0
	if show_coming_soon:
		_add_coming_soon()
	else:
		var reveal := create_tween().set_ignore_time_scale()
		reveal.tween_interval(1.5)
		reveal.tween_callback(_reveal_landing_menu)
	_end_the_sound()
	var title := landing.find_child("VBoxContainer_title", true, false) as Control
	if title == null:
		create_tween().set_ignore_time_scale().tween_property(_flash, "color:a", 0.0, 0.3)
		return
	title.modulate.a = 0.0
	await get_tree().process_frame  # laid out
	if not is_inside_tree():
		return
	title.pivot_offset = Vector2(title.size.x * 0.5, 150.0)
	title.scale = Vector2.ONE * 3.4
	var card := create_tween().set_ignore_time_scale()
	card.tween_property(_flash, "color:a", 0.0, 0.35)
	card.parallel().tween_property(title, "modulate:a", 1.0, 0.1)
	card.parallel().tween_property(title, "scale", Vector2.ONE, 0.34).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	card.tween_callback(func():
		var rest := title.position  # a short jolt as it lands
		var jolt := create_tween().set_ignore_time_scale()
		for offset in [Vector2(0, 10), Vector2(0, -6), Vector2(0, 3), Vector2.ZERO]:
			jolt.tween_property(title, "position", rest + offset, 0.045))


## The parts of the landing page that come in after its title: the menu column, then the
## bottom bar.
func _landing_menu_rows() -> Array[Control]:
	var rows: Array[Control] = []
	if landing:
		for row_name in ["PanelContainer_menu", "TextureRect_hazard", "PanelContainer_bar"]:
			var row := landing.find_child(row_name, true, false) as Control
			if row:
				rows.append(row)
	return rows


## The landing page's menu fades in, row by row: the frame then matches the real landing
## page, which the splash switches to without a transition.
func _reveal_landing_menu() -> void:
	var delay := 0.0
	for row in _landing_menu_rows():
		var fade := create_tween().set_ignore_time_scale()
		fade.tween_interval(delay)
		fade.tween_property(row, "modulate:a", 1.0, 0.35)
		delay += 0.15


## Promo only: COMING SOON (glowing) and STAY TUNED in place of the landing page's menu.
func _add_coming_soon() -> void:
	var box := landing.find_child("VBoxContainer_title", true, false) as VBoxContainer
	if box == null:
		return
	for row in _landing_menu_rows():
		row.visible = false
	var coming := _end_label("COMING SOON", 96, ORANGE, 10)
	coming.add_theme_constant_override("shadow_outline_size", 22)
	coming.add_theme_constant_override("shadow_offset_x", 0)
	coming.add_theme_constant_override("shadow_offset_y", 0)
	coming.add_theme_color_override("font_shadow_color", Color(1.0, 0.55, 0.1, 0.45))
	var tuned := _end_label("STAY TUNED", 32, CREAM, 18)
	box.add_child(coming)
	box.add_child(tuned)
	coming.modulate.a = 0.0
	tuned.modulate.a = 0.0
	var show := create_tween().set_ignore_time_scale()
	show.tween_interval(0.75)
	show.tween_property(coming, "modulate:a", 1.0, 0.25)
	show.tween_property(tuned, "modulate:a", 1.0, 0.25).set_delay(0.1)
	var glow := create_tween().set_ignore_time_scale().set_loops()
	glow.tween_property(coming, "self_modulate", Color(1.2, 1.1, 0.95), 0.5)
	glow.tween_property(coming, "self_modulate", Color.WHITE, 0.5)


func _end_label(text: String, size: int, color: Color, spacing: int) -> Label:
	var font := FontVariation.new()
	font.base_font = TITLE_FONT
	font.spacing_glyph = spacing
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_constant_override("outline_size", 6)
	label.add_theme_color_override("font_outline_color", OUTLINE)
	return label


## The promo video ends on black with the music fading out; as the splash's intro the
## card stays as it is (the real landing page takes over) and only the music fades.
func _end_the_sound() -> void:
	if show_coming_soon:
		var out := create_tween().set_ignore_time_scale()
		out.tween_interval(maxf(duration - end_card_at - 0.45, 0.1))
		out.tween_callback(func():
			_black.color.a = 0.0
			_black.visible = true)
		out.tween_property(_black, "color:a", 1.0, 0.4)
	if _music:
		var fade := create_tween().set_ignore_time_scale()
		fade.tween_interval(maxf(duration - end_card_at - 1.2, 0.1))
		fade.tween_property(_music, "volume_db", -40.0, 1.1)


# --- Sound ------------------------------------------------------------------------

func _play(path: String, volume_db: float) -> AudioStreamPlayer:
	var stream := load(path) as AudioStream
	if stream == null:
		return null
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = volume_db
	add_child(player)
	player.play()
	player.finished.connect(player.queue_free)
	return player
